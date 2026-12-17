class_name DoorInspection
extends Control

var _hold: StringName


func show_visitor(from: VillagerFigure, porch: Texture2D, outdoors: Dictionary, who: String, clue: String) -> void:
	name = "DoorInspection"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 25
	mouse_filter = Control.MOUSE_FILTER_STOP
	_hold = StringName("inspect_visitor_%d" % get_instance_id())
	Game.hold(_hold)

	var shade := ColorRect.new()
	shade.color = Color("101317")
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.offset_left = -256.0
	shade.offset_top = -256.0
	shade.offset_right = 256.0
	shade.offset_bottom = 256.0
	add_child(shade)

	var stack := W.vbox(10)
	stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stack.offset_left = 10.0
	stack.offset_top = 8.0
	stack.offset_right = -10.0
	stack.offset_bottom = -8.0
	add_child(stack)
	var head := W.hbox(10)
	var nameplate := W.label(who, &"Title")
	nameplate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(nameplate)
	var menu := W.button(L.t("ui.menu"), &"Compact")
	menu.name = "InspectionMenu"
	menu.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	menu.custom_minimum_size.x = maxf(ThemeFactory.TOUCH, W.button_need(menu))
	menu.pressed.connect(func() -> void: Nav.confirm_menu(get_parent() as Screen, self))
	head.add_child(menu)
	stack.add_child(head)

	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", PhotoArt.style(&"wood", Color(0.82, 0.81, 0.77), 10.0))
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(frame)
	var opening := Control.new()
	opening.name = "DoorOpening"
	opening.clip_contents = true
	frame.add_child(opening)
	var back := TextureRect.new()
	back.texture = porch
	back.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	back.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	opening.add_child(back)
	var weather := WeatherOverlay.new()
	weather.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	weather.apply(outdoors, 1.0)
	opening.add_child(weather)
	var visitor := VillagerFigure.new()
	visitor.door_portrait = true
	visitor.door_tell = from.door_tell
	visitor.setup(from.who, from.look, false)
	visitor.sprite_id = from.sprite_id
	visitor.modulate = from.modulate.lightened(0.13)
	visitor.modulate.a *= (from.get_parent() as CanvasItem).modulate.a
	opening.add_child(visitor)
	visitor.tag.hide()
	visitor.set_cold(true)
	var fit := func() -> void:
		var height := minf(opening.size.y * 0.83, opening.size.x * 1.42)
		visitor.scale = Vector2.ONE * (height / maxf(1.0, visitor.rendered_height()))
		visitor.position = opening.size * Vector2(0.50, 0.92)
	opening.resized.connect(fit)
	fit.call_deferred()

	var note := W.panel(&"Card")
	note.add_child(W.label(clue, &"Body"))
	stack.add_child(note)
	var close := W.button(L.t("ui.back"))
	close.name = "CloseInspection"
	close.pressed.connect(queue_free)
	stack.add_child(close)
	close.call_deferred("grab_focus")


func back() -> void:
	var dialog := get_node_or_null("ActionSheet") as ActionSheet
	if dialog != null:
		dialog.close(-1)
	else:
		queue_free()


func _exit_tree() -> void:
	if _hold != &"":
		Game.release(_hold)
