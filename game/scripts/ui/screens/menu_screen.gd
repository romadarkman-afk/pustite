class_name MenuScreen
extends Screen


## Фоновые заставки главного меню. Две картинки держим в памяти для плавного перехода.
const MENU_ART: PackedStringArray = [
	"res://assets/scenes/menu_village_frost.webp",
	"res://assets/scenes/menu_ferry_frost.webp",
	"res://assets/scenes/menu_pines_frost.webp",
]
const ART_LIGHTS := [Vector2(0.91, 0.51), Vector2(0.94, 0.31), Vector2(0.42, 0.50)]

var difficulty: String = "easy"
var cfg: GameConfig
var _menu_art_nodes: Array[TextureRect] = []
var _menu_art_front := 0
var _menu_art_index := 0
var _menu_backdrop: Control
var _menu_snow: WeatherOverlay
var _mode_width_holder: Control
var _more_width_holder: Control
var _menu_logo: Control
var _menu_bottom_margin: Control
var _menu_buttons: Array[Button] = []
var _snow_material: ShaderMaterial
var _wood_snow: ShaderMaterial
var _inactive_wood: ShaderMaterial
var _frost: MenuFrost

const SETTLED_SNOW := """
shader_type canvas_item;
uniform float amount : hint_range(0.0, 1.0) = 0.0;
uniform bool plank = false;
uniform bool inactive = false;
varying vec4 tint;
void vertex() {
	tint = COLOR;
}
void fragment() {
	vec4 base = texture(TEXTURE, UV);
	float snow = 0.0;
	if (amount > 0.002 && base.a > 0.05) {
		float depth = (0.70 + 0.28 * sin(UV.x * 97.0) * cos(UV.x * 221.0)) * mix(0.015, 0.057, amount);
		float edge = max(0.0, base.a - texture(TEXTURE, vec2(UV.x, UV.y - depth)).a);
		float grain = 0.57 + 0.20 * sin(UV.x * 88.0) + 0.10 * cos(UV.x * 173.0);
		float top = (1.0 - smoothstep(depth * 0.4, depth + 0.018, UV.y)) * grain * float(plank);
		snow = clamp(max(edge, top) * amount, 0.0, 1.0);
	}
	float lamp = exp(-23.0 * pow(UV.x - 0.78, 2.0)) * (1.0 - smoothstep(0.0, 0.76, UV.y));
	vec3 surface = mix(base.rgb * (1.0 + lamp * 0.12), mix(vec3(0.67, 0.77, 0.89), vec3(0.89, 0.86, 0.78), lamp), snow);
	if (inactive) {
		surface = vec3(dot(surface, vec3(0.2126, 0.7152, 0.0722))) * vec3(0.96, 0.99, 1.0);
	}
	COLOR = vec4(surface, base.a) * tint;
}
"""

## Хлопья пересекают верхний контур букв и досок в координатах текущей раскладки.
class MenuFrost extends Control:
	static var _contours_by_path: Dictionary = {}
	const FLAKE_ATLAS: Texture2D = preload("res://assets/weather/snow_crystal_sheet_v2.png")
	var particle_count := 34
	var wind := 0.19
	var surfaces: Array[TextureRect] = []
	var contours: Dictionary = {}
	var flakes: Array[Vector4] = []
	var settled: Array[Vector4] = []
	var settled_frames: PackedInt32Array = PackedInt32Array()
	var settled_angles: PackedFloat32Array = PackedFloat32Array()
	var targets: Array[TextureRect] = []
	var time := 0.0

	func watch(surface: TextureRect) -> void:
		surfaces.append(surface)
		if contours.has(surface.texture):
			return
		var path := surface.texture.resource_path
		if _contours_by_path.has(path):
			contours[surface.texture] = _contours_by_path[path]
			return
		var pixels := surface.texture.get_image()
		if pixels.is_compressed():
			pixels.decompress()
		var edge := PackedFloat32Array()
		for column in range(96):
			var x := mini(int((column + 0.5) * pixels.get_width() / 96.0), pixels.get_width() - 1)
			var top := 1.0
			for y in range(pixels.get_height()):
				if pixels.get_pixel(x, y).a >= 0.45:
					top = float(y) / pixels.get_height()
					break
			edge.append(top)
		contours[surface.texture] = edge
		if not path.is_empty():
			_contours_by_path[path] = edge

	func _rect(surface: TextureRect) -> Rect2:
		var frame := Rect2(surface.global_position - global_position, surface.size)
		if surface.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED:
			var native := surface.texture.get_size()
			var fitted := native * minf(frame.size.x / native.x, frame.size.y / native.y)
			frame = Rect2(frame.get_center() - fitted * 0.5, fitted)
		return frame

	func _process(delta: float) -> void:
		if size.x <= 0.0 or size.y <= 0.0:
			return
		time += delta
		var frames: Array[Rect2] = []
		for surface: TextureRect in surfaces:
			frames.append(_rect(surface) if surface.is_visible_in_tree() else Rect2())
		while flakes.size() < particle_count:
			flakes.append(Vector4(randf() * size.x, randf() * size.y, randf_range(28.0, 74.0), randf_range(0.72, 1.65)))
		while flakes.size() > particle_count:
			flakes.pop_back()
		for i in range(settled.size() - 1, -1, -1):
			settled[i].w -= delta
			if settled[i].w <= 0.0:
				settled.remove_at(i)
				settled_frames.remove_at(i)
				settled_angles.remove_at(i)
				targets.remove_at(i)
		for i in range(flakes.size()):
			var f := flakes[i]
			var prior := f.y
			var gust := wind * 46.0 + sin(time * 0.43 + float(i) * 0.31) * 18.0 + sin(time * 0.91 + float(i)) * 5.0
			f.x = fposmod(f.x + gust * delta, size.x)
			f.y += f.z * delta
			if i % 3 == 0:
				for n in surfaces.size():
					var surface := surfaces[n]
					var frame := frames[n]
					if frame.size.x <= 0.0 or f.x < frame.position.x or f.x >= frame.end.x:
						continue
					var u := (f.x - frame.position.x) / frame.size.x
					var edge: PackedFloat32Array = contours[surface.texture]
					var top := edge[clampi(int(u * edge.size()), 0, edge.size() - 1)]
					var landing := frame.position.y + frame.size.y * top
					if top < 0.8 and prior < landing and f.y >= landing:
						settled.append(Vector4(u, top, f.w * 1.7, randf_range(3.5, 8.0)))
						settled_frames.append(randi_range(0, 15))
						settled_angles.append(randf_range(-0.45, 0.45))
						targets.append(surface)
						f.y = size.y + 10.0
						break
			if f.y > size.y + 6.0:
				f.y = randf_range(-44.0, -5.0)
				f.x = randf() * size.x
			flakes[i] = f
		queue_redraw()

	func _draw() -> void:
		for i in range(settled.size()):
			if not targets[i].is_visible_in_tree():
				continue
			var grain := settled[i]
			var frame := _rect(targets[i])
			var at := frame.position + Vector2(grain.x, grain.y) * frame.size
			var cell := FLAKE_ATLAS.get_width() / 4
			var cell_id := settled_frames[i]
			var source := Rect2i((cell_id % 4) * cell, (cell_id / 4) * cell, cell, cell)
			var diameter := grain.z * 2.0
			draw_set_transform(at, settled_angles[i], Vector2.ONE)
			draw_texture_rect_region(FLAKE_ATLAS,
				Rect2(Vector2(-diameter * 0.5, -diameter * 0.5), Vector2.ONE * diameter), source,
				Color(0.90, 0.96, 1.0, 0.82 * minf(1.0, grain.w)))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func screen_id() -> String:
	return "menu"


func field_ratio() -> float:
	return 0.0


func mood() -> Vector2:
	return Vector2(0.78, 1.2)


func ambience() -> StringName:
	return &"amb_night"


func ambience_volume_db() -> float:
	return -32.0


func music() -> StringName:
	return Sfx.menu_music()


func set_simplified_graphics(on: bool) -> void:
	if is_instance_valid(_frost):
		_frost.particle_count = 12 if on else 34
	if is_instance_valid(_menu_snow):
		_menu_snow.modulate.a = 0.42 if on else 0.62
		_menu_snow.apply({"active": true, "precip": Weather.Precip.SNOW,
			"power": 0.18 if on else 0.36, "wind": 0.19}, 0.78)


func build() -> void:
	_install_menu_art()
	var snow_shader := Shader.new()
	snow_shader.code = SETTLED_SNOW
	_snow_material = ShaderMaterial.new()
	_snow_material.shader = snow_shader
	_wood_snow = _snow_material.duplicate() as ShaderMaterial
	_wood_snow.set_shader_parameter("plank", true)
	_inactive_wood = _snow_material.duplicate() as ShaderMaterial
	_inactive_wood.set_shader_parameter("inactive", true)
	create_tween().tween_method(_snow_amount, 0.24, 0.89, 8.0)
	_frost = MenuFrost.new()
	_frost.particle_count = 12 if Save.simplified_graphics else 34
	_frost.name = "MenuForegroundSnow"
	_frost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frost.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_snow = WeatherOverlay.new()
	_menu_snow.name = "MenuSnow"
	_menu_snow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_snow.modulate.a = 0.62 if not Save.simplified_graphics else 0.42
	add_child(_menu_snow)
	move_child(_menu_snow, 0)
	_menu_snow.apply({"active": true, "precip": Weather.Precip.SNOW,
		"power": 0.36 if not Save.simplified_graphics else 0.18, "wind": 0.19}, 0.78)
	body.add_theme_constant_override("separation", 6)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.alignment = BoxContainer.ALIGNMENT_BEGIN
	var upper_space := Control.new()
	upper_space.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(upper_space)

	if ResourceLoader.exists(PhotoArt.LOGO_PATH):
		var logo := TextureRect.new()
		logo.name = "MenuTitle"
		_menu_logo = logo
		logo.texture = load(PhotoArt.LOGO_PATH) as Texture2D
		logo.material = _snow_material
		logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		logo.custom_minimum_size = Vector2(0, 178)
		logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
		logo.accessibility_name = L.t("game.title")
		body.add_child(logo)
		if _frost != null:
			_frost.watch(logo)
	else:
		var brand := W.label(L.t("game.title"), &"Title")
		brand.name = "MenuTitle"
		brand.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		brand.add_theme_font_size_override("font_size", ThemeFactory.fs(42))
		body.add_child(brand)
	var case_file := W.label(L.t("menu.case_file"), &"Speaker")
	case_file.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	case_file.add_theme_font_size_override("font_size", ThemeFactory.fs(15))
	case_file.add_theme_color_override("font_color", Color("ddc7a4"))
	body.add_child(case_file)

	var modes := GridContainer.new()
	modes.name = "ModeCards"
	modes.columns = 1
	modes.add_theme_constant_override("h_separation", 8)
	modes.add_theme_constant_override("v_separation", 8)
	modes.add_child(_mode_tile(L.t("menu.mode_campaign"), "",
		"Campaign", &"RowOn", Intent.OPEN_CAMPAIGN))
	modes.add_child(_mode_tile(L.t("menu.mode_solo"), "",
		"Start", &"RowOn", Intent.START_SOLO))
	modes.add_child(_mode_tile(L.t("menu.online"), L.t("camp.soon"),
		"Online", &"Row", &"", true))
	var more := _mode_tile(L.t("menu.more"), "", "More", &"Row", &"")
	more.pressed.connect(_open_more)
	modes.add_child(more)
	var mode_center := CenterContainer.new()
	mode_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(mode_center)
	mode_center.add_child(modes)
	_mode_width_holder = modes
	if not resized.is_connected(_size_menu_columns):
		resized.connect(_size_menu_columns)
	if not body.resized.is_connected(_size_menu_columns):
		body.resized.connect(_size_menu_columns)
	_size_menu_columns.call_deferred()

	footer.reparent(body, false)
	var shortcuts := W.hbox(10)
	shortcuts.alignment = BoxContainer.ALIGNMENT_CENTER
	shortcuts.name = "MenuShortcuts"
	shortcuts.add_child(_menu_shortcut("info", "HowToShortcut", L.t("menu.howto"), Intent.OPEN_HOWTO))
	shortcuts.add_child(_menu_shortcut("book", "BookShortcut", L.t("menu.book"), Intent.OPEN_BOOK))
	shortcuts.add_child(_menu_shortcut("gear", "Settings", L.t("settings.title"), Intent.OPEN_SETTINGS))
	footer.add_child(shortcuts)

	var footer_actions: Array[Button] = []
	var has_checkpoint := Game.has_day_checkpoint()
	if has_checkpoint or not Campaign.is_new():
		var chapter := Campaign.current()
		var resume := _footer_tile(L.t("ui.continue"), "Continue")
		resume.name = "Continue"
		resume.tooltip_text = L.t("menu.resume_day") if has_checkpoint else L.t("camp.continue", {"title": L.t("camp.%s.title" % chapter)})
		resume.add_theme_font_size_override("font_size", ThemeFactory.fs(13))
		var title_label := resume.find_child("TileTitle", true, false) as Label
		if title_label != null:
			title_label.add_theme_color_override("font_color", ThemeFactory.LAMP)
		resume.pressed.connect(func() -> void:
			if has_checkpoint:
				emit_intent(Intent.RESUME_DAY)
			else:
				emit_intent(Intent.PLAY_CHAPTER, {"id": chapter}))
		modes.add_child(resume)
		modes.move_child(resume, 0)
	var exit := _footer_tile(L.t("ui.exit"), "Exit")
	exit.name = "Exit"
	exit.add_theme_font_size_override("font_size", ThemeFactory.fs(13))
	exit.pressed.connect(func() -> void:
		var choice: int = await ActionSheet.ask(self, L.t("menu.exit_confirm"), PackedStringArray([L.t("ui.exit"), L.t("ui.back")]))
		if choice == 0:
			emit_intent(Intent.EXIT))
	footer_actions.append(exit)
	footer.add_child(W.fit_row(footer_actions))
	var bottom_margin := Control.new()
	bottom_margin.custom_minimum_size.y = 10.0
	bottom_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_bottom_margin = bottom_margin
	footer.add_child(bottom_margin)
	if _frost != null:
		add_child(_frost)
	_size_menu_columns.call_deferred()
	refresh(difficulty, cfg)


func _install_menu_art() -> void:
	if not is_instance_valid(Nav.ui) or MENU_ART.is_empty():
		return
	_menu_backdrop = Control.new()
	_menu_backdrop.name = "MenuBackdrop"
	_menu_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	Nav.ui.add_child(_menu_backdrop)
	Nav.ui.move_child(_menu_backdrop, 0)
	for i in range(2):
		var art := TextureRect.new()
		art.name = "MenuBackdrop%d" % i
		if i == 0:
			_set_shot(art, 0)
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		art.modulate.a = 1.0 if i == 0 else 0.0
		art.visible = i == 0
		_menu_backdrop.add_child(art)
		_menu_art_nodes.append(art)

	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.56, 1.0])
	gradient.colors = PackedColorArray([
		Color(ThemeFactory.NIGHT, 0.12),
		Color(ThemeFactory.NIGHT, 0.48),
		Color(ThemeFactory.NIGHT, 1.0),
	])
	var gradient_texture := GradientTexture2D.new()
	gradient_texture.gradient = gradient
	gradient_texture.fill_from = Vector2(0.0, 0.0)
	gradient_texture.fill_to = Vector2(0.0, 1.0)
	var shade := TextureRect.new()
	shade.name = "MenuBackdropShade"
	shade.texture = gradient_texture
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_backdrop.add_child(shade)

	var timer := Timer.new()
	timer.name = "MenuBackdropTimer"
	timer.wait_time = 12.0
	timer.autostart = true
	timer.timeout.connect(_advance_menu_art)
	add_child(timer)


func _exit_tree() -> void:
	if is_instance_valid(_menu_backdrop):
		_menu_backdrop.queue_free()


func _advance_menu_art() -> void:
	if _menu_art_nodes.size() != 2 or not is_inside_tree():
		return
	var back_index := 1 - _menu_art_front
	var incoming := _menu_art_nodes[back_index]
	var outgoing := _menu_art_nodes[_menu_art_front]
	_menu_art_index = (_menu_art_index + 1) % MENU_ART.size()
	_set_shot(incoming, _menu_art_index)
	incoming.visible = true
	incoming.modulate.a = 0.0
	incoming.pivot_offset = incoming.size * Vector2(0.54, 0.43)
	incoming.scale = Vector2.ONE
	_menu_backdrop.move_child(incoming, 1)
	var tween := create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(incoming, "modulate:a", 1.0, 2.35)
	tween.finished.connect(func() -> void:
		if not is_instance_valid(outgoing):
			return
		outgoing.visible = false
		outgoing.texture = null
		if not Save.simplified_graphics:
			create_tween().tween_property(incoming, "scale", Vector2.ONE * 1.028, 9.0).set_trans(Tween.TRANS_SINE)
		_menu_art_front = back_index)


func _set_shot(art: TextureRect, index: int) -> void:
	art.texture = load(MENU_ART[index]) as Texture2D
	if Save.simplified_graphics:
		return
	var motion := art.material as ShaderMaterial
	if motion == null:
		motion = ShaderMaterial.new()
		motion.shader = preload("res://shaders/menu_depth.gdshader")
		art.material = motion
	motion.set_shader_parameter("light_center", ART_LIGHTS[index])


func _open_more() -> void:
	var daily_label := L.t("daily.title") + " · " + Challenge.title(Challenge.rule_for(Challenge.today()))
	if Save.daily_last == Challenge.today():
		daily_label = L.t("daily.won" if Save.daily_won else "daily.lost") + " · " + L.t("daily.tomorrow")
	var options := PackedStringArray([
		daily_label, L.t("menu.howto"), L.t("menu.look"), L.t("menu.book"),
		L.t("settings.lang"), L.t("menu.change_name"),
	])
	var actions: Array[StringName] = [
		&"daily", Intent.OPEN_HOWTO, Intent.OPEN_WARDROBE, Intent.OPEN_BOOK, &"language", &"name",
	]
	var choice: int = await ActionSheet.ask(self, L.t("menu.more"), options, _more_tile)
	if choice < 0 or choice >= actions.size():
		return
	match actions[choice]:
		&"daily":
			emit_intent(Intent.DAILY)
		&"language":
			await get_tree().process_frame
			await _choose_language(self)
		&"name":
			emit_intent(Intent.SET_PLAYER_NAME)
		Intent.OPEN_HOWTO:
			emit_intent(Intent.OPEN_HOWTO)
		Intent.OPEN_WARDROBE:
			emit_intent(Intent.OPEN_WARDROBE)
		Intent.OPEN_BOOK:
			emit_intent(Intent.OPEN_BOOK)

func _size_menu_columns() -> void:
	var width := clampf(body.size.x * 0.96, 180.0, 600.0)
	if is_instance_valid(_mode_width_holder):
		_mode_width_holder.custom_minimum_size.x = width
	if is_instance_valid(_more_width_holder):
		_more_width_holder.custom_minimum_size.x = width
	# На низких экранах сначала уменьшаем пустые поля и логотип, сохраняя зоны нажатия.
	var room := clampf((size.y - 700.0) / 300.0, 0.0, 1.0) if size.y > 0.0 else 1.0
	if is_instance_valid(_menu_logo):
		_menu_logo.custom_minimum_size.y = lerpf(112.0, 178.0, room)
	if is_instance_valid(_menu_bottom_margin):
		_menu_bottom_margin.custom_minimum_size.y = lerpf(10.0, 27.0, room)
	for button: Button in _menu_buttons:
		if is_instance_valid(button):
			button.custom_minimum_size.y = lerpf(68.0, 82.0, room)


func _mode_tile(heading: String, detail: String, node_name: String, variation: StringName,
		action: StringName, disabled: bool = false) -> Button:
	var button := W.button("", variation, 48)
	button.name = node_name
	button.custom_minimum_size.y = 82.0
	_menu_buttons.append(button)
	var clear_style := StyleBoxEmpty.new()
	for state: StringName in [&"normal", &"hover", &"pressed", &"disabled"]:
		button.add_theme_stylebox_override(state, clear_style)
	var focus_ring := StyleBoxFlat.new()
	# Фокус обозначаем мягким светлым фоном: контрастная золотая рамка
	# на снежных заклёпках плакетки выглядела как четыре жёлтых артефакта.
	focus_ring.bg_color = Color(ThemeFactory.BONE, 0.10)
	focus_ring.border_color = Color.TRANSPARENT
	focus_ring.set_corner_radius_all(7)
	focus_ring.set_border_width_all(0)
	button.add_theme_stylebox_override(&"focus", focus_ring)
	var plaque := TextureRect.new()
	plaque.name = "Plaque"
	plaque.texture = load(PhotoArt.MENU_PATH) as Texture2D
	plaque.material = _wood_snow if not disabled else _inactive_wood
	plaque.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	plaque.stretch_mode = TextureRect.STRETCH_SCALE
	plaque.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plaque.modulate = Color(0.56, 0.56, 0.56, 0.8) if disabled else Color.WHITE
	button.add_child(plaque)
	plaque.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _frost != null and not disabled and node_name != "MoreOption":
		_frost.watch(plaque)
	if not disabled:
		button.mouse_entered.connect(func() -> void: _wood_motion(plaque, 1.006, Color(1.035, 1.02, 1.0)))
		button.mouse_exited.connect(func() -> void: _wood_motion(plaque, 1.0, Color.WHITE))
		button.focus_entered.connect(func() -> void: _wood_motion(plaque, 1.006, Color(1.035, 1.02, 1.0)))
		button.focus_exited.connect(func() -> void: _wood_motion(plaque, 1.0, Color.WHITE))
		button.button_down.connect(func() -> void: _wood_motion(plaque, 0.968, Color(0.78, 0.71, 0.60)))
		button.button_up.connect(func() -> void: _wood_motion(plaque, 1.0, Color.WHITE))
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.disabled = disabled
	button.tooltip_text = heading if detail.is_empty() else heading + " · " + detail
	button.accessibility_name = button.tooltip_text
	var text_box := W.vbox(1)
	text_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_box.alignment = BoxContainer.ALIGNMENT_CENTER
	text_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	text_box.offset_left = 9.0
	text_box.offset_right = -9.0
	var title_label := W.label(heading, &"Speaker")
	title_label.name = "TileTitle"
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.add_theme_font_size_override("font_size", ThemeFactory.fs(23))
	title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title_label.add_theme_color_override("font_color", Color("969491") if disabled else Color("f3deba"))
	title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_box.add_child(title_label)
	if not detail.is_empty():
		var detail_label := W.label(detail, &"Small")
		detail_label.name = "TileDetail"
		detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		detail_label.add_theme_font_size_override("font_size", ThemeFactory.fs(11))
		detail_label.add_theme_color_override("font_color", Color("969491") if disabled else ThemeFactory.BONE)
		detail_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		text_box.add_child(detail_label)
	button.add_child(text_box)
	if not disabled and action != &"":
		button.pressed.connect(func() -> void: emit_intent(action))
	return button


func _snow_amount(value: float) -> void:
	if _snow_material != null:
		_snow_material.set_shader_parameter("amount", value)
		_wood_snow.set_shader_parameter("amount", value)


func _more_tile(label: String) -> Button:
	var button := _footer_tile(label, "MoreOption")
	_menu_buttons.erase(button)
	button.custom_minimum_size.y = ThemeFactory.COMPACT_TOUCH + 6.0
	return button


func _wood_motion(plaque: TextureRect, amount: float, tint: Color) -> void:
	var old: Tween = plaque.get_meta("wood_motion", null) if plaque.has_meta("wood_motion") else null
	if old != null and old.is_running():
		old.kill()
	plaque.pivot_offset = plaque.size * 0.5
	var motion := plaque.create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	plaque.set_meta("wood_motion", motion)
	motion.tween_property(plaque, "scale", Vector2.ONE * amount, 0.10)
	motion.tween_property(plaque, "modulate", tint, 0.10)


## Нижние действия имеют ту же табличку; текст Button сохраняется для доступности и тестов.
func _footer_tile(label: String, node_name: String) -> Button:
	var b := _mode_tile(label, "", node_name, &"Row", &"")
	b.text = label
	for state: StringName in [&"font_color", &"font_hover_color", &"font_pressed_color", &"font_focus_color", &"font_hover_pressed_color"]:
		b.add_theme_color_override(state, Color(0, 0, 0, 0))
	return b


func _menu_shortcut(kind: String, node_name: String, label: String, action: StringName) -> Button:
	var b := W.icon_button(kind, label)
	b.name = node_name
	b.pressed.connect(func() -> void: emit_intent(action))
	return b


func _small_button(text: String, node_name: String) -> Button:
	var button := W.button(text, &"Compact", 42)
	button.name = node_name
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", ThemeFactory.fs(13))
	return button


## Испытание дня: правило сегодняшнего дня; сыграно — итог, серия и «новое завтра».
func daily_button() -> Button:
	var date := Challenge.today()
	var done := Save.daily_last == date
	var streak := Save.daily_streak_on(date)
	var txt := L.t("daily.title") + ": " + Challenge.title(Challenge.rule_for(date))
	if done:
		txt = L.t("daily.won" if Save.daily_won else "daily.lost") + ". " + L.t("daily.tomorrow")
	if streak > 0:
		txt += " · " + L.t("daily.streak", {"n": streak})
	var b := W.wrap(W.button(txt, &"RowOn" if not done else &"Row", 44))
	b.name = "Daily"
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.add_theme_font_size_override("font_size", ThemeFactory.fs(13))
	b.disabled = done
	b.pressed.connect(func() -> void: emit_intent(Intent.DAILY))
	return b


## Кнопка языка: название на самом языке, чтобы его нашёл тот, кто не читает текущий.
static func lang_button(s: Screen) -> Button:
	var b := W.button(String(L.NATIVE.get(L.code, L.code)), &"Row", 42)
	b.name = "Lang"
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	b.add_theme_font_size_override("font_size", ThemeFactory.fs(13))
	b.pressed.connect(func() -> void: _choose_language(s))
	return b


static func _choose_language(s: Screen) -> void:
	var names := PackedStringArray()
	for c: String in L.LANGS:
		names.append(String(L.NATIVE[c]))
	var i: int = await ActionSheet.ask(s, L.t("lang.pick"), names)
	if i >= 0 and i < L.LANGS.size() and L.LANGS[i] != L.code:
		s.emit_intent(Intent.SET_LANG, {"code": L.LANGS[i]})


func refresh(d: String, c: GameConfig) -> void:
	difficulty = d
	cfg = c
	var name_button := find_child("PlayerName", true, false) as Button
	if name_button != null:
		name_button.text = SocialContent.player_name_label(Save.player_display_name())
