class_name Screen
extends Control
## Базовый экран. Правило: вызовы — вниз (Nav → Screen.setup/показ данных),
## сигналы — вверх (Screen → intent). Экран никогда не меняет Match сам.

signal intent(action: StringName, data: Dictionary)

var m: Match
var director: Director
var body: VBoxContainer
var footer: VBoxContainer
var scroll: ScrollContainer
var field_spacer: Control
## Колонка шапка · поле · содержимое · подвал; нужна, чтобы считать высоту поля по реальным размерам.
var chrome: VBoxContainer
var field_hud_panel: PanelContainer
var field_hud_stack: VBoxContainer
var _title_label: Label
var hint: Hint
var _clock: Label
var _clock_capsule: Control
var _locked := false
var _chapter_strip: PanelContainer
var _chapter_outline: Array[Panel] = []
const MOUSE_FIELD_POINTER := -2


func _ready() -> void:
	call_deferred("_focus_first_control")


## Android can cancel a touch when a system panel or another app takes focus.
## Clear the pending press so a later pointer-up cannot become a stale field tap.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT \
		or (what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree()):
		_cancel_field_press(_field_touch_id)


func _focus_first_control() -> void:
	if not is_instance_valid(self):
		return
	for preferred_name: String in ["Continue", "Start"]:
		var preferred := find_child(preferred_name, true, false) as Control
		if preferred != null and preferred.is_visible_in_tree() and preferred.focus_mode == Control.FOCUS_ALL:
			preferred.grab_focus()
			return
	var controls: Array[Node] = find_children("*", "Control", true, false)
	for node: Node in controls:
		var control := node as Control
		var interactive := control is BaseButton or control is LineEdit or control is TextEdit
		if interactive and control.focus_mode == Control.FOCUS_ALL and control.is_visible_in_tree() and not control.is_queued_for_deletion():
			control.grab_focus()
			return


func setup(match_ref: Match, director_ref: Director) -> void:
	m = match_ref
	director = director_ref
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_chrome()
	build()


func _navigation_label() -> String:
	return L.t("ui.menu") if m != null else "← " + L.t("ui.back")


func refresh_locale() -> void:
	if _title_label != null:
		_title_label.text = title()
	var menu := find_child("BackToMenu", true, false) as Button
	if menu != null:
		menu.text = _navigation_label()
		menu.custom_minimum_size.x = maxf(float(ThemeFactory.COMPACT_TOUCH), W.button_need(menu))
		menu.tooltip_text = L.t("ui.menu") if m != null else L.t("ui.back")
		menu.accessibility_name = menu.tooltip_text


## Переопределяется: наполнение экрана.
func build() -> void:
	pass


## Переопределяется: заголовок шапки. Пустая строка — без шапки.
func title() -> String:
	return ""


## Переопределяется: какая доля высоты экрана сверху отдана игровому полю. 0 — поле скрыто.
func field_ratio() -> float:
	return 0.0


## Переопределяется: высота поля при высоте экрана h. По умолчанию — доля field_ratio().
func field_height(h: float) -> float:
	var wanted := h * field_ratio()
	if chrome == null:
		return wanted
	# на низком экране поле уступает: под содержимое остаётся min_content_ratio() высоты дисплея (но поле не меньше 20%)
	var sep := float(chrome.get_theme_constant("separation"))
	var bar := 0.0
	if title() != "" and chrome.get_child_count() > 0:
		bar = (chrome.get_child(0) as Control).get_combined_minimum_size().y
	var content := min_content_ratio() * get_viewport_rect().size.y
	var left := h - bar - footer.get_combined_minimum_size().y - 3.0 * sep - content
	return clampf(left, h * 0.2, wanted)


## Переопределяется экраном с управлением поверх игровой карты.
func field_overlays_controls() -> bool:
	return false


## Нижняя часть карты скрыта плавающей панелью; камера кадрирует видимую область.
func field_camera_inset() -> float:
	return 0.0


## Прямоугольник поля в координатах экрана (без учёта анимации появления).
func field_rect_local() -> Rect2:
	if field_spacer == null:
		return Rect2()
	return Rect2(field_spacer.position + (field_spacer.get_parent() as Control).position, field_spacer.size)


## Переопределяется: идентификатор для самотестов.
func screen_id() -> String:
	return "screen"


## Переопределяется: x — ночь (0..1), y — сила лампы. Дверной режим, если door_open() >= 0.
func mood() -> Vector2:
	return Vector2(1.0, 1.0)


func door_open() -> float:
	return -1.0


## Звуковая картина экрана: фон, музыка, сердцебиение. Nav включает её при показе экрана.
## По умолчанию музыка молчит; её включают только экраны с отдельной драматической сценой.
func ambience() -> StringName:
	return &""


## Уровень фонового шума для этого экрана; меню приглушает его ради заглавной песни.
func ambience_volume_db() -> float:
	return -4.0


func music() -> StringName:
	return Sfx.menu_music() if Game.m == null else &""


func heart() -> bool:
	return false


## Переопределяется: во сколько раз приблизить посёлок на этом экране.
## Днём камера ближе и идёт за игроком; в остальных фазах посёлок виден целиком.
func field_zoom() -> float:
	return 1.0


## Переопределяется: за сколько секунд посёлок переходит к настроению этого экрана.
func mood_duration() -> float:
	return 0.6


var _field_press: Vector2 = Vector2.INF
var _pan_last: Vector2 = Vector2.INF       ## где был палец в прошлый раз, пока тянет поле; INF — палец не на поле
var _field_touch_id := -1


## Касание по полю: короткий тап без сдвига уходит наверх намерением FIELD_TAP.
func enable_field_taps() -> void:
	if field_spacer == null:
		return
	field_spacer.mouse_filter = Control.MOUSE_FILTER_STOP
	field_spacer.set_meta("pan_field", true)
	field_spacer.gui_input.connect(_on_field_tap_input)


## Долгое нажатие на месте — FIELD_HOLD (жест жителю), короткое — FIELD_TAP.
const HOLD_SEC := 0.5
var _field_hold: Tween


func _on_field_tap_input(e: InputEvent) -> void:
	# Android посылает за касанием синтетический клик, ПК делает обратное.
	if e.device == InputEvent.DEVICE_ID_EMULATION or is_locked():
		return
	if e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		var mb := e as InputEventMouseButton
		if mb.canceled:
			_cancel_field_press(MOUSE_FIELD_POINTER)
		elif mb.pressed:
			_begin_field_press(mb.position, MOUSE_FIELD_POINTER)
		else:
			_finish_field_press(mb.position, MOUSE_FIELD_POINTER)
	elif e is InputEventMouseMotion and _pan_last != Vector2.INF:
		var at := (e as InputEventMouseMotion).position
		_move_field_pointer(at, MOUSE_FIELD_POINTER)
	elif e is InputEventScreenTouch:
		var touch := e as InputEventScreenTouch
		if touch.canceled:
			_cancel_field_press(touch.index)
		elif touch.pressed:
			if _field_touch_id == -1:
				_begin_field_press(touch.position, touch.index)
		else:
			_finish_field_press(touch.position, touch.index)
	elif e is InputEventScreenDrag:
		var drag := e as InputEventScreenDrag
		_move_field_pointer(drag.position, drag.index)


func _begin_field_press(at: Vector2, pointer_id: int) -> void:
	if _field_touch_id != -1 or is_locked():
		return
	_field_touch_id = pointer_id
	_field_press = at
	_pan_last = at
	_field_hold = create_tween()
	_field_hold.tween_interval(HOLD_SEC)
	_field_hold.tween_callback(_field_held.bind(at))


func _finish_field_press(at: Vector2, pointer_id: int) -> void:
	if pointer_id != _field_touch_id:
		return
	var tapped := _field_press != Vector2.INF and at.distance_to(_field_press) < TouchScroll.DRAG_START
	_cancel_field_press(pointer_id)
	if tapped and field_spacer.is_visible_in_tree() and Rect2(Vector2.ZERO, field_spacer.size).has_point(at):
		emit_intent(Intent.FIELD_TAP, {"pos": field_spacer.get_global_transform_with_canvas() * at})


func _cancel_field_press(pointer_id: int) -> void:
	if pointer_id != _field_touch_id:
		return
	_field_touch_id = -1
	_field_press = Vector2.INF
	_pan_last = Vector2.INF
	_stop_field_hold()


func _stop_field_hold() -> void:
	if _field_hold != null:
		_field_hold.kill()
		_field_hold = null


func _move_field_pointer(at: Vector2, pointer_id: int) -> void:
	if _pan_last == Vector2.INF or pointer_id != _field_touch_id:
		return
	if _field_press != Vector2.INF:
		var shift := at - _field_press
		if shift.length() < TouchScroll.DRAG_START:
			return
		if absf(shift.y) > absf(shift.x):
			_cancel_field_press(pointer_id)
			return
		_stop_field_hold()
		_pan_last = _field_press + shift.normalized() * TouchScroll.DRAG_START
		_field_press = Vector2.INF
	var dx := at.x - _pan_last.x
	_pan_last = at
	if dx != 0.0:
		emit_intent(Intent.FIELD_PAN, {"dx": dx})


func _field_held(at: Vector2) -> void:
	_field_hold = null
	if _field_press == Vector2.INF or not is_instance_valid(field_spacer) or not field_spacer.is_visible_in_tree():
		return
	_cancel_field_press(_field_touch_id)
	emit_intent(Intent.FIELD_HOLD, {"pos": field_spacer.get_global_transform_with_canvas() * at})


## Переопределяется: какая доля экрана обязана остаться под текст и кнопки в теле экрана.
## Самотест раскладки проверяет это правило.
func min_content_ratio() -> float:
	return 0.3


## Переопределяется: id подсказки новичку на этом экране ("" — без подсказки) и её текст.
func hint_id() -> String:
	return ""


func hint_text() -> String:
	return ""


## Переопределяется: к чему указывает подсказка (координаты экрана) и встаёт ли она под этим местом.
func hint_target() -> Rect2:
	return Rect2(Vector2(size.x * 0.5, scroll.position.y + 40.0), Vector2.ZERO)


## Экран с игровым полем может ограничить подсказку его рамкой.
func hint_bounds() -> Rect2:
	return Rect2(Vector2.ZERO, size)


func hint_below() -> bool:
	return true


func show_hint() -> void:
	if hint != null or hint_text().is_empty():
		return
	if not is_inside_tree():
		await ready
	for i in range(3):
		await get_tree().process_frame
	if not is_instance_valid(self) or hint != null:
		return
	hint = Hint.new()
	add_child(hint)
	hint.setup(hint_text())
	_reposition_hint()


func _reposition_hint() -> void:
	if is_instance_valid(hint) and hint.is_visible_in_tree():
		# Подсказка не должна накрывать почти всю сцену на широких телефонах.
		hint.place(hint_target(), minf(size.x, 420.0), hint_below(), hint_bounds())


func hide_hint() -> void:
	if hint != null:
		var h := hint
		hint = null
		if Juice.instant:
			h.queue_free()
		else:
			var t := Juice.tween()
			t.tween_property(h, "modulate:a", 0.0, 0.2)
			t.tween_callback(h.queue_free)


## Переопределяется: экран ещё раскрывается (построчный отчёт, появление роли).
## Самотесты ждут, пока он закончит, и только потом меряют раскладку.
func is_busy() -> bool:
	return false


## Переопределяется: время фазы вышло. По умолчанию ничего.
func on_clock_expired() -> void:
	pass


## Переопределяется: экран сам обработал «Назад» (например, закрыл шторку).
func handle_back() -> bool:
	var layers := get_children()
	layers.reverse()
	for c: Node in layers:
		if c.is_queued_for_deletion():
			continue
		if c is SlidePlayer and not (c as SlidePlayer)._done:
			(c as SlidePlayer).request_menu()
			return true
		if c is ScenePlayer and not (c as ScenePlayer)._done:
			(c as ScenePlayer).request_menu()
			return true
		if c is ClueBook:
			(c as ClueBook).close()
			return true
		if c is ActionSheet:
			(c as ActionSheet).close(-1)
			return true
		if c is TextSheet:
			(c as TextSheet).close("")
			return true
		if c is JournalSheet:
			(c as JournalSheet).close()
			return true
		if c is InfoSheet:
			(c as InfoSheet).close()
			return true
	return false


func emit_intent(action: StringName, data: Dictionary = {}) -> void:
	if _locked:
		return
	intent.emit(action, data)


## Финальное решение экрана: отправить и сразу заблокировать.
func commit(action: StringName, data: Dictionary = {}) -> void:
	if _locked:
		return
	_locked = true
	intent.emit(action, data)


## Блокирует экран после финального решения: двойной тап и мультитач
## больше не могут отправить второе намерение.
func lock() -> void:
	_cancel_field_press(_field_touch_id)
	_locked = true


func is_locked() -> bool:
	return _locked


func set_clock(seconds: int) -> void:
	if _clock == null:
		return
	if _clock_capsule != null:
		_clock_capsule.visible = true
	_clock.text = "%d:%02d" % [seconds / 60, seconds % 60]
	_clock.add_theme_color_override("font_color",
		ThemeFactory.BLOOD if seconds <= 10 else ThemeFactory.FROST)
	if seconds <= 5 and seconds > 0:
		Juice.haptic(Juice.Haptic.TAP)
		Sfx.play(&"tick")


## Тёмная полупрозрачная капсула под текстом шапки — читается на любом небе.
func _capsule(inner: Control) -> Control:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var sb := PhotoArt.style(&"wood", Color(0.96, 0.94, 0.9, 0.94))
	sb.content_margin_left = 9
	sb.content_margin_right = 9
	sb.content_margin_top = 3
	sb.content_margin_bottom = 3
	p.add_theme_stylebox_override("panel", sb)
	p.add_child(inner)
	return p




func show_navigation() -> bool:
	return screen_id() != "menu"


func _chrome() -> void:
	var col := W.vbox(10 if field_ratio() > 0.0 else 14)
	chrome = col
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(col)

	if title() != "":
		# над полем шапка лежит на небе — днём оно светлое, поэтому заголовок и часы в тёмных капсулах
		var over_sky := field_ratio() > 0.0
		var bar := W.hbox(8)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var left := W.hbox(8)
		left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var t := W.label(title(), &"Body")
		_title_label = t
		t.autowrap_mode = TextServer.AUTOWRAP_OFF
		t.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		left.add_child(t)
		if m != null and m.config != null:
			var marks := W.hbox(5)
			marks.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			for i in range(m.config.nights):
				var dot := ColorRect.new()
				dot.custom_minimum_size = Vector2(8, 8)
				dot.color = ThemeFactory.LAMP_D if i + 1 < m.day else (ThemeFactory.LAMP if i + 1 == m.day else Color(1, 1, 1, 0.3))
				marks.add_child(dot)
			left.add_child(marks)
		var left_capsule: Control = _capsule(left) if over_sky else left
		left_capsule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.add_child(left_capsule)
		_clock = W.label("", &"Clock")
		_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_clock.autowrap_mode = TextServer.AUTOWRAP_OFF
		_clock.custom_minimum_size = Vector2(56, 0)
		_clock_capsule = _capsule(_clock) if over_sky else _clock
		_clock_capsule.visible = false
		bar.add_child(_clock_capsule)
		if show_navigation():
			var menu := W.button(_navigation_label(), &"Compact", ThemeFactory.COMPACT_TOUCH)
			menu.add_theme_font_size_override("font_size", ThemeFactory.fs(13))
			menu.accessibility_name = L.t("ui.menu") if m != null else L.t("ui.back")
			menu.name = "BackToMenu"
			menu.size_flags_horizontal = Control.SIZE_SHRINK_END
			menu.custom_minimum_size.x = maxf(float(ThemeFactory.COMPACT_TOUCH), W.button_need(menu))
			menu.tooltip_text = menu.text
			menu.pressed.connect(Nav._on_back)
			bar.add_child(menu)
		col.add_child(bar)

	if field_ratio() > 0.0:
		field_spacer = Control.new()
		field_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(field_spacer)
		resized.connect(_fit_field_spacer)
		field_spacer.resized.connect(Nav._queue_field_layout)
		field_spacer.resized.connect(_reposition_hint.call_deferred)

	scroll = TouchScroll.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)

	body = W.vbox(14)
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body)

	footer = W.vbox(8)
	col.add_child(footer)
	# ряд кнопок внизу может перестроиться (строка → сетка) после первой раскладки: поле подстраиваем под него
	if field_spacer != null:
		footer.minimum_size_changed.connect(_fit_field_spacer)
	if field_overlays_controls():
		col.remove_child(scroll)
		col.remove_child(footer)
		field_hud_panel = W.panel(&"Card")
		field_hud_panel.name = "FieldHUD"
		var hud_style := StyleBoxFlat.new()
		hud_style.bg_color = Color(0.055, 0.043, 0.037, 0.90)
		hud_style.border_color = Color(0.72, 0.50, 0.30, 0.82)
		hud_style.set_border_width_all(1)
		hud_style.set_corner_radius_all(14)
		hud_style.content_margin_left = 10
		hud_style.content_margin_right = 10
		hud_style.content_margin_top = 8
		hud_style.content_margin_bottom = 8
		field_hud_panel.add_theme_stylebox_override("panel", hud_style)
		field_hud_panel.clip_contents = true
		field_hud_stack = W.vbox(6)
		field_hud_panel.add_child(field_hud_stack)
		var scroll_view := Control.new()
		scroll_view.name = "FieldHUDScrollView"
		scroll_view.custom_minimum_size.y = FIELD_HUD_MIN
		scroll_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll_view.clip_contents = true
		scroll_view.add_child(scroll)
		scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		field_hud_stack.add_child(scroll_view)
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		field_hud_stack.add_child(footer)
		add_child(field_hud_panel)
		field_hud_panel.minimum_size_changed.connect(_layout_field_hud)
		body.minimum_size_changed.connect(_layout_field_hud)
		field_hud_panel.resized.connect(Nav._queue_field_layout)
		field_hud_panel.resized.connect(_reposition_hint.call_deferred)
		resized.connect(_layout_field_hud)
		_layout_field_hud()


const FIELD_HUD_MIN := 72.0


func _layout_field_hud() -> void:
	if field_hud_panel == null or not is_instance_valid(field_hud_panel):
		return
	field_hud_panel.anchor_left = 0.0
	field_hud_panel.anchor_right = 1.0
	field_hud_panel.anchor_top = 1.0
	field_hud_panel.anchor_bottom = 1.0
	field_hud_panel.offset_left = 12.0
	field_hud_panel.offset_right = -12.0
	field_hud_panel.offset_bottom = -12.0
	var content_height := body.get_combined_minimum_size().y
	var scroll_view := field_hud_stack.get_node("FieldHUDScrollView") as Control
	var scroll_min := minf(FIELD_HUD_MIN, content_height)
	scroll_view.visible = scroll_min > 0.0
	scroll_view.custom_minimum_size.y = scroll_min
	var wanted_height := field_hud_panel.get_combined_minimum_size().y
	# Дать содержимому фактическую высоту до лимита панели. Длинные
	# списки прокручиваются отдельно от закреплённых кнопок.
	var available := maxf(0.0, size.y * 0.30 - wanted_height)
	var height := wanted_height + clampf(content_height - scroll_min, 0.0, available)
	field_hud_panel.offset_top = -height - 12.0


## Перемещает срочное обращение из прокручиваемого блока в постоянно видимую панель.
func add_field_hud_priority(control: Control) -> void:
	if control == null or field_hud_stack == null:
		return
	if control.get_parent() != null:
		control.get_parent().remove_child(control)
	field_hud_stack.add_child(control)
	field_hud_stack.move_child(control, maxi(1, field_hud_stack.get_child_count() - 2))
	control.visibility_changed.connect(_layout_field_hud)
	_layout_field_hud.call_deferred()


func _fit_field_spacer() -> void:
	if field_spacer != null and size.y > 0.0:
		field_spacer.custom_minimum_size.y = floorf(field_height(size.y))


func field_after_content(height: float) -> float:
	var bar := (chrome.get_child(0) as Control).get_combined_minimum_size().y
	var gap := float(chrome.get_theme_constant("separation"))
	var available := height - bar - 3.0 * gap
	var content := maxf(body.get_combined_minimum_size().y, get_viewport_rect().size.y * min_content_ratio() + 2.0)
	available -= content + footer.get_combined_minimum_size().y
	return clampf(available, height * 0.22, height * field_ratio())


func fit_illustration(art: Control, min_height: float, max_share: float, aspect_height := INF) -> void:
	if not art.is_visible_in_tree() or scroll.size.y <= 0.0 or body.size.x <= 0.0:
		return
	var text_height := body.get_combined_minimum_size().y - art.get_combined_minimum_size().y
	var available := scroll.size.y - text_height - 3.0
	var limit := minf(size.y * max_share, body.size.x * aspect_height)
	# На коротком экране длинный текст не должен заставлять иллюстрацию
	# сохранять высоту, которой уже нет в видимой области прокрутки.
	var floor_height := minf(min_height, maxf(48.0, available))
	art.custom_minimum_size.y = floorf(clampf(available, floor_height, maxf(floor_height, limit)))


func guide_strip(parent: Container, line: String, next: Callable, skip: Callable, action: Button = null) -> PanelContainer:
	var card := W.panel(&"Card")
	card.name = "ChapterGuide"
	var column := W.vbox(6)
	card.add_child(column)
	var caption := W.label(line, &"Small")
	caption.name = "GuideText"
	column.add_child(caption)
	var actions: Array[Button] = []
	var dismiss := W.wrap(W.button(L.t("guide.skip"), &"Ghost", ThemeFactory.COMPACT_TOUCH))
	dismiss.pressed.connect(skip)
	actions.append(dismiss)
	if action != null:
		actions.append(action)
	if next.is_valid():
		var forward := W.button(L.t("ui.next"), &"RowOn", ThemeFactory.COMPACT_TOUCH)
		forward.name = "GuideNext"
		forward.pressed.connect(next)
		actions.append(forward)
	column.add_child(W.fit_row(actions, 6))
	parent.add_child(card)
	parent.move_child(card, 0)
	if parent == body and field_spacer != null:
		_fit_field_spacer.call_deferred()
	return card


func guide_outline(target: Control) -> Panel:
	var outline := Panel.new()
	outline.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color.TRANSPARENT
	style.border_color = ThemeFactory.LAMP
	style.set_border_width_all(3)
	style.set_corner_radius_all(6)
	outline.add_theme_stylebox_override("panel", style)
	target.add_child(outline)
	outline.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return outline


func show_chapter_strip(stage: String, message: String, targets: Array, action: Button = null) -> void:
	clear_chapter_strip()
	if not Nav.chapter_guides() or Save.hint_seen("guide_" + stage):
		if action != null:
			action.queue_free()
		return
	_chapter_strip = guide_strip(body, L.t(message), Callable(), func() -> void:
		Save.mark_hint("guide_skip")
		Game.release(&"hint")
		clear_chapter_strip(), action)
	for target: Control in targets:
		if target != null and (not target is Button or not (target as Button).disabled):
			_chapter_outline.append(guide_outline(target))


func clear_chapter_strip() -> void:
	if is_instance_valid(_chapter_strip):
		_chapter_strip.hide()
		_chapter_strip.queue_free()
		_chapter_strip = null
		if field_spacer != null:
			_fit_field_spacer.call_deferred()
	for outline in _chapter_outline:
		if is_instance_valid(outline) and not outline.is_queued_for_deletion():
			outline.hide()
			outline.queue_free()
	_chapter_outline.clear()


## Короткий список держит решение рядом с содержимым. На длинном кнопки закреплены.
func fit_actions(controls: Control, gap: float = 16.0) -> void:
	if scroll.size.y <= 0.0 or not is_instance_valid(controls):
		return
	var inline := controls.get_parent() == body
	var action_height := controls.get_combined_minimum_size().y
	var content_height := body.get_combined_minimum_size().y
	var height_if_inline := scroll.size.y
	if inline:
		content_height -= action_height + float(body.get_theme_constant("separation"))
	else:
		height_if_inline += action_height + float(chrome.get_theme_constant("separation"))
	var destination: Control = body if content_height + action_height + gap <= height_if_inline else chrome
	if controls.get_parent() != destination:
		controls.reparent(destination, false)


## Ряд плашек с жителями. on_tap: вызывается с Villager, если плашку можно нажать.
func people_strip(on_tap: Callable = Callable()) -> HFlowContainer:
	var flow := HFlowContainer.new()
	for v: Villager in m.villagers:
		var variation := &"Chip"
		var text := v.name
		if v.is_player:
			variation = &"ChipYou"
		elif not v.alive:
			variation = &"ChipDead"
			text += L.t("chip.exiled") if v.exiled else ""
		var c := W.chip(text, variation)
		if on_tap.is_valid() and v.alive and not v.is_player:
			var who := v
			c.pressed.connect(func() -> void: on_tap.call(who))
		else:
			c.disabled = not v.alive
			c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		flow.add_child(c)
	return flow
