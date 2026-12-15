class_name CampaignMap
extends Control
## Четыре места кампании на карте реки.
## У каждого места пин и подпись: название, сезон, сколько глав пройдено. Пройденное отмечено, закрытое тусклое.
## Нажатие на подпись сообщает акт: экран глав прокручивается к нему.

signal act_picked(act: int)

const MAP_PATH := "res://assets/ui/photo_campaign_map.webp"
const RATIO := 1.5
const PIN := 24.0
const EDGE := 6.0
## Где на картинке стоит место (доли ширины и высоты) и где центр подписи (те же доли).
const PLACES: Array[Dictionary] = [
	{"act": 1, "at": Vector2(0.41, 0.845), "label": Vector2(0.67, 0.89)},
	{"act": 2, "at": Vector2(0.53, 0.575), "label": Vector2(0.77, 0.48)},
	{"act": 3, "at": Vector2(0.30, 0.235), "label": Vector2(0.62, 0.30)},
	{"act": 4, "at": Vector2(0.77, 0.064), "label": Vector2(0.48, 0.109)},
]
const SEASON_COLORS := {"summer": Color("c8d98a"), "autumn": Color("f0b060"), "winter": Color("b5d3f0"), "spring": Color("a8dcb0")}
const LINE := Color(1.0, 0.78, 0.4, 0.6)

# Путь по карте до открытия сюжетной иллюстрации. Координаты в долях ширины и высоты.
const APPROACHES := {
	"a1c1": Rect2(0.0, 0.83, 0.67, 0.16),
	"a1c2": Rect2(0.01, 0.74, 0.63, 0.16),
	"a1c3": Rect2(0.26, 0.64, 0.72, 0.17),
	"a2c1": Rect2(0.21, 0.49, 0.63, 0.15),
	"a2c2": Rect2(0.02, 0.56, 0.60, 0.15),
	"a2c3": Rect2(0.26, 0.36, 0.72, 0.18),
	"a3c1": Rect2(0.03, 0.24, 0.63, 0.15),
	"a3c2": Rect2(0.00, 0.16, 0.58, 0.14),
	"a3c3": Rect2(0.09, 0.11, 0.56, 0.14),
	"a4c1": Rect2(0.40, 0.09, 0.60, 0.15),
	"a4c2": Rect2(0.12, 0.00, 0.60, 0.15),
	"a4c3": Rect2(0.47, 0.00, 0.53, 0.13),
}


static func approach(id: String) -> Texture2D:
	if not APPROACHES.has(id):
		return null
	var frame := AtlasTexture.new()
	frame.atlas = load(MAP_PATH)
	var crop: Rect2 = APPROACHES[id]
	frame.region = Rect2(crop.position * frame.atlas.get_size(), crop.size * frame.atlas.get_size())
	frame.filter_clip = true
	return frame

var height_limit := INF
var _art: TextureRect
var _lines: Control
var _items: Array[Dictionary] = []


func _init() -> void:
	name = "CampaignMap"
	mouse_filter = Control.MOUSE_FILTER_PASS
	clip_contents = true
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func build() -> void:
	for c: Node in get_children():
		c.queue_free()
	_items.clear()
	_art = TextureRect.new()
	_art.name = "MapArt"
	_art.texture = load(MAP_PATH) as Texture2D if ResourceLoader.exists(MAP_PATH) else null
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_SCALE
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_art)
	_lines = Control.new()
	_lines.name = "MapLines"
	_lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_lines.draw.connect(_draw_lines)
	add_child(_lines)
	for p: Dictionary in PLACES:
		_items.append(_place(int(p.act), p))
	resized.connect(_layout)
	_layout.call_deferred()


func _place(act: int, p: Dictionary) -> Dictionary:
	var st := Campaign.act_state(act)
	var state := String(st.state)
	var season_col: Color = SEASON_COLORS.get(String(st.season), Color.WHITE)
	var pin_size := PIN
	var pin := Control.new()
	pin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pin.draw.connect(_paint_pin.bind(pin, state))
	pin.name = "Pin_%d" % act
	add_child(pin)
	var pin_hit := Button.new()
	pin_hit.name = "PinPick_%d" % act
	pin_hit.flat = true
	pin_hit.focus_mode = Control.FOCUS_NONE
	pin_hit.accessibility_name = L.t("camp.place%d" % act)
	pin_hit.tooltip_text = pin_hit.accessibility_name
	for state_name: String in ["normal", "hover", "pressed", "focus"]:
		pin_hit.add_theme_stylebox_override(state_name, StyleBoxEmpty.new())
	pin_hit.pressed.connect(func() -> void: act_picked.emit(act))
	add_child(pin_hit)
	var tag := W.panel(&"Sheet")
	tag.name = "Place_%d" % act
	tag.mouse_filter = Control.MOUSE_FILTER_PASS
	var box := W.vbox(2)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	var head := W.label(L.t("camp.place%d" % act), &"Speaker")
	head.add_theme_font_size_override("font_size", ThemeFactory.fs(19))
	head.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	head.autowrap_mode = TextServer.AUTOWRAP_OFF
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if state == "current":
		head.add_theme_color_override("font_color", ThemeFactory.LAMP)
	elif state == "locked":
		head.add_theme_color_override("font_color", Color("e4dbcb"))
	box.add_child(head)
	var caption := L.t("camp.locked_short") if state == "locked" else "%s  %d/%d" % [L.t("camp.season.%s" % String(st.season)), int(st.done), int(st.total)]
	var sub := W.label(caption, &"Small")
	sub.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	sub.autowrap_mode = TextServer.AUTOWRAP_OFF
	sub.add_theme_color_override("font_color", Color("a7a8af") if state == "locked" else season_col)
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(sub)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := W.hbox(5)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if state != "current":
		var badge := Glyph.make("lock" if state == "locked" else "safe", 32.0, Color("dfc69c"))
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(badge)
	row.add_child(box)
	tag.add_child(row)
	# невидимая кнопка поверх подписи: PanelContainer растягивает каждого ребёнка на всю подпись
	var hit := Button.new()
	hit.name = "Pick_%d" % act
	hit.flat = true
	hit.custom_minimum_size = Vector2(0, 50.0)
	hit.focus_mode = Control.FOCUS_ALL
	hit.accessibility_name = "%s · %s" % [head.text, sub.text]
	for sb: String in ["normal", "hover", "pressed", "disabled", "focus"]:
		hit.add_theme_stylebox_override(sb, StyleBoxEmpty.new())
	hit.pressed.connect(func() -> void:
		Sfx.play(&"tap", randf_range(0.95, 1.08), -4.0)
		act_picked.emit(act))
	tag.add_child(hit)
	var tag_shade := Color(1.35, 1.18, 0.91) if state == "current" else Color(0.88, 0.92, 0.99, 0.96)
	if state == "done":
		tag_shade = Color(0.97, 1.04, 0.98)
	tag.add_theme_stylebox_override("panel", PhotoArt.style(&"wood", tag_shade, 8.0))
	add_child(tag)
	return {"act": act, "at": p.at, "label": p.label, "pin": pin, "pick": pin_hit, "tag": tag, "state": state, "pin_size": pin_size}


func map_height() -> float:
	return minf(size.x * RATIO, height_limit)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		fit_height()


func fit_height() -> void:
	var h := map_height()
	if absf(custom_minimum_size.y - h) > 0.5:
		custom_minimum_size.y = h
	if is_instance_valid(_art) and is_instance_valid(_lines):
		_layout()


## Пины ставятся на места картинки, подписи рядом и целиком внутри карты.
func _layout() -> void:
	var h := map_height()
	var w := h / RATIO
	var left := (size.x - w) * 0.5
	if w <= 0.0:
		return
	_art.position = Vector2(left, 0)
	_art.size = Vector2(w, h)
	for it: Dictionary in _items:
		var pin: Control = it.pin
		var tag: Control = it.tag
		var at: Vector2 = it.at
		var lab: Vector2 = it.label
		pin.size = Vector2.ONE * float(it.pin_size)
		pin.position = (Vector2(left + at.x * w, at.y * h) - pin.size * 0.5).clamp(
			Vector2.ZERO, Vector2(size.x, h) - pin.size)
		var touch: Button = it.pick
		touch.size = Vector2.ONE * maxf(50.0, float(it.pin_size))
		touch.position = (pin.position + (pin.size - touch.size) * 0.5).clamp(
			Vector2.ZERO, (Vector2(size.x, h) - touch.size).max(Vector2.ZERO))
		var tsz := tag.get_combined_minimum_size()
		tag.size = tsz
		var pos := Vector2(left + lab.x * w, lab.y * h) - tsz * 0.5
		pos.x = clampf(pos.x, EDGE, maxf(EDGE, size.x - tsz.x - EDGE))
		pos.y = clampf(pos.y, EDGE, maxf(EDGE, h - tsz.y - EDGE))
		tag.position = pos
	_lines.queue_redraw()


func _paint_pin(pin: Control, state: String) -> void:
	var c := pin.size * 0.5
	var current := state == "current"
	var r := 6.0 if current else 4.0
	var light := Color("ffcd77") if current else Color("c2ab88")
	if current:
		for i in range(4, 0, -1):
			pin.draw_circle(c, r + i * 4.5, Color(1.0, 0.54, 0.16, 0.085))
	pin.draw_circle(c, r + 2.0, Color("2a1a0d"), true, -1.0, true)
	pin.draw_circle(c, r, light, true, -1.0, true)
	pin.draw_circle(c - Vector2.ONE * 1.6, r * 0.45, Color("fff3d4"), true, -1.0, true)


func _draw_lines() -> void:
	var bounds := Rect2(_art.position, _art.size)
	_lines.draw_rect(bounds.grow(-1), Color("866948"), false, 1.5)
	_lines.draw_rect(bounds.grow(-5), Color(0.98, 0.81, 0.56, 0.3), false, 1.0)
	for it: Dictionary in _items:
		var pin: Control = it.pin
		var tag: Control = it.tag
		var a := pin.position + pin.size * 0.5
		var b := tag.position + tag.size * 0.5
		_lines.draw_line(a, b, Color(0.1, 0.07, 0.04, 0.7), 3.0, true)
		_lines.draw_line(a, b, LINE, 1.2, true)


func item(act: int) -> Dictionary:
	for it: Dictionary in _items:
		if int(it.act) == act:
			return it
	return {}
