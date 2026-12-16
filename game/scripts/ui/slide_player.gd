class_name SlidePlayer
extends Control
## Плеер комиксов (TASK-101–104). Колода (Slides) — это кадры в стиле моушн-комикса: фото-кадр с цветом акта и зерном,
## медленное движение камеры, подпись на тёмной плашке, которая печатается, и звуковая карта кадра.
## Кадр без файла рисуется заглушкой (SlideStand). Тап дописывает подпись, второй тап листает дальше.
## «Назад» и кнопка «Пропустить» закрывают колоду, сворачивание ставит её на паузу.
## Пока колода идёт, часы партии стоят.
##
## Использование: var shown: bool = await SlidePlayer.play(screen, "a1c1_intro")

signal finished(completed: bool)

const MIN_PANEL := 0.9           ## раньше этого тап кадр не листает
const TYPE_CPS := 34.0           ## знаков подписи в секунду
const HOLD_BASE := 1.9           ## сколько кадр держится после того, как подпись допечаталась
const HOLD_PER_CHAR := 0.05
const VO_TAIL := 0.9             ## пауза после голоса, пока кадр держится
const VO_LEAD := 0.35            ## подпись дописывается чуть раньше, чем смолкнет голос
const SILENT_PANEL := 3.2        ## кадр без подписи
const CARD_SEC := 2.4            ## титульная плашка
const FADE := 0.46
const SHAKE_PX := 10.0
const BREATH := 0.004           ## дыхание кадра: масштаб колеблется на эту долю
## Кадр заполняет экран с сохранением пропорций. Подпись расположена поверх нижней части.
const ART_TOP := 72.0            ## картинка начинается под полоской кадров и кнопкой «Пропустить»
const ART_GAP := 14.0            ## зазор между картинкой и подписью
const PLATE_BOTTOM := 10.0       ## отступ подписи от нижней кромки
const ART_CAM_GAIN := 0.5        ## над целой картинкой камера идёт вдвое мягче: срезать по краям нечего
const BACKDROP_W := 24           ## ширина размытой подложки в пикселях

## Цвет акта: холодные тени, тёплые света, сила разделения тонов, контраст. Ключ 0 — колоды без акта.
const GRADES := {
	0: {"cold": Color(0.12, 0.17, 0.29), "warm": Color(1.0, 0.74, 0.46), "tone": 0.30, "contrast": 1.16},
	1: {"cold": Color(0.10, 0.18, 0.32), "warm": Color(1.0, 0.76, 0.40), "tone": 0.30, "contrast": 1.14},
	2: {"cold": Color(0.14, 0.17, 0.20), "warm": Color(0.95, 0.58, 0.30), "tone": 0.36, "contrast": 1.18},
	3: {"cold": Color(0.08, 0.15, 0.34), "warm": Color(1.0, 0.62, 0.28), "tone": 0.40, "contrast": 1.20},
	4: {"cold": Color(0.12, 0.20, 0.18), "warm": Color(1.0, 0.82, 0.40), "tone": 0.34, "contrast": 1.16},
}
const GRADE_SHADER := preload("res://shaders/slide_grade.gdshader")
## Деталь по виду колоды: победа теплее и мягче, поворот холоднее и резче.
const KIND_TONE := {"ch_win": 0.06, "act_outro": 0.0, "ch_twist": -0.04, "finale": 0.0}

## Самотесты идут без комиксов: колоды листаются сами и держат часы партии. Тест, которому комиксы нужны, включает флаг.
static var instant_play := false

var deck_id := ""
var deck: Dictionary = {}
var panel_i := -1
var completed := false
var _t := 0.0                    ## время в кадре
var _dur := 3.0                  ## сколько длится кадр: допечатать, подержать
var _typed := 0.0
var _cps := TYPE_CPS             ## скорость печати: с озвучкой подпись идёт в такт голосу
var _vo_len := -1.0              ## длина озвучки кадра, -1: озвучки нет
var _text_len := 0
var _hold := 0.0
var _sound_i := 0
var _paused := false
var _menu_open := false
var _done := false
var _in_card := false
var _card_t := 0.0
var _hold_key: StringName
var _music_before: Dictionary
var _amb_before: Dictionary
var _view: Control
var _stage: Control               ## то, что двигает камера: целая заглушка или картинка внутри окна
var _stage_root: Control          ## то, что плавно появляется и исчезает: заглушка или кадр с подложкой
var _win := Rect2()               ## окно, в котором видна сцена (для заглушки весь экран, для картинки её прямоугольник)
var _art_on := false              ## у кадра есть настоящая картинка
var _vignette: TextureRect
var _stand_grade := {}            ## цвет акта для заглушек; у настоящих картинок цвета не трогаем
static var _backdrops: Dictionary = {}
var _grade: ShaderMaterial
var _plate: PanelContainer
var _who: Label
var _line: Label
var _pips: Pips
var _card: Control
var _card_label: Label
var _skip: Button
var _draft: Label
var _view_size := Vector2(720, 1280)
var _cam_s0 := 1.04
var _cam_s1 := 1.04
var _cam_f0 := Vector2(0.5, 0.5)
var _cam_f1 := Vector2(0.5, 0.5)
var _cam_shake := false
var _flash_tw: Tween
var _hidden_tags: Array[Node2D] = []


## Показать колоду. Возвращает true, если колода была показана (дочитана или пропущена), false — если показывать нечего:
## такой колоды нет, комиксы выключены или игрок уже видел её и просил не повторять. force=true показывает всегда (Книга посёлка).
static func play(parent: Control, id: String, force: bool = false) -> bool:
	if not Slides.has_deck(id) or Slides.panels(id).is_empty():
		return false
	if not force and (not Save.comics_on or (Save.comics_skip_seen and Slides.seen(id)) or (Juice.instant and not instant_play)):
		return false
	var tree := Engine.get_main_loop() as SceneTree
	await tree.process_frame
	if not is_instance_valid(parent) or not parent.is_inside_tree() or parent.is_queued_for_deletion():
		return false
	if parent is Screen and (parent as Screen).is_locked():
		return false
	var p := SlidePlayer.new()
	p.deck_id = id
	p.deck = Slides.deck(id)
	parent.add_child(p)
	p._build()
	await p.finished
	return true


# ----------------------------------------------------------------- построение

func _build() -> void:
	_hide_village_tags()
	name = "Slides_" + deck_id
	z_index = 100
	z_as_relative = false
	_hold_key = StringName("slides_%d" % get_instance_id())
	Game.hold(_hold_key)
	_music_before = Sfx.capture_music()
	_amb_before = Sfx.capture_ambience()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_view = Control.new()
	_view.name = "View"
	_view.clip_contents = true
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_view)
	var black := ColorRect.new()
	black.color = Color.BLACK
	black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.add_child(black)
	_vignette = _make_vignette()
	_view.add_child(_vignette)
	_fit_view()
	get_viewport().size_changed.connect(_on_resized)
	_setup_grade()
	# подпись: тёмная плашка внизу, в зоне большого пальца
	_plate = PanelContainer.new()
	_plate.name = "Plate"
	_plate.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_plate.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_plate.offset_left = 8.0
	_plate.offset_right = -8.0
	_plate.offset_bottom = -10.0
	_plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := PhotoArt.style(&"leather", Color(0.97, 0.92, 0.85, 0.94), 14.0)
	_plate.add_theme_stylebox_override("panel", sb)
	add_child(_plate)
	var box := W.vbox(4)
	_plate.add_child(box)
	_who = W.label("", &"Speaker")
	_who.name = "Who"
	box.add_child(_who)
	_line = W.label("", &"Tale")
	_line.name = "Line"
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_line.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING     # плашка не прыгает, пока печатается
	_line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(_line)
	# полоски кадров сверху и кнопка «Пропустить»
	_pips = Pips.new()
	_pips.name = "Pips"
	_pips.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_pips.offset_left = 12.0
	_pips.offset_right = -12.0
	_pips.offset_top = 8.0
	_pips.offset_bottom = 12.0
	_pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pips.count = Slides.panels(deck_id).size()
	add_child(_pips)
	# верхний ряд: «черновик» слева (пока кадр на заглушке), «Пропустить» справа; размеры по тексту
	var top := HBoxContainer.new()
	top.name = "Top"
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 10.0
	top.offset_right = -10.0
	top.offset_top = 20.0
	top.alignment = BoxContainer.ALIGNMENT_END
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(top)
	if get_parent() is Screen:
		var menu := W.button(L.t("ui.menu"), &"Quick")
		menu.name = "SlideMenu"
		menu.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		menu.pressed.connect(request_menu)
		top.add_child(menu)
		var gap := Control.new()
		gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_child(gap)
	_draft = W.label(L.t("slides.draft"), &"Small")
	_draft.name = "Draft"
	_draft.autowrap_mode = TextServer.AUTOWRAP_OFF
	_draft.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_draft.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_draft.modulate = Color(1.0, 0.8, 0.4, 0.75)
	_draft.visible = false
	_draft.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(_draft)
	_skip = W.button(L.t("ui.skip"), &"Quick")
	_skip.name = "Skip"
	_skip.focus_mode = Control.FOCUS_NONE
	_skip.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING      # с обрезкой многоточием кнопка схлопывается в полоску
	_skip.size_flags_horizontal = Control.SIZE_SHRINK_END
	_skip.modulate.a = 0.85
	_skip.pressed.connect(skip)
	top.add_child(_skip)
	_build_card()
	gui_input.connect(_on_input)
	_begin()


func _make_vignette() -> TextureRect:
	var vignette := TextureRect.new()
	var grad := Gradient.new()
	grad.set_color(0, Color(0, 0, 0, 0))
	grad.set_color(1, Color(0, 0, 0, 0.8))
	grad.set_offset(0, 0.5)
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.45)
	gt.fill_to = Vector2(1.05, 1.05)
	vignette.texture = gt
	vignette.name = "Vignette"
	vignette.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vignette.stretch_mode = TextureRect.STRETCH_SCALE
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return vignette


func _build_card() -> void:
	_card = ColorRect.new()
	(_card as ColorRect).color = Color.BLACK
	_card.name = "Card"
	_card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.visible = false
	add_child(_card)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(center)
	_card_label = W.label("", &"Title")
	_card_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_label.custom_minimum_size = Vector2(maxf(240.0, size.x - 80.0), 0.0)
	_card_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(_card_label)


## Видимая область занимает весь экран, даже если сам плеер стоит внутри полей безопасной зоны.
func _fit_view() -> void:
	_view_size = get_viewport_rect().size
	_view.size = _view_size
	_view.global_position = Vector2.ZERO


func _on_resized() -> void:
	if _done or _view == null:
		return
	_fit_view()
	if panel_i >= 0 and panel_i < _panels().size():
		_show_stage(panel_i, false)


func _setup_grade() -> void:
	if Save.simplified_graphics:
		_grade = null
		return
	_grade = ShaderMaterial.new()
	_grade.shader = GRADE_SHADER
	var g: Dictionary = GRADES.get(Slides.act_of(deck_id), GRADES[0])
	_grade.set_shader_parameter("cold", g.cold)
	_grade.set_shader_parameter("warm", g.warm)
	_stand_grade = {"tone": clampf(float(g.tone) + float(KIND_TONE.get(String(deck.get("kind", "")), 0.0)), 0.0, 1.0),
		"contrast": float(g.contrast), "grain": 0.06, "halftone": 0.22}
	_apply_grade(false)
	_grade.set_shader_parameter("memory", 0.0)
	_grade.set_shader_parameter("flash", 0.0)


## Цвет кадра. Заглушки получают цвет акта, зерно и полутон. Настоящие картинки остаются как сгенерированы:
## без тонирования, контраста, зерна и полутона. Воспоминание (сепия) и вспышка работают на обоих.
func _apply_grade(art: bool) -> void:
	if _grade == null:
		return
	_grade.set_shader_parameter("tone", 0.0 if art else float(_stand_grade.get("tone", 0.3)))
	_grade.set_shader_parameter("contrast", 1.0 if art else float(_stand_grade.get("contrast", 1.14)))
	_grade.set_shader_parameter("grain", 0.0 if art else float(_stand_grade.get("grain", 0.06)))
	_grade.set_shader_parameter("halftone", 0.0 if art else float(_stand_grade.get("halftone", 0.22)))


# ----------------------------------------------------------------- ход колоды

func _panels() -> Array:
	return Slides.panels(deck_id)


func panel() -> Dictionary:
	var ps := _panels()
	return ps[panel_i] if panel_i >= 0 and panel_i < ps.size() else {}


func _begin() -> void:
	var card_text := Slides.card(deck_id)
	if not card_text.is_empty() and not Juice.instant:
		_in_card = true
		_card_t = 0.0
		_card_label.text = card_text
		_card.visible = true
		_card.modulate.a = 1.0
		_card_label.modulate.a = 0.0
		create_tween().tween_property(_card_label, "modulate:a", 1.0, 0.6)
		var song0 := Slides.song_for(deck_id, 0)
		if song0 != &"":
			Sfx.set_music(song0, 2.4)
		# звук первого кадра начинается под плашкой
		for ev: Variant in (_panels()[0] as Dictionary).get("sound", []):
			if ev is Dictionary and String((ev as Dictionary).get("do", "")) == "start" and float((ev as Dictionary).get("at", 0.0)) <= 0.01:
				run_sound_event(ev as Dictionary)
		return
	_next_panel()


func _end_card() -> void:
	_in_card = false
	if Juice.instant:
		_card.visible = false
	else:
		var tw := create_tween()
		tw.tween_property(_card, "modulate:a", 0.0, 0.5)
		tw.tween_callback(func() -> void: _card.visible = false)
	_next_panel()


func _next_panel() -> void:
	panel_i += 1
	if panel_i >= _panels().size():
		_finish(true)
		return
	var p := panel()
	_t = 0.0
	_sound_i = 0
	_typed = 0.0
	_pips.at = panel_i
	_pips.queue_redraw()
	Sfx.stop_voice_line()
	_cps = TYPE_CPS
	_vo_len = -1.0
	var lines: Array = p.get("lines", [])
	var parts := PackedStringArray()
	var who_id := ""
	for l: Variant in lines:
		if l is Dictionary:
			var tx := Slides.text(String((l as Dictionary).get("key", "")))
			if not tx.is_empty():
				parts.append(tx)
				if who_id.is_empty():
					who_id = String((l as Dictionary).get("who", ""))
	_line.text = "\n".join(parts)
	_text_len = _line.text.length()
	_who.text = Slides.who_name(who_id)
	_who.visible = not _who.text.is_empty()
	_plate.visible = _text_len > 0
	if Juice.instant:
		_line.visible_characters = -1
		_typed = float(_text_len)
		_hold = 0.05
		_dur = 0.1
	else:
		_line.visible_characters = 0
		_hold = HOLD_BASE + HOLD_PER_CHAR * float(_text_len) if _text_len > 0 else SILENT_PANEL
		_dur = maxf(2.4, float(_text_len) / TYPE_CPS + _hold + 0.2)
		if _text_len > 0:
			_start_voice(p)
	_art_on = not Slides.art_path(p).is_empty()
	_set_cam(String(p.get("cam", "hold")))
	_show_stage(panel_i, true)
	var song := Slides.song_for(deck_id, panel_i)
	if song != &"" and Slides.DECK_SONGS[deck_id][1] == panel_i:
		Sfx.set_music(song, 2.4)
	_run_sound()


## Скорость печати под голос: подпись заканчивается за VO_LEAD до конца озвучки, не медленнее 14 и не быстрее 90 знаков в секунду.
static func voice_cps(text_len: int, vo_len: float) -> float:
	return clampf(float(text_len) / maxf(0.8, vo_len - VO_LEAD), 14.0, 90.0)


## Озвучка кадра, если файл есть: подпись печатается в такт голосу, кадр ждёт, пока голос договорит.
func _start_voice(p: Dictionary) -> void:
	var path := Slides.panel_voice(p)
	if path.is_empty():
		return
	_vo_len = Sfx.play_voice_line(path)
	if _vo_len <= 0.0:
		_vo_len = -1.0
		return
	_cps = voice_cps(_text_len, _vo_len)
	_hold = VO_TAIL
	_dur = _vo_len + VO_TAIL + 0.2


## Раскладка настоящего кадра: картинка целиком (без обрезки и растяжения) и подпись прямо под ней. Группа стоит по центру
## свободного места: у высокого кадра она занимает всё, у широкого остаётся размытое продолжение картинки сверху и снизу.
## plate_h — высота подложки подписи (0, если подписи нет), bottom — сколько оставить снизу. Возвращает окно картинки и верх подписи.
static func art_layout(_tex_size: Vector2, view: Vector2, plate_h: float, bottom: float) -> Dictionary:
	return {"win": Rect2(Vector2.ZERO, view), "plate_top": maxf(ART_TOP, view.y - bottom - plate_h)}


## Высота подложки под текущую подпись по шрифту (с запасом на перенос). Нет текста: 0.
func plate_height() -> float:
	if _line == null or _line.text.is_empty():
		return 0.0
	var font := _line.get_theme_font("font")
	var fs := _line.get_theme_font_size("font_size")
	if font == null:
		return _view_size.y * 0.16
	# плеер может стоять в полях безопасной зоны: подпись шире него не станет
	var pw := size.x if size.x > 100.0 else _view_size.x
	var inner := pw - 16.0 - 18.0 - 14.0 - 8.0
	var one := font.get_height(fs)
	var wrapped := font.get_multiline_string_size(_line.text, HORIZONTAL_ALIGNMENT_LEFT, inner, fs)
	var lines := maxf(1.0, ceilf(wrapped.y / maxf(one, 1.0)))
	var h := lines * (one + float(_line.get_theme_constant("line_spacing"))) + 28.0
	if _who.visible:
		h += one + 4.0
	return h


## Сколько места оставить под подписью до нижней кромки экрана: отступ плюс поля безопасной зоны, в которых стоит плеер.
func bottom_gap() -> float:
	var inset := maxf(0.0, _view_size.y - get_global_rect().end.y) if is_inside_tree() else 0.0
	return inset + PLATE_BOTTOM


## Подпись внизу экрана (заглушки) или прямо под картинкой (top >= 0). Высоту подложка берёт по тексту.
func _place_plate(top: float) -> void:
	if top < 0.0:
		_plate.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		_plate.grow_vertical = Control.GROW_DIRECTION_BEGIN
		_plate.offset_left = 8.0
		_plate.offset_right = -8.0
		_plate.offset_bottom = -PLATE_BOTTOM
		return
	var y := top - (get_global_rect().position.y if is_inside_tree() else 0.0)
	_plate.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	_plate.grow_vertical = Control.GROW_DIRECTION_END
	_plate.offset_left = 8.0
	_plate.offset_right = -8.0
	_plate.offset_top = y
	_plate.offset_bottom = y


## Размытая подложка: та же картинка, сжатая до BACKDROP_W пикселей (делением пополам, без пропуска пикселей) и растянутая на экран.
static func backdrop_texture(path: String, tex: Texture2D) -> Texture2D:
	if _backdrops.has(path):
		return _backdrops[path]
	var img := tex.get_image() if tex != null else null
	if img == null or img.is_empty():
		return null
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGB8)
	while img.get_width() > BACKDROP_W * 2:
		img.resize(maxi(BACKDROP_W, int(img.get_width() * 0.5)), maxi(2, int(img.get_height() * 0.5)), Image.INTERPOLATE_BILINEAR)
	var t := ImageTexture.create_from_image(img)
	_backdrops[path] = t
	return t


## Заглушка или настоящая картинка кадра. fresh=true: плавно появляется поверх прежнего кадра.
func _show_stage(i: int, fresh: bool) -> void:
	var p := _panels()[i] as Dictionary
	var old := _stage_root
	var mat: Material = _grade
	var flash_to := int(deck.get("flash_to", 0))
	if _grade != null:
		_grade.set_shader_parameter("memory", 1.0 if i < flash_to else 0.0)
	var path := Slides.art_path(p)
	var root: Control
	_draft.visible = path.is_empty() and OS.is_debug_build()
	_art_on = not path.is_empty()
	_apply_grade(_art_on)
	_vignette.visible = not _art_on
	if path.is_empty():
		root = SlideStand.build(deck_id, i, p, _view_size, mat)
		_stage = root
		_win = Rect2(Vector2.ZERO, _view_size)
		_place_plate(-1.0)
	else:
		var tex := load(path) as Texture2D
		var ts := tex.get_size() if tex != null else _view_size
		var lay := art_layout(ts, _view_size, plate_height(), bottom_gap())
		_win = lay["win"]
		_place_plate(float(lay["plate_top"]) if _plate.visible else -1.0)
		root = Control.new()
		root.name = "Art"
		root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		root.size = _view_size
		var back_tex := backdrop_texture(path, tex)
		if back_tex != null:
			var back := TextureRect.new()
			back.name = "Backdrop"
			back.texture = back_tex
			back.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			back.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
			back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			back.mouse_filter = Control.MOUSE_FILTER_IGNORE
			back.modulate = Color(0.52, 0.52, 0.56)
			if mat != null:
				back.material = mat
			root.add_child(back)
		var window := Control.new()
		window.name = "Window"
		window.clip_contents = true
		window.mouse_filter = Control.MOUSE_FILTER_IGNORE
		window.position = _win.position
		window.size = _win.size
		root.add_child(window)
		var rect := TextureRect.new()
		rect.name = "Picture"
		rect.texture = tex
		rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		rect.size = _win.size
		rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if mat != null:
			rect.material = mat
		window.add_child(rect)
		_stage = rect
	_stage.pivot_offset = Vector2.ZERO
	_view.add_child(root)
	_view.move_child(root, _view.get_child_count() - 2)        # под виньетку
	_stage_root = root
	_apply_cam(clampf(_t / _dur, 0.0, 1.0))
	if old != null and is_instance_valid(old):
		if fresh and not Juice.instant:
			root.modulate.a = 0.0
			var tw := create_tween().set_parallel(true)
			tw.tween_property(root, "modulate:a", 1.0, FADE)
			tw.tween_property(old, "modulate:a", 0.0, FADE)
			tw.chain().tween_callback(old.queue_free)
		else:
			old.queue_free()
	elif fresh and not Juice.instant:
		root.modulate.a = 0.0
		create_tween().tween_property(root, "modulate:a", 1.0, FADE)
	if fresh and _cam_shake and _grade != null and not Juice.instant:
		if _flash_tw != null:
			_flash_tw.kill()
		_grade.set_shader_parameter("flash", 0.5)
		_flash_tw = create_tween()
		_flash_tw.tween_method(func(v: float) -> void: _grade.set_shader_parameter("flash", v), 0.5, 0.0, 0.4)


# ----------------------------------------------------------------- камера

## Движение камеры по имени из данных: масштаб от и до, точка обзора от и до (0..1 по краям картинки).
## Масштаб никогда не меньше 1.03, поэтому по краям не видно пустоты ни при дыхании, ни при тряске.
func _set_cam(cam: String) -> void:
	_cam_shake = false
	_set_cam_raw(cam)
	if _art_on:
		# картинка видна целиком: масштаб растёт вдвое слабее, чтобы не резать края и не растягивать пиксели
		_cam_s0 = 1.0 + (_cam_s0 - 1.0) * ART_CAM_GAIN
		_cam_s1 = 1.0 + (_cam_s1 - 1.0) * ART_CAM_GAIN


func _set_cam_raw(cam: String) -> void:
	match cam:
		"zoom_in":
			_cam_s0 = 1.04
			_cam_s1 = 1.16
			_cam_f0 = Vector2(0.5, 0.5)
			_cam_f1 = Vector2(0.5, 0.40)
		"zoom_out":
			_cam_s0 = 1.16
			_cam_s1 = 1.04
			_cam_f0 = Vector2(0.5, 0.40)
			_cam_f1 = Vector2(0.5, 0.5)
		"pan_r":
			_cam_s0 = 1.06
			_cam_s1 = 1.06
			_cam_f0 = Vector2(0.0, 0.5)
			_cam_f1 = Vector2(1.0, 0.5)
		"pan_l":
			_cam_s0 = 1.06
			_cam_s1 = 1.06
			_cam_f0 = Vector2(1.0, 0.5)
			_cam_f1 = Vector2(0.0, 0.5)
		"pan_u":
			_cam_s0 = 1.08
			_cam_s1 = 1.08
			_cam_f0 = Vector2(0.5, 1.0)
			_cam_f1 = Vector2(0.5, 0.0)
		"pan_d":
			_cam_s0 = 1.08
			_cam_s1 = 1.08
			_cam_f0 = Vector2(0.5, 0.0)
			_cam_f1 = Vector2(0.5, 1.0)
		"shake":
			_cam_s0 = 1.1
			_cam_s1 = 1.06
			_cam_f0 = Vector2(0.5, 0.5)
			_cam_f1 = Vector2(0.5, 0.5)
			_cam_shake = true
		_:
			_cam_s0 = 1.04
			_cam_s1 = 1.04
			_cam_f0 = Vector2(0.5, 0.5)
			_cam_f1 = Vector2(0.5, 0.5)


## Прямоугольник сцены в экране при прогрессе кадра p (0..1), без дыхания и тряски. Для самотеста: должен накрывать экран.
func stage_rect_at(p: float) -> Rect2:
	if _stage == null:
		return Rect2()
	var e := p * p * (3.0 - 2.0 * p)
	var s := lerpf(_cam_s0, _cam_s1, e)
	var f := _cam_f0.lerp(_cam_f1, e)
	var sz := _stage.size * s
	return Rect2(-(sz - _win.size) * f, sz)


func _apply_cam(p: float) -> void:
	if _stage == null:
		return
	var e := p * p * (3.0 - 2.0 * p)
	var s := lerpf(_cam_s0, _cam_s1, e)
	if not Juice.instant:
		s *= 1.0 + BREATH * sin(_t * 1.4)
	var f := _cam_f0.lerp(_cam_f1, e)
	var sz := _stage.size * s
	var pos := -(sz - _win.size) * f
	if _cam_shake and not Juice.instant:
		var k := (1.0 - e) * (1.0 - e)
		pos += Vector2(sin(_t * 16.0), cos(_t * 13.0)) * SHAKE_PX * k * 0.36
	_stage.scale = Vector2(s, s)
	_stage.position = pos


# ----------------------------------------------------------------- ввод и время

## Тап: подпись допечатывается сразу; если уже допечатана, кадр листается.
func tap() -> bool:
	if _done or _paused or _menu_open:
		return false
	if _in_card:
		if _card_t >= 0.6 or Juice.instant:
			_end_card()
			return true
		return false
	if _typed < float(_text_len):
		finish_typing()
		return true
	if _t < MIN_PANEL and not Juice.instant:
		return false
	_next_panel()
	return true


## Допечатать подпись кадра сразу.
func finish_typing() -> void:
	_typed = float(_text_len)
	_line.visible_characters = -1
	_hold = minf(_hold, 1.4)


## Следующий кадр без ожидания. Открыто для самотеста.
func advance() -> void:
	if _done:
		return
	if _in_card:
		_end_card()
		return
	_next_panel()


func _on_input(e: InputEvent) -> void:
	var click: bool = e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT
	var touch: bool = e is InputEventScreenTouch and e.pressed and not bool(ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch", true))
	if click or touch:
		tap()
		accept_event()


func _input(e: InputEvent) -> void:
	if _done or _menu_open or not (e is InputEventKey):
		return
	var k := e as InputEventKey
	if k.pressed and not k.echo and (k.keycode == KEY_SPACE or k.keycode == KEY_ENTER):
		tap()
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _done or _paused or _menu_open:
		return
	if _in_card:
		_card_t += delta
		if _card_t >= CARD_SEC:
			_end_card()
		return
	if panel_i < 0 or panel_i >= _panels().size():
		return
	_t += delta
	_apply_cam(clampf(_t / _dur, 0.0, 1.0))
	_run_sound()
	if _typed < float(_text_len):
		_typed = minf(float(_text_len), _typed + delta * _cps)
		_line.visible_characters = int(_typed) if _typed < float(_text_len) else -1
		return
	if _vo_len > 0.0 and _t < _vo_len:
		return                       # голос ещё говорит (по часам кадра, не по плееру: остановка звука не зависит от драйвера)
	_hold -= delta
	if _hold <= 0.0:
		_next_panel()


func request_menu() -> void:
	if _done or not get_parent() is Screen:
		return
	if _menu_open:
		var sheet := get_node_or_null("ActionSheet") as ActionSheet
		if sheet != null:
			sheet.close(-1)
		return
	_menu_open = true
	Sfx.pause_voice_line(true)
	var screen := get_parent() as Screen
	await Nav.confirm_menu(screen, self)
	if is_instance_valid(screen) and screen == Nav.host.current:
		_menu_open = false
		Sfx.pause_voice_line(_paused)


func skip() -> void:
	if _done:
		return
	_finish(false)


func _finish(done_all: bool) -> void:
	if _done:
		return
	_done = true
	completed = done_all
	Game.release(_hold_key)
	Sfx.stop_voice_line()
	Slides.mark_seen(deck_id)
	if _flash_tw != null:
		_flash_tw.kill()
	Sfx.restore_ambience(_amb_before)
	Sfx.restore_music(_music_before, 0.8)
	finished.emit(done_all)
	if Juice.instant:
		queue_free()
	else:
		var tw := create_tween()
		tw.tween_property(self, "modulate:a", 0.0, 0.35)
		tw.tween_callback(queue_free)


# ----------------------------------------------------------------- звук

func _run_sound() -> void:
	var events: Array = panel().get("sound", [])
	while _sound_i < events.size() and _t >= float((events[_sound_i] as Dictionary).get("at", 0.0)):
		var ev: Dictionary = events[_sound_i]
		_sound_i += 1
		run_sound_event(ev)


## Одно событие звуковой карты: start и stop на слоях amb и music, play, silence, keep.
## Музыки и фона, которых ещё нет в игре, заменяют ближайшие (Slides.MUSIC_FALLBACK); разового звука нет — тишина.
func run_sound_event(ev: Dictionary) -> void:
	var id := StringName(ev.get("id", ""))
	var op := String(ev.get("do", "play"))
	var layer := String(ev.get("layer", ""))
	var fade := float(ev.get("fade", 1.2))
	match op:
		"play":
			if Sfx.has_sound(id):
				Sfx.play(id, float(ev.get("pitch", 1.0)), float(ev.get("vol", -4.0)))
		"start":
			if layer == "music":
				var mid := Slides.music_for(id)
				if Slides.song_for(deck_id, maxi(panel_i, 0)) != &"":
					mid = &""
				if mid != &"":
					Sfx.set_music(mid, fade)
			else:
				var aid := Slides.amb_for(id)
				if aid != &"":
					Sfx.set_ambience(aid, fade, float(ev.get("vol", -4.0)))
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


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			_paused = true
			Sfx.pause_voice_line(true)
		NOTIFICATION_APPLICATION_RESUMED, NOTIFICATION_APPLICATION_FOCUS_IN:
			_paused = false
			Sfx.pause_voice_line(_menu_open)


## Скрыть подписи жителей на время комикса, включая смену кадров и затухание.
## Счётчик защищает от пересекающихся сцен; исходная видимость восстанавливается при закрытии последней.
func _hide_village_tags() -> void:
	if Nav.village == null or Nav.village.crowd == null:
		return
	for figure: VillagerFigure in Nav.village.crowd.figures.values():
		if not is_instance_valid(figure) or not is_instance_valid(figure.tag):
			continue
		var tag := figure.tag
		var count := int(tag.get_meta("slides_hide_count", 0))
		if count == 0:
			tag.set_meta("slides_was_visible", tag.visible)
		tag.set_meta("slides_hide_count", count + 1)
		tag.visible = false
		_hidden_tags.append(tag)


func _restore_village_tags() -> void:
	for tag: Node2D in _hidden_tags:
		if not is_instance_valid(tag):
			continue
		var count := maxi(0, int(tag.get_meta("slides_hide_count", 1)) - 1)
		if count == 0:
			tag.visible = bool(tag.get_meta("slides_was_visible", true))
			tag.remove_meta("slides_hide_count")
			tag.remove_meta("slides_was_visible")
		else:
			tag.set_meta("slides_hide_count", count)
	_hidden_tags.clear()


func _exit_tree() -> void:
	_restore_village_tags()
	if not _done:
		if not get_parent() is Screen or not is_instance_valid(Nav.host) or Nav.host.current == get_parent():
			Sfx.stop_voice_line()
		_done = true
		Game.release(_hold_key)
		finished.emit(false)


## Полоски кадров колоды сверху: пройденные яркие, текущая золотая, будущие тусклые.
class Pips extends Control:
	var count := 0
	var at := 0

	func _draw() -> void:
		if count <= 0:
			return
		var gap := 5.0
		var w := (size.x - gap * float(count - 1)) / float(count)
		for i in range(count):
			var c := Color(1, 1, 1, 0.28)
			if i < at:
				c = Color(1, 1, 1, 0.8)
			elif i == at:
				c = Color(0.96, 0.74, 0.40, 1.0)
			draw_rect(Rect2(float(i) * (w + gap), 0.0, maxf(w, 1.0), 4.0), c)
