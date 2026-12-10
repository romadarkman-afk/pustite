class_name ThemeFactory
extends RefCounted
## Один Theme на всё приложение. Узлы просто ставят theme_type_variation.
## Материалы интерфейса: тёмное дерево, патинированный металл, кожа переплёта.

const NIGHT := Color("10151b")
const PANEL := Color(0.105, 0.080, 0.065, 0.94)
const PANEL_2 := Color("29211c")
const EDGE := Color(0.70, 0.53, 0.34, 0.52)
const PAGE := Color(0.15, 0.12, 0.09, 0.97)
const PAGE_EDGE := Color(0.72, 0.56, 0.32, 0.5)
const BONE := Color("f6f1e8")
const FROST := Color("b8b5af")
const LAMP := Color("efbc75")
const LAMP_D := Color("cc9a62")
const BLOOD := Color("ff6b6b")
const MINE := Color("302519")
const MINE_EDGE := Color("e0a050")
const RADIUS := 6

static var _fonts: Dictionary = {}

## Размер текста из настроек: обычный, крупный, самый крупный.
const TEXT_SCALES: Array[float] = [1.0, 1.08, 1.16]
const UI_TEXT_SCALE := 0.86
static var text_scale := 1.0


## Размер шрифта с поправкой на настройку игрока.
static func fs(n: float) -> int:
	return roundi(n * text_scale * UI_TEXT_SCALE)


## Шрифт Bitter нужной толщины: 600 — текст, 800 — кнопки и имена, 900 — заголовки.
## Запасные шрифты письменностей, которых нет в Nunito: иероглифы (урезаны до ~3900 частых),
## деванагари и знаки ★ ☆ ✓ ✗ (Symbols.ttf: 7 знаков из DejaVu Sans, лицензия fonts/DejaVu-LICENSE.txt).
## Подключены к самому Nunito, поэтому работают во всех надписях и списке языков.
const FALLBACKS: PackedStringArray = ["res://fonts/Nunito.ttf", "res://fonts/NotoSansSC.ttf", "res://fonts/NotoSansDevanagari.ttf", "res://fonts/Symbols.ttf"]


static func _base() -> FontFile:
	var base := load("res://fonts/Bitter.ttf") as FontFile
	if base.fallbacks.is_empty():
		var fb: Array[Font] = []
		for p: String in FALLBACKS:
			var f := load(p) as Font
			if f != null:
				fb.append(f)
		base.fallbacks = fb
	return base


static func font(weight: int = 650) -> FontVariation:
	if not _fonts.has(weight):
		var f := FontVariation.new()
		f.base_font = _base()
		f.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
		_fonts[weight] = f
	return _fonts[weight]


## Сменился язык: шрифты строятся заново (запасные шрифты письменностей — в font()).
static func refresh_fonts() -> void:
	_fonts.clear()


static func font_bold() -> FontVariation:
	return font(850)
const CLEAR := Color(0, 0, 0, 0)

## Минимальная высота касания в пикселях вьюпорта.
## Вьюпорт 720 по ширине → на телефоне 1080 px масштаб 1.5 → 72 px ≈ 41 dp. Это ниже рекомендации Android
## (48 dp), выбрано сознательно: кнопки должны занимать меньше места, а не больше.
const TOUCH := 72
const COMPACT_TOUCH := 60
const ICON_TOUCH := 72
const CHIP_TOUCH := 68

## Высоты и размеры шрифта для всех кнопок собраны здесь. Отдельный экран может
## увеличить кнопку, но не уменьшает её ниже высоты своей роли.
const BUTTON_ROLES: Array[StringName] = [&"Primary", &"Secondary", &"Context", &"Danger", &"Icon", &"Compact", &"Blocked"]
const BUTTON_HEIGHTS := {
	&"Primary": 72, &"Secondary": 72, &"Context": 72, &"Danger": 72, &"Icon": ICON_TOUCH,
	&"Compact": COMPACT_TOUCH, &"Blocked": 72,
	&"Ghost": 72, &"Row": 72, &"RowOn": 72, &"Quick": COMPACT_TOUCH,
	&"Chip": CHIP_TOUCH, &"ChipYou": CHIP_TOUCH, &"ChipDead": CHIP_TOUCH, &"ChipUpyr": CHIP_TOUCH,
}
const BUTTON_FONT_SIZES := {
	&"Primary": 22, &"Secondary": 20, &"Context": 20, &"Danger": 20, &"Icon": 18,
	&"Compact": 15, &"Blocked": 17,
	&"Ghost": 20, &"Row": 20, &"RowOn": 20, &"Quick": 18,
	&"Chip": 17, &"ChipYou": 17, &"ChipDead": 17, &"ChipUpyr": 17,
}
const BUTTON_PADDING := {
	&"Primary": 14, &"Secondary": 14, &"Context": 14, &"Danger": 14, &"Icon": 8,
	&"Compact": 7, &"Blocked": 14,
	&"Ghost": 14, &"Row": 14, &"RowOn": 14, &"Quick": 10,
	&"Chip": 10, &"ChipYou": 10, &"ChipDead": 10, &"ChipUpyr": 10,
}


static func button_role(variation: StringName) -> StringName:
	match variation:
		&"Ghost": return &"Secondary"
		&"Row", &"RowOn": return &"Context"
		&"Quick": return &"Compact"
		&"Chip", &"ChipYou", &"ChipDead", &"ChipUpyr": return &"Context"
	return variation


static func button_height(variation: StringName, requested: int = -1) -> int:
	var role := button_role(variation)
	var floor_height := int(BUTTON_HEIGHTS.get(variation, BUTTON_HEIGHTS.get(role, TOUCH)))
	return maxi(floor_height, requested)


static func button_font_size(variation: StringName) -> int:
	var role := button_role(variation)
	return int(BUTTON_FONT_SIZES.get(variation, BUTTON_FONT_SIZES.get(role, 20)))


static func button_padding(variation: StringName) -> int:
	var role := button_role(variation)
	return int(BUTTON_PADDING.get(variation, BUTTON_PADDING.get(role, 14)))


static func button_sound(variation: StringName, toggle: bool = false) -> StringName:
	if variation == &"Blocked":
		return &""
	if toggle:
		return &"ui_switch"
	var role := button_role(variation)
	return &"ui_confirm" if role in [&"Primary", &"Danger"] else &"ui_select"


static func build() -> Theme:
	var t := Theme.new()
	var ui_font := font(650)
	var bold := font(850)
	t.default_font = ui_font
	t.default_font_size = fs(20)

	var serif_regular := font(600)
	var serif_strong := font(900)

	t.set_color("font_color", "Label", BONE)
	t.set_constant("line_spacing", "Label", 6)

	_label(t, "Title", serif_strong, 42, BONE, 6)
	_label(t, "Tale", serif_regular, 22, BONE, 6)
	_label(t, "Body", ui_font, 20, BONE, 5)
	_label(t, "Small", ui_font, 17, FROST, 4)
	_label(t, "Speaker", bold, 17, LAMP_D, 1)
	_label(t, "Hint", bold, 17, LAMP_D, 4)
	_label(t, "Clock", ui_font, 20, FROST, 0)
	_label(t, "Danger", ui_font, 19, BLOOD, 5)

	_button(t, "Primary", Color("754829"), Color("fff2da"), Color("e0ac70"), 22)
	_button(t, "Secondary", Color(1, 1, 1, 0.05), BONE, Color(1, 1, 1, 0.3), 20)
	_button(t, "Context", PANEL, BONE, EDGE, 20)
	_button(t, "Danger", Color(BLOOD, 0.12), BLOOD, BLOOD, 20)
	_button(t, "Icon", Color("292521"), BONE, EDGE, 18, 8)
	_button(t, "Compact", PANEL, LAMP, EDGE, 15, 7)
	_button(t, "Blocked", Color("48484b"), Color("d0c9bd"), Color("77716a"), 17)
	# Старые имена оставлены как совместимые варианты для экранов, которые ещё
	# не переведены на новые роли. Фактура, цвета и размеры совпадают.
	_button(t, "Ghost", Color(1, 1, 1, 0.05), BONE, Color(1, 1, 1, 0.3), 20)
	_button(t, "Row", PANEL, BONE, EDGE, 20)
	_button(t, "RowOn", Color("3a2f22"), BONE, LAMP, 20)
	_button(t, "Chip", Color(1, 1, 1, 0.05), FROST, EDGE, 17, 10)
	_button(t, "ChipYou", Color(LAMP, 0.12), LAMP, LAMP_D, 17, 10)
	_button(t, "ChipDead", CLEAR, Color("6a5a68"), Color(1, 1, 1, 0.08), 17, 10)
	_button(t, "ChipUpyr", Color(BLOOD, 0.12), BLOOD, BLOOD, 17, 10)
	_button(t, "Quick", PANEL, LAMP, EDGE, 18, 10)
	for bn: StringName in [&"Primary", &"Secondary", &"Context", &"Danger", &"Icon", &"Compact", &"Blocked",
		&"Ghost", &"Row", &"RowOn", &"Chip", &"ChipYou", &"ChipDead", &"ChipUpyr", &"Quick"]:
		t.set_font("font", bn, bold)

	_panel(t, "Bubble", PANEL, EDGE)
	_panel(t, "BubbleMine", MINE, MINE_EDGE)
	_panel(t, "Card", PANEL, EDGE)
	# Справочная шторка должна полностью закрывать текст игры под ней: на
	# полупрозрачном фоне реплики и обучающие подсказки смешиваются с текстом.
	_panel(t, "Sheet", Color(0.075, 0.055, 0.04, 1.0), EDGE, 18)
	# страница книги (TASK-088): тетрадь улик, память, рассказы Книги посёлка; тёплая бумага вместо холодной синевы
	_panel(t, "Page", PAGE, PAGE_EDGE, 16)

	var le_normal := _box(Color(1, 1, 1, 0.06), EDGE, RADIUS)
	var le_focus := _box(Color(1, 1, 1, 0.08), LAMP_D, RADIUS)
	t.set_stylebox("normal", "LineEdit", le_normal)
	t.set_stylebox("focus", "LineEdit", le_focus)
	t.set_stylebox("read_only", "LineEdit", le_normal)
	t.set_color("font_color", "LineEdit", BONE)
	t.set_color("font_placeholder_color", "LineEdit", Color(FROST, 0.7))
	t.set_color("caret_color", "LineEdit", LAMP)
	t.set_font_size("font_size", "LineEdit", fs(23))

	var track := StyleBoxFlat.new()
	track.bg_color = Color(1, 1, 1, 0.12)
	track.content_margin_top = 4
	track.content_margin_bottom = 4
	track.set_corner_radius_all(3)
	var filled := track.duplicate() as StyleBoxFlat
	filled.bg_color = LAMP
	t.set_stylebox("slider", "HSlider", track)
	t.set_stylebox("grabber_area", "HSlider", filled)
	t.set_stylebox("grabber_area_highlight", "HSlider", filled)
	var gear := PhotoArt.icon("gear")
	var knob := ImageTexture.create_from_image(_scaled_thumb(gear, 32))
	t.set_icon("grabber", "HSlider", knob)
	t.set_icon("grabber_highlight", "HSlider", knob)

	var bar := StyleBoxFlat.new()
	bar.bg_color = Color(EDGE, 0.0)
	var grab := StyleBoxFlat.new()
	grab.bg_color = Color(FROST, 0.35)
	grab.set_corner_radius_all(3)
	grab.content_margin_left = 3
	grab.content_margin_right = 3
	t.set_stylebox("scroll", "VScrollBar", bar)
	t.set_stylebox("grabber", "VScrollBar", grab)
	t.set_stylebox("grabber_highlight", "VScrollBar", grab)
	t.set_stylebox("grabber_pressed", "VScrollBar", grab)

	t.set_constant("h_separation", "HFlowContainer", 8)
	t.set_constant("v_separation", "HFlowContainer", 8)
	return t


static func _label(t: Theme, name: StringName, font: Font, size: int, col: Color, spacing: int) -> void:
	t.set_type_variation(name, "Label")
	t.set_font("font", name, font)
	t.set_font_size("font_size", name, fs(size))
	t.set_color("font_color", name, col)
	t.set_constant("line_spacing", name, spacing)


static func _box(bg: Color, border: Color, radius: int = 4, pad: int = 14) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	s.border_color = border
	s.set_border_width_all(1)
	s.set_corner_radius_all(radius)
	s.content_margin_left = pad + 2
	s.content_margin_right = pad + 2
	s.content_margin_top = pad
	s.content_margin_bottom = pad
	return s


static func _button(t: Theme, name: StringName, bg: Color, fg: Color, edge: Color, size: int, pad: int = 14) -> void:
	t.set_type_variation(name, "Button")
	var leather := name in [&"Secondary", &"Ghost", &"Danger", &"Icon", &"Blocked", &"ChipDead", &"ChipUpyr"]
	var surface := &"leather" if leather else &"wood"
	var shade := Color(bg.lightened(0.50), 0.89) if bg.a > 0.3 else Color(0.8, 0.78, 0.73, 0.86)
	if name in [&"Primary", &"RowOn", &"ChipYou"]:
		shade = Color(1.48, 1.27, 1.0)
	if name in [&"Danger", &"ChipUpyr"]:
		shade = Color(1.05, 0.66, 0.62)
	if name == &"Blocked":
		shade = Color(0.82, 0.79, 0.72, 0.72)
	var hover := Color(shade.r * 1.19, shade.g * 1.16, shade.b * 1.11, 1.0)
	var pressed := shade.darkened(0.24)
	t.set_stylebox("normal", name, PhotoArt.style(surface, shade, pad))
	t.set_stylebox("hover", name, PhotoArt.style(surface, hover, pad))
	t.set_stylebox("pressed", name, PhotoArt.style(surface, pressed, pad))
	t.set_stylebox("hover_pressed", name, PhotoArt.style(surface, pressed, pad))
	t.set_stylebox("disabled", name, PhotoArt.style(surface, Color(0.56, 0.57, 0.57, 0.64), pad))
	var focus_edge := edge.lerp(BONE, 0.42)
	focus_edge.a = 0.58
	var focus := _box(CLEAR, focus_edge, RADIUS, pad)
	focus.set_border_width_all(1)
	t.set_stylebox("focus", name, focus)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		t.set_color(state, name, fg)
	t.set_color("font_disabled_color", name, Color(fg, 0.4))
	t.set_font_size("font_size", name, fs(size))


static func _panel(t: Theme, name: StringName, bg: Color, edge: Color, pad: int = 14) -> void:
	t.set_type_variation(name, "PanelContainer")
	var surface := &"wood" if name in [&"Card", &"BubbleMine"] else &"leather"
	var shade := Color(0.96, 0.92, 0.87, bg.a)
	if name == &"BubbleMine":
		shade = Color(1.3, 1.10, 0.84, bg.a)
	elif name == &"Page":
		shade = Color(1.16, 1.00, 0.82, bg.a)
	t.set_stylebox("panel", name, PhotoArt.style(surface, Color(shade, lerpf(shade.a, 1.0, edge.a * 0.3)), pad))


static func _scaled_thumb(icon: AtlasTexture, dimension: int) -> Image:
	var image := icon.atlas.get_image().get_region(Rect2i(icon.region))
	image.resize(dimension, dimension, Image.INTERPOLATE_LANCZOS)
	return image
