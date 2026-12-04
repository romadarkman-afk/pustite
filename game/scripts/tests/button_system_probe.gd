extends Control
## Проверяет единую тему кнопок и сохраняет наглядный экран-памятку.

const STATE_NAMES: PackedStringArray = ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]
const SHOWCASE := [
	["Основная", "Продолжить", &"Primary"],
	["Вторичная", "Назад", &"Secondary"],
	["Контекстная", "Журнал", &"Context"],
	["Опасное действие", "Отказать", &"Danger"],
	["Кнопка со значком", "Настройки", &"Icon"],
	["Компактная", "Дальше", &"Compact"],
	["Заблокированная", "Скоро", &"Blocked"],
]

var checks := 0
var failures := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_showcase()


func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL ", label)


func run() -> void:
	var theme := ThemeFactory.build()
	var expected_heights := {
		&"Primary": 72, &"Secondary": 72, &"Context": 72, &"Danger": 72,
		&"Icon": ThemeFactory.ICON_TOUCH, &"Compact": ThemeFactory.COMPACT_TOUCH, &"Blocked": 72,
	}
	for role: StringName in ThemeFactory.BUTTON_ROLES:
		expect(theme.get_type_variation_base(role) == &"Button", "%s зарегистрирована как вариант общей кнопки" % role)
		expect(int(ThemeFactory.BUTTON_HEIGHTS[role]) == int(expected_heights[role]), "%s имеет общую высоту" % role)
		expect(theme.has_font("font", role) and theme.has_font_size("font_size", role), "%s использует общий шрифт" % role)
		expect(theme.has_color("font_color", role) and theme.has_color("font_disabled_color", role), "%s имеет цвета текста для обычного и отключённого состояния" % role)
		for state: String in STATE_NAMES:
			expect(theme.has_stylebox(state, role), "%s содержит состояние %s" % [role, state])
		var style := theme.get_stylebox("normal", role) as StyleBoxTexture
		expect(style != null and style.texture != null and style.texture.resource_path in PhotoArt.TEXTURES.values(), "%s использует общую игровую фактуру" % role)
		var button := W.button("Проверка", role)
		expect(is_equal_approx(button.custom_minimum_size.y, float(expected_heights[role])), "%s получает высоту через W.button" % role)
		expect(button.disabled == (role == &"Blocked"), "%s корректно блокирует нажатие" % role)

	expect(ThemeFactory.button_height(&"Ghost", 48) == 72, "старый тип Ghost сохраняет общую высоту вторичной кнопки")
	expect(ThemeFactory.button_height(&"Row", 48) == 72, "старый тип Row сохраняет общую высоту контекстной кнопки")
	expect(ThemeFactory.button_height(&"Quick", 48) == ThemeFactory.COMPACT_TOUCH, "старый тип Quick использует размер компактной кнопки")
	expect(ThemeFactory.button_height(&"Chip", 48) == ThemeFactory.CHIP_TOUCH, "плашки имени сохраняют отдельный размер")
	expect(ThemeFactory.button_sound(&"Primary") == &"ui_confirm", "основное действие получает звук подтверждения")
	expect(ThemeFactory.button_sound(&"Context") == &"ui_select", "контекстное действие получает звук выбора")
	expect(ThemeFactory.button_sound(&"Context", true) == &"ui_switch", "переключатель получает звук смены состояния")
	expect(ThemeFactory.button_sound(&"Blocked") == &"", "у заблокированного действия нет звука нажатия")

	var icon := W.icon_button("gear", "Настройки")
	expect(icon.custom_minimum_size == Vector2.ONE * ThemeFactory.ICON_TOUCH, "кнопка со значком квадратная и имеет общую зону нажатия")
	expect(icon.accessibility_name == "Настройки" and icon.tooltip_text == "Настройки", "у кнопки со значком есть подпись для доступности")
	expect(icon.find_child("ButtonIcon", true, false) != null, "кнопка со значком рисует символ из общего атласа")

	await get_tree().process_frame
	var output := ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			output = arg.substr(6)
	if not output.is_empty():
		if DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
		DirAccess.make_dir_recursive_absolute(output.get_base_dir())
		var saved := get_viewport().get_texture().get_image().save_png(output)
		expect(saved == OK, "наглядный экран кнопок сохранён")
	print("BUTTON_SYSTEM_CHECKS %d, FAILURES %d" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)


func _build_showcase() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = ThemeFactory.NIGHT
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	var card := W.panel(&"Sheet")
	card.name = "ButtonStyleCard"
	card.set_anchors_preset(Control.PRESET_CENTER)
	card.offset_left = -300
	card.offset_right = 300
	card.offset_top = -405
	card.offset_bottom = 405
	add_child(card)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 22)
	card.add_child(margin)
	var rows := W.vbox(9)
	margin.add_child(rows)
	var title := W.label("Общие правила кнопок", &"Title")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rows.add_child(title)
	for item: Array in SHOWCASE:
		var row := W.hbox(12)
		rows.add_child(row)
		var name := W.label(String(item[0]), &"Small")
		name.custom_minimum_size.x = 190
		name.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(name)
		var button: Button
		if item[2] == &"Icon":
			button = W.icon_button("gear", String(item[1]))
		else:
			button = W.button(String(item[1]), item[2])
		button.name = "Role_%s" % String(item[2])
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(button)
