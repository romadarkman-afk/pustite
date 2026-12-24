extends Node
## Экраны, переходы, фон и кнопка «Назад».
## Слушает сигналы Game и строит нужный экран. Намерения игрока с экранов
## передаёт в Game вызовами. Сам правила не трогает.

const MENU_HORROR_AUDIO := preload("res://scripts/ui/night_horror_audio.gd")
const NIGHT_GRADE_SHADER := preload("res://shaders/night_grade.gdshader")

var layer: CanvasLayer
var back_layer: CanvasLayer
var village_layer: CanvasLayer
var ui: Control
var atmos: Atmosphere
var village: VillageView:
	get:
		if _village == null:
			_village = _create_village()
		return _village
var _village: VillageView
var _field_layer: Control
var _field_fade: Tween
var grade_overlay: ColorRect
var _grade_material: ShaderMaterial
var scrim: Scrim
var bubbles: Bubbles
var field_screen: Screen          ## экран, под который поле уже откадрировано (для самотестов)
var frame: SafeFrame
var host: ScreenHost
var _toast: Label
var _toast_panel: PanelContainer
var _toast_motion: Tween
var _toast_queue: Array[Dictionary] = []
var _toast_order := 0
var _toast_current_priority := -1
var _toast_current_order := -1
var _toast_current_deadline_ms := 0
var _exit_armed := false
var _exit_arm_timer: Timer
var _started := false
var _frame_pending := false
## Сколько раз кадрирование поля сейчас ждёт раскладку; для самотестов (ждут, пока кадр устоится).
var frame_busy := 0
var _menu_horror: Node
var perf: PerfGuard               ## кадры: автоупрощение графики и счётчик в отладке (TASK-070)
var _walk_gen := 0                 ## каждая новая прогулка игрока отменяет прежнюю цель
var _spoiled_ji := -1              ## у этого дела только что испортили сделанное: всплывашка уже показана
var _launching_chapter := false
var _wardrobe_return_page := -1
const SIDE_UP := 1
const SIDE_DOWN := 3
const SIDE_LEFT := 0
const SIDE_RIGHT := 2


func _ready() -> void:
	_configure_ui_keys()
	_exit_arm_timer = Timer.new()
	_exit_arm_timer.name = "ExitArmTimer"
	_exit_arm_timer.one_shot = true
	_exit_arm_timer.wait_time = 2.0
	_exit_arm_timer.timeout.connect(func() -> void: _exit_armed = false)
	add_child(_exit_arm_timer)
	# слои: фон с туманом → посёлок со светом → интерфейс. Свет фонарей живёт в слое
	# посёлка и не подсвечивает кнопки и текст.
	back_layer = CanvasLayer.new()
	back_layer.layer = -1
	back_layer.visible = false
	add_child(back_layer)
	var back := Control.new()
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	back_layer.add_child(back)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	atmos = Atmosphere.new()
	back.add_child(atmos)

	village_layer = CanvasLayer.new()
	village_layer.layer = 0
	village_layer.visible = false
	add_child(village_layer)
	_field_layer = Control.new()
	_field_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	village_layer.add_child(_field_layer)
	_field_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	default_village = load("res://config/village_default.tres") as VillageDef
	grade_overlay = ColorRect.new()
	grade_overlay.name = "NightGrade"
	grade_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grade_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_grade_material = ShaderMaterial.new()
	_grade_material.shader = NIGHT_GRADE_SHADER
	_grade_material.set_shader_parameter("strength", 0.0)
	grade_overlay.material = _grade_material
	_field_layer.add_child(grade_overlay)
	_update_night_grade(0.0)
	_menu_horror = MENU_HORROR_AUDIO.new()
	_menu_horror.name = "MenuNightAudio"
	add_child(_menu_horror)
	perf = PerfGuard.new()
	perf.name = "PerfGuard"
	perf.simplified = Save.simplified_graphics
	add_child(perf)
	perf.degraded.connect(_on_perf_degraded)

	layer = CanvasLayer.new()
	layer.layer = 1
	layer.visible = false
	add_child(layer)

	ui = Control.new()
	ui.theme = ThemeFactory.build()
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	scrim = Scrim.new()
	ui.add_child(scrim)
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bubbles = Bubbles.new()
	ui.add_child(bubbles)
	bubbles.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	frame = SafeFrame.new()
	ui.add_child(frame)
	host = ScreenHost.new()
	frame.add_child(host)
	host.resized.connect(_queue_field_layout)

	_toast_panel = PanelContainer.new()
	_toast_panel.name = "NotificationToast"
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var toast_style := StyleBoxFlat.new()
	toast_style.bg_color = Color(0.075, 0.058, 0.049, 0.96)
	toast_style.border_color = Color(0.72, 0.50, 0.30, 0.9)
	toast_style.set_border_width_all(1)
	toast_style.set_corner_radius_all(10)
	toast_style.content_margin_left = 12
	toast_style.content_margin_right = 12
	toast_style.content_margin_top = 8
	toast_style.content_margin_bottom = 8
	_toast_panel.add_theme_stylebox_override("panel", toast_style)
	_toast = W.label("", &"Small")
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.add_child(_toast)
	_toast_panel.modulate.a = 0.0
	ui.add_child(_toast_panel)
	ui.resized.connect(_refresh_visible_toast, CONNECT_DEFERRED)
	_toast_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_toast_panel.offset_top = -260
	_toast_panel.offset_bottom = -200

	Game.phase_entered.connect(_on_phase)
	Game.marks_changed.connect(func() -> void: village.crowd.update_marks(Game.director, Game.m))
	Game.job_started.connect(_on_job_started)
	Game.job_finished.connect(_on_job_finished)
	Game.player_job_changed.connect(_on_player_job)
	Game.supplies_changed.connect(_on_supplies)
	Game.run_changed.connect(_on_run)
	Game.sabotaged.connect(_on_sabotaged)
	Game.box_appeared.connect(_on_box_appeared)
	Game.box_opened.connect(_on_box_opened)
	Game.run_distance = _run_distance
	Game.chat_line.connect(_on_chat)
	Game.clock_ticked.connect(func(s: int) -> void:
		if host.current != null:
			host.current.set_clock(s))
	Game.clock_expired.connect(func(_p: Match.Phase) -> void:
		if host.current != null:
			host.current.on_clock_expired())
	Game.vote_resolved.connect(func(tally: Dictionary, exiled: Villager) -> void:
		_exile_fx(exiled)
		if host.current is VoteScreen:
			var t: Dictionary[int, int] = {}
			t.assign(tally)
			(host.current as VoteScreen).show_result(t, exiled))
	Game.guest_answered.connect(func(admitted: bool) -> void:
		if host.current is DoorScreen:
			(host.current as DoorScreen).show_guest_result(admitted))


## Вызывается сценой загрузки, когда логотип отыграл.
func start() -> void:
	if _started:
		return
	_started = true
	layer.visible = true
	back_layer.visible = true
	village_layer.visible = true
	if Diag.crashed_last_time or Game.has_day_checkpoint():
		var crash_screen := CrashScreen.new()
		crash_screen.crashed = Diag.crashed_last_time
		Diag.crashed_last_time = false
		show(crash_screen)
	else:
		show_menu()
	if not Save.load_notice.is_empty():
		toast(L.t("save." + Save.load_notice), 5.0, 5)    # файл прогресса не читался: восстановлен или начат заново
		Save.load_notice = ""


func set_simplified_graphics(on: bool) -> void:
	if perf != null:
		perf.simplified = on
	if is_instance_valid(host) and host.current is MenuScreen:
		(host.current as MenuScreen).set_simplified_graphics(on)
	if _village == null:
		return
	_village.set_simplified_graphics(on)
	_update_night_grade(_village.night)


## В меню есть свой фон, поэтому карту готовим при первом обращении к игровому полю.
func _create_village() -> VillageView:
	var match_village: VillageDef = Game.m.village if Game.m != null else default_village
	var open: int = Game.m.config.shelters if Game.m != null else Save.config.shelters
	var view := VillageView.new()
	view.setup(match_village, open, L.houses(match_village.houses_key))
	view.modulate.a = 0.0
	view.hide()
	view.process_mode = Node.PROCESS_MODE_DISABLED
	_field_layer.add_child(view)
	_field_layer.move_child(view, 0)
	view.night_changed.connect(_update_night_grade)
	view.set_simplified_graphics(Save.simplified_graphics)
	_update_night_grade(view.night)
	return view


## 5 секунд подряд меньше 25 кадров: упрощённая графика включается сама, один раз за установку.
## Если игрок потом выключит её руками, игра не включит её снова.
func _on_perf_degraded() -> void:
	Diag.step("кадры: %.0f fps, упрощённая графика включена" % perf.fps)
	if Save.simplified_graphics or Save.perf_auto_done:
		return
	Save.set_perf_auto_done(true)
	Save.set_simplified_graphics(true)
	set_simplified_graphics(true)
	toast(L.t("perf.auto_simplified"), 1.4, 1)


func _update_night_grade(amount: float) -> void:
	if grade_overlay == null or _grade_material == null:
		return
	var night := clampf(amount, 0.0, 1.0)
	if Save.simplified_graphics:
		# Не считываем весь экран ради ночной цветокоррекции на слабом устройстве.
		# Полупрозрачный сине-серый слой сохраняет ночное настроение с меньшей ценой.
		grade_overlay.material = null
		grade_overlay.color = Color(0.20, 0.29, 0.43, 0.11 * night)
		grade_overlay.visible = night > 0.01
		return
	grade_overlay.material = _grade_material
	grade_overlay.color = Color.WHITE
	_grade_material.set_shader_parameter("strength", night)
	grade_overlay.visible = night > 0.001


# =============================================================
# Навигация
# =============================================================
func show_menu() -> void:
	_wardrobe_return_page = -1
	Game.abandon(true)
	_home_village()
	var s := MenuScreen.new()
	s.difficulty = Save.difficulty
	s.cfg = Save.config
	show(s)


func show_settings() -> void:
	Game.abandon(true)
	_home_village()
	var s := SettingsScreen.new()
	s.cfg = Save.config.duplicate() as GameConfig
	s.haptics = Save.haptics
	s.difficulty = Save.difficulty
	show(s)


## Скрытое отладочное меню. Только в отладочной сборке.
func show_debug() -> void:
	if not DebugScreen.available():
		return
	Game.abandon(true)
	_home_village()
	show(DebugScreen.new())


func show_wardrobe() -> void:
	var result := host.current as EndScreen
	_wardrobe_return_page = result.result_page() if result != null else -1
	if result == null:
		Game.abandon(true)
		_home_village()
	show(WardrobeScreen.new())


func _return_from_wardrobe() -> void:
	if _wardrobe_return_page >= 0 and Game.m != null and Game.m.phase == Match.Phase.OVER:
		var result := EndScreen.new()
		result.return_page = _wardrobe_return_page
		_wardrobe_return_page = -1
		show(result)
	else:
		show_menu()


func start_match(varied_solo_map: bool = false) -> void:
	Game.start(Save.config, "", {}, varied_solo_map)


## Глава кампании. Пустой id — продолжить с первой непройденной.
func start_chapter(id: String = "", force: bool = false) -> void:
	if _launching_chapter:
		return
	if id.is_empty():
		id = Campaign.current()
	if not force and not Campaign.unlocked(id):
		toast(L.t("camp.locked"), 1.4, 2)
		return
	Save.mark_howto()
	# Предыстория должна предшествовать стуку: первая глава обходит экран пролога.
	if id == "a1c1" and not Campaign.story_preview() and not Juice.instant and Save.comics_on and (not Save.comics_skip_seen or not Slides.seen("prologue")):
		_launching_chapter = true
		var source := host.current
		await SlidePlayer.play(source, "prologue", true)
		_launching_chapter = false
		if source != host.current:
			return
	Game.start(Campaign.config(id), "", Campaign.chapter(id))


func start_chapter_with_intro(id: String = "") -> void:
	start_chapter(id)


func show_book() -> void:
	Game.abandon(true)
	_home_village()
	show(BookScreen.new())


func show_campaign() -> void:
	Game.abandon(true)
	_home_village()
	show(CampaignScreen.new())


## Испытание дня: одна попытка в сутки. Уже сыграно — сказать, когда следующее.
func start_daily() -> bool:
	var date := Challenge.today()
	if Save.daily_last == date:
		toast(L.t("daily.tomorrow"), 1.4, 2)
		return false
	Game.start(Challenge.config(Challenge.rule_for(date)), date)
	return true


func show_howto() -> void:
	Game.abandon(true)
	_home_village()
	var s := HowToScreen.new()
	show(s)


func show(s: Screen) -> void:
	Diag.step("экран: %s" % s.screen_id())
	if perf != null:
		perf.reset_stats()
	_menu_horror.call("set_menu_active", s is MenuScreen)
	Sfx.stop_voice_line()
	# Музыкальная тема зависит от исхода партии, ночи и связей персонажей.
	s.m = Game.m
	Sfx.set_ambience(s.ambience(), 2.8, s.ambience_volume_db())
	Sfx.set_place_layer(Game.m.village.ground if Game.m != null else "",
		Game.m.village.river if Game.m != null else false, s.ambience())
	var score := s.music()
	var fade := Sfx.MUSIC_FADE
	if Game.m != null:
		if s is WardrobeScreen and Game.m.phase == Match.Phase.OVER:
			score = Sfx.music_name
		elif s is VoteScreen:
			score = &"theme_tense" if Sfx.has_sound(&"theme_tense") else Sfx.stage_music(&"night")
			fade = 1.6
		elif s is MorningScreen:
			var morning := s as MorningScreen
			if morning.you_died():
				score = &""
				fade = 0.7
			elif score == &"":
				score = &"theme_grief" if not Game.m.report.deaths().is_empty() else &"end_dawn"
		elif s is EndScreen and score == &"":
			var won: bool = (Game.m.winner == Match.Team.PEOPLE) != Game.m.player().is_upyr
			score = &"end_dawn" if won else &"end_dark"
		elif s is PrologueScreen and score == &"":
			score = Sfx.stage_music(&"day")
	Sfx.set_music(score, fade)
	Sfx.heartbeat(s.heart())
	bubbles.clear()
	bubbles.field = Rect2()
	if _village != null:
		_village.set_selected_house(-1)
		_village.set_house_going(PackedInt32Array(), false)
		_village.focus_map_marker(-1, -1)
		_village.jobs_layer.suggested_job = -1
		_village.jobs_layer.focus_job(-1)
	s.setup(Game.m, Game.director)
	s.intent.connect(handle_intent.bind(s))
	host.show_screen(s)
	atmos.set_tension(Game.m.day if Game.m != null and (s is DoorScreen or s is NightScreen) else 0)
	if s.door_open() >= 0.0:
		var outside_view := s is DoorScreen and (s as DoorScreen).role == Match.DoorRole.GUEST
		atmos.set_door_place(Game.m.village.ground if Game.m != null else "", outside_view)
		atmos.door(s.door_open())
	else:
		var md := s.mood()
		atmos.mood(md.x, md.y)
	if s is DoorScreen:
		var d := s as DoorScreen
		d.knock_fx.connect(atmos.knock)
		d.open_fx.connect(func(a: float) -> void: atmos.door(a, 0.5))
		d.pass_fx.connect(atmos.door_pass)
		d.candle_fx.connect(func(level: int) -> void: atmos.set_candle(level, false))
		d.flicker_fx.connect(atmos.flicker)
		d.shadow_fx.connect(atmos.pass_shadow)
		atmos.set_candle(Game.m.candle if Game.m != null and d.role == Match.DoorRole.HOST else 0, true)
	if s is MorningScreen:
		(s as MorningScreen).death_fx.connect(atmos.blood_flash)
	if s is NightScreen and Game.m != null:
		var ns := s as NightScreen
		village.set_house_going(ns.going_counts(), true)
		village.set_selected_house(ns.picked)
	_frame_field(s)
	Game.release(&"hint")
	if chapter_guides() and s is DayScreen:
		(s as DayScreen).setup_first_contact.call_deferred()
	elif chapter_guides() and s is NightScreen and Game.run_on:
		(s as NightScreen).start_lesson.call_deferred()
	elif chapter_guides() and s is VoteScreen and Game.m.player().alive:
		(s as VoteScreen).start_lesson.call_deferred()
	elif not chapter_guides() and Game.m != null and s.hint_id() != "" and not Save.hint_seen(s.hint_id()) \
		and (String(Game.chapter.get("id", "")) != "a1c1" or not Save.hint_seen("guide_skip")):
		s.show_hint()
		# первая ночь: колокол ждёт, пока новичок прочитает подсказку и выберет дом
		if s is NightScreen and Game.run_on:
			Game.hold(&"hint")


func chapter_guides() -> bool:
	return Game.m != null and String(Game.chapter.get("id", "")) == "a1c1" \
		and not Save.hint_seen("guide_skip") and not Juice.instant


## Подсказка выполнила своё: игрок сделал то, о чём она говорила.
const HINT_DONE := {
	"day": [&"field_tap", &"accuse", &"invite", &"ask", &"defend", &"say"],
	"night": [&"choose_house", &"select_house"],
	"door": [&"admit", &"plea", &"door_inspect"],
}


func _hint_done(sender: Screen, action: StringName) -> void:
	var id := sender.hint_id()
	if id != "" and HINT_DONE.has(id) and (HINT_DONE[id] as Array).has(action):
		Save.mark_hint(id)
		sender.hide_hint()
		Game.release(&"hint")


## Кадрирование поля под экран. Ждём раскладку, затем плавно ведём камеру.
func _queue_field_layout() -> void:
	if _frame_pending:
		return
	_frame_pending = true
	_refresh_field_layout.call_deferred()


func _refresh_field_layout() -> void:
	_frame_pending = false
	if is_instance_valid(host.current):
		_frame_field(host.current)


func _frame_field(s: Screen) -> void:
	frame_busy += 1
	for i in range(3):
		await get_tree().process_frame
	frame_busy -= 1
	if not is_instance_valid(s) or s != host.current:
		return
	var visible_field := s.field_ratio() > 0.0 and s.door_open() < 0.0
	if not visible_field and _village == null:
		field_screen = s
		return
	var dur := 0.0 if Juice.instant else 0.6
	village.set_open_count(Game.m.config.shelters if Game.m != null else Save.config.shelters)
	if _field_fade != null:
		_field_fade.kill()
	Diag.step("поле: %s" % ("кадр" if visible_field else "скрыто"))
	if visible_field:
		village.show()
		village.process_mode = Node.PROCESS_MODE_INHERIT
		var r := s.field_rect_local()
		r.position += host.global_position
		var me_fig: VillagerFigure = village.crowd.figures.get(0) if Game.m != null else null
		var is_day := s is DayScreen and me_fig != null
		var follow_player := is_day and Game.m.player().alive
		village.follow = me_fig if follow_player else null
		village.parallax = is_day                      # сдвиг слоёв только на дневном экране, ночью и в меню они стоят
		var zoom := s.field_zoom() if not is_day or follow_player else 1.0
		village.frame_to(r, ui.size.x, dur, zoom, me_fig.position.x if follow_player else -1.0, is_day, s.field_camera_inset())
		village.jobs_layer.m = Game.m
		village.jobs_layer.visible = is_day
		bubbles.field = r
		village.set_mood(s.mood().x, 0.0 if Juice.instant else s.mood_duration())
		_fade_field(true, dur)
		_tween_to(scrim, "field_top", r.position.y, dur)
		_tween_to(scrim, "top", r.end.y, dur)
		_tween_to(scrim, "strength", 1.0, dur)
	else:
		village.follow = null
		village.parallax = false
		village.jobs_layer.visible = false
		_fade_field(false, dur * 0.6)
		_tween_to(scrim, "strength", 0.0, dur * 0.6)
	field_screen = s


func _fade_field(on: bool, duration: float) -> void:
	var target := 1.0 if on else 0.0
	if duration <= 0.0 or is_equal_approx(village.modulate.a, target):
		village.modulate.a = target
		if not on:
			_suspend_field()
		return
	_field_fade = create_tween()
	_field_fade.tween_property(village, "modulate:a", target, duration)
	if not on:
		_field_fade.tween_callback(_suspend_field)


func _suspend_field() -> void:
	village.hide()
	village.process_mode = Node.PROCESS_MODE_DISABLED


## Следы прошедшей ночи на земле: кровь и следы к дверям лежат с утра до следующей ночи,
## лужи — от дождливой ночи до следующей.
func _sync_traces(phase: Match.Phase) -> void:
	var blood := PackedVector2Array()
	var trails := PackedVector2Array()
	var after_night := phase == Match.Phase.MORNING or phase == Match.Phase.DAY or phase == Match.Phase.VOTE or phase == Match.Phase.OVER
	# TASK-090: следы идут из журнала и держатся до конца главы, не больше TRACE_LIMIT на карте
	if phase != Match.Phase.PROLOGUE and phase != Match.Phase.IDLE:
		for t: Dictionary in Game.m.world.ground_traces(0):
			var h := int(t.house)
			var on_house := h >= 0 and h < village.def.shelters.size()
			if t.kind == "blood":
				if on_house:
					blood.append(village.door_point(h) + Vector2(0, 4))
				elif h < 0:
					blood.append(village.street_point(int(t.who)))
			elif on_house:
				trails.append(village.door_point(h))
	village.set_traces(blood, trails)
	var losses := {}
	if after_night:
		for villager: Villager in Game.m.villagers:
			if villager.alive or villager.night_house < 0 or villager.night_house >= village.def.shelters.size():
				continue
			losses[villager.night_house] = 2 if villager.exiled else 1
	village.set_loss_houses(losses)
	village.set_rain(Game.m.night_event == Match.Event.RAIN and phase != Match.Phase.PROLOGUE and phase != Match.Phase.IDLE)
	village.set_weather(Weather.for_match(Game.m, phase))
	village.set_flood(Game.m.flooded_house)
	_mix_world(phase)
	if phase == Match.Phase.DAY and village.def != null and village.def.rails_y >= 0.0 and not Juice.instant and randf() < 0.6:
		_whistle.call_deferred()                 # станция (TASK-031): редкий гудок вдали


func _tween_to(obj: Object, prop: String, value: float, dur: float) -> void:
	if dur <= 0.0:
		obj.set_indexed(prop, value)
		return
	Juice.tween().tween_property(obj, prop, value, dur)


# =============================================================
# Game → экраны
# =============================================================
var _populated_for: Match = null
var default_village: VillageDef            ## деревня меню и быстрой партии; у глав акта II — своя карта


## Меню и экраны вне партии: поле пустое, на нём родная деревня.
func _home_village() -> void:
	_populated_for = null
	var menu_weather := Weather.for_menu()
	if _village != null:
		_village.crowd.clear()
		_village.eyes.set_enabled(false)
		_village.set_branches_visible(true)
		_village.set_village(default_village, Save.config.shelters, L.houses())
		_village.set_traces(PackedVector2Array(), PackedVector2Array())
		_village.set_loss_houses({})
		_village.set_rain(false)
		_village.set_weather(menu_weather)
		_village.set_flood(-1)
	Sfx.set_weather_layer(menu_weather)
	Sfx.set_life(0.0, false)
	Sfx.set_tension(0.0)


## Звуковые слои мира (TASK-069): погода, жизнь посёлка и напряжение по состоянию партии.
## Чем меньше живых, тем тише говор; к ночи и к пустому посёлку фон глохнет, пульс частит.
func _mix_world(phase: int) -> void:
	# у двери ночью игрок в доме: дождь слышен через стену и по крыше, гром глухой
	Sfx.set_weather_layer(village.weather_state, 3.0, phase == Match.Phase.DOOR)
	var total := Game.m.villagers.size()
	var alive := 0
	for v: Villager in Game.m.villagers:
		if v.alive:
			alive += 1
	var ratio := float(alive) / float(total) if total > 0 else 1.0
	var day := phase == Match.Phase.DAY or phase == Match.Phase.MORNING or phase == Match.Phase.VOTE
	var night := phase == Match.Phase.NIGHT or phase == Match.Phase.DOOR
	Sfx.set_life(ratio, day)
	Sfx.set_tension(clampf((1.0 - ratio) * 0.9 + (0.25 if night else 0.0), 0.0, 1.0))


func _on_phase(phase: Match.Phase) -> void:
	if phase == Match.Phase.PROLOGUE or _populated_for != Game.m:   # глава со стука начинается без пролога
		_populated_for = Game.m
		village.set_village(Game.m.village, Game.m.config.shelters, L.houses(Game.m.village.houses_key))
		village.crowd.populate(Game.m)
		village.crowd.update_marks(Game.director, Game.m)
	village.crowd.day_jobs = Game.m.jobs
	village.set_talismans(Game.m.talisman)
	village.set_tunnel(Game.m.tunnel)
	if phase == Match.Phase.DOOR and host.current is NightScreen and not Juice.instant:
		var boarding_match := Game.m
		var boarding_screen := host.current
		Game.hold(&"threshold_transition")
		village.crowd.stage_boarding(boarding_match, true)
		await Juice.wait(VillagerFigure.THRESHOLD_TRANSITION)
		if Game.m == boarding_match:
			Game.release(&"threshold_transition")
		if Game.m != boarding_match or Game.m.phase != phase or host.current != boarding_screen:
			return
	village.crowd.sync(Game.m, phase)
	village.eyes.set_enabled(phase == Match.Phase.NIGHT or phase == Match.Phase.DOOR)
	# ночью горит столько фонарей, сколько фонарного масла удалось собрать
	var night_phase := phase == Match.Phase.NIGHT or phase == Match.Phase.DOOR
	var fueled := 0 if Game.m.night_event == Match.Event.RAIN else mini(Game.m.resource_count(JobDef.Kind.LAMP), village.def.lamps.size())
	village.set_lamps_fueled(fueled if night_phase else 99)
	_sync_traces(phase)
	# метка «Вы»: в первых трёх партиях всегда, потом — только в прологе
	village.crowd.set_player_highlight(phase == Match.Phase.PROLOGUE or int(Save.stats["games"]) < 3)
	match phase:
		Match.Phase.PROLOGUE:
			show(PrologueScreen.new())
		Match.Phase.DAY:
			show(DayScreen.new())
		Match.Phase.VOTE:
			show(VoteScreen.new())
		Match.Phase.NIGHT:
			show(NightScreen.new())
			village.crowd.send_wanderers(Game.m)
		Match.Phase.DOOR:
			var d := DoorScreen.new()
			d.role = Game.door_role()
			d.seat = Game.door_seat()
			d.pleas = Game.host_pleas.duplicate()
			d.dilemma = Game.dilemma.duplicate()
			show(d)
		Match.Phase.MORNING:
			show(MorningScreen.new())
		Match.Phase.OVER:
			var e := EndScreen.new()
			e.offer = Save.offer
			e.difficulty = Save.difficulty
			show(e)


## Обвинение в реплике: говорящий злится и показывает пальцем, названный пугается.
## Кого обвиняют, реплика знает сама (ChatLine.about) — от языка это не зависит.
func _react_to_accusation(line: ChatLine) -> void:
	if Game.m == null or line.speaker == null:
		return
	var v := line.about
	if v != null and v != line.speaker and v.alive and not v.is_player:
		_accuse_fx(line.speaker, v)


## Жест игрока на поле: ты показываешь пальцем, киваешь или качаешь головой; тот, кому жест, отвечает лицом.
func _gesture_fx(kind: String, target: Villager) -> void:
	var cr := village.crowd
	if not cr.figures.has(0) or not cr.figures.has(target.id):
		return
	var me: VillagerFigure = cr.figures[0]
	var t: VillagerFigure = cr.figures[target.id]
	var dir := signf(t.position.x - me.position.x) if t.position.x != me.position.x else 1.0
	me.look_at_x(t.position.x, 2.0)
	t.look_at_x(me.position.x, 2.0)
	match kind:
		"point":
			me.set_emotion("point", 1.8, dir)
			t.set_emotion("shocked", 1.6)
			t.recoil(dir, 1.0)
			cr.turn_to(t.position.x, [0, target.id] as Array[int], 400.0, 2.5)
		"trust":
			me.set_emotion("happy", 1.2)
			t.set_emotion("relieved", 1.6)
		"distrust":
			me.set_emotion("suspicious", 1.6)
			t.set_emotion("sad", 1.4)
	Sfx.play(&"tap")


func _accuse_fx(who: Villager, target: Villager) -> void:
	var cr := village.crowd
	if not cr.figures.has(who.id) or not cr.figures.has(target.id):
		return
	var a: VillagerFigure = cr.figures[who.id]
	var t: VillagerFigure = cr.figures[target.id]
	a.set_emotion("angry", 2.6, signf(t.position.x - a.position.x) if t.position.x != a.position.x else 1.0)
	t.set_emotion("shocked", 2.6)
	t.recoil(signf(t.position.x - a.position.x) if t.position.x != a.position.x else 1.0)
	# толпа поворачивается к обвинённому; кто-то щурится с подозрением
	cr.turn_to(t.position.x, [who.id, target.id] as Array[int], 400.0, 3.0)
	for vid: int in cr.figures:
		if vid == who.id or vid == target.id or vid == 0:
			continue
		if randf() < 0.45:
			(cr.figures[vid] as VillagerFigure).set_emotion("suspicious", 2.2)


## Изгнание: изгнанный пугается, остальные смотрят на него, кто-то растерян.
func _exile_fx(exiled: Villager) -> void:
	if exiled == null or not village.crowd.figures.has(exiled.id):
		return
	var cr := village.crowd
	var f: VillagerFigure = cr.figures[exiled.id]
	f.set_emotion("scared", 2.5)
	cr.turn_to(f.position.x, [exiled.id] as Array[int], 600.0, 3.0)
	for vid: int in cr.figures:
		if vid != exiled.id and randf() < 0.4:
			(cr.figures[vid] as VillagerFigure).set_emotion("confused" if randf() < 0.5 else "sad", 2.0)


## Упырь иногда выдаёт себя: на долю секунды жуткая ухмылка. Только днём и редко.
var _sly_in := 30.0


func _sly_step(delta: float) -> void:
	if Game.m == null or Game.m.phase != Match.Phase.DAY or Game.held():
		return
	_sly_in -= delta
	if _sly_in > 0.0:
		return
	_sly_in = randf_range(22.0, 40.0)
	var ups: Array[Villager] = []
	for v: Villager in Game.m.alive_bots():
		if v.is_upyr and village.crowd.figures.has(v.id):
			ups.append(v)
	if ups.is_empty():
		return
	var u: Villager = ups[randi() % ups.size()]
	(village.crowd.figures[u.id] as VillagerFigure).set_emotion("sly", 0.45)
	Diag.step("ухмылка: %s" % u.name)


func _on_chat(line: ChatLine) -> void:
	if host.current is DayScreen:
		(host.current as DayScreen).append_line(line)
		var npc: Npc = village.crowd.npcs.get(line.npc_id) if not line.npc_id.is_empty() else null
		if npc != null and npc.visible:
			npc.poke()
			bubbles.say(npc.who, line.npc_text, npc.head_global(), false, npc, line)
		if line.speaker != null and village.crowd.figures.has(line.speaker.id):
			var f: VillagerFigure = village.crowd.figures[line.speaker.id]
			village.crowd.turn_to(f.position.x, [line.speaker.id] as Array[int], 260.0, 2.2)
			var b := bubbles.say(line.speaker.name, line.text, f.head_global(), line.speaker.is_player, f, line)
			f.talk(b.life if b != null else 2.5)
			if not line.emotion.is_empty():
				f.set_emotion(line.emotion, b.life if b != null else 4.0)
			Sfx.voice(line.speaker.id, line.speaker.female, line.text.length(), f.mood, line.speaker.age)
			_react_to_accusation(line)


# =============================================================
# Экраны → Game
# =============================================================
func handle_intent(action: StringName, data: Dictionary, sender: Screen) -> void:
	if sender != host.current:
		return
	if action == Intent.FIELD_PAN:
		_pan_field(sender, float(data.get("dx", 0.0)))      # движений пальца много: в журнал шагов не пишем
		return
	Diag.step("действие: %s" % action)
	if action != Intent.FIELD_TAP and action != Intent.SELECT_HOUSE:
		_hint_done(sender, action)
	match action:
		Intent.START:
			_new_game_audio_cue()
			_apply_settings(data)
			if Campaign.is_new() and int(Save.stats["games"]) == 0:
				start_chapter_with_intro("a1c1")
			else:
				start_match()
		Intent.START_SOLO:
			_new_game_audio_cue()
			_apply_settings(data)
			start_match(true)
		Intent.OPEN_HOWTO:
			show_howto()
		Intent.HOWTO_DONE:
			Save.mark_howto()
			show_menu()
		Intent.OPEN_SETTINGS:
			show_settings()
		Intent.OPEN_DEBUG:
			show_debug()
		Intent.DEBUG_CLOSE:
			show_settings()
		Intent.DEBUG_CHAPTER:
			if DebugScreen.available() and Campaign.ORDER.has(String(data.get("id", ""))):
				start_chapter(String(data.id), true)
		Intent.EXIT:
			Diag.clean_exit()
			get_tree().quit()
		Intent.SET_PLAYER_NAME:
			var entered := await TextSheet.ask(sender, SocialContent.name_prompt(), PackedStringArray(), Save.player_name, 20)
			if Save.set_player_name(entered):
				if sender is MenuScreen:
					(sender as MenuScreen).refresh(Save.difficulty, Save.config)
				elif sender is WardrobeScreen and sender == host.current:
					sender.build()
		Intent.BACK:
			_apply_settings(data)
			if sender is WardrobeScreen:
				_return_from_wardrobe()
			else:
				show_menu()
		Intent.RESUME_DAY:
			if not Game.resume_day_checkpoint():
				toast(L.t("menu.resume_unavailable"), 1.4, 4)
		Intent.OPEN_CAMPAIGN:
			show_campaign()
		Intent.OPEN_BOOK:
			show_book()
		Intent.PLAY_CHAPTER:
			start_chapter_with_intro(String(data.get("id", "")))
		Intent.SKIP_TO_END:
			Game.skip_to_end()
		Intent.AGAIN:
			if data.has("difficulty"):
				Save.set_difficulty(data.difficulty)
			start_match(Game.chapter.is_empty() and Game.daily.is_empty())
		Intent.SET_DIFFICULTY:
			Save.set_difficulty(data.d)
			if sender is MenuScreen:
				(sender as MenuScreen).refresh(Save.difficulty, Save.config)
		Intent.FIELD_HOLD:
			if Game.m == null or not (sender is DayScreen) or Game.m.phase != Match.Phase.DAY or not Game.m.player().alive:
				return
			var hv := village.crowd.figure_at(data.pos)
			var hold_v := Game.m.get_villager(hv) if hv >= 0 else null
			if hold_v != null and hold_v.alive and not hold_v.is_player:
				Juice.haptic(Juice.Haptic.TAP)
				village.crowd.figures[hv].poke()
				(sender as DayScreen).gesture_actions(hold_v)
		Intent.GESTURE:
			if Game.m != null and Game.m.phase == Match.Phase.DAY:
				var gt := Game.m.get_villager(int(data.id))
				if gt != null and gt.alive and not gt.is_player:
					_gesture_fx(String(data.kind), gt)
					Game.gesture(String(data.kind), gt.id)
		Intent.DAILY:
			start_daily()
		Intent.OPEN_WARDROBE:
			show_wardrobe()
		Intent.WEAR:
			if Save.wear(String(data.kind), String(data.id)) and sender is WardrobeScreen:
				Sfx.play(&"tap")
				(sender as WardrobeScreen).build()
		Intent.SET_TEXT:
			Save.set_text_size(int(data.size))
			ui.theme = ThemeFactory.build()
			if sender is SettingsScreen:
				(sender as SettingsScreen).build()
		Intent.SET_LANG:
			Save.set_lang(String(data.code))
			relocalize()
			if sender is SettingsScreen:
				var ss := sender as SettingsScreen
				ss.build()
				ss.refresh_locale()
			else:
				show_menu()
		Intent.CONTINUE:
			Game.proceed()
		Intent.SAY:
			Game.say(data.text)
		Intent.ACCUSE:
			if Game.m != null:
				_accuse_fx(Game.m.player(), Game.m.get_villager(int(data.id)))
			Game.accuse(data.id)
		Intent.INVITE:
			Game.invite(data.id, data.house)
		Intent.ASK:
			Game.ask(data.id)
		Intent.PROMISE:
			Game.promise(int(data.id), String(data.kind))
		Intent.CONFRONT:
			Game.confront(String(data.a), String(data.b))
		Intent.SEND_AWAY:
			Game.send_away(int(data.id))
		Intent.PERSONAL_TALK:
			if sender is DayScreen and Game.personal_talk(int(data.id), int(data.choice)):
				(sender as DayScreen).contact_done(Game.m.get_villager(int(data.id)))
		Intent.COMFORT_MOURNER:
			if sender is DayScreen:
				Game.comfort_mourner(int(data.id), int(data.choice))
		Intent.QUESTION_REPLY:
			if sender is DayScreen:
				Game.answer_question(int(data.id), String(data.answer), int(data.answer_kind), String(data.get("kind", "")))
		Intent.DEFEND:
			Game.defend()
		Intent.END_DAY:
			Game.end_day()
		Intent.VOTE:
			Game.vote(int(data.id))
		Intent.CHOOSE_HOUSE:
			Game.choose_house(int(data.house))
		Intent.ADMIT:
			var ids: Array[int] = []
			ids.assign(data.ids)
			Game.admit(ids)
		Intent.DOOR_INSPECT:
			if sender is DoorScreen:
				var tell := Game.inspect_visitor(int(data.id))
				if tell != &"":
					(sender as DoorScreen).show_inspection(int(data.id), tell, true)
		Intent.CANDLE:
			if sender is DoorScreen and Game.m != null and Game.m.phase == Match.Phase.DOOR and not (sender as DoorScreen).is_locked():
				var next: int = {0: 1, 1: -1, -1: 0}.get(Game.m.candle, 0)
				Game.m.set_candle(next)
				(sender as DoorScreen).show_candle(next)
		Intent.PLEA:
			Game.plea(data.plea)
		Intent.ELDER:
			var t := Game.m.get_villager(int(data.id))
			var res := Game.elder_check(t.id)
			if res >= 0:
				Sfx.play(&"reveal")
				toast(L.t("toast.elder_upyr" if res == 1 else "toast.elder_human", {"who": t}), 2.4, 3)
		Intent.HEAL:
			if Game.heal() and sender is NightScreen:
				Sfx.play(&"tap")
				(sender as NightScreen).show_healed()
		Intent.MEETING:
			Sfx.play(&"bell")
			Game.call_meeting(0)
		Intent.TUNNEL:
			Game.go_tunnel()
		Intent.WORK:
			go_work(int(data.ji), bool(data.get("sab", false)))
		Intent.SELECT_HOUSE:
			if Game.run_to_house(int(data.house)):
				_hint_done(sender, action)
			else:
				toast(L.t("night.no_route"), 2.4, 2)
		Intent.FIELD_TAP:
			if sender is NightScreen:
				var hi := village.house_at(data.pos)
				if hi >= 0:
					Juice.haptic(Juice.Haptic.TAP)
					Sfx.play(&"tap")
					(sender as NightScreen).select_house(hi)
				return
			var vid := village.crowd.figure_at(data.pos)
			if Game.m == null:
				return
			var day_play: bool = sender is DayScreen and Game.m.player().alive and Game.m.phase == Match.Phase.DAY
			if day_play and village.jobs_layer.boat_rect_global().has_point(data.pos):
				(sender as DayScreen).inspect_boat()
				return
			var ji := village.jobs_layer.job_at(data.pos) if day_play else -1
			var on_job_icon := ji >= 0 and village.jobs_layer.sign_rect_global(ji).has_point(data.pos)
			var bubble: Bubbles.Bubble = bubbles.bubble_at(data.pos) if day_play else null
			if bubble != null and bubble.entry != null and not on_job_icon:
				var selected: Array[ChatLine] = [bubble.entry]
				JournalSheet.open(sender, selected)
				return
			var nid := village.crowd.npc_at(data.pos) if day_play else ""
			if not nid.is_empty():
				village.crowd.npcs[nid].poke()          # хозяин места: один вопрос в день (TASK-021, 027)
				Juice.haptic(Juice.Haptic.TAP)
				Sfx.play(&"tap")
				(sender as DayScreen).npc_actions(nid)
				return
			# Расширенная зона дела не перехватывает касание жителя.
			if ji >= 0 and (vid < 0 or on_job_icon):
				village.focus_map_marker(-1, -1)
				village.jobs_layer.focus_job(ji)
				_hint_done(sender, action)
				if Game.m.player().is_upyr and Game.m.can_sabotage(ji):
					(sender as DayScreen).job_actions(ji)
				else:
					go_work(ji)
				return
			if vid < 0:
				if not day_play:
					return
				if Game.m.can_examine_boat():
					var bank := Campaign.boat_bank(Game.m.chapter_id)
					if bank.is_finite() and village.to_local(data.pos).distance_to(bank) <= 30.0:
						(sender as DayScreen).inspect_boat()
						return
				var house := village.house_at(data.pos)
				if house >= 0 and not village.dead_house(house):
					village.jobs_layer.focus_job(-1)
					village.focus_map_marker(house, -1)
					toast(L.t("day.shelter_use", {"name": village._title(house), "n": Game.m.config.capacity}), 1.4, 1)
					return
				walk_player(data.pos)
				return
			var v := Game.m.get_villager(vid)
			village.jobs_layer.focus_job(-1)
			village.focus_map_marker(-1, vid)
			_hint_done(sender, action)
			village.crowd.figures[vid].poke()
			Juice.haptic(Juice.Haptic.TAP)
			Sfx.play(&"tap")
			if v.alive and not v.is_player and sender is DayScreen:
				(sender as DayScreen).person_actions(v)
			elif v.is_player and sender is DayScreen and (village.crowd.figures[vid].hit_label(data.pos) or village.crowd.figures[vid].over_marks(data.pos)):
				(sender as DayScreen).marks_legend()     # тап по своей голове и значкам: что они значат
			elif v.is_player and sender is DayScreen and Game.m.phase == Match.Phase.DAY:
				walk_player(data.pos)                    # палец у ног — это шаг, а не вопрос


func _new_game_audio_cue() -> void:
	Sfx.play(&"latch", 0.9, -5.0)


# =============================================================
# Ходьба и дела днём
# =============================================================
## Игрок идёт в точку на поле (координаты экрана). Работу, если была, бросает.
func _whistle() -> void:
	await get_tree().create_timer(randf_range(4.0, 14.0)).timeout
	if Game.m != null and Game.m.phase == Match.Phase.DAY:
		Sfx.play(&"whistle", randf_range(0.92, 1.05), -16.0)


## Палец тянет поле днём: камера едет по посёлку, герой стоит. Тап по земле снова отправляет героя, и камера идёт за ним.
func _pan_field(sender: Screen, dx: float) -> void:
	if not (sender is DayScreen) or village == null or village.follow == null:
		return
	village.pan_by(-dx / maxf(0.1, village.scale.x))


func walk_player(global_pos: Vector2, after: Callable = Callable()) -> bool:
	var cr := village.crowd
	if not cr.figures.has(0):
		return false
	village.resume_follow()
	_walk_gen += 1
	Game.cancel_player_job()
	cr.at_job.erase(0)
	var target := cr.walk_clamp(village.to_local(global_pos))
	var player := cr.figures[0] as VillagerFigure
	var origin := player.position
	var screen := host.current
	return player.walk_to(target, func() -> void:
		if host.current == screen and screen is DayScreen and Game.m != null and Game.m.phase == Match.Phase.DAY:
			if player.position.distance_to(origin) >= 12.0:
				(screen as DayScreen).movement_lesson_done()
			if after.is_valid():
				after.call())


## Игрок идёт к делу и, дойдя, берётся за него. sab — игрок-упырь идёт портить.
func go_work(ji: int, sab: bool = false) -> void:
	var cr := village.crowd
	if Game.m == null or Game.m.phase != Match.Phase.DAY or not cr.figures.has(0) or ji < 0 or ji >= Game.m.jobs.size():
		return
	if not sab and not Game.m.job_available(ji):
		toast(_done_text(ji))
		return
	_walk_gen += 1
	var gen := _walk_gen
	Game.cancel_player_job()
	var f: VillagerFigure = cr.figures[0]
	var spot := cr.job_spot(ji, 0)
	cr.at_job[0] = ji
	Sfx.play(&"tap")
	if not sab:
		var kind := Game.m.jobs[ji].kind
		var key := Game.m.resource_kind_key(kind)
		if key.is_empty():
			key = "box" if kind == JobDef.Kind.BOX else ("ward" if kind == JobDef.Kind.TALISMAN else "")
		if not key.is_empty() and not Save.hint_seen("work_" + key):
			Save.mark_hint("work_" + key)
			var actual_effect := Game.m.resource_task_tip(kind)
			toast(actual_effect if not actual_effect.is_empty() else L.t("supply.tip." + key), 4.0, 2)
	var active_match := Game.m
	var start_on_arrival := func() -> void:
		if gen == _walk_gen and Game.m == active_match and Game.m.phase == Match.Phase.DAY:
			if f.position.distance_to(spot) >= 2.0:
				cr.at_job.erase(0)
				toast(L.t("toast.job_unreachable"), 1.8, 3)
			else:
				if Game.m.jobs[ji].kind == JobDef.Kind.WOOD:
					f.look_at_x(Game.m.jobs[ji].pos.x, 0.25)
				if not Game.start_player_job(ji, sab):
					toast(_done_text(ji))
	if not f.walk_to(spot, start_on_arrival):
		cr.at_job.erase(0)
		toast(L.t("toast.job_unreachable"), 1.8, 3)


func _done_text(ji: int) -> String:
	if Game.m.jobs[ji].kind == JobDef.Kind.BOX:
		return L.t("toast.box_taken")
	return L.t("toast.job_done", {"job": Game.m.jobs[ji].title})


func _on_sabotaged(_vid: int, ji: int) -> void:
	_spoiled_ji = ji
	village.jobs_layer.pop(ji, "spoil")
	Sfx.play(&"job_fail")


func _on_box_appeared(ji: int) -> void:
	var job: JobDef = Game.m.jobs[ji]
	job.pos = village.crowd.walk_clamp(job.pos)
	Game.m.box_pos = job.pos
	Sfx.play(&"knock", 0.7, -4.0)
	toast(L.t("toast.box"), 1.8, 2)


func _on_box_opened(vid: int, res: Dictionary) -> void:
	var ji := Game.m.job_index(&"box")
	if ji >= 0:
		village.jobs_layer.pop(ji, "box")
	Sfx.play(&"reveal", 1.0, 0.0 if vid == 0 else -8.0)
	if vid == 0:
		Juice.haptic(Juice.Haptic.SUCCESS)
		toast(Game.box_text(res), 3.2, 4)


func _on_job_started(vid: int, ji: int) -> void:
	if vid != 0:
		village.crowd.send_to_job(vid, ji)


func _on_job_finished(vid: int, ji: int, counted: bool, real: bool) -> void:
	if counted and village.crowd.figures.has(vid):
		(village.crowd.figures[vid] as VillagerFigure).set_emotion("happy", 1.4)
	# ящик и испорченное дело показывают свою всплывашку сами
	if ji != _spoiled_ji and Game.m.jobs[ji].kind != JobDef.Kind.BOX:
		var kind := "done" if counted else ("fail" if not real else "none")
		village.jobs_layer.pop(ji, kind)
		Sfx.play(&"job_done" if counted else &"job_fail", 1.0, 0.0 if vid == 0 else -9.0)
	_spoiled_ji = -1
	if vid == 0:
		village.crowd.at_job.erase(0)
		if counted:
			village.crowd.deliver_supplies(0, Game.m.jobs[ji].kind)
			Juice.haptic(Juice.Haptic.SUCCESS)
			if host.current is DayScreen and not Game.m.resource_kind_key(Game.m.jobs[ji].kind).is_empty():
				(host.current as DayScreen).work_lesson_done()
	else:
		village.crowd.leave_job(vid, counted)


func _on_player_job() -> void:
	var cr := village.crowd
	if cr.figures.has(0):
		var f := cr.figures[0] as VillagerFigure
		if Game.player_job >= 0:
			var site: JobDef = Game.m.jobs[Game.player_job]
			f.set_working(true, VillagerFigure.tool_for(site.kind), site, site.work_sec)
		else:
			f.set_working(false)
	village.jobs_layer.set_progress(Game.player_job, Game.player_job_progress())


# =============================================================
# Колокол: бег до дома
# =============================================================
## Путь жителя до двери дома по полю — от того места, где он стоит сейчас.
func _run_distance(vid: int, house: int) -> float:
	var f: VillagerFigure = village.crowd.figures.get(vid)
	if f == null or house < 0 or house >= village.def.shelters.size():
		return 200.0
	var target := village.crowd.door_spot(house, 0)
	var path := village.crowd.walk_route(f.position, target, house)
	if path.is_empty():
		return 0.0 if f.position.distance_to(target) < 2.0 else INF
	var distance := 0.0
	var previous := f.position
	for point: Vector2 in path:
		distance += previous.distance_to(point)
		previous = point
	return distance


func _on_run() -> void:
	if Game.m == null or not Game.run_on:
		return
	village.set_selected_house(Game.run_house)
	# пока первая ночь ждёт новичка над подсказкой, боты на поле стоят
	if not Game.held_by(&"hint"):
		village.crowd.arrange_run(Game.m, Game.run_choices, Game.run_react, Game.run_arrive, Game.run_house, Game.run_t)
	if host.current is NightScreen:
		(host.current as NightScreen).show_run(Game.run_house, run_ahead())


## Кто добежит до твоей двери раньше тебя — по тем же временам, по которым рассадят.
func run_ahead() -> PackedStringArray:
	var out := PackedStringArray()
	if Game.run_house < 0:
		return out
	var mine: float = Game.run_arrive.get(0, INF)
	var ahead: Array[Villager] = []
	for vid: int in Game.run_choices:
		var v := Game.m.get_villager(vid)
		if v != null and v.alive and Game.run_choices[vid] == Game.run_house and Game.run_arrive.get(vid, INF) < mine:
			ahead.append(v)
	ahead.sort_custom(func(a: Villager, b: Villager) -> bool: return Game.run_arrive[a.id] < Game.run_arrive[b.id])
	for v: Villager in ahead:
		out.append(v.name)
	return out


func _on_supplies() -> void:
	if Game.m != null:
		village.set_talismans(Game.m.talisman)
	if host.current is DayScreen:
		(host.current as DayScreen).update_supplies()


func _process(delta: float) -> void:
	_sly_step(delta)
	if Game.player_job >= 0 and village != null and village.jobs_layer.visible:
		village.jobs_layer.set_progress(Game.player_job, Game.player_job_progress())


func _unhandled_input(event: InputEvent) -> void:
	if not _started:
		return
	if event.is_action_pressed("ui_cancel") and not (event is InputEventKey and (event as InputEventKey).echo):
		_on_back()
		get_viewport().set_input_as_handled()
	else:
		_wrap_focus(event)


func _configure_ui_keys() -> void:
	for pair: Array in [["ui_up", KEY_W], ["ui_down", KEY_S], ["ui_left", KEY_A], ["ui_right", KEY_D]]:
		var action := StringName(pair[0])
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		var key := InputEventKey.new()
		key.physical_keycode = int(pair[1])
		if not InputMap.action_has_event(action, key):
			InputMap.action_add_event(action, key)


func _wrap_focus(event: InputEvent) -> void:
	var directions := [
		["ui_up", SIDE_UP], ["ui_down", SIDE_DOWN],
		["ui_left", SIDE_LEFT], ["ui_right", SIDE_RIGHT],
	]
	var side := -1
	for pair: Array in directions:
		if event.is_action_pressed(StringName(pair[0])):
			side = int(pair[1])
			break
	if side < 0:
		return
	var focused := get_viewport().gui_get_focus_owner() as Control
	if focused == null or focused.find_valid_focus_neighbor(side) != null:
		return
	var candidates: Array[Control] = []
	for node: Node in host.current.find_children("*", "Control", true, false):
		var control := node as Control
		if control.is_visible_in_tree() and control.focus_mode == Control.FOCUS_ALL and not control.is_queued_for_deletion() and not (control is BaseButton and (control as BaseButton).disabled):
			candidates.append(control)
	if candidates.is_empty():
		return
	var origin := focused.get_global_rect().get_center()
	var forward: Array[Control] = []
	for control: Control in candidates:
		var p := control.get_global_rect().get_center()
		if (side == SIDE_UP and p.y < origin.y) or (side == SIDE_DOWN and p.y > origin.y) or (side == SIDE_LEFT and p.x < origin.x) or (side == SIDE_RIGHT and p.x > origin.x):
			forward.append(control)
	if forward.is_empty():
		forward = candidates
	forward.sort_custom(func(a: Control, b: Control) -> bool:
		var ap := a.get_global_rect().get_center()
		var bp := b.get_global_rect().get_center()
		return ap.y < bp.y if side in [SIDE_UP, SIDE_DOWN] else ap.x < bp.x)
	var target: Control = forward[0] if side in [SIDE_DOWN, SIDE_RIGHT] else forward[forward.size() - 1]
	target.grab_focus()
	get_viewport().set_input_as_handled()


# =============================================================
# Кнопка «Назад» на Android
# =============================================================
func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_GO_BACK_REQUEST:
			if _started:
				_on_back()
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			Game.hold(&"background")
			Save.flush()
		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN:
			Game.release(&"background")


## Настройки: ступень лестницы или своя сложность, вибрация, сброс подсказок.
func _apply_settings(data: Dictionary) -> void:
	if data.get("reset_hints", false):
		Save.reset_hints()
	if not data.has("cfg"):
		return
	var d: String = data.get("difficulty", "custom")
	if Difficulty.PRESETS.has(d):
		Save.set_difficulty(d)
		Save.set_haptics(data.haptics)
	else:
		Save.set_settings(data.cfg, data.haptics)


func _on_back() -> void:
	var s := host.current
	if s != null and s.handle_back():
		return
	if s is MenuScreen:
		if _exit_armed:
			Diag.clean_exit()
			get_tree().quit()
			return
		_exit_armed = true
		toast(L.t("toast.back_exit"))
		_exit_arm_timer.start()
	elif s is SettingsScreen:
		var ss := s as SettingsScreen
		_apply_settings({"cfg": ss.cfg, "haptics": ss.haptics, "reset_hints": ss.reset_hints, "difficulty": ss.difficulty})
		show_menu()
	elif s is WardrobeScreen:
		_return_from_wardrobe()
	elif s is EndScreen or s is CampaignScreen or s is BookScreen:
		show_menu()
	elif s is HowToScreen:
		Save.mark_howto()
		show_menu()
	elif Game.active():
		await confirm_menu(s)


func confirm_menu(s: Screen, overlay: Control = null) -> void:
	if not is_instance_valid(s) or s != host.current:
		return
	var panel := overlay if is_instance_valid(overlay) and overlay.get_parent() == s else s
	if panel.has_node("ActionSheet"):
		return
	var caption := L.t("quit.ask") if Game.active() else L.t("quit.leave") + "?"
	if Game.has_day_checkpoint():
		caption += "\n" + L.t("menu.resume_day")
	var i := await ActionSheet.ask(panel, caption, PackedStringArray([L.t("quit.stay"), L.t("quit.leave")]))
	if i == 1 and is_instance_valid(s) and s == host.current:
		show_menu()


## Язык сменился: посёлок берёт названия домов и жителей своей страны, тема — шрифты под письменность.
func relocalize() -> void:
	if _village != null:
		_village.crowd.book = L.looks()
		_village.queue_redraw()
	_home_village()
	ThemeFactory.refresh_fonts()
	ui.theme = ThemeFactory.build()


func toast(text: String, hold: float = 1.4, priority: int = 0) -> void:
	var message := text.strip_edges()
	if message.is_empty() or not is_instance_valid(_toast) or not is_instance_valid(_toast_panel):
		return
	if _toast.text == message and _toast_motion != null and _toast_motion.is_running():
		return
	for i in _toast_queue.size():
		if String(_toast_queue[i].text) == message:
			_toast_queue[i].hold = maxf(float(_toast_queue[i].hold), hold)
			_toast_queue[i].priority = maxi(int(_toast_queue[i].priority), priority)
			_toast_queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				if int(a.priority) == int(b.priority):
					return int(a.order) < int(b.order)
				return int(a.priority) > int(b.priority))
			_preempt_toast_if_needed()
			_show_next_toast()
			return
	_toast_order += 1
	_toast_queue.append({"text": message, "hold": maxf(0.8, hold),
		"priority": priority, "order": _toast_order})
	_toast_queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.priority) == int(b.priority):
			return int(a.order) < int(b.order)
		return int(a.priority) > int(b.priority))
	_preempt_toast_if_needed()
	_show_next_toast()


func _preempt_toast_if_needed() -> void:
	if _toast_motion != null and _toast_motion.is_running() \
		and not _toast_queue.is_empty() \
		and int(_toast_queue[0].priority) > _toast_current_priority:
		_preempt_toast()


func _show_next_toast() -> void:
	if _toast_queue.is_empty() or not is_instance_valid(_toast) or not is_instance_valid(_toast_panel):
		return
	if _toast_motion != null and _toast_motion.is_running():
		return
	var message: Dictionary = _toast_queue.pop_front()
	_toast.text = String(message.text)
	_toast_current_priority = int(message.priority)
	_toast_current_order = int(message.order)
	_toast_current_deadline_ms = Time.get_ticks_msec() + roundi(float(message.hold) * 1000.0)
	_position_toast()
	_refresh_visible_toast.call_deferred()
	_toast_panel.modulate.a = 0.0
	_toast_motion = Juice.tween()
	_toast_motion.tween_property(_toast_panel, "modulate:a", 1.0, 0.2)
	_toast_motion.tween_interval(float(message.hold))
	_toast_motion.tween_property(_toast_panel, "modulate:a", 0.0, 0.4)
	_toast_motion.finished.connect(_on_toast_finished)


func _preempt_toast() -> void:
	if _toast_motion == null or not _toast_motion.is_running():
		return
	var remaining := maxf(0.0, float(_toast_current_deadline_ms - Time.get_ticks_msec()) / 1000.0)
	if remaining >= 0.6:
		var current_text := _toast.text.strip_edges()
		var duplicate := false
		for queued: Dictionary in _toast_queue:
			if String(queued.text) == current_text:
				queued.hold = maxf(float(queued.hold), remaining)
				duplicate = true
				break
		if not duplicate:
			_toast_queue.append({"text": current_text, "hold": remaining,
				"priority": _toast_current_priority, "order": _toast_current_order})
			_toast_queue.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				if int(a.priority) == int(b.priority):
					return int(a.order) < int(b.order)
				return int(a.priority) > int(b.priority))
	_toast_motion.kill()
	_toast_motion = null
	_toast_current_priority = -1
	_toast_current_order = -1
	_toast_current_deadline_ms = 0
	_toast_panel.modulate.a = 0.0


func _on_toast_finished() -> void:
	_toast_current_priority = -1
	_toast_current_order = -1
	_toast_current_deadline_ms = 0
	_show_next_toast()


## Сообщения рабочего дня держим над нижней панелью, а не поверх кнопок и журнала.
func _refresh_visible_toast() -> void:
	if _toast_current_order >= 0:
		_position_toast()


func _position_toast() -> void:
	if not is_instance_valid(_toast_panel) or not is_instance_valid(ui):
		return
	var current := host.current if is_instance_valid(host) else null
	if current is Screen:
		var screen := current as Screen
		if is_instance_valid(screen.field_hud_panel) and screen.field_hud_panel.is_visible_in_tree():
			var canvas_to_ui := ui.get_global_transform_with_canvas().affine_inverse()
			var field_global := village.field_rect_global()
			var field_start := canvas_to_ui * field_global.position
			var field_end := canvas_to_ui * field_global.end
			var safe := Rect2(field_start, field_end - field_start).abs().grow(-8.0)
			safe = safe.intersection(Rect2(Vector2.ZERO, ui.size).grow(-8.0))
			if safe.size.x < minf(200.0, ui.size.x * 0.65) or safe.size.y < 90.0:
				# При первом показе сцены размеры карты ещё могут быть нулевыми.
				_toast_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
				_toast_panel.size = Vector2(clampf(ui.size.x - 40, 190, 380), 86)
				_toast_panel.position = (ui.size - _toast_panel.size) * 0.5
				return
			var hud := screen.field_hud_panel.get_global_rect()
			var hud_top := canvas_to_ui * Vector2(hud.position.x, hud.position.y)
			safe.end.y = minf(safe.end.y, hud_top.y - 8.0)
			if is_instance_valid(screen.hint) and screen.hint.is_visible_in_tree():
				var hint_top := canvas_to_ui * screen.hint.get_global_rect().position
				safe.end.y = minf(safe.end.y, hint_top.y - 8.0)
			safe.size.y = maxf(0.0, safe.end.y - safe.position.y)
			var width := minf(380.0, safe.size.x)
			var text_width := maxf(1.0, width - 28.0)
			var text_font := ThemeFactory.font(650)
			var text_size := ThemeFactory.fs(17)
			var text_height := text_font.get_multiline_string_size(_toast.text,
				HORIZONTAL_ALIGNMENT_CENTER, text_width, text_size, -1,
				TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE).y
			var max_height := maxf(62.0, minf(162.0, safe.size.y))
			var min_height := minf(62.0, max_height)
			var height := clampf(maxf(min_height, text_height + 22.0), min_height, max_height)
			_toast_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
			_toast_panel.size = Vector2(width, height)
			var blockers: Array[Rect2] = []
			for bubble: Bubbles.Bubble in bubbles.alive():
				blockers.append(_canvas_rect_to_ui(bubble.rect.grow(6.0), canvas_to_ui))
			if village.jobs_layer != null and village.jobs_layer.visible and village.jobs_layer.m != null:
				for i in village.jobs_layer.m.jobs.size():
					var marker := village.jobs_layer.sign_rect_global(i)
					if marker.has_area():
						blockers.append(_canvas_rect_to_ui(marker.grow(6.0), canvas_to_ui))
			if village.crowd != null:
				for figure: VillagerFigure in village.crowd.figures.values():
					if not figure.is_visible_in_tree():
						continue
					blockers.append(_canvas_rect_to_ui(figure.body_rect_global().grow(4.0), canvas_to_ui))
					if figure.map_show_name:
						blockers.append(_canvas_rect_to_ui(figure.label_rect_global().grow(4.0), canvas_to_ui))
			var preferred := Vector2(safe.get_center().x - width * 0.5, safe.end.y - height)
			var best := Vector2(safe.position.x, safe.position.y)
			var best_cost := INF
			var y := safe.position.y
			while y <= safe.end.y - height:
				var x := safe.position.x
				while x <= safe.end.x - width:
					var candidate := Rect2(Vector2(x, y), Vector2(width, height))
					var cost := candidate.position.distance_to(preferred)
					for blocker: Rect2 in blockers:
						if candidate.intersects(blocker):
							cost += 100000.0 + candidate.intersection(blocker).get_area() * 20.0
					if cost < best_cost:
						best_cost = cost
						best = candidate.position
					x += 24.0
				y += 24.0
			_toast_panel.position = best
			return
	_toast_panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_toast_panel.offset_top = -260.0
	_toast_panel.offset_bottom = -200.0


func _canvas_rect_to_ui(rect: Rect2, canvas_to_ui: Transform2D) -> Rect2:
	var a := canvas_to_ui * rect.position
	var b := canvas_to_ui * rect.end
	return Rect2(a, b - a).abs()
