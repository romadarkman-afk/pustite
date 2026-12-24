class_name DoorScreen
extends Screen
## Дверь. Три режима:
##  HOST  — ты добежал первым, в дверь стучат, решаешь ты;
##  GUEST — ты у чужой двери и умоляешь впустить (в v0.1 этого не было вообще);
##  ALONE — ты внутри, а больше никто не пришёл.
## Атмосферой управляет Nav по сигналам этого экрана — экран лишь просит.

signal knock_fx
signal open_fx(amount: float)
signal pass_fx(sprite: int, progress: float)
signal candle_fx(level: int)
signal flicker_fx                 ## свеча мигает перед стуком (TASK-077)
signal shadow_fx                  ## тень проходит мимо двери (TASK-077)

var role: Match.DoorRole
var seat: Match.Seat
var pleas: Dictionary[int, String] = {}
var dilemma: Dictionary = {}      ## Match.door_dilemma: выбор с ценой этой ночью
var result_shown := false
var _selected: Array[int] = []
var _rows: Dictionary[int, Button] = {}
var _inspect_rows: Dictionary[int, Button] = {}
var _visitor_figures: Dictionary[int, VillagerFigure] = {}
var _observations: Dictionary[int, Label] = {}
var _inspected: Dictionary[int, bool] = {}
var _inspection_left := 2
var _portrait_used: Dictionary = {}
var _go: Button
var _bolt: BoltSwipe
var _candle_btn: CandleToggle
var _tal: TalismanReveal
var _peep_origin: Dictionary = {}     ## id стучащего -> где началось касание портрета
var _box: VBoxContainer       ## содержимое двери на тёмной подложке
var _seats: HBoxContainer     ## свободные места значками: занятые светятся
var _asked := false            ## вопрос «Кто там?» — один за ночь (TASK-013)
var _ask_rows: Dictionary[int, Button] = {}
var _name_labels: Dictionary[int, Label] = {}
var _portraits: Dictionary[int, Control] = {}
var _opening_scene := false
var _threshold_lock: StringName
var _threshold_motion: Tween
var _inline_hint: Button
var _lesson: PanelContainer
var _lesson_step := 0
var _lesson_done: Dictionary[int, bool] = {}
var _lesson_focus: Array[Panel] = []
var _lesson_pause: StringName
var _refuse: Button
var _risk: Label
var _progress_bar: Control
var _touched := false          ## игрок что-то сделал у двери: повторный стук больше не нужен
var _focused_visitor := -1
var _portrait_light: Dictionary[int, Tween] = {}
const IDLE_KNOCK := 5.5        ## молчишь у двери — через столько секунд стучат снова
const IDLE_KNOCKS := 3


func screen_id() -> String:
	match role:
		Match.DoorRole.HOST: return "door_host"
		Match.DoorRole.GUEST: return "door_guest"
	return "door_alone"


func title() -> String:
	return L.t("door.title")


func hint_id() -> String:
	return "door"


func hint_text() -> String:
	if _opening_scene:
		return ""
	match role:
		Match.DoorRole.HOST:
			return L.t("door.hint_host")
		Match.DoorRole.GUEST:
			return L.t("door.hint_guest")
	return L.t("door.hint_alone")


func show_hint() -> void:
	if hint_text().is_empty() or not is_instance_valid(_box) or is_instance_valid(_inline_hint):
		return
	_inline_hint = W.button(L.t("door.visitor_help"), &"Ghost", 44)
	_inline_hint.name = "DoorInlineHint"
	_inline_hint.pressed.connect(func() -> void: InfoSheet.open(self, [["info", hint_text()]]))
	_box.add_child(_inline_hint)
	_box.move_child(_inline_hint, 0)


func hide_hint() -> void:
	if is_instance_valid(_inline_hint):
		_inline_hint.hide()
		_inline_hint.queue_free()
		_inline_hint = null


func _plate(side: int, top: int) -> PanelContainer:
	var p := PanelContainer.new()
	var sb := PhotoArt.style(&"leather", Color(0.83, 0.88, 0.94, 0.88))
	sb.content_margin_left = side
	sb.content_margin_right = side
	sb.content_margin_top = top
	sb.content_margin_bottom = top + 4
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func hint_below() -> bool:
	return false


func door_open() -> float:
	return 0.0


func build() -> void:
	# весь текст двери и кнопки — на тёмных подложках: свет из щели и распахнутой двери их не засвечивает
	var plate := _plate(12, 8)
	_box = W.vbox(8)
	plate.add_child(_box)
	body.add_child(plate)
	var col := footer.get_parent()
	var at := footer.get_index()
	var fplate := _plate(8, 4)
	col.remove_child(footer)
	fplate.add_child(footer)
	col.add_child(fplate)
	col.move_child(fplate, at)
	match role:
		Match.DoorRole.HOST: _build_host()
		Match.DoorRole.GUEST: _build_guest()
		_: _build_alone()
	if role != Match.DoorRole.HOST:
		body.size_flags_vertical = Control.SIZE_EXPAND_FILL
		body.alignment = BoxContainer.ALIGNMENT_END
	var refresh_actions := func(_child: Node = null) -> void:
		if is_instance_valid(fplate) and is_instance_valid(footer):
			fplate.visible = footer.get_child_count() > 0
	footer.child_entered_tree.connect(refresh_actions)
	footer.child_exiting_tree.connect(func(_child: Node) -> void: refresh_actions.call_deferred())
	refresh_actions.call()
	Dread.door(self)


# ---------------------------------------------------------------
## Заголовок двери и его кнопки (свеча, «Подробнее»). На узком экране кнопки уходят под заголовок:
## рядом с ними надпись сжималась до одного слова в строке.
func _head_with_tools(head: HBoxContainer, tools: Array[Control]) -> void:
	if Nav.host.size.x >= 430.0:
		for t: Control in tools:
			head.add_child(t)
		_box.add_child(head)
		return
	_box.add_child(head)
	var row := W.hbox(10)
	row.size_flags_horizontal = Control.SIZE_SHRINK_END
	for t: Control in tools:
		row.add_child(t)
	_box.add_child(row)


func _build_host() -> void:
	_inspection_left = 2 + Game.inspection_bonus
	Sfx.set_heartbeat_pace(1.0 + 0.04 * float(mini(seat.knockers().size() - 1, 3)))
	# до первого решения — одна строка и значки; пояснения под «Подробнее»
	var tools := W.hbox(6)
	# свеча (TASK-073): тап меняет огонь, ярче видно примету, но тварь за дверью давит сильнее
	_candle_btn = CandleToggle.new()
	_candle_btn.name = "Candle"
	_candle_btn.tooltip_text = L.t("door.candle_hint")
	_candle_btn.level = m.candle
	_candle_btn.pressed.connect(func() -> void: emit_intent(Intent.CANDLE, {}))
	tools.add_child(_candle_btn)
	var cap := m.config.capacity - 1
	_seats = W.hbox(6)
	_seats.name = "Seats"
	for i in range(cap):
		_seats.add_child(Glyph.make("seat", 28, ThemeFactory.LAMP))
	if m.player().is_upyr:
		_seats.add_child(W.gap(10))
		_seats.add_child(Glyph.make("fang", 40, ThemeFactory.BLOOD))
	# оберег дома (TASK-074): протяжка или тап показывают его состояние из правил матча
	_tal = TalismanReveal.new()
	_tal.name = "Talisman"
	_tal.hint = L.t("door.tal_short")
	_tal.tooltip_text = L.t("door.tal_hint")
	_tal.level_of = func() -> int: return m.talisman[seat.house] if seat.house >= 0 and seat.house < m.talisman.size() else Match.TALISMAN_MAX
	_tal.revealed.connect(func(_lvl: int) -> void:
		_touched = true
		_lesson_progress(3))
	_tal.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tools.add_child(_tal)
	tools.add_child(_seats)
	var info := W.more(self, _host_info)
	info.tooltip_text = info.text
	info.text = "?"
	info.custom_minimum_size = Vector2.ONE * ThemeFactory.TOUCH
	tools.add_child(info)
	_box.add_child(tools)
	if not dilemma.is_empty():
		_box.add_child(dilemma_card(m, dilemma))

	var knockers := seat.knockers()
	var single := knockers.size() == 1
	var setting: Dictionary = Atmosphere.DOOR_STYLES.get(m.village.ground, Atmosphere.DOOR_STYLES[""])
	var porch_path := Atmosphere.porch_path(setting)
	var porch := load(porch_path if ResourceLoader.exists(porch_path) else ScenePlayer.PORTRAIT_PLATES.threshold) as Texture2D
	if not knockers.is_empty():
		_focused_visitor = knockers[0].id
	for g: Villager in knockers:
		var card := W.panel(&"Card")
		card.name = "Knocker_%d" % g.id
		card.set_meta("action", true)       # карточка стучащего — сама кнопка выбора
		var col := W.vbox(5)
		var row := W.hbox(9)
		var portrait := Control.new()
		portrait.name = "Portrait_%d" % g.id
		var fit_portrait := func() -> void:
			if single:
				portrait.custom_minimum_size = Vector2(0, clampf(size.y * 0.32, 180.0, 400.0))
			else:
				var width := clampf(size.x * 0.32, 96.0, 196.0)
				portrait.custom_minimum_size = Vector2(width, width * 1.08)
		resized.connect(fit_portrait)
		fit_portrait.call()
		if single:
			portrait.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		else:
			portrait.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		portrait.clip_contents = true
		portrait.mouse_filter = Control.MOUSE_FILTER_STOP     # глазок: тап по портрету осматривает (TASK-072)
		var peep_id := g.id
		portrait.gui_input.connect(func(event: InputEvent) -> void: _on_peep_input(event, peep_id))
		var backdrop := TextureRect.new()
		backdrop.name = "ThresholdArt"
		backdrop.texture = porch
		backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
		backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		portrait.add_child(backdrop)
		# за дверью идёт погода главы: снег зимой, дождь осенью (TASK-068)
		var outside := WeatherOverlay.new()
		outside.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		outside.apply(Weather.for_match(m, Match.Phase.DOOR), 1.0)
		portrait.add_child(outside)
		var figure := VillagerFigure.new()
		var looks := L.looks()
		var look := looks.for_name(g.name, false).duplicate() as LookDef
		look.female = g.female
		look.age = 0 if g.age < 28 else (2 if g.age >= 55 else 1)
		figure.setup(g.name, look, false)
		figure.sprite_id = VillagerFigure.pick_cast_sprite(g, _portrait_used)
		if Nav.village != null and Nav.village.crowd != null:
			var on_field: VillagerFigure = Nav.village.crowd.figures.get(g.id)
			if on_field == null:
				for known_figure: VillagerFigure in Nav.village.crowd.figures.values():
					if known_figure.who == g.name:
						on_field = known_figure
						break
			if is_instance_valid(on_field):
				figure.sprite_id = on_field.sprite_id
				figure.set_identity_color(on_field.identity_id)
		figure.modulate = Color(0.72, 0.78, 0.88)
		figure.door_portrait = true
		figure.door_tell = m.door_sign_for(g, seat)
		figure.tag.visible = false
		figure.set_cold(true)
		portrait.add_child(figure)
		_visitor_figures[g.id] = figure
		portrait.add_child(_peep_vignette())
		var pose := _frame_portrait.bind(g.id)
		portrait.resized.connect(pose)
		pose.call_deferred()
		if single:
			col.add_child(portrait)
		else:
			row.add_child(portrait)
		var texts := W.vbox(4)
		texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var fog := m.night_event == Match.Event.FOG
		var name_l := W.label(L.t("door.fog_voice") if fog else g.name, &"Body")
		_name_labels[g.id] = name_l
		texts.add_child(name_l)
		if m.vouch_on and m.voucher_of(g.id, 0) >= 0 and g != seat.mimic:
			var vl := W.label(L.t("vouch.door"), &"Hint")          # «Ворота»: вписан в книгу — входит (TASK-026)
			vl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			texts.add_child(vl)
		_portraits[g.id] = portrait
		if fog:
			portrait.modulate = Color(0.8, 0.85, 0.9, 0.3)     # в тумане лица не видно (TASK-016)
		_refresh_visitor_light(g.id, false)
		texts.add_child(W.label(L.t("door.quote", {"text": pleas.get(g.id, "…")}), &"Small"))
		var mem := fog and director != null and not director.shared_memory(g).is_empty()
		var ask := W.wrap(W.button(L.t("door.mem_ask") if mem else L.t("door.ask"), &"Ghost", 46))
		ask.name = "Ask_%d" % g.id
		ask.custom_minimum_size = Vector2(0, ThemeFactory.TOUCH)
		var aid := g.id
		ask.pressed.connect(func() -> void: choose_question(aid))
		_ask_rows[g.id] = ask
		var observation := W.label("", &"Hint")
		observation.name = "Observation_%d" % g.id
		observation.visible = false
		texts.add_child(observation)
		_observations[g.id] = observation
		row.add_child(texts)
		var inspect := W.button("%s · %d" % [SocialContent.door_ui("inspect"), _inspection_left], &"Ghost")
		inspect.name = "Inspect_%d" % g.id
		inspect.custom_minimum_size = Vector2(0, ThemeFactory.TOUCH)
		var gid := g.id
		inspect.pressed.connect(func() -> void: _inspect(gid))
		_inspect_rows[gid] = inspect
		var b := W.button(L.t("door.admit"), &"Row")
		b.name = "Admit_%d" % g.id
		b.custom_minimum_size = Vector2(0, ThemeFactory.TOUCH)
		b.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING   # крупный текст: кнопка шире, имя переносится
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		b.pressed.connect(func() -> void: _toggle(gid, cap))
		_rows[gid] = b
		col.add_child(row)
		col.add_child(W.fit_row([ask, inspect, b], 6))
		card.add_child(col)
		_box.add_child(card)
	for record: Dictionary in m.door_inspections:
		if int(record.day) == m.day and _visitor_figures.has(int(record.villager)):
			show_inspection(int(record.villager), StringName(record.tell))

	_add_risk()
	_go = W.button(L.t("door.pick_before_open"))
	_go.add_theme_color_override("font_disabled_color", Color("eee1c9"))
	_go.disabled = true
	_go.pressed.connect(func() -> void: _finish_host(_selected))
	footer.add_child(_go)
	# засов (TASK-071): тот же результат жестом; тап по кнопке работает как раньше
	_bolt = BoltSwipe.new()
	_bolt.name = "Bolt"
	_bolt.target = _go
	_go.add_child(_bolt)
	_refuse = W.button(L.t("door.refuse"), &"Danger")
	_refuse.pressed.connect(func() -> void: _finish_host([]))
	footer.add_child(_refuse)
	_start_knocks()


## Первая ночь главы «Стук» (TASK-011, TASK-013): сначала река и зов с того берега, потом темнота и стук.
## В остальные ночи — сразу стук. Молчишь у двери — стучат снова.
func _start_knocks() -> void:
	if String(Game.chapter.get("id", "")) == "a1c1" and m.day == 1 and not Game.opening_done:
		Game.opening_done = true
		_opening_scene = true
		var night_music := Sfx.capture_music()
		var night_ambience := Sfx.capture_ambience()
		var preview := Campaign.story_preview()
		var choice: String = await ScenePlayer.play(self, Scenes.river_preview(m) if preview else Scenes.river(m), m)
		if choice == ScenePlayer.CANCELLED:
			return
		if director != null:
			if choice == "answer":
				director.river_answered()
			elif choice == "silent":
				director.river_silent()
		if preview and choice == "ask":
			if await ScenePlayer.play(self, Scenes.ferry_story_preview(m), m) == ScenePlayer.CANCELLED:
				return
		if preview:
			if await ScenePlayer.play(self, Scenes.school_preview(m), m) == ScenePlayer.CANCELLED:
				return
		var knock := await ScenePlayer.play(self, Scenes.first_knock(choice == "answer"), m)
		if knock == ScenePlayer.CANCELLED:
			return
		Sfx.restore_ambience(night_ambience)
		Sfx.restore_music(night_music)
		_opening_scene = false
		if Nav.chapter_guides():
			_begin_lesson()
		elif not Save.hint_seen(hint_id()) and not Save.hint_seen("guide_skip"):
			show_hint()
	# ветка (TASK-077): до настоящего стука что-то стукнуло в окно; очередь и правила не затронуты
	if Dread.branch_due(m.day):
		Sfx.play(&"knock", 1.3, -12.0)
		await Juice.wait(0.25)
		Sfx.play(&"scratch", 1.1, -10.0)
		Nav.toast(L.t("door.branch"))
		await Juice.wait(1.5)
		if not is_instance_valid(self):
			return
	# свеча мигнула: часто перед упырём, изредка просто так (TASK-077)
	if m.door_flicker(seat):
		flicker_fx.emit()
		await Juice.wait(1.1)
		if not is_instance_valid(self):
			return
	_knock_sequence(seat.knockers().size())
	_idle_knock()


func _begin_lesson() -> void:
	if not Nav.chapter_guides() or Save.hint_seen("guide_door") or m.day != 1 or _rows.is_empty() or is_instance_valid(_lesson):
		return
	_lesson_pause = StringName("door_guide_%d" % get_instance_id())
	Game.hold(_lesson_pause)
	hide_hint()
	if _asked:
		_lesson_done[0] = true
	if not _inspected.is_empty():
		_lesson_done[1] = true
	_lesson_step = 0
	_show_lesson_step()


func _show_lesson_step() -> void:
	while _lesson_step < 5 and _lesson_done.has(_lesson_step):
		_lesson_step += 1
	if is_instance_valid(_lesson):
		_lesson.hide()
		_lesson.queue_free()
	for outline in _lesson_focus:
		outline.hide()
		outline.queue_free()
	_lesson_focus.clear()
	var text := L.t("guide.door.step%d" % _lesson_step, {"n": _inspection_left})
	var targets: Array = []
	match _lesson_step:
		0: targets = _ask_rows.values()
		1: targets = _inspect_rows.values()
		2: targets = [_candle_btn]
		3: targets = [_tal]
		4: targets = _rows.values()
		5: targets = [_go, _refuse]
	for target: Control in targets:
		if target != null and (not target is Button or not (target as Button).disabled):
			_lesson_focus.append(guide_outline(target))
	var next := func() -> void:
		_lesson_step += 1
		_show_lesson_step()
	var skip := func() -> void:
		Save.mark_hint("guide_skip")
		_end_lesson()
	_lesson = guide_strip(_box, text, next if _lesson_step < 5 else Callable(), skip)
	_progress_bar = Control.new()
	_progress_bar.custom_minimum_size.y = 17
	_progress_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_progress_bar.draw.connect(_draw_progress.bind(_progress_bar))
	var column := _lesson.get_child(0)
	column.add_child(_progress_bar)
	column.move_child(_progress_bar, 0)


func _draw_progress(bar: Control) -> void:
	var span := bar.size.x / 6.0
	for i in 6:
		var center := Vector2((i + 0.5) * span, 8.0)
		var ink := ThemeFactory.LAMP if i == _lesson_step else Color("836242")
		if _lesson_done.has(i):
			var tick := PackedVector2Array([center + Vector2(-7,0), center + Vector2(-2,5), center + Vector2(7,-5)])
			bar.draw_polyline(tick, Color("b4d2a4"), 3.0, true)
		else:
			bar.draw_circle(center, 5.0, ink, i == _lesson_step, -1.0 if i == _lesson_step else 1.8, true)
		if i < 5:
			bar.draw_line(center + Vector2(13,0), center + Vector2(span - 13,0), Color("62492e"), 1.5)


func _lesson_progress(step: int) -> void:
	if not is_instance_valid(_lesson):
		return
	_lesson_done[step] = true
	if _lesson_step == step:
		_lesson_step += 1
		_show_lesson_step()
	else:
		_progress_bar.queue_redraw()


func _end_lesson() -> void:
	if _lesson_pause != &"":
		Game.release(_lesson_pause)
		_lesson_pause = &""
	if is_instance_valid(_lesson):
		_lesson.hide()
		_lesson.queue_free()
		_lesson = null
	for outline in _lesson_focus:
		outline.hide()
		outline.queue_free()
	_lesson_focus.clear()


func _exit_tree() -> void:
	if _lesson_pause != &"":
		Game.release(_lesson_pause)
	_release_threshold()


func _idle_knock() -> void:
	for i in range(IDLE_KNOCKS):
		await Juice.wait(IDLE_KNOCK)
		if not is_instance_valid(self) or is_locked() or _touched or not _selected.is_empty() or Juice.instant:
			return
		knock_fx.emit()
		Sfx.play(&"knock", randf_range(0.94, 1.02), -2.0)
		Juice.haptic(Juice.Haptic.KNOCK)
		for f: VillagerFigure in _visitor_figures.values():
			if is_instance_valid(f):
				f.knock()


## «Кто там?» (TASK-013): один вопрос за ночь. Ответ зависит от того, кто стучит, но не выдаёт его наверняка.
func choose_question(gid: int) -> void:
	if _asked or is_locked():
		return
	_focus_visitor(gid)
	var g := m.get_villager(gid)
	var can_ask_past := m.question_tokens > 0 and m.question_used_day != m.day \
		and m.night_event != Match.Event.FOG and director != null and not director.shared_memory(g).is_empty()
	if not can_ask_past:
		ask_who(gid)
		return
	var options := PackedStringArray([L.t("door.ask_choice_who"), L.t("door.ask_choice_past", {"n": m.question_tokens})])
	var choice: int = await ActionSheet.ask(self, L.t("door.ask_choice"), options)
	if not is_instance_valid(self) or is_locked():
		return
	if choice == 0:
		ask_who(gid)
	elif choice == 1:
		ask_past(gid)


## Жетон позволяет проверить общую память с посетителем. Ответ ненадёжен и звучит как обычная реплика.
func ask_past(gid: int) -> void:
	if _asked or is_locked() or director == null:
		return
	var g := m.get_villager(gid)
	if g == null or director.shared_memory(g).is_empty() or not m.spend_question_token():
		return
	_asked = true
	_touched = true
	var note: Label = _observations.get(gid)
	if is_instance_valid(note):
		var answer := director.token_memory_answer(g, seat)
		note.text = answer if note.text.is_empty() else note.text + "\n" + answer
		note.visible = true
	for b: Button in _ask_rows.values():
		b.disabled = true
	_lesson_progress(0)
	var figure: VillagerFigure = _visitor_figures.get(gid)
	if is_instance_valid(figure):
		figure.knock()


func ask_who(gid: int) -> void:
	if _asked or is_locked():
		return
	var g := m.get_villager(gid)
	if g == null and seat.mimic != null and seat.mimic.id == gid:
		g = seat.mimic
	if g == null:
		return
	_asked = true
	_touched = true
	var answer := director.door_answer(g, seat) if director != null else ""
	# туман: если днём был разговор, вопрос о нём, и голос либо помнит, либо сбивается (TASK-016)
	if m.night_event == Match.Event.FOG and director != null:
		var mem := director.memory_answer(g, seat)
		if not mem.is_empty():
			answer = String(mem.text) + "\n" + L.t("door.mem_ok" if bool(mem.ok) else "door.mem_bad")
		var name_l: Label = _name_labels.get(gid)
		if is_instance_valid(name_l):
			name_l.text = L.t("door.fog_claim", {"me": g})
		var pic: Control = _portraits.get(gid)
		if is_instance_valid(pic):
			pic.modulate = Color(1, 1, 1, 0.7)
	var note: Label = _observations.get(gid)
	if is_instance_valid(note):
		note.text = answer if note.text.is_empty() else note.text + "\n" + answer
		note.visible = true
	for b: Button in _ask_rows.values():
		b.disabled = true
	_lesson_progress(0)
	var figure: VillagerFigure = _visitor_figures.get(gid)
	if is_instance_valid(figure):
		figure.knock()


## Дилемма: что за выбор и чем он грозит. Текст на всех языках — ключи dil.<вид> и dil.<вид>_cost.
const DILEMMA_ICON := {"couple": "pact", "refuser": "lock", "voted": "people", "accuser": "liar",
	"grieving": "skull", "crowd": "seat", "oil": "talisman"}


static func dilemma_card(mm: Match, d: Dictionary) -> PanelContainer:
	var card := W.panel(&"Sheet")
	card.name = "Dilemma"
	card.set_meta("dilemma", String(d.kind))
	var box := W.vbox(6)
	card.add_child(box)
	var args := dilemma_args(mm, d)
	var icon: String = DILEMMA_ICON.get(String(d.kind), "info")
	box.add_child(W.icon_line(icon, L.t("dil." + String(d.kind), args), &"Body", 40, ThemeFactory.LAMP))
	box.add_child(W.label(L.t("dil." + String(d.kind) + "_cost", args), &"Hint"))
	return card


static func dilemma_args(mm: Match, d: Dictionary) -> Dictionary:
	var who := mm.get_villager(int(d.who))
	var other: Villager = mm.get_villager(int(d.other)) if int(d.get("other", -1)) >= 0 else null
	var args := {"who": who, "house": mm.house_name(int(d.get("house", 0))), "n": mm.config.capacity - 1}
	if other != null:
		args["other"] = other
		args["lost"] = other
	return args


## «Подробнее» у хозяина: чей дом, сколько мест, кто у других дверей, чем грозит отказ.
func _host_info() -> Array:
	var elsewhere := PackedStringArray()
	for other: Match.Seat in m.seats:
		if other == seat:
			continue
		for v: Villager in [other.host] + other.queue:
			if not v.is_player:
				elsewhere.append(v.name)
	var upyr := m.player().is_upyr
	return [["knock", L.t("door.host", {"house": m.house_name(seat.house)})],
		["seat", L.t("door.cap", {"n": m.config.capacity - 1})],
		["people", "" if elsewhere.is_empty() else L.t("door.elsewhere", {"list": L.t("list.sep").join(elsewhere)})],
		["fang" if upyr else "alone", L.t("door.upyr_note") if upyr else L.t("door.alone_note")],
		["info", SocialContent.door_ui("limit")],
		["info", L.t("door.candle_info")],
		["info", L.t("door.hint_host")]]


func _toggle(gid: int, cap: int) -> void:
	_focus_visitor(gid)
	if cap <= 0:
		return
	if _selected.has(gid):
		_selected.erase(gid)
	else:
		if _selected.size() >= cap:
			_selected.pop_front()
		_selected.append(gid)
	for k: int in _rows:
		_rows[k].theme_type_variation = &"RowOn" if _selected.has(k) else &"Row"
		_rows[k].text = L.t("door.admitting") if _selected.has(k) else L.t("door.admit")
	_go.disabled = _selected.is_empty()
	_refresh_risk()
	_go.text = L.t("door.pick_before_open") if _selected.is_empty() else L.t("door.open_selected", {"n": _selected.size()})
	if not _selected.is_empty():
		hide_hint()
		Save.mark_hint(hint_id())
		_lesson_progress(4)
	var i := 0
	for c: Node in _seats.get_children():
		if c is Glyph and (c as Glyph).kind.begins_with("seat"):
			(c as Glyph).set_kind("seat_on" if i < _selected.size() else "seat")
			i += 1


## Свеча (TASK-073): Nav уже записал уровень в Match. Здесь кнопка, подпись, фон и приметы тех, кого ещё не осматривали.
func _add_risk() -> void:
	if m.player().is_upyr or m.opening_night_protects(m.player()):
		return
	_risk = W.label("", &"Hint")
	_risk.name = "DoorRisk"
	_risk.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.add_child(_risk)
	_refresh_risk()


func _refresh_risk() -> void:
	if not is_instance_valid(_risk):
		return
	# Обе границы считаем по видимым условиям. Настоящее давление выдало бы роль гостя.
	var street := m.outside_death_chance()
	var base := roundi(m.alone_death_chance(seat.house, street) * 100)
	var pressure := Match.CANDLE_PRESS * m.candle_for(seat) if role == Match.DoorRole.HOST else 0.0
	var other := roundi(m.alone_death_chance(seat.house, street, pressure) * 100)
	var risk := str(base) if base == other else "%d–%d" % [mini(base, other), maxi(base, other)]
	_risk.text = L.t("door.risk_alone", {"risk": risk})
	if not _selected.is_empty():
		_risk.text += " · " + L.t("door.risk_guest")


func show_candle(level: int) -> void:
	_touched = true
	_refresh_risk()
	if is_instance_valid(_candle_btn):
		_candle_btn.level = level
	for g: Villager in seat.knockers():
		var figure: VillagerFigure = _visitor_figures.get(g.id)
		if is_instance_valid(figure) and not _inspected.has(g.id):
			figure.door_tell = m.door_sign_for(g, seat)
		_refresh_visitor_light(g.id)
	candle_fx.emit(level)
	Juice.haptic(Juice.Haptic.TAP)
	Sfx.play(&"candle_wick", 1.0 + float(level) * 0.07, -3.0)
	Nav.toast(L.t(["door.candle_down", "door.candle_mid", "door.candle_up"][level + 1]))
	_lesson_progress(2)


func _inspect(gid: int) -> void:
	_touched = true
	_focus_visitor(gid)
	if _inspection_left <= 0 or _inspected.has(gid):
		return
	emit_intent(Intent.DOOR_INSPECT, {"id": gid})


func _focus_visitor(gid: int) -> void:
	if gid == _focused_visitor or not _visitor_figures.has(gid):
		return
	var previous := _focused_visitor
	_focused_visitor = gid
	_refresh_visitor_light(previous)
	_refresh_visitor_light(gid)


func _refresh_visitor_light(gid: int, animated: bool = true) -> void:
	var figure: VillagerFigure = _visitor_figures.get(gid)
	if not is_instance_valid(figure):
		return
	var bright := 0.64 + float(m.candle + 1) * 0.11
	if gid == _focused_visitor:
		bright += 0.12
	if _inspected.has(gid):
		bright += 0.09
	var tint := Color(0.82, 0.87, 1.0).lerp(Color(1.0, 0.89, 0.69), float(m.candle + 1) * 0.40)
	tint = Color(tint.r * bright, tint.g * bright, tint.b * bright)
	var prior: Tween = _portrait_light.get(gid)
	if prior != null:
		prior.kill()
	if animated and not Juice.instant:
		var tween := figure.create_tween()
		tween.tween_property(figure, "modulate", tint, 0.25)
		_portrait_light[gid] = tween
	else:
		figure.modulate = tint


## Глазок (TASK-072): тап по портрету стучащего — это осмотр. Тратит ту же попытку и показывает ту же
## примету, что кнопка «осмотреть»; обе дороги идут через _inspect и пишут одну запись.
func _on_peep_input(event: InputEvent, gid: int) -> void:
	var pressed := false
	var at := Vector2.ZERO
	var is_touch := false
	var touch_index := -1
	if event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if mouse.button_index != MOUSE_BUTTON_LEFT:
			return
		pressed = mouse.pressed
		at = mouse.position
	elif event is InputEventScreenTouch:
		var touch := event as InputEventScreenTouch
		pressed = touch.pressed
		at = touch.position
		is_touch = true
		touch_index = touch.index
	else:
		return
	if pressed:
		_peep_origin[gid] = {"position": at, "touch": is_touch, "index": touch_index}
		return
	if not _peep_origin.has(gid):
		return
	var origin: Dictionary = _peep_origin[gid]
	if bool(origin.get("touch", false)) != is_touch:
		return
	if is_touch and int(origin.get("index", -1)) != touch_index:
		return
	var moved := at.distance_to(origin.get("position", at)) > 14.0
	_peep_origin.erase(gid)
	if moved or _inspected.has(gid):
		return
	if _inspection_left <= 0:
		Juice.haptic(Juice.Haptic.REFUSE)
		return
	_inspect(gid)


## Тёмные края круглого окошка: радиальный градиент рисует движок. Узел занимает только область
## фигуры и обрезает лишнее, поэтому не выходит за портрет.
func _peep_vignette() -> Control:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.34, 0.55, 1.0])
	grad.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(0, 0, 0, 0.9), Color(0, 0, 0, 0.9)])
	var tex := GradientTexture2D.new()
	tex.gradient = grad
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(1.0, 0.5)
	tex.width = 128
	tex.height = 128
	var vg := Control.new()
	vg.name = "Vignette"
	vg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vg.clip_contents = true
	vg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vg.modulate.a = 0.0
	vg.draw.connect(func() -> void:
		var radius := maxf(vg.size.x, vg.size.y) * 0.82
		var center := vg.size * Vector2(0.44, 0.42)
		vg.draw_texture_rect(tex, Rect2(center - Vector2.ONE * radius, Vector2.ONE * radius * 2.0), false))
	vg.resized.connect(vg.queue_redraw)
	return vg


func _frame_portrait(gid: int) -> void:
	_pose_visitor(1.0 if _inspected.has(gid) else 0.0, gid)


func _pose_visitor(zoom: float, gid: int) -> void:
	var figure: VillagerFigure = _visitor_figures.get(gid)
	var portrait: Control = _portraits.get(gid)
	if not is_instance_valid(figure) or not is_instance_valid(portrait) or portrait.size.y < 1:
		return
	var height := portrait.size.y * lerpf(1.94, 2.56, zoom)
	figure.scale = Vector2.ONE * (height / (VillagerFigure.FIG_TOP * figure.look.height))
	figure.position = Vector2(portrait.size.x * 0.49, height + portrait.size.y * 0.025)


func _peep_fx(gid: int) -> void:
	var figure: VillagerFigure = _visitor_figures.get(gid)
	var portrait: Control = _portraits.get(gid)
	if not is_instance_valid(figure) or not is_instance_valid(portrait):
		return
	if not is_locked():
		open_fx.emit(0.43)
		if not Juice.instant:
			Sfx.play(&"latch", 1.12, -16.0)
	var vg := portrait.get_node_or_null("Vignette") as Control
	if Juice.instant:
		_frame_portrait(gid)
		if vg != null:
			vg.modulate.a = 1.0
		return
	var tw := portrait.create_tween().set_parallel(true)
	tw.tween_method(_pose_visitor.bind(gid), 0.0, 1.0, 0.35)
	if vg != null:
		tw.tween_property(vg, "modulate:a", 1.0, 0.35)


func show_inspection(gid: int, tell: StringName, interactive := false) -> void:
	if _inspected.has(gid):
		return
	var visitor := m.get_villager(gid)
	if visitor == null and seat.mimic != null and seat.mimic.id == gid:
		visitor = seat.mimic
	if visitor == null:
		return
	_inspected[gid] = true
	_inspection_left -= 1
	_focus_visitor(gid)
	_refresh_visitor_light(gid)
	var clue := L.fill(SocialContent.door_sign(tell, m.day * 31 + visitor.id * 7), {"who": visitor})
	var note: Label = _observations.get(gid)
	if is_instance_valid(note):
		var identity := visitor
		if visitor == seat.mimic:
			for known_person: Villager in m.villagers:
				if known_person.name == visitor.name:
					identity = known_person
					break
		var known := DiarySheet.facts(m, director, identity)
		clue = L.fill(SocialContent.door_sign(tell, m.day * 31 + identity.id * 7), {"who": identity})
		var details := PackedStringArray([clue])
		var visible_count := 1
		var note_record := m.door_note_for(visitor)
		if not note_record.is_empty():
			var note_a := m.get_villager(int(note_record.get("a", -1)))
			var note_b := m.get_villager(int(note_record.get("b", -1)))
			if note_a != null and note_b != null:
				details.append(SocialContent.door_box_note(int(note_record.get("day", 0)), note_a.name, note_b.name))
				visible_count += 1
		var remembered := remembered_story(identity)
		if not remembered.is_empty():
			details.append(remembered)
		# биография одна и та же каждую ночь: у двери полезнее то, что было в эту партию
		var fixed := PackedStringArray()
		var known_story_step := maxi(identity.story_step, int(Save.storybook.get(Progress.story_key(identity), -1)))
		if not identity.is_player and identity.story_id >= 0:
			fixed.append(SocialContent.person_title(identity))
			fixed.append(SocialContent.story(identity.story_id, identity))
			for step in range(1, known_story_step + 1):
				fixed.append(SocialContent.personal_chapter(identity, step))
		var fresh := PackedStringArray()
		for fact: String in known:
			if fact != L.t("diary.nothing") and fact != SocialContent.door_record(m.day, tell) and not fixed.has(fact):
				fresh.append(fact)
		if fresh.is_empty() and not fixed.is_empty():
			fresh.append(fixed[0])          # о человеке ничего не известно: хотя бы кто это
		for fact: String in fresh:
			if details.size() >= 3:
				break
			details.append(fact)
		var findings := "\n".join(details.slice(0, visible_count))
		note.text = findings if note.text.is_empty() else note.text + "\n" + findings
		note.visible = true
		if details.size() > visible_count:
			var more := W.button(L.t("day.diary"), &"Ghost", 46)
			more.name = "ObservationDetails_%d" % gid
			var records: Array = []
			for line: String in details.slice(visible_count):
				records.append(["", line])
			more.pressed.connect(func() -> void: InfoSheet.open(self, records))
			note.get_parent().add_child(more)
	var figure: VillagerFigure = _visitor_figures.get(gid)
	if is_instance_valid(figure):
		figure.knock()
	_peep_fx(gid)
	var button: Button = _inspect_rows.get(gid)
	if is_instance_valid(button):
		button.text = SocialContent.door_ui("done")
		button.disabled = true
	for other_id: int in _inspect_rows:
		var other: Button = _inspect_rows[other_id]
		if not _inspected.has(other_id):
			other.text = "%s · %d" % [SocialContent.door_ui("inspect"), _inspection_left]
			other.disabled = _inspection_left <= 0
	_lesson_progress(1)
	if interactive and is_instance_valid(figure):
		var plate := _portraits[gid].get_node("ThresholdArt") as TextureRect
		var inspection := DoorInspection.new()
		add_child(inspection)
		inspection.show_visitor(figure, plate.texture, Weather.for_match(m, Match.Phase.DOOR),
			(_name_labels[gid] as Label).text, clue)


func handle_back() -> bool:
	var inspection := get_node_or_null("DoorInspection") as DoorInspection
	if inspection != null:
		inspection.back()
		return true
	return super.handle_back()


static func remembered_story(identity: Villager) -> String:
	if identity == null or identity.is_player:
		return ""
	var step := maxi(identity.story_step, int(Save.storybook.get(Progress.story_key(identity), -1)))
	if step < 2:
		return ""
	var text := SocialContent.personal_chapter(identity, step - 1)
	return L.fill(SocialContent.door_ui("remembered"), {"text": text}) if not text.is_empty() else ""


func _finish_host(ids: Array[int]) -> void:
	if is_locked():
		return
	if is_instance_valid(_lesson):
		Save.mark_hint("guide_door")
		_end_lesson()
	if ids.is_empty():
		open_fx.emit(0.0)
		Juice.haptic(Juice.Haptic.REFUSE)
		Sfx.play(&"door_shut")
		Juice.shake(self, 10.0)
		if not seat.knockers().is_empty():
			Dread.refused(self)
	else:
		open_fx.emit(1.0)
		Juice.haptic(Juice.Haptic.SUCCESS)
		Sfx.play(&"door_open")
		if not Juice.instant and is_inside_tree():
			_walk_across_threshold(ids.duplicate())
			return
	commit(Intent.ADMIT, {"ids": ids.duplicate()})


func _release_threshold() -> void:
	if _threshold_lock == &"":
		return
	Game.release(_threshold_lock)
	_threshold_lock = &""


func _walk_across_threshold(ids: Array[int]) -> void:
	lock()
	_threshold_lock = StringName("threshold_%d" % get_instance_id())
	Game.hold(_threshold_lock)
	var decision_match := m
	var plate := _box.get_parent() as Control
	var actions := footer.get_parent() as Control
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_threshold_motion = create_tween()
	_threshold_motion.tween_property(plate, "modulate:a", 0.0, 0.24)
	_threshold_motion.parallel().tween_property(actions, "modulate:a", 0.0, 0.24)
	_threshold_motion.tween_interval(0.22)
	for id: int in ids:
		var figure: VillagerFigure = _visitor_figures.get(id)
		if is_instance_valid(figure):
			_threshold_motion.tween_method(_show_pass.bind(figure.sprite_id), 0.0, 1.0, 0.61)
	_threshold_motion.tween_callback(func() -> void:
		pass_fx.emit(-1, -1.0)
		_release_threshold()
		if Game.m == decision_match and self == Nav.host.current and m.phase == Match.Phase.DOOR:
			intent.emit(Intent.ADMIT, {"ids": ids}))


func _show_pass(progress: float, sprite: int) -> void:
	pass_fx.emit(sprite, progress)


## Время вышло: не решил — дверь осталась закрытой.
func on_clock_expired() -> void:
	match role:
		Match.DoorRole.HOST: _finish_host([])
		Match.DoorRole.GUEST: _send_plea("")
		_: commit(Intent.ADMIT, {"ids": [] as Array[int]})


# ---------------------------------------------------------------
func _build_guest() -> void:
	var head := W.icon_line("lock", L.t("door.locked_short", {"who": seat.host}), &"Tale", 52)
	head.add_child(W.more(self, _guest_info))
	_box.add_child(head)
	if seat.mimic != null:
		_box.add_child(W.icon_line("mimic", L.t("door.mimic_short", {"voice": seat.mimic}), &"Hint"))
	for p: Dictionary in Phrases.player_pleas():
		var b := W.wrap(W.button(p.label, &"Row"))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		var pid: String = p.id
		b.pressed.connect(func() -> void: _send_plea(pid))
		_box.add_child(b)
	_knock_sequence(1)


func _guest_info() -> Array:
	var rivals := PackedStringArray()
	for g: Villager in seat.queue:
		if not g.is_player:
			rivals.append(g.name)
	return [["lock", L.t("door.locked", {"house": m.house_name(seat.house), "who": seat.host})],
		["people", "" if rivals.is_empty() else L.t("door.rivals", {"list": L.t("list.sep").join(rivals)})],
		["mimic", "" if seat.mimic == null else L.t("door.mimic", {"voice": seat.mimic})],
		["info", L.t("door.say") + " " + L.t("door.hint_guest")]]


func _send_plea(plea_id: String) -> void:
	commit(Intent.PLEA, {"plea": plea_id})


## Удары в записи стука (assets/sfx/knock.ogg): пауза перед каждым, с.
const KNOCK_BEATS: Array[float] = [0.08, 0.14, 0.15]


## Nav вызывает, когда хозяин решил. Пауза, стук, засов — или шаги прочь.
func show_guest_result(admitted: bool) -> void:
	W.clear(_box)
	var line := W.icon_line("knock", L.t("door.knock", {"house": m.house_name(seat.house)}), &"Tale", 52)
	var g: Glyph = line.get_child(0)
	var t: Label = line.get_child(1)
	_box.add_child(line)
	# в записи три удара подряд: дверь вздрагивает в такт каждому
	Sfx.play(&"knock", randf_range(0.96, 1.04))
	for gap: float in KNOCK_BEATS:
		await Juice.wait(gap)
		knock_fx.emit()
		Juice.haptic(Juice.Haptic.KNOCK)
		Juice.shake(self, 6.0, 0.12)
	await Juice.wait(1.1)
	if admitted:
		open_fx.emit(1.0)
		Juice.haptic(Juice.Haptic.SUCCESS)
		Sfx.play(&"door_open")
		t.text = L.t("door.let_in", {"who": seat.host})
		g.col = ThemeFactory.LAMP
		g.set_kind("safe")
	else:
		open_fx.emit(0.0)
		Juice.haptic(Juice.Haptic.REFUSE)
		Sfx.play(&"door_shut")
		Juice.shake(self, 14.0, 0.4)
		t.text = L.t("door.shut")
		g.col = ThemeFactory.BLOOD
		g.set_kind("street")
	g.queue_redraw()
	Juice.pop_in(line)
	if not admitted and not m.player().is_upyr and not m.opening_night_protects(m.player()):
		var danger := L.t("recap.street_p", {"p": roundi(m.outside_death_chance() * 100.0)})
		_box.add_child(W.icon_line("street", danger, &"Hint"))
	if admitted and not Juice.instant:
		await Juice.wait(0.44)
		if self != Nav.host.current:
			return
		_threshold_motion = create_tween()
		var hero := VillagerFigure.HERO_F if m.player().female else VillagerFigure.HERO_M
		_threshold_motion.tween_method(_show_pass.bind(hero), 0.0, 1.0, 0.62)
		await _threshold_motion.finished
		pass_fx.emit(-1, -1.0)
	if not admitted and m.tunnel_to(seat.house) >= 0 and m.tunnel_room(seat.house):
		var to := m.house_name(m.tunnel_to(seat.house))
		_box.add_child(W.icon_line("tunnel", L.t("door.hatch", {"house": to}), &"Hint"))
		var hole := W.wrap(W.button(L.t("door.tunnel", {"house": to})))
		hole.name = "Tunnel"
		hole.pressed.connect(func() -> void: commit(Intent.TUNNEL))
		footer.add_child(hole)
	var next := W.button(L.t("door.wait"), &"Ghost" if not admitted and m.tunnel_room(seat.house) else &"Primary")
	next.pressed.connect(func() -> void: commit(Intent.CONTINUE))
	footer.add_child(next)
	_locked = false
	result_shown = true


# ---------------------------------------------------------------
func _build_alone() -> void:
	_add_risk()
	var head := W.icon_line("alone", L.t("door.alone_short"), &"Tale", 52)
	_head_with_tools(head, [W.more(self, func() -> Array: return [
		["door", L.t("door.alone", {"house": m.house_name(seat.house)})],
		["fang" if m.player().is_upyr else "talisman_cracked", L.t("door.alone_upyr") if m.player().is_upyr else L.t("door.alone_human")],
		["info", L.t("door.hint_alone")]])])
	var next := W.button(L.t("door.wait"))
	next.pressed.connect(func() -> void: commit(Intent.ADMIT, {"ids": [] as Array[int]}))
	footer.add_child(next)


func _knock_sequence(n: int) -> void:
	await Juice.wait(0.5)
	if _visitor_figures.is_empty():
		for i in range(clampi(n, 1, 3)):
			if not is_instance_valid(self) or is_locked():
				return
			knock_fx.emit()
			Juice.haptic(Juice.Haptic.KNOCK)
			await Juice.wait(0.45)
		return
	for visitor: Villager in seat.knockers():
		var figure: VillagerFigure = _visitor_figures.get(visitor.id)
		var precise_rhythm := is_instance_valid(figure) and figure.door_tell == &"rhythm"
		for beat in range(3):
			if not is_instance_valid(self) or is_locked():
				return
			if beat == 0:
				knock_fx.emit()
			if is_instance_valid(figure):
				figure.knock()
			Juice.haptic(Juice.Haptic.KNOCK)
			await Juice.wait(0.15 if precise_rhythm else KNOCK_BEATS[beat])
		await Juice.wait(0.65)
	# за дверью дышат: в первую ночь всегда, потом изредка (TASK-013)
	if is_instance_valid(self) and not is_locked() and (String(Game.chapter.get("id", "")) == "a1c1" or randf() < 0.3):
		Sfx.play(&"breath", 1.0, -9.0)


func ambience() -> StringName:
	return &"amb_night"


func music() -> StringName:
	return &"theme_climax" if Sfx.has_theme(&"theme_climax") and m != null and m.day >= m.config.nights else Sfx.stage_music(&"night")


func heart() -> bool:
	return true
