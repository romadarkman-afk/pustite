class_name MorningScreen
extends Screen
## Утро. Отчёт раскрывается построчно: каждая смерть — отдельный удар.

signal death_fx

var revealed := false
var _details: VBoxContainer
var _details_toggle: Button


func screen_id() -> String:
	return "morning"


func is_busy() -> bool:
	return not revealed


func title() -> String:
	return L.t("mo.title")


func mood() -> Vector2:
	return Vector2(0.1, 0.3)


## Рассвет после ночи идёт 3,4 с: небо светлеет, окна гаснут (TASK-079).
func mood_duration() -> float:
	return 3.4


func build() -> void:
	body.alignment = BoxContainer.ALIGNMENT_BEGIN
	var r := m.report
	var deaths := r.deaths()
	var art := TextureRect.new()
	art.name = "MorningView"
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var chapter := String(Game.chapter.get("id", ""))
	var path: String = ScenePlayer.PORTRAIT_PLATES.river
	if chapter == "a1c2" or chapter.begins_with("a2") or chapter.begins_with("a3") or chapter.begins_with("a4"):
		path = Scenes.art(chapter)
	elif m.village.ground == "ground_monastery":
		path = Scenes.art("a3c1")
	elif m.village.ground == "ground_station":
		path = Scenes.art("a4c1")
	elif m.village.ground == "ground_mill":
		path = Scenes.art("a2c1")
	if ResourceLoader.exists(path):
		art.texture = load(path) as Texture2D
		body.add_child(art)
		var fit := func() -> void: fit_illustration.call_deferred(art, 96.0, 0.49, 0.92)
		resized.connect(fit)
		scroll.resized.connect(fit)
		fit.call()
	else:
		art.free()
	var head := W.label(
		L.t("mo.all_alive") if deaths.is_empty()
		else (L.t("mo.one_dead") if deaths.size() == 1 else L.t("mo.dead_n", {"n": deaths.size()})),
		&"Title")
	head.add_theme_font_size_override("font_size", ThemeFactory.fs(30))
	body.add_child(head)
	var overview := HFlowContainer.new()
	overview.add_theme_constant_override("h_separation", 20)
	for entry: Array in [
		["people", L.t("mo.metric_alive", {"n": m.alive().size()})],
		["skull", L.t("mo.metric_lost", {"n": deaths.size()})],
	]:
		var stat := W.icon_line(entry[0], entry[1], &"Small", 32.0)
		var value := stat.get_child(1) as Label
		value.autowrap_mode = TextServer.AUTOWRAP_OFF
		var tile := W.panel(&"Card")
		tile.add_child(stat)
		overview.add_child(tile)
	overview.name = "MorningOverview"
	body.add_child(overview)
	if not deaths.is_empty():
		var portraits := HFlowContainer.new()
		for death in deaths:
			var v: Villager = death.who
			if v != null:
				var tile := W.vbox(4)
				tile.custom_minimum_size.x = 78
				tile.add_child(W.portrait(v, Vector2(58, 78), Color(0.67, 0.70, 0.72)))
				var name := W.label(v.name, &"Small")
				name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				tile.add_child(name)
				portraits.add_child(tile)
		if portraits.get_child_count() > 0:
			body.add_child(portraits)
			for i in range(portraits.get_child_count()):
				Juice.pop_in(portraits.get_child(i) as Control, i * 0.15)
		else:
			portraits.free()
	# тебя не стало этой ночью — сразу видно почему: кто был рядом, кто открыл дверь
	# первая глава началась со стука: цели главы — после первой ночи, когда игрок уже понял, что тут происходит
	if bool(Game.chapter.get("cold_open", false)) and m.day == 1:
		body.add_child(PrologueScreen.goals_card(m, Game.chapter, {}))
	if you_died():
		body.add_child(you_dead_card(r))
		Sfx.set_music(&"", 0.3)

	var toggle := W.button(L.t("mo.details"), &"Ghost", 45)
	_details_toggle = toggle
	toggle.name = "NightDetailsToggle"
	toggle.toggle_mode = true
	body.add_child(toggle)
	_details = W.vbox(9)
	_details.name = "NightDetails"
	_details.hide()
	body.add_child(_details)
	if you_died():
		for reason: String in Recap.death_lines(m, m.player_death, r).slice(1):
			_details.add_child(W.label(reason, &"Small"))
	toggle.toggled.connect(func(open: bool) -> void:
		if open and is_instance_valid(_chapter_strip):
			Save.mark_hint("guide_morning")
			clear_chapter_strip()
		_details.visible = open
		toggle.text = L.t("mo.hide_details" if open else "mo.details")
		if not open:
			scroll.scroll_vertical = 0)
	bell_lines()
	_scene_then_reveal(r)


## «Колокол» (TASK-028): сколько раз ночью бил колокол. Число ударов — номер дома в списке убежищ.
## Слышно и видно: удары звучат, и то же самое написано словами.
func bell_lines() -> void:
	for n: int in m.last_bells:
		var l := W.label(L.t("mo.bell", {"n": n}), &"Hint")
		l.name = "Bell%d" % n
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_details.add_child(l)
	if not m.last_bells.is_empty() and not Juice.instant:
		_ring.call_deferred(m.last_bells[0])


func _ring(n: int) -> void:
	for i in range(n):
		if not is_inside_tree():
			return
		Sfx.play(&"bell", 1.0, -6.0)
		await get_tree().create_timer(0.9).timeout


## Сцена утра (TASK-013, TASK-014): после первой ночи главы «Стук» — одно из трёх утр,
## в кампании после гибели близкого — сцена того, кто остался. Одна полная сцена за утро,
## остальные утраты — короткими карточками.
var scene_shown := ""


func _scene_then_reveal(r: NightReport) -> void:
	var sc := morning_scene(m, r)
	if not sc.is_empty() and not you_died():
		scene_shown = String(sc.id)
		var choice: String = await ScenePlayer.play(self, sc, m)
		if choice == ScenePlayer.CANCELLED:
			return
		scene_chosen(sc, choice)
		var reply := Scenes.first_morning_reply(m, sc, choice)
		if not reply.is_empty():
			var reply_result := await ScenePlayer.play(self, reply, m)
			if reply_result == ScenePlayer.CANCELLED:
				return
	if m.day == 1 and scene_shown != "a2c1_ledger" and not you_died() and not Game.scenes_done.has("chapter_crossroads"):
		Game.scenes_done["chapter_crossroads"] = true
		var crossroads := Scenes.chapter_crossroads(m, String(Game.chapter.get("id", "")), Game.director)
		if not crossroads.is_empty():
			var answer: String = await ScenePlayer.play(self, crossroads, m)
			if answer == ScenePlayer.CANCELLED:
				return
			if Game.director != null:
				Game.director.crossroads_answer(m.get_villager(int(crossroads.target)), answer)
	var promise_scene_shown := false
	if not Game.chapter.is_empty() and not you_died() and not Game.scenes_done.has("promise_reckoning_%d" % m.day):
		var reckoning := Scenes.broken_promise_scene(m)
		if not reckoning.is_empty():
			promise_scene_shown = true
			Game.scenes_done["promise_reckoning_%d" % m.day] = true
			var response: String = await ScenePlayer.play(self, reckoning, m)
			if response == ScenePlayer.CANCELLED:
				return
			if Game.director != null:
				Game.director.promise_reckoning(m.get_villager(int(reckoning.target)), response)
	if not promise_scene_shown and not Game.chapter.is_empty() and not you_died() and not Game.scenes_done.has("promise_kept_%d" % m.day):
		var kept := Scenes.kept_promise_scene(m)
		if not kept.is_empty():
			Game.scenes_done["promise_kept_%d" % m.day] = true
			var thanks: String = await ScenePlayer.play(self, kept, m)
			if thanks == ScenePlayer.CANCELLED:
				return
			if Game.director != null:
				Game.director.promise_kept_response(m.get_villager(int(kept.target)), thanks)
	if Campaign.story_preview() and not you_died() and m.player().alive:
		var stages: Array[Dictionary] = []
		if m.chapter_id == "a1c2":
			stages = ActOne.inquiries(m)
		elif m.chapter_id == "a1c3":
			stages = ActOne.ferry_inspection(m)
		for stage: Dictionary in stages:
			if m.act_one_choices.has(stage.id):
				continue
			var answer := await ScenePlayer.play(self, stage, m)
			if answer == ScenePlayer.CANCELLED:
				return
			var reply := ActOne.fog_reply(m, stage, answer) if m.chapter_id == "a1c2" else ActOne.ferry_reply(m, stage, answer)
			if not reply.is_empty() and await ScenePlayer.play(self, reply, m) == ScenePlayer.CANCELLED:
				return
	await _guest_comics()
	if not is_instance_valid(self):
		return
	_reveal(r)


## Утро разгадки гостя (TASK-106): колода комикса «человек» или «упырь». Раз на гостя, повторы по настройке.
func _guest_comics() -> void:
	if not Save.comics_on or (Juice.instant and not SlidePlayer.instant_play):
		return
	for c: Dictionary in Guests.morning_clues(m):
		if not bool(c.reveal):
			continue
		var v: Villager = c.who
		var gid := String(Slides.GUEST_BY_GAME.get(v.guest_id, ""))
		if gid.is_empty():
			continue
		await SlidePlayer.play(self, "guest_%s_%s" % [gid, "upyr" if v.is_upyr else "human"])
		if not is_inside_tree() or is_locked():
			return


static func morning_scene(mm: Match, r: NightReport) -> Dictionary:
	if Game.chapter.is_empty():
		return {}
	if String(Game.chapter.get("id", "")) == "a1c1" and mm.day == 1:
		return Scenes.first_morning(mm)
	# «Имя на доске» (TASK-019): первое утро главы «Прощание» после первой ночи; утрата подождёт карточкой
	var ch := String(Game.chapter.get("id", ""))
	if not mm.player().alive:
		return _grief_scene(mm, r)
	if ch == "a2c1" and mm.day == 1 and not Game.scenes_done.has("mill_ledger"):
		var ledger := Scenes.mill_ledger(mm, Game.director)
		if not ledger.is_empty():
			Game.scenes_done["mill_ledger"] = true
			return ledger
	if ch == "a1c3" and not Game.board_done:
		Game.board_done = true
		return Scenes.board(mm)
	# акт II (TASK-022–024): могила у «Чужаков», лодка в «Половодье», тайна мельника на следующее утро
	if ch == "a2c2" and not Game.scenes_done.has("grave"):
		Game.scenes_done["grave"] = true
		return Scenes.grave(mm)
	if ch == "a2c3" and not Game.scenes_done.has("flood") and mm.day + 1 == mm.flood_day:
		Game.scenes_done["flood"] = true
		return Scenes.flood(mm)
	if ch == "a2c3" and not Game.scenes_done.has("miller") and mm.day >= 2:
		Game.scenes_done["miller"] = true
		return Scenes.miller_secret(mm)
	# акт III (TASK-028, 029): книга Анфисы, крипта, суд Игната
	if ch == "a3c2" and not Game.scenes_done.has("crossed"):
		Game.scenes_done["crossed"] = true
		return Scenes.crossed_book(mm)
	if ch == "a3c3" and not Game.scenes_done.has("crypt"):
		Game.scenes_done["crypt"] = true
		return Scenes.crypt(mm)
	# акт IV (TASK-086): первое утро второй главы: в тумане два огня
	if ch == "a4c2" and not Game.scenes_done.has("lights") and mm.day == 1:
		Game.scenes_done["lights"] = true
		return Scenes.headlights(mm)
	# акт IV (TASK-034): союзник на перроне
	if ch == "a4c3" and not Game.scenes_done.has("betray") and mm.day >= 2 and Game.director != null and not mm.train_betrayal().is_empty():
		Game.scenes_done["betray"] = true
		return Scenes.betrayal(mm, mm.get_villager(mm.betrayer_id))
	if ch == "a3c3" and not Game.scenes_done.has("trial") and mm.day >= 2:
		Game.scenes_done["trial"] = true
		return Scenes.trial(mm, Campaign.story_preview())
	return _grief_scene(mm, r)


static func _grief_scene(mm: Match, r: NightReport) -> Dictionary:
	for e: NightReport.Entry in r.deaths():
		if e.who == null or e.who.is_player:
			continue
		for kin: Villager in mm.kin_of(e.who):
			if not kin.is_player and kin.guest_id.is_empty() and kin.story_id >= 0:
				return Scenes.grief(kin, e.who)
	return {}


## Выбор в сцене утра: ответ у доски, куда плывёт лодка, что делать с тайной мельника.
## Сам выбор уже в журнале мира (ScenePlayer пишет CHOICE), здесь — последствия.
static func scene_chosen(sc: Dictionary, choice: String) -> void:
	if Game.m == null:
		return
	var d := Game.director
	var id := String(sc.get("id", ""))
	if id.begins_with("a1c1_morning_") and d != null:
		d.first_morning_answer(Game.m.get_villager(int(sc.get("person_id", -1))), choice)
	match id:
		"a1c3_board":
			if d != null and not choice.is_empty():
				var teller := Game.m.get_villager(int(sc.get("teller", -1)))
				if Campaign.story_preview():
					var knowledge := {}
					if choice == "confess":
						for person: Villager in Game.m.alive_bots():
							knowledge[CampaignDoorMemory.identity(person)] = true
					elif choice == "private" and teller != null:
						knowledge[CampaignDoorMemory.identity(teller)] = true
					Game.m.act_one_choices["board"] = {"choice": choice, "knows": knowledge}
				d.board_answer(teller, choice)
		"a2c1_ledger":
			if d != null and not choice.is_empty():
				d.ledger_first_answer(Game.m.get_villager(int(sc.get("target", -1))), choice)
		"a2c2_grave", "a2c2_ledger":
			if d != null:
				d.grave_found(int(sc.get("hunter", -1)))
				if id == "a2c2_ledger" and not choice.is_empty():
					d.ledger_reckoning(Game.m.get_villager(int(sc.get("target", -1))), choice)
		"a2c3_flood":
			if choice.begins_with("h"):
				Game.m.flood_choice = int(choice.substr(1))
		"a2c3_miller":
			if d != null and not choice.is_empty():
				d.miller_answer(choice)
		"a4c3_betray":
			if d != null and not choice.is_empty():
				d.betrayal_answer(choice)
		"a3c3_trial":
			if d != null:
				d.trial_result(bool(sc.get("acquit", true)))


func you_died() -> bool:
	return m.player_death != null and m.report != null and m.report.entries.has(m.player_death)


## Экран твоей смерти (Task 55): портрет, кто не открыл, что ты слышал последним, что будет без тебя.
func you_dead_card(r: NightReport) -> PanelContainer:
	var e := m.player_death
	var card := W.panel(&"Sheet")
	card.name = "WhyDead"
	var row := W.hbox(14)
	card.add_child(row)
	row.add_child(W.portrait(m.player(), Vector2(74, 136), Color(0.55, 0.5, 0.56)))
	var box := W.vbox(6)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(box)
	var t := W.label(L.t("mo.you_dead"), &"Speaker")
	t.add_theme_color_override("font_color", ThemeFactory.BLOOD)
	box.add_child(t)
	box.add_child(W.label(L.t("mo.why"), &"Small"))
	var reasons := Recap.death_lines(m, e, r)
	if not reasons.is_empty():
		box.add_child(W.label(reasons[0], &"Small"))
	var heard := W.label(last_heard(m, e), &"Tale")
	heard.name = "LastHeard"
	box.add_child(heard)
	var left := W.label(L.t("mo.without_you", {"n": m.alive().size(), "u": m.upyri_alive()}), &"Hint")
	left.name = "WithoutYou"
	box.add_child(left)
	return card


## Что игрок слышал последним — по тому, как погиб.
static func last_heard(mm: Match, e: NightReport.Entry) -> String:
	var args := {"house": mm.house_name(e.house) if e.house >= 0 else "", "who": e.killer if e.killer != null else e.host}
	match e.kind:
		NightReport.Kind.KILLED_STREET:
			return L.t("mo.heard_street", args)
		NightReport.Kind.KILLED_INSIDE:
			return L.t("mo.heard_inside", args) if e.killer != null else L.t("mo.heard_alone", args)
		NightReport.Kind.KILLED_CREATURE:
			return L.t("mo.heard_creature", args)
		NightReport.Kind.KILLED_MIMIC:
			return L.t("mo.heard_mimic", {"who": e.voice if e.voice != null else e.host})
	return L.t("mo.heard_alone", args)


func _reveal(r: NightReport) -> void:
	if not is_inside_tree():
		await ready
	await get_tree().process_frame
	if not is_instance_valid(self) or not is_inside_tree():
		return
	# каждая строка сводки — карточка со значком события: смерть видно до того, как прочитал
	var lines: Array[Array] = []
	for e: NightReport.Entry in r.entries:
		if e.is_death():
			lines.append([_text(e), &"Body", true, _glyph(e), e.who, e.kind])
	for e: NightReport.Entry in r.entries:
		if not e.is_death():
			var style: StringName = &"Body" if e.kind == NightReport.Kind.SURVIVED_STREET else &"Small"
			lines.append([_text(e), style, false, _glyph(e)])
	if m.night_event != Match.Event.NONE:
		lines.append([Match.event_text(m.night_event), &"Small", false, event_glyph(m.night_event)])
	if not lines.is_empty() and not you_died() and (lines[0][2] or lines[0][3] != "street"):
		var key_event := W.panel(&"Card")
		key_event.set_meta("entry", true)
		key_event.add_child(W.icon_line(lines[0][3], lines[0][0], &"Body", 34))
		body.add_child(key_event)
		body.move_child(key_event, _details.get_index() - 1)
	var returns := r.entries.filter(func(e: NightReport.Entry) -> bool:
		return e.kind == NightReport.Kind.SURVIVED_STREET and e.who != null and not e.who.is_player)
	if not you_died() and not returns.is_empty():
		var named := Scenes.first_night_returner(m) if m.day == 1 else null
		var returned: NightReport.Entry = returns[0]
		for e: NightReport.Entry in returns:
			if e.who == named:
				returned = e
				break
		var banner := W.panel(&"Page")
		banner.name = "MorningReturn"
		var warning := W.vbox(6)
		banner.add_child(warning)
		var notice := L.t("mo.street_ok", {"who": returned.who})
		warning.add_child(W.icon_line("mark_street", notice, &"Body", 36))
		warning.add_child(W.label(L.t("diary.return_follow", {"who": returned.who}), &"Small"))
		var notebook := W.wrap(W.button(L.t("day.diary") + " •", &"RowOn"))
		notebook.pressed.connect(func() -> void:
			if not is_locked():
				DiarySheet.open(self, m, director))
		warning.add_child(notebook)
		body.add_child(banner)
		body.move_child(banner, _details.get_index() - 1)

	for l: Array in lines:
		if not is_instance_valid(self):
			return
		var lost: Villager = l[4] if l.size() > 4 else null
		var card: Control
		if lost != null and not lost.is_player:
			card = loss_card(lost, l[0])
		else:
			card = W.panel(&"Card")
			card.add_child(W.icon_line(l[3], l[0], l[1], 44, ThemeFactory.BLOOD if l[2] else Color(0, 0, 0, 0)))
		card.set_meta("entry", true)
		_details.add_child(card)
	for clue: Dictionary in Guests.morning_clues(m):
		_details.add_child(guest_card(clue))
	if you_died():
		Juice.haptic(Juice.Haptic.DEATH)
		Sfx.play_grief_cue()
		death_fx.emit()
	elif not r.deaths().is_empty():
		Juice.haptic(Juice.Haptic.DEATH)
		Sfx.play(&"death", 1.0, -5.0)
		death_fx.emit()
	var resource_lines := m.resource_info_lines()
	if m.resource_report_visible and not resource_lines.is_empty():
		var resource_card := W.panel(&"Card")
		var resource_box := W.vbox(6)
		resource_box.add_child(W.label(L.t("supply.report.title"), &"Speaker"))
		for row: Array in resource_lines:
			resource_box.add_child(W.label(String(row[1]), &"Small"))
		resource_card.add_child(resource_box)
		_details.add_child(resource_card)
	_details.add_child(people_strip())
	var dead := you_died() and m.phase == Match.Phase.MORNING and m.winner == Match.Team.NONE
	var next := W.button(L.t("mo.watch") if dead else L.t("ui.next"))
	next.pressed.connect(func() -> void: commit(Intent.CONTINUE))
	footer.add_child(next)
	Juice.pop_in(next)
	if dead:
		var stop := W.button(L.t("mo.finish"), &"Ghost")
		stop.name = "SkipToEnd"
		stop.pressed.connect(func() -> void: commit(Intent.SKIP_TO_END))
		footer.add_child(stop)
	revealed = true
	if not you_died():
		show_chapter_strip("morning", "guide.recap.short", [_details_toggle])
		if is_instance_valid(_chapter_strip):
			body.move_child(_chapter_strip, _details_toggle.get_index() - 1)


## Сцена утраты: портрет, кем был человек, его последние слова и как горюют близкие.
func loss_card(lost: Villager, what: String) -> PanelContainer:
	var card := W.panel(&"Sheet")
	card.name = "Loss_%d" % lost.id
	card.set_meta("loss", lost.id)
	var row := W.hbox(14)
	card.add_child(row)
	row.add_child(W.portrait(lost, Vector2(70, 128), Color(0.72, 0.7, 0.76)))   # выцветший, как старая карточка
	var info := W.vbox(6)
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var name_l := W.label(lost.name, &"Speaker")
	name_l.add_theme_color_override("font_color", ThemeFactory.BLOOD)
	info.add_child(name_l)
	info.add_child(W.label(SocialContent.person_title(lost), &"Small"))
	info.add_child(W.label(what, &"Body"))
	if not lost.last_words.is_empty():
		var words := W.label("«%s»" % lost.last_words, &"Tale")
		words.name = "LastWords"
		info.add_child(words)
	for kin: Villager in m.mourners(lost):
		var g := W.label(grief_line(kin, lost), &"Hint")
		g.name = "Mourner_%d" % kin.id
		info.add_child(g)
	return card


## Что узнали о госте этим утром: улика или разгадка тайны (Task 60).
func guest_card(c: Dictionary) -> PanelContainer:
	var v: Villager = c.who
	var card := W.panel(&"Card")
	card.name = "Guest_" + v.guest_id
	card.set_meta("entry", true)
	card.set_meta("loss", true)              # своя раскладка с портретом — не строка сводки
	var row := W.hbox(14)
	card.add_child(row)
	row.add_child(W.portrait(v, Vector2(56, 102)))
	var box := W.vbox(4)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(box)
	var head := W.label(L.t("mo.guest_reveal" if bool(c.reveal) else "mo.guest", {"who": v}), &"Speaker")
	if bool(c.reveal):
		head.add_theme_color_override("font_color", ThemeFactory.LAMP)
	box.add_child(head)
	box.add_child(W.label(String(c.text), &"Small"))
	Juice.pop_in(card)
	return card


## Как близкий переживает утрату: муж/жена, родитель, ребёнок.
static func grief_line(kin: Villager, lost: Villager) -> String:
	var key := "grief.partner"
	if kin.partner_id != lost.id:
		key = "grief.parent" if kin.age > lost.age else "grief.child"
	return L.t(key, {"kin": kin, "lost": lost})


## Значок события ночи: туман, луна, тишина, ливень.
static func event_glyph(e: Match.Event) -> String:
	match e:
		Match.Event.FOG: return "fog"
		Match.Event.MOON: return "moon"
		Match.Event.QUIET: return "quiet"
		Match.Event.RAIN: return "rain"
	return "info"


## Значок строки сводки: по нему видно, что случилось, ещё до чтения.
func _glyph(e: NightReport.Entry) -> String:
	match e.kind:
		NightReport.Kind.KILLED_STREET: return "street"
		NightReport.Kind.KILLED_ALONE: return "alone"
		NightReport.Kind.KILLED_INSIDE: return "skull"
		NightReport.Kind.KILLED_CREATURE: return "claw"
		NightReport.Kind.KILLED_MIMIC: return "mimic"
		NightReport.Kind.SURVIVED_STREET: return "street_ok"
		NightReport.Kind.SURVIVED_ALONE: return "alone"
		NightReport.Kind.CLEAN_ROOM: return "safe"
		NightReport.Kind.LIAR: return "liar"
		NightReport.Kind.TALISMAN_WORN:
			var lvl: int = m.talisman[e.house] if e.house >= 0 and e.house < m.talisman.size() else 1
			return "talisman_cracked" if lvl > 0 else "talisman_broken"
		NightReport.Kind.SAVED: return "heal"
		NightReport.Kind.TUNNEL: return "tunnel"
		NightReport.Kind.MIMIC_SPARED: return "mimic"
		NightReport.Kind.MIMIC_KNOCK: return "knock"
	return "info"


func _text(e: NightReport.Entry) -> String:
	var v := e.who
	var house := m.house_name(e.house) if e.house >= 0 else ""
	var a := {"who": v, "house": house}
	if e.cause == "boat" or e.cause == "boat_back":
		return L.t("mo.sent" if e.cause == "boat" else "mo.sent_back", a)
	if e.cause == "river":
		return L.t("mo.river_dead" if e.is_death() else "mo.river_ok", a)
	match e.kind:
		NightReport.Kind.KILLED_STREET:
			return L.t("mo.street_dead", a)
		NightReport.Kind.KILLED_ALONE:
			return L.t("mo.alone_dead", a)
		NightReport.Kind.KILLED_INSIDE:
			a["others"] = e.others
			return L.t("mo.killed", a)
		NightReport.Kind.SURVIVED_STREET:
			return L.t("mo.street_ok", a) + " " + L.t("mo.street_return_clue")
		NightReport.Kind.SURVIVED_ALONE:
			return L.t("mo.alone_ok", a)
		NightReport.Kind.CLEAN_ROOM:
			a["list"] = e.others
			return L.t("mo.clean", a)
		NightReport.Kind.LIAR:
			a["said"] = m.house_name(e.said_house)
			return L.t("mo.liar", a)
		NightReport.Kind.KILLED_CREATURE:
			return L.t("mo.creature", a)
		NightReport.Kind.TALISMAN_WORN:
			var lvl: int = m.talisman[e.house] if e.house >= 0 and e.house < m.talisman.size() else 1
			return L.t("mo.talisman_cracked" if lvl > 0 else "mo.talisman_broken", a)
		NightReport.Kind.SAVED:
			var hl: Villager = e.others[0]
			a["h"] = hl
			a["healer"] = Match.healer_named(hl)
			return L.t("mo.saved_" + (e.cause if e.cause in ["upyr", "creature", "mimic"] else "upyr"), a)
		NightReport.Kind.TUNNEL:
			a["from"] = m.house_name(e.said_house)
			return L.t("mo.tunnel", a)
		NightReport.Kind.KILLED_MIMIC:
			a["voice"] = e.voice
			return L.t("mo.mimic_kill", a)
		NightReport.Kind.MIMIC_SPARED:
			a["voice"] = e.voice
			return L.t("mo.mimic_spared", a)
		NightReport.Kind.MIMIC_KNOCK:
			a["voice"] = e.voice
			if e.voice.alive and e.voice.night_house >= 0:
				a["away"] = m.house_name(e.voice.night_house)
				return L.t("mo.mimic_knock_away", a)
			return L.t("mo.mimic_knock", a)
	return ""


func ambience() -> StringName:
	return &"amb_day"


func music() -> StringName:
	return &"theme_pair" if Sfx.has_theme(&"theme_pair") and lost_partner() else &""


## Этим утром кто-то из живых потерял пару: играет тема пары, если файл темы есть.
func lost_partner() -> bool:
	if m == null or m.report == null:
		return false
	for e: NightReport.Entry in m.report.deaths():
		if e.who == null:
			continue
		for kin: Villager in m.mourners(e.who):
			if kin.partner_id == e.who.id:
				return true
	return false
