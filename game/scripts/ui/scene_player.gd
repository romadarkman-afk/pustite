class_name ScenePlayer
extends Control
## Движок сцен (TASK-012). Сцена — данные (Scenes): кадры с картинкой и медленным наездом, свет и погода,
## реплики с паузами, звуковая карта кадра, выбор в конце. Кадр нельзя пролистнуть раньше чем через секунду.
## Картинки нет — кадр идёт поверх посёлка с затемнением, сцена не ломается.
## «Назад» доводит сцену до выбора (или до конца), сворачивание ставит её на паузу.
## Пока сцена идёт, часы партии стоят.
##
## Использование: var choice: String = await ScenePlayer.play(screen, scene, m)

signal finished(choice: String)

const MIN_FRAME := 1.0          ## раньше этого тап кадр не листает
const LINE_BASE := 1.6          ## сколько держится реплика: основа + по длине
const LINE_PER_CHAR := 0.035

var scene: Dictionary = {}
var m: Match
var frame_i := -1
var line_i := -1
var choice_id := ""
var _t := 0.0                    ## время в кадре
var _line_t := 0.0               ## сколько осталось держать реплику
var _sound_i := 0
var _paused := false
var _menu_open := false
var _done := false
var _in_choice := false
var _view: Control
var _art: TextureRect
var _previous_art: TextureRect
var _art_motion: Tween
var _art_blend: Tween
var _portrait_box: CenterContainer
var _portrait_tween: Tween
var _portrait_subject: Variant
const PORTRAIT_PLATES := {
	"river": "res://assets/scenes/story_river_dawn.webp",
	"house": "res://assets/scenes/story_house_lamplight.webp",
	"threshold": "res://assets/scenes/story_threshold_night.webp"
}
const PORTRAIT_ART_DIR := "res://assets/scenes/story_"
const PORTRAIT_EDGE := """
shader_type canvas_item;
uniform float edge_start = 0.0;
uniform float edge_end = 1.0;
varying float local_y;
void vertex() {
	local_y = VERTEX.y;
}
void fragment() {
	COLOR.a *= 1.0 - smoothstep(edge_start, edge_end, local_y);
}
"""
static var _edge_shader: Shader
var _dim: ColorRect
var _fog: ColorRect
var _wx: WeatherOverlay             ## осадки и туман главы: те же атласы, что на поле
var _who: Label
var _text: Label
var _sub: PanelContainer
var _choices: VBoxContainer
var _skip_button: Button
var _hold_key: StringName
var _music_before: Dictionary
var _amb_before: Dictionary


const CANCELLED := "scene_cancelled"


static func play(parent: Control, sc: Dictionary, mm: Match = null) -> String:
	if not is_instance_valid(parent) or parent.is_queued_for_deletion():
		return CANCELLED
	# Screen.build() может вызвать сцену перед тем, как ScreenHost добавит экран.
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	if not is_instance_valid(parent) or not parent.is_inside_tree() or parent.is_queued_for_deletion():
		return CANCELLED
	if parent is Screen and (parent as Screen).is_locked():
		return CANCELLED
	var p := ScenePlayer.new()
	p.scene = sc
	p.m = mm
	parent.add_child(p)
	p._build()
	if p._done:
		return p.choice_id
	var c: String = await p.finished
	return c


func _build() -> void:
	name = "Scene_" + String(scene.get("id", ""))
	_hold_key = StringName("scene_%d" % get_instance_id())
	Game.hold(_hold_key)
	_music_before = Sfx.capture_music()
	_amb_before = Sfx.capture_ambience()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_view = Control.new()
	_view.name = "CinematicView"
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.clip_contents = true
	add_child(_view)
	_dim = ColorRect.new()
	_dim.color = Color(0.035, 0.025, 0.02, 0.8)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.add_child(_dim)
	_previous_art = TextureRect.new()
	_previous_art.name = "PreviousArt"
	_setup_art(_previous_art)
	_previous_art.hide()
	_view.add_child(_previous_art)
	_art = TextureRect.new()
	_art.name = "Art"
	_setup_art(_art)
	_view.add_child(_art)
	_portrait_box = CenterContainer.new()
	_portrait_box.name = "Portrait"
	_portrait_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_portrait_box.anchor_top = 0.055
	_portrait_box.anchor_bottom = 0.80
	_portrait_box.offset_bottom = 0
	_portrait_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_portrait_box)
	_fog = ColorRect.new()
	_fog.color = Color(0.7, 0.74, 0.8, 0.0)
	_fog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fog.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.add_child(_fog)
	_wx = WeatherOverlay.new()
	_wx.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_view.add_child(_wx)
	var vignette := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(0, 0, 0, 0))
	grad.set_color(1, Color(0, 0, 0, 0.85))
	grad.set_offset(0, 0.45)
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.45)
	gt.fill_to = Vector2(1.05, 1.05)
	vignette.texture = gt
	vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vignette.stretch_mode = TextureRect.STRETCH_SCALE
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.add_child(vignette)
	# субтитры: по одной реплике внизу, в зоне большого пальца
	_sub = W.panel(&"Sheet")
	_sub.name = "Subtitles"
	_sub.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_sub.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_sub)
	var box := W.vbox(8)
	_sub.add_child(box)
	_who = W.label("", &"Speaker")
	_who.name = "Who"
	box.add_child(_who)
	_text = W.label("", &"Tale")
	_text.name = "Line"
	if bool(scene.get("compact_subtitles", false)):
		_text.add_theme_font_size_override("font_size", ThemeFactory.fs(19))
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_text)
	_choices = W.vbox(10)
	_choices.name = "Choices"
	_choices.visible = false
	box.add_child(_choices)
	var hint := W.label(L.t("scene.tap"), &"Hint")
	hint.name = "TapHint"
	box.add_child(hint)
	if get_parent() is Screen:
		var menu := W.button(L.t("ui.menu"), &"Compact", ThemeFactory.COMPACT_TOUCH)
		menu.name = "SceneMenu"
		menu.position = Vector2(12, 12)
		menu.custom_minimum_size.x = ceilf(W.button_need(menu))
		menu.pressed.connect(request_menu)
		add_child(menu)
	if bool(scene.get("show_skip", false)):
		_skip_button = W.button(L.t("ui.skip"), &"Compact", ThemeFactory.COMPACT_TOUCH)
		_skip_button.name = "SkipScene"
		_skip_button.add_theme_font_size_override("font_size", ThemeFactory.fs(16))
		_skip_button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
		_skip_button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_skip_button.offset_right = -12.0
		_skip_button.offset_left = _skip_button.offset_right - ceilf(W.button_need(_skip_button))
		_skip_button.offset_top = 12.0
		_skip_button.offset_bottom = _skip_button.offset_top + ThemeFactory.COMPACT_TOUCH
		_skip_button.pressed.connect(skip)
		add_child(_skip_button)
	resized.connect(_position_subtitles)
	get_viewport().size_changed.connect(_position_subtitles)
	gui_input.connect(_on_input)
	_next_frame()


func _setup_art(rect: TextureRect) -> void:
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _position_subtitles() -> void:
	_sub.offset_bottom = -clampf(size.y * 0.035, 10.0, 33.0)
	_view.size = get_viewport_rect().size
	_view.global_position = Vector2.ZERO
	_art.pivot_offset = _view.size * Vector2(0.50, 0.40)
	_previous_art.pivot_offset = _art.pivot_offset
	if _portrait_box.get_child_count() > 0:
		var portrait := _portrait_box.get_child(0) as Control
		var height := minf(size.y * 0.61, size.x * 1.26)
		portrait.custom_minimum_size = Vector2(minf(size.x * 0.90, height * 1.06), height)
		_portrait_box.pivot_offset = _portrait_box.size * Vector2(0.5, 0.58)


func frames() -> Array:
	return scene.get("frames", [])


func current_frame() -> Dictionary:
	var fr := frames()
	return fr[frame_i] if frame_i >= 0 and frame_i < fr.size() else {}


func _next_frame() -> void:
	frame_i += 1
	if frame_i >= frames().size():
		_end_frames()
		return
	var f := current_frame()
	_t = 0.0
	_sound_i = 0
	line_i = -1
	var who: Variant = f.get("portrait", null)
	var light := String(f.get("light", "night"))
	var weather := String(f.get("weather", ""))
	var art_path := String(f.get("art", ""))
	var full_portrait := cinematic_portrait(who as Villager, light) if who is Villager else ""
	if art_path.is_empty():
		if not full_portrait.is_empty():
			art_path = full_portrait
		elif who != null:
			art_path = _portrait_background(light)
	var tex := load(art_path) as Texture2D if not art_path.is_empty() and ResourceLoader.exists(art_path) else null
	var zoom: Array = f.get("zoom", [1.012, 1.055])
	var dur := _frame_len(f)
	var integrated := tex != null and not full_portrait.is_empty() and art_path == full_portrait
	_show_art(tex, _light(light).lerp(Color.WHITE, 0.65 if integrated else 0.20), zoom, dur)
	_show_portrait(who if not integrated else null, light, dur)
	_fog.color.a = 0.06 if weather == "fog" else 0.0
	_position_subtitles()
	var scene_weather := Weather.EMPTY if light == "warm" else chapter_weather()
	_wx.apply(WeatherOverlay.state_for_frame(weather) if weather == "rain" else scene_weather, _night_of(light))
	if not Juice.instant and frame_i == 0:
		modulate.a = 0.0
		create_tween().tween_property(self, "modulate:a", 1.0, 0.35)
	_next_line()
	_run_sound()


func cinematic_portrait(resident: Villager, light: String) -> String:
	if resident == null or VillagerFigure.named_sprite(resident) == 0:
		return ""
	var id := String(scene.get("id", ""))
	var chapter := String(Game.chapter.get("id", ""))
	if resident.story_id == 0 and (id == "a1c1_river" or (id == "a1c1_morning_reply" and light == "dawn")):
		return PORTRAIT_ART_DIR + "marina_bank.webp"
	if resident.story_id == 2 and light == "warm":
		return PORTRAIT_ART_DIR + "lida_lamplight.webp"
	if resident.story_id == 9 and chapter == "a1c2" and light == "dawn":
		return PORTRAIT_ART_DIR + "nina_dawn.webp"
	return ""


func _portrait_background(light: String) -> String:
	if light == "warm":
		return PORTRAIT_PLATES.house
	if light == "night" or String(scene.get("id", "")).contains("knock"):
		return PORTRAIT_PLATES.threshold
	var chapter := String(Game.chapter.get("id", ""))
	if not chapter.is_empty() and not chapter.begins_with("a1"):
		return Scenes.art(chapter)
	return PORTRAIT_PLATES.river


func _show_art(tex: Texture2D, tint: Color, zoom: Array, dur: float) -> void:
	if _art_motion != null:
		_art_motion.kill()
	if _art_blend != null:
		_art_blend.kill()
	var same_art := tex != null and _art.texture == tex
	var animate := not Juice.instant and not Save.simplified_graphics
	var has_old := _art.texture != null and not Juice.instant and not same_art
	_previous_art.visible = has_old
	if has_old:
		_previous_art.texture = _art.texture
		_previous_art.scale = _art.scale
		_previous_art.modulate = Color(_art.modulate, 1.0)
	else:
		_previous_art.texture = null
	_art.texture = tex
	_art.visible = tex != null
	_dim.color = Color(0.038, 0.036, 0.034, 1.0 if tex != null or not bool(scene.get("show_world", false)) else 0.66)
	if not same_art or not animate:
		_art.scale = Vector2.ONE * maxf(1.0, float(zoom[0]))
		_art.modulate = Color(tint, 0.0 if has_old else 1.0)
	if has_old:
		_art_blend = create_tween()
		if tex == null:
			_art_blend.tween_property(_previous_art, "modulate:a", 0.0, 0.42)
		else:
			_art_blend.tween_property(_art, "modulate:a", 1.0, 0.42)
		_art_blend.tween_callback(func() -> void:
			_previous_art.hide()
			_previous_art.texture = null)
	if animate and tex != null:
		_art_motion = create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE)
		_art_motion.tween_property(_art, "scale", Vector2.ONE * maxf(1.0, float(zoom[1])), dur)
		if same_art:
			_art_motion.tween_property(_art, "modulate", Color(tint, 1.0), 0.42)


func _show_portrait(who: Variant, light: String, duration: float) -> void:
	if who == _portrait_subject and _portrait_box.get_child_count() > 0:
		var current := _portrait_box.get_child(0) as TextureRect
		current.modulate = _light(light).lerp(Color.WHITE, 0.36)
		return
	_portrait_subject = who
	if _portrait_tween != null:
		_portrait_tween.kill()
	for child: Node in _portrait_box.get_children():
		_portrait_box.remove_child(child)
		child.queue_free()
	var pic := _build_portrait(who, light)
	if pic == null:
		return
	_portrait_box.add_child(pic)
	_portrait_box.scale = Vector2.ONE
	_portrait_box.modulate.a = 1.0
	if not Juice.instant and not Save.simplified_graphics:
		_portrait_box.modulate.a = 0.0
		_portrait_tween = _portrait_box.create_tween().set_parallel(true)
		_portrait_tween.tween_property(_portrait_box, "modulate:a", 1.0, 0.36)
		_portrait_tween.tween_property(_portrait_box, "scale", Vector2.ONE * 1.024, maxf(2.0, duration))


func _build_portrait(who: Variant, light: String) -> TextureRect:
	var pic: TextureRect = null
	var tint := _light(light).lerp(Color.WHITE, 0.36)
	if who is Villager:
		pic = W.portrait(who as Villager, Vector2(180, 300), tint)
		if pic.texture != null:
			var full := pic.texture.get_size()
			var closeup := AtlasTexture.new()
			closeup.atlas = pic.texture
			closeup.region = Rect2(full * Vector2(0.14, 0.01), full * Vector2(0.72, 0.57))
			closeup.filter_clip = true
			pic.texture = closeup
			_soft_portrait_edge(pic, closeup.region.size)
			var living := pic as LivingPortrait
			living.state = ""
			living.lying = false
			if living.blink_texture != null:
				var blink := AtlasTexture.new()
				blink.atlas = living.blink_texture
				blink.region = closeup.region
				blink.filter_clip = true
				living.blink_texture = blink
	elif who is String and ResourceLoader.exists(String(who)):
		pic = TextureRect.new()
		pic.texture = load(String(who)) as Texture2D
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.modulate = tint
		if pic.texture != null:
			_soft_portrait_edge(pic, pic.texture.get_size())
	return pic


func _soft_portrait_edge(pic: TextureRect, source: Vector2) -> void:
	if _edge_shader == null:
		_edge_shader = Shader.new()
		_edge_shader.code = PORTRAIT_EDGE
	var shade := ShaderMaterial.new()
	shade.shader = _edge_shader
	pic.material = shade
	var resize_mask := func() -> void:
		var height := minf(pic.size.y, pic.size.x * source.y / maxf(source.x, 1.0))
		if height > 0.0:
			var bottom := (pic.size.y + height) * 0.5
			shade.set_shader_parameter("edge_start", bottom - height * 0.17)
			shade.set_shader_parameter("edge_end", bottom)
	pic.resized.connect(resize_mask)
	resize_mask.call_deferred()


func _light(kind: String) -> Color:
	match kind:
		"dusk": return Color(0.95, 0.82, 0.78)
		"dawn": return Color(0.9, 0.9, 1.0)
		"day": return Color.WHITE
		"warm": return Color(1.0, 0.86, 0.66)
	return Color(0.62, 0.68, 0.88)        # ночь


func _frame_len(f: Dictionary) -> float:
	var n := 0.0
	for l: Dictionary in f.get("lines", []):
		n += _line_len(l)
	return maxf(MIN_FRAME + 0.5, n)


func _line_len(l: Dictionary) -> float:
	if l.has("hold"):
		return float(l.hold)
	return LINE_BASE + LINE_PER_CHAR * String(l.get("text", "")).length() + float(l.get("pause", 0.0))


func _next_line() -> void:
	var lines: Array = current_frame().get("lines", [])
	line_i += 1
	if line_i >= lines.size():
		_next_frame()
		return
	var l: Dictionary = lines[line_i]
	_who.text = String(l.get("who", ""))
	_who.visible = not _who.text.is_empty()
	_text.text = String(l.get("text", ""))
	_line_t = _line_len(l) if not Juice.instant else 0.05
	if not Juice.instant:
		_text.modulate.a = 0.0
		create_tween().tween_property(_text, "modulate:a", 1.0, 0.3)


func _end_frames() -> void:
	frame_i = frames().size()
	var ch: Dictionary = scene.get("choice", {})
	var opts: Array = ch.get("options", [])
	if opts.is_empty():
		_finish("")
		return
	_in_choice = true
	if is_instance_valid(_skip_button):
		_skip_button.hide()
	_who.visible = false
	_text.text = String(ch.get("prompt", ""))
	for c: Node in _choices.get_children():
		c.queue_free()
	var container: Container = _choices
	if opts.size() > 5:
		var scroller := ScrollContainer.new()
		scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroller.custom_minimum_size.y = minf(get_viewport_rect().size.y * 0.44, 320.0)
		_choices.add_child(scroller)
		container = W.vbox(6)
		container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroller.add_child(container)
	for o: Dictionary in opts:
		var b := W.button(String(o.text), &"Row")
		if bool(scene.get("compact_subtitles", false)):
			b.add_theme_font_size_override("font_size", ThemeFactory.fs(17))
		b.name = "Choice_" + String(o.id)
		var oid := String(o.id)
		b.pressed.connect(func() -> void: choose(oid))
		container.add_child(b)
	_choices.visible = true
	_sub.mouse_filter = Control.MOUSE_FILTER_STOP
	(find_child("TapHint", true, false) as Control).visible = false


## Выбор игрока: пишется в журнал партии (TASK-012) и возвращается тому, кто показал сцену.
func choose(id: String) -> void:
	if _done or not _in_choice:
		return
	choice_id = id
	if m != null:
		m.world.add(WorldLog.Kind.CHOICE, m.day, 0, int(scene.get("target", -1)), -1, [0], false, {"scene": String(scene.get("id", "")), "choice": id})
	_finish(id)


func _finish(c: String) -> void:
	if _done:
		return
	_done = true
	Game.release(_hold_key)
	if bool(scene.get("restore_sound", true)):
		Sfx.restore_ambience(_amb_before)
		Sfx.restore_music(_music_before, 0.8)
	finished.emit(c)
	if Juice.instant:
		queue_free()
	else:
		var tw := create_tween()
		tw.tween_property(self, "modulate:a", 0.0, 0.35)
		tw.tween_callback(queue_free)


## Сохраняем текущую реплику и незавершённый выбор при отмене выхода.
func request_menu() -> void:
	if _done or not get_parent() is Screen:
		return
	if _menu_open:
		var sheet := get_node_or_null("ActionSheet") as ActionSheet
		if sheet != null:
			sheet.close(-1)
		return
	_menu_open = true
	var screen := get_parent() as Screen
	await Nav.confirm_menu(screen, self)
	if is_instance_valid(screen) and screen == Nav.host.current:
		_menu_open = false


func skip() -> void:
	if _done or _in_choice or not is_instance_valid(_sub):
		return
	_end_frames()


## Тап: следующая реплика. Первую секунду кадра тапы не считаются: кадр должен успеть появиться.
func tap() -> bool:
	if _done or _in_choice or _paused or _menu_open or not is_instance_valid(_sub):
		return false
	if _t < MIN_FRAME and not Juice.instant:
		return false
	_next_line()
	return true


func _on_input(e: InputEvent) -> void:
	var click: bool = e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT
	var touch: bool = e is InputEventScreenTouch and e.pressed and not bool(ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true))
	if click or touch:
		tap()
		accept_event()


func _process(delta: float) -> void:
	if is_instance_valid(_view) and _view.global_position != Vector2.ZERO:
		_view.global_position = Vector2.ZERO
	if _done or _in_choice or _paused or _menu_open or frame_i < 0 or frame_i >= frames().size():
		return
	_t += delta
	_run_sound()
	_line_t -= delta
	if _line_t <= 0.0:
		_next_line()


## Звуковая карта кадра (описание событий в Scenes): start и stop на слоях amb и music, play, silence, keep.
func _run_sound() -> void:
	var events: Array = current_frame().get("sound", [])
	while _sound_i < events.size() and _t >= float((events[_sound_i] as Dictionary).get("at", 0.0)):
		var ev: Dictionary = events[_sound_i]
		_sound_i += 1
		run_sound_event(ev)


## Одно событие звуковой карты. Открыта для самотеста.
func run_sound_event(ev: Dictionary) -> void:
	var id := StringName(ev.get("id", ""))
	var op := String(ev.get("do", "play"))
	var layer := String(ev.get("layer", "amb" if op == "amb" else ("music" if op == "music" else "")))
	var fade := float(ev.get("fade", 1.2))
	match op:
		"play":
			if Sfx.has_sound(id):
				Sfx.play(id, float(ev.get("pitch", 1.0)), float(ev.get("vol", -4.0)))
		"start", "amb", "music":
			if layer == "music":
				Sfx.set_music(id, fade)
			else:
				Sfx.set_ambience(id, fade, float(ev.get("vol", -4.0)))
		"stop":
			if layer == "music":
				Sfx.set_music(&"", fade)
			else:
				Sfx.set_ambience(&"", fade)
		"silence":
			var f := float(ev.get("fade", 0.8))
			Sfx.set_ambience(&"", f)
			Sfx.set_music(&"", f)
		"keep":
			pass


## Погода главы для сцены. Без партии или при выключенной погоде осадков нет.
func chapter_weather() -> Dictionary:
	if m == null:
		return Weather.EMPTY.duplicate()
	return Weather.for_match(m, m.phase)


static func _night_of(light: String) -> float:
	match light:
		"day": return 0.0
		"warm": return 0.2
		"dusk", "dawn": return 0.5
	return 1.0


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			_paused = true
		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN:
			_paused = false


func _exit_tree() -> void:
	if not _done:
		_done = true
		Game.release(_hold_key)
		finished.emit(CANCELLED)
