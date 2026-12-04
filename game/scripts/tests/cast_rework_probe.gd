extends Node
## Поле, рабочие инструменты и каталог гардероба в той же сцене, что в обычной партии.

const RESIDENT_TURN := Vector2(0, -52)
const RESIDENT_RUN_END := Vector2(42, -52)

var _failed := 0
var _checked := 0
var _screens := ""
var _prefix := ""


func _ready() -> void:
	run.call_deferred()


func _check(ok: bool, message: String) -> void:
	_checked += 1
	if not ok:
		_failed += 1
		print("FAIL ", message)


func _time(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _screen(name: String) -> void:
	if not _screens.is_empty() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var source := get_viewport().get_texture().get_image()
		_check(source.save_png(_screens.path_join(_prefix + name + ".png")) == OK, "capture " + name)


func _resident_screen(actor: VillagerFigure, name: String) -> void:
	if _screens.is_empty() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var source := get_viewport().get_texture().get_image()
	var ground := actor.get_global_transform_with_canvas().origin
	var lengths := actor.body.get_global_transform_with_canvas().get_scale().abs()
	var height := actor._rig_dimensions.y * lengths.y
	var crop_size := Vector2i(ceili(height * 1.36), ceili(height * 1.42))
	var top := Vector2i((ground - Vector2(float(crop_size.x) * 0.5, height * 1.12)).round())
	var crop := Rect2i(top, crop_size).intersection(Rect2i(Vector2i.ZERO, source.get_size()))
	_check(crop.has_area() and source.get_region(crop).save_png(_screens.path_join(name + ".png")) == OK, "capture resident " + name)


func _check_assets() -> void:
	var ids := Array(range(1, 17)) + [201, 202, 203, 204, 205, VillagerFigure.HERO_M, VillagerFigure.HERO_F]
	for id: int in ids:
		for angle: FolkMotion.View in [FolkMotion.View.SIDE, FolkMotion.View.REAR]:
			var tex := VillagerFigure.directional_tex(id, angle)
			_check(tex != null and tex.get_height() > 240 and tex.get_width() > 50,
				"loaded profile/rear: %d %d" % [id, angle])
	for angle: FolkMotion.View in VillagerFigure.GAIT_BY_VIEW:
		for id: int in VillagerFigure.GAIT_BY_VIEW[angle]:
			var first := VillagerFigure.gait_tex(id, angle, 0)
			for frame in VillagerFigure.GAIT_FRAMES:
				var image := VillagerFigure.gait_tex(id, angle, frame)
				_check(first != null and image != null and image.get_size() == first.get_size(),
					"common pivot and dimensions per gait frame: %d %d %d" % [id, angle, frame])
	for id: int in [VillagerFigure.HERO_M, VillagerFigure.HERO_F]:
		for hat: String in VillagerFigure.HERO_HAT_IDS:
			for angle: FolkMotion.View in [FolkMotion.View.SIDE, FolkMotion.View.REAR]:
				_check(VillagerFigure.directional_tex(id, angle, hat) != null,
					"selected hat retains same look after turn: %d %s %d" % [id, hat, angle])
		var front := VillagerFigure.directional_tex(id, FolkMotion.View.FRONT)
		_check(front != null and VillagerFigure.lantern_rect(front).has_area(),
			"front face and lantern loaded: %d" % id)


func _camera_clear_point(view: VillageView, fit_turn: bool = false) -> Vector2:
	var land := view.crowd.navigation()
	var desired := view.def.square_center
	var best := Vector2.INF
	for oy: int in range(-100, 151, 12):
		for ox: int in range(-150, 151, 12):
			var p := desired + Vector2(ox, oy)
			if p.distance_squared_to(desired) >= best.distance_squared_to(desired) or not land.is_walkable(p):
				continue
			if fit_turn and not land.segment_clear(p + RESIDENT_TURN, p + RESIDENT_RUN_END):
				continue
			if [Vector2(64, 0), Vector2(-64, 0), Vector2(0, 62), Vector2(0, -62)].all(
				func(shift: Vector2) -> bool: return land.segment_clear(p, p + shift)):
				best = p
	return best


func _move(view: VillageView, actor: VillagerFigure, origin: Vector2, shift: Vector2, suffix: String) -> void:
	actor.restore_alive(origin)
	await _time(0.09)
	if not actor.walk_to(origin + shift):
		_check(false, "walk has valid route " + suffix)
		return
	await _time(0.21)
	var path := actor._door_rig.texture.resource_path
	var profile_clip := suffix == "side" and path.begins_with(VillagerFigure.GAIT_SPRITES)
	_check(actor.state == VillagerFigure.State.RUN and (path.ends_with(suffix + ".png") or profile_clip),
		"actual texture while facing %s: %s, state %s" % [suffix, path, actor.state])
	var top := (actor.body.get_global_transform_with_canvas() * Vector2(0.0, -actor._rig_dimensions.y)).y
	_check(actor.marker_rect_global().end.y < top - 4.0, "highlight remains above the head at this zoom")
	await _screen("walk-" + suffix + ("-left" if shift.x < 0.0 else ""))
	var previous := Vector2.INF
	var previous_leg := -1
	var previous_phase := 0.0
	var previous_root := Vector2.INF
	var previous_direction := Vector2.ZERO
	var samples := 0
	var slip := 0.0
	var frames_seen := {}
	for frame: int in range(18):
		await get_tree().process_frame
		if actor.state != VillagerFigure.State.RUN or actor._walk_weight < 0.999:
			previous_leg = -1
			continue
		if profile_clip:
			frames_seen[actor._door_rig.texture.resource_path] = true
		var left_supports := actor._walk < 0.5
		var leg := 0 if left_supports else 1
		var applied: Vector4 = actor._rig_mat.get_shader_parameter("foot_travel")
		var shader_gait := float(actor._rig_mat.get_shader_parameter("rig_gait"))
		# Side hero clips contain their own feet animation. The procedural shader's foot_travel is disabled for those frames.
		if shader_gait > 0.5:
			var support := Vector2(applied.x, applied.y) if left_supports else Vector2(applied.z, applied.w)
			var anchor := actor.position + support * Vector2(actor._face, 1.0)
			var phase_step := fposmod(actor._walk - previous_phase, 1.0)
			var root_step := actor.position.distance_to(previous_root)
			var same_heading := previous_direction.dot(actor._gait_dir) > 0.99
			# Skip pairs across an OS/render stall or turn. They can span a complete footfall and do not measure foot slip.
			if leg == previous_leg and phase_step <= 0.18 and root_step <= 6.0 and same_heading:
				samples += 1
				slip = maxf(slip, previous.distance_to(anchor))
			previous = anchor
			previous_leg = leg
			previous_phase = actor._walk
			previous_root = actor.position
			previous_direction = actor._gait_dir
		else:
			previous_leg = -1
	if profile_clip:
		_check(frames_seen.size() >= 4, "real texture animation, %d different gait frames drawn" % frames_seen.size())
	else:
			_check(samples >= 2 and slip < 1.5,
			"world-space support along %s, drift %.3f, %d stable pairs" % [suffix, slip, samples])
	print("FOOT ", suffix, " vector=", shift, " samples=", samples, " drift=", slip)
	await _time(0.29)
	_check(actor.position.distance_to(origin + shift) < 0.3 and actor.state == VillagerFigure.State.IDLE,
		"arrives with correct footpoint " + suffix)
	_check(actor._walk_weight < 0.02 and view.crowd.navigation().is_walkable(actor.position),
		"settled weight and stand point " + suffix)


func _work(figure: VillagerFigure) -> void:
	for tool: String in ["bucket", "axe", "can", "oar", "chalk"]:
		figure.set_working(true, tool)
		await _time(0.18)
		_check(figure._work_item.visible and figure._work_item.texture.resource_path.ends_with("tool_" + tool + ".png"),
			"work prop visible " + tool)
		var prop_image := figure._work_item.texture.get_image()
		var grip_uv: Vector2 = VillagerFigure.WORK_PROP_GRIPS[tool]
		var grip_px := Vector2i(roundi(grip_uv.x * float(prop_image.get_width() - 1)),
			roundi(grip_uv.y * float(prop_image.get_height() - 1)))
		var grip_touches_art := false
		for y in range(maxi(0, grip_px.y - 3), mini(prop_image.get_height(), grip_px.y + 4)):
			for x in range(maxi(0, grip_px.x - 3), mini(prop_image.get_width(), grip_px.x + 4)):
				if prop_image.get_pixel(x, y).a > 0.5:
					grip_touches_art = true
					break
			if grip_touches_art:
				break
		_check(grip_touches_art, "hand grip touches the visible tool " + tool)
		_check(figure._grip_overlay.visible and not figure._grip_overlay.polygons.is_empty()
			and figure._grip_overlay.texture == figure._door_rig.texture,
			"textured hand follows the prop and draws over its grip " + tool)
		var before := figure._work_item.position
		await _time(0.25)
		_check(figure.position == figure._last_position and before.distance_to(figure._work_item.position) > 0.2,
			"hand moves without shifting the feet " + tool)
		await _resident_screen(figure, "tool-" + tool)
		await _time(0.23)
	figure.set_working(false)
	await _time(0.16)
	_check(not figure._work_item.visible, "tool clears after work")


func _wardrobe() -> void:
	Nav.show_menu()
	await _time(0.22)
	Nav.show_wardrobe()
	await _time(0.42)
	var wardrobe := Nav.host.current as WardrobeScreen
	_check(wardrobe != null, "normal menu opens wardrobe")
	if wardrobe == null:
		return
	for kind: String in ["lantern", "hat", "brooch"]:
		var tab := wardrobe.find_child("tab_" + kind, true, false) as Button
		tab.pressed.emit()
		await _time(0.33)
		var grid := wardrobe.find_child("Grid_" + kind, true, false) as GridContainer
		var drawn := 0
		if grid != null:
			for item: Button in grid.get_children():
				if item.icon != null:
					drawn += 1
		_check(drawn == (3 if kind == "brooch" else 6), "photographic wardrobe icons " + kind)
		await _screen("wardrobe-" + kind)


func _resident_cases(view: VillageView, origin: Vector2) -> void:
	var crowd := view.crowd
	var bot: VillagerFigure
	for id: int in crowd.figures:
		if id != 0:
			bot = crowd.figures[id]
			break
	_check(bot != null, "resident on the actual field")
	if bot == null:
		return
	view.follow = null
	view.frame_to(view._field, view._vp_w, 0.0, 1.38, origin.x)
	var old_sprite := bot.sprite_id
	var old_spot := bot.position
	var cases := [
		["lida-slow", 12, 1.82, Vector2(-60, 0), [Vector2(61, 0)]],
		["elder-walk", 5, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["lida-rear", 12, 1.04, Vector2(0, 40), [Vector2(0, -56)]],
		["soldier-run-turn", 201, 1.02, Vector2(-58, 0), [Vector2.ZERO, RESIDENT_TURN, RESIDENT_RUN_END]],
		["soldier-walk", 201, 1.21, Vector2(-58, 0), [Vector2(62, 0)]],
	]
	for test: Array in cases:
		var title := String(test[0])
		var start := origin + Vector2(test[3])
		var path := PackedVector2Array()
		for offset: Vector2 in test[4]:
			path.append(origin + offset)
		var nav := crowd.navigation()
		var clear := true
		var prior := start
		for target: Vector2 in path:
			clear = clear and nav.segment_clear(prior, target)
			prior = target
		_check(clear, title + " route lies on walkable ground")
		if not clear:
			continue
		bot.restore_alive(start)
		bot.set_sprite(int(test[1]))
		bot.fidgets_on = false
		bot._walk = 0.0
		await _time(0.10)
		await _resident_screen(bot, title + "-still")
		_check(bot._move_path(path, float(test[2]), 0.0, Callable()), title + " moves with the normal resident motor")
		var view_order := PackedInt32Array()
		var seen := {}
		var gait_seen := {}
		var time := 0.0
		var captures := 0
		var starting_view := bot._view
		var anticipation_seen := false
		var sample_start_usec := Time.get_ticks_usec()
		var route_time := FolkMotion.route_duration(bot._path_length(path), float(test[2]))
		var turn_budget := FolkMotion.TURN_SETTLE_SECONDS * float(path.size())
		var sample_deadline := route_time + turn_budget + 0.30
		prior = start
		while time < sample_deadline:
			await get_tree().process_frame
			time = float(Time.get_ticks_usec() - sample_start_usec) / 1000000.0
			var displacement := bot.position - prior
			prior = bot.position
			if bot._view == starting_view and absf(bot.turn) >= 0.45:
				anticipation_seen = true
			if displacement.length_squared() > 0.04:
				if view_order.is_empty() or view_order[-1] != bot._view:
					view_order.append(bot._view)
				var texture := bot._door_rig.texture.resource_path
				seen[texture] = true
				if texture.begins_with(VillagerFigure.GAIT_SPRITES):
					gait_seen[texture] = true
			if captures < 7 and time >= 0.10 + float(captures) * float(test[2]) / 8.0:
				await _resident_screen(bot, title + "-%d" % captures)
				captures += 1
		_check(bot.position.distance_to(path[-1]) < 0.4 and bot.state == VillagerFigure.State.IDLE, title + " stops on target")
		_check(bot._route_speed > 0.0 and bot._route_speed <= FolkMotion.MAX_TRAVEL_SPEED + 0.1,
			title + " route speed stays within the scene scale")
		_check(gait_seen.is_empty() if title == "soldier-walk" else gait_seen.size() >= 4, title + " renders its expected gait")
		print("RESIDENT ", title, " route_speed=", snappedf(bot._route_speed, 0.1), " directions=", view_order,
			" route_time=", snappedf(route_time, 0.01), " deadline=", snappedf(sample_deadline, 0.01),
			" textures=", seen.size(), " photo_frames=", gait_seen.size())
		if title == "soldier-run-turn":
			_check(view_order == PackedInt32Array([FolkMotion.View.SIDE, FolkMotion.View.REAR, FolkMotion.View.SIDE]),
				"soldier turns at both corners on a fast path")
			_check(anticipation_seen,
				"soldier turns their head toward the next route before the body changes direction")
		await _time(0.16)
		await _resident_screen(bot, title + "-end")
	bot.restore_alive(old_spot)
	bot.set_sprite(old_sprite)


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		_screens = args[-1] if args[-1] != "npc" else ""
	L.use("ru")
	Save.set_comics(false, true)
	Save.howto_seen = true
	Juice.instant = true
	Nav.start()
	var resident_only := args.has("npc")
	if not resident_only:
		_check_assets()
		await _wardrobe()
	Game.start(Campaign.config("a1c2"), "", Campaign.chapter("a1c2"))
	await _time(0.24)
	for i in range(8):
		if Game.m.phase != Match.Phase.PROLOGUE:
			break
		Game.proceed()
		await _time(0.19)
	_check(Nav.host.current is DayScreen, "loaded a playable Fog scene")
	Game.hold(&"qa_cast")
	Juice.instant = false
	await _time(0.45)
	var view := Nav.village
	view.crowd.day_life = false
	var player: VillagerFigure = view.crowd.figures[0]
	var origin := _camera_clear_point(view, resident_only)
	_check(origin.is_finite(), "ground with room to walk in four directions")
	if origin.is_finite() and resident_only:
		await _resident_cases(view, origin)
	elif origin.is_finite():
		for step: Array in [[Vector2(64, 0), "side"], [Vector2(-64, 0), "side"],
			[Vector2(0, -62), "rear"], [Vector2(0, 62), "front"]]:
			await _move(view, player, origin, step[0], step[1])
		await _work(player)
		_prefix = "female-"
		player.set_sprite(VillagerFigure.HERO_F)
		player.set_lantern("classic")
		await _move(view, player, origin, Vector2(64, 0), "side")
		await _move(view, player, origin, Vector2(0, -62), "rear")
	Game.release(&"qa_cast")
	print("CAST_REWORK_CHECKS %d, FAILURES %d" % [_checked, _failed])
	get_tree().quit(0 if _failed == 0 else 1)
