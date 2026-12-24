class_name PrologueScreen
extends Screen

var revealed := false
var _beat := 0
var _beat_title: Label
var _beat_text: Label
var _beat_card: Control
var _cast: VBoxContainer
var _go: Button
var _skip: Button
var _reveal_nodes: Array = []


func screen_id() -> String:
	return "prologue"


func is_busy() -> bool:
	return not revealed


func title() -> String:
	return L.t("prologue.title")


func mood() -> Vector2:
	return Vector2(0.9, 0.9)


func build() -> void:
	_beat = 0
	_reveal_nodes.clear()
	body.add_theme_constant_override("separation", 8)
	_beat_card = W.panel(&"Sheet")
	_beat_card.custom_minimum_size.x = 0.0
	_beat_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var beat_box := W.vbox(10)
	beat_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_beat_title = W.label("", &"Title")
	_beat_title.add_theme_font_size_override("font_size", ThemeFactory.fs(22))
	_beat_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_beat_text = W.label("", &"Tale")
	_beat_text.add_theme_font_size_override("font_size", ThemeFactory.fs(15))
	_beat_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	beat_box.add_child(_beat_title)
	beat_box.add_child(_beat_text)
	_beat_card.add_child(beat_box)
	body.add_child(_beat_card)
	_cast = W.vbox(12)
	_cast.visible = false
	body.add_child(_cast)
	_show_beat()
	var you := m.player()
	var chapter_id := String(Game.chapter.get("id", ""))
	var story_mode := not chapter_id.is_empty()
	_add_illustration(_cast, 0.22)
	var role := W.label(L.t("prologue.upyr" if you.is_upyr else "prologue.human"), &"Title")
	role.name = "RandomRoleTitle"
	role.add_theme_font_size_override("font_size", ThemeFactory.fs(22))
	if you.is_upyr:
		role.add_theme_color_override("font_color", ThemeFactory.BLOOD)
	role.modulate.a = 0.0
	role.visible = not story_mode
	_cast.add_child(role)

	var story := W.label(
		L.t("prologue.upyr_text" if you.is_upyr else "prologue.human_text"),
		&"Tale")
	story.name = "RandomRoleStory"
	story.add_theme_font_size_override("font_size", ThemeFactory.fs(15))
	story.modulate.a = 0.0
	story.visible = not story_mode
	_cast.add_child(story)

	var role_l := W.panel(&"Card")
	role_l.name = "ChapterRole"
	role_l.modulate.a = 0.0
	var role_description := _role_text(you)
	var role_copy := W.vbox(5)
	role_copy.add_child(W.label(L.t("prologue.role_title"), &"Speaker"))
	role_copy.add_child(W.label(role_description, &"Small"))
	role_l.add_child(role_copy)
	role_l.visible = not role_description.is_empty() and not story_mode
	_cast.add_child(role_l)

	var campaign_context := W.panel(&"Card")
	campaign_context.name = "CampaignContext"
	var campaign_copy := W.vbox(5)
	if story_mode:
		campaign_copy.add_child(W.label(L.t("camp.%s.title" % chapter_id), &"Speaker"))
		campaign_copy.add_child(W.label(L.t("camp.%s.desc" % chapter_id), &"Small"))
	campaign_context.add_child(campaign_copy)
	campaign_context.modulate.a = 0.0
	campaign_context.visible = story_mode
	_cast.add_child(campaign_context)

	var case_card := W.panel(&"Card")
	case_card.name = "CaseFile"
	var case_text := W.vbox(3)
	case_text.add_child(W.label(SocialContent.case_title(m.case_id), &"Speaker"))
	case_text.add_child(W.label(SocialContent.case_hook(m.case_id), &"Small"))
	case_card.add_child(case_text)
	case_card.modulate.a = 0.0
	case_card.visible = not story_mode
	_cast.add_child(case_card)

	if m.rule != "":
		var dl := W.icon_line(_event_glyph(Challenge.night_event(m.rule)) if Challenge.night_event(m.rule) != Match.Event.NONE else "bell",
			L.t("daily.title") + ": " + Challenge.title(m.rule) + ". " + Challenge.text(m.rule), &"Hint")
		dl.name = "Daily"
		_cast.add_child(dl)
	var facts := W.label(L.t("prologue.facts", {"p": m.config.players, "u": m.config.monsters,
		"s": m.config.shelters, "c": m.config.capacity, "n": m.config.nights}), &"Small")
	facts.name = "LobbyFacts"
	facts.add_theme_font_size_override("font_size", ThemeFactory.fs(13))
	facts.modulate.a = 0.0
	facts.visible = not story_mode
	_cast.add_child(facts)
	var provision_card: Control
	if not m.provision_legacy.is_empty():
		provision_card = W.panel(&"Card")
		provision_card.modulate.a = 0.0
		provision_card.add_child(W.label(L.t("supply.legacy." + m.provision_legacy), &"Small"))
		_cast.add_child(provision_card)
	_go = W.button(L.t("ui.next"), &"Primary", 58)
	_go.name = "PrologueNext"
	_go.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_go.pressed.connect(_advance)
	_skip = W.button(L.t("ui.skip"), &"Ghost", 48)
	_skip.name = "SkipIntro"
	_skip.add_theme_font_size_override("font_size", ThemeFactory.fs(12))
	_skip.custom_minimum_size.x = maxf(96.0, W.button_need(_skip))
	_skip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_skip.pressed.connect(_skip_intro)
	var actions := W.hbox(8)
	actions.add_child(_skip)
	actions.add_child(_go)
	footer.add_child(actions)
	_reveal_nodes = [role, story, role_l, case_card, facts, campaign_context]
	if not Game.chapter.is_empty() and not bool(Game.chapter.get("cold_open", false)):
		var goals := goals_card(m, Game.chapter, {})
		goals.modulate.a = 0.0
		_cast.add_child(goals)
		_reveal_nodes.append(goals)
	if provision_card != null:
		_reveal_nodes.append(provision_card)
	if _comics_due() or _act_prologue_due() or _fog_arrivals_due():
		_play_intros.call_deferred()


## Первая глава акта II–IV открывается сценой: место, погода, первый звук (TASK-084–086). Раз за партию.
func _act_prologue_due() -> bool:
	var ch := String(Game.chapter.get("id", ""))
	return not Game.chapter.is_empty() and Scenes.ACT_FIRST_CHAPTER.get(int(Game.chapter.get("act", 0)), "") == ch \
		and not Game.scenes_done.has("act_prologue")


## Комиксы перед главой (TASK-106): предыстория один раз в начале кампании, вход в акт на первой главе акта, вход в главу.
## Раз за партию. Самотесты комиксы не показывают, пока тест сам их не включит.
func _comics_due() -> bool:
	return not Game.chapter.is_empty() and not Game.scenes_done.has("comics_intro") and Save.comics_on \
		and (not Juice.instant or SlidePlayer.instant_play)


## Прежняя сцена акта заменена комиксом, если комиксы включены и колода есть (даже когда её уже видели).
func _act_comics_cover() -> bool:
	var act := int(Game.chapter.get("act", 0))
	return Save.comics_on and (not Juice.instant or SlidePlayer.instant_play) and Slides.has_deck("act%d_intro" % act)


func _fog_arrivals_due() -> bool:
	return String(Game.chapter.get("id", "")) == "a1c2" and not Game.scenes_done.has("fog_arrivals")


func _play_intros() -> void:
	if not is_inside_tree() or is_locked():
		return
	if _comics_due():
		Game.scenes_done["comics_intro"] = true
		var id := String(Game.chapter.get("id", ""))
		var act := int(Game.chapter.get("act", 0))
		if id == "a1c1":
			await SlidePlayer.play(self, "prologue")
			if not is_inside_tree() or is_locked():
				return
		if id.ends_with("c1"):
			await SlidePlayer.play(self, "act%d_intro" % act)
			if not is_inside_tree() or is_locked():
				return
		await SlidePlayer.play(self, "%s_intro" % id)
		if not is_inside_tree() or is_locked():
			return
	if _act_prologue_due() and not _act_comics_cover():
		await _play_act_prologue()
	if is_inside_tree() and not is_locked() and _fog_arrivals_due() and Game.m == m:
		var intro := Scenes.fog_arrivals(m)
		if not intro.is_empty():
			var outcome := await ScenePlayer.play(self, intro, m)
			if outcome != ScenePlayer.CANCELLED and is_inside_tree() and Game.m == m:
				Game.scenes_done["fog_arrivals"] = true


func _play_act_prologue() -> void:
	if not is_inside_tree():
		return
	Game.scenes_done["act_prologue"] = true
	await ScenePlayer.play(self, Scenes.act_prologue(int(Game.chapter.get("act", 0)), m), m)


func _show_beat() -> void:
	if _beat == 0 and _beat_card.find_child("Art", true, false) == null:
		_add_illustration(_beat_card.get_child(0) as Control, 0.68)
	_show_narrator()
	var beats := _beats()
	_beat_title.text = String(beats[_beat][0])
	_beat_text.text = String(beats[_beat][1])
	Juice.pop_in(_beat_card, 0.06)


func _add_illustration(box: Control, fraction: float) -> void:
	var tex := Campaign.art(String(Game.chapter.id)) if not Game.chapter.is_empty() else null
	if tex == null:
		tex = load("res://assets/scenes/menu_winter_door.png") as Texture2D
	if tex == null:
		return
	var art := TextureRect.new()
	art.name = "Art"
	art.texture = tex
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fit := func() -> void: fit_illustration.call_deferred(art, 145.0, fraction)
	scroll.resized.connect(fit)
	body.minimum_size_changed.connect(fit)
	art.visibility_changed.connect(fit)
	box.add_child(art)
	box.move_child(art, 0)
	fit.call()


## Рассказчик главы: на второй странице сцены рядом с текстом его портрет и имя.
## Акт III — брат Игнат из монастыря, акт IV — смотритель станции.
const NARRATORS := {2: ["npc.miller.name", ""], 3: ["narr.ignat", "res://assets/folk/npc_abbot.png"], 4: ["narr.keeper", "res://assets/folk/npc_stationmaster.png"]}


func _show_narrator() -> void:
	var old := _beat_card.find_child("Narrator", true, false)
	var act := int(Game.chapter.get("act", 0)) if not Game.chapter.is_empty() else 0
	var on := _beat == 1 and NARRATORS.has(act)
	if old != null:
		(old as Control).visible = on
		return
	if not on:
		return
	var n: Array = NARRATORS[act]
	var row := W.hbox(14)
	row.name = "Narrator"
	var pic := TextureRect.new()
	pic.texture = load(String(n[1]) if not String(n[1]).is_empty() else Npc.sprite_path("miller")) as Texture2D   # мельник: своя картинка или запасная
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pic.custom_minimum_size = Vector2(84, 154)
	row.add_child(pic)
	var name_l := W.label(L.t(String(n[0])), &"Speaker")
	name_l.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_l)
	var box := _beat_card.get_child(0) as Control
	box.add_child(row)
	box.move_child(row, _beat_title.get_index() + 1)


## Сцена главы: две страницы текста и картинка главы, если она есть.
## После двух страниц — откровения главы (TASK-005): кто их расскажет, зависит от того, кто жив.
static func chapter_beats(id: String, mm: Match = null) -> Array:
	var out := [[L.t("camp.%s.beat1_title" % id), L.t("camp.%s.beat1" % id)],
		[L.t("camp.%s.beat2_title" % id), L.t("camp.%s.beat2" % id)]]
	if id == "a4c1" and Campaign.story_preview() and Campaign.trial_lost():
		out[0][1] = L.t("sc.v2.station.exile")
	var ferry := Campaign.ferry_arrivals(id)
	if not ferry.is_empty():
		out[0][1] = String(out[0][1]) + "\n\n" + "\n".join(ActOne.ferry_summary(ferry))
	for rid: String in Revelations.for_chapter(id):
		out.append(Revelations.beat(rid, mm))
	return out


func _beats() -> Array:
	return SocialContent.opening_beats(m) if Game.chapter.is_empty() else chapter_beats(String(Game.chapter.id), m)


## Значок события нужен прологу и сводке утра. Здесь он не зависит от MorningScreen,
## чтобы Godot мог загружать оба экрана в чистом проекте без циклической ссылки.
static func _event_glyph(e: Match.Event) -> String:
	match e:
		Match.Event.FOG: return "fog"
		Match.Event.MOON: return "moon"
		Match.Event.QUIET: return "quiet"
		Match.Event.RAIN: return "rain"
	return "info"


## Цели главы: основная и две за звёзды. result — итог (Campaign.finish), до партии пусто.
static func goals_card(mm: Match, ch: Dictionary, result: Dictionary) -> PanelContainer:
	var card := W.panel(&"Card")
	card.name = "Goals"
	var box := W.vbox(6)
	card.add_child(box)
	box.add_child(W.label(L.t("camp.goals"), &"Speaker"))
	var list: Array = result.get("goals", [])
	if list.is_empty():
		var keys: Array = [String(ch.get("goal", ""))]
		keys.append_array(ch.get("extra", []))
		for k: String in keys:
			list.append({"key": k, "done": false})
	var i := 0
	for g: Dictionary in list:
		var mark := ""
		if not result.is_empty():
			mark = ("✓ " if bool(g.done) else "✗ ")
		var line := W.icon_line("street_ok" if i == 0 else "info", mark + L.t("goal." + String(g.key)) + ("" if i == 0 else " ★"),
			&"Body" if i == 0 else &"Small")
		line.name = "Goal_" + String(g.key)
		box.add_child(line)
		i += 1
	return card


func _remember_cast() -> void:
	if m == null:
		return
	var changed := false
	for resident: Villager in m.villagers:
		if not resident.is_player:
			changed = Save.remember_story(Progress.story_key(resident), 0, false) or changed
	if changed:
		Save.flush()


func _skip_intro() -> void:
	if is_locked():
		return
	# Сцена и комикс умеют завершаться через handle_back; затем сразу открываем день.
	handle_back()
	_remember_cast()
	commit(Intent.CONTINUE)


func _advance() -> void:
	var last := _beats().size() - 1
	if _beat < last:
		_beat += 1
		if _beat == 1:
			Sfx.play(&"knock")
			Juice.haptic(Juice.Haptic.NIGHT)
		_show_beat()
	elif _beat == last:
		_beat = last + 1
		_beat_card.visible = false
		_cast.visible = true
		_remember_cast()
		_go.text = L.t("prologue.go")
		_go.disabled = true
		_reveal(_reveal_nodes)
	elif revealed:
		commit(Intent.CONTINUE)


func _role_text(you: Villager) -> String:
	match you.role:
		Match.Role.ELDER:
			return L.t("prologue.elder")
		Match.Role.HEALER:
			return L.t("prologue.healer")
		Match.Role.HEADMAN:
			return L.t("prologue.headman")
	return ""


func _reveal(nodes: Array) -> void:
	await Juice.wait(0.9)
	Juice.haptic(Juice.Haptic.NIGHT)
	Sfx.play(&"reveal")
	for n: Control in nodes:
		if not is_instance_valid(n):
			return
		if Juice.instant:
			n.modulate.a = 1.0
		else:
			Juice.tween().tween_property(n, "modulate:a", 1.0, 0.45)
		await Juice.wait(0.35)
	revealed = true
	if is_instance_valid(_go):
		_go.disabled = false


func ambience() -> StringName:
	return &"amb_dusk"


func music() -> StringName:
	return Sfx.act_theme(int(Game.chapter.get("act", 0)))
