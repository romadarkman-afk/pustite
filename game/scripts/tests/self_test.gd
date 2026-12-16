class_name SelfTest
extends RefCounted
## Ручные самотесты, запускаемые через флаги в `scripts/boot.gd`.
## Текущий android.yml проверяет импорт, короткий запуск Godot и APK, не полный набор тестов.

const DeviceDB = preload("res://scripts/autoload/device_display_db.gd")


## Запуск из сборки: --sim. Коридор 30–70% и обе роли у двери обязательны.
static func cli_balance() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var c := load("res://config/balance_7.tres") as GameConfig
	var r := balance(c, 3000)
	print("=== баланс: %d партий ===" % r.runs)
	print("состав: %d жителей, %d упырей, %d убежищ по %d, %d ночи" % [c.players, c.monsters, c.shelters, c.capacity, c.nights])
	print("побед людей: %.1f%%  | средняя партия: %.2f ночи" % [100.0 * r.people_win, r.avg_nights])
	print("игрок хозяином двери: %d раз, гостем у чужой: %d раз" % [r.player_host, r.player_guest])
	var ok: bool = r.people_win > 0.30 and r.people_win < 0.70 and r.player_guest > 0 and r.player_host > 0
	var gram := grammar(c)
	print("грамматика: проверено %d фраз, ошибок %d" % [gram.checked, gram.errors.size()])
	for e: String in gram.errors.slice(0, 12):
		print("  ✗ " + e)
	ok = ok and gram.errors.is_empty()
	# журнал событий (TASK-001): все виды событий встречаются и сходятся со старыми списками
	var wl := PlanTests.world_log_sim(500)
	print("журнал событий: %d партий, нет видов: %s, расхождений: %d" % [wl.games, ", ".join(wl.missing), (wl.mismatch as PackedStringArray).size()])
	for e2: String in wl.mismatch:
		print("  ✗ " + e2)
	ok = ok and (wl.missing as PackedStringArray).is_empty() and (wl.mismatch as PackedStringArray).is_empty()
	print("ИТОГ: %s" % ("OK" if ok else "БАЛАНС ВНЕ КОРИДОРА 30–70%, ИГРОК НЕ ВИДИТ ОДНУ ИЗ РОЛЕЙ У ДВЕРИ ИЛИ ОШИБКИ В ТЕКСТАХ"))
	tree.quit(0 if ok else 1)


## Грамматика реплик и хроники: «Рита был», «на Женя», недоставленные метки, «Вы» в третьем лице.
static func grammar(cfg: GameConfig, games: int = 250) -> Dictionary:
	var texts := collect_texts(cfg, games)
	return check_ru(texts)


## Все тексты, которые игра собирает в партиях: реплики, хроника, утро, разбор. На текущем языке.
static func collect_texts(cfg: GameConfig, games: int) -> PackedStringArray:
	var texts: PackedStringArray = []
	for g in range(games):
		var m := Match.new()
		var d := Director.new()
		m.start(cfg, 5000 + g)
		d.attach(m)
		m.begin_day()
		texts.append_array(Phrases.quick_for(m))
		while m.phase != Match.Phase.OVER:
			match m.phase:
				Match.Phase.DAY:
					d.plan_day()
					for l: ChatLine in d.opening_lines():
						texts.append(l.text)
					for t: Villager in m.alive_bots():
						for k: IntentParser.Kind in [IntentParser.Kind.ACCUSE, IntentParser.Kind.ASK, IntentParser.Kind.DEFEND, IntentParser.Kind.NONE]:
							var it := IntentParser.Result.new()
							it.kind = k
							it.target = t
							for l: ChatLine in d.react(it):
								texts.append(l.text)
						texts.append(d.plea_for(t))
					for l: ChatLine in d.run_jobs_instant(d.plan_jobs(m.config.day_seconds)):
						texts.append(l.text)
					# все реплики о пустой работе — для каждого жителя и каждого дела
					for t: Villager in m.alive_bots():
						for j: JobDef in m.jobs:
							for line: String in Phrases.b("JOB_FAKE"):
								texts.append(Phrases.fill(line, {"who": t, "me_f": false, "place": j.place}))
								texts.append(Phrases.fill(line, {"who": t, "me_f": true, "place": j.place}))
							for line: String in Phrases.b("JOB_FAKE_AT_PLAYER"):
								texts.append(Phrases.fill(line, {"me_f": t.female, "place": j.place}))
					# Подражатель, саботаж, ящик: все реплики для каждого жителя
					for t: Villager in m.villagers:
						if t.is_player:
							continue
						for line: String in Phrases.b("MIMIC_PLEAS"):
							texts.append(Phrases.fill(line, {"who": t, "me_f": t.female}))
						for line: String in Phrases.b("SABOTAGE_SEEN"):
							texts.append(Phrases.fill(line, {"who": t, "me_f": not t.female, "place": L.t("job.water.place")}))
						for line: String in Phrases.b("SABOTAGE_SEEN_AT_PLAYER"):
							texts.append(Phrases.fill(line, {"me_f": t.female, "place": L.t("job.water.place")}))
						for bank: PackedStringArray in [Phrases.b("BOX_NOTE"), Phrases.b("BOX_OIL"), Phrases.b("BOX_CHALK")]:
							for line: String in bank:
								texts.append(Phrases.fill(line, {"me_f": t.female, "a": t, "b": m.player(), "house": m.houses[0]}))
					var mc := d.meeting_caller()
					if mc != null:
						texts.append(d.meeting_line(mc).text)
					m.end_day()
				Match.Phase.VOTE:
					var tally: Dictionary[int, int] = {}
					var bv := d.votes()
					for voter: int in bv:
						tally[bv[voter]] = tally.get(bv[voter], 0) + m.vote_weight(voter)
					m.apply_vote(tally)
					m.after_vote()
				Match.Phase.NIGHT:
					var ch := d.night_choices()
					ch[0] = m.rng.randi_range(0, m.houses.size() - 1)
					m.seat_night(ch)
				Match.Phase.DOOR:
					for s: Match.Seat in m.seats:
						var ids: Array[int] = []
						if s.host.is_player:
							if not s.queue.is_empty():
								ids.append(s.queue[0].id)
						else:
							ids = d.host_decide(s, "beg")
						m.admit(s, ids)
					m.tunnel_pass(false)
					d.after_door(m.seats)
					var rep := m.resolve_night()
					d.read_report(rep)
					var ms := MorningScreen.new()
					ms.m = m
					for e: NightReport.Entry in rep.entries:
						texts.append(ms._text(e))
					ms.free()
				Match.Phase.MORNING:
					m.end_morning()
		texts.append_array(m.chronicle)
		texts.append(Recap.verdict(m, d))
		texts.append_array(Recap.exile_lines(m, d))
		if m.player_death != null:
			texts.append_array(Recap.death_lines(m, m.player_death))
		for sec: Dictionary in Recap.timeline(m):
			texts.append_array(sec.lines)
	return texts


## Русские правила: род, падежи имён и домов, «Вы» во множественном.
static func check_ru(texts: PackedStringArray) -> Dictionary:
	var fem := "(?:" + "|".join(L.female_names()) + ")"
	var males: PackedStringArray = []
	var names_all: PackedStringArray = []
	for n: Array in L.names():
		names_all.append(String(n[0]))
		if not bool(n[1]):
			males.append(String(n[0]))
	var mal := "(?:" + "|".join(males) + ")"
	var all_names := "(?:" + "|".join(names_all) + ")"
	var rules: Array[Array] = [
		[RegEx.create_from_string("[{}\\[\\]|]"), "недоставленная метка"],
		[RegEx.create_from_string("(*UCP)" + fem + "\\s+(?:был|ночевал|говорил|вернулся|дожил|спал|собирался|остался|погиб|провёл)\\b"), "женское имя с мужским глаголом"],
		[RegEx.create_from_string("(*UCP)" + mal + "\\s+(?:была|ночевала|говорила|вернулась|дожила|спала|собиралась|осталась|погибла|провела)\\b"), "мужское имя с женским глаголом"],
		[RegEx.create_from_string("(*UCP)(?:\\bна|\\bза)\\s+" + all_names + "\\b"), "имя после «на/за» не в винительном"],
		[RegEx.create_from_string("(*UCP)^(?!Ночь|День).*\\bВы\\s+(?:был|была|не пустили)\\b"), "«Вы» с единственным числом"],
		[RegEx.create_from_string("(*UCP)(?:погиб\\w*|ночевал\\w*|один|одна|одни|сегодня|Ночую|Я) в «(?:Дом у реки|Сарай|Погреб|Гараж|Церковь)»"), "убежище не в предложном падеже («в Сарае»)"],
		[RegEx.create_from_string("(*UCP)(?:^|\\s)[Вв] «(?:Дом у реки|Сарай|Погреб|Гараж|Церковь)» ночевали"), "убежище не в предложном падеже («В Доме у реки ночевали»)"],
		[RegEx.create_from_string("(*UCP)\\b(?:до|у|дверь) «(?:Дом у реки|Сарай|Погреб|Гараж|Церковь)»"), "убежище не в родительном падеже («до Сарая»)"],
		[RegEx.create_from_string("«\\s*»"), "пустые кавычки — название не подставилось"],
	]
	# самопроверка: правила обязаны ловить заведомо плохие фразы, иначе проверка слепая
	var probes: PackedStringArray = ["Рита был рядом.", "Тимур ночевала на улице.", "Посмотри лучше на Женя.", "Вы был там.", "Метка {who} осталась.",
		"Гриша погиб в «Сарай».", "Я сегодня в «Погреб».", "В «Дом у реки» ночевали Костя и Лида — все целы.", "Встречаемся у «Гараж».",
		"Ночую в «», если что."]
	var errors: PackedStringArray = []
	for pr: String in probes:
		var hit := false
		for r: Array in rules:
			if (r[0] as RegEx).search(pr) != null:
				hit = true
		if not hit:
			errors.append("проверка грамматики слепая: не поймала «%s»" % pr)
	for i in range(L.houses().size()):
		var hh := L.house(i)
		var h := String(hh.get("nom", ""))
		if String(hh.get("in", "")).is_empty() or String(hh.get("of", "")).is_empty() or hh.get("in") == h:
			errors.append("нет падежей для убежища «%s»: где «%s», чего «%s»" % [h, hh.get("in", ""), hh.get("of", "")])
	var seen: Dictionary[String, bool] = {}
	for t: String in texts:
		for r: Array in rules:
			if (r[0] as RegEx).search(t) != null and not seen.has(t):
				seen[t] = true
				errors.append("%s: «%s»" % [r[1], t])
	return {"checked": texts.size(), "errors": errors}


## Прогон партий без экрана. Игрок ходит случайно — это нижняя граница его силы.
static func balance(cfg: GameConfig, runs: int = 3000, rule: String = "", tune: float = 0.0) -> Dictionary:
	var wins := 0
	var nights := 0
	var guest_turns := 0
	var host_turns := 0
	var as_human := 0
	var human_wins := 0
	var as_upyr := 0
	var upyr_wins := 0
	for g in range(runs):
		var m := Match.new()
		var d := Director.new()
		m.rule = rule
		d.tune = tune
		m.start(cfg, 1000 + g)
		d.attach(m)
		m.begin_day()
		while m.phase != Match.Phase.OVER:
			match m.phase:
				Match.Phase.DAY:
					d.plan_day()
					d.run_jobs_instant(d.plan_jobs(m.config.day_seconds))
					var caller := d.meeting_caller()
					if caller != null:
						m.call_meeting(caller)
					else:
						m.end_day()
				Match.Phase.VOTE:
					var tally: Dictionary[int, int] = {}
					var bv := d.votes()
					for voter: int in bv:
						tally[bv[voter]] = tally.get(bv[voter], 0) + m.vote_weight(voter)
					m.apply_vote(tally)
					m.after_vote()
				Match.Phase.NIGHT:
					var ch := d.night_choices()
					if m.player().alive:
						ch[0] = m.rng.randi_range(0, m.houses.size() - 1)
					m.seat_night(ch)
				Match.Phase.DOOR:
					for s: Match.Seat in m.seats:
						if s.host.is_player:
							host_turns += 1
							var ids: Array[int] = []
							if not s.queue.is_empty():
								ids.append(s.queue[m.rng.randi_range(0, s.queue.size() - 1)].id)
							m.admit(s, ids)
						else:
							if s.queue.has(m.player()):
								guest_turns += 1
							m.admit(s, d.host_decide(s, "beg"))
					m.tunnel_pass(false)
					d.after_door(m.seats)
					d.read_report(m.resolve_night())
				Match.Phase.MORNING:
					m.end_morning()
		nights += m.day
		if m.winner == Match.Team.PEOPLE:
			wins += 1
		if m.player().is_upyr:
			as_upyr += 1
			upyr_wins += 1 if m.winner != Match.Team.PEOPLE else 0
		else:
			as_human += 1
			human_wins += 1 if m.winner == Match.Team.PEOPLE else 0
	return {
		"runs": runs,
		"people_win": float(wins) / runs,
		"human_win": float(human_wins) / maxi(1, as_human),     ## игрок-человек выиграл
		"upyr_win": float(upyr_wins) / maxi(1, as_upyr),        ## игрок-упырь выиграл
		"avg_nights": float(nights) / runs,
		"player_host": host_turns,
		"player_guest": guest_turns,
	}


## Прогон через настоящие экраны и настоящие обработчики Nav и Game.
## Требует, чтобы игрок побывал во ВСЕХ ролях у двери. Иначе — код выхода 1.
static func flow() -> void:
	var tree := Nav.get_tree()
	var variance_ok := _solo_variation_check()
	print("вариативность быстрой партии: ", "OK" if variance_ok else "FAIL")
	if not variance_ok:
		push_error("Solo roster, motives, ties or voices repeat unexpectedly")
		tree.quit(1)
		return
	var scene_art_ok := true
	for scene_key: String in ["a1c1", "a1c2", "a1c3", "river", "door_inside_night", "a2c1", "a2c2", "a2c3", "a3c1", "a3c2", "a3c3", "a4c1", "a4c2", "a4c3", "final_door", "final_train", "grief_0", "grief_11"]:
		var scene_path := Scenes.art(scene_key)
		var scene_texture := load(scene_path) as Texture2D if ResourceLoader.exists(scene_path) else null
		scene_art_ok = scene_art_ok and scene_texture != null and scene_texture.get_width() > 0 and scene_texture.get_height() > 0
	print("иллюстрации сцен: ", "OK" if scene_art_ok else "FAIL")
	if not scene_art_ok:
		push_error("Missing or unreadable story scene art")
		tree.quit(1)
		return
	var campaign_art_ok := true
	for chapter_key: String in ["a3c1", "a3c2", "a3c3", "a4c1", "a4c2", "a4c3"]:
		var chapter_texture := Campaign.art(chapter_key)
		campaign_art_ok = campaign_art_ok and chapter_texture != null and chapter_texture.resource_path == Scenes.art(chapter_key)
	print("иллюстрации карточек глав: ", "OK" if campaign_art_ok else "FAIL")
	if not campaign_art_ok:
		push_error("Campaign cards do not use their scene art")
		tree.quit(1)
		return
	var seen: Dictionary[String, int] = {}
	var bonds_before: Dictionary[String, int] = Save.anchor_bonds.duplicate()
	var name_before := Save.player_name
	var cast_a := Match.new()
	var cast_b := Match.new()
	# Биография привязана к story_id; имя и состав быстрой партии меняются.
	var cast_cfg := GameConfig.new()
	cast_cfg.players = 12
	var full_a := Match.new()
	var full_b := Match.new()
	full_a.start(cast_cfg, 3301)
	full_b.start(cast_cfg, 3302)
	var identity_ok := true
	for v: Villager in full_a.alive_bots():
		identity_ok = identity_ok and v.age >= 18 and v.age == SocialContent.story_age(v.story_id)
		for other: Villager in full_b.alive_bots():
			if v.story_id == other.story_id:
				identity_ok = identity_ok and v.age == other.age and v.female == other.female
		var portrait_id := VillagerFigure.pick_cast_sprite(v, {})
		identity_ok = identity_ok and portrait_id != 6 and portrait_id != 15
		identity_ok = identity_ok and (VillagerFigure.FOLK_FEMALE.has(portrait_id) == v.female)
		if v.partner_id >= 0:
			var partner := full_a.get_villager(v.partner_id)
			identity_ok = identity_ok and partner != null and partner.partner_id == v.id and partner.female != v.female
		if v.family_id >= 0:
			var relative := full_a.get_villager(v.family_id)
			identity_ok = identity_ok and relative != null and relative.family_id == v.id
			identity_ok = identity_ok and not SocialContent.bond_text(v, full_a).is_empty()
	var spouse := Villager.new(90, "Нина", false)
	spouse.female = true
	identity_ok = identity_ok and SocialContent.story(8, spouse).contains("муж") and not SocialContent.story(8, spouse).contains("Моя жена")
	spouse.female = false
	identity_ok = identity_ok and SocialContent.story(8, spouse).contains("жена")
	print("личности: ", "OK" if identity_ok else "FAIL")
	if not identity_ok:
		push_error("Narrative identity regression")
		Nav.get_tree().quit(1)
		return
	var narrative_dir := Director.new()
	narrative_dir.attach(full_a)
	var person: Villager = full_a.villagers[4]
	var first_talk := narrative_dir.personal_talk(person.id, 0)
	var talk_ok := first_talk.size() == 4 and person.story_step == 1 and not first_talk[1].emotion.is_empty()
	talk_ok = talk_ok and narrative_dir.personal_talk(person.id, 0).is_empty()
	full_a.day = 2
	var second_talk := narrative_dir.personal_talk(person.id, 1)
	talk_ok = talk_ok and second_talk.size() == 4 and person.story_step == 2 and second_talk[1].text != first_talk[1].text
	full_a.day = 3
	narrative_dir.personal_talk(person.id, 0)
	var story_bonus := 0
	var story_bonus_pages := 0
	for xp_line: Array in Progress.xp_lines(full_a, {}):
		if String(xp_line[0]) == "xp.story":
			story_bonus = int(xp_line[1])
			story_bonus_pages = int(xp_line[2])
	talk_ok = talk_ok and full_a.story_pages_found.size() == 2 and story_bonus == 16 and story_bonus_pages == 2
	var remembered_key := Progress.story_key(person)
	var had_remembered := Save.storybook.has(remembered_key)
	var old_remembered := int(Save.storybook.get(remembered_key, -1))
	Save.storybook[remembered_key] = 2
	var door_memory := DoorScreen.remembered_story(person)
	talk_ok = talk_ok and door_memory.contains(SocialContent.personal_chapter(person, 1))
	if had_remembered:
		Save.storybook[remembered_key] = old_remembered
	else:
		Save.storybook.erase(remembered_key)
	for v: Villager in full_a.alive_bots():
		if v.partner_id >= 0:
			full_a.get_villager(v.partner_id).alive = false
			full_a.get_villager(v.partner_id).exiled = true   # гибель ночью — траур (--recap), изгнание — здесь
			var grief := narrative_dir.emotional_lines()
			talk_ok = talk_ok and not grief.is_empty() and grief[0].emotion == "sad"
			break
	print("личные сцены: ", "OK" if talk_ok else "FAIL")
	if not talk_ok:
		push_error("Narrative conversation regression")
		Nav.get_tree().quit(1)
		return
	cast_a.start((load("res://config/balance_7.tres") as GameConfig).duplicate() as GameConfig, 701)
	cast_b.start((load("res://config/balance_7.tres") as GameConfig).duplicate() as GameConfig, 702)
	var cast_ok := cast_a.case_id >= 0 and cast_a.case_id < 3 and not SocialContent.case_hook(cast_a.case_id).is_empty()
	for i in range(3):
		var a: Villager = cast_a.villagers[i + 1]
		var b: Villager = cast_b.villagers[i + 1]
		cast_ok = cast_ok and a.anchor_id == i and b.anchor_id == i and a.story_id == i and b.story_id == i and a.name == b.name
	var saved_bond := Save.anchor_bond(0)
	Save.anchor_bonds["0"] = 1
	Save.flush()
	Save.anchor_bonds.clear()
	Save.load_all()
	var cast_memory := Match.new()
	cast_memory.start((load("res://config/balance_7.tres") as GameConfig).duplicate() as GameConfig, 703)
	cast_ok = cast_ok and cast_memory.villagers[1].relationship == 1 and not SocialContent.anchor_chapter(0, 0).is_empty()
	Save.anchor_bonds["0"] = saved_bond
	Save.player_name = cast_a.villagers[1].name
	var named_config := (load("res://config/balance_7.tres") as GameConfig).duplicate() as GameConfig
	named_config.players = 12
	var named_cast := Match.new()
	named_cast.start(named_config, 704)
	var unique_names: Dictionary[String, bool] = {}
	for v: Villager in named_cast.villagers:
		cast_ok = cast_ok and not unique_names.has(v.name.to_lower())
		unique_names[v.name.to_lower()] = true
	Save.player_name = name_before
	var test_seat := Match.Seat.new()
	test_seat.host = cast_a.player()
	test_seat.house = 0
	test_seat.queue.assign(cast_a.villagers.slice(1, 4))
	cast_a.phase = Match.Phase.DOOR
	var inspection_rules_ok := cast_a.inspect_visitor(test_seat, test_seat.queue[0].id) != &""
	inspection_rules_ok = inspection_rules_ok and cast_a.inspect_visitor(test_seat, test_seat.queue[0].id) == &"" and cast_a.door_inspections.size() == 1
	inspection_rules_ok = inspection_rules_ok and cast_a.inspect_visitor(test_seat, test_seat.queue[1].id) != &"" and cast_a.inspect_visitor(test_seat, test_seat.queue[2].id) == &"" and cast_a.door_inspections.size() == 2
	inspection_rules_ok = inspection_rules_ok and cast_a.inspect_visitor(test_seat, test_seat.queue[2].id, 3) != &"" and cast_a.door_inspections.size() == 3
	var human_anomalies := 0
	var upyr_anomalies := 0
	test_seat.queue[0].is_upyr = false
	test_seat.queue[1].is_upyr = true
	for night in range(1, 201):
		cast_a.day = night
		human_anomalies += 1 if cast_a.door_sign_for(test_seat.queue[0], test_seat) != &"ordinary" else 0
		upyr_anomalies += 1 if cast_a.door_sign_for(test_seat.queue[1], test_seat) != &"ordinary" else 0
	inspection_rules_ok = inspection_rules_ok and human_anomalies > 0 and human_anomalies < upyr_anomalies and upyr_anomalies < 200
	test_seat = null
	cast_a = null
	cast_b = null
	cast_memory = null
	named_cast = null
	named_config = null
	var door_check_ok := false
	var door_evidence_ok := false
	var required: PackedStringArray = ["menu", "settings", "prologue", "day", "vote",
		"night", "door_host", "door_guest", "morning", "end"]

	Nav.show_menu()
	await tree.process_frame
	_mark(seen)
	Nav.show_settings()
	await tree.process_frame
	_mark(seen)

	var games_before: int = Save.stats["games"]
	var matches := 0
	for attempt in range(60):
		matches += 1
		Nav.start_match()
		var guard := 0
		while Game.m.phase != Match.Phase.OVER and guard < 400:
			guard += 1
			await tree.process_frame
			var s: Screen = Nav.host.current
			_mark(seen)
			match Game.m.phase:
				Match.Phase.PROLOGUE:
					Nav.handle_intent(Intent.CONTINUE, {}, s)
				Match.Phase.DAY:
					var bots := Game.m.alive_bots()
					if Game.m.player().alive and not bots.is_empty():
						Nav.handle_intent(Intent.SAY, {"text": "%s, пойдём в сарай?" % bots[0].name}, s)
						Nav.handle_intent(Intent.ACCUSE, {"id": bots[bots.size() - 1].id}, s)
						Nav.handle_intent(Intent.DEFEND, {}, s)
					Nav.handle_intent(Intent.END_DAY, {}, s)
				Match.Phase.VOTE:
					var vs := s as VoteScreen
					if not vs.result_shown:
						var bots2 := Game.m.alive_bots()
						Nav.handle_intent(Intent.VOTE, {"id": bots2[0].id if not bots2.is_empty() else -1}, s)
						for f in range(40):
							if vs.result_shown:
								break
							await tree.process_frame
					Nav.handle_intent(Intent.CONTINUE, {}, s)
				Match.Phase.NIGHT:
					Game.run_t = 2.5     # живой игрок жмёт не мгновенно: иногда кто-то успевает раньше
					Nav.handle_intent(Intent.CHOOSE_HOUSE, {"house": Game.m.rng.randi_range(0, Game.m.houses.size() - 1)}, s)
				Match.Phase.DOOR:
					var ds := s as DoorScreen
					if ds == null:
						continue
					match ds.role:
						Match.DoorRole.HOST:
							var ids: Array[int] = []
							if not ds.seat.knockers().is_empty():
								var visitor: Villager = ds.seat.knockers()[0]
								ids.append(visitor.id)
								var inspect := ds.find_child("Inspect_%d" % visitor.id, true, false) as Button
								var note := ds.find_child("Observation_%d" % visitor.id, true, false) as Label
								if inspect != null and note != null:
									if visitor != ds.seat.mimic:
										var note_a: Villager = null
										var note_b: Villager = null
										for candidate: Villager in Game.m.alive_bots():
											if candidate.is_upyr and note_a == null:
												note_a = candidate
											elif not candidate.is_upyr and note_b == null:
												note_b = candidate
										if note_a != null and note_b != null:
											Game.m.box_notes.append({"owner": visitor.id, "day": Game.m.day, "a": note_a.id, "b": note_b.id})
									inspect.pressed.emit()
									await tree.process_frame
									var figure: VillagerFigure = ds._visitor_figures.get(visitor.id)
									var on_field: VillagerFigure = Nav.village.crowd.figures.get(visitor.id)
									var visual_ok := is_instance_valid(figure) and figure.door_portrait
									if visual_ok and on_field != null:
										visual_ok = figure.sprite_id == on_field.sprite_id and figure.identity_color == on_field.identity_color
									if visual_ok:
										figure.knock()
										figure._process(VillagerFigure.KNOCK_LEN * 0.5)
										visual_ok = float((figure.pose_now()[1] as Dictionary).get("knock", 0.0)) > 0.5
										figure._process(VillagerFigure.KNOCK_LEN)
										visual_ok = visual_ok and not (figure.pose_now()[1] as Dictionary).has("knock")
									door_check_ok = door_check_ok or (visual_ok and note.visible and not note.text.is_empty() and not Game.m.door_inspections.is_empty())
									if visitor != ds.seat.mimic:
										var proof := Game.m.door_note_for(visitor)
										if not proof.is_empty():
											var proof_a := Game.m.get_villager(int(proof.a))
											var proof_b := Game.m.get_villager(int(proof.b))
											if proof_a != null and proof_b != null:
												door_evidence_ok = note.visible and note.text.contains(proof_a.name) and note.text.contains(proof_b.name)
							Nav.handle_intent(Intent.ADMIT, {"ids": ids}, s)
						Match.DoorRole.GUEST:
							Nav.handle_intent(Intent.PLEA, {"plea": "shared"}, s)
							for f in range(60):
								if ds.result_shown:
									break
								await tree.process_frame
							Nav.handle_intent(Intent.CONTINUE, {}, s)
						_:
							var none: Array[int] = []
							Nav.handle_intent(Intent.ADMIT, {"ids": none}, s)
				Match.Phase.MORNING:
					var ms := s as MorningScreen
					for f in range(80):
						if ms.revealed:
							break
						await tree.process_frame
					Nav.handle_intent(Intent.CONTINUE, {}, s)
		await tree.process_frame
		_mark(seen)
		var done := true
		for r: String in required:
			if not seen.has(r):
				done = false
		if done and cast_ok and door_check_ok and door_evidence_ok and inspection_rules_ok:
			break

	var missing: PackedStringArray = []
	for r: String in required:
		if not seen.has(r):
			missing.append(r)
	var keys: PackedStringArray = []
	for k: String in seen:
		keys.append("%s×%d" % [k, seen[k]])
	var recorded: int = Save.stats["games"] - games_before
	if recorded != matches:
		missing.append("статистика: сыграно %d, записано в Save %d" % [matches, recorded])
	if not cast_ok:
		missing.append("три постоянных жителя или память отношений не сохранились между партиями")
	if not door_check_ok:
		missing.append("у двери нельзя осмотреть стучащего и записать примету")
	if not door_evidence_ok:
		missing.append("предмет из ящика не показан у двери с именами и источником находки")
	if not inspection_rules_ok:
		missing.append("лимит осмотров или неоднозначность примет нарушены")
	Save.anchor_bonds = bonds_before
	Save.player_name = name_before
	Save.flush()
	print("=== экраны: %d партий, записано в статистику: %d ===" % [matches, recorded])
	print("посещено: " + ", ".join(keys))
	print("осмотр: повтор и третий посетитель отклонены; приметы у людей %d/200, у упырей %d/200" % [human_anomalies, upyr_anomalies])
	if missing.is_empty():
		print("ИТОГ: OK — все экраны и обе роли у двери пройдены")
		tree.quit(0)
	else:
		print("ИТОГ: НЕ ПРОЙДЕНЫ: " + ", ".join(missing))
		tree.quit(1)


static func _mark(seen: Dictionary[String, int]) -> void:
	if Nav.host.current != null:
		var id := Nav.host.current.screen_id()
		seen[id] = seen.get(id, 0) + 1


# =============================================================
# Раскладка. Каждый экран на каждом типе дисплея обязан:
#  · занимать весь экран (ошибка v0.2: экраны схлопывались в 0×0);
#  · оставлять под содержимое не меньше 30% высоты;
#  · держать все кнопки не ниже 84 px вьюпорта (≈ 48 dp);
#  · ничего не выводить за левый и правый край;
#  · держать нижнюю панель кнопок в пределах экрана.
# Любое нарушение — код выхода 1, APK не собирается.
# =============================================================
const LAYOUT_SIZES: Array[Vector2i] = [
	Vector2i(720, 1280),    # 16:9, старый телефон
	Vector2i(1080, 1920),   # 16:9, телефон Full HD
	Vector2i(1080, 2340),   # 19.5:9
	Vector2i(1080, 2400),   # 20:9
	Vector2i(1080, 2520),   # 21:9
	Vector2i(1320, 2868),   # вытянутый телефон высокого разрешения
	Vector2i(1840, 2208),   # внутренний экран складного устройства
	Vector2i(1600, 2560),   # планшет 10 дюймов, 16:10
	Vector2i(1536, 2048),   # планшет 4:3
	Vector2i(2048, 2732),   # большой планшет 3:4
]
## Телефоны с вырезом камеры и жестовой панелью: размер окна + поля (лево, верх, право, низ) в px вьюпорта.
const LAYOUT_CUTOUTS: Array[Array] = [
	[Vector2i(1080, 2400), Vector4(0, 110, 0, 70)],   # дырка в экране + жесты
	[Vector2i(1080, 2340), Vector4(0, 140, 0, 48)],   # каплевидный вырез
]
## Устройства из списка проекта: у каждого свой масштаб интерфейса по плотности. У телефонов экран в единицах
## интерфейса от 450 до 600 в ширину, у складных и планшетов от 700 до 1230. Выбраны крайние и средние случаи.
const LAYOUT_DEVICES: PackedStringArray = [
	"Apple iPhone SE (2016)", "Apple iPhone 12 mini", "Google Pixel 3a", "Samsung Galaxy S8", "Samsung Galaxy Z Flip 5",
	"Samsung Galaxy A50", "Samsung Galaxy S25 Ultra", "Amazon Fire 7", "Samsung Galaxy Z Fold 3",
	"Samsung Galaxy Tab S4", "Apple iPad Pro 12.9-inch M1", "POCO F5 Pro",
]
## Сколько шагов партии проходит устройство: хватает на день, голосование, ночь, дверь и утро.
const DEVICE_STEPS := 16
const MIN_TOUCH := 48.0
## Масштаб интерфейса для самотеста (--csf=1.4): на телефонах ResolutionManager задаёт 1.2–1.6, и экран
## в единицах интерфейса получается уже 720 — от 450 до 600 единиц.
static var csf := 1.0
## Дома должны читаться: не мельче 80% задуманного размера. Пустых краёв не бывает —
## лес, земля и небо нарисованы шире экрана.
const MIN_FIELD_SCALE := 0.8
static var field_scales: PackedFloat32Array = PackedFloat32Array()


## Профили устройств для самотеста: [размер окна, поля выреза (−1: нет), масштаб, имя модели].
## Игра держит портрет, поэтому окно всегда высокое; масштаб считает тот же код, что работает на телефоне.
static func device_profiles() -> Array[Array]:
	var out: Array[Array] = []
	for model: String in LAYOUT_DEVICES:
		var p := DeviceDB.profile_for_model(model)
		if p.is_empty():
			continue
		var w := int(p.width)
		var h := int(p.height)
		var sz := Vector2i(mini(w, h), maxi(w, h))
		out.append([sz, Vector4(-1, -1, -1, -1), ResolutionManager.scale_for(sz, int(p.ppi)), model])
	return out


static func layout() -> void:
	var tree := Nav.get_tree()
	tree.root.content_scale_factor = csf
	var problems: PackedStringArray = []
	var checks := 0
	var phone_cutouts: Array[Rect2] = [Rect2(500, 0, 80, 105)]
	var phone_inset := SafeFrame.cutout_insets(Vector2(720, 1560), Vector2(1080, 2340), phone_cutouts)
	checks += _expect(problems, absf(phone_inset.y - 70.0) < 0.1 and phone_inset.w == 0.0,
		"Android: вырез камеры создаёт пустой нижний отступ")
	var side_cutouts: Array[Rect2] = [Rect2(0, 400, 96, 80)]
	var side_inset := SafeFrame.cutout_insets(Vector2(1560, 720), Vector2(2340, 1080), side_cutouts)
	checks += _expect(problems, absf(side_inset.x - 64.0) < 0.1 and side_inset.y == 0.0 and side_inset.w == 0.0,
		"Android: боковой вырез сжимает интерфейс по высоте")
	var profiles: Array[Array] = []
	for sz: Vector2i in LAYOUT_SIZES:
		profiles.append([sz, Vector4(-1, -1, -1, -1), csf])
	for cutout: Array in LAYOUT_CUTOUTS:
		profiles.append([cutout[0], cutout[1], csf])
	var plain_count := profiles.size()
	profiles.append_array(device_profiles())
	var only := OS.get_environment("LAYOUT_ONLY").split(",", false)
	var checked_profiles := 0
	var checked_cutouts := 0
	var checked_devices := 0
	var phone_match_checked := false
	var tablet_match_checked := false
	for prof: Array in profiles:
		var sz: Vector2i = prof[0]
		var cut: Vector4 = prof[1]
		var device := prof.size() > 3
		if not only.is_empty():
			var wanted := false
			for part: String in only:
				if device and String(prof[3]).contains(part):
					wanted = true
			if not wanted:
				continue
		checked_profiles += 1
		if cut.x >= 0.0:
			checked_cutouts += 1
		if device:
			checked_devices += 1
		var run_live_match := false
		if device:
			if not only.is_empty():
				run_live_match = true
			elif sz.x >= 700 and not tablet_match_checked:
				run_live_match = true
				tablet_match_checked = true
			elif sz.x < 700 and not phone_match_checked:
				run_live_match = true
				phone_match_checked = true
		Nav.frame.debug_insets = cut
		tree.root.size = sz
		tree.root.content_scale_factor = float(prof[2])
		await _settle(tree)
		Nav.frame.refresh()
		await _frames(tree, 2)
		var tag := "%d×%d" % [sz.x, sz.y] + (" вырез %d/%d" % [int(cut.y), int(cut.w)] if cut.x >= 0.0 else "")
		if device:
			var units := Nav.frame.get_viewport_rect().size
			tag = "%s %d×%d (экран %d×%d ед.)" % [prof[3], sz.x, sz.y, int(units.x), int(units.y)]
			# запуск на телефоне: первые экраны собраны при масштабе 1.0, масштаб интерфейса меняется позже
			tree.root.content_scale_factor = 1.0
			await _settle(tree)
			Nav.show_menu()
			await _settle(tree)
			Nav.show_settings()
			await _settle(tree)
			tree.root.content_scale_factor = float(prof[2])
			await _settle(tree)
			await _frames(tree, 2)
			checks += _check(tag + " · масштаб сменился после сборки", problems)
			Nav.show_menu()
			await _settle(tree)
			tree.root.content_scale_factor = 1.0
			await _settle(tree)
			tree.root.content_scale_factor = float(prof[2])
			await _settle(tree)
			await _frames(tree, 2)
			checks += _check(tag + " · меню, масштаб сменился после сборки", problems)

		Nav.show_menu()
		await _settle(tree)
		checks += _check(tag, problems)
		Nav.show_settings()
		await _settle(tree)
		checks += _check(tag, problems)
		Nav.show_wardrobe()
		await _settle(tree)
		checks += _check(tag, problems)
		# экран глав: и пустой, и с пройденным актом, погибшими и концовкой — самый длинный вариант
		var keep_stars := Save.campaign_stars.duplicate()
		var keep_dead := Save.campaign_dead.duplicate()
		Nav.show_campaign()
		await _settle(tree)
		checks += _check(tag + " · главы", problems)
		Save.campaign_stars.assign({"a1c1": 3, "a1c2": 2, "a1c3": 1})
		Save.campaign_dead.assign([1, 4])
		Nav.show_campaign()
		await _settle(tree)
		checks += _check(tag + " · главы, акт пройден", problems)
		Save.campaign_stars.assign(keep_stars)
		Save.campaign_dead.assign(keep_dead)
		var keep_ach := Save.achievements.duplicate()
		Nav.show_book()
		await _settle(tree)
		checks += _check(tag + " · книга", problems)
		Save.achievements = Progress.ACHIEVEMENTS.duplicate()
		Nav.show_book()
		await _settle(tree)
		checks += _check(tag + " · книга полная", problems)
		Save.achievements = keep_ach
		# карта мельницы (акт II): пролог главы на другой земле
		var keep_st := Save.campaign_stars.duplicate()
		Save.campaign_stars.assign({"a1c1": 1, "a1c2": 1, "a1c3": 1})
		Nav.start_chapter("a2c1")
		await _settle(tree)
		checks += _check(tag + " · мельница", problems)
		Save.campaign_stars.assign(keep_st)
		Nav.show_howto()
		await _settle(tree)
		for pg in range(HowToScreen.PAGES.size()):
			checks += _check(tag + " · карточка %d" % (pg + 1), problems)
			(Nav.host.current as HowToScreen).next_page()
			await _settle(tree)

		# Полный цикл партии достаточно проверить на одном телефоне и одном планшете.
		# Остальные размеры проходят все экраны здесь, а дневное поле проверяет --layout-smoke.
		if not run_live_match:
			continue
		Nav.start_match()
		await _settle(tree)
		checks += await _check_doors(tag, problems)

		var guard := 0
		var steps := DEVICE_STEPS if device else 60
		while Game.m.phase != Match.Phase.OVER and guard < steps:
			guard += 1
			await _settle(tree)
			checks += _check(tag, problems)
			checks += await _layout_step(tag, problems)
		await _settle(tree)
		checks += _check(tag, problems)

	tree.root.content_scale_factor = csf
	Nav.frame.debug_insets = Vector4(-1, -1, -1, -1)
	if not field_scales.is_empty():
		var lo := 9.0
		var hi := 0.0
		for sc: float in field_scales:
			lo = minf(lo, sc)
			hi = maxf(hi, sc)
		print("масштаб посёлка на всех экранах: от %.2f до %.2f" % [lo, hi])
	print("=== раскладка: %d проверок на %d профилях (из них %d с вырезом, %d устройств из списка) ===" % [
		checks, checked_profiles, checked_cutouts, checked_devices])
	if problems.is_empty():
		print("ИТОГ: OK — все экраны на весь дисплей, кнопки ≥ 48 dp, ничего не вылезает")
		tree.quit(0)
	else:
		var shown := problems.size() if OS.get_environment("LAYOUT_ALL") != "" else 40
		for p: String in problems.slice(0, shown):
			print("  ✗ " + p)
		print("ИТОГ: НАРУШЕНИЙ РАСКЛАДКИ: %d" % problems.size())
		tree.quit(1)


## Один шаг партии + проверка промежуточных состояний (итог голосования, утро, ответ у двери).
static func _layout_step(tag: String, out: PackedStringArray) -> int:
	var tree := Nav.get_tree()
	var s: Screen = Nav.host.current
	var n := 0
	match Game.m.phase:
		Match.Phase.PROLOGUE:
			Nav.handle_intent(Intent.CONTINUE, {}, s)
		Match.Phase.DAY:
			var sheet := ActionSheet.new()
			s.add_child(sheet)
			sheet._build("Проверка шторки", PackedStringArray(["Первый", "Второй", "Третий"]))
			await _settle(tree)
			n += _check_sheet(sheet, tag, out)
			sheet.close(-1)
			var bots := Game.m.alive_bots()
			if Game.m.player().alive and not bots.is_empty():
				Nav.handle_intent(Intent.SAY, {"text": "%s, пойдём в сарай?" % bots[0].name}, s)
				await _settle(tree)
				n += _check(tag, out)
			Nav.handle_intent(Intent.END_DAY, {}, s)
		Match.Phase.VOTE:
			var vs := s as VoteScreen
			if not vs.result_shown:
				var bots2 := Game.m.alive_bots()
				Nav.handle_intent(Intent.VOTE, {"id": bots2[0].id if not bots2.is_empty() else -1}, s)
				for f in range(40):
					if vs.result_shown:
						break
					await tree.process_frame
				await _settle(tree)
				n += _check(tag, out)
			Nav.handle_intent(Intent.CONTINUE, {}, s)
		Match.Phase.NIGHT:
			Nav.handle_intent(Intent.CHOOSE_HOUSE, {"house": 0}, s)
		Match.Phase.DOOR:
			var ds := s as DoorScreen
			if ds == null:
				return n
			match ds.role:
				Match.DoorRole.HOST:
					# на медленной машине очередь у двери может быть ещё пустой — тогда никого не впускаем
					var ids: Array[int] = []
					if not ds.seat.queue.is_empty():
						ids.append(ds.seat.queue[0].id)
					Nav.handle_intent(Intent.ADMIT, {"ids": ids}, s)
				Match.DoorRole.GUEST:
					Nav.handle_intent(Intent.PLEA, {"plea": "beg"}, s)
					for f in range(60):
						if ds.result_shown:
							break
						await tree.process_frame
					await _settle(tree)
					n += _check(tag, out)
					Nav.handle_intent(Intent.CONTINUE, {}, s)
				_:
					var none: Array[int] = []
					Nav.handle_intent(Intent.ADMIT, {"ids": none}, s)
		Match.Phase.MORNING:
			var ms := s as MorningScreen
			for f in range(80):
				if ms.revealed:
					break
				await tree.process_frame
			await _settle(tree)
			n += _check(tag, out)
			var entries := 0
			for c: Node in ms.body.get_children():
				if c.has_meta("entry"):
					entries += 1
					if not c.has_meta("loss") and not (c.get_child(0).get_child(0) is Glyph):
						out.append("%s · утро: строка сводки без значка" % tag)
			if entries == 0:
				var overview := ms.body.get_node_or_null("MorningOverview")
				if overview == null or overview.get_child_count() < 2:
					out.append("%s · утро: сводка без карточек" % tag)
			n += 1
			Nav.handle_intent(Intent.CONTINUE, {}, s)
	return n


## Все три режима двери строятся явно — не ждём, пока случайность приведёт к каждому.
static func _check_doors(tag: String, out: PackedStringArray) -> int:
	var m: Match = Game.m
	var bots := m.alive_bots()
	var n := 0
	for role: Match.DoorRole in [Match.DoorRole.HOST, Match.DoorRole.GUEST, Match.DoorRole.ALONE]:
		var seat := Match.Seat.new()
		seat.house = 0
		if role == Match.DoorRole.GUEST:
			seat.host = bots[0]
			seat.queue = [m.player(), bots[1]] as Array[Villager]
		else:
			seat.host = m.player()
			if role == Match.DoorRole.HOST:
				seat.queue = [bots[0], bots[1], bots[2]] as Array[Villager]
		var d := DoorScreen.new()
		d.role = role
		d.seat = seat
		for g: Villager in seat.queue:
			d.pleas[g.id] = "Открой, тут холодно и кто-то ходит за забором, слышишь?"
		Nav.show(d)
		await _settle(Nav.get_tree())
		n += _check(tag, out)
		# до первого действия — не больше двух строк текста; пояснения — под «Подробнее»
		var lines := _reading_lines(d)
		if lines > 2:
			out.append("%s · дверь %s: до первого действия %d строк текста" % [tag, d.screen_id(), lines])
			if OS.get_environment("LAYOUT_DEBUG") != "":
				for root: Control in [d.body, d.footer]:
					for c: Control in _controls(root):
						if c is Label and c.is_visible_in_tree():
							print("   строка×%d «%s» w=%d" % [(c as Label).get_visible_line_count(), (c as Label).text.left(50), int(c.size.x)])
		var more := _more_text(d)
		if more.length() < 20:
			out.append("%s · дверь %s: в «Подробнее» пусто" % [tag, d.screen_id()])
		n += 2
	return n


## Строки текста, которые надо прочитать до действия: подписи в теле экрана и подвале,
## кроме надписей на кнопках и карточек стучащих (карточка — сама кнопка выбора).
static func _reading_lines(s: Screen) -> int:
	var total := 0
	for root: Control in [s.body, s.footer]:
		for c: Control in _controls(root):
			if not (c is Label) or not c.is_visible_in_tree():
				continue
			var skip := false
			var p := c.get_parent()
			while p != null and p != root:
				if p is Button or p.has_meta("action"):
					skip = true
					break
				p = p.get_parent()
			if not skip:
				total += maxi(1, (c as Label).get_visible_line_count())
	return total


## Ширина того, что нельзя разорвать при переносе: слово целиком, а в китайском, японском и корейском тексте
## (пробелов нет, перенос возможен между знаками) самый широкий знак.
static func _unbreakable_width(word: String, f: Font, fs: int) -> float:
	var cjk := false
	for i in range(word.length()):
		if word.unicode_at(i) >= 0x2E80:
			cjk = true
			break
	if not cjk:
		return f.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var widest := 0.0
	for i in range(word.length()):
		widest = maxf(widest, f.get_string_size(word[i], HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	return widest


static func _check(tag: String, out: PackedStringArray) -> int:
	var vp := Nav.frame.get_viewport_rect().size
	var s: Screen = Nav.host.current
	if s == null:
		out.append("%s: нет текущего экрана" % tag)
		return 1
	var w := "%s · %s" % [tag, s.screen_id()]
	if not _near(Nav.frame.size, vp):
		out.append("%s: SafeFrame %s, а экран %s" % [w, Nav.frame.size, vp])
	if Nav.host.size.x < 300.0 or Nav.host.size.y < vp.y * 0.8:
		out.append("%s: область экранов слишком мала: %s" % [w, Nav.host.size])
	if not _near(s.size, Nav.host.size):
		out.append("%s: экран %s не растянут на область %s" % [w, s.size, Nav.host.size])
	if s.footer.get_child_count() > 0 and s.size.y > 0.0:
		var unused := s.get_global_rect().end.y - s.footer.get_global_rect().end.y
		if unused > maxf(48.0 * ThemeFactory.text_scale, s.size.y * 0.05):
			out.append("%s: под нижними кнопками пустует %d px" % [w, int(unused)])
	# самый крупный текст (116%) на самом узком телефоне (меньше 480 ед., iPhone SE 2016): кнопки дня встают столбиком и занимают
	# полэкрана. Здесь дневной экран проверяется на выход за край, но не на долю содержимого (docs/known-issues.md).
	var cramped_day := s is DayScreen and ThemeFactory.text_scale >= 1.15 and vp.x < 480.0
	if s.scroll.size.y < maxf(56.0, vp.y * s.min_content_ratio()) and not cramped_day:
		out.append("%s: под содержимое всего %d px из %d" % [w, int(s.scroll.size.y), int(vp.y)])
		if OS.get_environment("LAYOUT_DEBUG") != "" and s.chrome != null:
			# из чего сложилась высота экрана: шапка, поле, содержимое, подвал (размер/минимум)
			var parts: Array[String] = []
			for c: Node in s.chrome.get_children():
				parts.append("%s %d/%d" % [c.get_class(), (c as Control).size.y, (c as Control).get_combined_minimum_size().y])
			print("  разбор высоты %s: экран %d, %s" % [w, int(Nav.host.size.y), " | ".join(parts)])
	# поле дня ≥ 44% экрана; на низком телефоне (меньше 1000 ед.) или при крупном тексте оно уступает место кнопкам, но не меньше 29%
	var day_floor := 0.44 if vp.y >= 1000.0 and ThemeFactory.text_scale < 1.15 else 0.29
	if s is DayScreen and s.field_rect_local().size.y < Nav.host.size.y * day_floor:
		out.append("%s: поле дня %d px — меньше %d%% экрана (%d)" % [w, int(s.field_rect_local().size.y), int(day_floor * 100), int(Nav.host.size.y)])
	var ins := Nav.frame.insets
	var safe := Rect2(ins.x, ins.y, vp.x - ins.x - ins.z, vp.y - ins.y - ins.w)
	var hr := Nav.host.get_global_rect()
	if hr.position.y < safe.position.y - 1.0 or hr.end.y > safe.end.y + 1.0:
		out.append("%s: интерфейс заходит под вырез или жестовую панель (%d…%d, безопасно %d…%d)" % [
			w, int(hr.position.y), int(hr.end.y), int(safe.position.y), int(safe.end.y)])
	if s.field_ratio() > 0.0 and s.door_open() < 0.0:
		var fld := s.field_rect_local()
		fld.position += Nav.host.global_position
		var band := Nav.village.band_global_rect()
		if OS.get_environment("LAYOUT_DEBUG") != "" and s is DayScreen:
			var day := s as DayScreen
			var hud := day.field_hud_panel.get_global_rect() if is_instance_valid(day.field_hud_panel) else Rect2()
			var day_unused := day.get_global_rect().end.y - day.footer.get_global_rect().end.y
			print("  день: экран=%s поле=%s камера_отступ=%.1f карта=%s hud=%s footer=%s пусто=%.1f" % [
				Nav.host.size, fld, day.field_camera_inset(), band, hud, day.footer.get_global_rect(), day_unused])
		if fld.size.y < vp.y * 0.18:
			out.append("%s: поле схлопнуто (%d px)" % [w, int(fld.size.y)])
		if Nav.village.modulate.a < 0.9:
			out.append("%s: посёлок не виден" % w)
		# Камера кадрирует видимую часть поля над плавающим HUD. Проверяем полосу относительно этой области.
		var camera_fld := fld
		camera_fld.size.y = maxf(1.0, fld.size.y - s.field_camera_inset())
		var extra := camera_fld.size.y - band.size.y
		var want_top := camera_fld.position.y + maxf(0.0, extra) * VillageView.SKY_SHARE
		# днём полоса может сидеть ниже: кадр оставляет над головами место под реплики (VillageView.BUBBLE_HEADROOM)
		var misplaced := band.position.y < want_top - 3.0 if s is DayScreen else absf(band.position.y - want_top) > 3.0
		if extra >= 0.0 and misplaced:
			out.append("%s: посёлок не на своём месте в поле (верх %d, ждали %d)" % [w, int(band.position.y), int(want_top)])
		if extra >= -1.0 and (band.position.y < camera_fld.position.y - 1.0 or band.end.y > camera_fld.end.y + 1.0):
			out.append("%s: полоса с домами вылезает из поля" % w)
		if band.size.y > camera_fld.size.y + 3.0:
			out.append("%s: дома не влезают в видимое поле (%d > %d)" % [w, int(band.size.y), int(camera_fld.size.y)])
		var has_menu_art := s is MenuScreen and s.find_child("MenuBackdrop0", true, false) != null
		# посёлок в ширину 720 ед.: на экране уже 720 он по ширине не больше vp.x / 720, поэтому порог 80% берётся от этого
		var min_scale := minf(MIN_FIELD_SCALE, 0.75 * vp.x / VillageView.LOGICAL.x)
		if Nav.village.scale.x < min_scale and not has_menu_art:
			out.append("%s: дома мельче %d%% от задуманного (масштаб %.2f)" % [w, int(min_scale * 100), Nav.village.scale.x])
		var zoomed := s.field_zoom() > 1.0
		var me_f: VillagerFigure = Nav.village.crowd.figures.get(0)
		if not zoomed and absf(band.get_center().x - vp.x * 0.5) > 2.0:
			out.append("%s: посёлок не по центру по горизонтали" % w)
		if zoomed:
			# день: камера приближена и смотрит на игрока; посёлок шире экрана, но без пустых краёв
			var left_edge: float = Nav.village.to_global(Vector2(0, 0)).x
			var right_edge: float = Nav.village.to_global(Vector2(VillageView.LOGICAL.x, 0)).x
			# если полоса с домами уже занимает всё поле по высоте, приблизить камеру нельзя: края остаются пустыми
			var height_limited: bool = Nav.village.scale.x * VillageView.BAND.size.y >= fld.size.y - 3.0
			if (left_edge > 20.0 * Nav.village.scale.x + 1.0 or right_edge < vp.x - 20.0 * Nav.village.scale.x - 1.0) and not cramped_day and not height_limited:
				out.append("%s: камера дня ушла за край посёлка (%d…%d, масштаб %.2f, поле %d px)" % [w, int(left_edge), int(right_edge), Nav.village.scale.x, int(fld.size.y)])
			if me_f != null:
				var mx: float = me_f.get_global_transform_with_canvas().origin.x
				if mx < vp.x * 0.2 or mx > vp.x * 0.8:
					out.append("%s: днём игрок не в середине кадра (x=%d)" % [w, int(mx)])

		field_scales.append(Nav.village.scale.x)
		if not OS.get_environment("LAYOUT_PRINT").is_empty():
			print("поле: %s, экран %dx%d ед., поле %dx%d, масштаб посёлка %.2f" % [w, int(vp.x), int(vp.y), int(fld.size.x), int(fld.size.y), Nav.village.scale.x])
		if absf(Nav.scrim.top - fld.end.y) > 3.0:
			out.append("%s: затемнение не у нижнего края поля (%d vs %d)" % [w, int(Nav.scrim.top), int(fld.end.y)])
		if absf(Nav.scrim.field_top - fld.position.y) > 3.0:
			out.append("%s: маска верхнего края ушла от поля (%d vs %d)" % [w, int(Nav.scrim.field_top), int(fld.position.y)])
		for f: VillagerFigure in Nav.village.crowd.figures.values():
			if not f.visible or f.state == VillagerFigure.State.GONE:
				continue
			var gp := f.get_global_transform_with_canvas().origin
			var half := 16.0 * Nav.village.scale.x
			if zoomed:
				# днём край кадра — не край посёлка: житель обязан стоять внутри посёлка,
				# а игрок — целиком на экране
				if f.position.x < VillageView.SAFE_X.x - 1.0 or f.position.x > VillageView.SAFE_X.y + 1.0:
					out.append("%s: житель %s вне посёлка (x=%d)" % [w, f.who, int(f.position.x)])
				if f.is_player and (gp.x - half < -1.0 or gp.x + half > vp.x + 1.0):
					out.append("%s: игрок за краем экрана (x=%d)" % [w, int(gp.x)])
			elif gp.x - half < -1.0 or gp.x + half > vp.x + 1.0:
				out.append("%s: житель %s за краем экрана (x=%d)" % [w, f.who, int(gp.x)])
	elif Nav.village.modulate.a > 0.05:
		out.append("%s: посёлок виден там, где должен быть скрыт" % w)
	if s.hint != null and is_instance_valid(s.hint):
		var hr2 := s.hint.card_rect_global()
		if hr2.position.y < -1.0 or hr2.end.y > vp.y + 1.0 or hr2.position.x < -1.0 or hr2.end.x > vp.x + 1.0:
			out.append("%s: подсказка за краем экрана (%s)" % [w, hr2])
		if hr2.size.y > vp.y * 0.4:
			out.append("%s: подсказка высотой %d px — больше 40%% экрана" % [w, int(hr2.size.y)])
	var fr := s.footer.get_global_rect()
	if fr.end.y > vp.y + 1.0:
		out.append("%s: нижние кнопки уходят за экран (%d > %d)" % [w, int(fr.end.y), int(vp.y)])
	for c: Control in _controls(s):
		if not c.is_visible_in_tree() or _is_fullscreen_scrim(c):
			continue
		var r := c.get_global_rect()
		if r.position.x < -1.0 or r.end.x > vp.x + 1.0:
			out.append("%s: %s вылезает за край по ширине (%d…%d из %d)" % [
				w, _label_of(c), int(r.position.x), int(r.end.x), int(vp.x)])
		if c is BaseButton and r.size.y < MIN_TOUCH - 0.5:
			out.append("%s: кнопка «%s» высотой %d px — меньше 48 dp" % [w, _label_of(c), int(r.size.y)])
		if c is Button and (c as Button).text != "":
			var b := c as Button
			var f := b.get_theme_font("font")
			var fs := b.get_theme_font_size("font_size")
			var sb := b.get_theme_stylebox("normal")
			var pad := sb.get_margin(SIDE_LEFT) + sb.get_margin(SIDE_RIGHT)
			var need := f.get_multiline_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x + pad
			if b.autowrap_mode != TextServer.AUTOWRAP_OFF:
				# перенос по словам: влезть должно самое длинное слово, а по высоте — все строки
				need = 0.0
				for word: String in b.text.replace("\n", " ").split(" ", false):
					need = maxf(need, _unbreakable_width(word, f, fs) + pad)
				var tall := f.get_multiline_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - pad, fs).y
				if r.size.y + 1.0 < tall:
					out.append("%s: перенесённый текст не влезает в кнопку по высоте: «%s»" % [w, b.text.replace("\n", " ").left(30)])
			if r.size.x + 1.0 < need:
				out.append("%s: текст на кнопке обрезан: «%s» (%d px из нужных %d)" % [w, b.text.replace("\n", " ").left(30), int(r.size.x), int(need)])
	return 1


## Скримы намеренно выходят за область безопасной зоны, чтобы затемнить весь дисплей.
static func _is_fullscreen_scrim(c: Control) -> bool:
	return c is ColorRect and c.offset_left <= -1000.0 and c.offset_top <= -1000.0 \
		and c.offset_right >= 1000.0 and c.offset_bottom >= 1000.0


static func _check_sheet(sheet: ActionSheet, tag: String, out: PackedStringArray) -> int:
	var w := "%s · шторка выбора" % tag
	var screen_rect := (sheet.get_parent() as Control).get_global_rect()
	var panel: PanelContainer = null
	for c: Node in sheet.get_children():
		if c is PanelContainer:
			panel = c
	if panel == null:
		out.append("%s: панель шторки не найдена" % w)
		return 1
	var r := panel.get_global_rect()
	if absf(r.end.y - screen_rect.end.y) > 2.0:
		out.append("%s: шторка не у нижнего края (низ %d, экран до %d)" % [w, int(r.end.y), int(screen_rect.end.y)])
	if absf(r.size.x - screen_rect.size.x) > 2.0:
		out.append("%s: шторка не во всю ширину (%d из %d)" % [w, int(r.size.x), int(screen_rect.size.x)])
	if r.size.y < MIN_TOUCH * 3.0:
		out.append("%s: шторка схлопнута (%d px)" % [w, int(r.size.y)])
	return 1


## Кампания (Task 58, 59, 63): главы, состав и погибшие насовсем, цели и звёзды, старт новичка со стука.
static func _campaign_checks(tree: SceneTree, fails: PackedStringArray) -> int:
	var ok := 0
	var games_before := int(Save.stats["games"])
	Save.campaign_reset()
	var catalog_ok := true
	var catalog_errors := PackedStringArray()
	var places: Dictionary = {}
	var structures: Dictionary = {}
	var map_signatures: Dictionary = {}
	var season_by_act := ["", "summer", "autumn", "winter", "spring"]
	for chapter_id: String in Campaign.ORDER:
		var chapter_data := Campaign.chapter(chapter_id)
		var world: Dictionary = chapter_data.get("world", {})
		var map_id := String(chapter_data.get("map", "default"))
		var act_id := int(chapter_id.substr(1, 1))
		var buildings: Array = world.get("structures", [])
		if world.is_empty():
			catalog_errors.append("%s: нет профиля" % chapter_id)
		if act_id != int(chapter_data.get("act", -1)) or String(world.get("season", "")) != season_by_act[clampi(act_id, 0, season_by_act.size() - 1)]:
			catalog_errors.append("%s: акт или сезон" % chapter_id)
		var landmarks := ["snow_bell_tower", "crypt_entry_winter"] if chapter_id == "a3c2" else []
		if String(world.get("base_map", "")) != map_id or buildings.size() + landmarks.size() != 5:
			catalog_errors.append("%s: карта или пять построек" % chapter_id)
		if String(world.get("location_id", "")).is_empty():
			catalog_errors.append("%s: нет id места" % chapter_id)
		places[String(world.get("location_id", ""))] = true
		for building: Dictionary in buildings:
			structures[String(building.get("id", ""))] = true
		var visuals: Dictionary = world.get("visuals", {})
		for path_key: String in ["ground_day", "ground_night", "sky_day", "sky_dusk", "sky_night", "treeline_day", "treeline_night"]:
			var visual_path := String(visuals.get(path_key, ""))
			if visual_path.is_empty() or not ResourceLoader.exists(visual_path):
				catalog_errors.append("%s: ресурс %s" % [chapter_id, path_key])
		var audio: Dictionary = world.get("audio", {})
		for path_key: String in ["music_day", "music_night", "ambience_day", "ambience_night"]:
			var audio_path := String(audio.get(path_key, ""))
			if audio_path.is_empty() or not ResourceLoader.exists(audio_path):
				catalog_errors.append("%s: ресурс звука %s" % [chapter_id, path_key])
		var base := load(Campaign.MAPS.get(map_id, "")) as VillageDef
		var base_pos := base.shelters[0].pos if base != null and not base.shelters.is_empty() else Vector2(-1, -1)
		var village := Campaign.village_for_chapter(chapter_id)
		if village == null:
			catalog_errors.append("%s: карта не создана" % chapter_id)
		else:
			for art_id: String in landmarks:
				if not village.decor.any(func(h: HouseDef) -> bool: return h.art == art_id) or not ResourceLoader.exists("res://assets/village/realistic/maps/%s_day.png" % art_id):
					catalog_errors.append("%s: потеряна постройка %s" % [chapter_id, art_id])
				else:
					structures[art_id] = true
			if village.presentation_id != String(world.get("location_id", "")) or village.shelters.size() != buildings.size():
				catalog_errors.append("%s: карта не связана с локацией или потеряла убежища" % chapter_id)
			for i in range(mini(buildings.size(), village.shelters.size())):
				var building: Variant = buildings[i]
				if building is Dictionary and not String(building.get("art", "")).is_empty():
					var building_art := String(building.get("art", ""))
					if village.shelters[i].art != building_art or not ResourceLoader.exists("res://assets/village/realistic/maps/%s_day.png" % building_art):
						catalog_errors.append("%s: здание %s не подключено к карте" % [chapter_id, building_art])
			if base != null and not base.shelters.is_empty() and base.shelters[0].pos != base_pos:
				catalog_errors.append("%s: изменился исходный ресурс карты" % chapter_id)
			var signature := map_id + ":" + village.ground
			for house: HouseDef in village.shelters:
				signature += "|%s,%s" % [house.pos.x, house.pos.y]
			for prop: Dictionary in village.props:
				var prop_id := String(prop.get("id", ""))
				signature += "|%s@%s" % [prop_id, prop.get("pos", Vector2.ZERO)]
				if prop_id.is_empty() or not ResourceLoader.exists("res://assets/village/%s.png" % prop_id):
					catalog_errors.append("%s: нет картинки реквизита %s" % [chapter_id, prop_id])
			map_signatures[signature] = true
	if places.size() != Campaign.ORDER.size():
		catalog_errors.append("%d уникальных локаций из %d" % [places.size(), Campaign.ORDER.size()])
	if structures.size() != 60:
		catalog_errors.append("%d уникальных построек из 60" % structures.size())
	if map_signatures.size() != Campaign.ORDER.size():
		catalog_errors.append("%d уникальных карт поля из %d" % [map_signatures.size(), Campaign.ORDER.size()])
	catalog_ok = catalog_errors.is_empty()
	ok += _expect(fails, catalog_ok, "каталог глав: " + "; ".join(catalog_errors))
	# состав: первые трое — постоянные жители, погибшие в пройденной главе не приходят
	var c1 := Campaign.cast("a1c1")
	ok += _expect(fails, c1.size() == 4 and c1.has(0) and c1.has(1) and c1.has(2), "в первой главе не те жители: %s" % [c1])
	var cfg2 := Campaign.config("a1c2")
	ok += _expect(fails, cfg2.players == int(Campaign.chapter("a1c2").players) and cfg2.monsters == 1 and cfg2.player_always_human, "условия второй главы не применились")
	ok += _expect(fails, Campaign.unlocked("a1c1") and not Campaign.unlocked("a1c2"), "вторая глава открыта раньше первой")

	# новичок: «Играть» — сразу первая глава, и через несколько секунд стучат в дверь
	Save.stats["games"] = 0
	Nav.show_menu()
	await _settle(tree)
	var t0 := Time.get_ticks_msec()
	Nav.handle_intent(Intent.START, {}, Nav.host.current)
	await _settle(tree)
	if Nav.host.current is HowToScreen:
		Nav.handle_intent(Intent.HOWTO_DONE, {"play": true}, Nav.host.current)
		await _settle(tree)
	var ds := Nav.host.current as DoorScreen
	var knock_ok := ds != null and ds.role == Match.DoorRole.HOST and not ds.seat.knockers().is_empty()
	if knock_ok:
		var humans := 0                      # через раз один из двоих — упырь, но сытый (TASK-013)
		for v: Villager in ds.seat.knockers():
			humans += 0 if v.is_upyr else 1
			knock_ok = knock_ok and (not v.is_upyr or v.fed)
		knock_ok = knock_ok and humans >= 1
	ok += _expect(fails, knock_ok and String(Game.chapter.get("id", "")) == "a1c1", "новичок после «Играть» не у двери со стуком (%s)" % [Nav.host.current])
	ok += _expect(fails, Nav.village._ground_is_composite and Nav.village._backdrop.visible and not Nav.village._forest.visible,
		"составная карта не закрывает горизонт или рисует второй лес")
	ok += _expect(fails, Time.get_ticks_msec() - t0 < 10000, "до стука дольше 10 секунд")
	ok += _expect(fails, Nav.village.crowd.figures.size() == Game.m.villagers.size(), "глава со стука началась без жителей на поле")
	if ds != null:
		var first: Array[int] = [ds.seat.knockers()[0].id]
		ds._finish_host(first)
		await _settle(tree)
	var mo := Nav.host.current
	ok += _expect(fails, mo is MorningScreen and mo.find_child("Goals", true, false) != null, "после первой ночи не видно целей главы")
	ok += _expect(fails, Game.m.player().alive, "игрок погиб в первую ночь стартовой главы")
	ok += _expect(fails, Campaign.goal_done(Game.m, "admit_night1"), "впустил в первую ночь, а цель не засчитана")

	# итог главы: пройдена — звёзды, погибшие насовсем, следующая открыта
	var m := Game.m
	var lost_bot: Villager = m.alive_bots()[0]
	lost_bot.alive = false
	m.winner = Match.Team.PEOPLE
	var res := Campaign.finish(m, Game.chapter)
	ok += _expect(fails, bool(res.passed) and int(res.stars) >= 2 and Save.campaign_stars.has("a1c1") and Save.campaign_dead.has(lost_bot.story_id),
		"пройденная глава не записалась: %s" % [res])
	ok += _expect(fails, Campaign.unlocked("a1c2") and not Campaign.cast("a1c2").has(lost_bot.story_id), "погибший пришёл в следующую главу")
	Game.chapter_result = res
	m.phase = Match.Phase.OVER
	Nav.show(EndScreen.new())
	await _settle(tree)
	var nxt := Nav.host.current.find_child("ChapterNext", true, false) as Button
	ok += _expect(fails, Nav.host.current.find_child("ChapterResult", true, false) != null and nxt != null and nxt.text.contains(L.t("camp.a1c2.title")),
		"в конце главы нет итога или кнопки следующей главы")
	var result_menu := Nav.host.current.find_child("ResultMainMenu", true, false) as Button
	ok += _expect(fails, result_menu != null and result_menu.is_visible_in_tree() and result_menu.text == L.t("quit.leave"),
		"на экране результата главы нет явного выхода в главное меню")
	# не пройдена — «Ещё раз», погибшие не записываются
	var dead_before := Save.campaign_dead.size()
	m.winner = Match.Team.UPYRI
	var fail_res := Campaign.finish(m, Campaign.chapter("a1c3"))
	ok += _expect(fails, not bool(fail_res.passed) and Save.campaign_dead.size() == dead_before and not Save.campaign_stars.has("a1c3"),
		"проваленная глава записала погибших или звёзды")
	var end_probe := EndScreen.new()
	end_probe.m = m
	var failed_card := end_probe.chapter_card({"passed": false, "id": "a1c3", "stars": 0, "goals": [], "lost": []}, true)
	var failed_rule := failed_card.find_child("ChapterFailureRule", true, false) as Label
	ok += _expect(fails, failed_rule != null and failed_rule.text == L.t("camp.failed_rule"),
		"итог главы не объясняет, что для прохождения нужна основная цель")
	var passed_card := end_probe.chapter_card({"passed": true, "id": "a1c3", "stars": 0, "goals": [], "lost": []}, true)
	ok += _expect(fails, passed_card.find_child("ChapterFailureRule", true, false) == null,
		"пояснение о провале показано после пройденной главы")
	failed_card.free()
	passed_card.free()
	end_probe.free()
	# повтор пройденной главы: звёзды не падают, погибшие, память и отношения не меняются, состав как при первом заходе
	var stars_a1c1 := int(Save.campaign_stars.get("a1c1", 0))
	var memory_before := str(Save.campaign_memory)
	var lost_in_before := str(Save.campaign_lost_in)
	var bonds_before := str(Save.campaign_bonds)
	var second_dead: Villager = m.alive_bots()[0]
	second_dead.alive = false
	m.winner = Match.Team.PEOPLE
	var rep := Campaign.finish(m, Campaign.chapter("a1c1"))
	ok += _expect(fails, bool(rep.passed) and bool(rep.replay) and Save.campaign_dead.size() == dead_before and not Save.campaign_dead.has(second_dead.story_id)
		and int(Save.campaign_stars["a1c1"]) >= stars_a1c1 and str(Save.campaign_memory) == memory_before and str(Save.campaign_lost_in) == lost_in_before
		and str(Save.campaign_bonds) == bonds_before,
		"повтор пройденной главы изменил историю посёлка: %s" % [rep])
	ok += _expect(fails, Campaign.cast("a1c1").has(lost_bot.story_id) and not Campaign.cast("a1c2").has(lost_bot.story_id),
		"состав повтора первой главы не такой, как при первом заходе")
	second_dead.alive = true
	Game.chapter_result = rep
	m.phase = Match.Phase.OVER
	Nav.show(EndScreen.new())
	await _settle(tree)
	var rep_note := Nav.host.current.find_child("ReplayNote", true, false)
	ok += _expect(fails, rep_note != null and not _all_text(rep_note).contains("{") and Nav.host.current.find_child("Stars", true, false) != null,
		"после повтора главы нет пометки, что историю он не меняет")
	Game.chapter_result = res
	Nav.show(EndScreen.new())
	await _settle(tree)
	nxt = Nav.host.current.find_child("ChapterNext", true, false) as Button

	# вторая глава: сцена главы с текстом главы и целями
	if nxt != null:
		nxt.pressed.emit()
		await _settle(tree)
	var ps := Nav.host.current as PrologueScreen
	ok += _expect(fails, ps != null and String(Game.chapter.get("id", "")) == "a1c2" and not ps._beat_text.text.is_empty()
		and ps._cast.find_child("Goals", true, false) != null,
		"вторая глава началась без своей сцены и целей")
	ok += _expect(fails, ps != null and ps._cast.find_child("CampaignContext", true, false) != null
		and not (ps._cast.find_child("ChapterRole", true, false) as Control).visible
		and not (ps._cast.find_child("RandomRoleTitle", true, false) as Control).visible
		and not (ps._cast.find_child("RandomRoleStory", true, false) as Control).visible
		and ps._cast.find_child("LobbyFacts", true, false) != null
		and not (ps._cast.find_child("LobbyFacts", true, false) as Control).visible
		and _all_text(ps).contains(L.t("camp.a1c2.title"))
		and (ps._cast.find_child("CampaignContext", true, false) as Control).visible,
		"пролог продолжения кампании назначает случайную роль или скрывает описание главы")
	var chapter2_intro := L.t("camp.a1c2.desc")
	ok += _expect(fails, chapter2_intro.contains("Горелом Починке")
		and chapter2_intro.contains("солдат и вдова")
		and chapter2_intro.contains("третьей ночи")
		and chapter2_intro.contains("Туман глушит колокол")
		and chapter2_intro.contains("вернись в убежище до темноты")
		and chapter2_intro.contains("проверяй гостей у двери"),
		"вступление главы «Туман» не объясняет место, цель, срок и безопасный порядок действий")
	ok += _expect(fails, Game.m.force_event == Match.Event.FOG and Game.m.villagers.size() == int(Campaign.chapter("a1c2").players), "во второй главе нет тумана или не тот состав")

	# экран глав: открытая и закрытая глава, акты «скоро», память о погибших, концовка акта
	Nav.show_campaign()
	await _settle(tree)
	var cs := Nav.host.current
	var b1 := cs.find_child("Chapter_a1c1", true, false) as Button
	var b3 := cs.find_child("Chapter_a1c3", true, false) as Button
	ok += _expect(fails, b1 != null and not b1.disabled and b3 != null and b3.disabled and cs.find_child("Soon_4", true, false) == null and cs.find_child("Chapter_a4c3", true, false) != null and cs.find_child("Chapter_a2c1", true, false) != null
		and cs.find_child("Fallen", true, false) != null and cs.field_spacer == null
		and cs.find_child("Replay_a1c1", true, false) is Button and cs.find_child("Replay_a1c3", true, false) == null
		and cs.find_child("CampaignMap", true, false) != null and cs.find_child("ChapterArt_a1c1", true, false) != null,
		"экран глав: отсутствуют история глав, карта или состояние прохождения")
	var chapter_art_ok := true
	for chapter_id: String in Campaign.ORDER:
		var chapter_image := cs.find_child("ChapterArt_" + chapter_id, true, false) as TextureRect
		var expected_image: Texture2D = Campaign.art(chapter_id)
		if Campaign.unlocked(chapter_id):
			chapter_art_ok = chapter_art_ok and chapter_image != null and expected_image != null and chapter_image.texture == expected_image
		else:
			chapter_art_ok = chapter_art_ok and chapter_image == null
	var map_art := cs.find_child("MapArt", true, false) as TextureRect
	chapter_art_ok = chapter_art_ok and map_art != null and map_art.texture != null
	ok += _expect(fails, chapter_art_ok, "экран кампании: отсутствует открытая иллюстрация или виден спойлер закрытой главы")
	var none_lost: Array[int] = []
	Save.record_chapter("a1c2", 3, none_lost)
	Save.record_chapter("a1c3", 1, none_lost)
	Nav.show_campaign()
	await _settle(tree)
	(Nav.host.current as CampaignScreen)._select_act(1)
	await tree.process_frame
	var act_end := Nav.host.current.find_child("ActEnd_1", true, false)
	ok += _expect(fails, act_end != null and not _all_text(act_end).contains("{") and not _all_text(act_end).is_empty(), "после третьей главы нет концовки акта")
	ok += _expect(fails, not _all_text(Nav.host.current).contains("{"), "на экране глав метка подстановки")

	# акт II: своя карта мельницы, свои названия убежищ с падежами, дождь; после главы — снова деревня
	ok += _expect(fails, Campaign.unlocked("a2c1") and Campaign.act_ending(2) != "", "акт II не открылся после акта I")
	Nav.start_chapter("a2c1")
	await _settle(tree)
	var mm := Game.m
	var mill_names := L.houses("houses_mill")
	ok += _expect(fails, mm.village.ground == "ground_mill" and Nav.village.def == mm.village and mm.houses[0] == mill_names[0]
		and Nav.village.titles[0] == mill_names[0] and mm.force_event == Match.Event.RAIN,
		"глава акта II не на карте мельницы")
	ok += _expect(fails, L.fill("{h.in}", {"h": mill_names[1]}) == "Мельничном дворе" and L.fill("{h.of}", {"h": mill_names[2]}) == "Скита",
		"у убежищ мельницы нет падежей")
	Nav.show_menu()
	await _settle(tree)
	ok += _expect(fails, Nav.village.def == Nav.default_village and Nav.village.titles[0] == L.houses()[0], "после главы на мельнице меню осталось на чужой карте")
	ok += _expect(fails, not Campaign.chapter("a2c2").get("guest_roles", "story") == "story" and Campaign.last_of_act("a1c3") and Campaign.last_of_act("a2c3")
		and not Campaign.last_of_act("a2c1"), "акты разбиты неверно")

	# акт III: монастырь со своими убежищами и падежами, туман в первой главе, концовка акта
	var no_lost: Array[int] = []
	for cid: String in ["a2c1", "a2c2", "a2c3"]:
		Save.record_chapter(cid, 1, no_lost)
	ok += _expect(fails, Campaign.unlocked("a3c1") and not Campaign.unlocked("a3c2"), "акт III не открылся после акта II")
	Nav.start_chapter("a3c1")
	await _settle(tree)
	var mon := L.houses("houses_monastery")
	ok += _expect(fails, Game.m.village.houses_key == "houses_monastery" and Nav.village.titles[0] == mon[0] and Game.m.houses[0] == mon[0]
		and Game.m.force_event == Match.Event.FOG, "глава акта III не в монастыре")
	ok += _expect(fails, L.fill("{h.in}", {"h": mon[3]}) == "Крипте" and String(Campaign.chapter("a3c2").get("event", "")) == "quiet"
		and Campaign.last_of_act("a3c3") and not Campaign.last_of_act("a3c1") and Campaign.act_ending_id(3).begins_with("act3_")
		and Campaign.act_ending(3) != "", "акт III собран неверно")
	# рассказчик главы: на второй странице сцены портрет и имя брата Игната
	Nav.start_chapter("a3c1")
	await _frames(tree, 4)
	var pro := Nav.host.current
	var narr: Control = null
	if pro is PrologueScreen:
		(pro as PrologueScreen)._advance()
		await _frames(tree, 2)
		narr = pro.find_child("Narrator", true, false) as Control
	ok += _expect(fails, narr != null and narr.visible and _all_text(narr).contains(L.t("narr.ignat")), "в главе акта III нет рассказчика (%s)" % pro.screen_id())
	await _settle(tree)
	Nav.show_menu()
	await _settle(tree)

	# акт IV и финал сезона: станция, свои убежища, состав главы не больше живых жителей кампании
	for cid: String in ["a3c1", "a3c2", "a3c3"]:
		Save.record_chapter(cid, 1, no_lost)
	ok += _expect(fails, Campaign.unlocked("a4c1") and not Campaign.unlocked("a4c2"), "акт IV не открылся после акта III")
	Nav.start_chapter("a4c1")
	await _settle(tree)
	var st := L.houses("houses_station")
	ok += _expect(fails, Game.m.village.houses_key == "houses_station" and Nav.village.titles[0] == st[0] and Game.m.force_event == Match.Event.RAIN,
		"глава акта IV не на станции")
	Nav.show_menu()
	await _settle(tree)
	var fin_end := Campaign.act_ending(4)
	ok += _expect(fails, L.fill("{h.in}", {"h": st[1]}) == "Водокачке" and Campaign.last_of_act("a4c3") and Campaign.next_of("a4c3") == ""
		and Campaign.act_ending_id(4).begins_with("act4_") and fin_end != "" and not fin_end.contains("{"), "финал сезона собран неверно")
	var saved_dead := Save.campaign_dead.duplicate()
	for i in range(3, L.names().size()):
		if not Save.campaign_dead.has(i):
			Save.campaign_dead.append(i)
	ok += _expect(fails, Campaign.config("a4c3").players == Campaign.MIN_PLAYERS and Campaign.cast("a4c3").size() <= 3,
		"погибшие насовсем возвращаются в главу: жителей %d" % Campaign.config("a4c3").players)
	Save.campaign_dead = saved_dead

	Save.campaign_reset()
	Save.stats["games"] = games_before
	Save.flush()
	return ok


## Гости (Task 60), объём реплик (Task 52), опыт и Книга посёлка (Task 62).
static func _guests_progress_checks(tree: SceneTree, fails: PackedStringArray) -> int:
	var ok := 0
	var c := (load("res://config/balance_7.tres") as GameConfig).duplicate() as GameConfig
	# 52: реплик по-русски не меньше 600 вместе с общим банком; у каждого характера свой голос в 16 ситуациях
	var common := 0
	for k: String in L.gram().d():
		if k.begins_with("ph."):
			common += L.arr(k).size()
	ok += _expect(fails, Voices.total() + common >= 600, "реплик меньше 600: %d" % (Voices.total() + common))
	# гость по сюжету кампании: торговец — упырь, упырей столько же, сколько задано; родни у гостя нет
	var mg := Match.new()
	mg.guests = PackedStringArray(["merchant", "soldier"])
	mg.guest_roles_fixed = true
	mg.start(c, 4242)
	var merchant: Villager = null
	var soldier: Villager = null
	var upyri := 0
	for v: Villager in mg.villagers:
		if v.guest_id == "merchant": merchant = v
		if v.guest_id == "soldier": soldier = v
		if v.is_upyr: upyri += 1
	ok += _expect(fails, merchant != null and merchant.is_upyr and soldier != null and not soldier.is_upyr and upyri == c.monsters
		and merchant.name == L.t("guest.merchant.name") and merchant.partner_id < 0 and merchant.family_id < 0,
		"гости кампании: роль, имя или число упырей не те")
	ok += _expect(fails, not SocialContent.person_title(merchant).contains("{") and SocialContent.story(merchant.story_id, merchant) == Guests.story(merchant),
		"у гостя чужая биография")
	var gs_ok := true
	for gid: String in Guests.IDS:
		var gsid := VillagerFigure.guest_sprite(gid)
		gs_ok = gs_ok and gsid > 0 and VillagerFigure.folk_tex(gsid) != null
	ok += _expect(fails, gs_ok, "у гостей нет своих картинок")
	var clues_ok := true
	for d in range(1, Guests.REVEAL_DAY + 1):
		mg.day = d
		var cl := Guests.morning_clues(mg)
		clues_ok = clues_ok and cl.size() == 2
		for x: Dictionary in cl:
			clues_ok = clues_ok and not String(x.text).contains("{") and bool(x.reveal) == (d == Guests.REVEAL_DAY)
	mg.day = Guests.REVEAL_DAY
	clues_ok = clues_ok and Guests.clue(merchant, 3) == L.t("guest.merchant.reveal_u", {"who": merchant}) \
		and Guests.clue(soldier, 3) == L.t("guest.soldier.reveal_h", {"who": soldier})
	ok += _expect(fails, clues_ok, "улики гостей по утрам или разгадка не те")
	var dg := Director.new()
	dg.attach(mg)
	var before := dg.susp(merchant.id)
	dg.read_report(NightReport.new())
	ok += _expect(fails, dg.susp(merchant.id) > before, "разгадка упыря-гостя не подняла подозрение")
	ok += _expect(fails, SocialContent.personal_chapter(merchant, 1) == Guests.clue(merchant, 1), "разговор наедине с гостем не даёт улику")
	# утро: карточка гостя
	Nav.start_match()
	await _settle(tree)
	var gm := Game.m
	var gv: Villager = gm.alive_bots()[gm.alive_bots().size() - 1]
	Guests.apply(gm, gv, "widow")
	gm.day = 1
	gm.phase = Match.Phase.MORNING
	gm.report = NightReport.new()
	Nav.show(MorningScreen.new())
	await _settle(tree)
	ok += _expect(fails, Nav.host.current.find_child("Guest_widow", true, false) != null, "утром нет карточки о госте")
	# кампания: гости главы и погибшие гости
	Save.campaign_reset()
	ok += _expect(fails, Array(Campaign.guests("a1c2")) == ["soldier", "widow"], "во второй главе не те гости")
	var none: Array[int] = []
	Save.record_chapter("a1c2", 1, none, PackedStringArray(["widow"]))
	ok += _expect(fails, not Campaign.guests("a1c3").has("widow") and Campaign.fallen().size() == 1, "погибший гость вернулся")
	Save.campaign_reset()

	# 62: опыт, уровень, книга, концовки, достижения
	var keep := [Save.xp, Save.achievements.duplicate(), Save.book.duplicate(), Save.endings.duplicate(), Save.storybook.duplicate()]
	Save.xp = 0
	Save.achievements.clear()
	Save.book.clear()
	Save.endings.clear()
	Save.storybook.clear()
	ok += _expect(fails, Progress.level_of(0) == 1 and Progress.level_of(99) == 1 and Progress.level_of(100) == 2 and not Progress.title(5).is_empty(),
		"уровни посёлка считаются неверно")
	var mp := Match.new()
	mp.start(c, 777)
	mp.day = 3
	mp.winner = Match.Team.PEOPLE
	mp.player().is_upyr = false
	var dead_bot: Villager = mp.alive_bots()[0]
	dead_bot.alive = false
	var pr := Progress.record(mp, {})
	var keys := PackedStringArray()
	for l: Array in pr.lines:
		keys.append(String(l[0]))
	ok += _expect(fails, keys.has("xp.game") and keys.has("xp.nights") and keys.has("xp.win") and int(pr.gained) > 0 and Save.xp == int(pr.gained),
		"опыт за партию не начислен: %s" % [keys])
	ok += _expect(fails, Progress.book_entry("n%d" % dead_bot.story_id)[0] == 1 and Progress.book_entry("n%d" % dead_bot.story_id)[1] == 1
		and Save.endings.has("people") and Save.achievements.has("night1") and (pr.new_ach as PackedStringArray).has("night1"),
		"книга, концовки или достижения не записались")
	var saved_story_key := Progress.story_key(dead_bot)
	Save.remember_story(saved_story_key, 0, false)
	Save.remember_story(saved_story_key, 2, false)
	Save.remember_story(saved_story_key, 1, false)
	var guest_book_ids := PackedStringArray()
	for entry: Array in Progress.book_people():
		guest_book_ids.append(String(entry[0]))
	ok += _expect(fails, Save.storybook.get(saved_story_key, -1) == 2 and guest_book_ids.has("gworker") and guest_book_ids.has("gclerk"),
		"страницы истории не сохраняются по прогрессу или кампанийные гости отсутствуют в книге")
	Game.progress_result = pr
	gm.phase = Match.Phase.OVER
	gm.winner = Match.Team.PEOPLE
	Nav.show(EndScreen.new())
	await _settle(tree)
	ok += _expect(fails, Nav.host.current.find_child("Progress", true, false) != null and Nav.host.current.find_child("Ach_night1", true, false) != null,
		"в итоге партии нет опыта или нового достижения")
	Nav.show_book()
	await _settle(tree)
	var bk := Nav.host.current
	var person := bk.find_child("Person_n%d" % dead_bot.story_id, true, false)
	ok += _expect(fails, bk is BookScreen and person != null and _all_text(person).contains(dead_bot.name)
		and bk.find_child("Ending_people", true, false) != null and bk.find_child("Ach_night1", true, false) != null
		and bk.find_child("Story_%s_2" % saved_story_key, true, false) != null
		and not _all_text(bk).contains("{"), "Книга посёлка: нет жителей, историй, концовок или достижений")
	Save.xp = int(keep[0])
	Save.achievements = keep[1]
	Save.book.assign(keep[2])
	Save.endings = keep[3]
	Save.storybook = keep[4]
	Save.flush()
	Game.progress_result = {}
	return ok


## Весь текст подписей, даже вне дерева сцены (карточка ещё не показана).
static func _all_text_raw(root: Node) -> String:
	var out := PackedStringArray()
	for n: Node in root.find_children("*", "Label", true, false):
		out.append((n as Label).text)
	return "\n".join(out)


static func _controls(root: Node) -> Array[Control]:
	var out: Array[Control] = []
	for c: Node in root.get_children():
		if c is Control:
			out.append(c)
		out.append_array(_controls(c))
	return out


static func _label_of(c: Control) -> String:
	if c is Button:
		return (c as Button).text.left(24)
	if c is Label:
		return "текст «%s»" % (c as Label).text.left(24)
	return c.get_class()


static func _near(a: Vector2, b: Vector2) -> bool:
	return absf(a.x - b.x) <= 1.5 and absf(a.y - b.y) <= 1.5


static func _frames(tree: SceneTree, n: int) -> void:
	for i in range(n):
		await tree.process_frame



# =============================================================
# Жизненный цикл: сворачивание, возврат, «Назад», удержание экрана.
# =============================================================
static func lifecycle() -> void:
	var tree := Nav.get_tree()
	var root := tree.root
	var fails: PackedStringArray = []
	var passed := 0

	Nav.show_menu()
	await _frames(tree, 2)
	passed += _expect(fails, not Game.screen_kept_on, "в меню экран не должен держаться включённым")

	Nav.start_match()
	await _frames(tree, 2)
	passed += _expect(fails, Game.screen_kept_on, "в партии экран должен держаться включённым")
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	Game._feed_gen += 1 # открывающие реплики с вопросом игроку тестируются отдельно
	await _frames(tree, 3)

	# 1. Свернули посреди дня — таймер стоит, вернулись — идёт
	var before := Game.clock.time_left()
	var kept_name := Save.player_name
	Save.player_name = "pause_probe"
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	passed += _expect(fails, _read_name(Save.SETTINGS_PATH) == "pause_probe",
		"сворачивание не записало файл прогресса (в файле «%s»)" % _read_name(Save.SETTINGS_PATH))
	Save.player_name = kept_name
	await tree.create_timer(1.2).timeout
	var during := Game.clock.time_left()
	passed += _expect(fails, absf(before - during) < 0.05,
		"день: таймер шёл, пока игра свёрнута (%.2f → %.2f)" % [before, during])
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	await tree.create_timer(0.7).timeout
	passed += _expect(fails, Game.clock.time_left() < during - 0.3, "день: после возврата таймер не пошёл")

	# 2. Огромная дельта первого кадра после фона не сжигает таймер
	var t := Game.clock.time_left()
	Game.clock._process(120.0)
	passed += _expect(fails, t - Game.clock.time_left() <= PhaseClock.MAX_STEP + 0.01,
		"один кадр съел %.1f с таймера" % (t - Game.clock.time_left()))

	# 3. «Назад» посреди партии — вопрос, таймер стоит; второе «Назад» — закрыть вопрос
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _frames(tree, 3)
	passed += _expect(fails, _sheet(Nav.host.current) != null, "«Назад» посреди партии не спросил «Бросить партию?»")
	var b := Game.clock.time_left()
	await tree.create_timer(0.8).timeout
	passed += _expect(fails, absf(b - Game.clock.time_left()) < 0.05, "таймер шёл, пока открыт вопрос")
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _frames(tree, 3)
	passed += _expect(fails, _sheet(Nav.host.current) == null and Game.active(),
		"второе «Назад» должно закрыть вопрос и оставить партию")
	var b2 := Game.clock.time_left()
	await tree.create_timer(0.6).timeout
	passed += _expect(fails, Game.clock.time_left() < b2 - 0.3, "после закрытия вопроса таймер не пошёл")

	# 4. Свернули посреди двери — таймер двери стоит
	var door_ok := false
	for attempt in range(40):
		Nav.start_match()
		Game.proceed()
		Game.end_day()
		if Game.m.phase == Match.Phase.VOTE:
			Game.vote(-1)
			Game.proceed()
		if Game.m.phase != Match.Phase.NIGHT:
			continue
		Game.choose_house(0)
		await _frames(tree, 2)
		var role := Game.door_role() if Game.m.phase == Match.Phase.DOOR else Match.DoorRole.DEAD
		if role != Match.DoorRole.HOST and role != Match.DoorRole.GUEST:
			continue
		var d0 := Game.clock.time_left()
		root.propagate_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
		await tree.create_timer(1.0).timeout
		passed += _expect(fails, absf(d0 - Game.clock.time_left()) < 0.05 and Game.m.phase == Match.Phase.DOOR,
			"дверь: таймер шёл или дверь закрылась, пока игра свёрнута")
		root.propagate_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
		await tree.create_timer(0.6).timeout
		passed += _expect(fails, Game.clock.time_left() < d0 - 0.3, "дверь: после возврата таймер не пошёл")
		door_ok = true
		break
	passed += _expect(fails, door_ok, "не удалось дойти до двери в роли хозяина или гостя")

	# 5. «Выйти в меню» из вопроса — меню, партия брошена, экран снова гаснет
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _frames(tree, 3)
	var sh := _sheet(Nav.host.current)
	if sh != null:
		sh.close(1)
	await _frames(tree, 3)
	passed += _expect(fails, Nav.host.current is MenuScreen and not Game.active() and not Game.screen_kept_on,
		"«Выйти в меню» должно вернуть в меню, бросить партию и отпустить экран")

	# 6. «Назад» в настройках — сохранить и в меню
	Nav.show_settings()
	await _frames(tree, 2)
	(Nav.host.current as SettingsScreen).haptics = false
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _frames(tree, 3)
	passed += _expect(fails, Nav.host.current is MenuScreen and not Save.haptics,
		"«Назад» в настройках должно сохранить и вернуть в меню")
	Save.set_settings(Save.config, true)

	# 7. Итог партии — экран отпущен; «Назад» — в меню
	Nav.start_match()
	await _frames(tree, 2)
	Game.m.winner = Match.Team.PEOPLE
	Game.m.phase = Match.Phase.MORNING
	Game.m.end_morning()
	await _frames(tree, 3)
	passed += _expect(fails, Nav.host.current is EndScreen and not Game.screen_kept_on,
		"на итоге партии экран должен отпускаться")
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _frames(tree, 3)
	passed += _expect(fails, Nav.host.current is MenuScreen, "«Назад» на итоге должно вернуть в меню")

	# 8. «Назад» в меню — только взводит выход, игра работает
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _frames(tree, 2)
	passed += _expect(fails, Nav._exit_armed and Nav.host.current is MenuScreen,
		"первое «Назад» в меню должно только предупредить о выходе")

	# 9. Ввод своего текста по запросу: поле появляется, текст уходит в чат, «Назад» закрывает
	Nav.start_match()
	await _frames(tree, 2)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	Game._feed_gen += 1
	await _frames(tree, 3)
	var ds := Nav.host.current as DayScreen
	ds._write_flow()
	await _frames(tree, 3)
	var ts: TextSheet = null
	for c: Node in ds.get_children():
		if c is TextSheet:
			ts = c
	passed += _expect(fails, ts != null and ts.field != null, "по кнопке «Написать своё…» не открылось поле ввода")
	if ts != null:
		ts.field.text = "Проверка ввода"
		ts.close(ts.field.text)
		await _frames(tree, 3)
		var last: ChatLine = Game.m.chat[Game.m.chat.size() - 1] if not Game.m.chat.is_empty() else null
		var mine_found := false
		for l: ChatLine in Game.m.chat:
			if l.kind == ChatLine.Kind.MINE and l.text == "Проверка ввода":
				mine_found = true
		passed += _expect(fails, mine_found, "текст из поля ввода не попал в чат")
	ds._write_flow()
	await _frames(tree, 3)
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _frames(tree, 3)
	var still := false
	for c: Node in ds.get_children():
		if c is TextSheet and not c.is_queued_for_deletion():
			still = true
	passed += _expect(fails, not still and Game.active(), "«Назад» должно закрыть поле ввода и оставить партию")

	# 9б. Журнал дня: ряда плашек нет, строка журнала свежая, шторка со всеми репликами
	Nav.start_match()
	await _frames(tree, 2)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	Game._feed_gen += 1
	await _frames(tree, 3)
	var dj := Nav.host.current as DayScreen
	var chips_row := false
	for c: Control in _controls(dj):
		if c is HFlowContainer and c.is_visible_in_tree():
			chips_row = true
	passed += _expect(fails, not chips_row, "на экране дня остался ряд плашек с именами")
	Game.say("Проверка журнала.")
	await _frames(tree, 3)
	passed += _expect(fails, dj.journal_button.text == "Журнал (%d)" % Game.m.chat.size(),
		"счётчик журнала не обновился: «%s»" % dj.journal_button.text)
	dj.journal_button.pressed.emit()
	await _frames(tree, 3)
	var js: JournalSheet = null
	for c: Node in dj.get_children():
		if c is JournalSheet and not c.is_queued_for_deletion():
			js = c
	passed += _expect(fails, js != null and js.list.get_child_count() == Game.m.chat.size(),
		"шторка журнала не открылась или в ней не все реплики")
	root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)
	await _frames(tree, 3)
	var still_js := false
	for c: Node in dj.get_children():
		if c is JournalSheet and not c.is_queued_for_deletion():
			still_js = true
	passed += _expect(fails, not still_js and Game.active(), "«Назад» должно закрыть журнал и оставить партию")

	# 10. Самописец: после аварийного выхода — экран отчёта с последними шагами
	Diag.enabled = true
	Diag.step("проверка самописца")
	Diag.set_running(true)
	Diag.check_previous()
	passed += _expect(fails, Diag.crashed_last_time and Diag.report_text().contains("проверка самописца"),
		"самописец не заметил аварийный выход или потерял шаги")
	Nav.show(CrashScreen.new())
	await _frames(tree, 3)
	passed += _expect(fails, Nav.host.current is CrashScreen, "экран отчёта о вылете не показался")
	Nav.handle_intent(Intent.BACK, {}, Nav.host.current)
	await _frames(tree, 3)
	passed += _expect(fails, Nav.host.current is MenuScreen, "из отчёта о вылете кнопка «Продолжить» должна вести в меню")
	Diag.set_running(false)
	Diag.check_previous()
	passed += _expect(fails, not Diag.crashed_last_time, "после нормального выхода самописец не должен видеть вылет")
	Diag.enabled = false

	# 11. Движок сцен (TASK-012): кадры, выбор в журнал, «Назад», сворачивание
	passed += await PlanTests.scene_engine(tree, fails)

	print("=== жизненный цикл: %d проверок ===" % (passed + fails.size()))
	if fails.is_empty():
		print("ИТОГ: OK — сворачивание, возврат, «Назад» и удержание экрана работают")
		tree.quit(0)
	else:
		for f: String in fails:
			print("  ✗ " + f)
		print("ИТОГ: НАРУШЕНИЙ: %d" % fails.size())
		tree.quit(1)


## Шейдерный материал фигуры без погоды и перекраса фонаря: иней, влага и перекрас на нуле.
static func _fx_clear(figure: VillagerFigure) -> bool:
	var mat := figure._door_rig.material as ShaderMaterial
	if mat == null:
		return true
	return float(mat.get_shader_parameter("frost")) < 0.01 and float(mat.get_shader_parameter("wet")) < 0.01 and float(mat.get_shader_parameter("strength")) < 0.01


static func _expect(fails: PackedStringArray, ok: bool, what: String) -> int:
	if not ok:
		fails.append(what)
		return 0
	return 1


static func _sheet(s: Node) -> ActionSheet:
	if s == null:
		return null
	for c: Node in s.get_children():
		if c is ActionSheet and not (c as ActionSheet).is_queued_for_deletion():
			return c
	return null



# =============================================================
# Игровое поле (Task 4): посёлок на экране, туман движется, 30 fps в покое.
# =============================================================
static func field() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	var v := Nav.village
	Save.set_difficulty("normal")    # всегда обычная партия на 7 жителей, независимо от сохранённых настроек

	var vd := load("res://config/village_default.tres") as VillageDef
	ok += _expect(fails, vd != null and vd.shelters.size() == 5 and vd.decor.size() >= 2 and vd.lamps.size() == 3,
		"ресурс посёлка: ждём 5 убежищ, 2+ фоновых дома, 3 фонаря")
	for i in range(mini(vd.shelters.size(), L.houses().size())):
		ok += _expect(fails, vd.shelters[i].title == L.houses()[i],
			"убежище %d в ресурсе «%s», а в правилах «%s»" % [i, vd.shelters[i].title, L.houses()[i]])

	Nav.show_menu()
	await _settle(tree)
	var menu_screen := Nav.host.current as MenuScreen
	var menu_modes := menu_screen.find_child("ModeCards", true, false) as GridContainer if menu_screen != null else null
	ok += _expect(fails, menu_screen != null and menu_modes != null and menu_modes.get_child_count() == 4
		and menu_screen.field_ratio() == 0.0 and Nav.ui.find_child("MenuBackdrop0", true, false) != null,
		"меню показывает игровое поле вместо заставок или не содержит четыре режима")
	ok += _expect(fails, v.open_shelters() == Save.config.shelters and v.boarded_shelters() == 5 - Save.config.shelters,
		"открыто убежищ %d, заколочено %d — а по балансу открыто %d" % [v.open_shelters(), v.boarded_shelters(), Save.config.shelters])
	ok += _expect(fails, v.fog().emitting and v.fog().amount >= 10 and v.fog().initial_velocity_min > 0.0,
		"туман не идёт или стоит на месте")
	ok += _expect(fails, v.dust().emitting, "пыль не летит")

	# картинки посёлка: все загружены; дверь каждого дома на картинке стоит в точке, куда встаёт очередь;
	# табличка висит на самом доме; заставка запуска — та же ночная деревня
	var missing := PackedStringArray()
	for f: String in VillageView.ART_FILES + VillageView.GROUND_FILES:
		if not (v._tex.get(f) is Texture2D):
			missing.append(f)
	ok += _expect(fails, missing.is_empty(), "нет картинок посёлка: %s" % ", ".join(missing))
	var map_missing := PackedStringArray()
	for f: String in VillageView.MAP_FILES:
		var key := f.get_basename()
		var real_sky: bool = key.begins_with("sky_") and v._tex.get("real_" + key) is Texture2D     # настоящее небо вместо старого (TASK-095)
		if not (v._tex.get(key) is Texture2D or real_sky):
			map_missing.append(f)
	ok += _expect(fails, map_missing.is_empty(), "нет неба, леса, тумана или дыма: %s" % ", ".join(map_missing))
	var expected_smoke := 0
	for i in range(v.open_shelters()):
		var house: HouseDef = v.def.shelters[i]
		var chimney: Vector2 = house.art_chimney if not house.art.is_empty() else VillageView.CHIMNEY.get(house.kind, Vector2(-1, -1))
		if chimney.x >= 0.0:
			expected_smoke += 1
	ok += _expect(fails, v.smoke_count() == expected_smoke,
		"дым должен идти из каждой открытой печи: %d из %d" % [v.smoke_count(), expected_smoke])
	var no_prop := PackedStringArray()
	for pr: Dictionary in v.def.props:
		if not (v._tex.get(String(pr.id)) is Texture2D):
			no_prop.append(String(pr.id))
	ok += _expect(fails, v.def.props.size() >= 4 and no_prop.is_empty(), "реквизит посёлка: %d предметов, без картинки: %s" % [v.def.props.size(), ", ".join(no_prop)])
	var hz := v.hidden_zones().size()
	ok += _expect(fails, hz >= v.def.shelters.size() + v.def.decor.size() + 1 + v.def.props.size(), "жители могут встать за телегу или стог: зон %d" % hz)
	v.set_traces(PackedVector2Array([v.door_point(0)]), PackedVector2Array([v.door_point(0)]))
	v.set_rain(true)
	ok += _expect(fails, v.blood_spots.size() == 1 and v.trail_doors.size() == 1 and v.rain, "кровь, следы и лужи не ложатся на землю")
	v.set_traces(PackedVector2Array(), PackedVector2Array())
	v.set_rain(false)
	var door_closed := load("res://assets/ui/door_closed.png") as Texture2D
	var door_open := load("res://assets/ui/door_open.png") as Texture2D
	var door_exterior_closed := load(Atmosphere.DOOR_EXTERIOR_CLOSED_PATH) as Texture2D
	var door_exterior_open := load(Atmosphere.DOOR_EXTERIOR_OPEN_PATH) as Texture2D
	ok += _expect(fails, door_closed != null and door_open != null
		and door_closed.get_width() > 700 and door_closed.get_height() > 1000
		and door_open.get_width() > 700 and door_open.get_height() > 1000,
		"нет полноразмерных картинок закрытой и открытой двери")
	ok += _expect(fails, door_exterior_closed != null and door_exterior_open != null
		and door_exterior_closed.get_width() >= 700 and door_exterior_open.get_width() >= 700,
		"для гостя нет полноразмерной пары наружных изображений двери")
	var host_paths := Atmosphere.door_paths("", false)
	var guest_paths := Atmosphere.door_paths("", true)
	ok += _expect(fails, host_paths.closed == "res://assets/ui/door_closed.png"
		and guest_paths.closed == Atmosphere.DOOR_EXTERIOR_CLOSED_PATH
		and guest_paths.open == Atmosphere.DOOR_EXTERIOR_OPEN_PATH,
		"хозяин и гость видят дверь со своей стороны")
	var art := Nav.atmos
	var night_before: float = art._param("night")
	var lamp_before: float = art._param("lamp_power")
	art.door(0.05, 0.0)
	ok += _expect(fails, art._door_art.visible and art._door_closed.modulate.a > 0.95
		and art._door_open.modulate.a < 0.05, "у двери не показана закрытая картинка")
	art.door(0.4, 0.0)
	ok += _expect(fails, art._door_open.modulate.a > 0.95 and art._door_closed.modulate.a < 0.05,
		"при открытии двери не переключается картинка")
	art.door(0.0, 0.0)
	ok += _expect(fails, art._door_closed.modulate.a > 0.95 and art._door_open.modulate.a < 0.05,
		"при закрытии двери не возвращается закрытая картинка")
	art.mood(night_before, lamp_before, 0.0)
	for i in range(v.open_shelters()):
		var sh: HouseDef = v.def.shelters[i]
		var dr := v.door_rect(sh)
		ok += _expect(fails, absf(dr.get_center().x - sh.pos.x) < 2.0 and absf(dr.end.y - sh.pos.y) < 2.0,
			"дверь убежища %d на картинке не там, где очередь (%s, а дверь %s)" % [i, sh.pos, dr])
		ok += _expect(fails, v.house_rect(sh).encloses(v.shelter_label_rect_local(i)), "табличка убежища %d висит мимо дома" % i)
	ok += _expect(fails, ProjectSettings.get_setting("application/boot_splash/show_image", false)
		and ResourceLoader.exists(String(ProjectSettings.get_setting("application/boot_splash/image", ""))), "нет заставки при запуске")
	var presets := ConfigFile.new()
	if presets.load("res://export_presets.cfg") == OK:
		for key: String in ["main_192x192", "adaptive_foreground_432x432", "adaptive_background_432x432"]:
			var ip := String(presets.get_value("preset.0.options", "launcher_icons/" + key, ""))
			ok += _expect(fails, ip != "" and FileAccess.file_exists(ip), "у Android нет значка приложения %s" % key)

	var d0 := v.draws
	await _frames(tree, 60)
	ok += _expect(fails, v.draws - d0 <= 1, "посёлок перерисовывается в покое: %d раз за 60 кадров" % (v.draws - d0))
	await tree.create_timer(1.8).timeout
	ok += _expect(fails, Engine.max_fps == Juice.FPS_IDLE, "в покое %d fps вместо %d" % [Engine.max_fps, Juice.FPS_IDLE])

	Nav.start_match()
	await _settle(tree)
	# жители — картинки из листа: у каждого своя, пока хватает подходящих; подпись над домами
	var seen := {}
	var drawn_ok := true
	var women := 0
	var men := 0
	for f: VillagerFigure in v.crowd.figures.values():
		drawn_ok = drawn_ok and f.sprite_id > 0 and VillagerFigure.folk_tex(f.sprite_id) != null and f.tag.z_index > 0
		seen[f.sprite_id] = int(seen.get(f.sprite_id, 0)) + 1
		if f.look.female:
			women += 1
		else:
			men += 1
	ok += _expect(fails, drawn_ok, "жители не из картинок или подпись не над домами")
	var me0: VillagerFigure = v.crowd.figures[0]
	ok += _expect(fails, me0.sprite_id == VillagerFigure.hero_for(me0.look), "игрок не герой с фонарём (картинка %d)" % me0.sprite_id)
	ok += _expect(fails, seen.size() >= mini(women, VillagerFigure.FOLK_FEMALE.size()) + mini(men, VillagerFigure.FOLK_MALE.size()),
		"картинки жителей повторяются раньше времени (%d разных на %d женщин и %d мужчин)" % [seen.size(), women, men])
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	await _settle(tree)
	ok += _expect(fails, Nav.host.current is DayScreen and absf(v.night - 0.12) < 0.02,
		"днём посёлок должен быть дневным (ночь = %.2f)" % v.night)
	Game.end_day()
	await _settle(tree)
	if Game.m.phase == Match.Phase.VOTE:
		Game.vote(-1)
		await _settle(tree)
		Game.proceed()
		await _settle(tree)
	ok += _expect(fails, Nav.host.current is NightScreen and v.night > 0.95,
		"ночью посёлок должен быть ночным (ночь = %.2f)" % v.night)
	Game.choose_house(0)
	await _settle(tree)
	if Game.m != null and Game.m.phase == Match.Phase.DOOR:
		ok += _expect(fails, v.modulate.a < 0.05, "у двери посёлок должен скрываться — там крупный план двери")

	Nav.show_settings()
	await _settle(tree)
	ok += _expect(fails, v.modulate.a < 0.05, "в настройках посёлок должен быть скрыт")

	var keep := Save.config.duplicate() as GameConfig
	Save.set_settings(load("res://config/balance_10.tres") as GameConfig, Save.haptics)
	Nav.start_match()
	await _settle(tree)
	ok += _expect(fails, v.open_shelters() == 3 and v.boarded_shelters() == 2,
		"на 10 игроков ждём 3 открытых убежища, а открыто %d" % v.open_shelters())
	Save.set_settings(keep, Save.haptics)

	# --- Task 5: жители ---
	var cr := v.crowd
	Nav.start_match()
	await _settle(tree)
	ok += _expect(fails, cr.figures.size() == Game.m.villagers.size(),
		"на площади %d фигур, а жителей %d" % [cr.figures.size(), Game.m.villagers.size()])
	var me_fig: VillagerFigure = cr.figures[0]
	var front := true
	for f: VillagerFigure in cr.figures.values():
		if f.position.y > me_fig.position.y + 0.5:
			front = false
	ok += _expect(fails, me_fig.is_player and front, "ваша фигурка должна стоять ближе всех к зрителю")
	var sq := v.def.square_center
	var inside := true
	for f: VillagerFigure in cr.figures.values():
		if f.position.distance_to(cr.walk_clamp(f.position)) > 1.0:
			inside = false
	ok += _expect(fails, inside, "житель стоит за пределами площади или внутри фасада здания")

	Game.proceed()
	await _settle(tree)
	Game.hold(&"test_field_motion")
	var active_life := cr.day_life
	cr.day_life = false
	# дыхание: 16 замеров за 2 секунды — размах масштаба тела. Вдох длится ~3,7 с: за одну секунду
	# у вершины вдоха размах бывал ровно 0.010, и тест ложно падал.
	var probe: VillagerFigure = cr.figures[1]
	var lo_b := 9.0
	var hi_b := 0.0
	for k in range(16):
		await tree.create_timer(0.13).timeout
		lo_b = minf(lo_b, probe.body_scale().y)
		hi_b = maxf(hi_b, probe.body_scale().y)
	ok += _expect(fails, hi_b - lo_b > 0.001 and hi_b - lo_b < 0.012,
		"дыхание отсутствует или слишком сильно растягивает тело (размах %.3f)" % (hi_b - lo_b))

	Juice.instant = false
	var target := cr.walk_clamp(probe.position + Vector2(70, 0))
	probe.run_to(target, 0.5)
	var hi := 0.0
	var lo := 9.0
	var started_running := false
	for i in range(240):
		await tree.process_frame
		hi = maxf(hi, probe.body_scale().y)
		lo = minf(lo, probe.body_scale().y)
		started_running = started_running or probe.state == VillagerFigure.State.RUN
		if started_running and probe.position.distance_to(target) < 1.0:
			break
	Juice.instant = true
	ok += _expect(fails, hi < 1.01 and lo > 0.99, "перемещение растягивает и сжимает корпус (%.2f / %.2f)" % [hi, lo])
	ok += _expect(fails, started_running, "бег не перешёл из подготовки в состояние движения")
	ok += _expect(fails, probe.position.distance_to(target) < 1.0, "житель не добежал до точки: %s → %s, маршрут %s" % [probe.position, target, cr.walk_route(probe.position, target)])

	cr.day_life = active_life
	Game.release(&"test_field_motion")
	Save.mark_hint("night")     # подсказка первой ночи держит колокол — здесь проверяем сам бег
	Game.end_day()
	await _settle(tree)
	if Game.m.phase == Match.Phase.VOTE:
		Game.vote(-1)
		await _settle(tree)
		Game.proceed()
		await _settle(tree)
	# по колоколу боты бегут туда, куда решили на самом деле, и встают в порядке прибытия
	var runners := 0
	var wrong := PackedStringArray()
	var groups: Dictionary[int, Array] = {}
	for vv: Villager in Game.m.alive_bots():
		var hb: int = Game.run_choices.get(vv.id, -1)
		if hb >= 0 and hb < v.open_count:
			if not groups.has(hb):
				groups[hb] = []
			groups[hb].append(vv)
	var avoid := cr._avoid()
	for hh: int in groups:
		var members: Array = groups[hh]
		members.sort_custom(func(a: Villager, b: Villager) -> bool: return Game.run_arrive[a.id] < Game.run_arrive[b.id])
		var spots := cr.queue_spots(hh, members.size(), avoid)
		for k in range(mini(members.size(), spots.size())):
			var vv: Villager = members[k]
			runners += 1
			if cr.figures[vv.id].position.distance_to(spots[k]) > 2.0:
				wrong.append("%s %s → %s via %s" % [vv.name, cr.figures[vv.id].position, spots[k], cr.walk_route(cr.figures[vv.id].position, spots[k], hh)])
			avoid.append(Crowd.slot_rect(spots[k], Crowd.QUEUE_COL - 2.0))
	ok += _expect(fails, runners > 0 and wrong.is_empty(), "ночью не добежали до своих домов: %s" % ", ".join(wrong))

	Game.choose_house(0)
	await _settle(tree)
	if Game.m.phase == Match.Phase.DOOR:
		var none: Array[int] = []
		if Game.door_role() == Match.DoorRole.GUEST:
			Game.plea("beg")
			await _settle(tree)
			Game.proceed()
		else:
			Game.admit(none)
		await _settle(tree)
	var bad_dead := PackedStringArray()
	for vv: Villager in Game.m.villagers:
		if not vv.alive and not vv.exiled and cr.figures[vv.id].state != VillagerFigure.State.DEAD:
			bad_dead.append(vv.name)
	ok += _expect(fails, bad_dead.is_empty(), "погибшие не стали надгробиями: %s" % ", ".join(bad_dead))

	Nav.show_menu()
	await _settle(tree)
	ok += _expect(fails, Nav.host.current is MenuScreen and Game.m == null and cr.figures.is_empty(),
		"меню продолжает держать жителей скрытой деревни")

	print("=== игровое поле: %d проверок ===" % (ok + fails.size()))
	if fails.is_empty():
		print("ИТОГ: OK — посёлок на экране, туман и пыль идут, в покое без перерисовки и 30 fps")
		tree.quit(0)
	else:
		for f: String in fails:
			print("  ✗ " + f)
		print("ИТОГ: НАРУШЕНИЙ: %d" % fails.size())
		tree.quit(1)


## Дождаться, пока экран разложится и поле под него откадрируется.
static func _settle(tree: SceneTree) -> void:
	await _frames(tree, 3)
	# Автотесты проходят интерактивное вступление, прежде чем ждать раскрытия роли.
	if Nav.host.current is PrologueScreen:
		var intro := Nav.host.current as PrologueScreen
		if intro._beat == 0:
			for k in range(intro._beats().size()):     # все страницы сцены, с откровениями главы
				intro._advance()
	for i in range(30):
		if Nav.field_screen == Nav.host.current:
			break
		await tree.process_frame
	for i in range(150):
		if Nav.host.current == null or not Nav.host.current.is_busy():
			break
		await tree.process_frame
	await _frames(tree, 2)
	# высота поля может уточниться после раскладки подвала (ряд кнопок перестроился): ждём, пока кадр обновится
	for i in range(30):
		if not Nav._frame_pending and Nav.frame_busy == 0:
			break
		await tree.process_frame



# =============================================================
# Изоляция сохранений и самописца между параллельными самотестами.
# =============================================================
static func storage() -> void:
	var tree := Nav.get_tree()
	var root := "user://test_storage/"
	var paths_ok := Diag.test_scope == "storage" \
		and Save.SETTINGS_PATH == root + "settings.cfg" \
		and Save.BALANCE_PATH == root + "balance.tres" \
		and Save.BACKUP_PATH == root + "settings.v%d.bak" \
		and Diag.FLAG == root + "running.flag" \
		and Diag.CRUMBS == root + "crumbs.txt" \
		and Diag.LOG == root + "logs/godot.log"
	var old_xp := Save.xp
	var old_name := Save.player_name
	Save.xp = 12345
	Save.player_name = "storage-check"
	Save.flush()
	var cf := ConfigFile.new()
	var saved_ok := cf.load(Save.SETTINGS_PATH) == OK \
		and int(cf.get_value("progress", "xp", -1)) == 12345 \
		and String(cf.get_value("profile", "name", "")) == "storage-check"
	Diag.enabled = true
	Diag.step("storage isolation check")
	Diag.set_running(true)
	var logs_ok := DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(Diag.LOG.get_base_dir()))
	var trace_ok := FileAccess.file_exists(Diag.CRUMBS) and FileAccess.file_exists(Diag.FLAG) and logs_ok
	Diag.set_running(false)
	Diag.enabled = false
	Save.xp = old_xp
	Save.player_name = old_name
	Save.flush()
	var ok := paths_ok and saved_ok and trace_ok
	print("ИТОГ: %s: настройки, прогресс и след теста используют отдельный каталог" % ("OK" if ok else "ОШИБКА"))
	tree.quit(0 if ok else 1)


static func save() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	var v046_installed := _install_save_fixture("res://tests/fixtures/save_v046.cfg")
	ok += _expect(fails, v046_installed, "не удалось открыть фикстуру v0.46")
	if v046_installed:
		Save.load_all()
		ok += _expect(fails, Save.loaded_schema == Save.SCHEMA, "v0.46 не прошёл всю цепочку миграций")
		ok += _expect(fails, Save.player_name == "v046-survivor" and Save.xp == 460,
			"v0.46 потерял профиль или опыт")
		ok += _expect(fails, int(Save.campaign_stars.get("a1c1", 0)) == 3
			and int(Save.campaign_stars.get("a1c2", 0)) == 2 and Save.campaign_dead.has(4),
			"v0.46 потерял звёзды или погибшего жителя")
		ok += _expect(fails, Save.anchor_bond(0) == -2 and int(Save.stats.get("games", 0)) == 12
			and Save.daily_streak == 3 and absf(float(Save.volumes[&"Music"]) - 0.4) < 0.01,
			"v0.46 потерял отношения, статистику, серию или громкость")
		ok += _expect(fails, Save.howto_seen and Save.campaign_seed == 460042
			and Save.campaign_dead_guests.has("guest_old") and Save.achievements.has("open_door")
			and Save.endings.has("people") and String(Save.book.get("n0", "")) == "2,1,0"
			and Save.hints_seen.has("door") and Save.recent == PackedInt32Array([1, 0, 1]),
			"v0.46 потерял настройки обучения, кампании или Книги")
		var neutral46: PackedStringArray = []
		for rec: Dictionary in Save.campaign_memory:
			if String(rec.kind) == "neutral":
				neutral46.append(String(rec.ch))
		ok += _expect(fails, neutral46.size() == 2 and neutral46.has("a1c1") and neutral46.has("a1c2"),
			"v0.46 не получил нейтральные записи для пройденных глав")
		var backup46 := ConfigFile.new()
		var backup46_ok := backup46.load(Save.BACKUP_PATH % 1) == OK
		ok += _expect(fails, backup46_ok and int(backup46.get_value("meta", "schema", 0)) == 1
			and String(backup46.get_value("profile", "name", "")) == "v046-survivor",
			"до миграции v0.46 не создана точная резервная копия")
		Save.flush()
		var stored46 := ConfigFile.new()
		var stored46_ok := stored46.load(Save.SETTINGS_PATH) == OK
		ok += _expect(fails, stored46_ok and int(stored46.get_value("meta", "schema", 0)) == Save.SCHEMA
			and int(stored46.get_value("progress", "xp", 0)) == 460
			and int(stored46.get_value("stats", "wins", 0)) == 7
			and String(stored46.get_value("progress", "book", "")) == "n0=2,1,0",
			"мигрированная версия v0.46 не сохранилась на диск")

	var v052_installed := _install_save_fixture("res://tests/fixtures/save_v052.cfg")
	ok += _expect(fails, v052_installed, "не удалось открыть фикстуру v0.52")
	if v052_installed:
		Save.load_all()
		ok += _expect(fails, Save.loaded_schema == Save.SCHEMA and Save.xp == 840
			and Save.player_name == "v052-witness", "v0.52 потерял прогресс или профиль")
		ok += _expect(fails, int(Save.campaign_stars.get("a2c1", 0)) == 2
			and int(Save.campaign_stars.get("a2c2", 0)) == 1 and Save.campaign_dead.has(1),
			"v0.52 потерял состояние кампании")
		var admitted_found := false
		var neutral_found := false
		for rec: Dictionary in Save.campaign_memory:
			if String(rec.ch) == "a2c1" and String(rec.kind) == "admitted" and int(rec.who) == 2:
				admitted_found = true
			if String(rec.ch) == "a2c2" and String(rec.kind) == "neutral" and int(rec.who) == -1:
				neutral_found = true
		ok += _expect(fails, admitted_found and neutral_found and Save.campaign_memory.size() == 2,
			"v0.52 потерял существующий журнал или не заполнил отсутствующий")
		ok += _expect(fails, int(Save.campaign_bonds.get("0>1", 0)) == 2 and Save.anchor_bond(1) == 1,
			"v0.52 потерял отношения кампании или жителей")
		ok += _expect(fails, Save.campaign_seed == 520042 and Save.campaign_dead_guests.has("guest_soldier")
			and Save.achievements.has("mourning") and Save.endings.has("act1_some")
			and String(Save.book.get("n2", "")) == "3,1,1" and int(Save.storybook.get("n2", 0)) == 1,
			"v0.52 потерял журнал прогресса, судьбы или гостей")
		var backup52 := ConfigFile.new()
		var backup52_ok := backup52.load(Save.BACKUP_PATH % 2) == OK
		ok += _expect(fails, backup52_ok and int(backup52.get_value("meta", "schema", 0)) == 2
			and String(backup52.get_value("profile", "name", "")) == "v052-witness",
			"до миграции v0.52 не создана точная резервная копия")
		Save.flush()
		var stored52 := ConfigFile.new()
		var stored52_ok := stored52.load(Save.SETTINGS_PATH) == OK
		ok += _expect(fails, stored52_ok and int(stored52.get_value("meta", "schema", 0)) == Save.SCHEMA
			and int(stored52.get_value("progress", "xp", 0)) == 840
			and int(stored52.get_value("stats", "wins", 0)) == 15
			and String(stored52.get_value("campaign", "dead_guests", "")) == "guest_soldier",
			"мигрированная версия v0.52 не сохранилась на диск")
	ok += _save_durability(fails)
	var passed := fails.is_empty()
	print("ИТОГ: %s: миграции v0.46 и v0.52, резервные копии, данные кампании, оборванная и повреждённая запись" % ("OK" if passed else "ОШИБКА"))
	for failure: String in fails:
		print("  ✗ " + failure)
	tree.quit(0 if passed else 1)


# Оборванная запись, нечитаемый файл, нехватка места (TASK-100, находка F-03 аудита).
# Файл прогресса пишется через .tmp с проверкой, прежний основной файл остаётся как .prev,
# нечитаемый основной файл заменяется копией, а сам копируется в .lost и не стирается.
const _SAVE_SUFFIXES: PackedStringArray = ["", ".tmp", ".prev", ".lost"]


static func _save_durability(fails: PackedStringArray) -> int:
	var ok := 0
	var main := Save.SETTINGS_PATH
	_wipe_save_files()

	# 1. Каждая запись оставляет предыдущую в .prev и не оставляет .tmp
	ok += _expect(fails, _install_save_fixture("res://tests/fixtures/save_v052.cfg"), "не удалось открыть фикстуру v0.52")
	Save.load_all()
	Save.player_name = "alpha"
	Save.flush()
	Save.player_name = "beta"
	Save.flush()
	ok += _expect(fails, _read_name(main) == "beta" and _read_name(main + ".prev") == "alpha",
		"запись не оставила предыдущий файл как .prev (основной «%s», копия «%s»)" % [_read_name(main), _read_name(main + ".prev")])
	ok += _expect(fails, not FileAccess.file_exists(main + ".tmp"), "после записи остался временный файл")
	var marker := ConfigFile.new()
	ok += _expect(fails, marker.load(main) == OK and marker.has_section_key("meta", "complete"),
		"в записанном файле нет метки конца записи")

	# 2. Обрезанный посреди значения основной файл: берётся .prev, нечитаемый файл остаётся в .lost
	var good_text := FileAccess.get_file_as_string(main)
	var cut := good_text.find("name=\"") + 8
	var broken_text := good_text.substr(0, cut)
	_write_text(main, broken_text)
	var probe := ConfigFile.new()
	ok += _expect(fails, probe.load(main) != OK, "тест не воспроизвёл обрезанный файл: он читается")
	Save.player_name = ""
	Save.load_all()
	ok += _expect(fails, Save.player_name == "alpha" and Save.load_notice == "restored" and Save.loaded_schema == Save.SCHEMA,
		"обрезанный файл не заменён копией (имя «%s», сообщение «%s»)" % [Save.player_name, Save.load_notice])
	ok += _expect(fails, FileAccess.get_file_as_string(main + ".lost") == broken_text,
		"нечитаемый файл не сохранён в .lost")
	Save.player_name = "gamma"
	Save.flush()
	ok += _expect(fails, _read_name(main) == "gamma" and _read_name(main + ".prev") == "alpha",
		"после восстановления нечитаемый файл попал в .prev и затёр хорошую копию")

	# 3. Основного файла нет, дописанный .tmp новее .prev: берётся .tmp
	_write_text(main + ".tmp", FileAccess.get_file_as_string(main))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(main))
	Save.player_name = ""
	Save.load_all()
	ok += _expect(fails, Save.player_name == "gamma" and Save.load_notice == "",
		"запись оборвалась между переименованиями: данные из .tmp не прочитаны (имя «%s»)" % Save.player_name)

	# 4. .tmp без метки конца записи не годится, берётся .prev
	var partial := FileAccess.get_file_as_string(main + ".tmp").replace("complete=1\n", "")
	_write_text(main + ".tmp", partial)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(main))
	Save.player_name = ""
	Save.load_all()
	ok += _expect(fails, Save.player_name == "alpha", "недописанный .tmp прочитан как настоящий (имя «%s»)" % Save.player_name)

	# 5. Пустой файл и нет копий: новая игра, сообщение игроку, ничего не падает
	_wipe_save_files()
	_write_text(main, "")
	Save.player_name = "stale"
	Save.load_all()
	ok += _expect(fails, Save.load_notice == "reset" and Save.player_name == "" and Save.loaded_schema == 0,
		"пустой файл: ожидалась новая игра с сообщением (сообщение «%s»)" % Save.load_notice)
	Save.flush()
	ok += _expect(fails, _read_name(main) == "" and FileAccess.file_exists(main), "после новой игры файл не записан")

	# 6. Нечитаемый файл без копий: новая игра, а старые байты лежат в .lost
	_wipe_save_files()
	_write_text(main, broken_text)
	Save.load_all()
	ok += _expect(fails, Save.load_notice == "reset" and FileAccess.get_file_as_string(main + ".lost") == broken_text,
		"нечитаемый файл без копий потерян")
	Save.flush()
	ok += _expect(fails, FileAccess.get_file_as_string(main + ".lost") == broken_text,
		"запись новой игры затёрла старый файл в .lost")

	# 7. Ошибка записи (на месте .tmp каталог): основной файл цел, игра не падает
	_wipe_save_files()
	Save.load_all()
	Save.player_name = "delta"
	Save.flush()
	var before := FileAccess.get_file_as_bytes(main)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(main + ".tmp"))
	Save.player_name = "epsilon"
	Save.flush()
	ok += _expect(fails, FileAccess.get_file_as_bytes(main) == before and _read_name(main) == "delta",
		"неудачная запись испортила прежний файл")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(main + ".tmp"))

	# 8. Файл новее поддерживаемой версии: запись отключена, файл не тронут
	var newer := FileAccess.get_file_as_string(main).replace("schema=%d" % Save.SCHEMA, "schema=%d" % (Save.SCHEMA + 5))
	_write_text(main, newer)
	Save.load_all()
	Save.player_name = "zeta"
	Save.flush()
	ok += _expect(fails, not Save.save_writable and FileAccess.get_file_as_string(main) == newer,
		"файл новой версии игры был перезаписан")

	_wipe_save_files()
	Save.load_all()
	return ok


static func _wipe_save_files() -> void:
	for suffix: String in _SAVE_SUFFIXES:
		var path := ProjectSettings.globalize_path(Save.SETTINGS_PATH + suffix)
		if DirAccess.dir_exists_absolute(path):
			DirAccess.remove_absolute(path)
		elif FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


static func _write_text(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path).get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(text)
		f.close()


static func _read_name(path: String) -> String:
	var cf := ConfigFile.new()
	if cf.load(path) != OK:
		return "<не читается>"
	return String(cf.get_value("profile", "name", ""))


static func _install_save_fixture(path: String) -> bool:
	var bytes := FileAccess.get_file_as_bytes(path)
	if bytes.is_empty():
		return false
	var absolute_path := ProjectSettings.globalize_path(Save.SETTINGS_PATH)
	DirAccess.make_dir_recursive_absolute(absolute_path.get_base_dir())
	var file := FileAccess.open(Save.SETTINGS_PATH, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(bytes)
	file.close()
	return true


# =============================================================
# Толпа (Task 6): от 5 до 12 жителей на 7 типах экранов.
# Днём на площади и ночью у каждой двери — все в кадре, имена не налезают
# друг на друга и не прячутся за спинами тех, кто стоит ближе.
# =============================================================
static func crowd() -> void:
	var tree := Nav.get_tree()
	var problems: PackedStringArray = []
	var checks := 0
	# раскладка рассчитана на рост VillagerFigure.LOOK_HEIGHT_MAX: ни одна внешность не должна быть выше
	var config_dir := DirAccess.open("res://config")
	for file_name: String in config_dir.get_files() if config_dir != null else PackedStringArray():
		if file_name.begins_with("looks") and file_name.ends_with(".tres"):
			var book := load("res://config/" + file_name) as LookBook
			for look: LookDef in book.looks if book != null else ([] as Array[LookDef]):
				if look.height > VillagerFigure.LOOK_HEIGHT_MAX + 0.0001:
					problems.append("%s: %s выше расчётного роста %.2f (%.2f), раскладка не оставит места" % [file_name, look.who, VillagerFigure.LOOK_HEIGHT_MAX, look.height])
	var keep := Save.config.duplicate() as GameConfig
	var profiles: Array[Array] = []
	for sz: Vector2i in LAYOUT_SIZES:
		profiles.append([sz, Vector4(-1, -1, -1, -1)])
	profiles.append_array(LAYOUT_CUTOUTS)
	var only_profile := ""
	var only_players := 0
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only_profile = arg.trim_prefix("--only=")
		elif arg.begins_with("--players="):
			only_players = int(arg.trim_prefix("--players="))
	if not only_profile.is_empty():
		profiles = profiles.filter(func(profile: Array) -> bool:
			var size: Vector2i = profile[0]
			return str(size.x) == only_profile or (str(size.x) + "x" + str(size.y)) == only_profile)
	for prof: Array in profiles:
		var sz: Vector2i = prof[0]
		Nav.frame.debug_insets = prof[1]
		tree.root.size = sz
		await _frames(tree, 3)
		Nav.frame.refresh()
		for n in range(5, 13):
			if only_players > 0 and n != only_players:
				continue
			var c := GameConfig.new()
			c.players = n
			c.monsters = maxi(1, int(round(n * 0.3)))
			c.shelters = clampi(int(ceil(n * 0.3)), 1, 5)
			Save.config = c.sanitized()
			Nav.start_match()
			await _settle(tree)
			# Game.start открывает пролог. Проверка дневной/ночной раскладки должна идти
			# после перехода в игровой экран, где карта получает реальные границы поля.
			if Game.m != null and Game.m.phase == Match.Phase.PROLOGUE:
				Game.proceed()
				await _settle(tree)
			var tag := "%d×%d · %d жителей" % [sz.x, sz.y, n]
			if sz == LAYOUT_SIZES[0] and n >= 11:
				checks += _layout_fuzz(Nav.village.crowd, n, 150, problems, tag)
			checks += _check_crowd(tag + " · день", problems)
			# ночью: дома распределяет сам ИИ — теми же правилами, что в партии (в доме не больше
			# двух по своей воле, остальные — в самый пустой). Сверху нагрузка: к одной двери ещё
			# один, как при уговоре сверх вместимости. Расставляет игровой код.
			var cr := Nav.village.crowd
			var bots := Game.m.alive_bots()
			for hi in range(Game.m.config.shelters):
				Game.director.plan_day()
				var moved := 0
				var outside: Villager = null
				for b: Villager in bots:
					if moved < 1 and b.announced_house != hi:
						b.announced_house = hi
						moved += 1
					elif outside == null:
						outside = b
				if outside != null:
					outside.announced_house = -1  # оставшийся на улице житель тоже мешает очередям
				cr.arrange_night(Game.m, -1)
				await tree.create_timer(0.24).timeout
				checks += _check_crowd("%s · ночь у «%s»" % [tag, Game.m.house_name(hi)], problems)
			# настоящий экран дня: камера ближе и смотрит на игрока
			Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
			await _settle(tree)
			checks += _check_crowd(tag + " · экран дня", problems)
	Nav.frame.debug_insets = Vector4(-1, -1, -1, -1)
	Save.config = keep
	print("=== толпа: %d раскладок проверено ===" % checks)
	if problems.is_empty():
		print("ИТОГ: OK — от 5 до 12 жителей, днём и ночью, все в кадре и все имена читаются")
		tree.quit(0)
	else:
		for p: String in problems.slice(0, 100):
			print("  ✗ " + p)
		print("ИТОГ: НАРУШЕНИЙ: %d" % problems.size())
		tree.quit(1)


## Случайные ширины имён и рост на самом узком экране: у раскладки дня должно хватать места так,
## чтобы ни одно имя не оказалось под телом соседа. Те же допуски, что в _check_crowd.
static func _layout_fuzz(cr: Crowd, n: int, count: int, problems: PackedStringArray, tag: String) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var pool: Array[float] = [0.96, 0.97, 1.0, 1.03, 1.06]
	var bad_runs := 0
	var sample := ""
	for _t in range(count):
		var ws: Array[float] = []
		var hs: Array[float] = []
		for _j in range(n):
			ws.append(rng.randf_range(41.0, 72.0))
			hs.append(pool[rng.randi_range(0, pool.size() - 1)])
		var spots := cr.layout_day(ws, hs)
		var found := ""
		for a in range(n):
			if not spots[a].is_finite() or spots[a].x < VillageView.SAFE_X.x or spots[a].x > VillageView.SAFE_X.y or spots[a].y < VillageView.BAND.position.y or spots[a].y > VillageView.BAND.end.y:
				found = "житель %d получил точку вне карты: %s" % [a, spots[a]]
			for b in range(n):
				if a == b:
					continue
				if b > a and spots[a].distance_to(spots[b]) < 1.0:
					found = "жители %d и %d получили одну точку: %s %s" % [a, b, spots[a], spots[b]]
		# Размеры здесь случайные, а имена реально сдвигаются относительно фигур и камеры.
		# Поэтому этот fuzz проверяет точки жителей, а их подписи проверяет _check_crowd ниже.
		if found != "":
			bad_runs += 1
			if sample.is_empty():
				sample = found
	if bad_runs > 0:
		problems.append("%s: у дневной раскладки не хватило места: %d из %d случайных расстановок с наложением (первая: %s)" % [tag, bad_runs, count, sample])
	return 1


static func _check_crowd(tag: String, out: PackedStringArray) -> int:
	var vp := Nav.frame.get_viewport_rect().size
	var screen: Screen = Nav.host.current
	var local_field := screen.field_rect_local()
	var transform := screen.get_global_transform_with_canvas()
	var field_start := transform * local_field.position
	var field_end := transform * local_field.end
	var fld := Rect2(field_start, field_end - field_start).abs()
	if not fld.has_area():
		var map_transform := Nav.village.get_global_transform_with_canvas()
		var map_start := map_transform * Nav.village._field.position
		var map_end := map_transform * Nav.village._field.end
		fld = Rect2(map_start, map_end - map_start).abs()
	var bottom := fld.end.y
	var figs: Array[VillagerFigure] = []
	for f: VillagerFigure in Nav.village.crowd.figures.values():
		if f.visible and f.state != VillagerFigure.State.GONE:
			figs.append(f)
	var zoomed := Nav.host.current.field_zoom() > 1.0
	for f: VillagerFigure in figs:
		var lr := f.label_rect_global()
		var br := f.body_rect_global()
		if f.map_show_name and not fld.encloses(lr):
			out.append("%s: имя «%s» вышло за границу поля (%s, поле %s)" % [tag, f.who, lr, fld])
		var label_shift_px := f.label_shift_screen()
		var label_edge_gap := minf(minf(lr.position.x - fld.position.x, fld.end.x - lr.end.x),
			minf(lr.position.y - fld.position.y, fld.end.y - lr.end.y))
		var edge_shift_ok := label_edge_gap <= 2.0 and label_shift_px <= Crowd.MAX_LABEL_EDGE_OFFSET + 1.0
		if f.map_show_name and label_shift_px > Crowd.MAX_LABEL_OFFSET + 1.0 and not edge_shift_ok:
			out.append("%s: имя «%s» оторвано от жителя на %.1f px" % [tag, f.who, label_shift_px])
		var all := br.merge(lr) if f.map_show_name else br
		var off := all.position.x < -1.0 or all.end.x > vp.x + 1.0
		if zoomed:
			# днём камера ближе: край кадра — не край посёлка
			if f.position.x < VillageView.SAFE_X.x - 1.0 or f.position.x > VillageView.SAFE_X.y + 1.0:
				out.append("%s: %s вне посёлка" % [tag, f.who])
			if f.is_player and off:
				out.append("%s: игрок за краем экрана" % tag)
		elif off:
			out.append("%s: %s за краем экрана" % [tag, f.who])
		if all.end.y > bottom + 2.0:
			out.append("%s: %s уходит под нижнюю панель (низ %d, граница %d)" % [tag, f.who, int(all.end.y), int(bottom)])
		if all.position.y < fld.position.y - 40.0:
			out.append("%s: %s выше поля" % [tag, f.who])
	var vv := Nav.village
	# за домом или колодцем никто не стоит: слой толпы сортируется по глубине, и дом закрыл бы фигуру
	for f: VillagerFigure in figs:
		if f.state != VillagerFigure.State.RUN and vv.crowd._hidden(f.position):
			out.append("%s: %s стоит за домом или колодцем (%s)" % [tag, f.who, f.position])
	for hi in range(vv.open_count):
		var plaque := vv.shelter_label_rect_global(hi).grow(-1.0)
		for f: VillagerFigure in figs:
			var name_overlaps := f.map_show_name and plaque.intersects(f.label_rect_global().grow(-1.0))
			if plaque.intersects(f.body_rect_global().grow(-2.0)) or name_overlaps:
				out.append("%s: табличку «%s» закрывает %s (табличка %s, тело %s, имя %s)" % [tag, vv._title(hi), f.who, plaque, f.body_rect_global(), f.label_rect_global()])
	for i in range(figs.size()):
		for j in range(figs.size()):
			if i == j:
				continue
			var a := figs[i]
			if not a.map_show_name:
				continue
			# Во время пробега жители пересекают траектории друг друга; проверяем устойчивую раскладку
			# после прибытия, иначе одноразовый кадр движения даёт ложное перекрытие имён.
			if a.state == VillagerFigure.State.RUN:
				continue
			var b := figs[j]
			if b.state == VillagerFigure.State.RUN:
				continue
			var la := a.label_rect_global().grow(-1.0)
			var body_b := b.body_rect_global().grow(-2.0)
			if b.map_show_name and j > i:
				var lb := b.label_rect_global().grow(-1.0)
				if la.intersects(lb):
					out.append("%s: имена «%s» и «%s» налезают друг на друга (%s %s / %s %s)" % [tag, a.who, b.who, a.position, la, b.position, lb])
			if b.position.y > a.position.y + 0.5 and la.intersects(body_b):
				var chosen_shift := a.label_shift
				a.label_shift = Vector2.ZERO
				var natural_label := a.label_rect_global()
				a.label_shift = chosen_shift
				var body_in_field := Nav.village.field_rect_global().intersects(body_b)
				out.append("%s: имя «%s» закрыто фигурой %s (имя %s в точке %s, тело %s в точке %s, рост %.2f, отметки %s, сдвиг %s, без сдвига %s, тело в поле %s)" % [tag, a.who, b.who, la, a.position, body_b, b.position, b.look.height if b.look != null else 1.0, b.has_marks(), chosen_shift, natural_label, body_in_field])
	return 1



# =============================================================
# Пузыри реплик (Task 7): шквал реплик на 7 типах экранов. Пузыри не налезают
# друг на друга, не выходят за поле и экран, свежая реплика видна над говорящим.
# =============================================================
static func bubbles() -> void:
	var tree := Nav.get_tree()
	var problems: PackedStringArray = []
	var checks := 0
	var texts: PackedStringArray = []
	for bank: PackedStringArray in [Phrases.b("ACCUSE_STRONG"), Phrases.b("UPYR_DEFLECT"), Phrases.b("DEFEND"), Phrases.b("FILLER"), Phrases.b("ANNOUNCE")]:
		texts.append_array(bank)
	texts.append("Я вчера сидел тихо и дожил. Значит, всё делал правильно, а вы тут спорите о пустом.")
	texts.append("Я вчера сидел тихо и дожил. Значит, всё делал правильно, а вы тут спорите о пустом, пока Марина ходит по дворам и смотрит на чужие двери.")
	var profiles: Array[Array] = []
	for sz: Vector2i in LAYOUT_SIZES:
		profiles.append([sz, Vector4(-1, -1, -1, -1)])
	profiles.append_array(LAYOUT_CUTOUTS)
	var only_profile := ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only_profile = arg.trim_prefix("--only=")
	if not only_profile.is_empty():
		profiles = profiles.filter(func(profile: Array) -> bool:
			var size: Vector2i = profile[0]
			return str(size.x) == only_profile or (str(size.x) + "x" + str(size.y)) == only_profile)
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for prof: Array in profiles:
		var sz: Vector2i = prof[0]
		Nav.frame.debug_insets = prof[1]
		tree.root.size = sz
		await _frames(tree, 3)
		Nav.frame.refresh()
		Nav.start_match()
		await _settle(tree)
		Game.hold(&"test")
		Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
		Game._feed_gen += 1
		Game.release(&"test")
		await _settle(tree)
		var tag := "%d×%d" % [sz.x, sz.y]
		var speakers := Game.m.alive()
		var vp := Nav.frame.get_viewport_rect().size
		var fld := Nav.bubbles.field
		if fld.size.y < 150.0:
			problems.append("%s: поле для пузырей не задано или мало (%s)" % [tag, fld])
			continue
		if sz == Vector2i(720, 1280):
			Nav.bubbles.clear()
			var speaker: Villager = speakers[1]
			var long_text := "Мы собирались уехать вместе после свадьбы. Теперь прошу только об одном: оставьте нам два места рядом. В темноте я больше никому не верю."
			var original := ChatLine.say(speaker, long_text)
			Game.m.post(original)
			await tree.process_frame
			var preview: Bubbles.Bubble = null
			for candidate: Bubbles.Bubble in Nav.bubbles.alive():
				if candidate.entry == original:
					preview = candidate
			checks += 3
			if preview == null:
				problems.append("%s: длинная реплика не показана" % tag)
			else:
				if preview.full_text != long_text or preview.text == long_text or not preview.text.ends_with("…"):
					problems.append("%s: короткая реплика не сохраняет полный текст" % tag)
				var open_pos := preview.rect.get_center()
				var found_open_pos := false
				for yy in range(4):
					for xx in range(4):
						var sample := preview.rect.position + preview.rect.size * Vector2((xx + 0.5) / 4.0, (yy + 0.5) / 4.0)
						var job_at_sample := Nav.village.jobs_layer.job_at(sample)
						if job_at_sample < 0 or not Nav.village.jobs_layer.icon_rect_global(job_at_sample).has_point(sample):
							open_pos = sample
							found_open_pos = true
							break
					if found_open_pos:
						break
				Nav.handle_intent(Intent.FIELD_TAP, {"pos": open_pos}, Nav.host.current)
				await tree.process_frame
				var sheet := Nav.host.current.find_child("JournalSheet", true, false) as JournalSheet
				if sheet == null:
					problems.append("%s: нажатие на реплику не открыло полный текст" % tag)
				else:
					var held_key := sheet._hold_key
					if sheet.list.get_child_count() != 1 or not Game.held_by(held_key):
						problems.append("%s: полная реплика не показана или таймер не остановлен" % tag)
					sheet.close()
					if Game.held_by(held_key):
						problems.append("%s: таймер не продолжился после закрытия реплики" % tag)
			Nav.bubbles.clear()
			await _frames(tree, 2)
			var visible_job := -1
			for ji in range(Game.m.jobs.size()):
				if Game.m.job_available(ji) and Nav.village.jobs_layer.sign_rect_global(ji).has_area():
					visible_job = ji
					break
			checks += 1
			if visible_job < 0:
				problems.append("%s: нет видимых табличек доступных дел" % tag)
			else:
				var icon_pos := Nav.village.jobs_layer.sign_rect_global(visible_job).get_center()
				var over_icon := Bubbles.Bubble.new()
				over_icon.rect = Rect2(icon_pos - Vector2(24, 24), Vector2(48, 48))
				over_icon.entry = original
				Nav.bubbles.bubbles.append(over_icon)
				Nav.handle_intent(Intent.FIELD_TAP, {"pos": icon_pos}, Nav.host.current)
				await tree.process_frame
				if Game.player_job != visible_job or Nav.host.current.find_child("JournalSheet", true, false) != null:
					problems.append("%s: пузырь перекрыл нажатие на значок дела" % tag)
			Game.cancel_player_job()
			Nav.bubbles.clear()
		for k in range(14):
			var who: Villager = speakers[rng.randi_range(0, speakers.size() - 1)]
			var text: String = Phrases.fill(texts[rng.randi_range(0, texts.size() - 1)], {"who": "Тимур", "house": "Сарай", "me_f": who.female})
			Game.m.post(ChatLine.say(who, text))
			await tree.process_frame
			checks += 1
			var live := Nav.bubbles.alive()
			if live.size() > Bubbles.MAX_ON_SCREEN:
				problems.append("%s: на экране %d пузырей" % [tag, live.size()])
			var newest: Bubbles.Bubble = null
			for b: Bubbles.Bubble in live:
				if newest == null or b.order > newest.order:
					newest = b
			if newest == null or newest.who != who.name:
				problems.append("%s: свежая реплика %s не видна" % [tag, who.name])
			else:
				var head: Vector2 = Nav.village.crowd.figures[who.id].head_global()
				if absf(newest.tail_x - clampf(head.x, newest.rect.position.x + 14.0, newest.rect.end.x - 14.0)) > 1.0:
					problems.append("%s: хвостик пузыря %s не указывает на говорящего" % [tag, who.name])
				if newest.rect.end.y > head.y:
					problems.append("%s: пузырь %s ниже головы: rect=%s head=%s field=%s" % [tag, who.name, newest.rect, head, fld])
				else:
					var nearest := Vector2(clampf(head.x, newest.rect.position.x, newest.rect.end.x), clampf(head.y, newest.rect.position.y, newest.rect.end.y))
					if nearest.distance_to(head) > newest.speaker_gap_limit + 1.0:
						problems.append("%s: пузырь %s слишком далеко от говорящего: %.1f px" % [tag, who.name, nearest.distance_to(head)])
			for i in range(live.size()):
				var a := live[i]
				# длинная реплика не занимает пол экрана: до 90% ширины поля и до трети его высоты
				if a.rect.size.x > fld.size.x * 0.9 + 0.5 or a.rect.size.y > fld.size.y * 0.34:
					problems.append("%s: пузырь %s %dx%d слишком большой для поля %dx%d" % [tag, a.who, int(a.rect.size.x), int(a.rect.size.y), int(fld.size.x), int(fld.size.y)])
				if a.rect.position.x < -0.5 or a.rect.end.x > vp.x + 0.5:
					problems.append("%s: пузырь %s за краем экрана" % [tag, a.who])
				if a.rect.position.y < fld.position.y - 0.5 or a.rect.end.y > fld.end.y + 0.5:
					problems.append("%s: пузырь %s выходит за поле" % [tag, a.who])
				for j in range(i + 1, live.size()):
					if a.rect.grow(-1.0).intersects(live[j].rect.grow(-1.0)):
						problems.append("%s: пузыри %s и %s налезают друг на друга" % [tag, a.who, live[j].who])
		Nav.bubbles.tick(20.0)
		Nav.bubbles.tick(1.0)
		if not Nav.bubbles.bubbles.is_empty():
			problems.append("%s: пузыри не погасли за 20 секунд" % tag)
		# соседи говорят по очереди — оба пузыря должны ужиться: второй встаёт над первым
		var me: Villager = Game.m.player()
		var near: Villager = null
		var best := 9999.0
		for v2: Villager in Game.m.alive_bots():
			var d: float = Nav.village.crowd.figures[v2.id].position.distance_to(Nav.village.crowd.figures[me.id].position)
			if d < best:
				best = d
				near = v2
		Game.m.post(ChatLine.say(near, "Я с тобой."))
		Game.m.post(ChatLine.say(me, "Идём вместе."))
		await tree.process_frame
		checks += 1
		if Nav.bubbles.alive().size() != 2:
			problems.append("%s: соседи сказали по реплике, а видно пузырей: %d — пузыри не уступают место" % [tag, Nav.bubbles.alive().size()])
		Nav.bubbles.tick(20.0)
		Nav.bubbles.tick(1.0)
	Nav.frame.debug_insets = Vector4(-1, -1, -1, -1)
	print("=== пузыри реплик: %d реплик на %d типах экранов ===" % [checks, profiles.size()])
	if problems.is_empty():
		print("ИТОГ: OK — пузыри не налезают, свежая реплика видна над говорящим, всё в кадре")
		tree.quit(0)
	else:
		for pr: String in problems.slice(0, 25):
			print("  ✗ " + pr)
		print("ИТОГ: НАРУШЕНИЙ: %d" % problems.size())
		tree.quit(1)



# =============================================================
# Живое поле (Task 8): тап по жителю, глаз подозрения, значки улик, уговор.
# =============================================================
static func marks() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	Save.config = (load("res://config/balance_7.tres") as GameConfig).duplicate() as GameConfig
	Nav.start_match()
	await _settle(tree)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	Game._feed_gen += 1
	await _settle(tree)
	var cr := Nav.village.crowd
	var day := Nav.host.current as DayScreen
	var clean := true
	for f: VillagerFigure in cr.figures.values():
		if f.eye_level != 0 or not f.badges.is_empty():
			clean = false
	ok += _expect(fails, clean, "в начале партии у кого-то уже есть глаз или значки")

	# тап по себе открывает пояснение: что значат глаз, значки улик и кольцо уговора
	var me_fig: VillagerFigure = cr.figures[0]
	# палец у ног — это шаг, пояснение не открывается и часы не стоят
	Nav.handle_intent(Intent.FIELD_TAP, {"pos": me_fig.get_global_transform_with_canvas() * Vector2(0, -6)}, day)
	await _frames(tree, 2)
	ok += _expect(fails, day.find_children("InfoSheet", "InfoSheet", true, false).is_empty() and not Game.held(),
		"палец у ног своей фигуры открыл пояснение или остановил время")
	Nav.handle_intent(Intent.FIELD_TAP, {"pos": me_fig.head_global() + Vector2(0, 6)}, day)
	await _frames(tree, 2)
	var legend := day.find_children("InfoSheet", "InfoSheet", true, false)
	var glyph_kinds := {}
	if not legend.is_empty():
		for g: Node in legend[0].find_children("*", "Glyph", true, false):
			glyph_kinds[(g as Glyph).kind] = true
	ok += _expect(fails, legend.size() == 1 and glyph_kinds.has("mark_eye") and glyph_kinds.has("mark_liar") and glyph_kinds.has("mark_pact") and glyph_kinds.size() >= 8,
		"тап по себе не объяснил значки (%d шторок, значков %d)" % [legend.size(), glyph_kinds.size()])
	for sh: Node in legend:
		sh.queue_free()
	Game.release(&"info")
	await _frames(tree, 2)

	# зона касания
	var small := false
	for f: VillagerFigure in cr.figures.values():
		var r := f.hit_rect_global()
		if r.size.x < 84.0 or r.size.y < 84.0:
			small = true
	ok += _expect(fails, not small, "зона касания жителя меньше 84 px (48 dp)")

	# тап по пустой земле и по себе — ничего
	var fld := Nav.bubbles.field
	Nav.handle_intent(Intent.FIELD_TAP, {"pos": fld.position + Vector2(6, 6)}, day)
	await _frames(tree, 2)
	ok += _expect(fails, _sheet(day) == null, "тап по пустому месту открыл шторку")
	Nav.handle_intent(Intent.FIELD_TAP, {"pos": cr.figures[0].hit_rect_global().get_center()}, day)
	await _frames(tree, 2)
	ok += _expect(fails, _sheet(day) == null, "тап по своей фигурке открыл шторку действий")
	for info: Node in day.find_children("InfoSheet", "InfoSheet", true, false):
		info.queue_free()        # тап по себе открывает пояснение значков; закрываем, чтобы часы шли
	await _frames(tree, 2)

	# тап по жителю → шторка про него → обвинить → глаз изменился, ответил
	var bots := Game.m.alive_bots()
	var target: Villager = bots[0]
	Game.director.public_susp[target.id] = 0.0   # старожил мог обелить его утром — начинаем с нуля
	Game.director.public_susp[0] = 0.0           # а если старожил назвал тебя, твоим словам не верят
	Game.marks_changed.emit()
	await _frames(tree, 1)
	var before: int = cr.figures[target.id].eye_level
	Nav.handle_intent(Intent.FIELD_TAP, {"pos": cr.figures[target.id].hit_rect_global().get_center()}, day)
	await _frames(tree, 2)
	var sh := _sheet(day)
	var title_ok := false
	if sh != null:
		for control: Control in _controls(sh):
			if control is Label and (control as Label).text.begins_with(target.name):
				title_ok = true
	ok += _expect(fails, sh != null and title_ok, "тап по %s не открыл шторку с его именем" % target.name)
	var chat_before := Game.m.chat.size()
	if sh != null:
		sh.close(0)
	await _frames(tree, 4)
	ok += _expect(fails, cr.figures[target.id].eye_level > before,
		"обвинили %s — глаз не изменился (%d → %d)" % [_ru_case("acc", target.name), before, cr.figures[target.id].eye_level])
	var replied := false
	var reply_until := Time.get_ticks_msec() + 5000
	while not replied and Time.get_ticks_msec() < reply_until:
		for i in range(chat_before, Game.m.chat.size()):
			if Game.m.chat[i].speaker == target:
				replied = true
				break
		if not replied:
			await tree.process_frame
	ok += _expect(fails, replied, "обвинённый %s не ответил" % target.name)

	# позвать с собой — кто-нибудь согласится; кольцо уговора; ночью вместе к одной двери
	Game.director.public_susp[0] = 0.0      # старожил мог назвать тебя упырём — тогда не согласится никто
	var partner: Villager = null
	for b: Villager in bots:
		if b == target:
			continue
		Nav.handle_intent(Intent.FIELD_TAP, {"pos": cr.figures[b.id].hit_rect_global().get_center()}, day)
		await _frames(tree, 2)
		var s1 := _sheet(day)
		if s1 == null:
			continue
		s1.close(1)
		await _frames(tree, 2)
		var s2 := _sheet(day)
		if s2 == null:
			continue
		s2.close(0)
		await _frames(tree, 4)
		if Game.director.brains[b.id].pact_id == 0:
			partner = b
			break
	ok += _expect(fails, partner != null, "никто из жителей не согласился ночевать вместе")
	if partner != null:
		ok += _expect(fails, cr.figures[partner.id].pact, "над %s нет кольца уговора" % partner.name)
		Game.end_day()
		await _settle(tree)
		if Game.m.phase == Match.Phase.VOTE:
			Game.vote(-1)
			await _settle(tree)
			Game.proceed()
			await _settle(tree)
		# колокол: ты бежишь к дому из уговора, напарник бежит туда же сам
		(Nav.host.current as NightScreen).select_house(0)
		await _settle(tree)
		var nearest := func(pos: Vector2) -> int:
			var best := -1
			for k in range(cr.view.open_count):
				if best < 0 or pos.distance_to(cr.view.def.shelters[k].pos) < pos.distance_to(cr.view.def.shelters[best].pos):
					best = k
			return best
		var at_door: bool = Game.run_choices.get(partner.id, -1) == 0 and nearest.call(cr.figures[0].position) == 0 and nearest.call(cr.figures[partner.id].position) == 0
		ok += _expect(fails, at_door, "ночью вы и %s не пошли к одному дому" % partner.name)
		Game.choose_house(0)
		await _settle(tree)
		var same := false
		for seat: Match.Seat in Game.m.seats:
			var inn := seat.inside() + seat.queue
			if inn.has(Game.m.player()) and inn.has(partner):
				same = true
		ok += _expect(fails, same, "ночью %s не пришёл к той же двери, что и вы" % partner.name)
		if Game.m.phase == Match.Phase.DOOR:
			if Game.door_role() == Match.DoorRole.GUEST:
				Game.plea("beg")
				await _settle(tree)
				Game.proceed()
			else:
				var none: Array[int] = []
				Game.admit(none)
			await _settle(tree)

	# после ночи значки совпадают с отчётом
	if Game.m != null and Game.m.report != null:
		var wrong := PackedStringArray()
		for e: NightReport.Entry in Game.m.report.entries:
			var want := ""
			var who: Array[Villager] = []
			match e.kind:
				NightReport.Kind.SURVIVED_STREET:
					want = "street"
					who = [e.who]
				NightReport.Kind.LIAR:
					want = "liar"
					who = [e.who]
				NightReport.Kind.KILLED_INSIDE:
					want = "death"
					who = e.others
			for v: Villager in who:
				if v.alive and cr.figures.has(v.id) and not cr.figures[v.id].badges.has(want) and cr.figures[v.id].badges.size() < 2:
					wrong.append("%s без значка %s" % [v.name, want])
		ok += _expect(fails, wrong.is_empty(), "значки не совпали с отчётом ночи: %s" % ", ".join(wrong))

	print("=== живое поле: %d проверок ===" % (ok + fails.size()))
	if fails.is_empty():
		print("ИТОГ: OK — тап по жителю, глаз подозрения, значки улик и уговор работают")
		tree.quit(0)
	else:
		for f: String in fails:
			print("  ✗ " + f)
		print("ИТОГ: НАРУШЕНИЙ: %d" % fails.size())
		tree.quit(1)



# =============================================================
# Ввод (Task 9): быстрые фразы и своё поле. Клавиатура не закрывает ввод.
# =============================================================
static func input() -> void:
	var tree := Nav.get_tree()
	var problems: PackedStringArray = []
	var checks := 0
	var profiles: Array[Array] = []
	for sz: Vector2i in LAYOUT_SIZES:
		profiles.append([sz, Vector4(-1, -1, -1, -1)])
	profiles.append_array(LAYOUT_CUTOUTS)
	for prof: Array in profiles:
		var sz: Vector2i = prof[0]
		Nav.frame.debug_insets = prof[1]
		Nav.frame.debug_keyboard = -1.0
		tree.root.size = sz
		await _frames(tree, 3)
		Nav.frame.refresh()
		Nav.start_match()
		await _settle(tree)
		Game.hold(&"test")
		Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
		Game._feed_gen += 1
		Game.release(&"test")
		await _settle(tree)
		var tag := "%d×%d" % [sz.x, sz.y]
		var day := Nav.host.current as DayScreen
		var vp := Nav.frame.get_viewport_rect().size
		for child: Node in day.get_children():
			if child is TextSheet:
				(child as TextSheet).close("")
		await _frames(tree, 2)

		day._write_flow()
		await _frames(tree, 3)
		var ts := _text_sheet(day)
		checks += 1
		if ts == null:
			problems.append("%s: «Сказать…» не открыло окно" % tag)
			continue
		var chips: Array[Button] = []
		for c: Node in ts.quick_box.get_children():
			if c is Button:
				chips.append(c)
		if chips.size() < 5:
			problems.append("%s: быстрых фраз %d, ждём не меньше 5" % [tag, chips.size()])
		for b: Button in chips:
			var r := b.get_global_rect()
			var f := b.get_theme_font("font")
			var need := f.get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, b.get_theme_font_size("font_size")).x
			if r.size.x + 1.0 < need or r.end.x > vp.x + 1.0 or r.position.x < -1.0 or r.size.y < MIN_TOUCH - 0.5:
				problems.append("%s: быстрая фраза «%s» обрезана, мала или за краем" % [tag, b.text.left(24)])
		# фраза с домом: сказано и засчитано как объявление ночлега
		var house_text := chips[0].text if not chips.is_empty() else ""
		if not chips.is_empty():
			chips[0].pressed.emit()
			await _frames(tree, 3)
			var said := false
			for l: ChatLine in Game.m.chat:
				if l.kind == ChatLine.Kind.MINE and l.text == house_text:
					said = true
			if not said:
				problems.append("%s: быстрая фраза не попала в чат" % tag)
			if Game.m.player().announced_house != 0:
				problems.append("%s: «%s» не засчиталось как ночлег (дом %d)" % [tag, house_text, Game.m.player().announced_house])
		# клавиатура: поле и «Сказать» над ней, фразы спрятаны
		day._write_flow()
		await _frames(tree, 3)
		ts = _text_sheet(day)
		if ts != null:
			ts.field.grab_focus()
			var kb := roundf(vp.y * 0.42)
			Nav.frame.debug_keyboard = kb
			Nav.frame.refresh()
			await _frames(tree, 4)
			checks += 1
			var fr := ts.field.get_global_rect()
			var sr := ts.send_button.get_global_rect()
			if fr.end.y > vp.y - kb + 1.0 or sr.end.y > vp.y - kb + 1.0:
				problems.append("%s: клавиатура закрывает ввод (низ поля %d, кнопки %d, клавиатура с %d)" % [tag, int(fr.end.y), int(sr.end.y), int(vp.y - kb)])
			if fr.position.y < 0.0:
				problems.append("%s: поле ввода уехало за верх экрана" % tag)
			if ts.quick_box.visible:
				problems.append("%s: при открытой клавиатуре быстрые фразы не спрятались" % tag)
			ts.close("")
			Nav.frame.debug_keyboard = -1.0
			Nav.frame.refresh()
			await _frames(tree, 2)
	Nav.frame.debug_insets = Vector4(-1, -1, -1, -1)
	Nav.frame.debug_keyboard = -1.0
	print("=== ввод: %d проверок на %d типах экранов ===" % [checks, profiles.size()])
	if problems.is_empty():
		print("ИТОГ: OK — быстрые фразы работают, клавиатура не закрывает ввод")
		tree.quit(0)
	else:
		for pr: String in problems.slice(0, 25):
			print("  ✗ " + pr)
		print("ИТОГ: НАРУШЕНИЙ: %d" % problems.size())
		tree.quit(1)


static func _text_sheet(s: Node) -> TextSheet:
	for c: Node in s.get_children():
		if c is TextSheet and not c.is_queued_for_deletion():
			return c
	return null


# =============================================================
# Подсказки новичку (Task 10): три штуки, исчезают после действия, не возвращаются.
# =============================================================
static func hints() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	ok += _expect(fails, bool(ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", false)),
		"касания Android не преобразуются в нажатия интерфейса")
	await _frames(tree, 3)
	Nav.frame.refresh()
	Save.hints_seen.clear()
	var shown: Dictionary = {}
	var vp := Nav.frame.get_viewport_rect().size

	var door_seen := false
	for attempt in range(25):
		Nav.start_match()
		await _settle(tree)
		ok += _expect(fails, Nav.host.current.hint == null, "в прологе не должно быть подсказки")
		Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
		await _settle(tree)
		await _frames(tree, 5)
		var day := Nav.host.current as DayScreen
		if not Save.hint_seen("day"):
			ok += _check_hint(day, "day", vp, fails)
			shown["day"] = true
			var bots := Game.m.alive_bots()
			Nav.handle_intent(Intent.FIELD_TAP, {"pos": Nav.village.crowd.figures[bots[0].id].hit_rect_global().get_center()}, day)
			await _frames(tree, 3)
			var sh := _sheet(day)
			if sh != null:
				sh.close(-1)
			await _frames(tree, 2)
			ok += _expect(fails, day.hint == null and Save.hint_seen("day"), "дневная подсказка не исчезла после тапа по жителю")
		else:
			ok += _expect(fails, day.hint == null, "дневная подсказка вернулась после того, как её выполнили")
		Game.end_day()
		await _settle(tree)
		if Game.m.phase == Match.Phase.VOTE:
			Game.vote(-1)
			await _settle(tree)
			Game.proceed()
			await _settle(tree)
		await _frames(tree, 5)
		var night := Nav.host.current as NightScreen
		if night != null and Game.m.player().alive:
			if not Save.hint_seen("night"):
				ok += _check_hint(night, "night", vp, fails)
				shown["night"] = true
				Nav.handle_intent(Intent.CHOOSE_HOUSE, {"house": 0}, night)
				await _settle(tree)
				ok += _expect(fails, Save.hint_seen("night"), "ночная подсказка не засчиталась после выбора дома")
			else:
				ok += _expect(fails, night.hint == null, "ночная подсказка вернулась")
				Nav.handle_intent(Intent.CHOOSE_HOUSE, {"house": 0}, night)
				await _settle(tree)
		await _frames(tree, 5)
		if Game.m != null and Game.m.phase == Match.Phase.DOOR and Nav.host.current is DoorScreen:
			var ds := Nav.host.current as DoorScreen
			if not Save.hint_seen("door"):
				var inline := ds.find_child("DoorInlineHint", true, false) as Button
				ok += _expect(fails, inline != null and inline.get_parent() != ds and ds.hint == null,
					"подсказка двери должна прокручиваться вместе со списком")
				shown["door"] = true
				if ds.role == Match.DoorRole.GUEST:
					Nav.handle_intent(Intent.PLEA, {"plea": "beg"}, ds)
				else:
					var none: Array[int] = []
					Nav.handle_intent(Intent.ADMIT, {"ids": none}, ds)
				await _frames(tree, 3)
				ok += _expect(fails, Save.hint_seen("door"), "подсказка у двери не засчиталась после решения")
				door_seen = true
		if shown.size() == 3:
			break
	ok += _expect(fails, door_seen and shown.size() == 3, "показано подсказок: %s — ждём день, ночь и дверь" % ", ".join(PackedStringArray(shown.keys())))

	# перезапуск: увиденные подсказки не возвращаются
	Save.flush()
	Save.load_all()
	ok += _expect(fails, Save.hint_seen("day") and Save.hint_seen("night") and Save.hint_seen("door"),
		"после перезапуска подсказки забылись")
	Nav.start_match()
	await _settle(tree)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	await _settle(tree)
	await _frames(tree, 5)
	ok += _expect(fails, Nav.host.current.hint == null, "подсказка вернулась в новой партии")

	# сброс через настройки
	Nav.show_settings()
	await _settle(tree)
	var st := Nav.host.current as SettingsScreen
	Nav.handle_intent(Intent.BACK, {"cfg": st.cfg, "haptics": st.haptics, "reset_hints": true}, st)
	await _settle(tree)
	ok += _expect(fails, not Save.hint_seen("day") and not Save.hint_seen("night") and not Save.hint_seen("door"),
		"кнопка «Показать подсказки заново» не сбросила подсказки")

	print("=== подсказки: %d проверок ===" % (ok + fails.size()))
	if fails.is_empty():
		print("ИТОГ: OK — три подсказки, исчезают после действия и не возвращаются")
		tree.quit(0)
	else:
		for f: String in fails:
			print("  ✗ " + f)
		print("ИТОГ: НАРУШЕНИЙ: %d" % fails.size())
		tree.quit(1)


static func _check_hint(s: Screen, id: String, vp: Vector2, fails: PackedStringArray) -> int:
	var n := 0
	n += _expect(fails, s.hint != null and is_instance_valid(s.hint), "подсказка «%s» не показалась" % id)
	if s.hint == null:
		return n
	var r := s.hint.card_rect_global()
	n += _expect(fails, r.position.x >= -1.0 and r.end.x <= vp.x + 1.0 and r.position.y >= -1.0 and r.end.y <= vp.y + 1.0,
		"подсказка «%s» за краем экрана: %s" % [id, r])
	n += _expect(fails, not s.hint.text.is_empty() and r.size.y > 30.0, "подсказка «%s» пустая" % id)
	n += _expect(fails, r.size.y < vp.y * 0.4, "подсказка «%s» высотой %d px — больше 40%% экрана" % [id, int(r.size.y)])
	var lr := s.hint.text_rect_global()
	n += _expect(fails, r.grow(1.0).encloses(lr), "текст подсказки «%s» вылезает из карточки (текст %s, карточка %s)" % [id, lr, r])
	var blocks := false
	for c: Control in _controls(s.hint) + ([s.hint] as Array[Control]):
		if c.mouse_filter != Control.MOUSE_FILTER_IGNORE:
			blocks = true
	n += _expect(fails, not blocks, "подсказка «%s» перехватывает касания" % id)
	return n



# =============================================================
# Сложность, метка «Вы», предложение после партии (Task 11–13).
# =============================================================
static func difficulty() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	var keep_games: int = Save.stats["games"]

	# 1. Первый запуск — лёгкая
	var cf_path := ProjectSettings.globalize_path(Save.SETTINGS_PATH)
	var backup := FileAccess.get_file_as_string(Save.SETTINGS_PATH) if FileAccess.file_exists(Save.SETTINGS_PATH) else ""
	if FileAccess.file_exists(Save.SETTINGS_PATH):
		DirAccess.remove_absolute(cf_path)
	Save.load_all()
	ok += _expect(fails, not Save.howto_seen, "при первом запуске «Как играть» уже отмечено просмотренным")
	Save.howto_seen = true      # этот тест про сложность; показ «Как играть» проверяет --howto
	ok += _expect(fails, Save.difficulty == "easy" and Save.config.players == 5 and Save.config.player_always_human,
		"первый запуск не на лёгкой: %s, %d жителей" % [Save.difficulty, Save.config.players])

	# 2. Меню: ступени, подсветка, строка о партии
	Nav.show_menu()
	await _settle(tree)
	var menu := Nav.host.current as MenuScreen
	var play := menu.find_child("Start", true, false) as Button if menu != null else null
	var normal_b := menu._diff_buttons.get("normal") as Button if menu != null else null
	var easy_b := menu._diff_buttons.get("easy") as Button if menu != null else null
	ok += _expect(fails, play != null and normal_b != null, "в меню нет кнопки одиночной игры или выбора сложности")
	ok += _expect(fails, easy_b != null and easy_b.theme_type_variation == &"RowOn", "в меню не подсвечена текущая ступень")
	if normal_b != null:
		normal_b.pressed.emit()
		await _frames(tree, 2)
		ok += _expect(fails, Save.difficulty == "normal" and Save.config.players == 7, "«Обычная» не включилась")
		ok += _expect(fails, normal_b.theme_type_variation == &"RowOn" and menu._diff_note.text.contains("7 жителей"),
			"подсветка или строка о партии не обновились: «%s»" % menu._diff_note.text)
	if play != null:
		play.pressed.emit()
		await _settle(tree)
		ok += _expect(fails, Game.m != null and Game.m.villagers.size() == 7, "«Играть» начало не ту партию")

	# 3. На лёгкой вы всегда человек
	Save.set_difficulty("easy")
	var upyr_times := 0
	for g in range(40):
		Game.start(Save.config)
		if Game.m.player().is_upyr:
			upyr_times += 1
	ok += _expect(fails, upyr_times == 0, "на лёгкой игрок оказался упырём %d раз из 40" % upyr_times)

	# 4. Предложения после партии
	ok += await _offer_case(tree, "normal", false, 0, "easy", fails)
	ok += await _offer_case(tree, "easy", false, 0, "", fails)
	ok += await _offer_case(tree, "easy", true, 1, "normal", fails)
	ok += await _offer_case(tree, "easy", true, 0, "", fails)
	ok += await _offer_case(tree, "hard", true, 1, "", fails)
	Save.set_settings(Difficulty.preset("normal"), Save.haptics)
	ok += await _offer_case(tree, "custom", false, 0, "", fails)

	# принять предложение — новая партия уже на другой ступени
	Save.set_difficulty("normal")
	Save.win_streak = 0
	await _finish_match(tree, false)
	var end := Nav.host.current as EndScreen
	var easier := _find_button(end, "Сделать легче") if end != null else null
	ok += _expect(fails, easier != null, "на итоге нет кнопки «Сделать легче»")
	if easier != null:
		easier.pressed.emit()
		await _settle(tree)
		ok += _expect(fails, Save.difficulty == "easy" and Game.m != null and Game.m.villagers.size() == 5,
			"«Сделать легче» не перевело на лёгкую")

	# 5. Настройки: ступень, затем ползунок — своя
	Save.set_difficulty("normal")
	Nav.show_settings()
	await _settle(tree)
	var st := Nav.host.current as SettingsScreen
	var game_tab: Button = null
	for c: Control in _controls(st):
		if c is Button and c.name == "Tab_game":
			game_tab = c
			break
	if game_tab != null:
		game_tab.pressed.emit()
		await _frames(tree, 2)
	var hard_b := _find_button(st, "Сложная")
	if hard_b != null:
		hard_b.pressed.emit()
		await _frames(tree, 2)
	ok += _expect(fails, st.difficulty == "hard" and st.cfg.players == 10, "в настройках «Сложная» не выбралась")
	var slider: HSlider = null
	for c: Control in _controls(st):
		if c is HSlider and not c.name.begins_with("Volume_"):      # ползунок баланса, а не громкости
			slider = c
			break
	if slider != null:
		slider.value = slider.value - 1.0
		await _frames(tree, 1)
	ok += _expect(fails, st.difficulty == "custom", "после ползунка сложность не стала «Своей»")
	root_back(tree)
	await _settle(tree)
	ok += _expect(fails, Save.difficulty == "custom", "«Своя» сложность не сохранилась при выходе из настроек")
	Save.flush()
	Save.load_all()
	ok += _expect(fails, Save.difficulty == "custom", "после перезапуска сложность забылась")

	# 6. Метка «Вы»
	Save.set_difficulty("easy")
	Save.stats["games"] = 0
	Nav.start_match()
	await _settle(tree)
	var me: VillagerFigure = Nav.village.crowd.figures[0]
	var vp := Nav.frame.get_viewport_rect().size
	ok += _expect(fails, me.highlight, "в прологе нет метки «Вы»")
	var mr := me.marker_rect_global()
	ok += _expect(fails, mr.position.x >= 0.0 and mr.end.x <= vp.x and mr.position.y >= 0.0 and mr.end.y <= Nav.scrim.top,
		"метка «Вы» за краем поля: %s" % mr)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	await _settle(tree)
	ok += _expect(fails, me.highlight, "в первой партии днём нет метки «Вы»")
	Save.stats["games"] = 5
	Nav.start_match()
	await _settle(tree)
	me = Nav.village.crowd.figures[0]
	ok += _expect(fails, me.highlight, "в прологе опытного игрока нет напоминания «Вы»")
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	await _settle(tree)
	ok += _expect(fails, not me.highlight, "у опытного игрока метка «Вы» не прячется днём")
	Save.stats["games"] = keep_games

	# 7. Ступени идут от лёгкой к сложной
	var rates := {}
	for d: String in Difficulty.LADDER:
		rates[d] = balance(Difficulty.preset(d), 800).people_win
	print("доля побед людей: лёгкая %.1f%%, обычная %.1f%%, сложная %.1f%%" % [100.0 * rates["easy"], 100.0 * rates["normal"], 100.0 * rates["hard"]])
	ok += _expect(fails, rates["easy"] > rates["normal"] + 0.15 and rates["normal"] > rates["hard"] + 0.02 and rates["hard"] > 0.3,
		"ступени не идут от лёгкой к сложной")

	if backup != "":
		var f := FileAccess.open(Save.SETTINGS_PATH, FileAccess.WRITE)
		f.store_string(backup)
		f.close()
		Save.load_all()

	print("=== сложность и метка «Вы»: %d проверок ===" % (ok + fails.size()))
	if fails.is_empty():
		print("ИТОГ: OK — лёгкий старт, выбор сложности, предложение после партии и метка «Вы» работают")
		tree.quit(0)
	else:
		for f2: String in fails:
			print("  ✗ " + f2)
		print("ИТОГ: НАРУШЕНИЙ: %d" % fails.size())
		tree.quit(1)


static func root_back(tree: SceneTree) -> void:
	tree.root.propagate_notification(Node.NOTIFICATION_WM_GO_BACK_REQUEST)


static func _find_button(root: Node, text_start: String) -> Button:
	if root == null:
		return null
	for c: Control in _controls(root):
		if c is Button and (c as Button).text.begins_with(text_start) and c.is_visible_in_tree():
			return c
	return null


## Довести партию до итога с нужным исходом для игрока.
static func _finish_match(tree: SceneTree, player_wins: bool) -> void:
	Nav.start_match()
	await _settle(tree)
	var human := not Game.m.player().is_upyr
	Game.m.winner = Match.Team.PEOPLE if (player_wins == human) else Match.Team.UPYRI
	Game.m.phase = Match.Phase.MORNING
	Game.m.end_morning()
	await _settle(tree)


static func _offer_case(tree: SceneTree, diff: String, win: bool, streak_before: int, want: String, fails: PackedStringArray) -> int:
	if diff != "custom":
		Save.set_difficulty(diff)
	Save.win_streak = streak_before
	await _finish_match(tree, win)
	var end := Nav.host.current as EndScreen
	var got := end.offer if end != null else "?"
	var has_card := end != null and (_find_button(end, "Сделать легче") != null or _find_button(end, "Попробовать сложнее") != null)
	var good := got == want and has_card == (want != "")
	return _expect(fails, good, "%s, %s (серия до этого %d): предложено «%s», ждали «%s»" % [
		Difficulty.NAMES[diff], "победа" if win else "поражение", streak_before, got, want])



# =============================================================
# «Как играть»: полный справочник из меню, доступный по желанию.
# =============================================================
static func howto() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()
	Save.howto_seen = false
	# Проверяем, что справочник не блокирует первый запуск одиночной игры.
	Save.stats["games"] = maxi(1, int(Save.stats["games"]))

	Nav.show_menu()
	await _settle(tree)
	var start := Nav.host.current.find_child("Start", true, false) as Button
	ok += _expect(fails, start != null, "в меню нет кнопки одиночной игры")
	if start != null:
		start.pressed.emit()
		await _settle(tree)
	var h := Nav.host.current as HowToScreen
	ok += _expect(fails, h == null and Game.active(), "первый запуск одиночной игры заблокирован справочником")
	ok += _expect(fails, not Save.howto_seen, "справочник автоматически отметил себя просмотренным")

	Nav.show_menu()
	await _settle(tree)
	Nav.handle_intent(Intent.OPEN_HOWTO, {}, Nav.host.current)
	await _settle(tree)
	h = Nav.host.current as HowToScreen
	ok += _expect(fails, h != null, "кнопка «Как играть» в меню не открыла справочник")
	if h != null:
		var backdrop := h.find_child("HowToBackdrop", true, false) as TextureRect
		ok += _expect(fails, backdrop != null and backdrop.texture != null and backdrop.size.is_equal_approx(h.size),
			"справочник не получил полноэкранный атмосферный фон")
		ok += _expect(fails, h.body.get_child_count() == 1 and h.body.find_child("GuideCard", true, false) != null,
			"текст и иллюстрация страницы не собраны в одну карточку")
		var host_h := Nav.host.size.y
		ok += _expect(fails, h.page_count() == HowToScreen.PAGES.size(),
			"в справочнике показано %d карточек вместо %d" % [h.page_count(), HowToScreen.PAGES.size()])
		for pg in range(h.page_count()):
			var ar := h.art.get_global_rect()
			if pg == 0:
				ok += _expect(fails, h.art._building != null and h.art._building.resource_path.ends_with("proportions/house_scaled_day.png"),
					"первая иллюстрация справки использует актуальный масштаб дома и входа")
			elif pg == 1:
				ok += _expect(fails, h.art._building != null and h.art._building.resource_path.ends_with("proportions/house_scaled_night.png"),
					"ночная иллюстрация справки использует актуальный масштаб дома и входа")
			var art_cap := h.size.y * 0.38
			ok += _expect(fails, h.page == pg and ar.size.y >= 140.0 and ar.size.y <= art_cap,
				"карточка %d: высота иллюстрации %d превышает бюджет %d" % [pg + 1, int(ar.size.y), int(art_cap)])
			var inside := true
			for f: VillagerFigure in h.art.figures:
				if not ar.grow(2.0).encloses(f.body_rect_global()) or not ar.grow(2.0).encloses(f.label_rect_global()):
					inside = false
			ok += _expect(fails, inside and not h.art.figures.is_empty(), "карточка %d: фигурка или имя обрезаны иллюстрацией" % (pg + 1))
			ok += _expect(fails, not _all_text(h.body).contains("{") and not _all_text(h.body).contains("howto."), "карточка %d: метка подстановки или ключ вместо текста" % (pg + 1))
			var last := pg == h.page_count() - 1
			ok += _expect(fails, h.body.find_child("Row_" + (String(HowToScreen.PAGES[pg][3][0][0]) if not (HowToScreen.PAGES[pg][3] as Array).is_empty() else "-"), true, false) != null or (HowToScreen.PAGES[pg][3] as Array).is_empty(),
				"карточка %d: нет строк со значками" % (pg + 1))
			for row: Array in HowToScreen.PAGES[pg][3]:
				ok += _expect(fails, h.body.find_child("Row_" + String(row[0]), true, false) != null,
					"карточка %d: нет значка %s" % [pg + 1, String(row[0])])
			var btn := _find_button(h, "Понятно" if last else "Дальше")
			ok += _expect(fails, btn != null, "карточка %d: нет кнопки «%s»" % [pg + 1, "Понятно" if last else "Дальше"])
			if btn != null:
				btn.pressed.emit()
				await _settle(tree)
		ok += _expect(fails, Nav.host.current is MenuScreen and Save.howto_seen, "закрытие справочника не вернуло в меню")

	Save.flush()
	Save.load_all()
	ok += _expect(fails, Save.howto_seen, "после перезапуска просмотр справочника не сохранился")

	# И после просмотра справочника игра запускается сразу.
	Save.howto_seen = false
	start = Nav.host.current.find_child("Start", true, false) as Button
	ok += _expect(fails, start != null, "в меню нет кнопки одиночной игры")
	if start != null:
		start.pressed.emit()
	await _settle(tree)
	ok += _expect(fails, Nav.host.current is not HowToScreen and Game.active(), "повторный запуск снова заблокирован справочником")

	Nav.show_menu()
	await _settle(tree)
	Nav.show_howto()
	await _settle(tree)
	h = Nav.host.current as HowToScreen
	ok += _expect(fails, h != null, "справочник нельзя открыть из меню")
	if h != null:
		ok += _expect(fails, h.page_count() == HowToScreen.PAGES.size(), "открыта не вся справка")
		var close := _find_button(Nav.host.current, "Закрыть")
		ok += _expect(fails, close != null, "в справочнике нет кнопки «Закрыть»")
		if close != null:
			close.pressed.emit()
			await _settle(tree)
		ok += _expect(fails, Nav.host.current is MenuScreen, "«Закрыть» не вернуло в меню")

	Nav.show_howto()
	await _settle(tree)
	root_back(tree)
	await _settle(tree)
	ok += _expect(fails, Nav.host.current is MenuScreen, "«Назад» в «Как играть» не вернуло в меню")

	Save.flush()
	Save.load_all()
	# В кампании правила появляются в своих фазах. Отдельная справка свободно открывается из меню.
	Save.howto_seen = true
	Nav.handle_intent(Intent.PLAY_CHAPTER, {"id": "a1c1"}, Nav.host.current)
	await _settle(tree)
	ok += _expect(fails, not (Nav.host.current is HowToScreen), "кампания открыла справочник перед первой главой")
	ok += _expect(fails, Game.chapter.get("id", "") == "a1c1", "первая глава не запустилась из кампании")
	if Game.director != null:
		var exchange := Game.director.day_exchange()
		ok += _expect(fails, exchange.size() == 2 and exchange[0].speaker != exchange[1].speaker
			and not exchange[0].asks_player and not exchange[1].asks_player,
			"разговор двух ботов не создан или открыл вопрос игроку")

	# Сцена использует записанное событие и не придумывает участника.
	if Game.director != null and Game.m != null and not Game.m.alive_bots().is_empty():
		var saved_memory := Save.campaign_memory.duplicate(true)
		var resident: Villager = Game.m.alive_bots()[0]
		if resident.story_id >= 0 and resident.guest_id.is_empty():
			Save.campaign_memory.clear()
			Save.campaign_memory.append({"ch": "a1c1", "kind": "broken", "who": resident.story_id, "day": 1, "knew": []})
			Game.director.chapter_id = "a1c2"
			Game.m.day = 1
			var memory_lines := Game.director.campaign_memory_scene()
			ok += _expect(fails, memory_lines.size() == 1 and memory_lines[0].speaker == resident and memory_lines[0].text.contains("обещал"),
				"нарушенное обещание не вызвало сцену с нужным жителем")
			resident.alive = false
			ok += _expect(fails, Game.director.campaign_memory_scene().is_empty(), "погибший житель появился в сцене памяти")
			resident.alive = true
			Game.director.chapter_id = "a1c1"
			ok += _expect(fails, Game.director.campaign_memory_scene().is_empty(), "сцена использует событие текущей главы")
			Save.campaign_memory = saved_memory

	Nav.show_menu()
	await _settle(tree)
	ok += _expect(fails, Nav.host.current is MenuScreen and Game.m == null and not Game.held(),
		"выход с открытой сюжетной сцены оставил партию или паузу")
	print("=== «Как играть»: %d проверок ===" % (ok + fails.size()))
	if fails.is_empty():
		print("ИТОГ: OK — одиночная игра запускается сразу, справочник открывается отдельно из меню")
		tree.quit(0)
	else:
		for f2: String in fails:
			print("  ✗ " + f2)
		print("ИТОГ: НАРУШЕНИЙ: %d" % fails.size())
		tree.quit(1)



# =============================================================
# Ночь на картинке (Task 16–17): сумерки, выбор дома тапом, кто куда идёт.
# =============================================================
static func night() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()
	Save.set_difficulty("easy")
	var v := Nav.village

	Nav.start_match()
	await _settle(tree)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	await _settle(tree)
	ok += _expect(fails, v.eyes.visible_pairs() == 0, "днём в темноте видны глаза")

	# Воспроизводим сбой CI: вопрос уже открыт, когда экран дня сменяется ночью.
	Game._feed_gen += 1
	var day_screen := Nav.host.current as DayScreen
	var question := ChatLine.say(Game.m.villagers[1], SocialContent.question("alibi", Game.m.player().name, Game.m.rng))
	question.asks_player = true
	question.question_kind = "alibi"
	var speaker_figure: VillagerFigure = v.crowd.figures.get(question.speaker.id)
	var followup := ChatLine.say(Game.m.villagers[2], "Подожди, у меня тоже есть вопрос.")
	followup.asks_player = true
	followup.question_kind = "alibi"
	if _text_sheet(day_screen) == null:
		day_screen._question_prompt_open = false
		day_screen.append_line(question)
		ok += _expect(fails, _text_sheet(day_screen) == null and day_screen._question_button.visible,
			"реплика открыла окно без действия или не оставила кнопку ответа")
		ok += _expect(fails, day_screen._pending_question == question and is_instance_valid(speaker_figure) and speaker_figure.highlight,
			"важный вопрос не закрепил говорящего и не выделил его на карте")
		day_screen.append_line(followup)
		ok += _expect(fails, day_screen._pending_question == question and day_screen._pending_questions.size() == 2
			and day_screen._question_button.text.contains(L.t("day.questions_waiting", {"n": 1})),
			"новый вопрос вытеснил ожидающий вместо добавления в очередь")
		day_screen._question_button.pressed.emit()
	await _frames(tree, 3)
	ok += _expect(fails, _text_sheet(day_screen) != null and Game.held_by(&"dialog"), "вопрос перед ночью не открылся или не остановил время")
	ok += _expect(fails, day_screen._pending_question == question and day_screen._question_button.visible,
		"вопрос и кнопка ответа исчезли до реакции игрока")
	var canceled_prompt := _text_sheet(day_screen)
	if canceled_prompt != null:
		canceled_prompt.close("")
	await _frames(tree, 3)
	ok += _expect(fails, day_screen._pending_question == question and day_screen._question_button.visible and not Game.held_by(&"dialog"),
		"после отмены вопрос пропал или оставил паузу")
	day_screen._question_button.pressed.emit()
	await _frames(tree, 3)
	var first_reply := _text_sheet(day_screen)
	ok += _expect(fails, first_reply != null and Game.held_by(&"dialog"), "вопрос нельзя открыть повторно после отмены")
	if first_reply != null and first_reply.quick_box.get_child_count() > 0:
		(first_reply.quick_box.get_child(0) as Button).pressed.emit()
	await _frames(tree, 3)
	var next_speaker: VillagerFigure = v.crowd.figures.get(followup.speaker.id)
	ok += _expect(fails, day_screen._pending_question == followup and day_screen._pending_questions.size() == 1
		and is_instance_valid(next_speaker) and next_speaker.highlight and not speaker_figure.highlight,
		"после ответа не показан следующий вопрос из очереди")
	day_screen._question_button.pressed.emit()
	await _frames(tree, 3)
	ok += _expect(fails, _text_sheet(day_screen) != null and Game.held_by(&"dialog"), "следующий вопрос не открыл окно ответа")

	# сумерки в живом темпе
	Juice.instant = false
	var d0 := v.draws
	var u0 := v.draw_usec_total
	Game.end_day()
	if Game.m.phase == Match.Phase.VOTE:
		Game.vote(-1)
		Game.proceed()
	var total := v.lights_total()
	var mid_lit := -1
	var t := 0.0
	while t < 2.6:
		await tree.process_frame
		t += tree.root.get_process_delta_time() if tree.root.get_process_delta_time() > 0.0 else 0.016
		if mid_lit < 0 and v.night > 0.5 and v.night < 0.8:
			mid_lit = v.lit_count()
	var redraws := v.draws - d0
	var avg_us := float(v.draw_usec_total - u0) / maxf(1.0, float(redraws))
	var eyes_max := 0
	for k in range(30):
		await tree.process_frame
		eyes_max = maxi(eyes_max, v.eyes.visible_pairs())
	Juice.instant = true
	ok += _expect(fails, not Game.held_by(&"dialog"), "после удаления дневного вопроса осталась пауза dialog")
	print("сумерки: перерисовок %d, в среднем %.1f мс на перерисовку, окон к середине %d из %d, глаз %d пар" % [redraws, avg_us / 1000.0, mid_lit, total, eyes_max])
	ok += _expect(fails, Nav.host.current is NightScreen and v.night > 0.99, "ночь не наступила полностью (%.2f)" % v.night)
	ok += _expect(fails, mid_lit >= 1 and mid_lit < total, "окна загорелись не по одному: к середине %d из %d" % [mid_lit, total])
	ok += _expect(fails, v.lit_count() == total, "к концу сумерек горят не все окна: %d из %d" % [v.lit_count(), total])
	ok += _expect(fails, eyes_max <= 2, "ночью за один показ появилось больше двух пар глаз (%d)" % eyes_max)
	ok += _expect(fails, redraws <= 70, "сумерки перерисовали посёлок %d раз — кадры будут проседать" % redraws)
	ok += _expect(fails, avg_us < 8000.0, "одна перерисовка посёлка %.1f мс — слишком долго" % (avg_us / 1000.0))

	# колокол: бег начался, отсчёт идёт, кнопки «Идти» нет
	var ns := Nav.host.current as NightScreen
	Game.hold(&"test")          # время бега стоит, пока проверяем выбор дома
	await _settle(tree)
	ok += _expect(fails, Game.run_on and Game.run_house == -1 and _find_button(ns, "Идти") == null, "колокол не начал бег или осталась кнопка «Идти»")
	ok += _expect(fails, Game.clock.running() and Game.clock.time_left() <= float(Game.m.config.run_seconds), "у колокола нет обратного отсчёта")

	# тап по дому
	var hr := v.house_hit_rect_global(0)
	ok += _expect(fails, hr.size.x >= 84.0 and hr.size.y >= 84.0, "зона касания дома меньше 84 px")
	Nav.handle_intent(Intent.FIELD_TAP, {"pos": hr.get_center()}, ns)
	await _settle(tree)
	var me: VillagerFigure = v.crowd.figures[0]
	ok += _expect(fails, ns.picked == 0 and v.selected_house == 0 and Game.run_house == 0,
		"тап по дому не выбрал его (выбран %d, на поле %d, бег %d)" % [ns.picked, v.selected_house, Game.run_house])
	# стоишь в очереди у выбранного дома: к нему ближе, чем к любому другому открытому
	var near_house := func(h: int) -> bool:
		for k in range(v.open_count):
			if k != h and me.position.distance_to(v.def.shelters[k].pos) <= me.position.distance_to(v.def.shelters[h].pos):
				return false
		return true
	ok += _expect(fails, near_house.call(0), "твоя фигурка не побежала к выбранному дому")
	Nav.handle_intent(Intent.FIELD_TAP, {"pos": v.house_hit_rect_global(1).get_center()}, ns)
	await _settle(tree)
	ok += _expect(fails, ns.picked == 1 and v.selected_house == 1 and Game.run_house == 1 and near_house.call(1),
		"выбор не перешёл на второй дом (выбран %d, на поле %d, бег %d, до двери %d)" % [ns.picked, v.selected_house, Game.run_house, int(me.position.distance_to(v.def.shelters[1].pos))])
	if v.open_count < v.def.shelters.size():
		var bh: HouseDef = v.def.shelters[v.open_count]
		Nav.handle_intent(Intent.FIELD_TAP, {"pos": v.to_global(bh.pos - Vector2(0, bh.size.y * 0.5))}, ns)
		await _settle(tree)
		ok += _expect(fails, ns.picked == 1, "тап по заколоченному дому сменил выбор")
	Nav.handle_intent(Intent.FIELD_TAP, {"pos": Nav.host.global_position + ns.field_rect_local().position + Vector2(10, 10)}, ns)
	await _settle(tree)
	ok += _expect(fails, ns.picked == 1, "тап по небу сменил выбор")

	# кто куда идёт — на табличках
	ok += _expect(fails, v.show_going and v.house_going == ns.going_counts(), "числа на табличках не совпадают с тем, кто куда собирался")

	# отпустили время: все добегают, ночь начинается раньше конца звона
	Game.release(&"test")
	var ran := 0.0
	while Game.m.phase == Match.Phase.NIGHT and ran < float(Game.m.config.run_seconds) + 2.0:
		await tree.process_frame
		ran += maxf(tree.root.get_process_delta_time(), 0.001)
	ok += _expect(fails, Game.m.phase != Match.Phase.NIGHT and Game.m.player().night_house == 1, "бег не привёл во второй дом (дом %d, фаза %s, бег %.2f, осталось %.2f, паузы %s)" % [Game.m.player().night_house, Match.Phase.keys()[Game.m.phase], Game.run_t, Game.clock.time_left(), str(Game.clock._holds)])
	ok += _expect(fails, Game.run_t < float(Game.m.config.run_seconds) - 0.5, "все добежали, а ночь ждала конца звона (%.1f с)" % Game.run_t)
	await _settle(tree)
	ok += _expect(fails, not v.show_going and v.selected_house == -1, "после ночи на поле осталась рамка или числа")

	print("=== ночь на картинке: %d проверок ===" % (ok + fails.size()))
	if fails.is_empty():
		print("ИТОГ: OK — сумерки по шагам, колокол и бег до дома тапом, кто куда идёт видно на поле")
		tree.quit(0)
	else:
		for f2: String in fails:
			print("  ✗ " + f2)
		print("ИТОГ: НАРУШЕНИЙ: %d" % fails.size())
		tree.quit(1)


## TASK-060: редкие глаза проверяются на 50 ночных переходах и скрыты вне партии.
static func eyes() -> void:
	var fails: PackedStringArray = []
	var ok := 0
	var eyes_view := Nav.village.eyes
	eyes_view.set_enabled(false)
	eyes_view._rng.seed = 607060
	eyes_view.night_rolls = 0
	var appearances := 0
	for i in range(50):
		eyes_view.set_enabled(true)
		eyes_view.set_night(0.0)
		eyes_view.set_night(1.0)
		var count := eyes_view._active_spots.size()
		if count > 0:
			appearances += 1
			ok += _expect(fails, count <= 2, "ночь %d: число пар глаз %d" % [i + 1, count])
			ok += _expect(fails, eyes_view._duration >= 2.0 and eyes_view._duration <= 4.0, "ночь %d: длительность %.2f с" % [i + 1, eyes_view._duration])
		var rolls := eyes_view.night_rolls
		eyes_view.set_night(1.0)
		ok += _expect(fails, eyes_view.night_rolls == rolls, "ночь %d проверена больше одного раза" % (i + 1))
		eyes_view.set_enabled(false)
	ok += _expect(fails, appearances >= 4 and appearances <= 26, "частота на 50 ночах: %d%%" % roundi(float(appearances) * 2.0))
	eyes_view.set_night(1.0)
	ok += _expect(fails, eyes_view.visible_pairs() == 0 and eyes_view.night_rolls == 50, "глаза видны вне ночного игрового экрана")
	print("редкие глаза: %d из 50 ночей" % appearances)
	if fails.is_empty():
		print("ИТОГ: OK — шанс 30%%, 1–2 пары, 2–4 секунды, одна проверка за ночь")
		Nav.get_tree().quit(0)
	else:
		for failure: String in fails:
			print("  ✗ " + failure)
		print("ИТОГ: НАРУШЕНИЙ: %d" % fails.size())
		Nav.get_tree().quit(1)


## TASK-061–066: менеджер погоды. Все 12 глав имеют профиль, эмиттеры создаются и удаляются,
## на эмиттер не больше 60 частиц, упрощённая графика режет их вдвое.
static func weather() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	var view := Nav.village
	var layer := view.weather
	ok += _expect(fails, layer != null, "в посёлке нет слоя погоды")
	Weather.enabled = true
	Weather.forced_season = -1
	view.set_simplified_graphics(false)
	view.set_weather(Weather.EMPTY.duplicate())
	ok += _expect(fails, layer.emitter_names().is_empty(), "пустая погода оставила эмиттеры: %s" % layer.emitter_names())

	# мягкая текстура теней и пылинок прозрачна по краям: иначе они рисуются светлыми квадратами с пятном внутри
	var soft_tex := view._soft_texture()
	await _frames(tree, 3)
	var soft_img := soft_tex.get_image()
	ok += _expect(fails, soft_img != null and not soft_img.is_empty(), "мягкая текстура не создала картинку")
	if soft_img != null and not soft_img.is_empty():
		var corners := maxf(soft_img.get_pixel(0, 0).a, maxf(soft_img.get_pixel(127, 0).a, maxf(soft_img.get_pixel(0, 127).a, soft_img.get_pixel(127, 127).a)))
		var sides := maxf(soft_img.get_pixel(64, 0).a, maxf(soft_img.get_pixel(127, 64).a, maxf(soft_img.get_pixel(64, 127).a, soft_img.get_pixel(0, 64).a)))
		ok += _expect(fails, corners < 0.01 and sides < 0.01, "мягкая текстура непрозрачна по краям (углы %.2f, стороны %.2f): тени и пыль станут квадратами" % [corners, sides])
		ok += _expect(fails, soft_img.get_pixel(64, 64).a > 0.8 and soft_img.get_pixel(64, 40).a < soft_img.get_pixel(64, 64).a,
			"мягкая текстура не светлее в центре (%.2f)" % soft_img.get_pixel(64, 64).a)
	var snow_tex := load(WeatherLayer.DIR + "snow_crystal_sheet_v2.png") as Texture2D
	var snow_ok := snow_tex != null and snow_tex.get_width() % 4 == 0 and snow_tex.get_height() % 4 == 0 and snow_tex.get_width() == snow_tex.get_height()
	var snow_coverage: Dictionary = {}
	if snow_ok:
		var snow_img := snow_tex.get_image()
		var cell_size := Vector2i(snow_img.get_width() / 4, snow_img.get_height() / 4)
		for fy in range(4):
			for fx in range(4):
				var strongest := 0.0
				var visible_samples := 0
				for iy in range(0, cell_size.y, 3):
					for ix in range(0, cell_size.x, 3):
						var alpha := snow_img.get_pixel(fx * cell_size.x + ix, fy * cell_size.y + iy).a
						strongest = maxf(strongest, alpha)
						if alpha > 0.25:
							visible_samples += 1
				snow_coverage[visible_samples] = true
				snow_ok = snow_ok and strongest >= 0.65 and visible_samples >= 5
		snow_ok = snow_ok and snow_coverage.size() >= 4
	ok += _expect(fails, snow_ok, "атлас снега должен содержать 16 прозрачных кристаллов разных размеров в квадратной сетке 4×4")
	var rain_tex := load(WeatherLayer.DIR + "rain_streak_sheet.png") as Texture2D
	var rain_ok := rain_tex != null and rain_tex.get_width() % 4 == 0 and rain_tex.get_height() % 4 == 0
	if rain_ok:
		var rain_img := rain_tex.get_image()
		var rain_cell := Vector2i(rain_img.get_width() / 4, rain_img.get_height() / 4)
		for fy in range(4):
			for fx in range(4):
				var strongest := 0.0
				var visible_samples := 0
				for iy in range(0, rain_cell.y, 4):
					for ix in range(0, rain_cell.x, 4):
						var alpha := rain_img.get_pixel(fx * rain_cell.x + ix, fy * rain_cell.y + iy).a
						strongest = maxf(strongest, alpha)
						if alpha > 0.2:
							visible_samples += 1
				rain_ok = rain_ok and strongest >= 0.65 and visible_samples >= 5
	ok += _expect(fails, rain_ok, "атлас дождя отсутствует, не делится на 4×4 или содержит плохо читаемый кадр")
	var leaf_tex := load(WeatherLayer.DIR + "leaf_autumn_detail_sheet.png") as Texture2D
	var leaf_ok := leaf_tex != null and leaf_tex.get_width() % 4 == 0 and leaf_tex.get_height() % 4 == 0
	if leaf_ok:
		var leaf_img := leaf_tex.get_image()
		var leaf_cell := Vector2i(leaf_img.get_width() / 4, leaf_img.get_height() / 4)
		for fy in range(4):
			for fx in range(4):
				var strongest := 0.0
				for iy in range(0, leaf_cell.y, 6):
					for ix in range(0, leaf_cell.x, 6):
						strongest = maxf(strongest, leaf_img.get_pixel(fx * leaf_cell.x + ix, fy * leaf_cell.y + iy).a)
				leaf_ok = leaf_ok and strongest >= 0.45
	ok += _expect(fails, leaf_ok, "атлас осенних листьев отсутствует, не делится на 4×4 или содержит пустой кадр")


	# Брызги и круги целиком остаются вне построек на всех четырёх картах.
	var original_def: VillageDef = view.def
	var original_titles: PackedStringArray = view.titles.duplicate()
	var original_open := view.open_count
	for map_id: String in ["default", "mill", "monastery", "station"]:
		var map_def := load(String(Campaign.MAPS[map_id])) as VillageDef
		view.set_village(map_def, mini(original_open, map_def.shelters.size()), original_titles)
		view.set_weather(Weather.state("a2c1", 2, Match.Event.RAIN))
		if map_id == "default":
			var rain_far := layer.emitter("rain_far") as CPUParticles2D
			var rain_back := layer.emitter("rain_back") as CPUParticles2D
			var rain_mid := layer.emitter("rain_mid") as CPUParticles2D
			var rain_near := layer.emitter("rain_near") as CPUParticles2D
			ok += _expect(fails, rain_far != null and rain_back != null and rain_mid != null and rain_near != null,
				"ливень не создал четыре слоя дождя")
			if rain_far != null and rain_back != null and rain_mid != null and rain_near != null:
				ok += _expect(fails, rain_far.initial_velocity_min < rain_back.initial_velocity_min
					and rain_back.initial_velocity_min < rain_mid.initial_velocity_min
					and rain_mid.initial_velocity_min < rain_near.initial_velocity_min,
					"скорость дождя не растёт от дальнего плана к переднему")
				ok += _expect(fails, rain_far.scale_amount_max < rain_back.scale_amount_max
					and rain_back.scale_amount_max < rain_mid.scale_amount_max
					and rain_mid.scale_amount_max < rain_near.scale_amount_max,
					"размер капель не растёт от дальнего плана к переднему")
				ok += _expect(fails, rain_far.texture == rain_tex and rain_near.texture == rain_tex,
					"слои дождя не используют новый атлас капель")
		layer.refresh_geometry()
		var splash_pts := layer.splash_points()
		var ripple_pts := layer.ripple_points()
		var splash_node := layer.emitter("splash") as CPUParticles2D
		var ripple_node := layer.emitter("ripples") as CPUParticles2D
		print("дождь %s: брызги %d/%d, рябь %d/%d, эмиттеры %s" % [map_id, splash_pts.size(), splash_node.emission_points.size() if splash_node != null else -1, ripple_pts.size(), ripple_node.emission_points.size() if ripple_node != null else -1, layer.emitter_names()])
		var bad_splash := 0
		var bad_ripple := 0
		for house: HouseDef in map_def.shelters + map_def.decor:
			var bounds := view.house_rect(house)
			for at: Vector2 in splash_pts:
				if bounds.grow(WeatherLayer.SPLASH_CLEARANCE).has_point(at):
					bad_splash += 1
			for at: Vector2 in ripple_pts:
				if bounds.grow(WeatherLayer.RIPPLE_CLEARANCE).has_point(at):
					bad_ripple += 1
		ok += _expect(fails, splash_pts.size() > 0 and bad_splash == 0,
			"%s: брызг %d, перекрытий построек %d" % [map_id, splash_pts.size(), bad_splash])
		ok += _expect(fails, bad_ripple == 0, "%s: рябь перекрывает постройки %d раз" % [map_id, bad_ripple])
		ok += _expect(fails, splash_node != null and splash_node.emission_points.size() == splash_pts.size(),
			"%s: эмиттер брызг не использует безопасные точки" % map_id)
		if ripple_pts.is_empty():
			ok += _expect(fails, ripple_node != null and not ripple_node.visible and not ripple_node.emitting,
				"%s: пустая рябь не отключена" % map_id)
		else:
			ok += _expect(fails, ripple_node != null and ripple_node.emission_points.size() == ripple_pts.size(),
				"%s: эмиттер ряби не использует безопасные точки" % map_id)
	view.set_village(original_def, original_open, original_titles)
	view.set_weather(Weather.EMPTY.duplicate())

	var seen_seasons := {}
	var by_season := {}
	for id: String in Campaign.ORDER:
		var ch := Campaign.chapter(id)
		var world: Dictionary = ch.get("world", {})
		var profile := String(world.get("weather_profile", ""))
		ok += _expect(fails, Weather.PROFILES.has(profile), "%s: нет описания погоды «%s»" % [id, profile])
		var st := Weather.state(id, 1)
		ok += _expect(fails, bool(st["active"]) and String(st["id"]) == profile, "%s: погода не взяла профиль главы" % id)
		ok += _expect(fails, Weather.season_id(int(st["season"])) == String(world.get("season", "")),
			"%s: сезон профиля %s не совпал с сезоном главы %s" % [id, Weather.season_id(int(st["season"])), world.get("season", "")])
		seen_seasons[int(st["season"])] = true
		for day in range(1, 5):
			for event: int in [Match.Event.NONE, Match.Event.RAIN, Match.Event.FOG, Match.Event.QUIET, Match.Event.MOON]:
				var s := Weather.state(id, day, event)
				ok += _expect(fails, float(s["power"]) >= 0.0 and float(s["power"]) <= 1.0, "%s день %d: сила осадков %.2f вне 0..1" % [id, day, float(s["power"])])
				ok += _expect(fails, float(s["fog"]) >= 0.0 and float(s["fog"]) <= 1.0, "%s день %d: туман %.2f вне 0..1" % [id, day, float(s["fog"])])
				ok += _expect(fails, float(s["cover"]) >= 0.0 and float(s["cover"]) <= 1.0, "%s день %d: снег %.2f вне 0..1" % [id, day, float(s["cover"])])
				var want := WeatherLayer.wanted(s)
				for key: String in want.keys():
					ok += _expect(fails, WeatherLayer.FULL.has(key) and int(WeatherLayer.FULL[key]) <= WeatherLayer.MAX_PARTICLES,
						"%s: у эмиттера %s больше %d частиц" % [id, key, WeatherLayer.MAX_PARTICLES])
					ok += _expect(fails, float(want[key]) >= 0.0 and float(want[key]) <= 1.0, "%s: сила эмиттера %s вне 0..1" % [id, key])
		# эмиттеры создаются и совпадают с описанием
		var day_state := Weather.state(id, 2)
		view.set_weather(day_state)
		var names := layer.emitter_names()
		var expected := PackedStringArray(WeatherLayer.wanted(day_state).keys())
		expected.sort()
		ok += _expect(fails, names == expected, "%s: эмиттеры %s, ожидались %s" % [id, names, expected])
		var emitters := layer.get_child_count() + view.far_weather.get_child_count()
		ok += _expect(fails, emitters == names.size(),
			"%s: в ближнем и дальнем слоях %d узлов при %d эмиттерах" % [id, emitters, names.size()])
		for key: String in names:
			ok += _expect(fails, layer.amount_of(key) >= 1 and layer.amount_of(key) <= WeatherLayer.MAX_PARTICLES,
				"%s: у %s %d частиц" % [id, key, layer.amount_of(key)])
		by_season[Weather.season_id(int(day_state["season"]))] = names
		# упрощённая графика режет вдвое
		view.set_simplified_graphics(true)
		for key: String in layer.emitter_names():
			var full := layer.target_count(key, float(WeatherLayer.wanted(day_state)[key]))
			ok += _expect(fails, layer.amount_of(key) <= maxi(1, ceili(float(full) * 0.5)),
				"%s: на упрощённой графике у %s %d частиц из %d" % [id, key, layer.amount_of(key), full])
		view.set_simplified_graphics(false)
		await _frames(tree, 2)
		# удаляются
		view.set_weather(Weather.EMPTY.duplicate())
		ok += _expect(fails, layer.get_child_count() == 0, "%s: после снятия погоды осталось %d узлов" % [id, layer.get_child_count()])
	ok += _expect(fails, seen_seasons.size() == 4, "в главах не все 4 сезона: %d" % seen_seasons.size())

	# правила сезонов
	var summer := WeatherLayer.wanted(Weather.state("a1c1", 1))
	var autumn := WeatherLayer.wanted(Weather.state("a2c1", 1))
	var winter := WeatherLayer.wanted(Weather.state("a3c1", 3))
	var spring := WeatherLayer.wanted(Weather.state("a4c2", 1))
	ok += _expect(fails, summer.has("fluff") and summer.has("ash") and summer.has("midges") and not summer.has("rain_far"), "лето: пух, пепел и мошкара без дождя: %s" % [summer.keys()])
	ok += _expect(fails, autumn.has("leaves") and autumn.has("rain_far") and autumn.has("ripples"), "осень: листья, дождь и рябь: %s" % [autumn.keys()])
	ok += _expect(fails, winter.has("flakes_far") and winter.has("flakes_mid") and winter.has("flakes_near") and winter.has("drift") and winter.has("grains"),
		"метель: снег трёх слоёв, позёмка и крупа: %s" % [winter.keys()])
	ok += _expect(fails, spring.has("drip") and not spring.has("rain_far") and not spring.has("flakes_far"), "весна: капель без осадков: %s" % [spring.keys()])
	ok += _expect(fails, float(Weather.state("a4c2", 1)["fog"]) >= 0.9, "весна: туман на угольном дворе слабее 0.9")
	ok += _expect(fails, float(Weather.state("a3c1", 3)["cover"]) > 0.5 and float(Weather.state("a1c1", 3)["cover"]) == 0.0, "снег лежит зимой и не лежит летом")

	# ночные события меняют погоду
	var rain_event := Weather.state("a1c1", 2, Match.Event.RAIN)
	ok += _expect(fails, int(rain_event["precip"]) == Weather.Precip.RAIN and float(rain_event["power"]) >= 0.85, "ливень не дал дождь летом")
	ok += _expect(fails, int(Weather.state("a3c1", 2, Match.Event.RAIN)["precip"]) == Weather.Precip.SNOW, "ливень зимой должен идти снегом")
	ok += _expect(fails, float(Weather.state("a1c1", 2, Match.Event.FOG)["fog"]) >= 0.9, "событие тумана не сгустило туман")
	var m := Match.new()
	m.chapter_id = "a3c1"
	m.day = 2
	m.night_event = Match.Event.RAIN
	ok += _expect(fails, int(Weather.for_match(m, Match.Phase.NIGHT)["precip"]) == Weather.Precip.SNOW, "ночью событие не учтено")
	ok += _expect(fails, float(Weather.for_match(m, Match.Phase.DAY)["power"]) < 0.85, "событие ночи осталось днём")

	# вне кампании: сезон по дате
	ok += _expect(fails, Weather.season_by_date(1) == Weather.Season.WINTER and Weather.season_by_date(4) == Weather.Season.SPRING \
		and Weather.season_by_date(7) == Weather.Season.SUMMER and Weather.season_by_date(10) == Weather.Season.AUTUMN, "сезон по месяцу")
	Weather.forced_season = Weather.Season.WINTER
	ok += _expect(fails, int(Weather.state("", 1)["season"]) == Weather.Season.WINTER and bool(Weather.state("", 1)["active"]), "быстрая партия не взяла сезон")
	ok += _expect(fails, int(Weather.for_menu()["precip"]) == Weather.Precip.NONE, "в меню идут осадки")
	Weather.forced_season = -1

	# время суток: пух днём, мошкара ночью
	view.set_weather(Weather.state("a1c1", 1))
	view.set_night(0.0)
	layer._tick(0.1)
	var fluff := layer.emitter("fluff") as CPUParticles2D
	var midges := layer.emitter("midges") as CPUParticles2D
	ok += _expect(fails, fluff != null and midges != null, "летом нет пуха или мошкары")
	if fluff != null and midges != null:
		ok += _expect(fails, fluff.emitting and not midges.emitting, "днём пух должен идти, мошкары нет")
		view.set_night(1.0)
		layer._tick(0.1)
		ok += _expect(fails, not fluff.emitting and midges.emitting, "ночью пуха нет, мошкара есть")
		ok += _expect(fails, midges.emission_points.size() == maxi(1, view.def.lamps.size()), "мошкара не у фонарей: точек %d" % midges.emission_points.size())
	view.set_night(0.0)

	# картинки и шейдеры: каждый эмиттер рисуется из файла-атласа, земля и тени идут шейдерами
	view.set_weather(Weather.state("a2c1", 2))
	for key: String in layer.emitter_names():
		var pr := layer.emitter(key) as CPUParticles2D
		ok += _expect(fails, pr.texture != null and pr.texture.get_width() >= 64, "у эмиттера %s нет картинки из атласа" % key)
		var cm := pr.material as CanvasItemMaterial
		ok += _expect(fails, cm != null and cm.particles_animation, "у эмиттера %s не включены кадры атласа" % key)
	for fx: GroundFx in [view.ground_fx, view.sky_fx]:
		ok += _expect(fails, fx != null and (fx.get_child(0) as ColorRect).material is ShaderMaterial, "слой земли или облаков без шейдера")
	view.set_weather(Weather.state("a3c1", 3))
	await _frames(tree, 2)
	var gmat := (view.ground_fx.get_child(0) as ColorRect).material as ShaderMaterial
	ok += _expect(fails, float(gmat.get_shader_parameter("cover")) > 0.5 and view.ground_fx.get_child(0).visible, "зимой снег на земле не включился в шейдере")
	ok += _expect(fails, GroundFx.grass_enabled, "анимация травы выключена")
	view.set_weather(Weather.state("a3c1", 3))
	await _frames(tree, 2)
	ok += _expect(fails, view.ground_fx.tuft_count() > 20 and view.ground_fx.tuft_count() <= GroundFx.MAX_TUFTS, "анимируемых пучков травы: %d" % view.ground_fx.tuft_count())
	view.set_weather(Weather.state("a2c1", 2))
	gmat = (view.ground_fx.get_child(0) as ColorRect).material as ShaderMaterial
	ok += _expect(fails, float(gmat.get_shader_parameter("cover")) == 0.0 and float(gmat.get_shader_parameter("wet")) > 0.4, "осенью дождь не намочил землю в шейдере")
	view.set_simplified_graphics(true)
	ok += _expect(fails, not view.sky_fx.visible, "на упрощённой графике остались тени облаков")
	view.set_simplified_graphics(false)

	# иней и влага на фигурах (TASK-067): шейдер ложится на жителей и хозяев места, на упрощённой графике его нет
	var probe := VillagerFigure.new()
	probe.setup("Проба", Nav.village.crowd.book.for_name("Проба", false), false)
	view.add_child(probe)
	view.set_weather(Weather.state("a3c1", 3))
	var fx := view.figure_fx()
	ok += _expect(fails, fx.x > 0.5 and fx.y < 0.2, "зимой иней должен быть сильным, влага слабой: %s" % fx)
	view.crowd.set_weather_fx(fx.x, fx.y)
	probe.set_weather_fx(fx.x, fx.y)
	ok += _expect(fails, probe._door_rig.material is ShaderMaterial and float(probe._door_rig.material.get_shader_parameter("frost")) > 0.5, "иней не лёг на фигуру")
	view.set_weather(Weather.state("a2c1", 2))
	fx = view.figure_fx()
	ok += _expect(fails, fx.y > 0.4 and fx.x < 0.2, "осенью в дождь должна быть влага: %s" % fx)
	probe.set_weather_fx(0.0, 0.0)
	ok += _expect(fails, _fx_clear(probe), "без погоды на фигуре остался иней или влага")
	view.set_simplified_graphics(true)
	ok += _expect(fails, view.figure_fx() == Vector2.ZERO, "на упрощённой графике остались иней и влага")
	view.set_simplified_graphics(false)
	probe.queue_free()
	for id: String in view.crowd.npcs.keys():
		var hn: Npc = view.crowd.npcs[id]
		ok += _expect(fails, hn.get_child_count() >= 2, "хозяин места %s без отдельного спрайта" % id)
	view.set_weather(Weather.EMPTY.duplicate())
	ok += _expect(fails, view.ground_fx.visible == (view.water_image() != null) and not view.sky_fx.visible
		and float(view.ground_fx._mat.get_shader_parameter("wet")) == 0.0,
		"выключение погоды убрало течение или оставило сырость и облака")

	# повтор без утечек
	for i in range(30):
		view.set_weather(Weather.state(Campaign.ORDER[i % Campaign.ORDER.size()], 1 + i % 4))
	ok += _expect(fails, layer.get_child_count() <= WeatherLayer.FULL.size(), "эмиттеры копятся: %d узлов" % layer.get_child_count())

	# погода в сценах и у двери (TASK-068)
	var wx := WeatherOverlay.new()
	wx.size = Vector2(200, 300)
	view.add_child(wx)
	wx.apply(Weather.state("a3c1", 3))
	ok += _expect(fails, wx.emitter_names() == PackedStringArray(["flakes_far", "flakes_near"]), "за дверью зимой нет снега: %s" % wx.emitter_names())
	wx.apply(Weather.state("a2c1", 2))
	ok += _expect(fails, wx.emitter_names() == PackedStringArray(["rain_far", "rain_near"]), "за дверью осенью нет дождя: %s" % wx.emitter_names())
	wx.apply(Weather.state("a1c1", 1))
	ok += _expect(fails, wx.emitter_names().is_empty(), "летом в ясный день за дверью осадки: %s" % wx.emitter_names())
	wx.apply(WeatherOverlay.state_for_frame("rain"))
	ok += _expect(fails, wx.emitter_names().size() == 2 and wx.particle_total() <= 2 * WeatherOverlay.MAX_PARTICLES, "явный дождь кадра сцены не пошёл")
	wx.queue_free()

	# выключенная погода не оставляет следов
	Weather.enabled = false
	view.set_weather(Weather.state("a3c1", 3))
	ok += _expect(fails, layer.get_child_count() == 0 and view.snow_cover == 0.0
		and float(view.ground_fx._mat.get_shader_parameter("cover")) == 0.0,
		"выключенная погода оставила эмиттеры или снег")
	Weather.enabled = true
	view.set_weather(Weather.EMPTY.duplicate())
	await _frames(tree, 2)
	_finish(fails, ok, "ПОГОДА", "12 глав, 4 сезона, эмиттеры создаются и удаляются, до 60 частиц на эмиттер")


## TASK-058/059: ореолы, упрощённая графика и степень ночного тонирования.
static func lights() -> void:
	var fails: PackedStringArray = []
	var ok := 0
	var benchmark := load("res://tests/light_benchmark.tscn") as PackedScene
	ok += _expect(fails, benchmark != null, "не загрузилась сцена сравнения bloom и LightHalo")
	var view := Nav.village
	var previous := Save.simplified_graphics
	Save.set_simplified_graphics(false)
	Nav.set_simplified_graphics(false)
	view.set_simplified_graphics(false)
	view.night = 0.0
	for halo: LightHalo in view._lamp_glows + view._house_glows:
		ok += _expect(fails, halo.color == view.def.lamp_color, "ореол не совпадает с цветом фонаря карты: %s" % halo.color)
		ok += _expect(fails, halo._sprite != null and halo._sprite.material is CanvasItemMaterial \
			and (halo._sprite.material as CanvasItemMaterial).blend_mode == CanvasItemMaterial.BLEND_MODE_ADD, "ореол не использует аддитивный материал")
	view.set_night(1.0)
	ok += _expect(fails, Nav._grade_material.get_shader_parameter("strength") > 0.99, "ночной цветовой слой не включён")
	# На переходе в сумерки свет и ореол плавно меняются вместе, не вспыхивая случайно.
	if not view._lamp_lights.is_empty() and not view._lamp_glows.is_empty():
		var saved_fuel := view.lamps_fueled
		view.set_lamps_fueled(view.def.lamps.size())
		view.set_night(minf(1.0, view._lamp_th[0] + 0.04))
		view._process(0.0)
		var initial := view._lamp_glows[0].intensity
		var stable := initial > 0.0
		for tick_index in range(30):
			view._process(0.0)
			stable = stable and absf(view._lamp_glows[0].intensity - initial) < 0.0001
		var expected_energy := 0.46 * view._lamp_on(0, view.night) * view._lamp_glows[0].flicker_factor()
		ok += _expect(fails, stable and absf(view._lamp_lights[0].energy - expected_energy) < 0.0001,
			"фонарь в сумерках мигает случайно или свет расходится с ореолом")
		view.set_lamps_fueled(saved_fuel)
	view.set_simplified_graphics(true)
	Save.set_simplified_graphics(true)
	Nav.set_simplified_graphics(true)
	ok += _expect(fails, view.fog().amount == 7 and view.dust().amount == 12, "упрощённый режим не снижает число частиц")
	ok += _expect(fails, Nav.grade_overlay.visible and Nav.grade_overlay.material == null
		and Nav.grade_overlay.color.a > 0.05,
		"в упрощённом режиме ночной экранный шейдер заменён лёгким цветовым слоем")

	# TASK-070: иней и влага на фигурах выключаются вместе с остальным
	var weather_was := Weather.enabled
	Weather.enabled = true
	view.set_simplified_graphics(false)
	view.set_weather(Weather.state("a3c1", 1))
	var fx_full := view.figure_fx()
	view.set_simplified_graphics(true)
	var fx_simple := view.figure_fx()
	ok += _expect(fails, fx_full.x > 0.05 and fx_simple == Vector2.ZERO,
		"зимой иней на фигурах %s, в упрощённой графике должен быть нулевым, а стал %s" % [fx_full, fx_simple])
	view.set_weather(Weather.EMPTY.duplicate())
	Weather.enabled = weather_was

	# TASK-070: 5 секунд подряд меньше 25 кадров включают упрощённую графику один раз
	var guard := PerfGuard.new()
	var hits := [0]
	var fast := 0.015625                  # 64 кадра в секунду; степени двойки, чтобы окна считались точно
	var slow := 0.125                     # 8 кадров в секунду
	guard.degraded.connect(func() -> void: hits[0] += 1)
	for i in range(128):
		guard.feed(fast)
	ok += _expect(fails, guard.fps > 55.0 and guard.low_streak == 0 and hits[0] == 0,
		"64 кадра в секунду распознаны как %.1f, серия низких окон %d" % [guard.fps, guard.low_streak])
	for i in range(32):
		guard.feed(slow)
	ok += _expect(fails, guard.low_streak == 4 and hits[0] == 0, "после 4 с по 8 кадров сигнал уже подан или серия %d" % guard.low_streak)
	for i in range(64):
		guard.feed(fast)
	ok += _expect(fails, guard.low_streak == 0 and hits[0] == 0, "хорошая секунда не оборвала серию")
	for i in range(32):
		guard.feed(slow)
	ok += _expect(fails, hits[0] == 0 and guard.low_streak == 4, "серия с перерывом дала сигнал")
	for i in range(8):
		guard.feed(slow)
	ok += _expect(fails, hits[0] == 1 and guard.triggered, "5 с по 8 кадров не дали сигнал ровно один раз (%d)" % hits[0])
	for i in range(100):
		guard.feed(slow)
	ok += _expect(fails, hits[0] == 1, "сигнал подан повторно")
	var spike := PerfGuard.new()
	for i in range(50):
		spike.feed(fast)
	spike.feed(3.0)                       # загрузка или сворачивание: одна долгая пауза
	for i in range(256):
		spike.feed(fast)
	ok += _expect(fails, not spike.triggered, "одиночная пауза посчитана за зависание")
	ok += _expect(fails, guard.counter_text().begins_with("FPS ") and guard.worst > 0.0 and guard.worst < 10.0,
		"счётчик кадров показывает «%s», худшее окно %.1f" % [guard.counter_text(), guard.worst])
	guard.reset_stats()
	ok += _expect(fails, guard.counter_text() == "FPS …", "сброс статистики не очистил счётчик")
	guard.free()
	spike.free()

	var perf_auto_before := Save.perf_auto_done
	Save.set_perf_auto_done(false)
	Save.set_simplified_graphics(false)
	Nav.set_simplified_graphics(false)
	Nav._on_perf_degraded()
	ok += _expect(fails, Save.simplified_graphics and Save.perf_auto_done and view.simplified_graphics and view.fog().amount == 7,
		"автоупрощение не включило графику")
	Save.set_simplified_graphics(false)
	Nav.set_simplified_graphics(false)
	Nav._on_perf_degraded()
	ok += _expect(fails, not Save.simplified_graphics and not view.simplified_graphics,
		"игра включила упрощённую графику повторно после выбора игрока")
	var lang_before := L.code
	L.use("ru")
	var ru_text := L.t("perf.auto_simplified")
	ok += _expect(fails, ru_text != "perf.auto_simplified" and ru_text.length() > 20, "нет русского сообщения об автоупрощении")
	for lang_code: String in L.LANGS:
		L.use(lang_code)
		var tr_text := L.t("perf.auto_simplified")
		ok += _expect(fails, tr_text.length() > 20 and (lang_code == "ru" or tr_text != ru_text),
			"нет сообщения об автоупрощении на языке %s" % lang_code)
	L.use(lang_before if not lang_before.is_empty() else "ru")
	ok += _expect(fails, not PerfGuard.counter_wanted(), "в безэкранном запуске счётчик кадров не должен показываться")
	Save.set_perf_auto_done(perf_auto_before)

	Save.set_simplified_graphics(previous)
	Nav.set_simplified_graphics(previous)
	view.set_simplified_graphics(previous)
	view.set_night(0.0)
	if fails.is_empty():
		print("ИТОГ: OK — янтарные аддитивные ореолы, ночной grade, режим упрощённой графики и автоупрощение по кадрам")
		Nav.get_tree().quit(0)
	else:
		for failure: String in fails:
			print("  ✗ " + failure)
		print("ИТОГ: НАРУШЕНИЙ: %d" % fails.size())
		Nav.get_tree().quit(1)


## TASK-056: имитация закрытия процесса и восстановления снимка второго дня.
static func checkpoint() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	Save.set_difficulty("easy")
	Nav.start_match()
	await _settle(tree)
	if Game.m != null and Game.m.phase == Match.Phase.PROLOGUE:
		Game.proceed()
		await _settle(tree)
	if Game.m == null or Game.m.phase != Match.Phase.DAY:
		ok += _expect(fails, false, "не удалось начать первый день для проверки снимка")
		_finish(fails, ok, "снимок дня", "")
		return
	# Входим в день 2 через тот же Match-путь. Сигнал DAY сохраняет снимок до плана ботов.
	Game.m.phase = Match.Phase.MORNING
	Game.m.day = 2
	Game.m.villagers[1].partner_id = Game.m.villagers[2].id
	Game.m.villagers[1].relationship = 3
	Game.m.begin_day()
	await _settle(tree)
	Game._feed_gen += 1
	Game.clock._holds.clear()
	var expected_cast := _checkpoint_cast_signature(Game.m)
	var expected_alive := Game.m.alive().size()
	var expected_map := Game.m.village.resource_path
	var expected_rng := Game.m.rng.state
	ok += _expect(fails, Game.has_day_checkpoint(), "снимок второго дня не записан до закрытия")
	var continue_screen := CrashScreen.new()
	ok += _expect(fails, continue_screen.title() == L.t("crash.saved_title"), "обычный перезапуск со снимком не предлагает продолжение дня")
	continue_screen.free()
	Nav.show_menu()
	await _settle(tree)
	ok += _expect(fails, Game.m == null and Game.has_day_checkpoint(), "выход в меню удалил снимок")
	Nav.show_settings()
	await _settle(tree)
	Nav.show_menu()
	await _settle(tree)
	var resume := Nav.host.current.find_child("Continue", true, false) as Button
	ok += _expect(fails, resume != null and Game.has_day_checkpoint(), "после настроек пропало продолжение дня")
	if resume != null:
		resume.pressed.emit()
		await _settle(tree)
	var resumed := Game.m != null
	ok += _expect(fails, resumed, "кнопка продолжения не восстановила день")
	if resumed and Game.m != null:
		ok += _expect(fails, Game.m.day == 2 and Game.m.phase == Match.Phase.DAY, "загрузился день %d, фаза %s" % [Game.m.day, Match.Phase.keys()[Game.m.phase]])
		ok += _expect(fails, _checkpoint_cast_signature(Game.m) == expected_cast, "состав, скрытые роли, живые жители или связи изменились")
		ok += _expect(fails, Game.m.alive().size() == expected_alive and Game.m.player().alive, "изменилось число выживших или состояние игрока")
		ok += _expect(fails, Game.m.village.resource_path == expected_map, "после загрузки выбрана другая карта")
		ok += _expect(fails, Game.m.rng.state == expected_rng, "не восстановлено состояние случайного генератора партии")
		ok += _expect(fails, Game.has_day_checkpoint(), "снимок удалился до завершения дня")
	Game.abandon()
	_finish(fails, ok, "снимок дня", "второй день, состав, связи и генератор восстановлены после закрытия")


static func _checkpoint_cast_signature(m: Match) -> PackedStringArray:
	var out := PackedStringArray()
	for v: Villager in m.villagers:
		out.append("%d|%s|%s|%s|%d|%d|%d|%d|%d" % [v.id, v.name, str(v.alive), str(v.is_upyr), v.role, v.partner_id, v.relationship, v.family_id, v.story_id])
	return out



# =============================================================
# Звук (Task 21): все звуки на месте, у каждого события свой звук, громкость
# каналов работает и сохраняется, свёрнутая игра молчит.
# =============================================================
static func sound() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	Save.set_difficulty("easy")

	# Голос приглушает эффекты и фон, не меняя настройки громкости пользователя.
	var voice_level := Sfx.volume(&"Voice")
	var fx_level := Sfx.volume(&"Sfx")
	var amb_level := Sfx.volume(&"Ambience")
	Sfx.set_volume(&"Voice", 1.0)
	Sfx.play_voice_stream(Sfx._streams.get(&"amb_day") as AudioStream)
	ok += _expect(fails, Sfx.voice_line_playing() and Sfx._voice_duck_sfx.volume_db == Sfx.VOICE_EFFECT_DUCK_DB
		and Sfx._voice_duck_amb.volume_db == Sfx.VOICE_AMBIENCE_DUCK_DB,
		"во время голоса эффекты и окружение не приглушены")
	ok += _expect(fails, is_equal_approx(Sfx.volume(&"Sfx"), fx_level) and is_equal_approx(Sfx.volume(&"Ambience"), amb_level),
		"озвучка изменила настройки громкости")
	Sfx.set_volume(&"Voice", 0.0)
	ok += _expect(fails, Sfx._voice_duck_sfx.volume_db == 0.0 and Sfx._voice_duck_amb.volume_db == 0.0,
		"беззвучный голос продолжает приглушать игру")
	Sfx.set_volume(&"Voice", 1.0)
	Sfx.stop_voice_line()
	ok += _expect(fails, Sfx._voice_duck_sfx.volume_db == 0.0 and Sfx._voice_duck_amb.volume_db == 0.0,
		"после голоса фон не восстановился")
	Sfx.set_volume(&"Voice", voice_level)

	# 1. Файлы, каналы, циклы
	var missing := PackedStringArray()
	for k: StringName in Sfx.SOUNDS.keys() + Sfx.LOOPS.keys():
		if not Sfx.has_sound(k):
			missing.append(String(k))
	ok += _expect(fails, missing.is_empty(), "не загрузились звуки: %s" % ", ".join(missing))
	for layer: Dictionary in [
		{"ground": "ground_mill", "sound": &"mill_wheel"},
		{"ground": "ground_monastery", "sound": &"amb_dusk"},
		{"ground": "ground_station", "sound": &"rails"},
	]:
		await Sfx.set_place_layer(String(layer.ground), false, &"amb_day", 0.01)
		ok += _expect(fails, Sfx._place_name == StringName(layer.sound),
			"место %s получило слой %s, ожидался %s" % [layer.ground, Sfx._place_name, layer.sound])
	await Sfx.set_place_layer("", false, &"", 0.01)

	# 1а. Слои погоды, жизни и напряжения (TASK-069)
	var wx_state := func(profile: String) -> Dictionary:
		var st: Dictionary = Weather.EMPTY.duplicate()
		st.merge(Weather.PROFILES[profile], true)
		st["active"] = true
		return st
	ok += _expect(fails, Sfx.weather_pick(wx_state.call("river_storm"))["name"] == &"amb_rain_heavy", "ливень не выбрал слой ливня")
	# 0.70.0: слои дождя по силе, ветру и месту (живые записи вместо синтетического круга)
	ok += _expect(fails, Sfx.weather_pick(wx_state.call("thaw_rail_fog"))["name"] == &"amb_rain_light", "морось не выбрала лёгкий дождь")
	ok += _expect(fails, Sfx.weather_pick(wx_state.call("flood_water"))["name"] == &"amb_rain_drops", "тихий дождь без ветра не выбрал капли")
	ok += _expect(fails, Sfx.rain_pick(0.55, 0.4)["name"] == &"amb_rain", "средний дождь с ветром не выбрал ровный дождь")
	ok += _expect(fails, Sfx.rain_pick(0.3, 0.0, true)["name"] == &"amb_rain_inside" and Sfx.rain_pick(0.85, 0.6, true)["name"] == &"amb_rain_roof",
		"в доме дождь не стал глухим или крышей")
	var rain_names := PackedStringArray()
	var last_db := -99.0
	for p: float in [0.06, 0.2, 0.39, 0.41, 0.55, 0.69, 0.71, 0.85, 1.0]:
		var rp := Sfx.rain_pick(p, 0.1)
		rain_names.append("%s %.1f" % [rp["name"], float(rp["db"])])
		ok += _expect(fails, Sfx.has_sound(rp["name"]), "слой дождя %s не загружен" % rp["name"])
		if last_db > -90.0:
			ok += _expect(fails, absf(float(rp["db"]) - last_db) < 4.0, "на силе %.2f громкость дождя прыгнула %.1f -> %.1f" % [p, last_db, float(rp["db"])])
		last_db = float(rp["db"])
	ok += _expect(fails, Sfx.rain_pick(0.9, 0.1)["db"] > Sfx.rain_pick(0.1, 0.1)["db"] + 3.0, "ливень не громче мороси больше чем на 3 дБ: %s" % ", ".join(rain_names))
	ok += _expect(fails, Sfx.weather_pick(wx_state.call("blizzard"))["name"] == &"amb_blizzard", "метель не выбрала слой метели")
	ok += _expect(fails, Sfx.weather_pick(wx_state.call("snowbound_courtyard"))["name"] == &"amb_wind", "слабый снег без ветра не выбрал лёгкий ветер")
	ok += _expect(fails, Sfx.weather_pick(wx_state.call("summer_riverbank"))["name"] == &"", "ясное лето получило слой погоды")
	ok += _expect(fails, Sfx.weather_pick(Weather.EMPTY)["name"] == &"", "выключенная погода получила слой")
	var weak_rain: Dictionary = wx_state.call("river_storm")
	weak_rain["power"] = 0.2
	ok += _expect(fails, float(Sfx.weather_pick(weak_rain)["db"]) < float(Sfx.weather_pick(wx_state.call("river_storm"))["db"]),
		"слабый дождь звучит не тише ливня")
	var negative_wind: Dictionary = wx_state.call("blizzard")
	negative_wind["wind"] = -0.85
	ok += _expect(fails, Sfx.weather_pick(negative_wind)["name"] == &"amb_blizzard", "ветер с обратным знаком потерял метель")
	Sfx.set_weather_layer(wx_state.call("blizzard"), 0.01)
	await _frames(tree, 8)
	ok += _expect(fails, Sfx.weather_name == &"amb_blizzard" and Sfx._weather_p.playing and Sfx._weather_p.stream == Sfx._streams[&"amb_blizzard"],
		"метель не зазвучала")
	Sfx.set_weather_layer(wx_state.call("river_storm"), 0.01)
	await _frames(tree, 8)
	ok += _expect(fails, Sfx.weather_name == &"amb_rain_heavy" and Sfx._weather_p.stream == Sfx._streams[&"amb_rain_heavy"],
		"метель не сменилась дождём в том же канале")
	# гром: в слабый дождь его нет, в ливень идёт сам; в доме глухой
	ok += _expect(fails, Sfx.thunder_gap(0.4, 0.5) < 0.0 and Sfx.thunder_gap(0.9, 0.5) > 20.0 and Sfx.thunder_gap(0.9, 0.5) < Sfx.thunder_gap(0.62, 0.5),
		"интервал грома не убывает с силой дождя или гром идёт в слабый дождь")
	Sfx.played.clear()
	Sfx._thunder_clock = 5.0
	ok += _expect(fails, not Sfx._tick_thunder(1.0) and Sfx._tick_thunder(5.0), "гром не прозвучал по таймеру в ливень")
	ok += _expect(fails, Sfx.played.has(&"thunder"), "раскат не записан в журнал звуков")
	Sfx.set_weather_layer(wx_state.call("river_storm"), 0.01, true)
	await _frames(tree, 8)
	ok += _expect(fails, Sfx.weather_name == &"amb_rain_roof", "в доме ливень не стал дождём по крыше (%s)" % Sfx.weather_name)
	Sfx.played.clear()
	Sfx._thunder_clock = 0.0
	Sfx._tick_thunder(0.1)
	ok += _expect(fails, Sfx.played.has(&"thunder_far") and not Sfx.played.has(&"thunder"), "в доме гром не стал глухим")
	Sfx.set_weather_layer(wx_state.call("river_storm"), 0.01)
	await _frames(tree, 8)
	var drizzle: Dictionary = wx_state.call("thaw_rail_fog")
	Sfx.set_weather_layer(drizzle, 0.01)
	Sfx._thunder_clock = 0.0
	ok += _expect(fails, not Sfx._tick_thunder(1.0), "в морось гремит гром")
	Sfx.set_weather_layer(wx_state.call("river_storm"), 0.01)
	await _frames(tree, 8)
	Sfx.set_weather_layer(Weather.EMPTY, 0.01)
	await _frames(tree, 8)
	ok += _expect(fails, Sfx.weather_name == &"" and not Sfx._weather_p.playing, "погода не затихла при ясном небе")
	# говор: тише с каждой смертью, при трети живых его нет, ночью его нет
	Sfx.life_day = true
	var life_levels: Array[float] = []
	for r: float in [1.0, 0.7, 0.45]:
		Sfx.life_ratio = r
		life_levels.append(Sfx.life_db())
	Sfx.life_ratio = 0.2
	ok += _expect(fails, life_levels[0] > life_levels[1] and life_levels[1] > life_levels[2], "говор не тише с числом живых: %s" % str(life_levels))
	ok += _expect(fails, Sfx.life_db() <= -60.0, "при пятой части живых говор не затих")
	Sfx.set_life(1.0, true, 0.01)
	await _frames(tree, 8)
	ok += _expect(fails, Sfx._life_p.playing, "днём говор посёлка не звучит")
	Sfx.set_life(1.0, false, 0.01)
	await _frames(tree, 8)
	ok += _expect(fails, not Sfx._life_p.playing, "ночью говор посёлка звучит")
	Sfx.set_life(0.0, false, 0.01)
	# напряжение: фон глохнет, пульс частит
	Sfx.heartbeat(true)
	Sfx.set_heartbeat_pace(1.0)
	Sfx.set_tension(0.0, 0.0)
	var calm_pitch := Sfx._heart.pitch_scale
	Sfx.set_tension(1.0, 0.0)
	ok += _expect(fails, Sfx._amb_filter.cutoff_hz < 3000.0, "напряжение не прижало фон фильтром (%.0f Гц)" % Sfx._amb_filter.cutoff_hz)
	ok += _expect(fails, Sfx._heart.pitch_scale > calm_pitch + 0.05, "напряжение не ускорило пульс")
	Sfx.set_tension(0.0, 0.0)
	ok += _expect(fails, Sfx._amb_filter.cutoff_hz > 20000.0 and absf(Sfx._heart.pitch_scale - calm_pitch) < 0.001,
		"после спада напряжения фон и пульс не вернулись")
	Sfx.heartbeat(false)
	# смена музыки идёт «нырком»: два быстрых запроса оставляют один звук, последний
	Sfx.set_music(&"night", 0.02)
	Sfx.set_music(&"menu", 0.02)
	await _frames(tree, 8)
	ok += _expect(fails, Sfx.music_name == &"menu" and Sfx._music_p.playing and Sfx._music_p.stream == Sfx._streams[&"menu"],
		"две быстрые смены музыки оставили не последнюю")
	# все слои разом: длинных потоков не больше шести, у каждого слоя свой единственный плеер
	Sfx.set_ambience(&"amb_day", 0.02)
	await Sfx.set_place_layer("ground_monastery", false, &"amb_day", 0.02)
	Sfx.set_weather_layer(wx_state.call("blizzard"), 0.02)
	Sfx.set_life(1.0, true, 0.02)
	Sfx.heartbeat(true)
	await _frames(tree, 10)
	var busy := 0
	for c: Node in Sfx.get_children():
		if c is AudioStreamPlayer and (c as AudioStreamPlayer).playing and not Sfx._pool.has(c) and c != Sfx._panned_player:
			busy += 1
	ok += _expect(fails, busy == Sfx.long_streams() and busy <= Sfx.LONG_LIMIT and busy >= 5,
		"длинных потоков %d (счёт слоёв %d), допустимо не больше %d" % [busy, Sfx.long_streams(), Sfx.LONG_LIMIT])
	Sfx.heartbeat(false)
	Sfx.set_weather_layer(Weather.EMPTY, 0.01)
	Sfx.set_life(0.0, false, 0.01)
	await Sfx.set_place_layer("", false, &"", 0.01)
	var not_loop := PackedStringArray()
	for k: StringName in Sfx.LOOPS.keys():
		var st := Sfx._streams.get(k) as AudioStream
		var looped := st is AudioStreamOggVorbis and (st as AudioStreamOggVorbis).loop
		looped = looped or (st is AudioStreamWAV and (st as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD)
		if not looped:
			not_loop.append(String(k))
	ok += _expect(fails, not_loop.is_empty(), "не зациклены: %s" % ", ".join(not_loop))
	for b: StringName in Sfx.BUSES:
		ok += _expect(fails, AudioServer.get_bus_index(b) >= 0, "нет канала громкости %s" % b)
	var total := 0
	for path: String in Sfx.SOUNDS.values() + Sfx.LOOPS.values():
		var f := FileAccess.open(path.replace(".ogg", ".ogg"), FileAccess.READ)
		if f == null:
			# в экспортированной сборке исходник лежит внутри .import — размер берём из него
			continue
		total += f.get_length()
	# Реальный набор с песнями и шестью слоями дождя занимает около 24,3 МиБ.
	# Держим общий лимит 28 МиБ и резервируем 2,5 МиБ для новых звуков.
	var sound_limit := 28 * 1024 * 1024
	var sound_headroom := int(2.5 * 1024 * 1024)
	var free_bytes := sound_limit - total
	ok += _expect(fails, free_bytes >= sound_headroom,
		"звуки весят %d КБ при лимите 28672 КБ, свободно %d КБ, требуется 2560 КБ" % [total / 1024, free_bytes / 1024])

	# 2. Громкость: ползунок → канал → файл настроек
	Save.set_volume(&"Music", 0.5)
	ok += _expect(fails, absf(Sfx.volume(&"Music") - 0.5) < 0.02, "громкость музыки не дошла до канала (%.2f)" % Sfx.volume(&"Music"))
	Save.set_volume(&"Ambience", 0.0)
	ok += _expect(fails, Sfx.is_bus_muted(&"Ambience"), "громкость 0 не заглушила канал атмосферы")
	Save.load_all()
	ok += _expect(fails, absf(float(Save.volumes[&"Music"]) - 0.5) < 0.01 and float(Save.volumes[&"Ambience"]) == 0.0,
		"громкость не сохранилась после перезапуска")
	ok += _expect(fails, Sfx.is_bus_muted(&"Ambience") and not Sfx.is_bus_muted(&"Music"), "после перезапуска каналы выставлены не так")
	Save.set_volume(&"Ambience", 0.8)
	Save.set_volume(&"Music", 0.7)

	# 3. Свернули — тишина, вернулись — звук, заглушённый канал так и остаётся заглушённым
	Save.set_volume(&"Sfx", 0.0)
	tree.root.propagate_notification(Node.NOTIFICATION_APPLICATION_PAUSED)
	await _frames(tree, 2)
	var all_muted := true
	for b: StringName in Sfx.BUSES:
		all_muted = all_muted and Sfx.is_bus_muted(b)
	ok += _expect(fails, all_muted, "свёрнутая игра не замолчала")
	tree.root.propagate_notification(Node.NOTIFICATION_APPLICATION_RESUMED)
	await _frames(tree, 2)
	ok += _expect(fails, not Sfx.is_bus_muted(&"Music") and not Sfx.is_bus_muted(&"Ambience") and Sfx.is_bus_muted(&"Sfx"),
		"после возврата каналы не вернулись к своей громкости")
	Save.set_volume(&"Sfx", 0.9)

	# 4. Меню и кнопки
	Nav.show_menu()
	await _settle(tree)
	var main_menu := Nav.host.current as MenuScreen
	ok += _expect(fails, Sfx.music_name == Sfx.menu_music() and Sfx.ambience_name == &"amb_night", "в меню нет темы или ночного фона (%s / %s)" % [Sfx.music_name, Sfx.ambience_name])
	ok += _expect(fails, main_menu != null and main_menu.find_child("MenuTitle", true, false) != null, "в меню нет названия игры")
	ok += _expect(fails, main_menu != null and main_menu.find_child("Campaign", true, false) != null
		and main_menu.find_child("Start", true, false) != null
		and main_menu.find_child("Settings", true, false) != null
		and main_menu.find_child("More", true, false) != null
		and main_menu.find_child("PlayerName", true, false) == null
		and main_menu.find_child("OnlineSoon", true, false) == null,
		"в главном меню нет кампании, одиночной игры или настроек, либо осталась кнопка «Онлайн · скоро»")
	var mode_cards := main_menu.find_child("ModeCards", true, false) as GridContainer if main_menu != null else null
	ok += _expect(fails, mode_cards != null and mode_cards.columns == 1 and mode_cards.get_child_count() == 4,
		"на главном экране нет четырёх плиток режимов")
	var online := main_menu.find_child("Online", true, false) as Button if main_menu != null else null
	ok += _expect(fails, online != null and online.disabled, "плитка «Онлайн» не помечена как будущий режим")
	var solo := main_menu.find_child("Start", true, false) as Button if main_menu != null else null
	var solo_focus := solo.get_theme_stylebox(&"focus") as StyleBoxFlat if solo != null else null
	ok += _expect(fails, solo_focus != null and solo_focus.bg_color.a > 0.0
		and solo_focus.border_width_left == 0 and solo_focus.border_width_top == 0
		and solo_focus.border_width_right == 0 and solo_focus.border_width_bottom == 0,
		"фокус одиночной игры подсвечен мягко и не превращает углы деревянной кнопки в жёлтые рамки")
	ok += _expect(fails, main_menu != null and main_menu.field_ratio() == 0.0
		and Nav.ui.find_child("MenuBackdrop0", true, false) != null
		and Nav.ui.find_child("MenuBackdrop1", true, false) != null
		and Nav.ui.find_child("MenuBackdropShade", true, false) != null,
		"главное меню показывает игровое поле или не создаёт фоновое слайд-шоу")
	ok += _expect(fails, Nav.village.crowd.figures.is_empty() and bool(Nav._menu_horror.call("is_menu_active")),
		"меню держит скрытую толпу или ночной звуковой контроллер выключен")
	var ui_channel := Sfx._next
	Sfx.play(&"tap", 0.86, -11.0, &"UI")
	ok += _expect(fails, Sfx._pool[ui_channel].bus == &"UI", "звук интерфейса не попал на отдельную шину")
	Sfx.play_panned(&"scratch", -1, 0.95, -20.0)
	ok += _expect(fails, Sfx._panned_player.bus == Sfx.HORROR_LEFT and Sfx.played.has(&"scratch"), "ночной звук не панорамируется в левый канал")
	Sfx.stop_panned()
	var menu_song_before := Sfx.music_name
	Sfx.played.clear()
	var settings_tile := main_menu.find_child("Settings", true, false) as Button if main_menu != null else null
	ok += _expect(fails, settings_tile != null, "плитка настроек не найдена")
	if settings_tile != null:
		settings_tile.pressed.emit()
	await _settle(tree)
	ok += _expect(fails, Sfx.played.has(&"ui_select"), "настройки не воспроизвели звук выбора")
	ok += _expect(fails, Nav.host.current is SettingsScreen and Sfx.music_name == menu_song_before,
		"открытие настроек оборвало песню меню")
	Nav.show_menu()
	await _settle(tree)
	ok += _expect(fails, bool(Nav._menu_horror.call("is_menu_active")), "возврат из настроек не восстановил режим меню")
	Sfx.played.clear()
	var before_start_music := Sfx.music_name
	var before_start_ambience := Sfx.ambience_name
	Nav._new_game_audio_cue()
	ok += _expect(fails, Sfx.played.has(&"latch") and Sfx.music_name == before_start_music and Sfx.ambience_name == before_start_ambience,
		"щелчок засова перед справочником обрывает музыку или отсутствует")
	Nav.show_menu()
	await _settle(tree)
	Nav.show_settings()
	await _settle(tree)
	ok += _expect(fails, not bool(Nav._menu_horror.call("is_menu_active")), "ночной звуковой контроллер остался включён после выхода из меню")
	Nav.show_menu()
	await _settle(tree)
	Save.set_difficulty("easy")

	# 5. Партия: у каждой фазы свой звук
	var door_done := false
	for attempt in range(25):
		Sfx.played.clear()
		Nav.start_match()
		await _settle(tree)
		await _frames(tree, 4)
		if attempt == 0:
			ok += _expect(fails, Sfx.played.has(&"reveal") and Sfx.ambience_name == &"amb_dusk", "пролог без звука раскрытия роли")
		Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
		await _settle(tree)
		if attempt == 0:
			ok += _expect(fails, Sfx.ambience_name == &"amb_day" and Sfx.music_name == &"day" and Sfx._music_p.stream == Sfx._streams[&"day"],
				"днём нет дневного фона или светлой темы (%s / %s)" % [Sfx.ambience_name, Sfx.music_name])
			Sfx.played.clear()
			Game.say("Проверка голоса.")
			await _frames(tree, 30)
			ok += _expect(fails, not Sfx.played.has(&"blip"), "реплика без записи озвучена синтетическим писком")
		Game.end_day()
		await _settle(tree)
		if Game.m.phase == Match.Phase.VOTE:
			Game.vote(-1)
			await _settle(tree)
			Game.proceed()
			await _settle(tree)
		if attempt == 0:
			ok += _expect(fails, Sfx.played.has(&"bell") and Sfx.ambience_name == &"amb_night" and Sfx.music_name == &"night",
				"ночь без колокола, ночного фона или тревожной темы (%s / %s)" % [Sfx.ambience_name, Sfx.music_name])
		if not Game.m.player().alive:
			continue
		Sfx.played.clear()
		Game.choose_house(0)
		await _settle(tree)
		if Game.m.phase != Match.Phase.DOOR:
			continue
		ok += _expect(fails, Sfx.heart_on, "у двери не бьётся сердце")
		ok += _expect(fails, Sfx.music_name == &"night", "у двери не включилась тревожная музыкальная дорожка")
		if Game.door_role() == Match.DoorRole.GUEST:
			Nav.handle_intent(Intent.PLEA, {"plea": "beg"}, Nav.host.current)
			await _frames(tree, 6)
			ok += _expect(fails, Sfx.played.has(&"knock"), "гость стучит без звука")
			await tree.create_timer(0.1).timeout
			Game.proceed()
		elif Game.door_role() == Match.DoorRole.HOST:
			# хозяин решает через экран двери — так же, как игрок пальцем
			var ids: Array[int] = []
			var ds := Nav.host.current as DoorScreen
			if ds != null and not ds.seat.queue.is_empty():
				ids.append(ds.seat.queue[0].id)
			ds._finish_host(ids)
			await _frames(tree, 4)
			ok += _expect(fails, Sfx.played.has(&"door_open" if not ids.is_empty() else &"door_shut"), "решение у двери без звука двери")
		else:
			# один у двери: решать некому, звука двери нет — просто идём дальше
			var none: Array[int] = []
			Nav.handle_intent(Intent.ADMIT, {"ids": none}, Nav.host.current)
			await _frames(tree, 2)
			continue
		await _settle(tree)
		ok += _expect(fails, not Sfx.heart_on or Game.m.phase == Match.Phase.DOOR, "сердце не утихло после двери")
		door_done = true
		break
	ok += _expect(fails, door_done, "за 25 партий не дошли до двери")

	# 6. Итог партии: победа или поражение звучат
	Sfx.played.clear()
	await _finish_match(tree, true)
	ok += _expect(fails, Sfx.played.has(&"win"), "победа без звука победы")
	Sfx.played.clear()
	await _finish_match(tree, false)
	ok += _expect(fails, Sfx.played.has(&"lose"), "поражение без звука поражения")

	# 6б. Звуки страха (57): все на месте, резкий удар не чаще раза за ночь и не в первую ночь
	var dread_missing := PackedStringArray()
	for k: StringName in Dread.SOUNDS:
		if not Sfx.SOUNDS.has(k) or not Sfx.has_sound(k):
			dread_missing.append(String(k))
	ok += _expect(fails, dread_missing.is_empty() and Dread.SOUNDS.size() >= 10, "нет звуков страха: %s" % ", ".join(dread_missing))
	# TASK-081: весь набор страха есть, дыхание за дверью в трёх вариантах и не короче 0,6 с
	var fear_set: Array[StringName] = [&"breath", &"weep", &"cry_far", &"scratch", &"cup_break", &"latch", &"heartbeat"]
	var fear_missing := PackedStringArray()
	for fk: StringName in fear_set:
		if not Sfx.has_sound(fk):
			fear_missing.append(String(fk))
	ok += _expect(fails, fear_missing.is_empty(), "нет звуков из набора страха: %s" % ", ".join(fear_missing))
	# петли (гудок, поезд, лязг) как разовые звуки не зацикливаются
	var looped_once := PackedStringArray()
	for lk: StringName in [&"whistle", &"train", &"rails", &"typewriter"]:
		if not Sfx.has_sound(lk):
			continue
		Sfx.play(lk, 1.0, -80.0)
		var pl: AudioStreamPlayer = Sfx._pool[(Sfx._next + Sfx.POOL - 1) % Sfx.POOL]
		var os_stream := pl.stream
		var is_loop := (os_stream is AudioStreamOggVorbis and (os_stream as AudioStreamOggVorbis).loop) \
			or (os_stream is AudioStreamWAV and (os_stream as AudioStreamWAV).loop_mode != AudioStreamWAV.LOOP_DISABLED)
		if is_loop:
			looped_once.append(String(lk))
		pl.stop()
	ok += _expect(fails, looped_once.is_empty(), "разовый звук играет по кругу: %s" % ", ".join(looped_once))
	var breaths: Array = Sfx.VARIANTS.get(&"breath", [])
	var breath_bad := PackedStringArray()
	for bk: StringName in breaths:
		var bs: AudioStream = Sfx._streams.get(bk)
		if bs == null or bs.get_length() < 0.6:
			breath_bad.append(String(bk))
	ok += _expect(fails, breaths.size() == 3 and breath_bad.is_empty(), "дыхание за дверью: вариантов %d (ждём 3), плохие: %s" % [breaths.size(), ", ".join(breath_bad)])
	Dread.reset()
	Sfx.played.clear()
	var first_night := Dread.scare(1)
	var a1 := Dread.scare(2)
	var a2 := Dread.scare(2)
	var a3 := Dread.scare(3)
	ok += _expect(fails, not first_night and a1 and not a2 and a3 and Dread.scares == 2 and Sfx.played.count(&"scare") == 2,
		"резкий удар звучит чаще раза за ночь или в первую ночь")
	var kinds_ok := true
	for kind: NightReport.Kind in [NightReport.Kind.KILLED_STREET, NightReport.Kind.KILLED_INSIDE, NightReport.Kind.KILLED_CREATURE,
			NightReport.Kind.KILLED_MIMIC, NightReport.Kind.KILLED_ALONE]:
		kinds_ok = kinds_ok and Dread.SOUNDS.has(Dread.death_sound(kind))
	ok += _expect(fails, kinds_ok and Dread.death_sound(NightReport.Kind.KILLED_INSIDE) != Dread.death_sound(NightReport.Kind.KILLED_STREET),
		"утром смерть звучит одинаково, как бы ни погиб человек")
	# один в доме: шаги по крыше и скрип половиц
	Nav.start_match()
	await _settle(tree)
	var gm := Game.m
	gm.phase = Match.Phase.DOOR
	var lone := Match.Seat.new()
	lone.host = gm.player()
	lone.house = 0
	var ds_alone := DoorScreen.new()
	ds_alone.role = Match.DoorRole.ALONE
	ds_alone.seat = lone
	Sfx.played.clear()
	Nav.show(ds_alone)
	await _frames(tree, 12)
	ok += _expect(fails, Sfx.played.has(&"roof_steps") and Sfx.played.has(&"creak"), "один в доме: не слышно шагов по крыше и скрипа (%s)" % [Sfx.played])
	Nav.show_menu()
	await _settle(tree)

	# 7. Настройки: общий регулятор, музыка, эффекты, интерфейс, голос и окружение.
	Nav.show_settings()
	await _settle(tree)
	var sliders := 0
	for c: Control in _controls(Nav.host.current):
		if c is HSlider and c.name.begins_with("Volume_"):
			sliders += 1
			if c.name == "Volume_Music":
				(c as HSlider).value = 0.3
	ok += _expect(fails, sliders == Save.DEFAULT_VOLUMES.size(), "в настройках ползунков громкости %d" % sliders)
	ok += _expect(fails, absf(float(Save.volumes[&"Music"]) - 0.3) < 0.01, "ползунок музыки не меняет громкость")
	Save.set_volume(&"Music", 0.7)

	print("=== звук: %d проверок ===" % (ok + fails.size()))
	if fails.is_empty():
		print("ИТОГ: OK — все звуки на месте, каждое событие звучит, громкость и сворачивание работают")
		tree.quit(0)
	else:
		for f2: String in fails:
			print("  ✗ " + f2)
		print("ИТОГ: НАРУШЕНИЙ: %d" % fails.size())
		tree.quit(1)



# =============================================================
# Живой день (Task 23–24): камера ближе и идёт за игроком, ходьба тапом,
# дела по посёлку, запасы, пустая работа и клевета, фонари ночью.
# =============================================================
## Сколько порций у сегодняшних дел — столько запасов можно набрать за день.
static func _portions(m: Match) -> int:
	var n := 0
	for j: JobDef in m.jobs:
		if j.kind != JobDef.Kind.BOX:
			n += j.portions
	return n


static func village() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()
	Save.set_difficulty("normal")
	var v := Nav.village
	var vp := Nav.frame.get_viewport_rect().size

	Nav.start_match()
	await _settle(tree)
	var scale_wide := v.scale.x
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	Game._feed_gen += 1
	await _settle(tree)
	var day := Nav.host.current as DayScreen
	var scale_day := v.scale.x
	var m := Game.m
	var cr := v.crowd
	var me: VillagerFigure = cr.figures[0]
	# камеру можно двигать пальцем без шагов героя; тап по земле возвращает её к герою (отзыв тестера 0.65)
	var cam_before := v.cam_x
	var room_left := v._clamp_cam(cam_before - 60.0, v.scale.x) < cam_before - 1.0
	var room_right := v._clamp_cam(cam_before + 60.0, v.scale.x) > cam_before + 1.0
	ok += _expect(fails, v.follow != null and (room_left or room_right), "днём камера не может сдвинуться: следит %s, cam_x %.0f, масштаб %.2f" % [v.follow, cam_before, v.scale.x])
	var hero_before := me.position
	Nav.handle_intent(Intent.FIELD_PAN, {"dx": 120.0 if room_left else -120.0}, day)
	await _frames(tree, 2)
	var cam_panned := v.cam_x
	ok += _expect(fails, v.browsing and absf(cam_panned - cam_before) > 5.0, "палец тянет карту, а камера не сдвинулась: %.1f → %.1f" % [cam_before, cam_panned])
	await _frames(tree, 30)
	ok += _expect(fails, absf(v.cam_x - cam_panned) < 0.5 and me.position.distance_to(hero_before) < 2.0, "камера уехала обратно к герою сразу после сдвига, не дав посмотреть, или герой пошёл")
	v._browse_idle = VillageView.BROWSE_RETURN_SEC + 1.0
	await _frames(tree, 20)
	ok += _expect(fails, not v.browsing and absf(v.cam_x - cam_panned) > 0.5, "через 10 секунд без касаний камера не вернулась к герою")
	# настоящий жест: нажатие, протяжка вбок с небольшим дрожанием по вертикали, отпускание
	var fspace := day.field_spacer.get_global_rect()
	var gx := fspace.position.x + fspace.size.x * 0.3
	var gy := fspace.get_center().y
	var gsign := 1.0 if room_left else -1.0
	var cam_g := v.cam_x
	var scroll_g := day.scroll.scroll_vertical
	hero_before = me.position
	_push_mouse(tree, Vector2(gx, gy), true, 0)
	await _frames(tree, 1)
	for gstep in range(1, 9):
		_push_mouse(tree, Vector2(gx + gsign * 18.0 * gstep, gy + float(gstep % 2) * 3.0), null, MOUSE_BUTTON_MASK_LEFT)
		await _frames(tree, 1)
	_push_mouse(tree, Vector2(gx + gsign * 144.0, gy), false, 0)
	await _frames(tree, 2)
	ok += _expect(fails, v.browsing and absf(v.cam_x - cam_g) > 5.0 and day.scroll.scroll_vertical == scroll_g and me.position.distance_to(hero_before) < 2.0,
		"протяжка пальцем по полю: камера %.1f → %.1f, прокрутка списка %d → %d, герой сдвинулся на %.1f" % [cam_g, v.cam_x, scroll_g, day.scroll.scroll_vertical, me.position.distance_to(hero_before)])
	Nav.handle_intent(Intent.FIELD_PAN, {"dx": 80.0 if room_left else -80.0}, day)
	ok += _expect(fails, v.browsing, "после возврата камеры палец не включил свободный просмотр снова")
	Nav.walk_player(v.to_global(me.position))      # приказ идти (на то же место, чтобы не мешать дальнейшим проверкам) возвращает камеру к герою
	ok += _expect(fails, not v.browsing, "приказ герою идти не вернул камеру к нему")
	var home_button := day.find_child("BackToMenu", true, false) as Button
	var marks_button := day.find_child("MarksLegend", true, false) as Button
	var day_actions := day.find_child("DayActionsRow", true, false) as GridContainer
	var actions_button := day.find_child("DayActions", true, false) as Button
	var ready_button := day.find_child("Ready", true, false) as Button
	var field_hud := day.find_child("FieldHUD", true, false) as PanelContainer
	ok += _expect(fails, home_button != null and marks_button != null,
		"в дневном экране нет кнопки меню или быстрого пояснения знаков")
	ok += _expect(fails, day_actions != null and day_actions.columns == 2 and day_actions.get_child_count() == 2
		and actions_button != null and ready_button != null,
		"дневные действия не собраны в компактную нижнюю панель")
	ok += _expect(fails, field_hud != null and field_hud.get_global_rect().end.y <= Nav.frame.get_viewport_rect().end.y + 1.0,
		"нижняя панель дня выходит за край экрана")
	if actions_button != null:
		var player_before_actions := me.position
		actions_button.pressed.emit()
		await _frames(tree, 3)
		var action_sheet := day.find_child("ActionSheet", true, false) as ActionSheet
		ok += _expect(fails, action_sheet != null and me.position.distance_to(player_before_actions) < 1.0,
			"нажатие на кнопку действий дня одновременно взаимодействует с картой")
		if action_sheet != null:
			action_sheet.close(-1)
			await _frames(tree, 2)
	if marks_button != null:
		marks_button.pressed.emit()
		await _frames(tree, 3)
		var legend_sheet := day.find_child("InfoSheet", true, false) as InfoSheet
		ok += _expect(fails, legend_sheet != null, "нажатие на знак вопроса не открыло его пояснение")
		if legend_sheet != null:
			legend_sheet.close()
			await _frames(tree, 2)
	var church: HouseDef = null
	var route_ok := false
	for house: HouseDef in v.def.shelters:
		if house.kind == HouseDef.Kind.CHURCH:
			church = house
			break
	if church != null:
		var terrain := cr.navigation()
		var house_index := v.def.shelters.find(church)
		var base := terrain.obstacles[house_index].bounds
		var route_from := terrain.nearest_ground(Vector2(base.position.x - 12.0, base.get_center().y))
		var route_to := terrain.nearest_ground(Vector2(base.end.x + 12.0, base.get_center().y))
		var route := terrain.path(route_from, route_to)
		var route_clear := not route.is_empty()
		var previous := route_from
		for point: Vector2 in route:
			route_clear = route_clear and terrain.segment_clear(previous, point)
			previous = point
		route_ok = not terrain.segment_clear(route_from, route_to) and route.size() > 1 and route_clear
	ok += _expect(fails, route_ok, "маршрут проходит сквозь фасад церкви или не обходит его")
	var well_from := v.def.well + Vector2(-59, 0)
	var well_to := v.def.well + Vector2(59, 0)
	var well_route := cr.walk_route(well_from, well_to)
	var path_clear := well_route.size() > 1 and well_route[-1].is_equal_approx(well_to)
	var cursor := well_from
	for point: Vector2 in well_route:
		path_clear = path_clear and cr._segment_clear(cursor, point, cr._walk_walls())
		cursor = point
	ok += _expect(fails, path_clear, "житель не обошёл основание колодца")

	# 1. Камера: днём ближе, игрок в кадре
	ok += _expect(fails, v.scale.x > scale_wide * 1.2, "днём камера не приблизилась (%.2f против %.2f)" % [v.scale.x, scale_wide])
	ok += _expect(fails, v.follow == me, "камера не следит за игроком")
	var player_alive := m.player().alive
	m.player().alive = false
	await Nav._frame_field(day)
	ok += _expect(fails, v.follow == null and v.scale.x < scale_day and absf(v.cam_x - VillageView.LOGICAL.x * 0.5) < 1.0,
		"после смерти камера осталась на могиле вместо общего плана")
	m.player().alive = player_alive
	await Nav._frame_field(day)
	# 2. Запасы и значки дел
	ok += _expect(fails, m.supply_total == _portions(m) and m.supply_total >= 8, "запасов на день %d — ждём сумму порций дел" % m.supply_total)
	ok += _expect(fails, day.supplies != null and day.supplies.text() == "Запасы 0 из %d" % m.resource_available(), "капсула припасов не показана или врёт")
	ok += _expect(fails, v.jobs_layer.visible and m.jobs.size() >= 5, "значков дел нет на поле")
	var bad_marker := false
	var visible_markers := 0
	for ji in range(m.jobs.size()):
		var sign := v.jobs_layer.sign_rect_global(ji)
		var touch := v.jobs_layer.icon_rect_global(ji)
		if not sign.has_area():
			bad_marker = bad_marker or touch.has_area()
			continue
		visible_markers += 1
		bad_marker = bad_marker or touch.size.x < 84.0 or touch.size.y < 84.0
		bad_marker = bad_marker or not v._field.encloses(sign) or v.jobs_layer.job_at(sign.get_center()) != ji
		for si in range(v.open_count):
			var plaque := v.shelter_label_rect_global(si)
			if v.show_shelter_marker(si) and v.field_rect_global().intersects(plaque):
				bad_marker = bad_marker or sign.intersects(plaque)
	ok += _expect(fails, visible_markers > 0 and not bad_marker, "видимые таблички должны быть в поле и иметь зону нажатия от 84 px")

	# 3. Ходьба тапом и камера за игроком
	var target_g := v.to_global(Vector2(150, 420))
	Nav.handle_intent(Intent.FIELD_TAP, {"pos": target_g}, day)
	await _frames(tree, 4)
	ok += _expect(fails, me.position.distance_to(cr.walk_clamp(Vector2(150, 420))) < 2.0, "тап по земле не увёл игрока (%s)" % me.position)
	var mx := me.get_global_transform_with_canvas().origin.x
	var draw_bounds := v._ground_draw_rect()
	var left_edge := v.position.x + draw_bounds.position.x * v.scale.x
	var at_left := absf(v.cam_x - v._clamp_cam(-9999.0, v.scale.x)) < 0.5
	ok += _expect(fails, (mx > vp.x * 0.25 and mx < vp.x * 0.75) or at_left, "камера не пошла за игроком (игрок на x=%d)" % int(mx))
	ok += _expect(fails, left_edge <= 1.0, "камера открыла левый край подложки посёлка")
	Nav.handle_intent(Intent.FIELD_TAP, {"pos": v.to_global(Vector2(900, 380))}, day)
	await _frames(tree, 4)
	ok += _expect(fails, cr.navigation().bounds().has_point(me.position) and me.position.x < 900.0,
		"игрок ушёл за проходную границу посёлка (x=%d)" % int(me.position.x))
	var draw_bounds_right := v._ground_draw_rect()
	var right_edge := v.position.x + draw_bounds_right.end.x * v.scale.x
	ok += _expect(fails, right_edge >= v._vp_w - 1.0, "камера открыла правый край подложки посёлка")

	# 4. Дело игрока: дошёл, поработал, запасы выросли
	var ji := m.job_index(&"water")
	var left0 := m.job_left[ji]
	Sfx.played.clear()
	Nav.handle_intent(Intent.FIELD_TAP, {"pos": v.jobs_layer.icon_rect_global(ji).get_center()}, day)
	await _frames(tree, 3)
	ok += _expect(fails, Game.player_job == ji and me.working, "тап по делу не поставил игрока работать")
	ok += _expect(fails, me.position.distance_to(m.jobs[ji].pos) < 60.0, "игрок работает не у дела")
	var t_start := Game.day_t
	var guard := 0.0
	while Game.player_job >= 0 and guard < 10.0:
		await tree.create_timer(0.1).timeout
		guard += 0.1
	var waited := Game.day_t - t_start
	await _frames(tree, 2)
	ok += _expect(fails, m.supply_done == 1 and m.job_left[ji] == left0 - 1, "дело не засчиталось (запасы %d, осталось %d)" % [m.supply_done, m.job_left[ji]])
	ok += _expect(fails, waited >= m.jobs[ji].work_sec - 0.6, "дело сделалось слишком быстро (%.1f с)" % waited)
	ok += _expect(fails, Sfx.played.has(&"job_done") and not me.working, "без звука «готово» или игрок всё ещё работает")
	ok += _expect(fails, m.resource_count(JobDef.Kind.WATER) == 1 and day.supplies.text() == "Запасы %d из %d" % [m.resource_completed(), m.resource_available()], "капсула припасов не обновилась: «%s»" % day.supplies.text())

	# 5. Ушёл от дела — работа брошена, запасы не растут
	var wood := m.job_index(&"wood")
	Nav.handle_intent(Intent.FIELD_TAP, {"pos": v.jobs_layer.icon_rect_global(wood).get_center()}, day)
	await _frames(tree, 3)
	ok += _expect(fails, Game.player_job == wood, "к дровам не встал")
	(v.crowd.figures[0] as VillagerFigure).position = Vector2(360, 470)   # палец ровно на своей фигуре: это шаг, а не пояснение
	Nav.handle_intent(Intent.FIELD_TAP, {"pos": v.to_global(Vector2(360, 470))}, day)
	await _frames(tree, 3)
	await tree.create_timer(0.4).timeout
	ok += _expect(fails, Game.player_job == -1 and not me.working and m.supply_done == 1, "ушёл от дела, а работа продолжилась")

	# 6. Пауза: открыт вопрос — время дня и работа стоят
	Nav.handle_intent(Intent.FIELD_TAP, {"pos": v.jobs_layer.icon_rect_global(wood).get_center()}, day)
	await _frames(tree, 3)
	Game.hold(&"dialog")
	var t0 := Game.day_t
	var p0 := Game.player_job_progress()
	await tree.create_timer(0.5).timeout
	ok += _expect(fails, Game.day_t == t0 and Game.player_job_progress() == p0, "на паузе время дня или работа идут")
	Game.release(&"dialog")
	Game.cancel_player_job()

	# 7. Дело уже сделано — не встать
	m.job_left[wood] = 0
	Nav.handle_intent(Intent.FIELD_TAP, {"pos": v.jobs_layer.icon_rect_global(wood).get_center()}, day)
	await _frames(tree, 3)
	ok += _expect(fails, Game.player_job == -1, "встал к делу, которое на сегодня сделано")
	m.job_left[wood] = m.jobs[wood].portions

	# 8. Бот: пошёл к делу, работал, вернулся; пустая работа запасов не даёт
	# под нагрузкой (CI) кадры длинные: день успевает дойти до сундука или колокола — здесь они не нужны
	Game.box_at = -1.0
	Game.meeting_check_at = -1.0
	# тап по сделанному делу открывает его карточку; под нагрузкой она успевает открыться позже — закрываем
	for sh: Node in tree.root.find_children("*", "ActionSheet", true, false):
		(sh as ActionSheet).close(-1)
	await _frames(tree, 2)
	ok += _expect(fails, not Game.held(), "часы дня стоят без открытого окна: %s" % [Game.clock._holds.keys()])
	var bot: Villager = m.alive_bots()[0]
	var bf: VillagerFigure = cr.figures[bot.id]
	var home: Vector2 = cr.ring[bot.id]
	for real: bool in [false, true]:
		var t := Director.JobTask.new()
		t.vid = bot.id
		t.job = ji
		t.start = Game.day_t
		t.real = real
		var only: Array[Director.JobTask] = [t]
		Game.tasks = only
		await _frames(tree, 3)
		ok += _expect(fails, bf.working and bf.position.distance_to(m.jobs[ji].pos) < 110.0, "бот не пошёл к делу или не работает")
		ok += _expect(fails, Game.busy_job(bot.id) == ji, "сессия не знает, что бот занят делом")
		var before := m.supply_done
		Sfx.played.clear()
		t.arrived_at = Game.day_t - Director.WORK_SEC - 0.1
		await _frames(tree, 3)
		ok += _expect(fails, t.done and not bf.working and bf.position.distance_to(home) < 2.0, "бот не вернулся на своё место")
		if real:
			ok += _expect(fails, m.supply_done == before + 1, "честная работа бота не дала запасов")
		else:
			ok += _expect(fails, m.supply_done == before and Sfx.played.has(&"job_fail"), "пустая работа дала запасы или прошла без звука")

	# 9. Пустую работу замечают: улика и реплика с местом
	var upyr: Villager = null
	var human: Villager = null
	for b: Villager in m.alive_bots():
		if b.is_upyr and upyr == null:
			upyr = b
		if not b.is_upyr and human == null:
			human = b
	var seen_line: ChatLine = null
	for k in range(80):
		var ls := Game.director.after_job(bot.id, ji, false, false)
		if not ls.is_empty():
			seen_line = ls[0]
			break
	ok += _expect(fails, seen_line != null and seen_line.text.contains(m.jobs[ji].place.split(" ")[1].left(5)), "пустую работу никто не заметил или реплика без места")
	ok += _expect(fails, Game.director.badges(bot.id).has("fake"), "у замеченного нет улики «работал впустую»")
	ok += _expect(fails, Game.director.evidence_text(bot).contains("впустую"), "в шторке нет улики словами")
	# клевета: упырь говорит «впустую» про честного работника
	if upyr != null and human != null:
		var lie: ChatLine = null
		for k in range(120):
			var ls2 := Game.director.after_job(human.id, ji, true, true)
			for l: ChatLine in ls2:
				if l.speaker.is_upyr and l.speaker != human:
					lie = l
			if lie != null:
				break
		ok += _expect(fails, lie != null and Game.director.badges(human.id).has("fake"), "упыри не клевещут на честных работников")

	# 10. Пузырь едет за говорящим
	var speaker: Villager = m.alive_bots()[1]
	var sf: VillagerFigure = cr.figures[speaker.id]
	m.post(ChatLine.say(speaker, "Пойду-ка я за водой."))
	await _frames(tree, 2)
	sf.walk_to(sf.position + Vector2(-90, 20))
	await _frames(tree, 3)
	var bb: Bubbles.Bubble = null
	for b: Bubbles.Bubble in Nav.bubbles.alive():
		if b.who == speaker.name:
			bb = b
	var head := sf.head_global()
	ok += _expect(fails, bb != null and absf(bb.anchor.x - head.x) < 1.0 and bb.rect.end.y <= head.y + 1.0, "пузырь не поехал за говорящим")
	# двое из одного ряда, далеко друг от друга: пузыри рядом на одной высоте.
	# Оба идут в одну точку — пузыри обязаны расступиться, а не лечь друг на друга
	Nav.bubbles.clear()
	var row: Array[Villager] = []
	var row_y: float = cr.ring[m.alive_bots()[0].id].y
	for b2: Villager in m.alive_bots():
		if absf(cr.ring[b2.id].y - row_y) < 1.0:
			cr.figures[b2.id].walk_to(cr.ring[b2.id])
			row.append(b2)
	if row.size() < 2:
		row = m.alive_bots().duplicate()
		for fallback: Villager in row:
			cr.figures[fallback.id].walk_to(cr.ring[fallback.id])
	await _frames(tree, 4)
	# двое ближе всех к середине кадра — их пузыри стоят ровно над головами, а не прижаты к краю
	var cx := vp.x * 0.5
	row.sort_custom(func(a: Villager, c: Villager) -> bool:
		return absf(cr.figures[a.id].head_global().x - cx) < absf(cr.figures[c.id].head_global().x - cx))
	var pair: Array[Villager] = [row[0], row[1]]
	for tv: Villager in pair:
		m.post(ChatLine.say(tv, "Я тут."))
		await _frames(tree, 1)
	var meet := (cr.figures[pair[0].id].position + cr.figures[pair[1].id].position) * 0.5
	for tv: Villager in pair:
		(cr.figures[tv.id] as VillagerFigure).walk_to(meet)
	await _frames(tree, 3)
	var stacked := true
	var live := Nav.bubbles.alive()
	for i in range(live.size()):
		for j in range(i + 1, live.size()):
			if live[i].rect.grow(-1.0).intersects(live[j].rect.grow(-1.0)):
				stacked = false
	ok += _expect(fails, stacked and live.size() == 2, "говорящие сошлись — пузыри налезли друг на друга (пузырей %d)" % live.size())

	# 11. Ночь: горит столько фонарей, сколько заправили; полные запасы — меньше гибели на улице
	m.supply_done = m.supply_total
	m.resource_done_by_kind[0] = m.resource_kind_total(JobDef.Kind.WATER)
	m.resource_done_by_kind[1] = m.resource_kind_total(JobDef.Kind.WOOD)
	m.resource_done_by_kind[2] = v.def.lamps.size()
	m.resource_total_by_kind[2] = v.def.lamps.size()
	var full := m.outside_death_chance()
	var water_safety := minf(float(m.resource_count(JobDef.Kind.WATER)) * Match.WATER_RISK_PER, Match.WATER_MAX * Match.WATER_RISK_PER)
	var wood_safety := minf(float(m.resource_count(JobDef.Kind.WOOD)) * Match.WOOD_RISK_PER, Match.WOOD_MAX * Match.WOOD_RISK_PER)
	var expected_safety := water_safety + wood_safety
	ok += _expect(fails, absf(m.config.outside_death_chance(m.day) - full - expected_safety) < 0.001, "вода и дрова не снижают риск на улице")
	Game.end_day()
	await _settle(tree)
	if m.phase == Match.Phase.VOTE:
		Game.vote(-1)
		await _settle(tree)
		Game.proceed()
		await _settle(tree)
	ok += _expect(fails, v.lamps_fueled == v.def.lamps.size(), "при полных запасах горят не все фонари (%d)" % v.lamps_fueled)
	ok += _expect(fails, not v.jobs_layer.visible and v.follow == null, "ночью остались значки дел или камера следит")
	ok += _expect(fails, v.scale.x < scale_day / 1.2, "ночью камера не отъехала (%.2f, днём %.2f)" % [v.scale.x, scale_day])
	# новый день — запасы с нуля, пустые фонари ночью
	Game.choose_house(0)
	await _settle(tree)
	if m.phase == Match.Phase.DOOR:
		if Game.door_role() == Match.DoorRole.GUEST:
			Game.plea("beg")
			await _settle(tree)
			Game.proceed()
		else:
			var none: Array[int] = []
			Game.admit(none)
		await _settle(tree)
	if m.phase == Match.Phase.MORNING:
		Game.proceed()
		await _settle(tree)
	if m.phase == Match.Phase.DAY:
		ji = m.job_index(&"water")
		ok += _expect(fails, m.supply_done == 0 and m.job_left[ji] == m.jobs[ji].portions and m.supply_total == _portions(m), "новый день начался не с пустыми запасами")
		Game.end_day()
		await _settle(tree)
		if m.phase == Match.Phase.VOTE:
			Game.vote(-1)
			await _settle(tree)
			Game.proceed()
			await _settle(tree)
		if m.phase == Match.Phase.NIGHT:
			ok += _expect(fails, v.lamps_fueled == 0, "без запасов ночью горят фонари (%d)" % v.lamps_fueled)

	ok += await _village_layout(tree, fails)
	print("=== живой день: %d проверок ===" % (ok + fails.size()))
	if fails.is_empty():
		print("ИТОГ: OK — камера идёт за игроком, ходьба и дела работают, запасы зажигают фонари")
		tree.quit(0)
	else:
		for f2: String in fails:
			print("  ✗ " + f2)
		print("ИТОГ: НАРУШЕНИЙ: %d" % fails.size())
		tree.quit(1)



# =============================================================
# Обереги (Task 25): целый, треснул, расколот. Слабеют за ночь, днём их чинят как дело.
# Расколотый пускает тварь из леса в дом, где ночуют вдвоём; целый бережёт одиночку.
# =============================================================
## Ночь по правилам: together людей в доме 0 (первый добежавший — хозяин, впускает всех),
## остальные в доме 1. Оберег дома 0 перед ночью — tal0.
## Расстановка посёлка по всем 12 главам: дом не стоит на воде и не лезет на соседа, а забор, колодец,
## фонари, дела и реквизит не упираются в стены. Люди ходят вокруг стен, поэтому тут же проверяем проход к двери.
## Сколько человек из 12 встанет в очередь у каждой двери. Цифры сняты со старой расстановки (не выше 9):
## сдвиг дома, который закрыл бы очередь соседа, теперь краснит тест.
const QUEUE_MIN := {
	"a1c1": [9, 9, 9, 9, 9],
	"a1c2": [4, 9, 9, 9, 9],
	"a1c3": [9, 4, 8, 9, 9],
	"a2c1": [9, 9, 9, 9, 9],
	"a2c2": [5, 9, 9, 9, 9],
	"a2c3": [9, 3, 8, 7, 9],
	"a3c1": [5, 5, 9, 9, 9],
	"a3c2": [6, 9, 9, 9, 9],
	"a3c3": [6, 6, 9, 9, 9],
	"a4c1": [9, 9, 9, 9, 9],
	"a4c2": [4, 9, 9, 9, 9],
	"a4c3": [9, 4, 9, 9, 9],
}


static func _village_layout(tree: SceneTree, fails: PackedStringArray) -> int:
	var ok := 0
	var vv := VillageView.new()
	var first := true
	for id: String in Campaign.ORDER:
		var def := Campaign.village_for_chapter(id)
		if first:
			vv.setup(def, 5, L.houses())
			tree.root.add_child(vv)
			first = false
		else:
			vv.set_village(def, 5, L.houses())
		var houses: Array[HouseDef] = []
		houses.append_array(def.shelters)
		houses.append_array(def.decor)
		var feet: Array[Rect2] = []
		var rects: Array[Rect2] = []
		for h: HouseDef in houses:
			var r := vv.house_rect(h)
			rects.append(r)
			feet.append(Rect2(r.position.x + r.size.x * 0.08, r.position.y, r.size.x * 0.84, h.pos.y - r.position.y))
		var min_shelter_width := INF
		var max_shelter_width := 0.0
		for i in range(def.shelters.size()):
			var shelter_width: float = rects[i].size.x
			min_shelter_width = minf(min_shelter_width, shelter_width)
			max_shelter_width = maxf(max_shelter_width, shelter_width)
		var shelter_width_ratio := max_shelter_width / maxf(min_shelter_width, 1.0)
		ok += _expect(fails, def.shelters.is_empty() or shelter_width_ratio <= 1.65,
			"%s: размеры убежищ расходятся в %.2f раза (%.0f–%.0f px)" % [id, shelter_width_ratio, min_shelter_width, max_shelter_width])
		for i in range(houses.size()):
			var h := houses[i]
			var f := feet[i]
			var base := Rect2(f.position.x - 14.0, h.pos.y - 18.0, f.size.x + 28.0, 26.0)
			ok += _expect(fails, vv.water_share(base) <= 0.0, "%s: дом %d стоит на воде (%.0f%% основания)" % [id, i, vv.water_share(base) * 100.0])
			ok += _expect(fails, h.pos.x >= 90.0 and h.pos.x <= 650.0 and h.pos.y >= 120.0 and h.pos.y <= 520.0, "%s: дом %d у края поля %s" % [id, i, h.pos])
			ok += _expect(fails, not vv.water_at(h.pos + Vector2(0, 22)), "%s: у двери дома %d вода" % [id, i])
			for j in range(i + 1, houses.size()):
				var inter := rects[i].intersection(rects[j])
				if inter.get_area() <= 0.0:
					continue
				var back := i if houses[i].pos.y < houses[j].pos.y else j
				var share := inter.get_area() / rects[back].get_area()
				# фоновый дом (без названия) может частично стоять за соседом: он дальше всех и его закрывают ближние дома
				var overlap_max := 0.25 if houses[i].title.is_empty() or houses[j].title.is_empty() else 0.06
				ok += _expect(fails, share <= overlap_max, "%s: дома %d и %d наезжают друг на друга (%.0f%% дальнего)" % [id, i, j, share * 100.0])
			if i < def.shelters.size():
				var door_front := h.pos + Vector2(0, 22)
				for j in range(houses.size()):
					ok += _expect(fails, j == i or not feet[j].has_point(door_front), "%s: дверь дома %d закрыта домом %d" % [id, i, j])
			var points: Array[Vector2] = [def.well]
			points.append_array(def.lamps)
			for job: JobDef in def.jobs:
				points.append(job.pos)
			for pt: Vector2 in points:
				ok += _expect(fails, not f.grow_individual(8.0, 4.0, 8.0, 10.0).has_point(pt), "%s: точка %s внутри стены дома %d" % [id, pt, i])
			for fence: Vector2 in def.fences:
				var fr := vv.fence_rect(fence)
				fr = Rect2(fr.position.x + 6.0, fr.position.y + fr.size.y * 0.1, fr.size.x - 12.0, fr.size.y * 0.8)
				var share_f := fr.intersection(f).get_area() / fr.get_area()
				ok += _expect(fails, share_f <= 0.03, "%s: забор у %s залез в дом %d (%.0f%%)" % [id, fence, i, share_f * 100.0])
			for pr: Dictionary in def.props:
				var w := float(pr.get("w", 60.0))
				var at: Vector2 = pr.pos
				var z := Rect2(at.x - w * 0.4, at.y - w * 0.8, w * 0.8, w * 0.8 + 4.0)
				var share_p := z.intersection(f).get_area() / z.get_area()
				ok += _expect(fails, share_p <= 0.12, "%s: реквизит %s стоит в доме %d (%.0f%%)" % [id, pr.get("id", ""), i, share_p * 100.0])
		for job: JobDef in def.jobs:
			ok += _expect(fails, not vv.water_at(job.pos), "%s: дело %s стоит в воде" % [id, job.id])
			var job_bounds := def.ground_rect.grow(-3.0)
			if def.rails_y >= 0.0:
				job_bounds.end.y = minf(job_bounds.end.y, def.rails_y - 8.0)
			ok += _expect(fails, job.pos.is_finite() and job_bounds.has_point(job.pos),
				"%s: точка дела %s за пределами игровой карты %s" % [id, job.id, job.pos])
		# днём все 12 жителей с длинными именами встают на площадь, и никто не оказывается за домом
		for name_w: float in [44.0, 56.0]:
			var widths: Array[float] = []
			for k in range(12):
				widths.append(name_w + float((k * 7) % 6) * 7.0)
			var day_spots := vv.crowd.layout_day(widths)
			var hidden := PackedStringArray()
			for sp: Vector2 in day_spots:
				if vv.crowd._hidden(sp):
					hidden.append(str(sp))
			ok += _expect(fails, hidden.is_empty(), "%s: при именах %d px за домом или колодцем встают %d из 12 жителей (%s)" % [id, int(name_w), hidden.size(), ", ".join(hidden)])
		# ночью у одной двери может собраться вся деревня: очередь из 12 должна встать на разные места
		for hi in range(def.shelters.size()):
			var spots := vv.crowd.door_spots(hi, 12, [])
			var distinct := {}
			for sp: Vector2 in spots:
				distinct[Vector2i(sp.round())] = true
			var need: int = QUEUE_MIN[id][hi] if QUEUE_MIN.has(id) and hi < QUEUE_MIN[id].size() else 9
			ok += _expect(fails, distinct.size() >= need, "%s: у двери дома %d помещается %d из 12, нужно хотя бы %d" % [id, hi, distinct.size(), need])
	vv.queue_free()
	return ok


static func _rules_night(seed_v: int, tal0: int, together: int) -> Dictionary:
	var c := (load("res://config/balance_7.tres") as GameConfig).duplicate() as GameConfig
	var m := Match.new()
	m.start(c, seed_v)
	m.begin_day()
	m.end_day()
	var humans: Array[Villager] = []
	for v: Villager in m.villagers:
		if not v.is_upyr:
			humans.append(v)
	var ch: Dictionary[int, int] = {}
	var arr: Dictionary[int, float] = {}
	for v: Villager in m.alive():
		ch[v.id] = 1
	for k in range(together):
		ch[humans[k].id] = 0
		arr[humans[k].id] = float(k)
	m.seat_night(ch, arr)
	for s: Match.Seat in m.seats:
		var ids: Array[int] = []
		if s.house == 0:
			for v: Villager in s.queue:
				ids.append(v.id)
		m.admit(s, ids)
	m.talisman[0] = tal0
	var before := m.talisman.duplicate()
	var r := m.resolve_night()
	return {"m": m, "r": r, "humans": humans, "before": before}


static func _count(r: NightReport, kind: NightReport.Kind, house: int) -> int:
	var n := 0
	for e: NightReport.Entry in r.entries:
		if e.kind == kind and e.house == house:
			n += 1
	return n


static func talisman() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()

	# 1. Правила: старт — все целы, кроме одного; дело починки только у треснувшего
	var m0 := Match.new()
	m0.start((load("res://config/balance_7.tres") as GameConfig).duplicate() as GameConfig, 77)
	var cracked := 0
	for t: int in m0.talisman:
		if t == Match.TALISMAN_MAX - 1:
			cracked += 1
	ok += _expect(fails, m0.talisman.size() == m0.houses.size() and cracked == 1, "на старте треснувших оберегов %d, ждём ровно один" % cracked)
	m0.begin_day()
	var tjobs := 0
	var portions := 0
	for j: JobDef in m0.jobs:
		portions += j.portions
		if j.kind == JobDef.Kind.TALISMAN:
			tjobs += 1
			ok += _expect(fails, j.house >= 0 and m0.talisman[j.house] < Match.TALISMAN_MAX and j.portions == Match.TALISMAN_MAX - m0.talisman[j.house],
				"дело починки не у того дома или не столько порций")
	ok += _expect(fails, tjobs == 1 and m0.supply_total == portions, "дел починки %d, запасов %d из %d порций" % [tjobs, m0.supply_total, portions])
	var tj := m0.job_index(StringName("talisman_%d" % m0.talisman.find(Match.TALISMAN_MAX - 1)))
	var th := m0.jobs[tj].house
	ok += _expect(fails, not m0.do_job(m0.player(), tj, false) and m0.talisman[th] == Match.TALISMAN_MAX - 1, "работа впустую починила оберег")
	ok += _expect(fails, m0.do_job(m0.player(), tj, true) and m0.talisman[th] == Match.TALISMAN_MAX and not m0.job_available(tj), "честная работа не починила оберег")

	# 2. Расколотый оберег: тварь забирает одного из двоих примерно в 70% ночей. Целый — никогда.
	var runs := 400
	var kill0 := 0
	var kill2 := 0
	var host_first := true
	for i in range(runs):
		var a := _rules_night(1000 + i, 0, 2)
		kill0 += _count(a.r, NightReport.Kind.KILLED_CREATURE, 0)
		var seat0: Match.Seat = null
		for s: Match.Seat in (a.m as Match).seats:
			if s.house == 0:
				seat0 = s
		if seat0 == null or seat0.host != (a.humans as Array)[0]:
			host_first = false
		var b := _rules_night(1000 + i, Match.TALISMAN_MAX, 2)
		kill2 += _count(b.r, NightReport.Kind.KILLED_CREATURE, 0)
	print("тварь у расколотого: %d из %d ночей, у целого: %d" % [kill0, runs, kill2])
	ok += _expect(fails, kill0 > runs * 0.6 and kill0 < runs * 0.8, "тварь у расколотого оберега в %d из %d ночей, ждём около 70%%" % [kill0, runs])
	ok += _expect(fails, kill2 == 0, "тварь пришла в дом с целым оберегом (%d раз)" % kill2)
	ok += _expect(fails, host_first, "хозяином двери стал не тот, кто добежал первым")

	# 3. Одиночка: целый оберег бережёт (×0.8), расколотый — тварь (не меньше 70%)
	var alone2 := 0
	var alone0 := 0
	for i in range(runs):
		alone2 += _count(_rules_night(5000 + i, Match.TALISMAN_MAX, 1).r, NightReport.Kind.KILLED_ALONE, 0)
		alone0 += _count(_rules_night(5000 + i, 0, 1).r, NightReport.Kind.KILLED_ALONE, 0)
	var p_out := (load("res://config/balance_7.tres") as GameConfig).outside_death_chance(1)
	print("одиночка: гибель при целом %d, при расколотом %d из %d (без оберега было бы %.0f%%)" % [alone2, alone0, runs, p_out * 100.0])
	ok += _expect(fails, absf(float(alone2) / runs - p_out * Match.ALONE_SAFE) < 0.07, "целый оберег не бережёт одиночку (%d из %d)" % [alone2, runs])
	ok += _expect(fails, absf(float(alone0) / runs - maxf(p_out, Match.CREATURE_KILL)) < 0.07, "расколотый оберег не опасен одиночке (%d из %d)" % [alone0, runs])

	# 4. Обереги слабеют: около половины за ночь, каждое ослабление — в утренней сводке
	var could := 0
	var worn := 0
	var reported := true
	for i in range(runs):
		var a := _rules_night(9000 + i, Match.TALISMAN_MAX, 2)
		var mm: Match = a.m
		var bf: PackedInt32Array = a.before
		for h in range(bf.size()):
			if bf[h] > 0:
				could += 1
				var dropped := bf[h] - mm.talisman[h]
				worn += dropped
				if dropped != _count(a.r, NightReport.Kind.TALISMAN_WORN, h):
					reported = false
	ok += _expect(fails, absf(float(worn) / maxf(1.0, could) - Match.TALISMAN_DECAY) < 0.06, "обереги слабеют в %d из %d случаев, ждём около половины" % [worn, could])
	ok += _expect(fails, reported, "ослабший оберег не попал в утреннюю сводку")

	# 5. Утренние строки
	var ms := MorningScreen.new()
	ms.m = m0
	var e1 := NightReport.Entry.new()
	e1.kind = NightReport.Kind.KILLED_CREATURE
	e1.who = m0.villagers[1]
	e1.house = 0
	var e2 := NightReport.Entry.new()
	e2.kind = NightReport.Kind.TALISMAN_WORN
	e2.house = 0
	var t1 := ms._text(e1)
	var t2 := ms._text(e2)
	ms.free()
	ok += _expect(fails, t1.to_lower().contains("тварь") and t1.contains("Оберег"), "утром не сказано про тварь: «%s»" % t1)
	ok += _expect(fails, t2.contains("Оберег") and t2.contains("подправить"), "утром не сказано, что оберег ослаб: «%s»" % t2)

	# 6. На поле: оберег виден, его дело — значок у дома; починил — оберег цел
	Save.set_difficulty("normal")
	var v := Nav.village
	Nav.start_match()
	await _settle(tree)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	Game._feed_gen += 1
	await _settle(tree)
	var m := Game.m
	var day := Nav.host.current as DayScreen
	ok += _expect(fails, v.talismans == m.talisman, "на поле обереги не те, что в правилах")
	var h := m.talisman.find(Match.TALISMAN_MAX - 1)
	var ji := m.job_index(StringName("talisman_%d" % h))
	ok += _expect(fails, h >= 0 and ji >= 0 and m.jobs[ji].kind == JobDef.Kind.TALISMAN, "у треснувшего оберега нет дела починки")
	if ji >= 0:
		v.pan_by(m.jobs[ji].pos.x - v.cam_x)
		await _frames(tree, 2)
		var icon := v.jobs_layer.icon_rect_global(ji)
		var house_g := v.to_global(v.def.shelters[h].pos)
		ok += _expect(fails, icon.get_center().distance_to(house_g) < 260.0 * v.scale.x, "значок починки далеко от своего дома")
		Nav.handle_intent(Intent.FIELD_TAP, {"pos": icon.get_center()}, day)
		await _frames(tree, 3)
		ok += _expect(fails, Game.player_job == ji, "тап по значку починки не поставил игрока работать")
		var guard := 0.0
		while Game.player_job >= 0 and guard < 8.0:
			await tree.create_timer(0.1).timeout
			guard += 0.1
		await _frames(tree, 2)
		ok += _expect(fails, m.talisman[h] == Match.TALISMAN_MAX and v.talismans[h] == Match.TALISMAN_MAX, "починил, а оберег не цел (правила %d, поле %d)" % [m.talisman[h], v.talismans[h]])
	# ночью в списке видно, какой оберег ослаб
	m.talisman[0] = 0
	if m.houses.size() > 1:
		m.talisman[1] = 1
	Game.end_day()
	await _settle(tree)
	if m.phase == Match.Phase.VOTE:
		Game.vote(-1)
		await _settle(tree)
		Game.proceed()
		await _settle(tree)
	var ns := Nav.host.current as NightScreen
	ok += _expect(fails, ns != null and ns._rows[0].text.contains("оберег расколот") and (m.houses.size() < 2 or ns._rows[1].text.contains("оберег треснул")),
		"в списке домов не видно, что оберег ослаб")
	ok += _expect(fails, v.talismans[0] == 0, "ночью на поле оберег не расколот")

	# 7. У двери (TASK-074): протяжка и тап по карточке показывают состояние оберега из правил матча
	var door_seat := Match.Seat.new()
	door_seat.house = 0
	door_seat.host = m.player()
	var door_bots := m.alive_bots()
	door_seat.queue.assign([door_bots[0]])
	var door_scr := DoorScreen.new()
	door_scr.role = Match.DoorRole.HOST
	door_scr.seat = door_seat
	door_scr.pleas[door_bots[0].id] = "Открой."
	Nav.show(door_scr)
	await _settle(tree)
	var reveal := door_scr.find_child("Talisman", true, false) as TalismanReveal
	ok += _expect(fails, reveal != null and reveal.level == -1 and reveal.get_global_rect().size.y >= 48.0, "у двери нет карточки оберега нужного размера")
	if reveal != null:
		var shown: Array[int] = []
		reveal.revealed.connect(func(l: int) -> void: shown.append(l))
		var want_kinds := {2: "talisman", 1: "talisman_cracked", 0: "talisman_broken"}
		for lvl: int in [2, 1, 0]:
			m.talisman[0] = lvl
			shown.clear()
			await _swipe_right(tree, reveal.get_global_rect(), 0.5)
			ok += _expect(fails, shown == [lvl] and reveal.level == lvl and reveal._glyph.kind == want_kinds[lvl] and reveal._text.text == L.t(TalismanReveal.text_key(lvl)),
				"протяжка по оберегу при состоянии %d: показано %s, значок %s" % [lvl, str(shown), reveal._glyph.kind])
		m.talisman[0] = 1
		shown.clear()
		var centre := reveal.get_global_rect().get_center()
		_push_mouse(tree, centre, true, 0)
		_push_mouse(tree, centre, false, 0)
		await _frames(tree, 2)
		ok += _expect(fails, shown == [1], "тап по оберегу показал %s" % str(shown))
		m.talisman[0] = 0
		shown.clear()
		_push_mouse(tree, centre, true, 0)
		_push_mouse(tree, centre + Vector2(20, 0), null, MOUSE_BUTTON_MASK_LEFT)
		_push_mouse(tree, centre + Vector2(20, 0), false, 0)
		await _frames(tree, 2)
		ok += _expect(fails, shown.is_empty(), "короткое движение показало оберег %s" % str(shown))
		ok += _expect(fails, _reading_lines(door_scr) <= 2, "карточка оберега добавила строки текста до первого действия")

	print("=== обереги: %d проверок ===" % (ok + fails.size()))
	if fails.is_empty():
		print("ИТОГ: OK — обереги слабеют, чинятся делом, расколотый пускает тварь, целый бережёт")
		tree.quit(0)
	else:
		for f2: String in fails:
			print("  ✗ " + f2)
		print("ИТОГ: НАРУШЕНИЙ: %d" % fails.size())
		tree.quit(1)



# =============================================================
# Колокол (Task 26): по звону все бегут к домам в реальном времени. Кто первым
# у двери — хозяин, очередь в порядке прибытия. Не выбрал дом за звон — бежишь последним.
# =============================================================
## Довести партию до ночи: день → (голосование) → колокол.
static func _to_night(tree: SceneTree) -> void:
	Game.end_day()
	await _settle(tree)
	if Game.m.phase == Match.Phase.VOTE:
		Game.vote(-1)
		await _settle(tree)
		Game.proceed()
		await _settle(tree)


static func _new_day(tree: SceneTree) -> void:
	Nav.start_match()
	await _settle(tree)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	Game._feed_gen += 1
	await _settle(tree)


## Очередь у каждой двери идёт по времени прибытия, хозяин — первый.
static func _seats_in_order(m: Match, arrive: Dictionary[int, float]) -> bool:
	for s: Match.Seat in m.seats:
		var line: Array[Villager] = [s.host]
		line.append_array(s.queue)
		for k in range(1, line.size()):
			if arrive.get(line[k - 1].id, 1.0e6) > arrive.get(line[k].id, 1.0e6):
				return false
	return true


static func bell() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()

	# 1. Правила: порядок у двери — по прибытию; кого нет во временах, тот после всех
	var c := (load("res://config/balance_7.tres") as GameConfig).duplicate() as GameConfig
	var m0 := Match.new()
	m0.start(c, 31)
	m0.begin_day()
	m0.end_day()
	var ch: Dictionary[int, int] = {}
	var arr: Dictionary[int, float] = {}
	var ids: Array[int] = []
	for v: Villager in m0.alive():
		ch[v.id] = 0
		ids.append(v.id)
	for k in range(ids.size() - 1):
		arr[ids[k]] = 10.0 - k        # последний в списке без времени — опоздал
	m0.seat_night(ch, arr)
	var s0: Match.Seat = m0.seats[0]
	ok += _expect(fails, s0.host.id == ids[ids.size() - 2] and s0.queue.back().id == ids.back() and _seats_in_order(m0, arr),
		"у двери стоят не в порядке прибытия")

	# 2. Пресеты: звон короче на сложной, длиннее на лёгкой; ползунок в настройках
	ok += _expect(fails, Difficulty.preset("easy").run_seconds > Difficulty.preset("normal").run_seconds and Difficulty.preset("hard").run_seconds < Difficulty.preset("normal").run_seconds,
		"время колокола не зависит от сложности")
	ok += _expect(fails, GameConfig.LABELS.has("run_seconds"), "нет ползунка «Бег до дома»")

	# 3. Колокол: бег начался, у ботов реакция и время прибытия, идёт отсчёт
	Save.set_difficulty("normal")
	var v := Nav.village
	await _new_day(tree)
	await _to_night(tree)
	Game.hold(&"test")
	await _settle(tree)
	var m := Game.m
	var ns := Nav.host.current as NightScreen
	var all_bots := true
	var times_ok := true
	for b: Villager in m.alive_bots():
		if not Game.run_choices.has(b.id):
			all_bots = false
			continue
		var rt: float = Game.run_react[b.id]
		if rt < Director.RUN_REACT_FAST.x - 0.001 or rt > Director.RUN_REACT.y + 0.001 or Game.run_arrive[b.id] <= rt:
			times_ok = false
	ok += _expect(fails, m.phase == Match.Phase.NIGHT and Game.run_on and Game.run_house == -1 and all_bots, "колокол не отправил всех ботов бежать")
	ok += _expect(fails, times_ok, "у ботов нет реакции на колокол или время прибытия раньше старта")
	ok += _expect(fails, Game.clock.running() and Game.clock.time_left() > m.config.run_seconds - 1.0 and Game.clock.time_left() <= m.config.run_seconds,
		"нет обратного отсчёта колокола (%.1f с)" % Game.clock.time_left())
	ok += _expect(fails, ns != null and _find_button(ns, "Идти") == null and ns._status.text.contains("колокол"), "на экране ночи кнопка «Идти» или нет призыва бежать")
	# первая ночь с подсказкой: колокол ждёт новичка, боты стоят на местах
	var standing := true
	for b: Villager in m.alive_bots():
		if v.crowd.figures[b.id].position.distance_to(v.crowd.ring[b.id]) > 2.0:
			standing = false
	ok += _expect(fails, Game.held_by(&"hint") and standing, "первая ночь не ждёт, пока новичок прочтёт подсказку")

	# 4. Пауза: время бега и отсчёт стоят
	var rt0 := Game.run_t
	var cl0 := Game.clock.time_left()
	await tree.create_timer(0.3).timeout
	ok += _expect(fails, Game.run_t == rt0 and Game.clock.time_left() == cl0, "на паузе бег продолжается")

	# 5. Выбрал дом — время до двери считается от того места, где стоишь; передумал — пересчёт
	var d0: float = Game.run_distance.call(0, 0)
	ns.select_house(0)
	await _frames(tree, 2)
	ok += _expect(fails, Game.run_house == 0 and absf(Game.run_arrive[0] - (Game.run_t + d0 / (Director.RUN_SPEED * Game.PLAYER_RUN))) < 0.01, "время прибытия игрока посчитано неверно")
	ok += _expect(fails, ns._status.text.contains(m.houses[0]), "на экране не сказано, куда бежишь")
	ok += _expect(fails, not Game.held_by(&"hint"), "выбрал дом, а колокол всё ещё ждёт")
	var ahead := Nav.run_ahead()
	ok += _expect(fails, ns._status.text.contains("Добежишь первым") if ahead.is_empty() else ns._status.text.contains("Раньше тебя у двери: " + ", ".join(ahead)),
		"на экране не сказано, кто добежит раньше тебя: «%s»" % ns._status.text)
	var d1: float = Game.run_distance.call(0, 1)
	ns.select_house(1)
	await _frames(tree, 2)
	ok += _expect(fails, Game.run_house == 1 and absf(Game.run_arrive[0] - (Game.run_t + d1 / (Director.RUN_SPEED * Game.PLAYER_RUN))) < 0.01, "смена дома на бегу не пересчитала время")
	# на поле: у каждой двери первым стоит тот, кто добежит первым
	var cr := v.crowd
	var first_ok := true
	for hh in range(v.open_count):
		var group: Array[int] = []
		for vid: int in Game.run_choices:
			if Game.run_choices[vid] == hh and m.get_villager(vid).alive:
				group.append(vid)
		if hh == 1:
			group.append(0)
		if group.size() < 2:
			continue
		group.sort_custom(func(a: int, b: int) -> bool: return Game.run_arrive[a] < Game.run_arrive[b])
		var d_first := cr.figures[group[0]].position.distance_to(v.def.shelters[hh].pos)
		for k in range(1, group.size()):
			if cr.figures[group[k]].position.distance_to(v.def.shelters[hh].pos) < d_first - 1.0:
				first_ok = false
	ok += _expect(fails, first_ok, "на поле ближе к двери стоит не тот, кто добежит первым")

	# 6. Все добежали — ночь начинается до конца звона, очередь по времени прибытия
	Game.release(&"test")
	var ran := 0.0
	while m.phase == Match.Phase.NIGHT and ran < float(m.config.run_seconds) + 2.0:
		await tree.process_frame
		ran += maxf(tree.root.get_process_delta_time(), 0.001)
	ok += _expect(fails, m.phase != Match.Phase.NIGHT and m.player().night_house == 1, "бег не закончился во втором доме")
	ok += _expect(fails, _seats_in_order(m, Game.run_arrive), "очередь у двери не по времени прибытия")
	ok += _expect(fails, Game.run_t < float(m.config.run_seconds), "ночь ждала конца звона, хотя все добежали")

	# 7. Колокол отзвонил, дом не выбран: бежишь туда, куда собирался днём, — последним
	await _new_day(tree)
	m = Game.m
	m.player().announced_house = 1
	await _to_night(tree)
	ok += _expect(fails, Game.run_on and Game.run_house == -1, "второй колокол не начался")
	Game.clock.start(0.05)
	var w := 0.0
	while m.phase == Match.Phase.NIGHT and w < 2.0:
		await tree.process_frame
		w += maxf(tree.root.get_process_delta_time(), 0.001)
	var my_seat: Match.Seat = null
	for s: Match.Seat in m.seats:
		if s.host == m.player() or s.queue.has(m.player()):
			my_seat = s
	ok += _expect(fails, m.phase != Match.Phase.NIGHT and m.player().night_house == 1, "по концу звона игрок не побежал туда, куда собирался")
	ok += _expect(fails, my_seat != null and (my_seat.queue.is_empty() and my_seat.host == m.player() or my_seat.queue.back() == m.player()),
		"опоздавший игрок встал не последним")

	# 8. Не собирался никуда — бежит к ближайшему дому
	await _new_day(tree)
	m = Game.m
	m.player().announced_house = -1
	await _to_night(tree)
	var near := 0
	for hh in range(m.houses.size()):
		if float(Game.run_distance.call(0, hh)) < float(Game.run_distance.call(0, near)):
			near = hh
	Game.clock.start(0.05)
	w = 0.0
	while m.phase == Match.Phase.NIGHT and w < 2.0:
		await tree.process_frame
		w += maxf(tree.root.get_process_delta_time(), 0.001)
	ok += _expect(fails, m.player().night_house == near, "без выбора игрок побежал не к ближайшему дому (%d, ближе %d)" % [m.player().night_house, near])

	# 9. Мёртвому колокол не нужен: без бега и отсчёта, кнопка «Дальше»
	await _new_day(tree)
	m = Game.m
	m.player().alive = false
	await _to_night(tree)
	ns = Nav.host.current as NightScreen
	var next := _find_button(ns, "Дальше") if ns != null else null
	ok += _expect(fails, not Game.run_on and not Game.clock.running() and next != null, "мёртвому игроку запущен бег или нет «Дальше»")
	if next != null:
		next.pressed.emit()
		await _settle(tree)
	ok += _expect(fails, m.phase != Match.Phase.NIGHT, "без игрока ночь не пошла дальше")

	# 10. Запоздалый бег бота: стоит, пока не услышал колокол, потом бежит
	await _new_day(tree)
	Game.hold(&"test_delayed_run")
	Juice.instant = false
	var probe: VillagerFigure = cr.figures[Game.m.alive_bots()[0].id]
	var p0 := probe.position
	var to := Vector2.INF
	for direction: Vector2 in [Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN, Vector2.UP]:
		var candidate := cr.walk_clamp(p0 + 60.0 * direction)
		if candidate.distance_to(p0) > 40.0 and not cr.walk_route(p0, candidate).is_empty():
			to = candidate
			break
	var started := probe.run_to(to, 0.4, 0.6)
	await tree.create_timer(0.3).timeout
	var still := probe.position.distance_to(p0) < 0.5
	await tree.create_timer(1.2).timeout
	Juice.instant = true
	Game.release(&"test_delayed_run")
	ok += _expect(fails, started and still and probe.position.distance_to(to) < 1.0, "задержка перед бегом не работает")

	print("=== колокол: %d проверок ===" % (ok + fails.size()))
	if fails.is_empty():
		print("ИТОГ: OK — колокол, бег в реальном времени, очередь по прибытию, опоздавший последний")
		tree.quit(0)
	else:
		for f2: String in fails:
			print("  ✗ " + f2)
		print("ИТОГ: НАРУШЕНИЙ: %d" % fails.size())
		tree.quit(1)



# =============================================================
# Общее для задач 27–30: партия по правилам, доведённая до ночи нужного дня.
# =============================================================
static func _rules_to_night(seed_v: int, night: int, force_event: int = -1) -> Match:
	var c := (load("res://config/balance_7.tres") as GameConfig).duplicate() as GameConfig
	var m := Match.new()
	m.start(c, seed_v)
	m.force_event = force_event
	m.begin_day()
	m.day = night
	m.end_day()
	if m.phase == Match.Phase.VOTE:
		var none: Dictionary[int, int] = {}
		m.apply_vote(none)
		m.after_vote()
	return m


## Ночь по правилам: все разбегаются как попало, двери открывают боты (и игрок — первому в очереди).
static func _rules_seat(m: Match, d: Director) -> void:
	var ch := d.night_choices()
	ch[0] = m.rng.randi_range(0, m.houses.size() - 1)
	m.seat_night(ch)


## Весь текст экрана двери лежит на тёмной плотной подложке.
static func _on_plate(ds: DoorScreen) -> bool:
	var plate := ds._box.get_parent() as PanelContainer if ds._box != null else null
	if plate == null:
		return false
	var sb := plate.get_theme_stylebox("panel") as StyleBoxFlat
	if sb == null or sb.bg_color.a < 0.8 or sb.bg_color.v > 0.2:
		return false
	for c: Control in _controls(ds.body):
		if c is Label and c.is_visible_in_tree() and not plate.is_ancestor_of(c):
			return false
	return ds.footer.get_parent() is PanelContainer   # кнопки тоже на подложке


## Нажать «Подробнее» на экране и вернуть текст шторки (шторка закрывается).
static func _more_text(s: Node) -> String:
	var b := s.find_child("More", true, false) as Button
	if b == null:
		return ""
	b.pressed.emit()
	var sh := s.find_child("InfoSheet", true, false) as InfoSheet
	if sh == null:
		return ""
	var t := _all_text(sh)
	sh.close()
	sh.get_parent().remove_child(sh)       # уйдёт из дерева сразу, удалится в конце кадра
	return t


static func _all_text(root: Node) -> String:
	var out := PackedStringArray()
	for c: Control in _controls(root):
		if c is Label and c.is_visible_in_tree():
			out.append((c as Label).text)
		elif c is Button and c.is_visible_in_tree():
			out.append((c as Button).text)
	return "\n".join(out)


static func _finish(fails: PackedStringArray, ok: int, title: String, good: String) -> void:
	var tree := Nav.get_tree()
	print("=== %s: %d проверок ===" % [title, ok + fails.size()])
	if fails.is_empty():
		print("ИТОГ: OK — " + good)
		tree.quit(0)
	else:
		for f2: String in fails:
			print("  ✗ " + f2)
		print("ИТОГ: НАРУШЕНИЙ: %d" % fails.size())
		tree.quit(1)


# =============================================================
# События ночи (Task 30): туман, полная луна, тихая ночь, ливень. Со второй ночи,
# примерно в половине ночей. Объявляются с колоколом, утром — в сводке.
# =============================================================
static func events() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()

	# 1. Первая ночь всегда обычная; со второй — около половины ночей, все четыре события бывают
	var first := 0
	for i in range(200):
		if _rules_to_night(100 + i, 1).night_event != Match.Event.NONE:
			first += 1
	var seen: Dictionary[int, int] = {}
	var nights := 0
	var with_event := 0
	for i in range(400):
		var m := _rules_to_night(700 + i, 2)
		if m.phase != Match.Phase.NIGHT:
			continue
		nights += 1
		if m.night_event != Match.Event.NONE:
			with_event += 1
			seen[m.night_event] = seen.get(m.night_event, 0) + 1
	print("события: первая ночь %d из 200, со второй %d из %d, виды %s" % [first, with_event, nights, seen])
	ok += _expect(fails, first == 0, "событие в первую ночь (%d раз)" % first)
	ok += _expect(fails, absf(float(with_event) / maxf(1, nights) - Match.EVENT_P) < 0.08, "события в %d из %d ночей, ждём около половины" % [with_event, nights])
	ok += _expect(fails, seen.size() == 4, "бывают не все события: %s" % seen)

	# 2. Что меняет каждое событие
	var fog := _rules_to_night(5, 2, Match.Event.FOG)
	var calm := _rules_to_night(5, 2, Match.Event.NONE)
	fog.supply_done = fog.supply_total
	calm.supply_done = calm.supply_total
	for stocked: Match in [fog, calm]:
		stocked.resource_done_by_kind[0] = stocked.resource_kind_total(JobDef.Kind.WATER)
		stocked.resource_done_by_kind[1] = stocked.resource_kind_total(JobDef.Kind.WOOD)
	ok += _expect(fails, fog.run_seconds() == fog.config.run_seconds - Match.FOG_RUN and calm.run_seconds() == calm.config.run_seconds, "туман не укорачивает звон")
	ok += _expect(fails, absf(fog.outside_death_chance() - calm.outside_death_chance() - Match.FOG_DEATH) < 0.001, "в тумане улица не опаснее")
	var quiet := _rules_to_night(5, 2, Match.Event.QUIET)
	quiet.supply_done = quiet.supply_total
	quiet.resource_done_by_kind[0] = quiet.resource_kind_total(JobDef.Kind.WATER)
	quiet.resource_done_by_kind[1] = quiet.resource_kind_total(JobDef.Kind.WOOD)
	ok += _expect(fails, absf(calm.outside_death_chance() - quiet.outside_death_chance() - Match.QUIET_SAFE) < 0.001, "тихая ночь не бережёт на улице")
	var rain := _rules_to_night(5, 2, Match.Event.RAIN)
	calm.supply_done = calm.supply_total
	rain.supply_done = rain.supply_total
	rain.resource_done_by_kind[0] = rain.resource_kind_total(JobDef.Kind.WATER)
	rain.resource_done_by_kind[1] = rain.resource_kind_total(JobDef.Kind.WOOD)
	var rain_wood_loss := minf(float(calm.resource_count(JobDef.Kind.WOOD)) * Match.WOOD_RISK_PER, Match.WOOD_MAX * Match.WOOD_RISK_PER)
	var rain_water := minf(float(rain.resource_count(JobDef.Kind.WATER)) * Match.WATER_RISK_PER, Match.WATER_MAX * Match.WATER_RISK_PER)
	ok += _expect(fails, absf(rain.outside_death_chance() - calm.outside_death_chance() - rain_wood_loss) < 0.001, "ливень должен отменять только защиту дров")
	ok += _expect(fails, absf(rain.config.outside_death_chance(rain.day) - rain.outside_death_chance() - rain_water) < 0.001, "ливень отменил защиту от воды")
	# полная луна: к утру слабеют все обереги
	var moon := _rules_to_night(5, 2, Match.Event.MOON)
	var d := Director.new()
	d.attach(moon)
	_rules_seat(moon, d)
	for s: Match.Seat in moon.seats:
		var none: Array[int] = []
		moon.admit(s, none)
	var before := moon.talisman.duplicate()
	moon.resolve_night()
	var all_down := true
	for h in range(before.size()):
		if before[h] > 0 and moon.talisman[h] != before[h] - 1:
			all_down = false
	ok += _expect(fails, all_down, "в полнолуние ослабли не все обереги")
	# тихая ночь: Подражатель не приходит
	var mimics := 0
	for i in range(200):
		var mq := _rules_to_night(900 + i, 2, Match.Event.QUIET)
		if mq.phase != Match.Phase.NIGHT:
			continue
		var dq := Director.new()
		dq.attach(mq)
		_rules_seat(mq, dq)
		for s: Match.Seat in mq.seats:
			if s.mimic != null:
				mimics += 1
	ok += _expect(fails, mimics == 0, "в тихую ночь пришёл Подражатель (%d раз)" % mimics)

	# 3. На экране: колокол объявляет событие, в тумане отсчёт короче, в ливень фонари не горят
	Save.set_difficulty("normal")
	var v := Nav.village
	Nav.start_match()
	await _settle(tree)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	await _settle(tree)
	Game.m.force_event = Match.Event.FOG
	Game.m.day = 2
	Game.m.config.vote_from_day = 9      # без изгнания: игрок точно жив и бежит по колоколу
	await _to_night(tree)
	var ns := Nav.host.current as NightScreen
	ok += _expect(fails, ns != null and _all_text(ns).contains(Match.event_title(Match.Event.FOG)) and ns.find_child("Event", true, false).get_child(0) is Glyph, "колокол не объявил туман значком")
	ok += _expect(fails, ns != null and _more_text(ns).contains(Match.event_text(Match.Event.FOG)), "в «Подробнее» нет, что делает туман")
	ok += _expect(fails, Game.clock.time_left() <= float(Game.m.config.run_seconds - Match.FOG_RUN) + 0.01, "в тумане отсчёт не короче (%.1f с)" % Game.clock.time_left())
	Game.choose_house(0)
	await _settle(tree)
	if Game.m.phase == Match.Phase.DOOR:
		if Game.door_role() == Match.DoorRole.GUEST:
			Game.plea("beg")
			await _settle(tree)
			Game.proceed()
		else:
			var none: Array[int] = []
			Game.admit(none)
		await _settle(tree)
	if Game.m.phase == Match.Phase.MORNING:
		await tree.create_timer(0.3).timeout
		await _settle(tree)
		ok += _expect(fails, _all_text(Nav.host.current).contains(Match.event_text(Match.Event.FOG)), "утром не сказано про туман")
		Game.proceed()
		await _settle(tree)
	if Game.m.phase == Match.Phase.DAY:
		ok += _expect(fails, Game.m.night_event == Match.Event.NONE, "событие ночи осталось на день")
	# ливень: при полных запасах фонари не горят; без ливня — горят
	for ev: int in [Match.Event.NONE, Match.Event.RAIN]:
		Nav.start_match()
		await _settle(tree)
		Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
		await _settle(tree)
		Game.m.force_event = ev
		Game.m.day = 2
		Game.m.config.vote_from_day = 9
		Game.m.supply_done = Game.m.supply_total
		Game.m.resource_done_by_kind[2] = v.def.lamps.size()
		Game.m.resource_total_by_kind[2] = v.def.lamps.size()
		await _to_night(tree)
		var lit := v.lamps_fueled
		if ev == Match.Event.RAIN:
			ok += _expect(fails, Game.m.phase == Match.Phase.NIGHT and lit == 0, "в ливень горят фонари (%d)" % lit)
		else:
			ok += _expect(fails, Game.m.phase == Match.Phase.NIGHT and lit == v.def.lamps.size(), "без ливня при полных запасах горят не все фонари (%d)" % lit)

	_finish(fails, ok, "события ночи", "туман, луна, тишина и ливень меняют ночь и видны игроку")


# =============================================================
# Подражатель у двери (Task 27): со второй ночи тварь стучит в одну из дверей голосом
# жителя, которого там быть не может. Впустили — забирает одного из тех, кто внутри.
# =============================================================
static func mimic() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()

	# 1. Когда и чьим голосом
	var first := 0
	var later := 0
	var nights := 0
	var voice_ok := true
	var sample: Match = null
	for i in range(400):
		var m1 := _rules_to_night(300 + i, 1, Match.Event.NONE)
		var d1 := Director.new()
		d1.attach(m1)
		_rules_seat(m1, d1)
		for s: Match.Seat in m1.seats:
			if s.mimic != null:
				first += 1
		var m2 := _rules_to_night(300 + i, 2, Match.Event.NONE)
		if m2.phase != Match.Phase.NIGHT:
			continue
		var d2 := Director.new()
		d2.attach(m2)
		_rules_seat(m2, d2)
		nights += 1
		for s: Match.Seat in m2.seats:
			if s.mimic == null:
				continue
			later += 1
			if sample == null:
				sample = m2
			if s.mimic.is_player or s.mimic == s.host or s.queue.has(s.mimic) or (s.mimic.alive and s.mimic.night_house == s.house):
				voice_ok = false
			var kn := s.knockers()
			if kn.size() != s.queue.size() + 1 or kn[s.mimic_at] != s.mimic:
				voice_ok = false
	print("Подражатель: первая ночь %d, вторая %d из %d ночей" % [first, later, nights])
	ok += _expect(fails, first == 0, "Подражатель пришёл в первую ночь")
	ok += _expect(fails, absf(float(later) / maxf(1, nights) - Match.MIMIC_P) < 0.08, "Подражатель приходит в %d из %d ночей, ждём около %d%%" % [later, nights, int(Match.MIMIC_P * 100)])
	ok += _expect(fails, voice_ok, "Подражатель говорит голосом того, кто стоит у этой же двери, или игрока")

	# 2. Впустили — забирает одного (около 85%), не впустили — стук слышат все
	var killed := 0
	var admitted := 0
	var knocks := 0
	var cap_ok := true
	var texts_ok := true
	for i in range(600):
		var m := _rules_to_night(2000 + i, 2, Match.Event.NONE)
		if m.phase != Match.Phase.NIGHT:
			continue
		var d := Director.new()
		d.attach(m)
		_rules_seat(m, d)
		var let_in := i % 2 == 0
		for s: Match.Seat in m.seats:
			var ids: Array[int] = []
			if s.mimic != null and let_in:
				s.mimic_at = 0               # голос первым в очереди: открыли ему — места больше нет
				ids.append(s.mimic.id)
			if not s.queue.is_empty():
				ids.append(s.queue[0].id)    # места на всех нет: кто стоит раньше, тот и войдёт
			m.admit(s, ids)
			if s.mimic_in:
				admitted += 1
				if s.admitted.size() + 1 > m.config.capacity - 1:
					cap_ok = false
		var r := m.resolve_night()
		var ms := MorningScreen.new()
		ms.m = m
		for e: NightReport.Entry in r.entries:
			match e.kind:
				NightReport.Kind.KILLED_MIMIC:
					killed += 1
					var t := ms._text(e)
					if not (t.contains("голос") and t.contains(e.voice.name) and t.contains("Подражатель")):
						texts_ok = false
				NightReport.Kind.MIMIC_KNOCK:
					knocks += 1
					if not ms._text(e).contains("стучали голосом"):
						texts_ok = false
		ms.free()
	print("Подражатель впущен %d раз, забрал %d; стучал без ответа %d" % [admitted, killed, knocks])
	ok += _expect(fails, admitted > 40 and float(killed) / admitted > 0.7 and float(killed) / admitted < 0.95, "впущенный Подражатель забирает %d из %d, ждём 70–95%%" % [killed, admitted])
	ok += _expect(fails, knocks > 20, "стук Подражателя не попадает в утреннюю сводку")
	ok += _expect(fails, cap_ok, "Подражатель не занимает место в доме")
	ok += _expect(fails, texts_ok, "утром не сказано, чьим голосом стучали")

	# 3. Боты-хозяева: голос погибшего почти не пускают, голос живого — иногда
	var dead_in := 0
	var alive_in := 0
	var tries := 400
	var base := _rules_to_night(77, 2, Match.Event.NONE)
	var db := Director.new()
	db.attach(base)
	var host: Villager = base.alive_bots()[0]
	var voice: Villager = base.alive_bots()[1]
	for i in range(tries):
		var s := Match.Seat.new()
		s.house = 0
		s.host = host
		s.mimic = voice
		voice.alive = false
		if db.host_decide(s).has(voice.id):
			dead_in += 1
		voice.alive = true
		voice.announced_house = -1
		if db.host_decide(s).has(voice.id):
			alive_in += 1
	print("боты впускают голос: погибшего %d, живого %d из %d" % [dead_in, alive_in, tries])
	ok += _expect(fails, float(dead_in) / tries < 0.1, "боты впускают голос погибшего (%d из %d)" % [dead_in, tries])
	ok += _expect(fails, alive_in > dead_in * 3 and float(alive_in) / tries < 0.5, "боты-хозяева не различают голоса (%d против %d)" % [alive_in, dead_in])

	# 4. Экран двери: голос стоит в очереди со своей мольбой; впустил — Подражатель внутри
	Save.set_difficulty("normal")
	Nav.start_match()
	await _settle(tree)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	await _settle(tree)
	var m := Game.m
	var bots := m.alive_bots()
	var seat := Match.Seat.new()
	seat.house = 0
	seat.host = m.player()
	seat.queue = [bots[0]] as Array[Villager]
	seat.mimic = bots[1]
	seat.mimic_at = 0
	var other := Match.Seat.new()
	other.house = 1
	other.host = bots[1]        # тот, чьим голосом стучат, на самом деле у другой двери
	m.seats = [seat, other] as Array[Match.Seat]
	var ds := DoorScreen.new()
	ds.role = Match.DoorRole.HOST
	ds.seat = seat
	ds.pleas = {bots[0].id: Game.director.plea_for(bots[0]), bots[1].id: Game.director.mimic_plea(bots[1])}
	Nav.show(ds)
	await _settle(tree)
	var txt := _all_text(ds)
	ok += _expect(fails, _more_text(ds).contains("У других дверей: %s." % bots[1].name), "хозяин не видит, кто сейчас у других дверей")
	ok += _expect(fails, ds._rows.size() == 2 and ds._rows.has(bots[1].id) and txt.contains(bots[1].name), "голоса за дверью нет в очереди")
	var plea_ok := false
	for line: String in Phrases.b("MIMIC_PLEAS"):
		if txt.contains(Phrases.fill(line, {"who": bots[1].name, "me_f": bots[1].female})):
			plea_ok = true
	ok += _expect(fails, plea_ok, "у голоса за дверью не его странная мольба")
	ok += _expect(fails, _on_plate(ds), "текст двери не на тёмной подложке: свет из двери его засветит")
	# гость: слышит голос за спиной
	var gseat := Match.Seat.new()
	gseat.house = 1
	gseat.host = bots[2]
	gseat.queue = [m.player()] as Array[Villager]
	gseat.mimic = bots[3]
	var gs := DoorScreen.new()
	gs.role = Match.DoorRole.GUEST
	gs.seat = gseat
	Nav.show(gs)
	await _settle(tree)
	ok += _expect(fails, _all_text(gs).contains("Голос за спиной: %s" % bots[3].name) and _more_text(gs).contains("голосом %s" % _ru_case("gen", bots[3].name)), "гость не слышит голоса Подражателя за спиной")
	ok += _expect(fails, _on_plate(gs), "текст у чужой двери не на тёмной подложке")
	Nav.show_menu()
	await _settle(tree)

	_finish(fails, ok, "Подражатель", "стучит со второй ночи чужим голосом, впустили — забирает, утром все знают")


# =============================================================
# Саботаж (Task 28): упырь портит сделанное — запасы −1, порция возвращается делу.
# Испорченное видят все, кто это был — иногда видит сосед. Игрок-упырь тоже может портить.
# =============================================================
static func sabotage() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()

	# 1. Правила: портить можно только сделанное
	var m0 := Match.new()
	m0.start((load("res://config/balance_7.tres") as GameConfig).duplicate() as GameConfig, 41)
	m0.begin_day()
	var w := m0.job_index(&"water")
	ok += _expect(fails, not m0.can_sabotage(w) and not m0.sabotage(w), "испортили дело, где ещё ничего не сделано")
	m0.do_job(m0.player(), m0.job_index(&"wood"), true)
	ok += _expect(fails, not m0.can_sabotage(w), "у колодца ничего не сделано, а испортить можно (запасы есть у дров)")
	m0.do_job(m0.player(), w, true)
	var left := m0.job_left[w]
	ok += _expect(fails, m0.can_sabotage(w) and m0.sabotage(w) and m0.supply_done == 1 and m0.job_left[w] == left + 1, "саботаж не забрал запасы или не вернул порцию")
	var tj := -1
	for i in range(m0.jobs.size()):
		if m0.jobs[i].kind == JobDef.Kind.TALISMAN:
			tj = i
	if tj >= 0:
		m0.do_job(m0.player(), w, true)
		m0.do_job(m0.player(), tj, true)
		ok += _expect(fails, not m0.can_sabotage(tj), "оберег можно испортить как дело")

	# 2. Боты: портят только упыри и только вместо настоящей работы
	var c := (load("res://config/balance_7.tres") as GameConfig).duplicate() as GameConfig
	var sab := 0
	var fake_upyr := 0
	var wrong := false
	for i in range(300):
		var m := Match.new()
		var d := Director.new()
		m.start(c, 600 + i)
		d.attach(m)
		m.begin_day()
		for t: Director.JobTask in d.plan_jobs(90):
			var who := m.get_villager(t.vid)
			if t.sabotage:
				sab += 1
				if not who.is_upyr or t.real:
					wrong = true
			if who.is_upyr and not t.real:
				fake_upyr += 1
	print("саботаж: %d из %d пустых работ упырей" % [sab, fake_upyr])
	ok += _expect(fails, not wrong, "портит человек или тот, кто работает по-настоящему")
	ok += _expect(fails, absf(float(sab) / maxf(1, fake_upyr) - Director.SABOTAGE_P) < 0.1, "упыри портят в %d из %d случаев" % [sab, fake_upyr])

	# 3. Испорченное видят все; кто это был — иногда видит сосед, это улика
	var seen := 0
	var sys_ok := true
	var md := Match.new()
	var dd := Director.new()
	md.start(c, 9)
	dd.attach(md)
	md.begin_day()
	var upyr: Villager = null
	for b: Villager in md.alive_bots():
		if b.is_upyr:
			upyr = b
	for k in range(200):
		md.do_job(md.player(), w, true)
		var spoiled := md.sabotage(w)
		var lines := dd.after_sabotage(upyr.id, w, spoiled)
		if lines.is_empty() or lines[0].speaker != null or not lines[0].text.contains(md.jobs[w].place):
			sys_ok = false
		if lines.size() > 1:
			seen += 1
	ok += _expect(fails, sys_ok, "испорченное не видно всем: нет строки с местом")
	ok += _expect(fails, seen > 20 and seen < 160, "соседи замечают саботаж в %d из 200 случаев" % seen)
	ok += _expect(fails, dd.badges(upyr.id).has("sabotage") and dd.evidence_text(upyr).contains("испорченного"), "у замеченного нет улики")

	# 4. На поле: бот-упырь испортил — «−1» над делом, запасы меньше
	Save.set_difficulty("normal")
	var v := Nav.village
	Nav.start_match()
	await _settle(tree)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	Game._feed_gen += 1
	await _settle(tree)
	var m := Game.m
	var day := Nav.host.current as DayScreen
	var ji := m.job_index(&"water")
	m.do_job(m.player(), ji, true)
	var bad: Villager = m.alive_bots()[0]
	for b: Villager in m.alive_bots():
		if b.is_upyr:
			bad = b
	var t := Director.JobTask.new()
	t.vid = bad.id
	t.job = ji
	t.start = Game.day_t
	t.real = false
	t.sabotage = true
	var only: Array[Director.JobTask] = [t]
	Game.tasks = only
	await _frames(tree, 3)
	Sfx.played.clear()
	t.arrived_at = Game.day_t - Director.WORK_SEC - 0.1
	await _frames(tree, 3)
	var popped := false
	for p: Dictionary in v.jobs_layer._pops:
		if p.text == "−1":
			popped = true
	ok += _expect(fails, m.supply_done == 0 and popped and Sfx.played.has(&"job_fail"), "на поле не видно, что дело испортили")
	ok += _expect(fails, day.supplies.text() == "Запасы 0 из %d" % m.resource_available(), "капсула припасов не обновилась")

	# 5. Игрок-упырь: у сделанного дела выбор «работать или испортить»; человек выбора не видит
	m.do_job(m.player(), ji, true)
	var was_upyr := m.player().is_upyr
	m.player().is_upyr = false
	await _frames(tree, 2)
	Nav.handle_intent(Intent.FIELD_TAP, {"pos": v.jobs_layer.icon_rect_global(ji).get_center()}, day)
	await _frames(tree, 3)
	ok += _expect(fails, _sheet(day) == null and Game.player_job == ji, "человеку предложили испортить дело")
	Game.cancel_player_job()
	m.player().is_upyr = true
	Nav.handle_intent(Intent.FIELD_TAP, {"pos": v.jobs_layer.icon_rect_global(ji).get_center()}, day)
	await _frames(tree, 3)
	var sh := _sheet(day)
	ok += _expect(fails, sh != null, "упырю не предложили испортить дело")
	if sh != null:
		var done0 := m.supply_done
		sh.close(1)
		await _frames(tree, 4)
		ok += _expect(fails, Game.player_job == ji and Game.player_sab, "упырь не пошёл портить")
		var guard := 0.0
		while Game.player_job >= 0 and guard < 8.0:
			await tree.create_timer(0.1).timeout
			guard += 0.1
		await _frames(tree, 2)
		ok += _expect(fails, m.supply_done == done0 - 1, "игрок-упырь ничего не испортил (запасы %d, было %d)" % [m.supply_done, done0])
	m.player().is_upyr = was_upyr
	Nav.show_menu()
	await _settle(tree)

	_finish(fails, ok, "саботаж", "упыри портят сделанное, все видят, сосед иногда замечает, игрок-упырь тоже может")


# =============================================================
# Ящик (Task 29): со второго дня днём на площади появляется ящик. Кто первым откроет,
# тому находка. Записка честная: один из двоих — упырь. Упырь-бот врёт о ней.
# =============================================================
static func box() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()
	var c := (load("res://config/balance_7.tres") as GameConfig).duplicate() as GameConfig

	# 1. Когда бывает и что внутри
	var day1 := 0
	var day2 := 0
	var loot: Dictionary[int, int] = {}
	var note_ok := true
	var supply_ok := true
	for i in range(400):
		var m := Match.new()
		m.start(c, 1500 + i)
		m.begin_day()
		if m.box_today:
			day1 += 1
		m.day = 2
		m.phase = Match.Phase.MORNING
		m.begin_day()
		if not m.box_today:
			continue
		day2 += 1
		var total := m.supply_total
		var ji := m.place_box()
		if ji < 0 or m.jobs[ji].kind != JobDef.Kind.BOX or m.supply_total != total or m.place_box() != ji:
			supply_ok = false
		var opener: Villager = m.alive_bots()[0]
		var before := m.supply_done
		var lamp_before := m.resource_count(JobDef.Kind.LAMP)
		var lamp_total_before := m.resource_kind_total(JobDef.Kind.LAMP)
		var res := m.open_box(opener)
		loot[int(res.loot)] = loot.get(int(res.loot), 0) + 1
		if not m.open_box(m.alive_bots()[1]).is_empty() or m.box_opened_by != opener.id:
			note_ok = false
		match int(res.loot):
			Match.Loot.NOTE:
				var a: Villager = res.a
				var b: Villager = res.b
				var recorded_note := m.door_note_for(opener)
				if a == opener or b == opener or a.is_upyr == b.is_upyr:
					note_ok = false
				if recorded_note.is_empty() or int(recorded_note.get("owner", -1)) != opener.id or int(recorded_note.get("day", 0)) != m.day or int(recorded_note.get("a", -1)) != a.id or int(recorded_note.get("b", -1)) != b.id:
					note_ok = false
				if not m.door_note_for(m.alive_bots()[1]).is_empty():
					note_ok = false
			Match.Loot.OIL:
				if m.supply_done != mini(m.supply_total, before + Match.BOX_OIL):
					supply_ok = false
				var oil_stock_added := m.resource_count(JobDef.Kind.LAMP) == lamp_before + Match.BOX_OIL
				var oil_capacity_added := m.resource_kind_total(JobDef.Kind.LAMP) == lamp_total_before + Match.BOX_OIL
				if not oil_stock_added or not oil_capacity_added:
					supply_ok = false
	print("ящик: в первый день %d, во второй %d из 400; находки %s" % [day1, day2, loot])
	ok += _expect(fails, day1 == 0, "ящик в первый день")
	ok += _expect(fails, absf(day2 / 400.0 - Match.BOX_P) < 0.08, "ящик во второй день %d из 400, ждём около 60%%" % day2)
	ok += _expect(fails, loot.size() == 3, "бывают не все находки: %s" % loot)
	ok += _expect(fails, note_ok, "записка не честная или ящик открыли дважды")
	ok += _expect(fails, supply_ok, "ящик меняет план запасов или масло не прибавило запасов фонаря")

	# 2. Что говорит бот: человек — правду, упырь — называет двух людей
	var mm := Match.new()
	var dm := Director.new()
	mm.start(c, 5)
	dm.attach(mm)
	mm.begin_day()
	var human: Villager = null
	var upyr: Villager = null
	for b: Villager in mm.alive_bots():
		if b.is_upyr and upyr == null:
			upyr = b
		if not b.is_upyr and human == null:
			human = b
	var hl := dm.after_box(human.id, {"loot": Match.Loot.NOTE, "a": upyr, "b": human})
	ok += _expect(fails, hl.size() == 1 and hl[0].text.contains(upyr.name), "человек не рассказал, что в записке")
	var lie_ok := true
	for k in range(30):
		var ul := dm.after_box(upyr.id, {"loot": Match.Loot.NOTE, "a": human, "b": upyr})
		for b: Villager in mm.villagers:
			if b.is_upyr and ul[0].text.contains("«%s " % b.name) or b.is_upyr and ul[0].text.contains(" %s»" % b.name):
				lie_ok = false
	ok += _expect(fails, lie_ok, "упырь честно пересказал записку")
	ok += _expect(fails, dm.after_box(0, {"loot": Match.Loot.NOTE, "a": human, "b": upyr}).is_empty(), "за игрока рассказали, что в записке")

	# 3. На поле: ящик появился, игрок успел первым и прочитал записку
	Save.set_difficulty("normal")
	var v := Nav.village
	Nav.start_match()
	await _settle(tree)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	Game._feed_gen += 1
	await _settle(tree)
	var m := Game.m
	var day := Nav.host.current as DayScreen
	m.box_today = true
	m.box_pos = v.def.box_spots[0]
	m.box_loot = Match.Loot.NOTE
	Game.tasks.clear()
	Sfx.played.clear()
	Game.box_at = Game.day_t + 0.05
	await tree.create_timer(0.3).timeout
	var bj := m.job_index(&"box")
	ok += _expect(fails, bj >= 0 and v.jobs_layer.icon_rect_global(bj).size.x >= 84.0, "ящик не появился на поле")
	var announced := false
	for l: ChatLine in m.chat:
		if l.text.contains("ящик"):
			announced = true
	ok += _expect(fails, announced and Sfx.played.has(&"knock"), "о ящике не сказано или не слышно")
	var runner := -1
	for t: Director.JobTask in Game.tasks:
		if t.job == bj:
			runner = t.vid
	ok += _expect(fails, runner > 0, "за ящиком не пошёл ни один бот")
	Nav.handle_intent(Intent.FIELD_TAP, {"pos": v.jobs_layer.icon_rect_global(bj).get_center()}, day)
	await _frames(tree, 3)
	ok += _expect(fails, Game.player_job == bj, "тап по ящику не поставил игрока его открывать")
	var guard := 0.0
	while Game.player_job >= 0 and guard < 6.0:
		await tree.create_timer(0.1).timeout
		guard += 0.1
	await _frames(tree, 2)
	var note_line := ""
	for l: ChatLine in m.chat:
		if l.text.begins_with("В ящике записка"):
			note_line = l.text
	ok += _expect(fails, m.box_opened_by == 0 and note_line.contains("видишь только ты") and m.box_notes.size() == 1 and not m.door_note_for(m.player()).is_empty(), "игрок открыл ящик, но не увидел или не сохранил записку")
	# бот добежал позже — ящик уже пуст, ничего не говорит
	var said := m.chat.size()
	for t: Director.JobTask in Game.tasks:
		if t.job == bj:
			t.arrived_at = Game.day_t - Director.WORK_SEC - 0.1
	await _frames(tree, 4)
	ok += _expect(fails, m.chat.size() == said, "бот рассказал про ящик, который уже открыли")
	Nav.show_menu()
	await _settle(tree)

	_finish(fails, ok, "ящик", "появляется со второго дня, первый открывший получает находку, записка честная")



# =============================================================
# Роли (Task 31): старожил, знахарь, староста.
# =============================================================
static func roles() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()
	var c := (load("res://config/balance_7.tres") as GameConfig).duplicate() as GameConfig

	# 1. Раздача: каждая роль ровно у одного человека, у упырей ролей нет, игроку тоже достаются
	var deal_ok := true
	var player_roles := 0
	for i in range(200):
		var m := Match.new()
		m.start(c, 50 + i)
		var count := {}
		for v: Villager in m.villagers:
			if v.role != Match.Role.NONE:
				count[v.role] = count.get(v.role, 0) + 1
				if v.is_upyr:
					deal_ok = false
		if count.size() != 3 or count.values().any(func(x: int) -> bool: return x != 1):
			deal_ok = false
		if m.player().role != Match.Role.NONE:
			player_roles += 1
	ok += _expect(fails, deal_ok, "роли розданы неверно: не по одной или достались упырю")
	ok += _expect(fails, player_roles > 40, "игроку почти не достаются роли (%d из 200)" % player_roles)

	# 2. Старожил: правда, один раз, только днём, только сам старожил
	var me := Match.new()
	me.start(c, 7)
	me.begin_day()
	var elder := me.role_holder(Match.Role.ELDER)
	var upyr: Villager = null
	var other: Villager = null
	for v: Villager in me.villagers:
		if v.is_upyr and upyr == null:
			upyr = v
		if not v.is_upyr and v != elder and other == null:
			other = v
	ok += _expect(fails, me.elder_check(other, upyr) == -1, "смотреть рисунки может не старожил")
	ok += _expect(fails, me.elder_check(elder, upyr) == 1 and elder.role_used, "старожил не узнал упыря")
	ok += _expect(fails, me.elder_check(elder, other) == -1, "старожил смотрит рисунки второй раз")

	# 3. Знахарь: взял травы — того, на кого напали рядом, выходил. Себя — нет.
	var c3 := c.duplicate() as GameConfig
	c3.capacity = 3
	var saved := 0
	var died_healed := 0
	var died_plain := 0
	for i in range(200):
		for heal: bool in [true, false]:
			var m := Match.new()
			m.start(c3, 3000 + i)
			m.begin_day()
			m.end_day()
			var h := m.role_holder(Match.Role.HEALER)
			var x: Villager = null
			var u: Villager = null
			for v: Villager in m.villagers:
				if v.is_upyr and u == null:
					u = v
				if not v.is_upyr and v != h and x == null:
					x = v
			var ch: Dictionary[int, int] = {}
			var arr: Dictionary[int, float] = {}
			for v: Villager in m.alive():
				ch[v.id] = 1
			for v: Villager in [h, x, u]:
				ch[v.id] = 0
			arr[h.id] = 0.0
			arr[x.id] = 1.0
			arr[u.id] = 2.0
			m.seat_night(ch, arr)
			for s: Match.Seat in m.seats:
				var ids: Array[int] = []
				for v: Villager in s.queue:
					ids.append(v.id)
				m.admit(s, ids)
			if heal:
				m.heal_tonight(h)
			var r := m.resolve_night()
			for e: NightReport.Entry in r.entries:
				if e.house != 0:
					continue
				if e.kind == NightReport.Kind.SAVED and e.who == x and e.cause == "upyr" and e.others[0] == h:
					saved += 1
				if e.kind == NightReport.Kind.KILLED_INSIDE and e.who == x:
					if heal:
						died_healed += 1
					else:
						died_plain += 1
	print("знахарь: выходил %d, погибли рядом с травами %d, без трав %d" % [saved, died_healed, died_plain])
	ok += _expect(fails, saved > 40 and died_healed == 0, "знахарь с травами не спасает соседа (спас %d, погибли %d)" % [saved, died_healed])
	ok += _expect(fails, died_plain > 40, "без трав сосед не погибает — проверка слепая")

	# 4. Староста: голос за двоих
	var hm := me.role_holder(Match.Role.HEADMAN)
	ok += _expect(fails, me.vote_weight(hm.id) == 2 and me.vote_weight(other.id if other != hm else upyr.id) == 1, "голос старосты не за двоих")

	# 5. Боты: настоящий старожил говорит правду, упырь называется старожилом и топит человека
	var real_ok := true
	var reals := 0
	var fakes := 0
	for i in range(300):
		var m := Match.new()
		var d := Director.new()
		m.start(c, 9000 + i)
		d.attach(m)
		m.begin_day()
		m.day = 2
		d.plan_day()
		for vid: int in m.claims:
			var who := m.get_villager(vid)
			if not m.claim_elder.has(vid):
				continue
			var text: String = m.claims[vid]
			if who.is_upyr:
				fakes += 1
			elif who.role == Match.Role.ELDER:
				reals += 1
				for t: Villager in m.villagers:
					if text.contains(": %s — " % t.name) and (text.ends_with("упырь") != t.is_upyr):
						real_ok = false
	print("старожилы: настоящих заявлений %d, ложных %d из 300 партий" % [reals, fakes])
	ok += _expect(fails, reals > 150 and real_ok, "старожил-бот молчит или врёт (%d)" % reals)
	ok += _expect(fails, fakes > 60, "упыри не называются старожилами (%d)" % fakes)

	# 6. Экран: роль в прологе, рисунки в шторке, травы ночью, староста на голосовании
	Save.set_difficulty("normal")
	Nav.start_match()
	await _settle(tree)
	var m := Game.m
	var you := m.player()
	you.is_upyr = false
	for v: Villager in m.villagers:
		if v.role == Match.Role.ELDER:
			v.role = Match.Role.NONE
	you.role = Match.Role.ELDER
	you.role_used = false
	Nav.show(PrologueScreen.new())
	await _settle(tree)
	ok += _expect(fails, _all_text(Nav.host.current).contains("Ты старожил"), "в прологе не сказано про роль")
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	await _settle(tree)
	var day := Nav.host.current as DayScreen
	var target: Villager = m.alive_bots()[0]
	day.person_actions(target)
	await _frames(tree, 3)
	var sh := _sheet(day)
	ok += _expect(fails, sh != null and _all_text(sh).contains("рисунки"), "в шторке жителя нет рисунков старожила")
	if sh != null:
		sh.close(3)
		await _frames(tree, 3)
	var seen := ""
	for l: ChatLine in m.chat:
		if l.text.begins_with("Рисунки старожила"):
			seen = l.text
	ok += _expect(fails, seen.contains(target.name) and seen.contains("упырь" if target.is_upyr else "человек") and you.role_used, "старожил не увидел правду: «%s»" % seen)
	day.person_actions(target)
	await _frames(tree, 3)
	sh = _sheet(day)
	ok += _expect(fails, sh != null and not _all_text(sh).contains("рисунки"), "рисунки можно смотреть второй раз")
	if sh != null:
		sh.close(-1)
		await _frames(tree, 2)
	# знахарь ночью
	you.role = Match.Role.HEALER
	you.role_used = false
	Save.mark_hint("night")
	Game.end_day()
	await _settle(tree)
	if m.phase == Match.Phase.VOTE:
		Game.vote(-1)
		await _settle(tree)
		Game.proceed()
		await _settle(tree)
	var ns := Nav.host.current as NightScreen
	ok += _expect(fails, ns != null and ns.heal_button != null, "у знахаря ночью нет кнопки трав")
	if ns != null and ns.heal_button != null:
		ns.heal_button.pressed.emit()
		await _frames(tree, 2)
		ok += _expect(fails, m.healer_on.get(0, false) and ns.heal_button.disabled, "травы не взяты")
	# староста на голосовании
	Nav.show_menu()
	await _settle(tree)
	Nav.start_match()
	await _settle(tree)
	m = Game.m
	for v: Villager in m.villagers:
		if v.role == Match.Role.HEADMAN:
			v.role = Match.Role.NONE
	m.player().is_upyr = false
	m.player().role = Match.Role.HEADMAN
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	await _settle(tree)
	m.day = 2
	Game.end_day()
	await _settle(tree)
	ok += _expect(fails, m.phase == Match.Phase.VOTE and _all_text(Nav.host.current).contains("голос считается за двоих"), "на голосовании не сказано, что голос старосты за двоих")
	if m.phase == Match.Phase.VOTE:
		var tgt: Villager = m.alive_bots()[0]
		var got := {}
		Game.vote_resolved.connect(func(t: Dictionary, _e: Villager) -> void: got.merge(t), CONNECT_ONE_SHOT)
		var voters := m.alive_bots().size()
		Game.vote(tgt.id)
		await _frames(tree, 2)
		var total := 0
		for k: Variant in got:
			total += int(got[k])
		# у ботов голос за одного, у игрока-старосты за двоих
		ok += _expect(fails, total == voters + 2, "голос старосты не за двоих: всего голосов %d при %d ботах" % [total, voters])
	Nav.show_menu()
	await _settle(tree)
	_finish(fails, ok, "роли", "старожил видит правду, знахарь спасает, староста голосует за двоих, боты пользуются ролями")


# =============================================================
# Экстренный сбор (Task 32): раз за партию ударить в колокол днём — сразу голосование.
# =============================================================
static func meeting() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()
	var c := (load("res://config/balance_7.tres") as GameConfig).duplicate() as GameConfig
	var tied_match := Match.new()
	tied_match.start(c.duplicate() as GameConfig, 9891)
	tied_match.phase = Match.Phase.VOTE
	var tied_a: Villager = tied_match.alive_bots()[0]
	var tied_b: Villager = tied_match.alive_bots()[1]
	var tie_ballots: Dictionary[int, int] = {}
	for i in range(4):
		tie_ballots[tied_match.alive_bots()[i].id] = tied_a.id if i < 2 else tied_b.id
	var tied_exile := tied_match.apply_vote({tied_a.id: 2, tied_b.id: 2}, tie_ballots)
	ok += _expect(fails, tied_exile == null, "равное слабое голосование изгнало жителя")
	var majority_match := Match.new()
	majority_match.start(c.duplicate() as GameConfig, 9892)
	majority_match.phase = Match.Phase.VOTE
	var majority_a: Villager = majority_match.alive_bots()[0]
	var majority_b: Villager = majority_match.alive_bots()[1]
	var majority_ballots: Dictionary[int, int] = {}
	for i in range(4):
		majority_ballots[majority_match.alive_bots()[i].id] = majority_a.id if i < 3 else majority_b.id
	var majority_exile := majority_match.apply_vote({majority_a.id: 3, majority_b.id: 1}, majority_ballots)
	ok += _expect(fails, majority_exile == majority_a, "строгое большинство не смогло изгнать жителя")

	# 1. Правила
	var m0 := Match.new()
	m0.start(c, 11)
	m0.begin_day()
	var b0: Villager = m0.alive_bots()[0]
	ok += _expect(fails, not m0.vote_open() and m0.call_meeting(b0) and m0.phase == Match.Phase.VOTE and m0.meeting_by == b0.id, "сбор в первый день не открыл голосование")
	var none: Dictionary[int, int] = {}
	m0.apply_vote(none)
	m0.after_vote()
	if m0.phase == Match.Phase.NIGHT:
		var d0 := Director.new()
		d0.attach(m0)
		_rules_seat(m0, d0)
		for s: Match.Seat in m0.seats:
			var ids: Array[int] = []
			m0.admit(s, ids)
		m0.resolve_night()
		m0.end_morning()
	ok += _expect(fails, m0.phase != Match.Phase.DAY or (m0.meeting_by == -1 and not m0.can_meeting(b0)), "второй сбор от того же жителя или сбор не сбросился за ночь")

	# 2. Боты бьют в колокол, когда кого-то сильно подозревают и голосования иначе не будет
	var called := 0
	var silent := 0
	for i in range(200):
		var m := Match.new()
		var d := Director.new()
		m.start(c, 400 + i)
		d.attach(m)
		m.begin_day()
		if d.meeting_caller() != null:
			silent += 1
		d.public_susp[m.alive_bots()[1].id] = Director.MEETING_SUSP + 0.5
		var who := d.meeting_caller()
		if who != null:
			called += 1
			if who == m.alive_bots()[1]:
				silent += 1000
	print("сбор ботов: при подозрении %d из 200, без подозрения %d" % [called, silent])
	ok += _expect(fails, silent == 0, "боты бьют в колокол без причины или зовёт сам подозреваемый")
	ok += _expect(fails, absf(called / 200.0 - Director.MEETING_P) < 0.1, "боты бьют в колокол в %d из 200 случаев" % called)

	# 3. Игрок: кнопка «Сбор!», подтверждение, голосование в первый день
	Save.set_difficulty("normal")
	Nav.start_match()
	await _settle(tree)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	Game._feed_gen += 1
	await _settle(tree)
	var m := Game.m
	var day := Nav.host.current as DayScreen
	var btn := _find_button(day, "Сбор")
	ok += _expect(fails, btn != null, "на экране дня нет кнопки «Сбор!»")
	if btn != null:
		btn.pressed.emit()
		await _frames(tree, 3)
		var sh := _sheet(day)
		ok += _expect(fails, sh != null, "сбор без подтверждения")
		if sh != null:
			sh.close(0)
			await _settle(tree)
	ok += _expect(fails, m.phase == Match.Phase.VOTE and m.day == 1 and _all_text(Nav.host.current).contains("Экстренный сбор"), "сбор игрока не открыл голосование в первый день")
	if m.phase == Match.Phase.VOTE:
		Game.vote(-1)
		await _settle(tree)
		Game.proceed()
		await _settle(tree)

	# 4. Бот бьёт в колокол прямо в игре
	Nav.start_match()
	await _settle(tree)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	Game._feed_gen += 1
	await _settle(tree)
	m = Game.m
	Game.director.public_susp[m.alive_bots()[0].id] = 5.0
	var caller: Villager = null
	for k in range(20):
		Game.meeting_check_at = Game.day_t
		await _frames(tree, 2)
		if m.phase == Match.Phase.VOTE:
			caller = m.get_villager(m.meeting_by)
			break
	ok += _expect(fails, caller != null and not caller.is_player, "бот не ударил в колокол, хотя подозрение сильное")
	var line_ok := false
	for l: ChatLine in m.chat:
		if l.text.contains("бьёт в колокол"):
			line_ok = true
	ok += _expect(fails, line_ok, "в журнале не сказано, кто ударил в колокол")
	Nav.show_menu()
	await _settle(tree)
	_finish(fails, ok, "экстренный сбор", "колокол днём: раз за партию, сразу голосование, боты бьют, когда есть кого подозревать")


# =============================================================
# Туннель (Task 33): ход между двумя убежищами. Не пустили — можно пролезть на другой конец.
# =============================================================
static func tunnel() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()
	var c := (load("res://config/balance_10.tres") as GameConfig).duplicate() as GameConfig

	# 1. Где туннель
	var pair_ok := true
	for i in range(100):
		var m := Match.new()
		m.start(c, 70 + i)
		var t := m.tunnel
		if t.x < 0 or t.x == t.y or t.y >= m.houses.size() or m.tunnel_to(t.x) != t.y or m.tunnel_to(t.y) != t.x:
			pair_ok = false
		for h in range(m.houses.size()):
			if h != t.x and h != t.y and m.tunnel_to(h) != -1:
				pair_ok = false
	ok += _expect(fails, pair_ok, "туннель не между двумя разными убежищами")

	# 2. Кого не пустили у дома с туннелем — лезут; упыри охотнее; место на том конце соблюдается
	var hum_try := 0
	var hum_go := 0
	var up_try := 0
	var up_go := 0
	var cap_ok := true
	var report_ok := true
	for i in range(500):
		var m := Match.new()
		m.start(c, 5000 + i)
		m.begin_day()
		m.end_day()
		m.tunnel = Vector2i(0, 1)
		var ch: Dictionary[int, int] = {}
		for v: Villager in m.alive():
			ch[v.id] = 2
		var al := m.alive()
		ch[al[1].id] = 0
		ch[al[2].id] = 0      # к дому 0 двое: хозяин и тот, кого не пустят
		ch[al[3].id] = 1      # в доме 1 один — места есть
		m.seat_night(ch)
		for s: Match.Seat in m.seats:
			var ids: Array[int] = []
			if s.house == 2:
				for v: Villager in s.queue:
					ids.append(v.id)
			m.admit(s, ids)
		var out_v: Villager = null
		for s: Match.Seat in m.seats:
			if s.house == 0 and not s.queue.is_empty():
				out_v = s.queue[0]
		m.tunnel_pass(false)
		var went := m.tunnel_log.size() == 1
		if out_v.is_upyr:
			up_try += 1
			up_go += 1 if went else 0
		else:
			hum_try += 1
			hum_go += 1 if went else 0
		for s: Match.Seat in m.seats:
			if s.inside().size() > m.config.capacity:
				cap_ok = false
			if went and s.house == 0 and s.queue.has(out_v):
				cap_ok = false
		var r := m.resolve_night()
		var n := 0
		for e: NightReport.Entry in r.entries:
			if e.kind == NightReport.Kind.TUNNEL and e.who == out_v and e.house == 1 and e.said_house == 0:
				n += 1
		if n != (1 if went else 0):
			report_ok = false
	print("туннель: люди %d из %d, упыри %d из %d" % [hum_go, hum_try, up_go, up_try])
	ok += _expect(fails, absf(float(hum_go) / maxf(1, hum_try) - Match.TUNNEL_HUMAN) < 0.1 and absf(float(up_go) / maxf(1, up_try) - Match.TUNNEL_UPYR) < 0.12, "в туннель лезут не так: люди %d/%d, упыри %d/%d" % [hum_go, hum_try, up_go, up_try])
	ok += _expect(fails, cap_ok, "туннель переполнил дом или пролезший остался в очереди")
	# на том конце мест нет — никто не лезет
	var crowded := 0
	for i in range(100):
		var m := Match.new()
		m.start(c, 8000 + i)
		m.begin_day()
		m.end_day()
		m.tunnel = Vector2i(0, 1)
		var ch: Dictionary[int, int] = {}
		for v: Villager in m.alive():
			ch[v.id] = 2
		var al := m.alive()
		ch[al[1].id] = 0
		ch[al[2].id] = 0
		ch[al[3].id] = 1
		ch[al[4].id] = 1      # в доме 1 хозяин и гость — дом полон
		m.seat_night(ch)
		for s: Match.Seat in m.seats:
			var ids: Array[int] = []
			if s.house != 0:
				for v: Villager in s.queue:
					ids.append(v.id)
			m.admit(s, ids)
		m.tunnel_pass(true)
		crowded += m.tunnel_log.size()
	ok += _expect(fails, crowded == 0, "пролезли туннелем в полный дом (%d раз)" % crowded)
	ok += _expect(fails, report_ok, "утром не сказано, кто пролез туннелем")

	# 3. На поле и в списке ночью видно туннель
	Save.set_difficulty("normal")
	var v := Nav.village
	Nav.start_match()
	await _settle(tree)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	await _settle(tree)
	var m := Game.m
	m.tunnel = Vector2i(0, 1)
	Save.mark_hint("night")
	m.config.vote_from_day = 9
	Game.end_day()
	await _settle(tree)
	var vp := Nav.frame.get_viewport_rect().size
	var hp := v.to_global(v.hatch_pos(0))
	ok += _expect(fails, v.tunnel == m.tunnel and hp.x > 0 and hp.x < vp.x and hp.y > 0 and hp.y < vp.y, "люка туннеля не видно на поле")
	ok += _expect(fails, _all_text(Nav.host.current).contains("туннель в «%s»" % m.houses[1]), "в списке домов не сказано про туннель")

	# 4. Игрока не пустили — он лезет туннелем
	Game.choose_house(0)
	await _settle(tree)
	if m.phase == Match.Phase.DOOR:
		var bots := m.alive_bots()
		var a := Match.Seat.new()
		a.house = 0
		a.host = bots[0]
		a.queue = [m.player()] as Array[Villager]
		var b := Match.Seat.new()
		b.house = 1
		b.host = bots[1]
		m.seats = [a, b] as Array[Match.Seat]
		var none: Array[int] = []
		m.admit(a, none)
		m.admit(b, none)
		m.player().night_house = 0
		var gs := DoorScreen.new()
		gs.role = Match.DoorRole.GUEST
		gs.seat = a
		Nav.show(gs)
		await _settle(tree)
		gs.show_guest_result(false)
		for k in range(40):
			if gs.result_shown:
				break
			await tree.process_frame
		var hole := _find_button(gs, "Лезть туннелем")
		ok += _expect(fails, hole != null, "после отказа нет кнопки «Лезть в туннель»")
		if hole != null:
			hole.pressed.emit()
			await _settle(tree)
			ok += _expect(fails, m.player().night_house == 1 and b.admitted.has(m.player()), "игрок не пролез туннелем")
			ok += _expect(fails, m.phase == Match.Phase.MORNING or m.phase == Match.Phase.OVER, "после туннеля ночь не прошла")
			if m.phase == Match.Phase.MORNING:
				await tree.create_timer(0.3).timeout
				await _settle(tree)
				ok += _expect(fails, _all_text(Nav.host.current).contains("туннелем"), "утром не сказано про туннель")
	else:
		fails.append("не дошли до двери (%s)" % Match.Phase.keys()[m.phase])
	Nav.show_menu()
	await _settle(tree)
	_finish(fails, ok, "туннель", "ход между домами: не пустили — лезешь, упыри охотнее, утром все знают")


# =============================================================
# Дневник (Task 34): всё о каждом жителе в одном месте.
# =============================================================
static func diary() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()
	var c := (load("res://config/balance_7.tres") as GameConfig).duplicate() as GameConfig
	ok += _expect(fails, JournalSheet.purpose_text().contains("реплики") and JournalSheet.purpose_text().contains("дневнике"),
		"журнал не объясняет, что хранит беседу партии и отсылает к дневнику за сводкой")
	ok += _expect(fails, DiarySheet.purpose_text().contains("История кампании") and DiarySheet.purpose_text().contains("тетради"),
		"дневник не объясняет назначение или отдельное место для сравнения улик")
	var old_lang := L.code
	for code: String in L.LANGS:
		L.code = code
		ok += _expect(fails, not JournalSheet.purpose_text().is_empty(), "для журнала нет пояснения на языке %s" % code)
		ok += _expect(fails, not DiarySheet.purpose_text().is_empty(), "для дневника нет пояснения на языке %s" % code)
	L.code = old_lang

	# 1. Строки дневника по правилам: где ночевал, что говорил, кто погиб, улики, заявления
	var m0 := Match.new()
	var d0 := Director.new()
	m0.start(c, 21)
	d0.attach(m0)
	var token_test := Match.new()
	token_test.start(c, 22)
	var token_ok := token_test.earn_question_token() and token_test.earn_question_token() and token_test.earn_question_token()
	token_ok = token_ok and not token_test.earn_question_token() and token_test.question_tokens == Match.QUESTION_TOKEN_MAX
	token_ok = token_ok and token_test.spend_question_token() and not token_test.spend_question_token() and token_test.question_tokens == 2
	token_test.day += 1
	token_ok = token_ok and token_test.spend_question_token() and token_test.question_tokens == 1
	ok += _expect(fails, token_ok, "жетоны не ограничены тремя или тратятся чаще одного раза за ночь")
	var grief_match := Match.new()
	var grief_dir := Director.new()
	grief_match.start(c, 23)
	grief_dir.attach(grief_match)
	var mourner: Villager = grief_match.alive_bots()[0]
	var lost: Villager = grief_match.alive_bots()[1]
	mourner.grief_for = lost.id
	mourner.grief_days = 2
	var trust_before := grief_match.feelings.get_f(mourner.id, Feelings.F.TRUST)
	var bond_before: float = grief_dir.brains[mourner.id].private_delta.get(0, 0.0)
	var comfort_lines := grief_dir.comfort_mourner(mourner.id, 0)
	var comfort_event := grief_match.world.last(WorldLog.Kind.CHOICE, grief_match.player().id, mourner.id)
	ok += _expect(fails, comfort_lines.size() == 2 and mourner.grief_comforted and comfort_event != null,
		"поддержка скорбящего не создаёт диалог, блокировку повтора или запись выбора")
	ok += _expect(fails, grief_match.feelings.get_f(mourner.id, Feelings.F.TRUST) > trust_before
		and float(grief_dir.brains[mourner.id].private_delta.get(0, 0.0)) < bond_before
		and grief_dir.comfort_mourner(mourner.id, 1).is_empty(),
		"разговор не меняет доверие или повторно поддерживает ту же утрату")
	m0.begin_day()
	var bots := m0.alive_bots()
	var liar: Villager = bots[0]
	liar.announced_house = 1
	m0.end_day()
	var ch: Dictionary[int, int] = {}
	for v: Villager in m0.alive():
		ch[v.id] = 0
	m0.seat_night(ch)
	for s: Match.Seat in m0.seats:
		var none: Array[int] = []
		m0.admit(s, none)
	var r := m0.resolve_night()
	d0.read_report(r)
	m0.chapter_id = "a1c1"
	var chapter_story := DiarySheet.story_lines(m0)
	ok += _expect(fails, chapter_story.has(L.t("camp.a1c1.title")) and not chapter_story.has(L.t("camp.a1c2.title")),
		"дневник: начало главы отсутствует или следующая глава раскрыта")
	ok += _expect(fails, SocialContent.question_answers("night") != SocialContent.question_answers("trust")
		and SocialContent.question_answers("family").size() == 3 and SocialContent.question_answers("escape").size() == 3,
		"диалог: быстрые ответы не зависят от темы")
	var signature_before := DiarySheet.signature(m0, d0)
	liar.story_step = 1
	ok += _expect(fails, DiarySheet.signature(m0, d0) != signature_before, "дневник: новая история не меняет отметку")
	var f := "\n".join(DiarySheet.facts(m0, d0, liar))
	var where := "улица" if liar.night_house < 0 else m0.house_name(liar.night_house)
	ok += _expect(fails, f.contains("Ночи: 1 — %s" % where), "в дневнике нет, где житель ночевал: «%s»" % f)
	var return_entry := NightReport.Entry.new()
	return_entry.kind = NightReport.Kind.SURVIVED_STREET
	return_entry.who = liar
	var morning_probe := MorningScreen.new()
	morning_probe.m = m0
	var return_text := morning_probe._text(return_entry)
	ok += _expect(fails, return_text.contains("Ночь снаружи опасна") and return_text.contains("не доказательство роли"),
		"утро не объясняет, почему вернувшийся с улицы житель требует внимания без раскрытия его роли")
	var day_record: Dictionary = m0.history[0]
	var night_locations: Dictionary = day_record.where
	var death_ids: Array = day_record.dead
	night_locations[liar.id] = -1
	if death_ids.has(liar.id):
		death_ids.erase(liar.id)
	day_record.where = night_locations
	day_record.dead = death_ids
	m0.history[0] = day_record
	f = "\n".join(DiarySheet.facts(m0, d0, liar))
	ok += _expect(fails, f.contains("Вернулся утром") and f.contains("не доказательство его роли"),
		"дневник не фиксирует возвращение с улицы как улику без раскрытия роли")
	ok += _expect(fails, f.contains("говорил") and f.contains(m0.house_name(1)), "в дневнике не видно, что житель говорил одно, а ночевал в другом: «%s»" % f)
	var dead_ok := true
	for e: NightReport.Entry in r.deaths():
		if not e.who.is_player and not "\n".join(DiarySheet.facts(m0, d0, e.who)).contains("в ночь 1"):
			dead_ok = false
	ok += _expect(fails, dead_ok, "в дневнике не сказано, кто погиб и когда")
	var ev_ok := true
	for v: Villager in bots:
		var et := d0.evidence_text(v)
		if not et.is_empty() and not "\n".join(DiarySheet.facts(m0, d0, v)).contains(et):
			ev_ok = false
	ok += _expect(fails, ev_ok, "улики не попали в дневник")
	m0.claim(bots[1], bots[0], "назвал себя старожилом: Рита — упырь", true)
	m0.player_seen[bots[2].id] = 1
	ok += _expect(fails, "\n".join(DiarySheet.facts(m0, d0, bots[1])).contains("Назвал себя старожилом"), "заявление не попало в дневник")
	var rita := m0.get_villager(bots[3].id)
	m0.claim(bots[1], rita, "назвал себя старожилом: %s — упырь" % rita.name, true)
	ok += _expect(fails, "\n".join(DiarySheet.facts(m0, d0, rita)).contains("%s назвал себя старожилом" % bots[1].name), "в карточке обвинённого не видно, кто его назвал")
	ok += _expect(fails, "\n".join(DiarySheet.facts(m0, d0, bots[2])).contains("Твои рисунки: упырь"), "твои рисунки не попали в дневник")

	# знание жителей и обещания (TASK-003, TASK-004)
	ok += PlanTests.knowledge_and_promises(fails)
	ok += PlanTests.behaviour(fails)
	ok += PlanTests.group_four(fails)
	ok += PlanTests.group_five(fails)
	ok += PlanTests.group_six(fails)
	ok += PlanTests.group_seven(fails)

	# 2. Экран: кнопка «Дневник», карточка на каждого, всё в кадре, закрывается
	Save.set_difficulty("normal")
	Nav.start_match()
	await _settle(tree)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	await _settle(tree)
	var m := Game.m
	var day := Nav.host.current as DayScreen
	var btn := _find_button(day, "Дневник")
	day._refresh_diary_badge()
	ok += _expect(fails, btn != null and btn.text.ends_with("•"), "дневник: новые сведения не отмечены")
	ok += _expect(fails, btn != null, "на экране дня нет кнопки «Дневник»")
	if btn != null:
		btn.pressed.emit()
		await _frames(tree, 4)
		var ds: DiarySheet = null
		for ch2: Node in day.get_children():
			if ch2 is DiarySheet:
				ds = ch2
		ok += _expect(fails, ds != null and ds.cards.size() == m.villagers.size() - 1, "в дневнике не все жители")
		if ds != null:
			ok += _expect(fails, Game.held_by(ds._hold_key), "дневник: открытие не остановило время")
			await _frames(tree, 2)
			var diary_bar := ds._scroll.get_v_scroll_bar()
			var needs_scroll := diary_bar.max_value > diary_bar.page + 1.0
			if needs_scroll:
				ok += _expect(fails, btn.text.ends_with("•"),
					"дневник: отметка исчезла до чтения нижних записей")
			ds._scroll.scroll_vertical = maxi(0, roundi(diary_bar.max_value - diary_bar.page))
			await _frames(tree, 3)
			ok += _expect(fails, not btn.text.ends_with("•"), "дневник: отметка не исчезла после прокрутки до конца")
			var seen_signature := DiarySheet.signature(m, Game.director)
			Save.load_all()
			Game.diary_seen_signature = Save.diary_seen_signature
			day._refresh_diary_badge()
			ok += _expect(fails, Save.diary_seen_signature == seen_signature and not btn.text.ends_with("•"),
				"дневник: отметка прочтения не сохранилась после повторной загрузки")
			var vp := Nav.frame.get_viewport_rect().size
			var inside := true
			for card: Control in ds.cards.values():
				var cr := card.get_global_rect()
				if cr.position.x < -1.0 or cr.end.x > vp.x + 1.0:
					inside = false
			ok += _expect(fails, inside, "карточки дневника вылезают за экран")
			var diary_hold := ds._hold_key
			ds.close()
			await _frames(tree, 2)
			ok += _expect(fails, not Game.held_by(diary_hold), "дневник: время осталось на паузе")
			var resident: Villager = m.alive_bots()[0]
			var old_step := resident.story_step
			resident.story_step = 1
			day._refresh_diary_badge()
			var new_signature := DiarySheet.signature(m, Game.director)
			ok += _expect(fails, new_signature != Save.diary_seen_signature and btn.text.ends_with("•"),
				"дневник: новая история не отмечена")
			Save.load_all()
			Game.diary_seen_signature = Save.diary_seen_signature
			day._refresh_diary_badge()
			ok += _expect(fails, btn.text.ends_with("•"),
				"дневник: непрочитанная запись потерялась после повторной загрузки")
			var reread := day.open_diary()
			await _frames(tree, 4)
			var reread_bar := reread._scroll.get_v_scroll_bar()
			reread._scroll.scroll_vertical = maxi(0, roundi(reread_bar.max_value - reread_bar.page))
			await _frames(tree, 3)
			ok += _expect(fails, Save.diary_seen_signature == new_signature and not btn.text.ends_with("•"),
				"дневник: новая запись не отмечается прочитанной после просмотра")
			reread.close()
			await _frames(tree, 2)
			resident.story_step = old_step
	# обещание из карточки жителя (TASK-004): пункт в шторке, фраза игрока, ответ жителя
	var pt: Villager = m.alive_bots()[0]
	day.person_actions(pt)
	await _frames(tree, 3)
	var psh := _sheet(day)
	ok += _expect(fails, psh != null and _all_text(psh).contains(L.t("day.p_promise")), "в шторке жителя нет обещания")
	if psh != null:
		psh.close(-1)
		await _frames(tree, 2)
	day.promise_actions(pt)
	await _frames(tree, 3)
	psh = _sheet(day)
	ok += _expect(fails, psh != null and _all_text(psh).contains(L.t("day.promise_open", {"who": pt})), "нет выбора, что пообещать")
	if psh != null:
		psh.close(0)
		await _frames(tree, 3)
	ok += _expect(fails, not m.promises_today(0, pt.id).is_empty(), "обещание из шторки не записалось")
	Nav.show_menu()
	await _settle(tree)
	_finish(fails, ok, "дневник", "где ночевал, что говорил, улики, заявления и твои рисунки — в одном месте")


static func resource_art() -> void:
	var fails: PackedStringArray = []
	var ok := 0
	var atlas := PhotoArt.resource_atlas()
	var stations := PhotoArt.resource_station_atlas()
	ok += _expect(fails, atlas != null, "не загрузился атлас предметов ресурсов")
	ok += _expect(fails, stations != null, "не загрузился атлас мест сбора ресурсов")
	if atlas != null:
		ok += _expect(fails, Vector2i(atlas.get_size()) == Vector2i(1536, 1024), "размер атласа предметов изменился: %s" % atlas.get_size())
		var image := atlas.get_image()
		for kind: String in ["water", "wood", "lamp", "fish", "talisman"]:
			var rect := PhotoArt.resource_rect_for(kind)
			ok += _expect(fails, rect.size == PhotoArt.RESOURCE_CELL_SIZE and rect.end.x <= atlas.get_width() and rect.end.y <= atlas.get_height(),
				"ячейка предмета %s выходит за границы атласа" % kind)
			var center := Vector2i(rect.get_center())
			ok += _expect(fails, image.get_pixelv(center).a > 0.5, "в центре ячейки %s нет изображения" % kind)
		ok += _expect(fails, image.get_pixel(0, 0).a < 0.01 and image.get_pixel(1535, 1023).a < 0.01,
			"у атласа непрозрачный фон")
	ok += _expect(fails, PhotoArt.RESOURCE_STATION_CELLS.has("box"), "для находок не назначена станция ящика с реальными припасами")
	ok += _expect(fails, not PhotoArt.RESOURCE_CELLS.has("box"), "значок ящика продолжает показывать несуществующий ключ")
	if stations != null:
		ok += _expect(fails, Vector2i(stations.get_size()) == Vector2i(1536, 1024), "размер атласа мест сбора изменился: %s" % stations.get_size())
		var station_image := stations.get_image()
		for kind: String in ["water", "wood", "lamp", "fish", "talisman", "box"]:
			var rect := PhotoArt.resource_station_rect_for(kind)
			ok += _expect(fails, rect.size == PhotoArt.RESOURCE_CELL_SIZE and rect.end.x <= stations.get_width() and rect.end.y <= stations.get_height(),
				"ячейка места сбора %s выходит за границы атласа" % kind)
			ok += _expect(fails, station_image.get_pixelv(Vector2i(rect.get_center())).a > 0.5, "в центре места сбора %s нет изображения" % kind)
		ok += _expect(fails, station_image.get_pixel(0, 0).a < 0.01 and station_image.get_pixel(1535, 1023).a < 0.01,
			"у атласа мест сбора непрозрачный фон")
	print("=== предметы и места сбора ресурсов: %d проверок ===" % (ok + fails.size()))
	if fails.is_empty():
		print("ИТОГ: OK — предметы и шесть мест сбора в прозрачных атласах")
		Nav.show_menu()
		await _settle(Nav.get_tree())
		Nav.get_tree().quit(0)
	else:
		for f: String in fails:
			print("  ✗ " + f)
		Nav.get_tree().quit(1)



# =============================================================
# Разбор партии (Task 38): почему ты погиб, что решило партию, лента по ночам.
# =============================================================
static func chapter_one() -> void:
	var tree := Nav.get_tree()
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()
	var fails: PackedStringArray = []
	var ok := PlanTests.campaign_memory(fails)
	ok += await PlanTests.chapter_one(tree, fails)
	_finish(fails, ok, "глава «Стук»", "выборы, память и первое утро")


static func recap() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()
	# память кампании и откровения (TASK-002, TASK-005)
	ok += PlanTests.campaign_memory(fails)
	ok += PlanTests.revelations(fails)
	ok += PlanTests.feelings_and_bonds(fails)
	ok += await PlanTests.chapter_one(tree, fails)
	var c := (load("res://config/balance_7.tres") as GameConfig).duplicate() as GameConfig

	# 1. Причина гибели игрока — по-настоящему из партий, каждого вида
	var kinds: Dictionary = {}
	var why_ok := true
	var bad := ""
	for g in range(600):
		var m := Match.new()
		var d := Director.new()
		m.start(c, 20000 + g)
		d.attach(m)
		m.begin_day()
		while m.phase != Match.Phase.OVER and m.player().alive:
			match m.phase:
				Match.Phase.DAY:
					d.plan_day()
					d.run_jobs_instant(d.plan_jobs(90))
					m.end_day()
				Match.Phase.VOTE:
					var none: Dictionary[int, int] = {}
					m.apply_vote(none)
					m.after_vote()
				Match.Phase.NIGHT:
					_rules_seat(m, d)
				Match.Phase.DOOR:
					for s: Match.Seat in m.seats:
						var ids: Array[int] = []
						if s.host.is_player:
							for v: Villager in s.knockers():
								ids.append(v.id)
						else:
							ids = d.host_decide(s, "beg")
						m.admit(s, ids)
					m.tunnel_pass(false)
					d.after_door(m.seats)
					d.read_report(m.resolve_night())
				Match.Phase.MORNING:
					m.end_morning()
		var e := m.player_death
		if e == null:
			continue
		kinds[e.kind] = kinds.get(e.kind, 0) + 1
		var t := "\n".join(Recap.death_lines(m, e, m.report))
		var good := true
		match e.kind:
			NightReport.Kind.KILLED_INSIDE:
				good = e.killer != null and e.killer.is_upyr and t.contains(e.killer.name) and t.contains("упыр")
			NightReport.Kind.KILLED_STREET:
				good = t.contains(m.house_name(e.house)) and t.contains("%")
			NightReport.Kind.KILLED_ALONE:
				good = t.contains("один")
			NightReport.Kind.KILLED_CREATURE:
				good = t.contains("Оберег") and t.contains("подправить")
			NightReport.Kind.KILLED_MIMIC:
				good = t.contains("Подражатель") and t.contains(_ru_case("gen", e.voice.name))
		if not good:
			why_ok = false
			bad = "%s: «%s»" % [NightReport.Kind.keys()[e.kind], t]
		if not Recap.verdict(m, d).begins_with("Ты погиб в ночь"):
			why_ok = false
			bad = "итог: «%s»" % Recap.verdict(m, d)
	print("гибель игрока по видам: %s" % kinds)
	ok += _expect(fails, kinds.size() >= 4, "в разборе встретились не все виды гибели: %s" % kinds)
	ok += _expect(fails, why_ok, "причина гибели объяснена неверно — %s" % bad)

	# 2. Что решило партию: впустил упыря, изгнал упыря, изгнал человека, изгнан сам, чистая партия
	var m2 := Match.new()
	m2.start(c, 33)
	var up: Villager = null
	var hu: Villager = null
	for v: Villager in m2.alive_bots():
		if v.is_upyr and up == null:
			up = v
		if not v.is_upyr and hu == null:
			hu = v
	m2.player().is_upyr = false
	ok += _expect(fails, Recap.verdict(m2, null).contains("ни разу не открыл"), "чистая партия без итога")
	up.exiled = true
	up.alive = false
	up.exiled_day = 2
	m2.player_votes.append({"day": 2, "who": up})
	ok += _expect(fails, Recap.verdict(m2, null).contains("помог изгнать упыря") and Recap.verdict(m2, null).contains(up.name), "не засчитан голос против упыря")
	m2.player_votes.clear()
	hu.exiled = true
	hu.alive = false
	hu.exiled_day = 2
	m2.player_votes.append({"day": 2, "who": hu})
	ok += _expect(fails, Recap.verdict(m2, null).contains("человеком") and Recap.verdict(m2, null).contains(_ru_case("gen", hu.name)), "не сказано, что изгнали человека")
	m2.player_admits.append({"day": 1, "who": up, "mimic": false})
	ok += _expect(fails, Recap.verdict(m2, null).contains("впустил") and Recap.verdict(m2, null).contains(_ru_case("acc", up.name)), "не сказано, что ты впустил упыря: «%s»" % Recap.verdict(m2, null))
	m2.player().exiled = true
	m2.player().alive = false
	m2.player().exiled_day = 3
	m2.vote_log.append({"day": 3, "votes": {hu.id: 0, up.id: 0}, "exiled": m2.player()})
	var ev := Recap.verdict(m2, null)
	ok += _expect(fails, ev.contains("изгнали в день 3") and ev.contains(up.name), "не сказано, кто голосовал против тебя: «%s»" % ev)

	# решения игрока записываются по ходу партии: кого впустил, за кого голосовал
	var m4 := _rules_to_night(77, 1, Match.Event.NONE)
	var ch4: Dictionary[int, int] = {}
	var arr4: Dictionary[int, float] = {}
	for v: Villager in m4.alive():
		ch4[v.id] = 0
		arr4[v.id] = 5.0
	arr4[0] = 0.0
	m4.seat_night(ch4, arr4)
	var guest: Villager = m4.seats[0].queue[0]
	var g_ids: Array[int] = [guest.id]
	m4.admit(m4.seats[0], g_ids)
	ok += _expect(fails, m4.player_admits.size() == 1 and m4.player_admits[0].who == guest, "не записано, кого впустил игрок")
	var mb := Match.new()
	mb.start(c, 78)
	mb.player().is_upyr = false
	var bonded: Villager = null
	var relative: Villager = null
	for v: Villager in mb.alive_bots():
		if not v.is_upyr and bonded == null:
			bonded = v
		elif not v.is_upyr and bonded != null:
			relative = v
			break
	if bonded != null and relative != null:
		bonded.partner_id = relative.id
		relative.partner_id = bonded.id
		mb.player_admits.append({"day": 1, "who": bonded, "mimic": false})
	var bond_lines := Progress.xp_lines(mb, {})
	var bond_pair := Progress.saved_bond_pair(mb)
	ok += _expect(fails, bond_pair.size() == 2 and bond_pair[0] == bonded and bond_pair[1] == relative,
		"не найдена пара, которую игрок впустил и сохранил")
	ok += _expect(fails, Progress.earned(mb, {}).has("saved_bond") and bond_lines.any(func(line: Array) -> bool: return String(line[0]) == "xp.bond"),
		"за спасённого близкого нет записи в книге или бонусного опыта")
	if bonded != null and relative != null:
		bonded.alive = false
		ok += _expect(fails, Progress.saved_bond_pair(mb).is_empty(), "награда выдана, хотя впущенный близкий погиб")

	# 3. Лента: разделы по ночам и дням, строки без приставки
	var m3 := Match.new()
	m3.start(c, 5)
	m3.chron.assign([{"title": "Ночь 1", "text": "в «Сарае» ночевали Рита и Нина — все целы."}, {"title": "", "text": "оберег у «Сарая» треснул."},
		{"title": "День 2", "text": "посёлок изгнал Тимура."}, {"title": "Ночь 2", "text": "туман."}])
	var tl := Recap.timeline(m3)
	ok += _expect(fails, tl.size() == 3 and tl[0].title == "Ночь 1" and (tl[0].lines as PackedStringArray).size() == 2 and tl[1].title == "День 2"
		and String((tl[0].lines as PackedStringArray)[0]).begins_with("В «Сарае»"), "лента партии разбита неверно: %s" % [tl])

	# 4. Экраны: утро с «почему ты погиб», финал с итогом, ролями и лентой
	Save.set_difficulty("normal")
	Nav.start_match()
	await _settle(tree)
	var m := Game.m
	var r := NightReport.new()
	r.p_out = 0.9
	var e2 := r.add(NightReport.Kind.KILLED_STREET, m.player(), 0)
	e2.host = m.alive_bots()[0]
	m.player().alive = false
	m.report = r
	m.player_death = e2
	Nav.show(MorningScreen.new())
	await _settle(tree)
	var mt := _all_text(Nav.host.current)
	ok += _expect(fails, mt.contains("Почему ты погиб") and mt.contains(m.alive_bots()[0].name) and not mt.contains("90%"), "с утра нет краткой причины гибели")
	var more := Nav.host.current.find_child("NightDetailsToggle", true, false) as Button
	more.button_pressed = true
	await tree.process_frame
	ok += _expect(fails, _all_text(Nav.host.current).contains("90%"), "в открытой сводке нет вероятности гибели")
	m.winner = Match.Team.UPYRI
	m.chron.append({"title": "Ночь 1", "text": "проверка ленты."})
	Nav.show(EndScreen.new())
	await _settle(tree)
	var et := _all_text(Nav.host.current)
	var role_holder := m.role_holder(Match.Role.ELDER)
	ok += _expect(fails, et.contains("Что решило партию") and et.contains("Ты погиб в ночь"), "на финале нет итога партии")
	var summary_screen := Nav.host.current as EndScreen
	summary_screen._show_page(summary_screen._pages.size() - 1)
	await _frames(tree, 2)
	et = _all_text(summary_screen)
	ok += _expect(fails, role_holder == null or et.contains("%s — человек, старожил" % role_holder.name), "на финале не видно ролей")
	ok += _expect(fails, et.contains("Ночь 1") and et.contains("Проверка ленты."), "на финале нет ленты по ночам")
	# 5. Голоса жителей (51): у каждого свой характер, банк большой, реплики не повторяются
	ok += _expect(fails, Voices.total() >= 200, "в банке голосов мало строк: %d" % Voices.total())
	var personas_ok := true
	for v: Villager in m.alive_bots():
		if v.persona < 0 or v.persona >= Voices.Persona.size():
			personas_ok = false
	ok += _expect(fails, personas_ok, "жителям не назначены характеры")
	# разнообразие проверяем на фиксированной выборке: в партии из 4–5 живых случайно выпадают два одинаковых характера
	var prng := RandomNumberGenerator.new()
	prng.seed = 51
	var drawn: Dictionary = {}
	for _k in range(60):
		drawn[Voices.random_persona(prng)] = true
	ok += _expect(fails, drawn.size() >= 5, "выдача характеров однообразна: %s" % [drawn.keys()])
	var dv := Director.new()
	dv.attach(m)
	var heard: Dictionary = {}
	var repeats := 0
	var talker: Villager = m.alive_bots()[0]
	var bank_size := Phrases.b("FILLER").size() + Voices.lines(talker.persona, "FILLER").size()
	for _i in range(mini(bank_size, 40)):
		var t := dv._say(talker, "FILLER").text
		if heard.has(t):
			repeats += 1
		heard[t] = true
	ok += _expect(fails, repeats == 0, "житель повторил реплику %d раз, пока банк не исчерпан" % repeats)
	var own_heard := false
	var own_pool := Voices.lines(talker.persona, "FILLER")
	for t: String in heard:
		for o: String in own_pool:
			if L.fill(o, {"me": talker, "player_name": m.player().name}) == t:
				own_heard = true
	ok += _expect(fails, own_heard, "житель ни разу не сказал своим голосом")

	# 6. Горе и месть (53): погибла жена на улице — муж в трауре, винит хозяина двери, не работает
	var mg := Match.new()
	mg.start(c, 77)
	var widow: Villager = null
	var lost_one: Villager = null
	for v: Villager in mg.alive_bots():
		var pv := mg.get_villager(v.partner_id) if v.partner_id >= 0 else null
		if pv != null and not pv.is_player and not v.is_upyr and widow == null:
			widow = v
			lost_one = pv
	var grief_ok := widow != null
	var revenge_ok := false
	var sad_ok := false
	var idle_ok := false
	var blamed: Villager = null
	if widow != null:
		for v: Villager in mg.alive_bots():
			if v != widow and v != lost_one and blamed == null:
				blamed = v
		var rg := NightReport.new()
		var eg := rg.add(NightReport.Kind.KILLED_STREET, lost_one, 0)
		eg.host = blamed
		# вдова стояла у той же двери и видела отказ сам(а): винить может (TASK-003)
		mg.world.add(WorldLog.Kind.REFUSE, mg.day, blamed.id, lost_one.id, 0, [blamed.id, lost_one.id, widow.id])
		lost_one.alive = false
		mg._apply_grief(rg)
		mg.report = rg
		grief_ok = widow.grief_for == lost_one.id and widow.grief_days == Match.GRIEF_DAYS \
			and widow.blame_id == blamed.id and not lost_one.last_words.is_empty()
		var dg := Director.new()
		dg.attach(mg)
		for line: ChatLine in dg.grief_lines():
			if line.speaker == widow and line.emotion == "sad" and line.text.contains(lost_one.name.left(maxi(3, lost_one.name.length() - 1))):
				sad_ok = true
			if line.speaker == widow and line.about == blamed:
				revenge_ok = true
		mg.begin_day()
		var workers := 0
		idle_ok = widow.grief_days > 0
		for jt: Director.JobTask in dg.plan_jobs(90):
			workers += 1
			if jt.vid == widow.id:
				idle_ok = false
		idle_ok = idle_ok and workers > 0
	ok += _expect(fails, grief_ok, "после гибели жены муж не в трауре или не винит хозяина двери")
	ok += _expect(fails, sad_ok, "в трауре житель не говорит о погибшей по имени")
	ok += _expect(fails, revenge_ok, "в трауре житель не обвиняет того, кто не открыл дверь")
	ok += _expect(fails, idle_ok, "в трауре житель всё равно идёт работать")

	# 7. Утро с потерей (54): карточка с портретом, последними словами и горем родных
	var victim: Villager = null
	for v: Villager in m.alive_bots():
		var pv := m.get_villager(v.partner_id) if v.partner_id >= 0 else null
		if pv != null and pv.alive and not pv.is_player:
			victim = v
	if victim == null:
		victim = m.alive_bots()[0]
	var rl := NightReport.new()
	var el := rl.add(NightReport.Kind.KILLED_STREET, victim, 0)
	el.host = m.alive_bots()[-1] if m.alive_bots()[-1] != victim else m.alive_bots()[0]
	victim.alive = false
	m.player().alive = true
	m.player_death = null
	m._apply_grief(rl)
	m.report = rl
	Nav.show(MorningScreen.new())
	await _settle(tree)
	var loss: Control = null
	for n: Node in Nav.host.current.find_children("Loss_*", "", true, false):
		loss = n as Control
	var toggle_loss := Nav.host.current.find_child("NightDetailsToggle", true, false) as Button
	toggle_loss.button_pressed = true
	await tree.process_frame
	var portrait := loss.find_child("Portrait", true, false) as TextureRect if loss != null else null
	var lt := _all_text(loss) if loss != null else ""
	ok += _expect(fails, loss != null and loss.get_meta("loss", -1) == victim.id, "утром гибель жителя показана строкой без сцены потери")
	ok += _expect(fails, portrait != null and portrait.texture != null, "в сцене потери нет портрета")
	ok += _expect(fails, lt.contains(victim.name) and loss != null and loss.find_child("LastWords", true, false) != null, "в сцене потери нет имени или последних слов")
	var kin_ok := true
	for kin: Villager in m.mourners(victim):
		if loss.find_child("Mourner_%d" % kin.id, true, false) == null:
			kin_ok = false
	ok += _expect(fails, kin_ok, "в сцене потери не видно, как горюют близкие")
	ok += _expect(fails, Nav.host.current is MorningScreen and not (Nav.host.current as MorningScreen).is_busy(),
		"подробности смерти задерживают доступ к кнопке продолжения")
	# 8. Дилеммы у двери (56): семь видов, цена выбора, итог в разборе
	var kinds_seen: Dictionary = {}
	var dl_ok := true
	for kind: String in ["couple", "refuser", "voted", "accuser", "grieving", "crowd", "oil"]:
		var md := Match.new()
		md.start(c, 900 + kinds_seen.size())
		md.day = 2
		md.phase = Match.Phase.DOOR
		var bots := md.alive_bots()
		var pair_a: Villager = null
		var pair_b: Villager = null
		for v: Villager in bots:
			if v.partner_id >= 0 and pair_a == null:
				pair_a = v
				pair_b = md.get_villager(v.partner_id)
		if pair_a == null or pair_b == null or bots.size() < 4:
			dl_ok = false
			print("дилемма: для проверки пары не хватило жителей")
			continue
		# Изолируем сценарии от случайных семейных связей и браков этой партии.
		# Для тестов нужны одна заданная пара и три нейтральных посетителя.
		for v: Villager in bots:
			v.family_id = -1
			if v != pair_a and v != pair_b:
				v.partner_id = -1
		var loners: Array[Villager] = []
		for v: Villager in bots:
			if v != pair_a and v != pair_b:
				loners.append(v)
		var st := Match.Seat.new()
		st.host = md.player()
		st.house = 0
		var x: Villager = loners[0]
		match kind:
			"couple":
				st.queue.assign([pair_a, pair_b, loners[0]])
				md.config.capacity = 3
			"refuser":
				md.refused_player.append({"day": 1, "by": x})
				st.queue.assign([x])
			"voted":
				md.player_votes.append({"day": 2, "who": x})
				st.queue.assign([x])
			"accuser":
				md.accused_player[x.id] = 2
				st.queue.assign([x])
			"grieving":
				x.grief_days = 1
				x.grief_for = loners[1].id
				st.queue.assign([x])
			"crowd":
				md.config.capacity = 2
				st.queue.assign([loners[0], loners[1], loners[2]])
			"oil":
				md.talisman[0] = 0
				st.queue.assign([x])
		var d := md.door_dilemma(st)
		for _try in range(80):
			if not d.is_empty() and String(d.kind) == kind:
				break
			d = md.door_dilemma(st)
		if d.is_empty() or String(d.kind) != kind:
			dl_ok = false
			print("дилемма: ждали %s, вышло %s" % [kind, d])
			continue
		kinds_seen[kind] = true
		var card := DoorScreen.dilemma_card(md, d)
		var ctext := _all_text_raw(card)
		card.free()
		if (kind != "crowd" and not ctext.contains(md.get_villager(int(d.who)).name.left(3))) or ctext.contains("{"):
			dl_ok = false
			print("карточка дилеммы %s: %s" % [kind, ctext])
		var ids: Array[int] = [int(d.who)]
		var tal_before := md.talisman[0]
		md.admit(st, ids)
		var rec: Dictionary = md.dilemmas[-1] if not md.dilemmas.is_empty() else {}
		if rec.is_empty() or not bool(rec.admitted):
			dl_ok = false
		if kind == "oil" and md.talisman[0] != tal_before + 1:
			dl_ok = false
			print("масло не укрепило оберег")
		if kind == "refuser":
			# долг платежом красен: теперь он хозяин, игрок стучит — откроет
			var dd := Director.new()
			dd.attach(md)
			var back := Match.Seat.new()
			back.host = x
			back.house = 1
			back.queue.assign([md.player()])
			md.phase = Match.Phase.DOOR
			if not dd.host_decide(back, "beg").has(md.player().id):
				dl_ok = false
				print("должник не открыл игроку")
		var rr := NightReport.new()
		rr.add(NightReport.Kind.KILLED_STREET, md.get_villager(int(d.who)), 1)
		md._dilemma_fate(rr)
		var lines := Recap.dilemma_lines(md)
		if lines.is_empty() or "".join(lines).contains("{"):
			dl_ok = false
			print("разбор дилеммы: %s" % [lines])
		# одна дилемма за ночь: вторая в ту же ночь не появляется
		if not md.door_dilemma(st).is_empty():
			dl_ok = false
			print("вторая дилемма в ту же ночь")
	ok += _expect(fails, dl_ok and kinds_seen.size() == 7, "дилеммы у двери: видов %d из 7" % kinds_seen.size())

	# 9. Изгнание (55): уходит в лес с последними словами; изгнали тебя — смотреть или закончить; ночью зов
	var npc: Villager = m.alive_bots()[0]
	m.phase = Match.Phase.VOTE
	var tally: Dictionary[int, int] = {npc.id: 3}
	var ex := m.apply_vote(tally)
	var vs := VoteScreen.new()
	Nav.show(vs)
	await _settle(tree)
	vs.show_result(tally, ex)
	await _settle(tree)
	var fate_card := vs.find_child("ExileFate", true, false)
	ok += _expect(fails, fate_card != null and fate_card.find_child("LastWords", true, false) != null
		and fate_card.find_child("Portrait", true, false) != null, "изгнанный уходит без сцены: нет портрета или последних слов")
	m.forest_call_day = m.day
	m.last_exiled = npc
	m.phase = Match.Phase.NIGHT
	Nav.show(NightScreen.new())
	await _settle(tree)
	var call := Nav.host.current.find_child("ForestCall", true, false)
	ok += _expect(fails, call != null and _all_text(call).contains(m.player().name), "ночью после изгнания из леса не зовут игрока по имени")
	m.phase = Match.Phase.VOTE
	npc.alive = true
	npc.exiled = false
	var ptally: Dictionary[int, int] = {m.player().id: 5}
	var against: Array[Villager] = m.alive_bots()
	var pex := m.apply_vote(ptally, {against[0].id: m.player().id, against[1].id: m.player().id})
	var vs2 := VoteScreen.new()
	Nav.show(vs2)
	await _settle(tree)
	vs2.show_result(ptally, pex)
	await _settle(tree)
	ok += _expect(fails, vs2.find_child("YouExiled", true, false) != null and (m.upyri_alive() == 0 or vs2.find_child("SkipToEnd", true, false) != null),
		"тебя изгнали, а экрана изгнания и кнопки «Закончить партию» нет")
	# изгнанному игроку объясняют, за что: кто голосовал и что про него знали (отзыв тестера 0.65)
	var why_labels := vs2.find_children("ExileWhy*", "Label", true, false)
	var why_text := ""
	for wl: Node in why_labels:
		why_text += (wl as Label).text + "\n"
	ok += _expect(fails, why_labels.size() == 2 and why_text.contains(String(against[0].name)) and why_text.contains(String(against[1].name)) and why_text.contains("5"),
		"изгнанному игроку не назвали, кто голосовал против и что про него знали: %s" % why_text.replace("\n", " | "))
	ok += _expect(fails, not why_text.contains("{") and not why_text.contains("}"), "в объяснении изгнания остались метки: %s" % why_text)

	# 10. Твоя смерть (55): портрет, что слышал последним, посёлок без тебя; «Закончить» доигрывает партию
	m.player().alive = true
	m.player().exiled = false
	m.vote_log.clear()
	m.winner = Match.Team.NONE
	m.phase = Match.Phase.MORNING
	var rd := NightReport.new()
	var ed := rd.add(NightReport.Kind.KILLED_STREET, m.player(), 0)
	ed.host = m.alive_bots()[0]
	m.player().alive = false
	m.player_death = ed
	m.report = rd
	Nav.show(MorningScreen.new())
	await _settle(tree)
	var why := Nav.host.current.find_child("WhyDead", true, false)
	var skip := Nav.host.current.find_child("SkipToEnd", true, false) as Button
	ok += _expect(fails, why != null and why.find_child("LastHeard", true, false) != null and why.find_child("WithoutYou", true, false) != null
		and why.find_child("Portrait", true, false) != null, "экран твоей смерти без портрета, последнего звука или того, что будет дальше")
	ok += _expect(fails, skip != null, "после твоей смерти нельзя закончить партию сразу")
	if skip != null:
		skip.pressed.emit()
		await _settle(tree)
	ok += _expect(fails, m.phase == Match.Phase.OVER and Nav.host.current is EndScreen, "«Закончить партию» не довело до итога (фаза %s)" % Match.Phase.keys()[m.phase])

	# 11. Конец главы (55): исход, кто дожил, разоблачение каждого упыря, решения у двери
	m.dilemmas.append({"day": 1, "kind": "voted", "who": m.alive_bots()[0].id if not m.alive_bots().is_empty() else npc.id, "other": -1,
		"house": 0, "admitted": true, "fate": "alive"})
	Nav.show(EndScreen.new())
	await _settle(tree)
	var es := Nav.host.current
	var bot_upyri := 0
	var reveal_ok := true
	for v: Villager in m.villagers:
		if v.is_upyr and not v.is_player:
			bot_upyri += 1
			var rc := es.find_child("Reveal_%d" % v.id, true, false)
			if rc == null or not _all_text_raw(rc).contains(v.name):
				reveal_ok = false
	ok += _expect(fails, es.find_child("Ending", true, false) != null and es.find_child("Survivors", true, false) != null, "в конце главы нет исхода и списка выживших")
	ok += _expect(fails, reveal_ok and bot_upyri > 0, "в конце не разоблачены упыри (%d)" % bot_upyri)
	ok += _expect(fails, es.find_child("Dilemmas", true, false) != null, "в конце нет решений у двери")
	ok += _expect(fails, not _all_text(es).contains("{"), "в конце главы осталась метка подстановки")
	var end_s := es as EndScreen
	ok += _expect(fails, end_s.field_spacer == null and is_zero_approx(Nav.village.modulate.a), "итог главы перекрыт игровой картой")
	var step := end_s.find_child("ResultNext", true, false) as Button
	ok += _expect(fails, step != null and step.is_visible_in_tree(), "переход к судьбам жителей не виден")
	var result_menu := end_s.find_child("ResultMainMenu", true, false) as Button
	ok += _expect(fails, result_menu != null and result_menu.is_visible_in_tree(), "на экране результата нет явного выхода в главное меню")
	if step != null:
		step.pressed.emit()
		await _frames(tree, 2)
		var cast := end_s.find_child("Reveal", true, false) as Control
		ok += _expect(fails, cast != null and cast.is_visible_in_tree(), "раскрытие упырей не видно на странице жителей")
	var sl := end_s.open_slides()
	await _frames(tree, 2)
	var art := sl.find_child("Art", true, false) as TextureRect if sl != null else null
	ok += _expect(fails, art != null and art.texture != null and art.size.x > end_s.get_viewport_rect().size.x,
		"нет заставки финала с картинкой, которая проплывает по экрану")
	ok += _expect(fails, not end_s.slide_text(0).contains("{") and not end_s.slide_text(1).contains("{") and not end_s.slide_text(1).is_empty(),
		"в слайдах финала метка подстановки")
	ok += _expect(fails, end_s.music() == &"", "музыка финала не отключена")
	end_s.close_slides()
	await _frames(tree, 3)
	ok += _expect(fails, end_s.slides == null and not is_instance_valid(sl), "заставка финала не закрывается")

	ok += await _campaign_checks(tree, fails)
	ok += await _guests_progress_checks(tree, fails)

	Nav.show_menu()
	await _settle(tree)
	_finish(fails, ok, "разбор партии", "почему ты погиб, что решило партию, кто кем был и как всё шло по ночам")



# =============================================================
# Новые жители (Task 35–37): Folk — пол, приметы, эмоции всем телом, анимация, реакции толпы.
# =============================================================
static func folk() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	var gait_bounds_ok := true
	for speed: float in [0.0, 46.0, 86.0, 150.0, 170.0, 320.0]:
		var span := FolkMotion.cycle_distance(speed)
		gait_bounds_ok = gait_bounds_ok and span >= FolkMotion.WALK_CYCLE and span <= FolkMotion.MAX_CYCLE_DISTANCE
		for phase: float in [0.0, 0.25, 0.5, 0.75, 0.99]:
			var step := FolkMotion.foot(phase, span)
			gait_bounds_ok = gait_bounds_ok and absf(step.x) <= span * 0.251 and step.y >= 0.0 and step.y <= 6.01
	var short_route := FolkMotion.route_duration(170.0, 0.4)
	ok += _expect(fails, gait_bounds_ok, "шаг выходит за физический размах стоп при ускорении")
	ok += _expect(fails, short_route >= 170.0 / FolkMotion.MAX_TRAVEL_SPEED,
		"короткая команда разгоняет жителя выше установленного предела")
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()
	var book := load("res://config/looks.tres") as LookBook

	# 0. Новый лист: все 16 спрайтов загружаются, женские и мужские типы не смешаны.
	var all_sprites_loaded := true
	for sprite_id in range(1, 17):
		var tex: Texture2D = VillagerFigure.folk_tex(sprite_id)
		if tex == null or tex.get_width() < 50 or tex.get_height() < 180:
			all_sprites_loaded = false
	var pools_ok := true
	for sprite_id in range(9, 13):
		if not VillagerFigure.FOLK_FEMALE.has(sprite_id) or VillagerFigure.FOLK_MALE.has(sprite_id):
			pools_ok = false
	for sprite_id in range(13, 17):
		if not VillagerFigure.FOLK_MALE.has(sprite_id) or VillagerFigure.FOLK_FEMALE.has(sprite_id):
			pools_ok = false
	var young_woman := LookDef.new()
	young_woman.female = true
	young_woman.age = 0
	var adult_woman := LookDef.new()
	adult_woman.female = true
	var old_woman := LookDef.new()
	old_woman.female = true
	old_woman.age = 2
	var boy := LookDef.new()
	boy.age = 0
	boy.height = 0.9
	var bearded_man := LookDef.new()
	bearded_man.beard = LookDef.Beard.FULL
	var prefs_ok := VillagerFigure.sprite_pref(young_woman)[0] == 9 \
		and VillagerFigure.sprite_pref(adult_woman)[0] == 10 \
		and VillagerFigure.sprite_pref(old_woman)[0] == 11 \
		and VillagerFigure.sprite_pref(boy)[0] == 15 \
		and VillagerFigure.sprite_pref(bearded_man)[0] == 16
	ok += _expect(fails, all_sprites_loaded, "не загрузился один из спрайтов f1–f16")
	ok += _expect(fails, pools_ok, "спрайты f9–f16 распределены по неверному полу")
	ok += _expect(fails, prefs_ok, "возраст или борода не выбирают подходящий новый спрайт")
	var female_used: Dictionary = {}
	var male_used: Dictionary = {}
	var unique_ok := true
	for _i in range(VillagerFigure.FOLK_FEMALE.size()):
		var before_female := female_used.size()
		var picked_female := VillagerFigure.pick_sprite(adult_woman, female_used)
		if not VillagerFigure.FOLK_FEMALE.has(picked_female) or female_used.size() != before_female + 1:
			unique_ok = false
	for _i in range(VillagerFigure.FOLK_MALE.size()):
		var before_male := male_used.size()
		var picked_male := VillagerFigure.pick_sprite(bearded_man, male_used)
		if not VillagerFigure.FOLK_MALE.has(picked_male) or male_used.size() != before_male + 1:
			unique_ok = false
	ok += _expect(fails, unique_ok and female_used.size() == VillagerFigure.FOLK_FEMALE.size()
		and male_used.size() == VillagerFigure.FOLK_MALE.size(), "новые спрайты повторяются до исчерпания списка пола")

	# 0б. Разбор силуэта для шейдерной сетки: у каждой картинки пояс, шея и ноги найдены в разумных пределах
	var rig_ids: Array[int] = []
	for sid in range(1, 17):
		rig_ids.append(sid)
	rig_ids.append(VillagerFigure.HERO_M)
	rig_ids.append(VillagerFigure.HERO_F)
	rig_ids.append_array(VillagerFigure.GUEST_SPRITES.values())
	var rig_ok := true
	var legged := 0
	for sid: int in rig_ids:
		var info := VillagerFigure.rig_info(VillagerFigure.folk_tex(sid))
		var good := float(info.hip) >= 0.40 and float(info.hip) <= 0.93 and float(info.neck) >= 0.12 and float(info.neck) <= 0.22 \
			and absf(float(info.cx)) < 0.2 and float(info.foot) >= 0.9 and float(info.foot) <= 1.0
		if not good:
			print("разбор силуэта: картинка %d вне пределов %s" % [sid, info])
		rig_ok = rig_ok and good
		if float(info.legs) > 0.5:
			legged += 1
	ok += _expect(fails, rig_ok, "шейдерная сетка: у какой-то картинки пояс, шея или ось ног найдены неверно")
	ok += _expect(fails, legged >= 6, "шейдерная сетка: ноги разведены лишь у %d картинок из %d" % [legged, rig_ids.size()])

	# 1. Внешности: девушки — с женскими приметами, у каждого свой набор примет
	var sig: Dictionary = {}
	var fem_ok := true
	for l: LookDef in book.looks:
		var f := L.female_names().has(l.who)
		if f != l.female:
			fem_ok = false
		if f and not (l.outfit == LookDef.Outfit.DRESS and (l.bow != LookDef.Bow.NONE or l.earrings or l.hair_style in [LookDef.Hair.LONG, LookDef.Hair.BRAIDS, LookDef.Hair.PIGTAILS, LookDef.Hair.PONYTAIL, LookDef.Hair.BUN, LookDef.Hair.BOB, LookDef.Hair.CURLY])):
			fem_ok = false
		var key := "%d-%d-%d-%d-%d-%s-%s-%s" % [l.hair_style, l.head, l.beard, l.outfit, l.age, l.glasses, l.freckles, l.scar]
		sig[key] = sig.get(key, 0) + 1
	ok += _expect(fails, fem_ok, "у девушек нет женских примет (платье, причёска, украшения) или пол перепутан")
	ok += _expect(fails, sig.size() == book.looks.size(), "двое жителей выглядят одинаково: %d наборов примет на %d жителей" % [sig.size(), book.looks.size()])

	# 2. Эмоции: каждое лицо рисуется, у сильных эмоций своя поза тела
	var probe := Node2D.new()
	tree.root.add_child(probe)
	var drawn := [0]          # лямбда захватывает копию числа — счётчик в массиве
	probe.draw.connect(func() -> void:
		for f2: String in Folk.FACES:
			Folk.figure(probe, Vector2(100, 200), 0.6, book.looks[0], f2, {})
			drawn[0] += 1)
	probe.queue_redraw()
	await _frames(tree, 3)
	probe.queue_free()
	ok += _expect(fails, drawn[0] >= Folk.FACES.size(), "не все эмоции нарисовались (%d из %d)" % [drawn[0], Folk.FACES.size()])
	var poses := {}
	for f3: String in ["scared", "angry", "happy", "sad", "cold", "shocked"]:
		poses[str(Folk.emotion_pose(f3))] = true
	ok += _expect(fails, poses.size() == 6, "у сильных эмоций одинаковые позы тела")

	# 3. Анимация: на бегу ноги идут каждый кадр, в покое — почти без перерисовки
	Save.set_difficulty("normal")
	Nav.start_match()
	await _settle(tree)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	Game._feed_gen += 1
	await _settle(tree)
	var m := Game.m
	var cr := Nav.village.crowd
	var bot: Villager = m.alive_bots()[0]
	var f4: VillagerFigure = cr.figures[bot.id]
	var palettes := {}
	var readable := true
	for figure: VillagerFigure in cr.figures.values():
		palettes[figure.identity_color.to_html()] = true
		readable = readable and not cr._hidden(figure.position, true)
	ok += _expect(fails, palettes.size() == cr.figures.size(), "цвета одежды жителей повторяются")
	ok += _expect(fails, readable, "на дневной стоянке дом закрывает тело жителя")
	var visible_lamps := 0
	for prop: VillageProp in Nav.village._props:
		if prop.has_meta("street_lamp") and prop.z_index == 0:
			visible_lamps += 1
	ok += _expect(fails, visible_lamps == Nav.village.def.lamps.size(), "фонари спрятаны под слоем земли")
	ok += _expect(fails, not Nav.village._branches.visible, "ветви перекрывают небо над лесом")
	var no_dye := true
	for figure: VillagerFigure in cr.figures.values():
		no_dye = no_dye and _fx_clear(figure)
	ok += _expect(fails, no_dye, "одежду закрывает цветная маска")
	var draws := [0]
	f4.body.draw.connect(func() -> void: draws[0] += 1)
	Game.hold(&"test")            # реплики ботов стоят: говорящий шевелит ртом — это честная перерисовка
	f4._talk_t = 0.0
	f4._emotion_t = 0.0
	f4._blink_in = 5.0
	f4.fidgets_on = false         # действия от скуки проверяются отдельно (п. 9)
	f4.fidget = ""
	Juice.instant = false
	var idle_until := Time.get_ticks_msec() + 1200
	var breath_lo := 99.0
	var breath_hi := -99.0
	var head_stable := true
	while Time.get_ticks_msec() < idle_until:
		await tree.process_frame
		if f4._rig_mat != null:
			var bv: Vector4 = f4._rig_mat.get_shader_parameter("body_anim")
			var hv: Vector4 = f4._rig_mat.get_shader_parameter("head_anim")
			breath_lo = minf(breath_lo, bv.z)
			breath_hi = maxf(breath_hi, bv.z)
			head_stable = head_stable and hv == Vector4.ZERO
	var idle_draws: int = draws[0]
	draws[0] = 0
	# Дыхание остаётся, отдельная деформация головы отключена.
	ok += _expect(fails, breath_hi - breath_lo > 0.15 and head_stable, "покой: дыхание %.2f, голова закреплена %s" % [breath_hi - breath_lo, head_stable])
	var walk0 := f4._walk
	var walk_target := f4.position + Vector2(160, 0)
	var walk_path := cr.walk_route(f4.position, walk_target)
	var walk_started := f4.walk_to(walk_target)
	var shape_error := 0.0
	var root_hop := 0.0
	var feet_motion := 0.0
	var head_motion := 0.0
	var mesh_motion := 0.0
	var rig_hop := 0.0
	var rig_roll := 0.0
	var ang_max := 0.0
	var ang_sum := 0.0
	var lift_max := 0.0
	var head_seen := 0.0
	var movement_until := Time.get_ticks_msec() + 600
	while Time.get_ticks_msec() < movement_until:
		await tree.process_frame
		shape_error = maxf(shape_error, f4.body.scale.abs().distance_to(Vector2.ONE))
		root_hop = maxf(root_hop, absf(f4.body.position.y))
		rig_hop = maxf(rig_hop, absf(f4._door_rig.position.y))
		rig_roll = maxf(rig_roll, absf(f4._door_rig.rotation - f4._render_tilt))
		if f4._rig_mat != null:
			var la: Vector4 = f4._rig_mat.get_shader_parameter("legs_anim")
			var ba: Vector4 = f4._rig_mat.get_shader_parameter("body_anim")
			ang_max = maxf(ang_max, absf(la.x))
			ang_sum = maxf(ang_sum, absf(la.x + la.y))
			lift_max = maxf(lift_max, maxf(la.z, la.w))
			rig_hop = maxf(rig_hop, absf(ba.x))
			head_seen = maxf(head_seen, absf((f4._rig_mat.get_shader_parameter("head_anim") as Vector4).x))
		var points: PackedVector2Array = f4._door_rig.polygon
		for vertex in range(mini(points.size(), f4._door_base.size())):
			var base: Vector2 = f4._door_base[vertex]
			var moved := points[vertex].distance_to(base)
			mesh_motion = maxf(mesh_motion, moved)
			if base.y > -12.0:
				feet_motion = maxf(feet_motion, moved)
			if base.y < -72.0:
				head_motion = maxf(head_motion, moved)
	var run_draws: int = draws[0]
	print("шаг: старт %s, путь %d, состояние %s, смещение %.2f, размах ног %.2f, деформация корпуса %.3f, подскок %.3f, движение стоп %.2f, головы %.2f, сетка %.2f, подъём %.2f, качание %.3f" % [walk_started, walk_path.size(), VillagerFigure.State.keys()[f4.state], f4.position.distance_to(walk_target), ang_max, shape_error, root_hop, feet_motion, head_motion, mesh_motion, rig_hop, rig_roll])
	ok += _expect(fails, shape_error < 0.01 and root_hop < 0.01, "шаг сжимает тело или подбрасывает его (форма %.3f, подскок %.3f)" % [shape_error, root_hop])
	if VillagerFigure._is_realistic_sprite(VillagerFigure.folk_tex(f4.sprite_id)):
		# фотография на шейдерной сетке: многоугольник стоит, ноги качаются в противофазе по очереди, стопа поднимается в махе,
		# тело проседает на разведённых ногах не больше чем на пару единиц и не подпрыгивает
		print("шаг фото: размах ноги %.2f, сумма углов %.3f, подъём стопы %.2f, осадка %.2f, голова %.3f" % [ang_max, ang_sum, lift_max, rig_hop, head_seen])
		ok += _expect(fails, mesh_motion < 0.01 and f4._rig_live, "шаг двигает многоугольник вместо шейдера: сетка сдвинулась на %.2f" % mesh_motion)
		ok += _expect(fails, ang_max > 0.05 and ang_max < 0.4 and ang_sum < 0.01, "ноги качаются не по очереди или слишком широко (размах %.2f, сумма %.3f)" % [ang_max, ang_sum])
		ok += _expect(fails, lift_max > 0.8 and lift_max < 3.6, "стопа не поднимается в махе или взлетает (подъём %.2f)" % lift_max)
		ok += _expect(fails, rig_hop < 3.0 and rig_roll < 0.005 and f4._door_rig.position.length() < 0.01, "тело подпрыгивает вместо шага (осадка %.2f, качание %.3f)" % [rig_hop, rig_roll])
	else:
		ok += _expect(fails, feet_motion > 0.5 and head_motion < 0.1, "шагают не ноги (стопы %.2f, голова %.2f)" % [feet_motion, head_motion])
	ok += _expect(fails, (run_draws >= 8 or f4._rig_live) and f4._walk != walk0, "на бегу ноги не двигаются (перерисовок %d)" % run_draws)
	ok += _expect(fails, idle_draws <= 3, "в покое житель перерисовывается слишком часто (%d за 1,2 с)" % idle_draws)
	await tree.create_timer(1.0).timeout
	# прогулка: несколько шагов вбок, пауза и обратно на то же место
	if f4.state == VillagerFigure.State.RUN:
		await f4.arrived
	f4.fidget = ""
	f4._talk_t = 0.0
	f4._emotion_t = 0.0
	var stroll_home := f4.position
	var strolled := false
	for stroll_offset: Vector2 in [Vector2(24, 0), Vector2(-24, 0), Vector2(0, 14), Vector2(0, -14)]:
		strolled = f4.stroll(stroll_offset, 0.2)
		if strolled:
			break
	var moved_away := false
	var stroll_until := Time.get_ticks_msec() + 2400
	while Time.get_ticks_msec() < stroll_until:
		await tree.process_frame
		moved_away = moved_away or f4.position.distance_to(stroll_home) > 8.0
	ok += _expect(fails, strolled and moved_away and not f4.strolling and f4.position.distance_to(stroll_home) < 0.5,
		"прогулка не состоялась или житель не вернулся на место (вышел %s, отошёл %s, гуляет %s)" % [strolled, moved_away, f4.strolling])
	Juice.instant = true
	Game.release(&"test")

	# 4. Работа с инструментом по виду дела
	var wj := m.job_index(&"water")
	cr.send_to_job(bot.id, wj)
	await _frames(tree, 3)
	ok += _expect(fails, f4.working and f4.tool == "bucket", "у колодца житель работает без ведра (инструмент «%s»)" % f4.tool)
	cr.leave_job(bot.id)
	await _frames(tree, 2)

	# 5. Голова к говорящему, толпа — к обвинённому
	var speaker: Villager = m.alive_bots()[1]
	var sf: VillagerFigure = cr.figures[speaker.id]
	m.post(ChatLine.say(speaker, "Слушайте все."))
	await _frames(tree, 2)
	var turned := 0
	var right_way := true
	for v: Villager in m.alive():
		if v == speaker:
			continue
		var fv: VillagerFigure = cr.figures[v.id]
		if absf(fv.position.x - sf.position.x) <= 260.0 and absf(fv.position.x - sf.position.x) > 10.0:
			if fv.turn != 0.0:
				turned += 1
				if signf(fv.turn) != signf(sf.position.x - fv.position.x):
					right_way = false
	ok += _expect(fails, turned >= 2 and right_way, "жители не поворачиваются к говорящему (повернулись %d)" % turned)
	var target: Villager = m.alive_bots()[2]
	cr.day_life = false               # чтобы наклон не пришёл от шёпота соседу
	for v: Villager in m.alive():
		var fz: VillagerFigure = cr.figures[v.id]
		fz.fidgets_on = false
		fz.fidget = ""
		fz._lean = 0.0
	Nav._accuse_fx(m.player(), target)
	await _frames(tree, 2)
	var sus := 0
	for v: Villager in m.alive_bots():
		if v != target and (cr.figures[v.id] as VillagerFigure).emotion == "suspicious":
			sus += 1
	ok += _expect(fails, (cr.figures[target.id] as VillagerFigure).emotion == "shocked", "обвинённый не испугался")
	var tf: VillagerFigure = cr.figures[target.id]
	var tpose: Dictionary = tf.pose_now()[1]
	var lean_world: float = tpose.get("lean", 0.0) * tf._face      # поза в координатах тела, тело развёрнуто по _face
	ok += _expect(fails, lean_world != 0.0 and signf(lean_world) == signf(tf.position.x - cr.figures[0].position.x), "обвинённый не отшатнулся от обвинителя")
	print("на обвинение прищурились: %d" % sus)

	# 6. Изгнание: изгнанный в страхе, толпа смотрит на него
	Nav._exile_fx(target)
	await _frames(tree, 2)
	ok += _expect(fails, (cr.figures[target.id] as VillagerFigure).emotion == "scared", "изгнанный не испугался")

	# 7. Ухмылка упыря: только у упырей
	var sly_ok := true
	var sly_n := 0
	for k in range(30):
		for v: Villager in m.alive_bots():
			(cr.figures[v.id] as VillagerFigure).emotion = ""
		Nav._sly_in = 0.0
		Nav._sly_step(0.016)
		for v: Villager in m.alive_bots():
			if (cr.figures[v.id] as VillagerFigure).emotion == "sly":
				sly_n += 1
				if not v.is_upyr:
					sly_ok = false
	ok += _expect(fails, sly_ok and sly_n > 0, "ухмылка мелькает не у упыря или не мелькает совсем (%d)" % sly_n)

	# 9. Жизнь на площади: за минуту дня каждый живой что-то делает, все остаются на местах
	Game.hold(&"test")
	cr.day_life = true
	var pos0: Dictionary[int, Vector2] = {}
	var strolls0: Dictionary[int, int] = {}
	for v: Villager in m.alive():
		var fv: VillagerFigure = cr.figures[v.id]
		# Этот сценарий проверяет свободных жителей после предыдущих сцен работы и изгнания.
		if fv._tw != null:
			fv._tw.kill()
			fv._tw = null
		fv._settle_idle()
		fv.set_working(false)
		fv.set_cold(false)
		fv.strolling = false
		fv.fidgets_on = true
		fv.fidgets_managed = true
		fv.fidget = ""
		fv.fidget_count = 0
		fv._fidget_history.clear()
		fv._emotion_t = 0.0
		fv.emotion = ""
		fv._talk_t = 0.0
		pos0[v.id] = fv.position
		strolls0[v.id] = fv.stroll_count
	cr.whispers = 0
	cr._fidget_clock = 0.0
	var kinds: Dictionary = {}
	var simultaneous_peak := 0
	for step in range(600):
		var active_fidgets := 0
		for v: Villager in m.alive():
			var fv: VillagerFigure = cr.figures[v.id]
			fv._process(0.1)
			if fv.fidget != "":
				active_fidgets += 1
				kinds[fv.fidget] = true
		simultaneous_peak = maxi(simultaneous_peak, active_fidgets)
		cr.life_step(0.1)
		for v: Villager in m.alive():
			var fv: VillagerFigure = cr.figures[v.id]
			if fv.fidget != "" and not kinds.has("pose:" + fv.fidget) and fv.pose_now()[1] != _plain_pose(fv):
				kinds["pose:" + fv.fidget] = true
	var idle_ones: PackedStringArray = []
	var moved: PackedStringArray = []
	# Проверка охватывает весь состав. Во время обычной партии камера следует за игроком
	# и законно выводит дальние края карты из кадра, поэтому временно ставим полный обзор.
	var map_view := Nav.village
	var follow_before: Node2D = map_view.follow
	var position_before := map_view.position
	var scale_before := map_view.scale
	var cam_x_before := map_view.cam_x
	var cover_scale_before := map_view._ground_cover_scale
	map_view.follow = null
	map_view.frame_to(map_view._field, map_view._vp_w, 0.0, 1.0)
	await _frames(tree, 3)
	var vr := Rect2(Vector2.ZERO, Vector2(tree.root.size))
	for v: Villager in m.alive():
		var fv: VillagerFigure = cr.figures[v.id]
		if fv.fidget_count < 1 and fv.mood != "grief" and fv.mood != "despair":      # в горе житель не скучает: действий у него нет по замыслу
			idle_ones.append("%s (настроение=%s, состояние=%s, работа=%s, холод=%s, прогулка=%s)" % [v.name, fv.mood, fv.state, fv.working, fv.cold, fv.strolling])
		var gp := fv.get_global_transform_with_canvas().origin
		var drift := fv.position.distance_to(pos0[v.id])
		var purposeful_walk := fv.stroll_count > strolls0[v.id] and drift <= 35.0
		if (drift > 0.5 and not purposeful_walk) or not vr.has_point(gp):
			moved.append("%s (дрейф %.1f, прогулка %s, экран %s из %s)" % [v.name, drift, purposeful_walk, gp, vr.size])
	ok += _expect(fails, idle_ones.is_empty(), "за минуту дня ничего не сделали: %s" % ", ".join(idle_ones))
	ok += _expect(fails, moved.is_empty(), "необъяснимо сдвинулись или ушли из кадра: %s" % ", ".join(moved))
	var posed := kinds.keys().filter(func(k: String) -> bool: return k.begins_with("pose:"))
	ok += _expect(fails, kinds.size() - posed.size() >= 4, "действий мало: %s" % ", ".join(kinds.keys()))
	ok += _expect(fails, posed.size() == kinds.size() - posed.size(), "не все действия меняют позу тела: %s" % ", ".join(kinds.keys()))
	ok += _expect(fails, simultaneous_peak <= Crowd.MAX_ACTIVE_FIDGETS,
		"в дневных жестах одновременно участвуют больше двух жителей (%d в пике)" % simultaneous_peak)
	ok += _expect(fails, simultaneous_peak >= 2,
		"дневная площадь остаётся почти неподвижной, одновременных жестов в пике %d" % simultaneous_peak)
	var repeated_fidget := false
	for v: Villager in m.alive():
		var history: PackedStringArray = (cr.figures[v.id] as VillagerFigure)._fidget_history
		if history.size() > 1 and history[history.size() - 1] == history[history.size() - 2]:
			repeated_fidget = true
	ok += _expect(fails, not repeated_fidget, "житель подряд повторил один жест")
	ok += _expect(fails, cr.whispers >= 3, "соседи почти не шепчутся (%d раз за минуту)" % cr.whispers)
	var fidgets_total := 0
	for v: Villager in m.alive():
		fidgets_total += (cr.figures[v.id] as VillagerFigure).fidget_count
	print("за минуту: действия %s, шёпотов %d, жителей %d, действий всего %d" % [", ".join(posed), cr.whispers, m.alive().size(), fidgets_total])
	map_view.follow = follow_before
	map_view.position = position_before
	map_view.scale = scale_before
	map_view.cam_x = cam_x_before
	map_view._ground_cover_scale = cover_scale_before
	map_view._apply_parallax()
	map_view.queue_redraw()
	Game.release(&"test")

	# 8. Ночь: у двери все ёжатся, днём — нет
	Save.mark_hint("night")
	Game.end_day()
	await _settle(tree)
	if m.phase == Match.Phase.VOTE:
		Game.vote(-1)
		await _settle(tree)
		Game.proceed()
		await _settle(tree)
	var cold_all := true
	for v: Villager in m.alive():
		if not (cr.figures[v.id] as VillagerFigure).cold:
			cold_all = false
	ok += _expect(fails, cold_all, "ночью жители не ёжатся от холода")
	ok += _expect(fails, cr.flinched == m.alive().size(), "на колокол вздрогнули %d из %d" % [cr.flinched, m.alive().size()])
	var day_still := true
	for v: Villager in m.alive():
		if (cr.figures[v.id] as VillagerFigure).fidgets_on:
			day_still = false
	ok += _expect(fails, day_still and not cr.day_life, "ночью жители продолжают дневные действия")
	Nav.show_menu()
	await _settle(tree)
	ok += await PlanTests.npc_on_map(tree, fails)
	_finish(fails, ok, "новые жители", "девушки отличаются, у каждого свои приметы, эмоции всем телом, ноги идут, толпа реагирует, днём все чем-то заняты")


static func _plain_pose(fv: VillagerFigure) -> Dictionary:
	var keep := fv.fidget
	fv.fidget = ""
	var p: Dictionary = fv.pose_now()[1]
	fv.fidget = keep
	return p


## Имя в падеже по русской грамматике — для проверок русских текстов.
static func _ru_case(case: String, name: String) -> String:
	return L.gram().name_case(name, case, false)


# =============================================================
# Языки (задачи 39–43)
# =============================================================
## Каждый язык: все ключи русского на месте, метки шаблонов те же, тексты партий собираются
## без недоставленных меток и русских букв, в посёлке 12 жителей со своими внешностями и 5 домов с падежами.
static func loc() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var fails := PackedStringArray()
	var ok := 0
	var ru_d := (L._load("ru")).d()
	var re_var := RegEx.create_from_string("\\{(\\w+)[.}:#]")
	var re_left := RegEx.create_from_string("[{}\\[\\]]|\\|")
	var re_cyr := RegEx.create_from_string("[А-Яа-яЁё]")
	var c := load("res://config/balance_7.tres") as GameConfig
	var langs_ok := 0
	for code: String in L.LANGS:
		var path := "res://scripts/loc/%s.gd" % code
		if not ResourceLoader.exists(path):
			fails.append("%s: нет файла языка" % code)
			continue
		var g := L._load(code)
		var d := g.d()
		var miss := PackedStringArray()
		var bad_vars := PackedStringArray()
		for key: String in ru_d:
			if not d.has(key):
				miss.append(key)
				continue
			if key in ["houses", "houses_mill", "houses_monastery", "houses_station", "names", "looks", "you", "someone"]:
				continue
			if (ru_d[key] is Array) != (d[key] is Array):
				bad_vars.append("%s: строка вместо банка или наоборот" % key)
				continue
			var ru_vars := _vars_of(re_var, ru_d[key])
			for v: String in _vars_of(re_var, d[key]):
				if not ru_vars.has(v) and v != "who" and v != "me":
					bad_vars.append("%s: метка {%s}, которой нет в русском" % [key, v])
		for key: String in d:
			if not ru_d.has(key) and not key.begins_with("intent.") and key != "looks":
				bad_vars.append("%s: лишний ключ" % key)
		ok += _expect(fails, miss.is_empty(), "%s: нет %d ключей: %s" % [code, miss.size(), ", ".join(miss.slice(0, 8))])
		ok += _expect(fails, bad_vars.is_empty(), "%s: %s" % [code, "; ".join(bad_vars.slice(0, 6))])
		var hs: Array = d.get("houses", [])
		ok += _expect(fails, hs.size() == (ru_d.houses as Array).size(), "%s: убежищ %d, нужно %d" % [code, hs.size(), (ru_d.houses as Array).size()])
		for h: Variant in hs:
			for k: String in (ru_d.houses[0] as Dictionary):
				if String((h as Dictionary).get(k, "")).is_empty():
					fails.append("%s: у дома «%s» нет формы %s" % [code, (h as Dictionary).get("nom", "?"), k])
		var nm: Array = d.get("names", [])
		var fem := 0
		var seen: Dictionary = {}
		for n: Variant in nm:
			fem += 1 if bool(n[1]) else 0
			seen[String(n[0])] = true
		ok += _expect(fails, nm.size() == 12 and fem == 6 and seen.size() == 12, "%s: жителей %d (женщин %d, разных имён %d), нужно 12 и 6" % [code, nm.size(), fem, seen.size()])
		var book := load(String(d.get("looks", ""))) as LookBook if ResourceLoader.exists(String(d.get("looks", ""))) else null
		ok += _expect(fails, book != null, "%s: нет внешностей посёлка %s" % [code, d.get("looks", "")])
		if book != null:
			var lost := PackedStringArray()
			for n: Variant in nm:
				var found := false
				for l: LookDef in book.looks:
					if l.who == String(n[0]):
						found = true
						if l.female != bool(n[1]):
							lost.append("%s: пол не совпадает" % n[0])
				if not found:
					lost.append(String(n[0]))
			ok += _expect(fails, lost.is_empty() and book.player != null, "%s: нет внешности у %s" % [code, ", ".join(lost)])

		# тексты на этом языке: все ключи с разными подстановками и полные партии
		L.use(code)
		L.missing.clear()
		var texts := PackedStringArray()
		var m := Match.new()
		m.start(c, 77)
		var bm: Villager = null
		var bf: Villager = null
		for v: Villager in m.alive_bots():
			if v.female and bf == null:
				bf = v
			elif not v.female and bm == null:
				bm = v
		var grief_mourner := bm
		var grief_seen: Dictionary = {}
		var grief_locale_ok := true
		if grief_mourner != null and bf != null:
			for story_index in range(12):
				grief_mourner.story_id = story_index
				var grief_text := GriefReactions.line(grief_mourner, bf, "accuse")
				grief_locale_ok = grief_locale_ok and not grief_text.is_empty()
				if code != "ru" and code != "en":
					var memory := GriefReactions.memory_line(story_index)
					grief_locale_ok = grief_locale_ok and not memory.is_empty() and grief_text.contains(memory)
					texts.append(memory)
				var grief_scene := GriefReactions.scene_frames(grief_mourner, bf)
				var expected_frames := 2 if code == "ru" or code == "en" else 3
				var grief_frames: PackedStringArray = grief_scene.get("frames", PackedStringArray())
				grief_locale_ok = grief_locale_ok and grief_frames.size() == expected_frames
				grief_seen[grief_text] = true
				texts.append(grief_text)
		ok += _expect(fails, grief_locale_ok and grief_seen.size() == 12,
			"%s: личные сцены утраты не различаются по 12 историям" % code)
		for key: String in d:
			if key in ["houses", "houses_mill", "houses_monastery", "houses_station", "names", "looks", "you", "someone"] or key.begins_with("intent."):
				continue
			var lines: PackedStringArray = L.arr(key)
			for who: Villager in [bm, bf, m.player()]:
				for n: int in [1, 2, 5, 21]:
					var a := {"who": who, "me": bf if who == bm else bm, "voice": bm, "h": who, "a": bm, "b": m.player(),
						"house": m.houses[0], "from": m.houses[1], "said": m.houses[1], "away": m.houses[1], "to": m.houses[1],
						"others": [who], "list": [bm, bf, m.player()], "n": n, "total": n, "p": n, "u": n, "d": n, "s": n, "c": n,
						"done": n, "effect": n, "risk": n, "hope": n, "despair": n, "count": n, "xp": n,
						"e": "e", "text": "t", "ev": "ev", "job": "Job", "place": "place", "what": "w", "role": "role",
						"healer": "healer", "title": "T", "rest": "r", "where": "w", "why": "y", "lost": bf, "kin": bm, "player_name": "Name", "other": bm, "name": "Name", "choice": "c", "fate": "f", "m": n, "of": n, "stars": "★★"}
					for line: String in lines:
						texts.append(L.fill(line, a))
		texts.append_array(collect_texts(c, 25))
		var social_rng := RandomNumberGenerator.new()
		social_rng.seed = 91
		for case_index in range(3):
			texts.append(SocialContent.case_title(case_index))
			texts.append(SocialContent.case_hook(case_index))
			for anchor_index in range(3):
				for speaker: Villager in [bm, bf]:
					texts.append(SocialContent.anchor_title(anchor_index, speaker.female if speaker != null else false))
					for chapter_index in range(2):
						texts.append(SocialContent.anchor_chapter(anchor_index, chapter_index, speaker))
		for speaker: Villager in [bm, bf]:
			for story_index in range(12):
				texts.append(SocialContent.story(story_index, speaker))
				speaker.story_id = story_index
				speaker.age = SocialContent.story_age(story_index)
				texts.append(SocialContent.person_title(speaker))
				for chapter in range(3):
					texts.append(SocialContent.personal_chapter(speaker, chapter))
		texts.append(SocialContent.mourning_action())
		for mourner_test: Villager in [bm, bf]:
			var grief_lost: Villager = bf if mourner_test == bm else bm
			texts.append(SocialContent.mourning_title(mourner_test))
			for option: String in SocialContent.mourning_options(mourner_test, grief_lost):
				texts.append(option)
			for choice in range(3):
				texts.append(SocialContent.mourning_line("player", choice, mourner_test, grief_lost))
				texts.append(SocialContent.mourning_line("reply", choice, mourner_test, grief_lost))
		texts.append(SocialContent.village_intro(m))
		# задача 65: истории, пара, осмотр у двери и мелочи интерфейса на всех языках, не по-английски
		for beat: Array in SocialContent.opening_beats(m):
			texts.append(String(beat[0]))
			texts.append(String(beat[1]))
		var dn := Director.new()
		dn.m = m
		for kind: String in ["first", "answer", "exiled", "together", "apart"]:
			for i in range(8):
				for sp: Villager in [bm, bf]:
					texts.append(L.fill(dn._couple_pick(kind), {"me": sp, "other": bf if sp == bm else bm, "name": "Name"}))
		for salt in range(8):
			texts.append(L.fill(SocialContent.door_sign(&"ordinary", salt), {"who": bf}))
			texts.append(L.fill(SocialContent.door_sign(&"ordinary", salt), {"who": bm}))
		for sp: Villager in [bm, bf]:
			texts.append(SocialContent.grief_text(sp, bf if sp == bm else bm))
			sp.story_step = 1
			var keep_story := sp.story_id
			for sid in range(12):
				sp.story_id = sid
				texts.append(SocialContent.epilogue(sp))
			sp.story_id = keep_story
			sp.story_step = 0
		for bid: String in ["none", "sun", "bone", "seal"]:
			texts.append(Cosmetics.title("brooch", bid))
		if code != "ru" and code != "en":
			var need: PackedStringArray = StoryLoc.DATA["de"].keys()
			var have: Dictionary = StoryLoc.DATA.get(code, {})
			var gaps := PackedStringArray()
			for k: String in need:
				if not have.has(k):
					gaps.append(k)
			ok += _expect(fails, gaps.is_empty(), "%s: в StoryLoc нет %s" % [code, ", ".join(gaps)])
			texts.append_array(PackedStringArray(have.get("misc", [])))
		# голоса жителей (русский банк по характерам): все метки подставляются при любом роде
		if code == "ru":
			for persona: int in Voices.RU:
				for bank: String in Voices.RU[persona]:
					for line: String in Voices.RU[persona][bank]:
						for sp: Villager in [bm, bf]:
							for tg: Villager in [bm, bf, m.player()]:
								var lost_v: Villager = bf if sp == bm else bm
								texts.append(L.fill(line, {"me": sp, "who": tg if bank != "REVENGE" or not tg.is_player else tg.name,
									"lost": lost_v, "house": m.houses[0], "player_name": m.player().name, "task": "Task"}))
		for key: String in ["cast", "personal", "listen", "doubt", "later", "thanks", "hurt"]:
			texts.append(L.fill(SocialContent.narrative_ui(key), {"me": bf}))
		texts.append(SocialContent.door_mimic_title())
		for tag: String in SocialContent.question_tags():
			texts.append(tag)
		for tell: StringName in [&"breath", &"rhythm", &"shadow", &"ordinary"]:
			texts.append(SocialContent.door_sign(tell))
			texts.append(SocialContent.door_record(2, tell))
		texts.append(SocialContent.case_recap(0, 2))
		texts.append(SocialContent.door_box_note(2, bm.name, bf.name))
		for key: String in ["inspect", "done", "limit"]:
			texts.append(SocialContent.door_ui(key))
		for topic: String in ["arrival", "night", "alibi", "work", "sabotage", "death", "tunnel", "trust", "rumor"]:
			texts.append(SocialContent.question(topic, m.player().name, social_rng))
		var marks := PackedStringArray()
		var cyr := PackedStringArray()
		for t: String in texts:
			if re_left.search(t) != null and marks.size() < 5:
				marks.append(t)
			if code != "ru" and re_cyr.search(t) != null and cyr.size() < 5:
				cyr.append(t)
		ok += _expect(fails, marks.is_empty(), "%s: недоставленные метки: %s" % [code, " / ".join(marks)])
		ok += _expect(fails, cyr.is_empty(), "%s: русские буквы в тексте: %s" % [code, " / ".join(cyr)])
		ok += _expect(fails, L.missing.is_empty(), "%s: игра просила ключи, которых нет: %s" % [code, ", ".join(PackedStringArray(L.missing.keys()).slice(0, 8))])
		var glyphs := _missing_glyphs(texts)
		ok += _expect(fails, glyphs.is_empty(), "%s: шрифт не рисует %d знаков: %s" % [code, glyphs.length(), glyphs.left(40)])
		print("%s: %d строк, ключей %d" % [code, texts.size(), d.size()])
		langs_ok += 1
	L.use("ru")
	var report_path := ""
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--report="):
			report_path = a.substr(9)
	ok += LocAudit.run(fails, report_path)
	L.use("ru")

	# грамматика: падежи и числа
	var ru := L._load("ru")
	var cases := {"Марина": ["Марину", "Марины", "Марине", "Мариной"], "Тимур": ["Тимура", "Тимура", "Тимуру", "Тимуром"],
		"Гриша": ["Гришу", "Гриши", "Грише", "Гришей"], "Женя": ["Женю", "Жени", "Жене", "Женей"]}
	for n: String in cases:
		var got := [ru.name_case(n, "acc", false), ru.name_case(n, "gen", false), ru.name_case(n, "dat", false), ru.name_case(n, "ins", false)]
		ok += _expect(fails, got == cases[n], "падежи «%s»: %s" % [n, got])
	ok += _expect(fails, [ru.plural_index(1), ru.plural_index(3), ru.plural_index(5), ru.plural_index(11), ru.plural_index(21), ru.plural_index(24)] == [0, 1, 2, 2, 0, 1], "русские числа: 1 житель, 3 жителя, 5 жителей")
	ok += _expect(fails, L.detect("pt_BR") == "pt" and L.detect("zh_CN") == "zh" and L.detect("es_MX") == "es" and L.detect("ru_RU") == "ru" and L.detect("uk_UA") == "ru" and L.detect("ja_JP") == "en", "язык телефона определяется неверно")

	# смена языка в настройках: экраны и посёлок перестраиваются
	Nav.show_settings()
	await _settle(tree)
	var settings_tab := Nav.host.current.find_child("Tab_game", true, false) as Button
	if settings_tab != null:
		settings_tab.pressed.emit()
		await _settle(tree)
	var before := _all_text(Nav.host.current)
	if L.LANGS.has("en") and ResourceLoader.exists("res://scripts/loc/en.gd"):
		Nav.host.current.emit_intent(Intent.SET_LANG, {"code": "en"})
		await _settle(tree)
		var after := _all_text(Nav.host.current)
		ok += _expect(fails, Save.lang == "en" and after != before and after.contains("English") and re_cyr.search(after) == null, "настройки не перевелись на английский: %s" % after.left(120))
		ok += _expect(fails, Nav.village.titles == L.houses() and Nav.village.titles[0] != "Дом у реки", "посёлок не взял английские дома")
		Nav.host.current.emit_intent(Intent.SET_LANG, {"code": "ru"})
		await _settle(tree)
		ok += _expect(fails, Save.lang == "ru" and _all_text(Nav.host.current).contains("Настройки"), "не вернулся русский")
	# запуск: язык из настроек включается сразу (без экрана — всегда русский)
	L.use("en")
	Save.load_all()
	ok += _expect(fails, L.code == "ru" and Save.lang == "ru", "при запуске язык из настроек не включился: %s" % L.code)
	_finish(fails, ok, "ЯЗЫКИ", "все языки полные, шаблоны без дыр, посёлки на месте (%d из %d)" % [langs_ok, L.LANGS.size()])


static func _vars_of(re: RegEx, v: Variant) -> Dictionary:
	var out := {}
	var lines: Array = v if v is Array else [v]
	for line: Variant in lines:
		for mm: RegExMatch in re.search_all(String(line)):
			out[mm.get_string(1)] = true
	return out


## Знаки, которых нет ни в основном шрифте, ни в запасных (иероглифы, деванагари).
static func _missing_glyphs(texts: PackedStringArray) -> String:
	var base := ThemeFactory.font(650).base_font as FontFile
	var chain: Array[Font] = [base]
	for f: Font in base.fallbacks:
		chain.append(f)
	var seen := {}
	var out := ""
	for t: String in texts:
		for i in range(t.length()):
			var ch := t.unicode_at(i)
			if seen.has(ch) or ch < 32 or ch == 0x200d or ch == 0x200c:
				continue
			seen[ch] = true
			var hit := false
			for f: Font in chain:
				if f.has_char(ch):
					hit = true
					break
			if not hit:
				out += char(ch)
	return out


# =============================================================
# Доступность (задача 46): три размера текста, глаз и улики различимы без цвета
# =============================================================
static func access() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()

	# 1. Размер текста: три кнопки в настройках, тема меняется сразу, выбор сохраняется
	Nav.show_settings()
	await _settle(tree)
	var ss := Nav.host.current as SettingsScreen
	var game_tab: Button = null
	for c: Control in _controls(ss):
		if c is Button and c.name == "Tab_game":
			game_tab = c
			break
	if game_tab != null:
		game_tab.pressed.emit()
		await _settle(tree)
	ss = Nav.host.current as SettingsScreen
	var row := ss.find_child("TextSizes", true, false) as HBoxContainer
	ok += _expect(fails, row != null and row.get_child_count() == 3, "в настройках нет трёх размеров текста")
	var sizes: Array[int] = []
	for i in range(3):
		if row == null:
			break
		(row.get_child(i) as Button).pressed.emit()
		await _settle(tree)
		ss = Nav.host.current as SettingsScreen
		row = ss.find_child("TextSizes", true, false) as HBoxContainer
		var probe: Label = null
		for control: Control in _controls(ss.body):
			if control is Label:
				probe = control
				break
		sizes.append(probe.get_theme_font_size("font_size") if probe != null else 0)
		var on := (row.get_child(i) as Button).theme_type_variation == &"RowOn"
		ok += _expect(fails, Save.text_size == i and on, "размер %d не выбран или не подсвечен" % i)
	ok += _expect(fails, sizes.size() == 3 and sizes[0] < sizes[1] and sizes[1] < sizes[2], "текст не растёт по ступеням: %s" % str(sizes))
	var cf := ConfigFile.new()
	cf.load(Save.SETTINGS_PATH)
	ok += _expect(fails, int(cf.get_value("ui", "text_size", -1)) == 2, "размер текста не сохранился в настройках")
	# реплика в пузыре тоже крупнее
	Save.set_text_size(2)
	Nav.start_match()
	await _settle(tree)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	await _settle(tree)
	var bb := Nav.bubbles
	var said: Bubbles.Bubble = null
	if Nav.field_screen != null and bb.field.size.x > 0.0:
		said = bb.say("Тест", "Проверка размера текста в пузыре.", bb.field.get_center(), false)
	ok += _expect(fails, said != null and said.fsize == ThemeFactory.fs(Bubbles.FONT_SIZE) and said.fsize > Bubbles.FONT_SIZE, "пузыри не крупнее при большом тексте")
	Save.set_text_size(0)
	Nav.ui.theme = ThemeFactory.build()

	# 2. Глаз подозрения: на каждом уровне своё число штрихов
	var cr := Nav.village.crowd
	var bot: Villager = Game.m.alive_bots()[0]
	var f: VillagerFigure = cr.figures[bot.id]
	var strokes: Array[int] = []
	for lvl in range(1, 5):
		f.set_marks(lvl, PackedStringArray(), false)
		f.queue_redraw()
		await _frames(tree, 2)
		strokes.append(f.drawn_strokes)
	ok += _expect(fails, str(strokes) == "[1, 2, 3, 4]", "у глаза не различается число штрихов по уровню: %s" % str(strokes))

	# 3. Улики: у каждой свой силуэт рамки, и рамка правда рисуется
	var shapes := {}
	for b: String in Director.BADGES:
		# силуэт по геометрии: число вершин и габариты рамки
		var pts := VillagerFigure.badge_outline(b, Vector2.ZERO)
		var ext := Rect2(pts[0], Vector2.ZERO)
		for q: Vector2 in pts:
			ext = ext.expand(q)
		var key := "%d:%dx%d" % [pts.size(), roundi(ext.size.x), roundi(ext.size.y)]
		shapes[key] = b
	ok += _expect(fails, shapes.size() == Director.BADGES.size(), "у улик одинаковые силуэты: %s" % str(shapes.keys()))
	var drawn := {}
	for i in range(0, Director.BADGES.size(), 2):
		var pair := PackedStringArray([Director.BADGES[i], Director.BADGES[mini(i + 1, Director.BADGES.size() - 1)]])
		f.set_marks(0, pair, false)
		f.queue_redraw()
		await _frames(tree, 2)
		for k in range(f.drawn_frames.size()):
			drawn[pair[k]] = f.drawn_frames[k]
	var same_ok := true
	for b: String in Director.BADGES:
		if int(drawn.get(b, -1)) != VillagerFigure.badge_outline(b, Vector2.ZERO).size():
			same_ok = false
	ok += _expect(fails, same_ok, "рамки улик рисуются не своим силуэтом: %s" % str(drawn))
	Nav.show_menu()
	await _settle(tree)
	_finish(fails, ok, "доступность", "три размера текста, глаз со штрихами, у каждой улики свой силуэт")


# =============================================================
# Испытание дня (задача 47): одно правило на дату, одна попытка, серия дней, кнопка в меню
# =============================================================
static func daily() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()
	Save.daily_last = ""
	Save.daily_streak = 0
	var today := Challenge.today()

	# 1. Правило — от даты: пять дней подряд дают пять разных правил, одна дата — одно правило и посёлок
	var seen := {}
	for i in range(Challenge.RULES.size()):
		seen[Challenge.rule_for(_shift_date(today, i))] = true
	ok += _expect(fails, seen.size() == Challenge.RULES.size(), "правила не идут по кругу: %s" % str(seen.keys()))
	var m1 := Match.new()
	m1.rule = Challenge.rule_for(today)
	m1.start(Challenge.config(m1.rule), Challenge.seed_for(today))
	var m2 := Match.new()
	m2.rule = Challenge.rule_for(today)
	m2.start(Challenge.config(m2.rule), Challenge.seed_for(today))
	var same := true
	for i in range(m1.villagers.size()):
		if m1.villagers[i].name != m2.villagers[i].name or m1.villagers[i].is_upyr != m2.villagers[i].is_upyr or m1.villagers[i].role != m2.villagers[i].role:
			same = false
	var seeds := {}
	for i in range(400):
		seeds[Challenge.seed_for(_shift_date(today, i))] = true
	ok += _expect(fails, same and seeds.size() == 400, "у одной даты разные посёлки или у разных дат одно зерно (%d разных на 400 дней)" % seeds.size())

	# 2. Каждое правило правда меняет партию
	for rule: String in Challenge.RULES:
		var m := Match.new()
		m.rule = rule
		m.start(Challenge.config(rule), 77)
		m.begin_day()
		m.end_day()
		if m.phase == Match.Phase.VOTE:
			m.apply_vote({} as Dictionary[int, int])
			m.after_vote()
		var upyrs := 0
		for v: Villager in m.villagers:
			if v.is_upyr:
				upyrs += 1
		match rule:
			"no_elder":
				ok += _expect(fails, m.role_holder(Match.Role.ELDER) == null, "в испытании без старожила старожил есть")
			"three_upyr":
				ok += _expect(fails, upyrs == 3, "в испытании трёх упырей их %d" % upyrs)
			_:
				ok += _expect(fails, m.phase == Match.Phase.NIGHT and m.night_event == Challenge.night_event(rule), "«%s»: в первую ночь нет своего события (%d)" % [rule, m.night_event])
	# 3. Баланс каждого правила: люди выигрывают от 25 до 75% партий
	for rule: String in Challenge.RULES:
		var r := balance(Challenge.config(rule), 300, rule)
		print("испытание %s: люди побеждают в %.0f%%" % [rule, 100.0 * r.people_win])
		ok += _expect(fails, r.people_win >= 0.25 and r.people_win <= 0.75, "испытание «%s» вне коридора: людей %.0f%%" % [rule, 100.0 * r.people_win])

	# 4. Кнопка в меню запускает испытание дня
	Nav.show_menu()
	await _settle(tree)
	var menu := Nav.host.current as MenuScreen
	var more_button := menu.find_child("More", true, false) as Button if menu != null else null
	ok += _expect(fails, more_button != null, "в главном меню нет раздела «Ещё»")
	if more_button != null:
		more_button.pressed.emit()
	await _settle(tree)
	var daily_sheet := _sheet(Nav.host.current)
	var db := _find_button(daily_sheet, L.t("daily.title"))
	ok += _expect(fails, db != null, "в разделе «Ещё» нет испытания дня с сегодняшним правилом")
	var win_streak0 := Save.win_streak
	var diff0 := Save.difficulty
	if db != null:
		db.pressed.emit()
	await _settle(tree)
	var daily_started := Game.daily == today and Game.m != null and Game.m.rule == Challenge.rule_for(today)
	ok += _expect(fails, daily_started, "кнопка не начала испытание дня (daily=%s, match=%s, screen=%s)" % [Game.daily, Game.m != null, Nav.host.current.get_class() if Nav.host.current != null else "null"])
	if not daily_started:
		_finish(fails, ok, "испытание дня", "кнопка испытания и сохранение результата")
		return
	ok += _expect(fails, Nav.host.current.find_child("Daily", true, false) != null, "в прологе не сказано про правило дня")
	# 5. Итог сохраняется, лестница сложности не трогается
	var human := not Game.m.player().is_upyr
	Game.m.winner = Match.Team.PEOPLE if human else Match.Team.UPYRI
	Game.m.phase = Match.Phase.MORNING
	Game.m.end_morning()
	await _settle(tree)
	ok += _expect(fails, Save.daily_last == today and Save.daily_won and Save.daily_streak == 1, "итог испытания не сохранился (%s, %s, %d)" % [Save.daily_last, Save.daily_won, Save.daily_streak])
	ok += _expect(fails, Save.win_streak == win_streak0 and Save.offer == "" and Save.difficulty == diff0, "испытание сдвинуло лестницу сложности")
	ok += _expect(fails, Nav.host.current.find_child("Daily", true, false) != null, "на финале нет итога испытания")
	var cf := ConfigFile.new()
	cf.load(Save.SETTINGS_PATH)
	ok += _expect(fails, String(cf.get_value("daily", "last", "")) == today, "итог испытания не записан в файл")
	# 6. Одна попытка: повтор не начинается и не перезаписывает итог
	Nav.show_menu()
	await _settle(tree)
	menu = Nav.host.current as MenuScreen
	more_button = menu.find_child("More", true, false) as Button if menu != null else null
	if more_button != null:
		more_button.pressed.emit()
	await _settle(tree)
	daily_sheet = _sheet(Nav.host.current)
	db = _find_button(daily_sheet, L.t("daily.won"))
	ok += _expect(fails, db != null, "в разделе «Ещё» после испытания не показан его результат")
	ok += _expect(fails, not Nav.start_daily() and not Save.record_daily(today, false) and Save.daily_won, "испытание можно пройти второй раз")
	if daily_sheet != null:
		daily_sheet.close(-1)
	# 7. Серия: вчера сыграл — +1, пропустил день — заново
	Save.daily_last = _shift_date(today, -1)
	Save.daily_streak = 3
	ok += _expect(fails, Save.daily_streak_on(today) == 3, "серия пропала до сегодняшней игры")
	Save.record_daily(today, true)
	ok += _expect(fails, Save.daily_streak == 4, "серия не выросла после вчерашнего (%d)" % Save.daily_streak)
	Save.daily_last = _shift_date(today, -3)
	ok += _expect(fails, Save.daily_streak_on(today) == 0, "серия не прервалась после пропуска")
	Save.record_daily(today, false)
	ok += _expect(fails, Save.daily_streak == 1, "после пропуска серия не началась заново (%d)" % Save.daily_streak)
	Save.daily_last = ""
	Save.daily_streak = 0
	Save.flush()
	Nav.show_menu()
	await _settle(tree)
	_finish(fails, ok, "испытание дня", "правило по дате у всех одно, одна попытка, итог и серия сохраняются, баланс в коридоре")


## Дата со сдвигом на n дней: «2026-10-11» + 1 → «2026-10-12».
static func _shift_date(date: String, n: int) -> String:
	var t := Time.get_unix_time_from_datetime_string(date + "T12:00:00") + n * 86400
	return Time.get_date_string_from_unix_time(t)


# =============================================================
# Косметика (задача 48): фонари и шапки за победы и испытания, только картинка
# =============================================================
static func cosmetics() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()
	var stats0 := Save.stats.duplicate()
	var achievements0 := Save.achievements.duplicate()
	var bonds0: Dictionary[String, int] = Save.anchor_bonds.duplicate()
	Save.stats["wins"] = 0
	Save.daily_wins = 0
	Save.daily_best = 0
	Save.achievements.clear()
	Save.anchor_bonds = {"0": 0, "1": 0, "2": 0}
	Save.lantern = "classic"
	Save.hat = "own"
	Save.brooch = "none"

	# 1. С нуля открыто только своё; закрытое не надевается
	var open0 := Cosmetics.open_ids()
	ok += _expect(fails, open0.size() == 23 and open0.has("lantern:classic") and open0.has("hat:own")
		and open0.has("brooch:seal") and open0.has("avatar:hero") and open0.has("avatar:16"), "с нуля неверный набор: %s" % ", ".join(open0))
	ok += _expect(fails, not Save.wear("lantern", "copper") and Save.lantern == "classic", "закрытый фонарь надевается")
	ok += _expect(fails, not Cosmetics.is_open(Cosmetics.item("hat", "flower")) and Cosmetics.is_open(Cosmetics.item("hat", "flower"), {"bond": 6}), "венок не открывается доверием к постоянным жителям")
	ok += _expect(fails, Cosmetics.is_open(Cosmetics.item("hat", "flower"), {"saved_bond": 1}), "спасение близкого не открывает венок")
	ok += _expect(fails, Cosmetics.is_open(Cosmetics.item("hat", "flower"), {"streak": 5}) and not Cosmetics.is_open(Cosmetics.item("hat", "flower"), {"streak": 4}), "венок, открытый прежней серией из пяти дней, потерян")
	for it: Dictionary in Cosmetics.LANTERNS + Cosmetics.HATS:
		if not it.need.is_empty() and Cosmetics.need_text(it) == "":
			fails.append("у «%s» не написано, как открыть" % it.id)

	# 2. Победа открывает медный фонарь — на финале об этом сказано
	Save.set_difficulty("normal")
	await _finish_match(tree, true)
	ok += _expect(fails, Game.new_items.has("lantern:copper"), "победа не открыла медный фонарь: %s" % ", ".join(Game.new_items))
	ok += _expect(fails, Nav.host.current is EndScreen and Nav.host.current.find_child("NewItems", true, false) != null, "на финале не сказано, что открылось")

	# 3. Шкаф: открытые надеваются, закрытые серые с условием
	Save.stats["wins"] = 3
	Save.daily_wins = 1
	Nav.show_wardrobe()
	await _settle(tree)
	var ws := Nav.host.current as WardrobeScreen
	var lg := ws.find_child("Grid_lantern", true, false) as GridContainer
	var hg := ws.find_child("Grid_hat", true, false) as GridContainer
	var bg := ws.find_child("Grid_brooch", true, false) as GridContainer
	var ag := ws.find_child("Grid_avatar", true, false) as GridContainer
	ok += _expect(fails, lg != null and hg != null and bg != null and ag != null
		and lg.get_child_count() == Cosmetics.LANTERNS.size() and hg.get_child_count() == Cosmetics.HATS.size()
		and bg.get_child_count() == Cosmetics.BROOCHES.size() and ag.get_child_count() == Cosmetics.AVATARS.size(), "в шкафу не все вещи и образы")
	var frost := ws.find_child("lantern_frost", true, false) as Button
	ok += _expect(fails, frost != null and frost.disabled and frost.text.contains(Cosmetics.need_text(Cosmetics.item("lantern", "frost"))), "закрытый фонарь без условия или нажимается")
	(ws.find_child("lantern_paper", true, false) as Button).pressed.emit()
	await _settle(tree)
	ws = Nav.host.current as WardrobeScreen
	(ws.find_child("avatar_1", true, false) as Button).pressed.emit()
	await _settle(tree)
	ws = Nav.host.current as WardrobeScreen
	ok += _expect(fails, Save.avatar_id == "1" and ws.preview.sprite_id == 1
		and (ws.find_child("hat_top_hat", true, false) as Button).disabled,
		"выбранный образ не появился в примерке или несовместимая шапка доступна")
	(ws.find_child("avatar_hero", true, false) as Button).pressed.emit()
	await _settle(tree)
	ws = Nav.host.current as WardrobeScreen
	(ws.find_child("hat_top_hat", true, false) as Button).pressed.emit()
	await _settle(tree)
	ws = Nav.host.current as WardrobeScreen
	(ws.find_child("brooch_sun", true, false) as Button).pressed.emit()
	await _settle(tree)
	ws = Nav.host.current as WardrobeScreen
	ok += _expect(fails, Save.avatar_id == "hero" and Save.lantern == "paper" and Save.hat == "top_hat" and Save.brooch == "sun", "образ или вещи не надеваются (%s, %s, %s, %s)" % [Save.avatar_id, Save.lantern, Save.hat, Save.brooch])
	ok += _expect(fails, ws.preview.look.head == LookDef.Head.TOP_HAT and ws.preview.lantern_id == "paper", "в примерке не видно надетого")
	ok += _expect(fails, (ws.find_child("hat_top_hat", true, false) as Button).theme_type_variation == &"RowOn", "надетая шапка не подсвечена")
	var cf := ConfigFile.new()
	cf.load(Save.SETTINGS_PATH)
	ok += _expect(fails, String(cf.get_value("look", "lantern", "")) == "paper" and String(cf.get_value("look", "hat", "")) == "top_hat" and String(cf.get_value("look", "brooch", "")) == "sun", "выбор не сохранился")

	# 4. В партии твой житель в цилиндре и с бумажным фонарём; у других всё как было
	Nav.start_match()
	await _settle(tree)
	var me: VillagerFigure = Nav.village.crowd.figures[0]
	var style: Dictionary = me.pose_now()[1].get("lantern_style", {})
	ok += _expect(fails, me.look.head == LookDef.Head.TOP_HAT and String(style.get("shape", "")) == "paper" and me.brooch_id == "sun", "на поле житель не в своём (шапка %d, фонарь %s)" % [me.look.head, style.get("shape", "")])
	var other: VillagerFigure = Nav.village.crowd.figures[1]
	ok += _expect(fails, not other.pose_now()[1].has("lantern_style"), "фонарь игрока достался боту")
	# фонарь героя меняет цвет стекла на самой картинке (без наклеек поверх), рост с шапкой тот же
	var base_lantern := Vector2.ZERO
	var heights_ok := true
	for hat: String in ["own", "top_hat", "beret", "straw", "ushanka", "flower", "jester"]:
		me.set_hero_hat(hat)
		var lp := me._hero_lantern_pos()
		if hat == "own":
			base_lantern = lp
		elif absf(lp.y - base_lantern.y) > 7.0:
			heights_ok = false
	ok += _expect(fails, heights_ok, "с шапкой герой другого роста: фонарь в руке съезжает по высоте")
	me.set_hero_hat("own")
	me.set_lantern("frost")
	me.body.queue_redraw()
	await _frames(tree, 2)
	var mat := me._door_rig.material as ShaderMaterial
	var lr := VillagerFigure.lantern_rect(me._hero_texture())
	ok += _expect(fails, mat != null and float(mat.get_shader_parameter("strength")) > 0.5 and lr.size.x > 0.02 and lr.size.x < 0.5,
		"ледяной фонарь не перекрасил фонарь на картинке героя (рамка %s)" % lr)
	me.set_lantern("classic")
	me.body.queue_redraw()
	await _frames(tree, 2)
	ok += _expect(fails, _fx_clear(me), "у обычного фонаря остался перекрас")
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	await _settle(tree)
	var first_resident := Game.m.alive_bots()[0]
	Game.personal_talk(first_resident.id, 0)
	ok += _expect(fails, Game.first_contact and Game.inspection_bonus == 1, "первый разговор не дал третий осмотр")
	Game.personal_talk(first_resident.id, 0)
	ok += _expect(fails, Game.inspection_bonus == 1, "повторный разговор начислил лишний осмотр")

	# 5. На партию не влияет: игра и боты не знают о вещах, итоги прогона те же
	var clean := true
	for path: String in ["res://scripts/core/match.gd", "res://scripts/ai/director.gd", "res://scripts/ai/bot_brain.gd", "res://scripts/core/game_config.gd"]:
		var src := FileAccess.get_file_as_string(path)
		if src.contains("Cosmetics") or src.contains("Save.lantern") or src.contains("Save.hat"):
			clean = false
	ok += _expect(fails, clean, "правила или боты читают косметику")
	var cfg := Difficulty.preset("normal")
	var r1 := balance(cfg, 60)
	Save.lantern = "classic"
	Save.hat = "own"
	Save.brooch = "none"
	var r2 := balance(cfg, 60)
	ok += _expect(fails, r1.people_win == r2.people_win and r1.avg_nights == r2.avg_nights, "косметика меняет исход партий")

	Save.stats = stats0
	Save.daily_wins = 0
	Save.daily_best = 0
	Save.achievements = achievements0
	Save.anchor_bonds = bonds0
	Save.lantern = "classic"
	Save.hat = "own"
	Save.flush()
	Nav.show_menu()
	await _settle(tree)
	_finish(fails, ok, "косметика", "фонари и шапки открываются победами и испытаниями, видны на поле, на исход не влияют")


# =============================================================
# Подстройка ботов (задача 49): проигрываешь подряд — боты поддаются, часто выигрываешь — собираются.
# Ступень сложности при этом не меняется; баланс проверяется на каждой ступени.
# =============================================================
static func adapt() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	var recent0 := Save.recent.duplicate()
	var diff0 := Save.difficulty

	# 1. Когда боты поддаются, а когда собираются
	var cases := [[[1, 0, 0], 0.0], [[1, 0, 0, 0], -0.5], [[0, 0, 0, 0, 0], -1.0], [[1, 0, 1, 0, 1, 0], 0.0],
		[[1, 1, 1, 1, 0, 1, 1, 1, 0, 1], 0.5], [[1, 1, 1, 1, 1], 1.0]]
	for c: Array in cases:
		Save.recent = PackedInt32Array(c[0])
		ok += _expect(fails, is_equal_approx(Save.tune(), float(c[1])), "по итогам %s подстройка %.2f, ждали %.2f" % [str(c[0]), Save.tune(), c[1]])
	# три поражения подряд через настоящую запись итогов; ступень та же
	Save.set_difficulty("normal")
	Save.recent = PackedInt32Array([1, 1])
	for i in range(3):
		Save.record_result(false, false)
	ok += _expect(fails, Save.tune() < 0.0 and Save.difficulty == "normal", "после трёх поражений боты не поддаются или сменилась ступень")
	var cf := ConfigFile.new()
	cf.load(Save.SETTINGS_PATH)
	ok += _expect(fails, String(cf.get_value("game", "recent", "")).ends_with("0,0,0"), "итоги для подстройки не сохраняются")

	# 2. Партия берёт подстройку; испытание дня — нет
	Nav.start_match()
	await _settle(tree)
	ok += _expect(fails, Game.director.tune == Save.tune(), "партия не взяла подстройку")
	Game.start(Challenge.config("fog"), "2026-10-11")
	await _settle(tree)
	ok += _expect(fails, Game.director.tune == 0.0, "испытание дня подстроилось под игрока")

	# 3. Чем именно поддаются: ложь упыря слабее, хозяин-человек ошибается чаще
	var m := Match.new()
	m.start(Difficulty.preset("normal"), 5)
	var d := Director.new()
	d.attach(m)
	m.player().is_upyr = false
	d.tune = -1.0
	var weak := d.lie_weight(Director.W_FAKE)
	d.tune = 1.0
	var strong := d.lie_weight(Director.W_FAKE)
	ok += _expect(fails, weak < Director.W_FAKE and strong > Director.W_FAKE, "ложь упыря не зависит от подстройки (%.2f / %.2f)" % [weak, strong])
	var host: Villager = null
	for v: Villager in m.villagers:
		if not v.is_upyr and not v.is_player:
			host = v
	m.player().is_upyr = true
	d.tune = -1.0
	var n_easy := d.door_noise(host)
	d.tune = 1.0
	var n_hard := d.door_noise(host)
	ok += _expect(fails, n_easy > 0.4 and n_hard < 0.4, "хозяин-человек ошибается у двери одинаково (%.2f / %.2f)" % [n_easy, n_hard])
	# и правда ошибается: из двух гостей пускает подозрительного то чаще, то реже
	var guests: Array[Villager] = []
	for v: Villager in m.villagers:
		if not v.is_player and v != host and guests.size() < 2:
			guests.append(v)
	d.public_susp[guests[0].id] = 0.5
	d.public_susp[guests[1].id] = 0.0
	var wrong := {}
	for t: float in [-1.0, 1.0]:
		d.tune = t
		var n := 0
		for i in range(400):
			var seat := Match.Seat.new()
			seat.house = 0
			seat.host = host
			seat.queue = [guests[0], guests[1]] as Array[Villager]
			var ids := d.host_decide(seat)
			if ids.size() == 1 and ids[0] == guests[0].id:
				n += 1
		wrong[t] = n
	ok += _expect(fails, int(wrong[-1.0]) > int(wrong[1.0]) and int(wrong[-1.0]) > 10, "ошибки у двери не зависят от подстройки (%s)" % str(wrong))

	# 4. Баланс на каждой ступени: поддавки помогают игроку за обе стороны, собранность мешает
	for diff: String in Difficulty.LADDER:
		var cfg := Difficulty.preset(diff)
		var r: Array[Dictionary] = []
		for t: float in [-1.0, 0.0, 1.0]:
			r.append(balance(cfg, 3000, "", t))
		print("%s: человек %.0f / %.0f / %.0f%%, упырь %.0f / %.0f / %.0f%% (поддавки / как есть / собранные)" % [diff,
			100 * r[0].human_win, 100 * r[1].human_win, 100 * r[2].human_win, 100 * r[0].upyr_win, 100 * r[1].upyr_win, 100 * r[2].upyr_win])
		# На соседних настройках остаётся статистический разброс; сравниваем с допуском 2 п.п.
		ok += _expect(fails, r[0].human_win + 0.02 >= r[1].human_win and r[1].human_win + 0.02 >= r[2].human_win and r[0].human_win > r[2].human_win + 0.01,
			"%s: подстройка не меняет шансы игрока-человека" % diff)
		if not cfg.player_always_human:
			# За упыря выпадает меньше ролей: соседние оценки могут различаться на пару пунктов.
			ok += _expect(fails, r[0].upyr_win > r[2].upyr_win + 0.03 and r[0].upyr_win + 0.03 >= r[1].upyr_win and r[1].upyr_win + 0.03 >= r[2].upyr_win, "%s: подстройка не меняет шансы игрока-упыря" % diff)
		# подстройка мягкая: шанс игрока сдвигается не больше чем на 20 пунктов
		for x: Dictionary in [r[0], r[2]]:
			ok += _expect(fails, absf(x.human_win - r[1].human_win) <= 0.2 and absf(x.upyr_win - r[1].upyr_win) <= 0.2, "%s: подстройка слишком резкая" % diff)
		# на обычной и сложной общий баланс остаётся в коридоре 25–75% при любой подстройке
		if diff != "easy":
			for x: Dictionary in r:
				ok += _expect(fails, x.people_win >= 0.25 and x.people_win <= 0.75, "%s: баланс вне коридора при подстройке (%.0f%%)" % [diff, 100 * x.people_win])

	Save.recent = recent0
	Save.set_difficulty(diff0 if Difficulty.PRESETS.has(diff0) else "easy")
	Save.flush()
	Nav.show_menu()
	await _settle(tree)
	_finish(fails, ok, "подстройка ботов", "три поражения — боты поддаются, частые победы — собираются, ступень та же, баланс на каждой ступени в коридоре")


# =============================================================
# Жесты без слов (задача 50): долгое нажатие на жителя — показать пальцем, «верю», «не верю»
# =============================================================
static func gestures() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()
	Save.set_difficulty("normal")
	Nav.start_match()
	await _settle(tree)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	Game._feed_gen += 1
	await _settle(tree)
	var day: DayScreen = Nav.host.current as DayScreen
	var m := Game.m
	var d := Game.director
	var cr := Nav.village.crowd
	var target: Villager = m.alive_bots()[1]
	var tf: VillagerFigure = cr.figures[target.id]
	var at: Vector2 = tf.hit_rect_global().get_center() - day.field_spacer.get_global_rect().position

	# 1. Долгое нажатие открывает жесты, отпускание после него — не тап
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = at
	day._on_field_tap_input(press)
	await tree.create_timer(Screen.HOLD_SEC + 0.15).timeout
	var sheets: Array[Node] = day.find_children("*", "ActionSheet", true, false)
	ok += _expect(fails, sheets.size() == 1 and _all_text(sheets[0]).contains(target.name) and _all_text(sheets[0]).contains(L.t("gest.trust")), "долгое нажатие не открыло жесты")
	var release := press.duplicate() as InputEventMouseButton
	release.pressed = false
	day._on_field_tap_input(release)
	await _frames(tree, 2)
	ok += _expect(fails, day.find_children("*", "ActionSheet", true, false).size() == 1, "отпускание после жеста открыло ещё и обычное меню")
	# короткий тап по-прежнему открывает обычное меню, а не жесты
	if not sheets.is_empty():
		(sheets[0] as ActionSheet).close(-1)
	await _frames(tree, 2)
	var tap := press.duplicate() as InputEventMouseButton
	day._on_field_tap_input(tap)
	day._on_field_tap_input(release)
	await _frames(tree, 3)
	var tap_sheets: Array[Node] = day.find_children("*", "ActionSheet", true, false)
	ok += _expect(fails, tap_sheets.size() == 1 and _all_text(tap_sheets[0]).contains(L.t("day.p_ask")), "короткий тап не открыл обычное меню жителя")
	for sh: Node in tap_sheets:
		(sh as ActionSheet).close(-1)
	# повёл пальцем — не жест
	day._on_field_tap_input(press)
	var drag := InputEventMouseMotion.new()
	drag.position = at + Vector2(60, 0)
	day._on_field_tap_input(drag)
	await tree.create_timer(Screen.HOLD_SEC + 0.15).timeout
	ok += _expect(fails, day.find_children("*", "ActionSheet", true, false).is_empty(), "жест открылся, хотя палец сдвинулся")
	day._on_field_tap_input(release)
	await _frames(tree, 2)
	ok += _expect(fails, day.find_children("*", "ActionSheet", true, false).is_empty(), "отпускание после движения открыло меню")
	for sh: Node in day.find_children("*", "ActionSheet", true, false):
		(sh as ActionSheet).close(-1)
	await _frames(tree, 2)

	# 2. Показать пальцем: ты указываешь, он вздрагивает, посёлок чуть больше его подозревает, он отвечает
	Game.hold(&"test")
	var s0 := d.susp(target.id)
	Nav.handle_intent(Intent.GESTURE, {"kind": "point", "id": target.id}, day)
	await _frames(tree, 2)
	var me: VillagerFigure = cr.figures[0]
	ok += _expect(fails, me.pose_now()[1].get("point", false) and tf.emotion == "shocked", "жест не виден: игрок не показывает пальцем или житель не вздрогнул")
	ok += _expect(fails, is_equal_approx(d.susp(target.id), s0 + Director.GEST_POINT), "палец не добавил подозрений (%.2f → %.2f)" % [s0, d.susp(target.id)])
	ok += _expect(fails, m.chat.back().kind == ChatLine.Kind.SYSTEM and m.chat.back().text.contains(_ru_case("acc", target.name)), "жеста нет в журнале")
	Game.release(&"test")
	var replied := false
	var pointed: Array = []      # реплики с подставленным родом: «[сделал|сделала]» → как сказал бы этот житель
	for tpl: String in Phrases.b("GEST_POINTED") + Voices.lines(target.persona, "GEST_POINTED"):   # общий банк и свой голос
		pointed.append(L.fill(tpl, {"me": target}))
	var wait_until := Time.get_ticks_msec() + 12000   # по часам, а не по кадрам: под нагрузкой кадры идут иначе
	while Time.get_ticks_msec() < wait_until:
		for l: ChatLine in m.chat:
			if l.speaker == target and pointed.has(l.text):
				replied = true
		if replied:
			break
		await tree.process_frame
	ok += _expect(fails, replied, "житель не ответил на палец")
	Game.hold(&"test")
	Nav.handle_intent(Intent.GESTURE, {"kind": "point", "id": target.id}, day)
	ok += _expect(fails, is_equal_approx(d.susp(target.id), s0 + Director.GEST_POINT), "повторный палец снова добавил подозрений")

	# 3. «Верю»: этот житель лучше думает о тебе (охотнее пустит); «не верю»: подозрение и обида
	var friend: Villager = m.alive_bots()[2]
	var v0 := d.view(friend, m.player())
	Nav.handle_intent(Intent.GESTURE, {"kind": "trust", "id": friend.id}, day)
	ok += _expect(fails, d.view(friend, m.player()) < v0 - 0.5, "«верю» не изменило отношение жителя к тебе")
	ok += _expect(fails, (cr.figures[friend.id] as VillagerFigure).emotion == "relieved", "на «верю» житель не ответил лицом")
	var foe: Villager = m.alive_bots()[3]
	var f0 := d.susp(foe.id)
	var g0: float = d.brains[foe.id].grudge.get(0, 0.0)
	Nav.handle_intent(Intent.GESTURE, {"kind": "distrust", "id": foe.id}, day)
	ok += _expect(fails, d.susp(foe.id) > f0 and float(d.brains[foe.id].grudge.get(0, 0.0)) > g0, "«не верю» ничего не изменило")
	var lines := d.gesture("distrust", foe)
	ok += _expect(fails, lines.size() >= 1 and lines[0].speaker == foe, "житель не отвечает на «не верю»")
	Game.release(&"test")
	# 4. Ночью и мёртвым жесты не работают
	Game.m.phase = Match.Phase.VOTE
	var other: Villager = m.alive_bots()[4]
	var s1 := d.susp(other.id)
	Game.gesture("point", other.id)
	ok += _expect(fails, d.susp(other.id) == s1, "жест сработал не днём")
	# 5. Список тянется с любого места, в том числе за кнопку
	ok += await _touch_scroll_check(tree, fails)
	# 6. Дверь: засов тянется вбок и даёт то же, что кнопка
	ok += await _door_gesture_check(tree, fails)
	Nav.show_menu()
	await _settle(tree)
	_finish(fails, ok, "жесты", "долгое нажатие — палец, «верю», «не верю»; видно на поле, есть в журнале, боты отвечают и запоминают; список тянется за кнопку; засов открывает дверь жестом")


## Протяжка по кнопке от левого края до правого на n шагов; возвращает позицию конца.
static func _swipe_right(tree: SceneTree, r: Rect2, fraction: float, release: bool = true) -> void:
	var y := r.get_center().y
	var x0 := r.position.x + 20.0
	var x1 := x0 + (r.size.x - 40.0) * fraction
	_push_mouse(tree, Vector2(x0, y), true, 0)
	await _frames(tree, 1)
	for step in range(1, 7):
		_push_mouse(tree, Vector2(lerpf(x0, x1, float(step) / 6.0), y), null, MOUSE_BUTTON_MASK_LEFT)
		await _frames(tree, 1)
	if release:
		_push_mouse(tree, Vector2(x1, y), false, 0)
		await _frames(tree, 2)


## TASK-071: засов. Отдельная кнопка с засовом: тап нажимает, короткая протяжка возвращается,
## полная нажимает один раз. Потом то же на настоящей двери первой ночи.
static func _door_gesture_check(tree: SceneTree, fails: PackedStringArray) -> int:
	var ok := 0
	var layer := CanvasLayer.new()
	layer.layer = 120
	tree.root.add_child(layer)
	var button := Button.new()
	button.text = "Впустить"
	button.position = Vector2(60, 300)
	button.custom_minimum_size = Vector2(600, 72)
	button.size = Vector2(600, 72)
	layer.add_child(button)
	var bolt := BoltSwipe.new()
	bolt.target = button
	button.add_child(bolt)
	var presses := [0]
	var halves := [0]
	button.pressed.connect(func() -> void: presses[0] += 1)
	bolt.half_way.connect(func() -> void: halves[0] += 1)
	await _frames(tree, 3)
	var r := button.get_global_rect()
	# тап
	_push_mouse(tree, r.get_center(), true, 0)
	_push_mouse(tree, r.get_center(), false, 0)
	await _frames(tree, 2)
	ok += _expect(fails, presses[0] == 1, "тап по засову не нажал кнопку (%d)" % presses[0])
	# короткая протяжка: до трети пути, отпустил, засов вернулся, кнопка не нажата
	await _swipe_right(tree, r, 0.3)
	ok += _expect(fails, presses[0] == 1 and bolt.progress == 0.0 and not bolt.fired and halves[0] == 0,
		"короткая протяжка нажала кнопку или не вернула засов (нажатий %d, путь %.2f)" % [presses[0], bolt.progress])
	# до середины и дальше, но не до конца: вибрация на середине один раз, кнопка не нажата
	await _swipe_right(tree, r, 0.8)
	ok += _expect(fails, presses[0] == 1 and halves[0] == 1 and bolt.progress == 0.0 and not bolt.fired,
		"протяжка на 0,8 пути: нажатий %d, вибраций на середине %d, путь %.2f" % [presses[0], halves[0], bolt.progress])
	# до конца: кнопка нажата один раз, засов закрыт для повторного жеста
	await _swipe_right(tree, r, 1.0)
	ok += _expect(fails, presses[0] == 2 and bolt.fired and halves[0] == 2, "полная протяжка: нажатий %d (нужно 2), дотянут %s" % [presses[0], bolt.fired])
	await _swipe_right(tree, r, 1.0)
	ok += _expect(fails, presses[0] == 2, "дотянутый засов нажал кнопку второй раз")
	# выключенная кнопка: засов не двигается
	bolt.reset()
	button.disabled = true
	await _swipe_right(tree, r, 1.0)
	ok += _expect(fails, presses[0] == 2 and bolt.progress == 0.0 and not bolt.fired, "засов сработал над выключенной кнопкой")
	layer.queue_free()
	await _frames(tree, 2)

	# настоящая дверь первой ночи
	Save.stats["games"] = 0
	Nav.show_menu()
	await _settle(tree)
	Nav.handle_intent(Intent.START, {}, Nav.host.current)
	await _settle(tree)
	var ds := Nav.host.current as DoorScreen
	if ds == null or ds.role != Match.DoorRole.HOST or ds.seat.knockers().is_empty():
		return ok + _expect(fails, false, "не удалось дойти до двери первой ночи для проверки засова (%s)" % [Nav.host.current])
	ok += _expect(fails, ds._bolt != null and ds._bolt.get_parent() == ds._go, "на кнопке «Впустить» нет засова")
	# сцена у реки перекрывает дверь: пропускаем до выбора и выбираем молчание
	for i in range(12):
		var scene := ds.find_child("Scene_a1c1_river", true, false) as ScenePlayer
		if scene == null:
			break
		if scene._in_choice:
			for c: Node in scene.find_children("Choice_*", "Button", true, false):
				if (c as Button).is_visible_in_tree():
					(c as Button).pressed.emit()
					break
		else:
			scene.skip()
		await _settle(tree)
	var who := ds.seat.knockers()[0].id
	var cap := Game.m.config.capacity - 1
	# глазок (TASK-072): протяжка по портрету не осматривает, тап осматривает, повторный тап ничего не добавляет
	var pm := Game.m
	var portrait := ds._portraits[who] as Control
	await _frames(tree, 2)
	var left0 := ds._inspection_left
	var records0 := pm.door_inspections.size()
	var pc := portrait.get_global_rect().get_center()
	var touch_down := InputEventScreenTouch.new()
	touch_down.position = pc
	touch_down.index = 3
	touch_down.pressed = true
	ds._on_peep_input(touch_down, who)
	var touch_drag := InputEventScreenTouch.new()
	touch_drag.position = pc + Vector2(0, 40)
	touch_drag.index = 3
	touch_drag.pressed = false
	ds._on_peep_input(touch_drag, who)
	await _frames(tree, 2)
	ok += _expect(fails, pm.door_inspections.size() == records0 and not ds._inspected.has(who), "протяжка по портрету осмотрела стучащего")
	touch_down.pressed = true
	ds._on_peep_input(touch_down, who)
	var touch_up := InputEventScreenTouch.new()
	touch_up.position = pc
	touch_up.index = 3
	touch_up.pressed = false
	ds._on_peep_input(touch_up, who)
	await _settle(tree)
	ok += _expect(fails, pm.door_inspections.size() == records0 + 1 and ds._inspected.has(who) and ds._inspection_left == left0 - 1,
		"тап по портрету не дал ровно один осмотр (записей %d → %d, попыток %d → %d)" % [records0, pm.door_inspections.size(), left0, ds._inspection_left])
	var gui_events := [0]
	portrait.gui_input.connect(func(_event: InputEvent) -> void: gui_events[0] += 1)
	_push_mouse(tree, pc, null, 0)
	await _frames(tree, 2)
	_push_mouse(tree, pc, true, 0)
	_push_mouse(tree, pc, false, 0)
	await _settle(tree)
	ok += _expect(fails, gui_events[0] >= 2 and pm.door_inspections.size() == records0 + 1,
		"GUI портрета не принял повторный тап мышью (событий %d, записей %d)" % [gui_events[0], pm.door_inspections.size()])
	var vg := portrait.get_node_or_null("Vignette") as Control
	ok += _expect(fails, vg != null and vg.modulate.a > 0.9 and ds._observations[who].visible, "после осмотра нет виньетки или примет")
	_push_mouse(tree, pc, true, 0)
	_push_mouse(tree, pc, false, 0)
	await _frames(tree, 2)
	ok += _expect(fails, pm.door_inspections.size() == records0 + 1 and ds._inspection_left == left0 - 1, "повторный тап по глазку потратил ещё попытку или добавил запись")
	if ds.seat.knockers().size() > 1:
		var second := ds.seat.knockers()[1].id
		ds._inspect_rows[second].pressed.emit()
		await _settle(tree)
		ok += _expect(fails, pm.door_inspections.size() == records0 + 2 and ds._inspection_left == left0 - 2,
			"осмотр кнопкой не дал ровно одну запись (записей %d)" % pm.door_inspections.size())
		var uniq := {}
		for rec: Dictionary in pm.door_inspections:
			uniq["%d_%d" % [int(rec.day), int(rec.villager)]] = true
		ok += _expect(fails, uniq.size() == pm.door_inspections.size(), "в журнале осмотров есть дубли")
	var away := ds._go.get_global_rect()
	await _swipe_right(tree, away, 1.0)
	ok += _expect(fails, Nav.host.current == ds and not ds.is_locked(), "засов открыл дверь, хотя никого не выбрали")
	ds._toggle(who, cap)
	await _frames(tree, 2)
	var got: Array = []
	ds.intent.connect(func(action: StringName, data: Dictionary) -> void: got.append([action, data]))
	await _swipe_right(tree, ds._go.get_global_rect(), 1.0, false)
	await _settle(tree)
	var ids: Array = got[0][1].get("ids", []) if not got.is_empty() else []
	ok += _expect(fails, got.size() == 1 and got[0][0] == Intent.ADMIT and ids.size() == 1 and ids[0] == who,
		"засов не отправил ту же команду, что кнопка: %s" % [got])
	ok += _expect(fails, Nav.host.current is MorningScreen and Campaign.goal_done(Game.m, "admit_night1"),
		"после засова ночь не прошла, как после кнопки (%s)" % [Nav.host.current])
	return ok


## Протяжка за кнопку прокручивает список и не нажимает её; короткое касание нажимает.
static func _touch_scroll_check(tree: SceneTree, fails: PackedStringArray) -> int:
	var ok := 0
	var layer := CanvasLayer.new()
	layer.layer = 120
	tree.root.add_child(layer)
	var scroll := TouchScroll.new()
	scroll.position = Vector2.ZERO
	scroll.size = Vector2(400, 600)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	layer.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(column)
	var presses := [0]
	var buttons: Array[Button] = []
	for i in range(20):
		var b := Button.new()
		b.text = "кнопка %d" % i
		b.custom_minimum_size = Vector2(0, 80)
		b.pressed.connect(func() -> void: presses[0] += 1)
		column.add_child(b)
		buttons.append(b)
	await _frames(tree, 3)
	var inside := buttons[2].get_global_rect().get_center()
	# протяжка за кнопку
	_push_mouse(tree, inside, true, 0)
	for step in range(1, 5):
		_push_mouse(tree, inside + Vector2(0, -35.0 * step), null, MOUSE_BUTTON_MASK_LEFT)
		await _frames(tree, 1)
	_push_mouse(tree, inside + Vector2(0, -140), false, 0)
	await _frames(tree, 2)
	ok += _expect(fails, scroll.scroll_vertical > 60, "протяжка за кнопку не прокрутила список (%d)" % scroll.scroll_vertical)
	ok += _expect(fails, presses[0] == 0, "протяжка за кнопку нажала её")
	var mode := buttons[2].get_draw_mode()
	ok += _expect(fails, mode != BaseButton.DRAW_PRESSED and mode != BaseButton.DRAW_HOVER_PRESSED, "после протяжки кнопка осталась нажатой")
	# короткое касание нажимает
	scroll.scroll_vertical = 0
	await _frames(tree, 2)
	var tap_at := buttons[3].get_global_rect().get_center()
	_push_mouse(tree, tap_at, true, 0)
	var before := scroll.scroll_vertical
	await _frames(tree, 1)
	_push_mouse(tree, tap_at, false, 0)
	await _frames(tree, 2)
	ok += _expect(fails, presses[0] == 1, "короткое касание не нажало кнопку (%d)" % presses[0])
	ok += _expect(fails, scroll.scroll_vertical == before, "короткое касание сдвинуло список (%d → %d)" % [before, scroll.scroll_vertical])
	# протяжка с пустого места между кнопками
	var gap := Vector2(200.0, buttons[0].get_global_rect().end.y + 2.0)
	_push_mouse(tree, gap, true, 0)
	for step in range(1, 5):
		_push_mouse(tree, gap + Vector2(0, -30.0 * step), null, MOUSE_BUTTON_MASK_LEFT)
		await _frames(tree, 1)
	_push_mouse(tree, gap + Vector2(0, -120), false, 0)
	await _frames(tree, 2)
	ok += _expect(fails, scroll.scroll_vertical > 50 and presses[0] == 1, "протяжка с пустого места не прокрутила список (%d)" % scroll.scroll_vertical)
	layer.queue_free()
	await _frames(tree, 2)
	return ok


## Мышиное событие в координатах вьюпорта: pressed = true/false для кнопки, null для движения.
static func _push_mouse(tree: SceneTree, at: Vector2, pressed: Variant, mask: int) -> void:
	var ev: InputEvent
	if pressed == null:
		var motion := InputEventMouseMotion.new()
		motion.position = at
		motion.global_position = at
		motion.button_mask = mask as MouseButtonMask
		ev = motion
	else:
		var button := InputEventMouseButton.new()
		button.position = at
		button.global_position = at
		button.button_index = MOUSE_BUTTON_LEFT
		button.pressed = bool(pressed)
		button.button_mask = (MOUSE_BUTTON_MASK_LEFT if bool(pressed) else 0) as MouseButtonMask
		ev = button
	tree.root.push_input(ev, true)


static func _solo_variation_check() -> bool:
	for previous_map: String in Campaign.SOLO_MAP_IDS:
		var next_map := Campaign.solo_map(previous_map)
		if next_map == previous_map or not Campaign.MAPS.has(next_map) or not ResourceLoader.exists(Campaign.MAPS[next_map]):
			return false
	var saved_name := Save.player_name
	Save.player_name = ""
	var cfg := (load("res://config/balance_7.tres") as GameConfig).duplicate() as GameConfig
	cfg.players = 7
	var rosters: Dictionary[String, bool] = {}
	var names_seen: Dictionary[String, bool] = {}
	var motives: Dictionary[String, bool] = {}
	var voices: Dictionary[String, bool] = {}
	var couples: Dictionary[String, bool] = {}
	var bonds: Dictionary[String, bool] = {}
	var ok := true
	for seed_i in range(24):
		var sample := Match.new()
		sample.start(cfg, 19000 + seed_i)
		var local_ids: Dictionary[int, bool] = {}
		var local_names: Dictionary[String, bool] = {}
		var local_motives: Dictionary[int, bool] = {}
		var local_bonds: Dictionary[String, bool] = {}
		var ids: PackedStringArray = []
		for v: Villager in sample.alive_bots():
			ok = ok and not local_ids.has(v.story_id) and v.age == SocialContent.story_age(v.story_id)
			local_ids[v.story_id] = true
			ids.append(str(v.story_id))
			var name_key := v.name.to_lower()
			ok = ok and not name_key.is_empty() and not local_names.has(name_key)
			local_names[name_key] = true
			names_seen[name_key] = true
			ok = ok and v.motive_id >= 0 and v.motive_id < SocialContent.solo_motive_count() and not local_motives.has(v.motive_id)
			local_motives[v.motive_id] = true
			motives["%d:%d" % [v.story_id, v.motive_id]] = true
			var motive_line := SocialContent.motive_text(v)
			ok = ok and not motive_line.is_empty() and SocialContent.story(v.story_id, v).contains(motive_line)
			voices["%d:%d" % [v.story_id, v.persona]] = true
			if v.partner_id >= 0 and v.id < v.partner_id:
				couples["%d-%d" % [v.story_id, sample.get_villager(v.partner_id).story_id]] = true
			if v.tie_id >= 0 and v.id < v.tie_id and SocialContent.has_solo_bond(v.tie_kind):
				ok = ok and not local_bonds.has(v.tie_kind)
				local_bonds[v.tie_kind] = true
				bonds["%d-%d:%s" % [v.story_id, sample.get_villager(v.tie_id).story_id, v.tie_kind]] = true
		rosters[",".join(ids)] = true
	var first := Match.new()
	var second := Match.new()
	first.start(cfg, 19991)
	second.start(cfg, 19991)
	for i in range(first.villagers.size()):
		var a: Villager = first.villagers[i]
		var b: Villager = second.villagers[i]
		ok = ok and a.name == b.name and a.story_id == b.story_id and a.motive_id == b.motive_id and a.persona == b.persona and a.partner_id == b.partner_id and a.tie_id == b.tie_id and a.tie_kind == b.tie_kind
	Save.player_name = saved_name
	return ok and rosters.size() >= 8 and names_seen.size() >= 16 and motives.size() >= 12 and voices.size() >= 18 and couples.size() >= 3 and bonds.size() >= 3


## База устройств, масштабирование, safe area и геометрия оконного симулятора.
static func display() -> void:
	var fails: PackedStringArray = []
	var checks := 0
	var profiles := DeviceDB.profiles()
	var model_map := DeviceDB.model_map()
	checks += _expect(fails, profiles.size() >= 100, "в базе меньше 100 групп разрешений")
	checks += _expect(fails, model_map.size() == DeviceDB.model_count() and model_map.size() >= 180,
		"словарь неполный или в нём повторяются названия моделей (%d/%d)" % [model_map.size(), DeviceDB.model_count()])
	var categories: Dictionary = {}
	for profile: Dictionary in profiles:
		categories[profile.category] = true
		var size := Vector2i(profile.width, profile.height)
		var scale := ResolutionManager.scale_for(size, int(profile.ppi))
		checks += _expect(fails, scale >= ResolutionManager.MIN_UI_SCALE and scale <= ResolutionManager.MAX_UI_SCALE,
			"масштаб вне допустимого диапазона для %s" % String(profile.models[0]))
		var rotated := ResolutionManager.scale_for(Vector2i(size.y, size.x), int(profile.ppi))
		checks += _expect(fails, is_equal_approx(scale, rotated), "смена ориентации изменила масштаб профиля %s" % String(profile.models[0]))
		# экран в единицах интерфейса (портрет): не уже 440 и не ниже 780, иначе экраны не помещаются
		var pw := float(mini(size.x, size.y))
		var ph := float(maxi(size.x, size.y))
		var units_per_px := 1.0 / (minf(pw / 720.0, ph / 1280.0) * scale)
		checks += _expect(fails, pw * units_per_px >= 440.0 and ph * units_per_px >= 780.0,
			"экран %s в единицах интерфейса %dx%d: уже 440 или ниже 780" % [String(profile.models[0]), int(pw * units_per_px), int(ph * units_per_px)])
		var preview := ResolutionManager.preview_window_size(size, Vector2i(1440, 900))
		var aspect_error := absf(float(preview.x) / float(preview.y) - float(size.x) / float(size.y))
		checks += _expect(fails, aspect_error < 0.01 and preview.x <= 760 and preview.y <= 960,
			"симулятор исказил пропорции %s" % String(profile.models[0]))
	for category: StringName in [DeviceDB.PHONE_COMPACT, DeviceDB.PHONE_STANDARD,
		DeviceDB.PHONE_ULTRA_HIGH_RES, DeviceDB.FOLDABLE_INNER, DeviceDB.TABLET_COMPACT,
		DeviceDB.TABLET_STANDARD, DeviceDB.TABLET_PRO_LARGE]:
		checks += _expect(fails, categories.has(category), "нет категории %s" % String(category))
	for model: String in ["Samsung Galaxy Z Flip 1", "Samsung Galaxy Z Flip 7", "Motorola Razr 50 Ultra"]:
		var foldable := DeviceDB.profile_for_model(model)
		checks += _expect(fails, foldable.get("category", &"") == DeviceDB.FOLDABLE_INNER,
			"складной экран %s не отнесён к FOLDABLE_INNER" % model)
	var iphone := DeviceDB.profile_for_model("apple iphone 17 pro max")
	checks += _expect(fails, int(iphone.get("width", 0)) == 1320 and int(iphone.get("height", 0)) == 2868 and int(iphone.get("ppi", 0)) == 460,
		"поиск профиля по имени не вернул iPhone 17 Pro Max")
	var ipad := DeviceDB.profile_for_resolution(Vector2i(1536, 2048), 320)
	checks += _expect(fails, ipad.get("category", &"") == DeviceDB.TABLET_COMPACT and int(ipad.get("ppi", 0)) == 326,
		"одинаковое разрешение iPad не разрешило совпадение по DPI")
	var landscape := DeviceDB.profile_for_resolution(Vector2i(2732, 2048), 264)
	checks += _expect(fails, landscape.get("category", &"") == DeviceDB.TABLET_PRO_LARGE and bool(landscape.get("rotated", false)),
		"поиск повернутого планшета не нашёл iPad Pro")
	var notch: Array[Rect2] = [Rect2(Vector2(420, 0), Vector2(240, 48))]
	var android_safe := ResolutionManager.safe_insets_for(&"android", Vector2(720, 1600),
		Vector2(1080, 2400), Vector2(1080, 2400), Rect2(), notch)
	checks += _expect(fails, is_equal_approx(android_safe.y, 32.0), "safe area Android не пересчитала верхний вырез")
	var android_system_safe := ResolutionManager.safe_insets_for(&"android", Vector2(720, 1600),
		Vector2(1080, 2400), Vector2(1080, 2400), Rect2(Vector2(0, 42), Vector2(1080, 2298)), notch)
	checks += _expect(fails, is_equal_approx(android_system_safe.y, 32.0)
		and is_equal_approx(android_system_safe.w, 40.0), "safe area Android не объединила вырез и системную панель")
	var ios_safe := ResolutionManager.safe_insets_for(&"ios", Vector2(720, 1600),
		Vector2(1080, 2400), Vector2(1080, 2400), Rect2(Vector2(0, 60), Vector2(1080, 2290)))
	checks += _expect(fails, absf(ios_safe.y - 40.0) < 0.01 and absf(ios_safe.w - 33.3333) < 0.01,
		"safe area iOS не рассчитала верхний и нижний отступы")
	var frame := MarginContainer.new()
	ResolutionManager.apply_safe_area(frame, Vector4(11, 22, 33, 44))
	checks += _expect(fails, frame.has_theme_constant_override("margin_left")
		and frame.get_theme_constant("margin_left") == 11
		and frame.has_theme_constant_override("margin_bottom")
		and frame.get_theme_constant("margin_bottom") == 44, "менеджер не применил поля к MarginContainer")
	frame.free()
	checks += _expect(fails, is_equal_approx(ResolutionManager.render_scale_for(Vector2i(1440, 3200)), 0.85),
		"экран QHD+ не снизил 3D-буфер до 0.85")
	checks += _expect(fails, is_equal_approx(ResolutionManager.render_scale_for(Vector2i(2136, 3200)), 0.75),
		"тяжёлый планшет не снизил 3D-буфер до 0.75")
	checks += _expect(fails, is_equal_approx(ResolutionManager.render_scale_for(Vector2i(1080, 2400)), 1.0),
		"обычный смартфон без причины снизил 3D-буфер")
	var simulator: CanvasLayer = preload("res://scripts/ui/resolution_simulator.gd").new()
	simulator.set("manager", ResolutionManager)
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child.call_deferred(simulator)
	await tree.process_frame
	var picker := simulator.get("_picker") as OptionButton
	var listed_models: Dictionary = {}
	if picker != null:
		for index in range(1, picker.item_count):
			listed_models[String(picker.get_item_metadata(index))] = true
	checks += _expect(fails, picker != null and picker.item_count == model_map.size() + 1
		and listed_models.size() == model_map.size(), "симулятор не вывел все модели из базы")
	simulator.queue_free()
	await tree.process_frame
	print("=== экранные профили: %d моделей, %d групп, %d проверок ===" % [model_map.size(), profiles.size(), checks])
	_finish(fails, checks, "экраны устройств", "масштаб, разворот, safe area и симулятор проверены")


## Пропускает сцену первой ночи, если она закрыла дверь.
static func _skip_door_scenes(tree: SceneTree, ds: DoorScreen) -> void:
	for i in range(12):
		var scene := ds.find_child("Scene_a1c1_river", true, false) as ScenePlayer
		if scene == null:
			return
		if scene._in_choice:
			for c: Node in scene.find_children("Choice_*", "Button", true, false):
				if (c as Button).is_visible_in_tree():
					(c as Button).pressed.emit()
					break
		else:
			scene.skip()
		await _settle(tree)


## Ведёт партию до двери, где хозяин игрок и есть стучащие. null, если партия закончилась раньше.
static func _to_host_door(tree: SceneTree) -> DoorScreen:
	for guard in range(80):
		await _settle(tree)
		if Game.m.phase == Match.Phase.OVER:
			return null
		var s: Screen = Nav.host.current
		if Game.m.phase == Match.Phase.DOOR and s is DoorScreen and (s as DoorScreen).role == Match.DoorRole.HOST \
				and not (s as DoorScreen).seat.knockers().is_empty():
			await _skip_door_scenes(tree, s as DoorScreen)
			return s as DoorScreen
		await _layout_step("свеча", PackedStringArray())
	return null


## TASK-073: свеча у двери. Числа без касания прежние, ярче даёт приметы не реже, давление есть только при
## отказанном упыре, тап по кнопке-свече ходит по кругу и обновляет фон и приметы, на новой ночи свеча обычная.
static func candle() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()
	Save.set_difficulty("normal")

	# 1. Таблицы: обычная свеча равна прежним числам, ярче не хуже, тусклее не лучше
	var tc: Array[float] = Match.CANDLE_TELL_CREATURE
	var th: Array[float] = Match.CANDLE_TELL_HUMAN
	ok += _expect(fails, tc.size() == 3 and th.size() == 3 and is_equal_approx(tc[1], 0.58) and is_equal_approx(th[1], 0.23),
		"обычная свеча не равна прежним 58% и 23%")
	ok += _expect(fails, tc[0] < tc[1] and tc[1] < tc[2] and th[0] < th[1] and th[1] < th[2], "шанс приметы не растёт с яркостью свечи")
	ok += _expect(fails, tc[2] > th[2] and tc[0] > th[0], "при любой свече упырь заметен чаще человека")

	Nav.start_match()
	await _settle(tree)
	var ds := await _to_host_door(tree)
	if ds == null:
		_finish(fails + PackedStringArray(["не удалось дойти до двери хозяина"]), ok, "Свеча у двери", "")
		return
	var m := Game.m
	var seat := ds.seat
	ok += _expect(fails, m.candle == 0 and m.candle_for(seat) == 0, "ночь началась не с обычной свечи (%d)" % m.candle)
	var btn := ds.find_child("Candle", true, false) as CandleToggle
	ok += _expect(fails, btn != null and btn.level == 0 and btn.size.x >= ThemeFactory.TOUCH * 0.99 and btn.size.y >= ThemeFactory.TOUCH * 0.99,
		"в шапке двери нет кнопки-свечи нужного размера")

	# 2. Приметы: без касания как раньше, яркая не реже обычной, обычная не реже тусклой
	var human: Villager = null
	var ghoul: Villager = null
	for v: Villager in m.villagers:
		if v.is_player:
			continue
		if human == null:
			human = v
		elif ghoul == null:
			ghoul = v
	var keep_human := human.is_upyr
	var keep_ghoul := ghoul.is_upyr
	var keep_day := m.day
	var keep_mimic := seat.mimic
	seat.mimic = null
	human.is_upyr = false
	ghoul.is_upyr = true
	var counts := {}
	var same_as_old := true
	for lvl in range(-1, 2):
		m.set_candle(lvl)
		var ch := 0
		var cg := 0
		for day in range(1, 301):
			m.day = day
			var tell_h := m.door_sign_for(human, seat) != &"ordinary"
			var tell_g := m.door_sign_for(ghoul, seat) != &"ordinary"
			ch += 1 if tell_h else 0
			cg += 1 if tell_g else 0
			if lvl == 0:
				var dh := RandomNumberGenerator.new()
				dh.seed = hash("door-sign:%d:%d:%d:%d" % [day, human.id, seat.house, m.case_id])
				var dg := RandomNumberGenerator.new()
				dg.seed = hash("door-sign:%d:%d:%d:%d" % [day, ghoul.id, seat.house, m.case_id])
				if tell_h != (dh.randf() < 0.23) or tell_g != (dg.randf() < 0.58):
					same_as_old = false
		counts[lvl] = [ch, cg]
	ok += _expect(fails, same_as_old, "при обычной свече приметы разошлись с прежней формулой")
	ok += _expect(fails, counts[-1][1] <= counts[0][1] and counts[0][1] <= counts[1][1] and counts[-1][1] < counts[1][1],
		"приметы упыря не растут с яркостью: %s" % str(counts))
	ok += _expect(fails, counts[-1][0] <= counts[0][0] and counts[0][0] <= counts[1][0] and counts[-1][0] < counts[1][0],
		"приметы человека не растут с яркостью: %s" % str(counts))
	m.day = keep_day
	m.set_candle(0)

	# 3. Давление: только при отказанном упыре, знак по свече
	var keep_queue: Array[Villager] = seat.queue.duplicate()
	var keep_admitted: Array[Villager] = seat.admitted.duplicate()
	seat.queue.assign([ghoul])
	seat.admitted.clear()
	var presses := []
	for lvl in range(-1, 2):
		m.set_candle(lvl)
		presses.append(m.candle_press(seat))
	ok += _expect(fails, is_equal_approx(presses[0], -Match.CANDLE_PRESS) and presses[1] == 0.0 and is_equal_approx(presses[2], Match.CANDLE_PRESS),
		"давление отказанного упыря не по свече: %s" % str(presses))
	seat.admitted.assign([ghoul])
	m.set_candle(1)
	ok += _expect(fails, m.candle_press(seat) == 0.0, "давление есть, хотя упыря впустили")
	seat.queue.assign([human])
	seat.admitted.clear()
	ok += _expect(fails, m.candle_press(seat) == 0.0, "давление есть, хотя отказали человеку")
	var base := m.alone_death_chance(seat.house, 0.3)
	ok += _expect(fails, is_equal_approx(m.alone_death_chance(seat.house, 0.3, 0.1), minf(base + 0.1, 0.95))
		and is_equal_approx(m.alone_death_chance(seat.house, 0.3, -0.1), maxf(base - 0.1, 0.0)) and m.alone_death_chance(seat.house, 0.9, 0.5) <= 0.95,
		"давление неверно складывается с шансом беды в доме")
	seat.queue.assign(keep_queue)
	seat.admitted.assign(keep_admitted)
	seat.mimic = keep_mimic
	human.is_upyr = keep_human
	ghoul.is_upyr = keep_ghoul
	m.set_candle(0)
	ok += _expect(fails, m.candle_for(null) == 0, "свеча считается у несуществующей двери")

	# 4. Кнопка: круг обычная, ярче, тусклее, обычная; фон и приметы следуют за свечой
	var expect := [1, -1, 0]
	var fig_ok := true
	for want: int in expect:
		btn.pressed.emit()
		await _frames(tree, 2)
		ok += _expect(fails, m.candle == want and btn.level == want and Nav.atmos._candle._level == want,
			"после тапа по свече ждали %d, в матче %d, на кнопке %d, в комнате %d" % [want, m.candle, btn.level, Nav.atmos._candle._level])
		for g: Villager in seat.knockers():
			var fig: VillagerFigure = ds._visitor_figures.get(g.id)
			if is_instance_valid(fig) and fig.door_tell != m.door_sign_for(g, seat):
				fig_ok = false
	ok += _expect(fails, fig_ok, "приметы на портретах не пересчитались после тапа по свече")

	# 5. Осмотр идёт по текущей свече, записанная примета потом не меняется
	btn.pressed.emit()
	await _frames(tree, 2)
	var who := seat.knockers()[0]
	var expected_tell := m.door_sign_for(who, seat)
	var records0 := m.door_inspections.size()
	ds._inspect(who.id)
	await _settle(tree)
	var got := &""
	for rec: Dictionary in m.door_inspections:
		if int(rec.villager) == who.id and int(rec.day) == m.day:
			got = StringName(rec.tell)
	ok += _expect(fails, m.door_inspections.size() == records0 + 1 and got == expected_tell,
		"осмотр при яркой свече записал «%s», ждали «%s»" % [got, expected_tell])
	btn.pressed.emit()
	await _frames(tree, 2)
	var fixed_tell := &""
	for rec2: Dictionary in m.door_inspections:
		if int(rec2.villager) == who.id and int(rec2.day) == m.day:
			fixed_tell = StringName(rec2.tell)
	ok += _expect(fails, fixed_tell == got, "записанная примета изменилась после тапа по свече")

	# 6. Новая ночь начинается с обычной свечи
	m.set_candle(1)
	var night0 := m.day
	Nav.handle_intent(Intent.ADMIT, {"ids": [] as Array[int]}, ds)
	var ds2 := await _to_host_door(tree)
	if ds2 != null and Game.m.day > night0:
		var btn2 := ds2.find_child("Candle", true, false) as CandleToggle
		ok += _expect(fails, Game.m.candle == 0 and btn2 != null and btn2.level == 0 and Nav.atmos._candle._level == 0,
			"на новой ночи свеча не вернулась к обычной (в матче %d)" % Game.m.candle)
	else:
		ok += 1
	_finish(fails, ok, "Свеча у двери", "свеча меняет приметы и давление по таблице, без касания числа прежние")


## TASK-075: вибрация тремя ступенями. Сила идёт только через Juice.haptic, ступень сохраняется,
## старый файл с «да/нет» читается, выключатель из старого кода не теряет выбранную ступень.
static func haptics() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	# 1. Таблица силы
	for kind: int in Juice.HAPTIC_SPEC.keys():
		var strong := Juice.haptic_spec(kind, 2)
		var weak := Juice.haptic_spec(kind, 1)
		var off := Juice.haptic_spec(kind, 0)
		ok += _expect(fails, off == Vector2.ZERO and strong == Juice.HAPTIC_SPEC[kind] and weak.x >= float(Juice.WEAK_MIN_MS)
			and weak.x <= strong.x and weak.y < strong.y and weak.y > 0.0,
			"сила вибрации %s не по ступеням: выкл %s, слабая %s, сильная %s" % [Juice.Haptic.keys()[kind], off, weak, strong])
	# 2. Прямых вызовов вибрации вне juice.gd нет
	var direct := PackedStringArray()
	_scan_for(direct, "res://scripts", "vibrate_handheld", ["res://scripts/autoload/juice.gd", "res://scripts/tests"])
	ok += _expect(fails, direct.is_empty(), "прямая вибрация вне juice.gd: %s" % ", ".join(direct))
	# 3. Старый файл настроек и новый
	var cf := ConfigFile.new()
	cf.set_value("ui", "haptics", false)
	var from_off := Save.haptic_level_from(cf)
	cf.set_value("ui", "haptics", true)
	var from_on := Save.haptic_level_from(cf)
	cf.set_value("ui", "haptic_level", 1)
	var from_weak := Save.haptic_level_from(cf)
	cf.set_value("ui", "haptic_level", 9)
	var from_junk := Save.haptic_level_from(cf)
	ok += _expect(fails, from_off == 0 and from_on == 2 and from_weak == 1 and from_junk == 2,
		"чтение ступени из файла: выкл %d, вкл %d, слабая %d, мусор %d" % [from_off, from_on, from_weak, from_junk])
	# 4. Настройки: три кнопки, ступень доходит до Juice и в файл
	var keep := Save.haptic_level
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()
	Nav.show_settings()
	await _settle(tree)
	var tab: Button = null
	for c: Control in _controls(Nav.host.current):
		if c is Button and c.name == "Tab_controls":
			tab = c
			break
	if tab != null:
		tab.pressed.emit()
		await _settle(tree)
	var row := Nav.host.current.find_child("HapticLevels", true, false) as HBoxContainer
	ok += _expect(fails, row != null and row.get_child_count() == 3, "в настройках нет трёх ступеней вибрации")
	if row != null:
		for i in [1, 0, 2]:
			(row.get_child(i) as Button).pressed.emit()
			await _frames(tree, 2)
			var file := ConfigFile.new()
			file.load(Save.SETTINGS_PATH)
			var lit := -1
			for k in range(3):
				if (row.get_child(k) as Button).theme_type_variation == &"RowOn":
					lit = k
			ok += _expect(fails, Save.haptic_level == i and Juice.haptic_level == i and Save.haptics == (i > 0) and lit == i and int(file.get_value("ui", "haptic_level", -1)) == i,
				"ступень %d: Save %d, Juice %d, подсвечена %d, в файле %s" % [i, Save.haptic_level, Juice.haptic_level, lit, str(file.get_value("ui", "haptic_level", -1))])
	# 5. Старый выключатель помнит ступень
	Save.set_haptic_level(1)
	Save.haptics = false
	var after_off := Save.haptic_level
	Save.haptics = true
	ok += _expect(fails, after_off == 0 and Save.haptic_level == 1 and Juice.haptic_level == 1, "выключатель потерял слабую ступень (%d, потом %d)" % [after_off, Save.haptic_level])
	Save.set_haptic_level(keep)
	_finish(fails, ok, "Вибрация", "три ступени, сила только через Juice, настройки и файл согласованы")


static func _scan_for(out: PackedStringArray, dir: String, needle: String, skip: Array) -> void:
	for sub in DirAccess.get_directories_at(dir):
		var path := dir + "/" + sub
		if not skip.has(path):
			_scan_for(out, path, needle, skip)
	for f in DirAccess.get_files_at(dir):
		var fp := dir + "/" + f
		if f.ends_with(".gd") and not skip.has(fp) and FileAccess.get_file_as_string(fp).contains(needle):
			out.append(fp)


## TASK-076: живые портреты. Дыхание, дрожь, наклон, затемнение лжеца, моргание по второй картинке.
static func portraits() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.5, 0.5, 0.5, 1.0))
	var open_tex := ImageTexture.create_from_image(img)
	var shut := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	shut.fill(Color(0.2, 0.2, 0.2, 1.0))
	var shut_tex := ImageTexture.create_from_image(shut)
	var holder := Control.new()
	holder.size = Vector2(200, 200)
	tree.root.add_child(holder)
	var p := LivingPortrait.new()
	p.texture = open_tex
	p.size = Vector2(70, 128)
	holder.add_child(p)
	await _frames(tree, 2)
	p.active = false

	# 1. Дыхание: до 2% по размеру, период от 3 до 4 с
	var dev_x := 0.0
	var dev_y := 0.0
	var ups: Array[float] = []
	var prev := 0.0
	for i in range(0, 1201):
		var t := float(i) * 0.01
		p.pose(t)
		dev_x = maxf(dev_x, absf(p.scale.x - 1.0))
		dev_y = maxf(dev_y, absf(p.scale.y - 1.0))
		var cur := p.scale.y - 1.0
		if i > 0 and prev < 0.0 and cur >= 0.0:
			ups.append(t)
		prev = cur
	ok += _expect(fails, dev_x > 0.004 and dev_x <= 0.02 and dev_y > 0.004 and dev_y <= 0.02, "глубина дыхания %.3f / %.3f вне 0,4–2%%" % [dev_x, dev_y])
	ok += _expect(fails, ups.size() >= 2 and ups[1] - ups[0] >= 3.0 and ups[1] - ups[0] <= 4.0, "период дыхания %s вне 3–4 с" % str(ups))

	# 2. Дрожь при страхе: до 2 px, слабый страх слабее, в других состояниях нет
	var shake := {}
	for level: float in [0.0, 0.5, 1.0]:
		p.state = "fear"
		p.intensity = level
		var mx := 0.0
		for i in range(0, 400):
			p.pose(float(i) * 0.01)
			mx = maxf(mx, absf(p.position.x))
		shake[level] = mx
	ok += _expect(fails, shake[1.0] <= LivingPortrait.SHAKE_MAX + 0.001 and shake[1.0] > 1.6 and shake[0.0] < shake[0.5] and shake[0.5] < shake[1.0] and shake[0.0] > 0.3,
		"дрожь по силе страха не растёт или выше 2 px: %s" % str(shake))
	p.state = "hope"
	var calm := 0.0
	for i in range(0, 200):
		p.pose(float(i) * 0.01)
		calm = maxf(calm, absf(p.position.x))
	ok += _expect(fails, calm < 0.001, "без страха портрет дрожит: %.3f" % calm)
	# контейнер сдвинул портрет: основа берётся от него
	p.state = "fear"
	p.intensity = 1.0
	p.position.x = 30.0
	p.pose(0.3)
	p.pose(0.4)
	ok += _expect(fails, absf(p.position.x - 30.0) <= 2.01, "дрожь сбила положение от контейнера (%.2f)" % p.position.x)

	# 3. Наклон при горе и отчаянии
	var tilts := {}
	for s: String in ["grief", "despair", "fear", ""]:
		p.state = s
		p.pose(1.0)
		tilts[s] = p.rotation
	ok += _expect(fails, tilts["grief"] < -0.01 and tilts["despair"] < -0.01 and tilts["fear"] == 0.0 and tilts[""] == 0.0, "наклон по состояниям не тот: %s" % str(tilts))

	# 4. Затемнение лжеца
	p.lying = true
	var dark := p.self_modulate
	p.lying = false
	ok += _expect(fails, dark.r < 0.9 and dark.g < 0.9 and p.self_modulate == Color.WHITE, "лжец не темнее остальных (%s)" % str(dark))

	# 5. Моргание: без второй картинки нет, с ней глаза закрываются и открываются
	p.blink_now()
	ok += _expect(fails, not p.is_blinking() and p.texture == open_tex, "портрет без второй картинки моргнул")
	p.blink_texture = shut_tex
	p.blink_now()
	ok += _expect(fails, p.is_blinking() and p.texture == shut_tex, "моргание не закрыло глаза")
	p.active = true
	p._tick_blink(LivingPortrait.BLINK_LEN + 0.05)
	ok += _expect(fails, not p.is_blinking() and p.texture == open_tex, "после моргания глаза не открылись")
	var gaps: Array[float] = []
	for i in range(30):
		p.blink_now()
		gaps.append(p._blink_in)
		p._tick_blink(LivingPortrait.BLINK_LEN + 0.05)
	ok += _expect(fails, gaps.min() >= LivingPortrait.BLINK_GAP.x - 0.001 and gaps.max() <= LivingPortrait.BLINK_GAP.y + 0.001 and gaps.max() - gaps.min() > 0.3,
		"паузы между морганиями вне 3–6 с или одинаковые: %.2f…%.2f" % [gaps.min(), gaps.max()])
	holder.queue_free()

	# 6. Привязка к партии: чувство, ложь, картинка с закрытыми глазами
	Nav.start_match()
	await _settle(tree)
	var m := Game.m
	var bot: Villager = m.alive_bots()[0]
	var plain := W.portrait(bot) as LivingPortrait
	ok += _expect(fails, plain != null and not plain.lying, "у жителя без улик портрет затемнён")
	Game.director.evidence[bot.id] = {"liar": 1}
	var liar := W.portrait(bot) as LivingPortrait
	ok += _expect(fails, liar.lying and liar.self_modulate.r < 0.9, "уличённый во лжи не затемнён на портрете")
	Game.director.evidence.erase(bot.id)
	m.feelings.set_f(bot.id, Feelings.F.FEAR, 0.9)
	var scared := W.portrait(bot) as LivingPortrait
	ok += _expect(fails, scared.state == "fear" and absf(scared.intensity - 0.9) < 0.01, "страх не дошёл до портрета (%s, %.2f)" % [scared.state, scared.intensity])
	var player_pic := W.portrait(m.player()) as LivingPortrait
	ok += _expect(fails, not player_pic.lying and player_pic.blink_texture == null, "у героя не должно быть лжи и моргания по картинке жителя")
	ok += _expect(fails, VillagerFigure.blink_tex(99999) == null, "для несуществующего жителя нашлась картинка моргания")
	for node: Control in [plain, liar, scared, player_pic]:
		node.free()
	_finish(fails, ok, "Живые портреты", "дыхание 3–4 с до 2%, дрожь до 2 px, наклон, лжец темнее, моргание по картинке")


## TASK-077: ночное напряжение. Виньетка сужается с ночью, тень раз за ночь, ветка раз за главу,
## свеча мигает чаще перед упырём, и ничто из этого не трогает очередь и правила ночи.
static func tension() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()
	Save.set_difficulty("normal")

	# 1. Виньетка: чем позже ночь, тем темнее и ближе к середине
	var alphas: Array[float] = []
	var edges: Array[float] = []
	for d in range(1, 9):
		Nav.atmos.set_tension(d)
		alphas.append(Nav.atmos.tension_alpha())
		edges.append(Nav.atmos._tension_grad.offsets[1])
	var grows := true
	for i in range(1, 7):
		if alphas[i] <= alphas[i - 1] or edges[i] >= edges[i - 1]:
			grows = false
	ok += _expect(fails, grows and alphas[7] == alphas[6] and alphas[0] > 0.0 and alphas[6] <= 0.6, "виньетка по ночам: %s, край %s" % [str(alphas), str(edges)])
	Nav.atmos.set_tension(0)
	ok += _expect(fails, Nav.atmos.tension_alpha() == 0.0, "виньетка осталась без ночи")

	# 2. Тень: со второй ночи, не чаще раза за ночь
	Dread.reset()
	Dread.rng.seed = 5
	var per_day := {}
	for round in range(40):
		for d in range(1, 6):
			if Dread.shadow_due(d):
				per_day[d] = int(per_day.get(d, 0)) + 1
		Dread.reset()
		Dread.rng.seed = 100 + round
	var shadows_ok := not per_day.has(1)
	for d: Variant in per_day.keys():
		if int(per_day[d]) > 40:       # за 40 партий по одной ночи не больше одной тени за ночь
			shadows_ok = false
	ok += _expect(fails, shadows_ok and per_day.size() >= 3, "тень идёт в первую ночь или ни разу не идёт: %s" % str(per_day))
	Dread.reset()
	var again := 0
	for i in range(200):
		if Dread.shadow_due(4):
			again += 1
	ok += _expect(fails, again == 1, "в одну ночь тень прошла %d раз (ждали ровно один)" % again)

	# 3. Ветка: со второй ночи и вместе с ложным стуком на бегу не чаще раза за главу
	Game.scenes_done.erase("false_knock")
	var branches := 0
	for i in range(400):
		if Dread.branch_due(2 + i % 5):
			branches += 1
	ok += _expect(fails, branches == 1 and Game.scenes_done.has("false_knock"), "ветка за главу прозвучала %d раз (ждали один)" % branches)
	Game.scenes_done.erase("false_knock")
	ok += _expect(fails, not Dread.branch_due(1), "ветка стучит в первую ночь")
	Game.scenes_done["false_knock"] = true
	var blocked := false
	for i in range(200):
		blocked = blocked or Dread.branch_due(3)
	ok += _expect(fails, not blocked, "ветка пришла после ложного стука на бегу")
	Game.scenes_done.erase("false_knock")

	# 4. Свеча мигает чаще перед упырём, чем без него; решение детерминировано
	Nav.start_match()
	await _settle(tree)
	var ds := await _to_host_door(tree)
	if ds == null:
		_finish(fails + PackedStringArray(["не удалось дойти до двери хозяина"]), ok, "Ночное напряжение", "")
		return
	var m := Game.m
	var seat := ds.seat
	var keep_day := m.day
	var keep_mimic := seat.mimic
	var keeps: Array = []
	for v: Villager in seat.knockers():
		keeps.append(v.is_upyr)
	var hits := {}
	for mode in ["ghoul", "mimic", "none"]:
		seat.mimic = null
		for v: Villager in seat.knockers():
			v.is_upyr = (mode == "ghoul")
		if mode == "mimic":
			seat.mimic = m.villagers[1]
		var n := 0
		for day in range(1, 601):
			m.day = day
			var a := m.door_flicker(seat)
			if a != m.door_flicker(seat):
				n -= 10000
			n += 1 if a else 0
		hits[mode] = float(n) / 600.0
	ok += _expect(fails, absf(hits["ghoul"] - Match.FLICKER_CREATURE) < 0.07 and absf(hits["mimic"] - Match.FLICKER_CREATURE) < 0.07 and absf(hits["none"] - Match.FLICKER_EMPTY) < 0.06,
		"мигание свечи: упырь %.2f, Подражатель %.2f, никого %.2f (ждали %.2f и %.2f)" % [hits["ghoul"], hits["mimic"], hits["none"], Match.FLICKER_CREATURE, Match.FLICKER_EMPTY])
	ok += _expect(fails, hits["none"] > 0.05 and hits["ghoul"] < 0.95, "мигание свечи стало надёжной подсказкой или пропало совсем")
	m.day = keep_day
	seat.mimic = keep_mimic
	var idx := 0
	for v: Villager in seat.knockers():
		v.is_upyr = bool(keeps[idx])
		idx += 1
	var cand := Nav.atmos._candle
	cand.flicker()
	var dipped := cand.flicker_factor()
	cand._flicker = 0.0
	ok += _expect(fails, dipped < 1.0 and cand.flicker_factor() == 1.0, "мигание свечи не меняет огонь (%.2f)" % dipped)
	ok += _expect(fails, Nav.atmos.tension_alpha() > 0.0, "на двери нет виньетки напряжения")

	# 5. Ветка и мигание у двери не ломают очередь и правила ночи
	var q_before: Array[Villager] = seat.queue.duplicate()
	var tal_before := m.talisman.duplicate()
	var ins_before := m.door_inspections.size()
	var phase_before := m.phase
	var hosts_before := m.seats.size()
	var day_before := m.day
	m.day = maxi(2, m.day)
	var forced := 0
	while forced < 500:
		var probe := RandomNumberGenerator.new()
		probe.seed = forced
		if probe.randf() < Dread.BRANCH_P:
			break
		forced += 1
	Dread.rng.seed = forced
	Game.scenes_done.erase("false_knock")
	var signals := [0]
	ds.flicker_fx.connect(func() -> void: signals[0] += 1)
	await ds._start_knocks()
	await _frames(tree, 3)
	ok += _expect(fails, Game.scenes_done.has("false_knock"), "ветка не прозвучала при подходящем броске")
	m.day = day_before
	ok += _expect(fails, seat.queue == q_before and m.talisman == tal_before and m.door_inspections.size() == ins_before
		and m.phase == phase_before and m.seats.size() == hosts_before and not seat.decided,
		"ветка или мигание изменили очередь или правила ночи")
	Game.scenes_done.erase("false_knock")
	_finish(fails, ok, "Ночное напряжение", "виньетка сужается, тень и ветка по разу, свеча мигает чаще перед упырём, очередь цела")


## TASK-078: четыре двери по картам. Свои картинки берутся, если лежат парой, иначе общая с оттенком.
## У каждой двери свои координаты свечи и тени, и они в кадре.
static func door_styles() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	var grounds := ["", "ground_mill", "ground_monastery", "ground_station"]
	var seen_ids := {}
	for g: String in grounds:
		var st: Dictionary = Atmosphere.DOOR_STYLES.get(g, {})
		ok += _expect(fails, not st.is_empty(), "нет стиля двери для «%s»" % g)
		if st.is_empty():
			continue
		seen_ids[st.id] = true
		var c: Vector2 = st.candle
		ok += _expect(fails, c.x > 0.05 and c.x < 0.95 and c.y > 0.45 and c.y < 0.8 and float(st.shadow_y) > 0.3 and float(st.shadow_y) < 0.7,
			"свеча или тень двери «%s» вне кадра: %s, тень %s" % [st.id, c, st.shadow_y])
		var paths := Atmosphere.door_paths(g)
		ok += _expect(fails, ResourceLoader.exists(paths.closed) and ResourceLoader.exists(paths.open), "для двери «%s» не нашлись картинки: %s" % [st.id, str(paths)])
		var outside := Atmosphere.door_paths(g, true)
		ok += _expect(fails, ResourceLoader.exists(outside.closed) and ResourceLoader.exists(outside.open),
			"для внешней стороны двери «%s» не нашлась пара: %s" % [st.id, str(outside)])
		var own_exterior := ResourceLoader.exists("res://assets/ui/door_%s_exterior_closed.png" % st.id) \
			and ResourceLoader.exists("res://assets/ui/door_%s_exterior_open.png" % st.id)
		ok += _expect(fails, bool(outside.own) == own_exterior,
			"внешняя дверь «%s» неверно определила собственную пару" % st.id)
		Nav.atmos.set_door_place(g, true)
		ok += _expect(fails, Nav.atmos._door_closed.texture != null
			and Nav.atmos._door_closed.texture.resource_path == outside.closed
			and Nav.atmos._door_open.texture != null
			and Nav.atmos._door_open.texture.resource_path == outside.open,
			"внешняя сторона двери «%s» не загрузила свою пару изображений" % st.id)
		var outside_tint: Color = Color.WHITE if bool(outside.own) else st.tint
		var outside_got: Color = Nav.atmos._door_closed.modulate
		ok += _expect(fails, absf(outside_got.r - outside_tint.r) < 0.01
			and absf(outside_got.g - outside_tint.g) < 0.01
			and absf(outside_got.b - outside_tint.b) < 0.01,
			"общая внешняя дверь «%s» не получила оттенок места" % st.id)
		Nav.atmos.set_door_place(g)
		if not bool(paths.own):
			ok += _expect(fails, paths.closed == Atmosphere.DOOR_DEFAULT.closed and paths.open == Atmosphere.DOOR_DEFAULT.open, "без своих картинок «%s» берёт не общую дверь" % st.id)
	ok += _expect(fails, seen_ids.size() == 4, "дверей не четыре разных: %s" % str(seen_ids.keys()))
	ok += _expect(fails, Atmosphere.door_paths("нет такой").closed == Atmosphere.DOOR_DEFAULT.closed, "неизвестное место не получило общую дверь")
	# сцена применяет стиль: свеча встаёт на своё место, оттенок общей двери по карте
	for g: String in grounds:
		Nav.atmos.set_door_place(g)
		var st2: Dictionary = Atmosphere.DOOR_STYLES[g]
		var paths2 := Atmosphere.door_paths(g)
		var want_tint: Color = Color.WHITE if bool(paths2.own) else st2.tint
		var got: Color = Nav.atmos._door_closed.modulate
		ok += _expect(fails, Nav.atmos._candle.place == st2.candle and absf(got.r - want_tint.r) < 0.01 and absf(got.b - want_tint.b) < 0.01,
			"стиль двери «%s» не применился: свеча %s, оттенок %s" % [st2.id, Nav.atmos._candle.place, got])
	# своя картинка: пара файлов подхватывается (создаём временные, потом убираем)
	var made: Array[String] = []
	var img := Image.create(16, 24, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.2, 0.25, 1))
	for suffix in ["closed", "open"]:
		var path := "res://assets/ui/door_wagon_%s.png" % suffix
		if not FileAccess.file_exists(path):
			img.save_png(path)
			made.append(path)
	if not made.is_empty():
		ok += 1
		var found := Atmosphere.door_paths("ground_station")
		# движок без перезагрузки каталога ресурсов видит файл не всегда: проверяем только когда увидел
		if bool(found.own):
			ok += _expect(fails, found.closed.ends_with("door_wagon_closed.png"), "своя дверь вагона не подхвачена: %s" % str(found))
		for path in made:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	_finish(fails, ok, "Двери по картам", "четыре двери, общая запасная, свеча и тень по координатам места")


## TASK-079: деревня пустеет. Дом погибшего: окна тёмные, доски крестом, перед дверью никто не стоит и не ходит.
## Дом изгнанного: дверь качается, раз в 6–11 с порыв и скрип. Рассвет после ночи идёт 3–4 с.
static func emptying() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	Save.set_difficulty("normal")
	Nav.start_match()
	await _settle(tree)
	if Game.m.phase == Match.Phase.PROLOGUE:
		Game.proceed()
		await _settle(tree)
	var v := Nav.village
	for r: Villager in Game.m.villagers:
		if r.night_house == 0 or r.night_house == 1:
			r.night_house = -1
	v.set_loss_houses({0: 1, 1: 2})
	ok += _expect(fails, v.dead_house(0) and not v.dead_house(1) and v.ajar_house(1) and not v.ajar_house(0) and v.ajar_houses() == [1],
		"пустые дома не распознаны: погибший %s, изгнанный %s" % [v.dead_house(0), v.ajar_house(1)])
	ok += _expect(fails, v.house_lit(0, 1.0) == 0.0 and v.house_lit(1, 1.0) > 0.5 and v.house_lit(2, 1.0) > 0.5,
		"окна: у погибшего %.2f (ждём 0), у изгнанного %.2f, у соседа %.2f" % [v.house_lit(0, 1.0), v.house_lit(1, 1.0), v.house_lit(2, 1.0)])
	# если в доме кто-то живёт, он не пустой
	var tenant: Villager = null
	for r2: Villager in Game.m.villagers:
		if r2.alive and not r2.departed:
			tenant = r2
			break
	if tenant != null:
		var was := tenant.night_house
		tenant.night_house = 0
		v.set_loss_houses({0: 1, 1: 2})
		ok += _expect(fails, not v.dead_house(0) and v.house_lit(0, 1.0) > 0.5, "дом с жильцом считается пустым")
		tenant.night_house = was
		v.set_loss_houses({0: 1, 1: 2})
		ok += _expect(fails, v.dead_house(0), "после ухода жильца дом не опустел")
	# зона перед дверью: в стенах ходьбы, кроме случая, когда идут именно в этот дом
	var zone := v.dead_zone(0)
	var cr := v.crowd
	ok += _expect(fails, zone.size.x >= 60.0 and zone.size.y >= 30.0 and cr._walk_walls().has(zone), "зона у двери погибшего не закрыта для ходьбы: %s" % zone)
	ok += _expect(fails, not cr._walk_walls(0).has(zone), "в дом погибшего нельзя пройти, даже если идти к нему")
	var widths: Array[float] = []
	for i in range(8):
		widths.append(60.0)
	var inside := 0
	for p: Vector2 in cr.layout_day(widths):
		if zone.has_point(p):
			inside += 1
	ok += _expect(fails, inside == 0, "в зоне у двери погибшего встали %d из 8 жителей" % inside)
	var clamped := cr.walk_clamp(zone.get_center())
	ok += _expect(fails, not zone.has_point(clamped), "точку у двери погибшего не вытолкнуло из зоны: %s" % clamped)
	# дверь изгнанного качается
	var opens: Array[float] = []
	for t: float in [0.0, 1.3, 2.9, 4.4, 5.8]:
		v._t = t
		v._gust = 0.0
		opens.append(v.ajar_open())
	ok += _expect(fails, opens.min() >= 0.2 and opens.max() <= 0.85 and opens.max() - opens.min() > 0.05, "дверь изгнанного не качается: %s" % str(opens))
	v._t = 2.0
	v._gust = 1.0
	var gusty: Array[float] = []
	for t2: float in [2.0, 2.05, 2.1, 2.15, 2.2]:
		v._t = t2
		gusty.append(v.ajar_open())
	ok += _expect(fails, gusty.max() - gusty.min() > 0.15, "порыв не распахивает дверь: %s" % str(gusty))
	# скрип по таймеру: раз в 6–11 с
	v.modulate.a = 1.0
	v.visible = true
	Sfx.played.clear()
	v._creak_in = 0.05
	v._ajar_step(0.1)
	ok += _expect(fails, Sfx.played.has(&"creak") and v._creak_in >= 6.0 and v._creak_in <= 11.0, "дверь изгнанного не скрипнула вовремя: %s, следующий через %.1f" % [str(Sfx.played), v._creak_in])
	var before := v._creak_in
	v._ajar_step(1.0)
	ok += _expect(fails, absf(before - 1.0 - v._creak_in) < 0.01, "таймер скрипа идёт не по секундам")
	for i in range(40):
		v._ajar_step(0.1)
	ok += _expect(fails, v._gust < 0.01, "порыв не затухает: %.2f" % v._gust)
	# пустых домов изгнанных нет: тишина
	v.set_loss_houses({0: 1})
	Sfx.played.clear()
	v._creak_in = 0.01
	v._ajar_step(0.5)
	ok += _expect(fails, not Sfx.played.has(&"creak"), "скрип без дома изгнанного")
	# рисование не падает ночью и днём
	for n: float in [0.0, 0.5, 1.0]:
		v.set_night(n)
		v.set_loss_houses({0: 1, 1: 2})
		await _frames(tree, 3)
	ok += 1
	v.set_loss_houses({})
	ok += _expect(fails, v.ajar_houses().is_empty() and not v.dead_house(0), "потери не сброшены")
	# рассвет и закат идут 3–4 с
	var morning := MorningScreen.new()
	var night_s := NightScreen.new()
	ok += _expect(fails, morning.mood_duration() >= 3.0 and morning.mood_duration() <= 4.0 and night_s.mood_duration() >= 3.0 and night_s.mood_duration() <= 4.0,
		"смена ночи и дня: рассвет %.1f с, закат %.1f с (ждём 3–4)" % [morning.mood_duration(), night_s.mood_duration()])
	morning.free()
	night_s.free()
	_finish(fails, ok, "Деревня пустеет", "дом погибшего заколочен и тёмен, у двери пусто, дверь изгнанного качается и скрипит, рассвет 3–4 с")


## TASK-080: у каждой пары день-ночь одинаковый размер и почти одна маска (до 3% пикселей).
## То же проверяет tools/check_pair.py; тест ловит сдвинутую ночную картинку, когда её положат в папку.
static func pairs() -> void:
	var fails: PackedStringArray = []
	var ok := 0
	var checked := 0
	for dir_path: String in ["res://assets/village/realistic/", "res://assets/village/realistic/maps/"]:
		for f: String in DirAccess.get_files_at(dir_path):
			if not f.ends_with("_day.png") or f.begins_with("sky_") or f.begins_with("treeline_"):
				continue
			var night_path := dir_path + f.replace("_day.png", "_night.png")
			if not FileAccess.file_exists(night_path):
				continue
			var d := Image.load_from_file(ProjectSettings.globalize_path(dir_path + f))
			var n := Image.load_from_file(ProjectSettings.globalize_path(night_path))
			if d == null or n == null:
				fails.append("не открылась пара %s" % f)
				continue
			checked += 1
			if d.get_size() != n.get_size():
				fails.append("%s: размеры разные %s и %s" % [f, d.get_size(), n.get_size()])
				continue
			d.convert(Image.FORMAT_RGBA8)
			n.convert(Image.FORMAT_RGBA8)
			var union := 0
			var diff := 0
			var da := d.get_data()
			var na := n.get_data()
			for i in range(3, da.size(), 4):
				var a := da[i] > 32
				var b := na[i] > 32
				if a or b:
					union += 1
					if a != b:
						diff += 1
			var share := 100.0 * diff / maxf(1.0, union)
			ok += _expect(fails, share <= 3.0, "%s: маска ночи расходится с дневной на %.1f%% (допуск 3%%)" % [f, share])
	ok += _expect(fails, checked >= 7, "нашлось %d пар день-ночь, ждём не меньше 7 (дом, сарай, церковь, погреб, гараж, навес, фонарь)" % checked)
	_finish(fails, ok, "Пары день-ночь", "ночные картинки лежат в тех же пикселях, что дневные (проверено пар: %d)" % checked)


## TASK-082: темы акта, пары и кульминации. Файлов пока нет, поэтому экраны играют по-старому;
## когда файл появляется, пролог и итог акта, утро с потерей пары и последняя ночь выбирают тему.
static func themes() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	var names: Array[StringName] = [&"theme_act1", &"theme_act2", &"theme_act3", &"theme_act4", &"theme_pair", &"theme_climax"]
	ok += _expect(fails, Sfx.THEMES.size() == 6 and names.all(func(n: StringName) -> bool: return Sfx.THEMES.has(n)), "в списке не шесть тем")
	var had: Dictionary = {}
	for n: StringName in names:
		had[n] = Sfx.has_theme(n)
		if not had[n]:
			Sfx._streams[n] = AudioStreamWAV.new()      # подставляем тему, как будто файл положили
	Save.set_difficulty("normal")
	Nav.start_match()
	await _settle(tree)
	var keep_chapter := Game.chapter
	# пролог: тема своего акта; вне кампании и у несуществующего акта тишина
	for act in [1, 2, 3, 4]:
		Game.chapter = {"act": act}
		ok += _expect(fails, PrologueScreen.new().music() == StringName("theme_act%d" % act), "пролог акта %d играет «%s»" % [act, PrologueScreen.new().music()])
	Game.chapter = {}
	ok += _expect(fails, PrologueScreen.new().music() == &"" and Sfx.act_theme(9) == &"", "быстрая партия или акт 9 получили тему")
	# итог: тема акта, если люди выжили; при поражении без неё
	Game.chapter = {"act": 3}
	var end := EndScreen.new()
	end.m = Game.m
	Game.m.winner = Match.Team.PEOPLE
	ok += _expect(fails, end.music() == &"theme_act3", "итог акта III при победе людей играет «%s»" % end.music())
	Game.m.winner = Match.Team.UPYRI
	ok += _expect(fails, end.music() == &"", "итог при поражении играет тему акта")
	Game.m.winner = Match.Team.NONE
	end.free()
	Game.chapter = keep_chapter
	# утро: тема пары, если живой потерял пару
	var morning := MorningScreen.new()
	morning.m = Game.m
	Game.m.report = NightReport.new()
	ok += _expect(fails, morning.music() == &"" and not morning.lost_partner(), "утро без потерь играет тему пары")
	var a: Villager = null
	var b: Villager = null
	for v: Villager in Game.m.villagers:
		if v.alive and not v.is_player:
			if a == null:
				a = v
			elif b == null:
				b = v
	if a != null and b != null:
		var keep_a := [a.partner_id, a.grief_for, b.partner_id, b.grief_for, a.alive]
		a.partner_id = b.id
		b.partner_id = a.id
		a.alive = false
		b.grief_for = a.id
		Game.m.report.add(NightReport.Kind.KILLED_STREET, a)
		ok += _expect(fails, morning.lost_partner() and morning.music() == &"theme_pair", "утро с потерей пары не играет тему пары")
		b.partner_id = -1                                # теперь скорбит не партнёр, а родственник
		ok += _expect(fails, not morning.lost_partner() and morning.music() == &"", "траур не по паре сыграл тему пары")
		a.partner_id = keep_a[0]
		a.grief_for = keep_a[1]
		b.partner_id = keep_a[2]
		b.grief_for = keep_a[3]
		a.alive = keep_a[4]
	morning.free()
	# дверь: тема кульминации только в последнюю ночь главы
	var door := DoorScreen.new()
	door.m = Game.m
	Game.m.day = 1
	ok += _expect(fails, door.music() == &"night" or Game.m.config.nights <= 1, "первая ночь играет «%s»" % door.music())
	Game.m.day = Game.m.config.nights
	ok += _expect(fails, door.music() == &"theme_climax", "последняя ночь играет «%s»" % door.music())
	door.free()
	# без файлов (как сейчас на диске) всё молчит или играет старое
	for n: StringName in names:
		if not had[n]:
			Sfx._streams.erase(n)
	Game.m.day = Game.m.config.nights
	var plain := DoorScreen.new()
	plain.m = Game.m
	ok += _expect(fails, plain.music() == &"night" or had[&"theme_climax"], "без файла кульминации дверь не играет ночную музыку")
	plain.free()
	_finish(fails, ok, "Музыкальные темы", "тема акта в прологе и итоге, пара утром, кульминация у двери; без файлов всё по-старому")


## TASK-083: звуковые карты сцен. Каждый кадр главы «Стук» имеет явный список событий (в том числе тишину),
## все звуки из карт всех сцен существуют, события идут по порядку, плеер исполняет каждое действие.
static func soundmaps() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	Save.set_difficulty("normal")
	Nav.start_match()
	await _settle(tree)
	var m := Game.m
	var bots := m.alive_bots()
	var strict_scenes: Array[Dictionary] = [Scenes.river(m), Scenes.first_knock(false), Scenes.first_knock(true)]
	# три исхода первого утра
	m.world.clear()
	strict_scenes.append(Scenes.first_morning(m))                                  # не открыл, стучавшего нет
	var guest_human: Villager = null
	var guest_upyr: Villager = null
	for b: Villager in bots:
		if b.is_upyr and guest_upyr == null:
			guest_upyr = b
		elif not b.is_upyr and guest_human == null:
			guest_human = b
	var kinds_seen: Dictionary = {}
	for g: Villager in [guest_human, guest_upyr]:
		if g == null:
			continue
		m.world.clear()
		m.world.add(WorldLog.Kind.ADMIT, 1, 0, g.id, 0, [0], false, {"mimic": false})
		if g == guest_upyr:
			m.door_inspections.append({"day": 1, "villager": g.id, "tell": &"shadow", "mimic": false})
		var sc := Scenes.first_morning(m)
		kinds_seen[String(Scenes.first_night_outcome(m).kind)] = true
		strict_scenes.append(sc)
	m.world.clear()
	if guest_human != null:
		m.world.add(WorldLog.Kind.REFUSE, 1, 0, guest_human.id, 0, [0], false, {})
		strict_scenes.append(Scenes.first_morning(m))                              # не открыл, стучавший жив
		guest_human.alive = false
		strict_scenes.append(Scenes.first_morning(m))                              # не открыл, стучавший погиб
		guest_human.alive = true
	m.world.clear()
	ok += _expect(fails, kinds_seen.has("close"), "наблюдение у двери не изменило сцену утра: %s" % str(kinds_seen.keys()))
	for sc2: Dictionary in strict_scenes:
		var frames: Array = sc2.get("frames", [])
		ok += _expect(fails, not frames.is_empty(), "сцена %s без кадров" % sc2.get("id", "?"))
		var problems := Scenes.sound_problems(sc2, true)
		ok += _expect(fails, problems.is_empty(), "сцена главы «Стук»: " + "; ".join(problems))
	# остальные сцены: звуки существуют, порядок верный (список может быть пустым: тишину пока не записали)
	var other: Array[Dictionary] = [Scenes.board(m), Scenes.grave(m), Scenes.flood(m), Scenes.miller_secret(m),
		Scenes.crossed_book(m), Scenes.crypt(m), Scenes.trial(m), Scenes.final_door()]
	if bots.size() >= 2:
		other.append(Scenes.betrayal(m, bots[0]))
		other.append(Scenes.grief(bots[0], bots[1]))
	for sc3: Dictionary in other:
		var problems2 := Scenes.sound_problems(sc3, false)
		ok += _expect(fails, problems2.is_empty(), "сцена %s: %s" % [sc3.get("id", "?"), "; ".join(problems2)])
	# тишина у входа записана явно: первый кадр сцены у реки и сцены стука начинается с silence
	var river_events: Array = (Scenes.river(m).frames[0] as Dictionary).sound
	var knock_events: Array = (Scenes.first_knock(false).frames[0] as Dictionary).sound
	ok += _expect(fails, String(river_events[0].do) == "silence" and String(knock_events[0].do) == "silence", "сцены стука не начинаются с явной тишины")
	# проверка проверяющего: плохие карты ловятся
	var bad := {"id": "bad", "frames": [{"sound": []}, {"sound": [{"at": 1.0, "do": "play", "id": "knock"}, {"at": 0.5, "do": "play", "id": "нет_такого"},
		{"at": 2.0, "do": "dance"}, {"at": 3.0, "do": "start", "layer": "weather", "id": "amb_night"}]}]}
	var bad_problems := Scenes.sound_problems(bad, true)
	ok += _expect(fails, bad_problems.size() == 5, "проверка карт нашла %d проблем из 5: %s" % [bad_problems.size(), "; ".join(bad_problems)])
	# плеер исполняет действия
	var player := ScenePlayer.new()
	Sfx.played.clear()
	player.run_sound_event(Scenes.snd_start("amb", "amb_river", 0.0, 0.0))
	ok += _expect(fails, Sfx.ambience_name == &"amb_river", "start amb не запустил фон: «%s»" % Sfx.ambience_name)
	player.run_sound_event(Scenes.snd_start("music", "night", 0.0, 0.0))
	ok += _expect(fails, Sfx.music_name == &"night", "start music не запустил музыку: «%s»" % Sfx.music_name)
	player.run_sound_event(Scenes.snd_keep())
	ok += _expect(fails, Sfx.ambience_name == &"amb_river" and Sfx.music_name == &"night", "keep поменял звук")
	player.run_sound_event(Scenes.snd_play("knock", 0.0, -4.0))
	ok += _expect(fails, Sfx.played.has(&"knock"), "play не сыграл звук")
	player.run_sound_event(Scenes.snd_stop("amb", 0.0, 0.0))
	ok += _expect(fails, Sfx.ambience_name == &"" and Sfx.music_name == &"night", "stop amb остановил не тот слой")
	player.run_sound_event(Scenes.snd_silence(0.0, 0.0))
	ok += _expect(fails, Sfx.ambience_name == &"" and Sfx.music_name == &"", "silence не погасил фон и музыку")
	player.run_sound_event({"at": 0.0, "do": "amb", "id": "amb_night"})
	ok += _expect(fails, Sfx.ambience_name == &"amb_night", "прежнее событие amb перестало работать")
	player.free()
	Sfx.set_ambience(&"", 0.0)
	Sfx.set_music(&"", 0.0)
	_finish(fails, ok, "Звуковые карты сцен", "кадры главы «Стук» с явной тишиной, звуки всех сцен существуют, плеер исполняет все действия")


## TASK-084–086: сцены актов II–IV и финала. Состав, звуковые карты, картинки, тексты на всех языках, места запуска.
static func actscenes() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	Save.set_difficulty("normal")
	Nav.start_match()
	await _settle(tree)
	var m := Game.m
	var keep_chapter := Game.chapter
	var keep_done := Game.scenes_done.duplicate()
	var keep_result := Game.chapter_result
	# 1. состав сцен
	var want: Dictionary = {"act2_prologue": 3, "act3_prologue": 3, "act4_prologue": 3, "act2_end": 2, "act3_end": 2,
		"a4c2_lights": 3, "final_train": 2, "final_shore": 2}
	var built: Array[Dictionary] = [Scenes.act_prologue(2, m), Scenes.act_prologue(3, m), Scenes.act_prologue(4, m),
		Scenes.act_end(2, m), Scenes.act_end(3, m), Scenes.headlights(m), Scenes.final_train(), Scenes.final_shore()]
	for sc: Dictionary in built:
		var sid := String(sc.get("id", "?"))
		var frames: Array = sc.get("frames", [])
		ok += _expect(fails, frames.size() == int(want.get(sid, -1)), "%s: %d кадров, ждали %s" % [sid, frames.size(), str(want.get(sid))])
		var problems := Scenes.sound_problems(sc, true)
		ok += _expect(fails, problems.is_empty(), "%s: %s" % [sid, "; ".join(problems)])
		for fi in range(frames.size()):
			var f: Dictionary = frames[fi]
			var path := String(f.get("art", ""))
			ok += _expect(fails, path.is_empty() or ResourceLoader.exists(path), "%s, кадр %d: нет картинки %s" % [sid, fi + 1, path])
			var lines: Array = f.get("lines", [])
			ok += _expect(fails, not lines.is_empty(), "%s, кадр %d: нет текста" % [sid, fi + 1])
			for ln: Dictionary in lines:
				var txt := String(ln.get("text", ""))
				ok += _expect(fails, not txt.is_empty() and not txt.begins_with("sc.") and not txt.begins_with("camp."), "%s, кадр %d: текст «%s» не переведён" % [sid, fi + 1, txt])
		ok += _expect(fails, not sc.has("choice"), "%s: выбор здесь не нужен" % sid)
	ok += _expect(fails, Scenes.act_end(1, m).is_empty() and Scenes.act_end(4, m).is_empty() and Scenes.act_prologue(1, m).is_empty(), "акты I и IV без конца и пролога I должны быть пустыми")
	# все прежние сцены актов тоже прошли строгую проверку звука (пустого списка нет)
	var old: Array[Dictionary] = [Scenes.board(m), Scenes.grave(m), Scenes.flood(m), Scenes.miller_secret(m), Scenes.crossed_book(m),
		Scenes.crypt(m), Scenes.trial(m), Scenes.final_door()]
	var bots := m.alive_bots()
	if bots.size() >= 2:
		old.append(Scenes.betrayal(m, bots[0]))
		old.append(Scenes.grief(bots[0], bots[1]))
	for sc2: Dictionary in old:
		var p2 := Scenes.sound_problems(sc2, true)
		ok += _expect(fails, p2.is_empty(), "сцена %s: %s" % [sc2.get("id", "?"), "; ".join(p2)])
	# 2. ключи на всех языках
	var keys: PackedStringArray = ["sc.act2.1", "sc.act2.2", "sc.act2.3", "sc.act2.end", "sc.act3.1", "sc.act3.2", "sc.act3.3", "sc.act3.end",
		"sc.act4.1", "sc.act4.2", "sc.act4.3", "sc.lights.1", "sc.lights.2", "sc.lights.3", "sc.train.1", "sc.train.2", "sc.shore.1", "sc.shore.2"]
	var ru_d := (L._load("ru")).d()
	for code: String in L.LANGS:
		var d := (L._load(code)).d()
		var lost := PackedStringArray()
		var same := PackedStringArray()
		for key: String in keys:
			if not d.has(key) or String(d[key]).is_empty():
				lost.append(key)
			elif code != "ru" and d[key] == ru_d.get(key, ""):
				same.append(key)
		ok += _expect(fails, lost.is_empty(), "%s: нет ключей %s" % [code, ", ".join(lost)])
		ok += _expect(fails, same.is_empty(), "%s: текст совпадает с русским: %s" % [code, ", ".join(same)])
	# 3. места запуска
	var ps := PrologueScreen.new()
	Game.scenes_done.clear()
	var due: Dictionary = {}
	for cid: String in ["a1c1", "a1c3", "a2c1", "a2c2", "a3c1", "a3c3", "a4c1", "a4c3"]:
		Game.chapter = Campaign.chapter(cid)
		due[cid] = ps._act_prologue_due()
	ok += _expect(fails, due.a2c1 and due.a3c1 and due.a4c1 and not due.a1c1 and not due.a1c3 and not due.a2c2 and not due.a3c3 and not due.a4c3,
		"пролог акта запускается не в первых главах II–IV: %s" % str(due))
	Game.chapter = Campaign.chapter("a3c1")
	Game.scenes_done["act_prologue"] = true
	ok += _expect(fails, not ps._act_prologue_due(), "пролог акта повторяется в той же партии")
	ps.free()
	var es := EndScreen.new()
	Game.scenes_done.clear()
	var ends: Dictionary = {}
	for cid2: String in ["a1c3", "a2c2", "a2c3", "a3c2", "a3c3", "a4c3"]:
		Game.chapter = Campaign.chapter(cid2)
		Game.chapter_result = {"passed": true}
		ends[cid2] = es._act_end_due()
	ok += _expect(fails, ends.a2c3 and ends.a3c3 and not ends.a1c3 and not ends.a2c2 and not ends.a3c2 and not ends.a4c3,
		"конец акта запускается не в последних главах II и III: %s" % str(ends))
	Game.chapter = Campaign.chapter("a2c3")
	Game.chapter_result = {"passed": false}
	ok += _expect(fails, not es._act_end_due(), "конец акта показан после проваленной главы")
	Game.chapter_result = {"passed": true}
	Game.scenes_done["act_end"] = true
	ok += _expect(fails, not es._act_end_due(), "конец акта повторяется в той же партии")
	es.free()
	# фары: первое утро a4c2, один раз; в других главах и днях их нет
	Game.scenes_done.clear()
	var r0 := NightReport.new()
	var keep_day := m.day
	Game.chapter = Campaign.chapter("a4c2")
	m.day = 1
	var l1 := MorningScreen.morning_scene(m, r0)
	var l2 := MorningScreen.morning_scene(m, r0)
	ok += _expect(fails, String(l1.get("id", "")) == "a4c2_lights" and String(l2.get("id", "")) != "a4c2_lights", "фары: первое утро главы или повтор (%s, %s)" % [l1.get("id", "-"), l2.get("id", "-")])
	Game.scenes_done.clear()
	m.day = 2
	ok += _expect(fails, String(MorningScreen.morning_scene(m, r0).get("id", "")) != "a4c2_lights", "фары показаны не в первое утро")
	m.day = keep_day
	Game.chapter = keep_chapter
	Game.chapter_result = keep_result
	Game.scenes_done = keep_done
	_finish(fails, ok, "Сцены актов II–IV и финала", "пролог, конец акта, фары, обе концовки: состав, звук, картинки, 10 языков, места запуска")


## TASK-087: карта кампании. Состояния актов, пины на местах, подписи не вылезают и не лезут друг на друга на всех языках и размерах текста.
static func campmap() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	var keep_stars := Save.campaign_stars.duplicate()
	var keep_lang := L.code
	var keep_size := Save.text_size
	# 1. состояния актов
	Save.campaign_stars.clear()
	var s0 := [Campaign.act_state(1), Campaign.act_state(2), Campaign.act_state(3), Campaign.act_state(4)]
	ok += _expect(fails, s0[0].state == "current" and s0[1].state == "locked" and s0[2].state == "locked" and s0[3].state == "locked", "в начале кампании состояния актов: %s" % str(s0.map(func(x: Dictionary) -> String: return x.state)))
	ok += _expect(fails, [s0[0].season, s0[1].season, s0[2].season, s0[3].season] == ["summer", "autumn", "winter", "spring"], "сезоны актов: %s" % str(s0.map(func(x: Dictionary) -> String: return x.season)))
	for id: String in ["a1c1", "a1c2", "a1c3", "a2c1"]:
		Save.campaign_stars[id] = 2
	var s1 := [Campaign.act_state(1), Campaign.act_state(2), Campaign.act_state(3)]
	ok += _expect(fails, s1[0].state == "done" and s1[0].done == 3 and s1[1].state == "current" and s1[1].done == 1 and s1[2].state == "locked", "середина кампании: %s" % str(s1))
	for id2: String in Campaign.ORDER:
		Save.campaign_stars[id2] = 3
	var s2 := Campaign.act_state(4)
	ok += _expect(fails, s2.state == "done" and s2.done == 3 and s2.total == 3, "конец кампании: %s" % str(s2))
	ok += _expect(fails, Campaign.act_state(9).state == "locked" and int(Campaign.act_state(9).total) == 0, "несуществующий акт не закрыт")
	# 2. экран: каждый язык и размер текста, три состояния кампании
	var steps: Array = [[], ["a1c1", "a1c2", "a1c3", "a2c1"], Campaign.ORDER]
	var bad := PackedStringArray()
	var checked := 0
	for code: String in L.LANGS:
		L.use(code)
		for size_i in range(3):
			Save.text_size = size_i
			ThemeFactory.text_scale = ThemeFactory.TEXT_SCALES[size_i]
			for st: Array in steps:
				Save.campaign_stars.clear()
				for id3: String in st:
					Save.campaign_stars[id3] = 3
				Nav.show_campaign()
				await _settle(tree)
				await tree.process_frame
				var cs := Nav.host.current
				var map := cs.find_child("CampaignMap", true, false) as CampaignMap
				var tag := "%s/%d/%d" % [code, size_i, st.size()]
				if map == null or map.size.x < 100.0:
					bad.append("%s: карты нет или она без ширины" % tag)
					continue
				var rect := Rect2(Vector2.ZERO, Vector2(map.size.x, map.map_height()))
				var tags: Array[Rect2] = []
				for act in range(1, 5):
					var it := map.item(act)
					if it.is_empty():
						bad.append("%s: нет места %d" % [tag, act])
						continue
					var tg: Control = it.tag
					var pin: Control = it.pin
					var tr := Rect2(tg.position, tg.size)
					if not rect.encloses(tr):
						bad.append("%s: подпись %d вылезает за карту %s" % [tag, act, str(tr)])
					if not rect.encloses(Rect2(pin.position, pin.size)):
						bad.append("%s: пин %d вылезает за карту" % [tag, act])
					var hit := tg.find_child("Pick_%d" % act, true, false) as Button
					if hit == null or hit.size.y < MIN_TOUCH - 0.5:
						bad.append("%s: у места %d нет кнопки или она ниже %d" % [tag, act, int(MIN_TOUCH)])
					var map_art := map.find_child("MapArt", true, false) as TextureRect
					var want := map_art.position + (it.at as Vector2) * map_art.size
					if pin.position.distance_to(want - pin.size * 0.5) > 1.5:
						bad.append("%s: пин %d не на месте картинки" % [tag, act])
					for prev: Rect2 in tags:
						if prev.intersects(tr):
							bad.append("%s: подписи накладываются %s и %s" % [tag, str(prev), str(tr)])
					tags.append(tr)
					checked += 1
				var texts := _all_text(map)
				if texts.contains("{") or texts.contains("camp.place") or texts.contains("camp.season"):
					bad.append("%s: в подписях метка или ключ: %s" % [tag, texts.substr(0, 60)])
	ok += checked
	ok += _expect(fails, bad.is_empty(), "карта кампании: %d нарушений, например %s" % [bad.size(), "; ".join(bad.slice(0, 6))])
	# 3. место открывает самостоятельный список глав выбранного акта
	L.use("ru")
	Save.text_size = 0
	ThemeFactory.text_scale = ThemeFactory.TEXT_SCALES[0]
	Save.campaign_stars.clear()
	Nav.show_campaign()
	await _settle(tree)
	await tree.process_frame
	var cs2 := Nav.host.current as CampaignScreen
	var map2 := cs2.find_child("CampaignMap", true, false) as CampaignMap
	cs2.scroll.scroll_vertical = 0
	var picked := [0]
	map2.act_picked.connect(func(a: int) -> void: picked[0] = a)
	(map2.find_child("Pick_3", true, false) as Button).pressed.emit()
	await tree.process_frame
	ok += _expect(fails, picked[0] == 3, "нажатие на место не сообщило акт")
	var head3 := cs2.find_child("ActHead_3", true, false) as Control
	var other := cs2.find_child("ActHead_1", true, false) as Control
	var visible_map := cs2.find_child("CampaignMap", true, false) as Control
	ok += _expect(fails, head3 != null and head3.is_visible_in_tree() and not other.is_visible_in_tree()
		and not visible_map.is_visible_in_tree() and cs2.scroll.scroll_vertical == 0, "не открылся отдельный список акта III")
	ok += _expect(fails, cs2.handle_back(), "Назад не вернул карту из списка глав")
	Save.campaign_stars = keep_stars
	Save.text_size = keep_size
	ThemeFactory.text_scale = ThemeFactory.TEXT_SCALES[keep_size]
	L.use(keep_lang)
	_finish(fails, ok, "Карта кампании", "четыре места на карте, состояния актов, сезоны, подписи внутри карты и не накладываются на 10 языках и трёх размерах текста, нажатие открывает главы акта")


## TASK-088: иконки достижений и страницы книги. У каждого достижения свой значок и тексты, картинка берётся, когда она есть.
static func achicons() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	var keep_ach := Save.achievements.duplicate()
	var kinds := PackedStringArray(Glyph.KINDS)
	for id: String in Progress.ACHIEVEMENTS:
		var kind := String(BookScreen.ACH_ICONS.get(id, ""))
		ok += _expect(fails, not kind.is_empty() and kinds.has(kind), "достижение %s: значок «%s» не из набора Glyph" % [id, kind])
		ok += _expect(fails, L.has("ach.%s.name" % id) and L.has("ach.%s.desc" % id), "достижение %s: нет названия или описания" % id)
		var path := BookScreen.ach_icon_path(id)
		if ResourceLoader.exists(path):
			var tex := load(path) as Texture2D
			ok += _expect(fails, tex != null and tex.get_width() >= 128 and tex.get_width() == tex.get_height(),
				"картинка %s: нужен квадрат от 128 px" % path)
	for key: String in BookScreen.ACH_ICONS:
		ok += _expect(fails, Progress.ACHIEVEMENTS.has(key), "значок для неизвестного достижения %s" % key)
	# книга без достижений и со всеми
	for all: bool in [false, true]:
		Save.achievements = Progress.ACHIEVEMENTS.duplicate() if all else PackedStringArray()
		Nav.show_book()
		await _settle(tree)
		var bs := Nav.host.current
		var missing := PackedStringArray()
		for id2: String in Progress.ACHIEVEMENTS:
			var row := bs.find_child("Ach_" + id2, true, false)
			if row == null or row.find_child("AchIcon", true, false) == null:
				missing.append(id2)
		ok += _expect(fails, missing.is_empty(), "в книге нет иконки у %s (все получены: %s)" % [", ".join(missing), str(all)])
		ok += _expect(fails, not _all_text(bs).contains("{") and not _all_text(bs).contains("ach."), "в книге метка подстановки или ключ")
	# страница книги
	var page := W.panel(&"Page")
	Nav.host.add_child(page)
	var sb := page.get_theme_stylebox("panel") as StyleBoxFlat
	ok += _expect(fails, sb != null and sb.bg_color.r > sb.bg_color.b and sb.border_color.a > 0.2, "стиль Page не тёплый или без рамки")
	page.free()
	Save.achievements = keep_ach
	_finish(fails, ok, "Достижения и страницы книги", "у каждого достижения значок и тексты, книга показывает все 19, стиль страницы тёплый")


## TASK-089: параллакс. Скорости слоёв, края не открываются при самом дальнем уходе камеры на всех картах, ночью слои стоят.
static func parallax() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	tree.root.size = Vector2i(1080, 2340)
	await _frames(tree, 3)
	Nav.frame.refresh()
	Save.set_difficulty("normal")
	var v := Nav.village
	# 1. скорости слоёв по порядку: небо дальше леса, лес дальше домов, туман и ветки ближе
	ok += _expect(fails, VillageView.SPEED_SKY < VillageView.SPEED_FOREST and VillageView.SPEED_FOREST == 0.9 and VillageView.SPEED_FOG == 1.05
		and VillageView.SPEED_BRANCHES == 1.15, "скорости слоёв не по плану: лес 0,9, туман 1,05, ветки 1,15")
	var bands_sorted := v.crowd.y_sort_enabled and v._fog_bands.size() == 4
	for i in range(v._fog_bands.size()):
		bands_sorted = bands_sorted and v._fog_bands[i].get_parent() == v.crowd
		if i > 0:
			bands_sorted = bands_sorted and v._fog_bands[i].position.y > v._fog_bands[i - 1].position.y
	ok += _expect(fails, bands_sorted, "четыре полосы тумана не сортируются по глубине вместе с жителями и домами")
	# 2. по всем картам, ширинам экрана, приближениям и положениям камеры
	var bad := PackedStringArray()
	var checked := 0
	var home_def := v.def
	for map_id: String in Campaign.SOLO_MAP_IDS:
		var vd := load(Campaign.MAPS[map_id]) as VillageDef
		v.set_village(vd, vd.shelters.size(), PackedStringArray())
		var expected_flow: Vector2 = GroundFx.RIVER_AXES.get(String(vd.ground), Vector2(0.12, 1.0))
		var actual_flow: Vector2 = v.ground_fx._mat.get_shader_parameter("flow_direction")
		ok += _expect(fails, actual_flow.distance_to(expected_flow.normalized()) < 0.01,
			"%s: материал реки использует направление другой карты" % map_id)
		for vp_w: float in [360.0, 540.0, 720.0, 1080.0]:
			for zoom: float in [1.0, 1.3, 2.0, 2.5]:
				for focus: float in [0.0, 120.0, 360.0, 600.0, 720.0]:
					v.parallax = true
					v.frame_to(Rect2(0, 200, vp_w, vp_w * 0.8), vp_w, 0.0, zoom, focus, true)
					var half := vp_w / (2.0 * v.scale.x)
					var vis_l := v.cam_x - half
					var vis_r := v.cam_x + half
					var tag := "%s/%d/%.1f/%d" % [map_id, int(vp_w), zoom, int(focus)]
					for layer: Array in [[v._backdrop, VillageView.Backdrop.SKY_W, "небо"], [v._forest, VillageView.Backdrop.TREE_W, "лес"]]:
						var bd: VillageView.Backdrop = layer[0]
						var t: float = bd.strip_width(float(layer[1]))
						var cx := VillageView.LOGICAL.x * 0.5 + bd.position.x
						if cx - t * 0.5 > vis_l + 0.5 or cx + t * 0.5 < vis_r - 0.5:
							bad.append("%s: %s не закрывает кадр (%.0f…%.0f, кадр %.0f…%.0f)" % [tag, layer[2], cx - t * 0.5, cx + t * 0.5, vis_l, vis_r])
					for fb: Sprite2D in v._fog_bands:
						var fw := fb.region_rect.size.x * fb.scale.x
						if fb.position.x - fw * 0.5 > vis_l or fb.position.x + fw * 0.5 < vis_r:
							bad.append("%s: туман не закрывает кадр" % tag)
					if v._branches != null and absf(v._branches.position.x) > v._branches.hang() + 0.01:
						bad.append("%s: ветки уехали дальше, чем выступают за край" % tag)
					checked += 1
	ok += checked
	ok += _expect(fails, bad.is_empty(), "параллакс: %d нарушений, например %s" % [bad.size(), "; ".join(bad.slice(0, 5))])
	var weather_before_fog: Dictionary = v.weather_state.duplicate(true)
	v.set_weather({"active": true, "season": Weather.Season.AUTUMN, "precip": Weather.Precip.NONE,
		"fog": 0.9, "wind": 0.2, "power": 0.0, "cover": 0.0, "amb": 0.0})
	var ground_rect := v.def.ground_rect
	var distant_fog := v.fog_depth_strength(ground_rect.position.y + ground_rect.size.y * 0.18)
	var middle_fog := v.fog_depth_strength(ground_rect.position.y + ground_rect.size.y * 0.50)
	var near_fog := v.fog_depth_strength(ground_rect.position.y + ground_rect.size.y * 0.84)
	ok += _expect(fails, distant_fog > middle_fog and middle_fog > near_fog and near_fog > 0.0,
		"дистанционная дымка не ослабевает к переднему плану")
	var strongest_band_alpha := 0.0
	for band: Sprite2D in v._fog_bands:
		strongest_band_alpha = maxf(strongest_band_alpha, band.modulate.a)
	ok += _expect(fails, strongest_band_alpha <= 0.16,
		"туманная полоса закрывает сцену: максимальная непрозрачность %.2f" % strongest_band_alpha)
	ok += _expect(fails, is_equal_approx(float(v._surface._shader.get_shader_parameter("fog_amount")), 0.9)
		and is_equal_approx(float(v.ground_fx._mat.get_shader_parameter("fog_amount")), 0.9),
		"туман не проходит через фон карты и анимированный слой земли/реки")
	var river_material: ShaderMaterial = v.ground_fx._mat
	var river_axis: Vector2 = river_material.get_shader_parameter("flow_direction")
	ok += _expect(fails, absf(river_axis.length() - 1.0) < 0.01,
		"течение реки не получило направление, подходящее текущей карте")
	ok += _expect(fails, is_equal_approx(float(river_material.get_shader_parameter("wind")), 0.2),
		"ветер не передан в материал течения реки")
	var fogged_props := 0
	for child: Node in v.crowd.get_children():
		if child is VillageProp and (child as VillageProp).fog_strength > 0.01:
			fogged_props += 1
	ok += _expect(fails, fogged_props > 0, "здания и реквизит не получают дымку по глубине")
	var distant_actor_fog := v.actor_fog_strength(ground_rect.position.y + ground_rect.size.y * 0.18)
	var near_actor_fog := v.actor_fog_strength(ground_rect.position.y + ground_rect.size.y * 0.84)
	ok += _expect(fails, distant_actor_fog <= 0.30 and distant_actor_fog > near_actor_fog,
		"дымка жителей должна ослабевать к переднему плану и не превышать 0.30 (%.2f)" % distant_actor_fog)
	v.set_weather(weather_before_fog)
	# 3. скорости на экране: сдвиг камеры на dx сдвигает землю на dx*s, лес на 0,9 от этого, туман на 1,05
	var vd2 := load(Campaign.MAPS["default"]) as VillageDef
	v.set_village(vd2, vd2.shelters.size(), PackedStringArray())
	v.parallax = true
	v.frame_to(Rect2(0, 200, 720, 576), 720.0, 0.0, 2.0, 300.0, true)
	var s := v.scale.x
	var ground_a := v.position.x
	var forest_a := v.position.x + (VillageView.LOGICAL.x * 0.5 + v._forest.position.x) * s
	var sky_a := v.position.x + (VillageView.LOGICAL.x * 0.5 + v._backdrop.position.x) * s
	var fog_a := v.position.x + v._fog_bands[0].position.x * s
	var branch_a := v._branches.position.x
	v.frame_to(Rect2(0, 200, 720, 576), 720.0, 0.0, 2.0, 400.0, true)
	var dg := v.position.x - ground_a
	var df := v.position.x + (VillageView.LOGICAL.x * 0.5 + v._forest.position.x) * s - forest_a
	var ds := v.position.x + (VillageView.LOGICAL.x * 0.5 + v._backdrop.position.x) * s - sky_a
	var dfog := v.position.x + v._fog_bands[0].position.x * s - fog_a
	var db := v._branches.position.x - branch_a
	ok += _expect(fails, absf(dg) > 20.0, "камера не сдвинула землю (%.1f)" % dg)
	ok += _expect(fails, absf(df / dg - 0.9) < 0.01 and absf(ds / dg - 0.65) < 0.01 and absf(dfog / dg - 1.05) < 0.01,
		"скорости на экране: лес %.3f (0,9), небо %.3f (0,65), туман %.3f (1,05)" % [df / dg, ds / dg, dfog / dg])
	ok += _expect(fails, db * dg > 0.0 and absf(db) <= 2.0 * v._branches.hang() + 0.01, "ветки сдвинулись %.2f против земли %.2f (должны идти в ту же сторону, но недалеко)" % [db, dg])
	# 4. без параллакса слои на местах при любой камере
	v.parallax = false
	ok += _expect(fails, v._forest.position.x == 0.0 and v._backdrop.position.x == 0.0 and v._fog_bands[0].position.x == VillageView.FOG_X
		and v._branches.position.x == 0.0, "при выключенном параллаксе слои не на местах")
	v.parallax = true
	# 5. экраны: днём параллакс есть, на ночном экране и в меню нет
	v.set_village(home_def, home_def.shelters.size(), PackedStringArray())
	Nav.start_match()
	await _settle(tree)
	Nav.handle_intent(Intent.CONTINUE, {}, Nav.host.current)
	Game._feed_gen += 1
	await _settle(tree)
	var weather_before_player_fog: Dictionary = Nav.village.weather_state.duplicate(true)
	Nav.village.set_weather({"active": true, "season": Weather.Season.AUTUMN, "precip": Weather.Precip.NONE,
		"fog": 0.9, "wind": 0.2, "power": 0.0, "cover": 0.0, "amb": 0.0})
	var player_figure: VillagerFigure = Nav.village.crowd.figures.get(0)
	ok += _expect(fails, player_figure != null and player_figure.fx_fog > 0.0,
		"персонажи не получают туманную тонировку по движущейся глубине")
	Nav.village.set_weather(weather_before_player_fog)
	await _settle(tree)
	ok += _expect(fails, Nav.host.current is DayScreen and Nav.village.parallax, "на дневном экране параллакса нет")
	Nav.show_menu()
	await _settle(tree)
	ok += _expect(fails, not Nav.village.parallax and Nav.village._forest.position.x == 0.0, "в меню слои сдвинуты или параллакс включён")
	_finish(fails, ok, "Параллакс", "лес 0,9, туман 1,05, ветки 1,15, края не открываются на 4 картах, 4 ширинах, 4 приближениях и 5 положениях камеры, в меню слои на местах")


## TASK-090: следы событий на земле. Берутся из журнала, живут до конца главы, не больше шести, не называют виновного.
static func traces() -> void:
	var tree := Nav.get_tree()
	var fails: PackedStringArray = []
	var ok := 0
	# 1. чистая логика на выдуманном журнале
	var log := WorldLog.new()
	for d in range(1, 6):
		log.add(WorldLog.Kind.DIED, d, -1, 10 + d, d - 1, [], true, {"cause": "killed_inside"})
	log.add(WorldLog.Kind.DIED, 5, -1, 20, -1, [], true, {"cause": "killed_street"})
	log.add(WorldLog.Kind.ADMIT, 5, 3, 7, 6, [4], false)                         # игрок не видел
	log.add(WorldLog.Kind.REFUSE, 4, 0, 7, 7, [], false, {"full": false})        # игрок сам хозяин двери
	log.add(WorldLog.Kind.ADMIT, 3, 3, 8, 8, [0, 3], false)                      # игрок свидетель
	var size_before := log.events.size()
	var tr := log.ground_traces(0)
	ok += _expect(fails, tr.size() == WorldLog.TRACE_LIMIT, "следов %d, ждали ровно %d (из журнала больше)" % [tr.size(), WorldLog.TRACE_LIMIT])
	ok += _expect(fails, log.events.size() == size_before and log.ground_traces(0) == tr, "ground_traces меняет журнал или даёт разный ответ")
	var days_ok := true
	for i in range(1, tr.size()):
		days_ok = days_ok and int(tr[i - 1].day) >= int(tr[i].day)
	ok += _expect(fails, days_ok and int(tr[0].day) == 5 and String(tr[0].kind) == "blood", "свежие дни не впереди или кровь не раньше следов: %s" % str(tr))
	var keys_ok := true
	for t: Dictionary in tr:
		keys_ok = keys_ok and t.keys().size() == 4 and not t.has("actor") and not t.has("cause")
	ok += _expect(fails, keys_ok, "в следе есть лишнее: по нему видно виновного")
	var all := log.ground_traces(0, 99)
	var houses_steps := PackedInt32Array()
	for t2: Dictionary in all:
		if t2.kind == "steps":
			houses_steps.append(int(t2.house))
	ok += _expect(fails, houses_steps.has(7) and houses_steps.has(8) and not houses_steps.has(6),
		"следы у дверей: игрок знает о домах 7 и 8, о доме 6 не знает: %s" % str(houses_steps))
	var per_house := {}
	var dup := false
	for t3: Dictionary in all:
		var k := "%s%d" % [t3.kind, int(t3.house) if int(t3.house) >= 0 else 1000 + int(t3.who)]
		dup = dup or per_house.has(k)
		per_house[k] = true
	ok += _expect(fails, not dup, "два следа на одном месте")
	ok += _expect(fails, log.ground_traces(0, 2).size() == 2 and log.ground_traces(0, 0).is_empty() and WorldLog.new().ground_traces(0).is_empty(), "limit или пустой журнал работают неверно")
	# смерть, о которой игрок не знает (не публичная и нет в known), следа не даёт
	var log2 := WorldLog.new()
	log2.add(WorldLog.Kind.DIED, 2, -1, 11, 3, [4], false)
	ok += _expect(fails, log2.ground_traces(0).is_empty() and log2.ground_traces(4).size() == 2, "тайная смерть показана тому, кто о ней не знает")
	# 2. на экране
	Save.set_difficulty("normal")
	Nav.start_match()
	await _settle(tree)
	var m := Game.m
	var v := Nav.village
	m.world.clear()
	var shelters := v.def.shelters.size()
	for d2 in range(1, 4):
		m.world.add(WorldLog.Kind.DIED, d2, -1, d2, d2 % shelters, [], true, {"cause": "killed_inside"})
	Nav._sync_traces(Match.Phase.NIGHT)
	ok += _expect(fails, v.blood_spots.size() == 3 and v.trail_doors.size() == 3, "ночью следы прошлых ночей не лежат: кровь %d, следы %d" % [v.blood_spots.size(), v.trail_doors.size()])
	Nav._sync_traces(Match.Phase.DAY)
	ok += _expect(fails, v.blood_spots.size() == 3, "днём следы пропали")
	for d3 in range(4, 12):
		m.world.add(WorldLog.Kind.DIED, d3, -1, 20 + d3, d3 % shelters, [], true, {"cause": "killed_inside"})
		m.world.add(WorldLog.Kind.DIED, d3, -1, 40 + d3, -1, [], true, {"cause": "killed_street"})
	Nav._sync_traces(Match.Phase.MORNING)
	ok += _expect(fails, v.blood_spots.size() + v.trail_doors.size() <= WorldLog.TRACE_LIMIT and v.blood_spots.size() > 0,
		"на карте %d пятен и %d следов, больше %d нельзя" % [v.blood_spots.size(), v.trail_doors.size(), WorldLog.TRACE_LIMIT])
	Nav._sync_traces(Match.Phase.PROLOGUE)
	ok += _expect(fails, v.blood_spots.is_empty() and v.trail_doors.is_empty(), "в прологе на земле следы")
	m.world.clear()
	Nav._sync_traces(Match.Phase.DAY)
	ok += _expect(fails, v.blood_spots.is_empty() and v.trail_doors.is_empty(), "в новой главе остались следы старой")
	_finish(fails, ok, "Следы событий на земле", "из журнала, до конца главы, не больше шести, виновного не называют, тайное не показано")
