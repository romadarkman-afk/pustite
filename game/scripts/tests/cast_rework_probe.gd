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
	_check(FolkMotion.facing_side(Vector2(0.08, 1.0), FolkMotion.View.FRONT, -1.0) == -1.0,
		"small lateral offset keeps the front-facing resident orientation")
	_check(FolkMotion.facing_side(Vector2(-0.08, -1.0), FolkMotion.View.REAR, 1.0) == 1.0,
		"small lateral offset keeps the rear-facing resident orientation")
	_check(FolkMotion.facing_side(Vector2.LEFT, FolkMotion.View.SIDE, 1.0) == -1.0,
		"leftward side route turns the resident left")
	_check(FolkMotion.facing_side(Vector2.RIGHT, FolkMotion.View.SIDE, -1.0) == 1.0,
		"rightward side route turns the resident right")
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
	var active_texture := actor._active_texture()
	var path := active_texture.resource_path if active_texture != null else ""
	var profile_clip := VillagerFigure._has_gait(actor.sprite_id, actor._view)
	var gait_texture := VillagerFigure.gait_tex(actor.sprite_id, actor._view, actor._gait_frame) if actor._gait_frame >= 0 else null
	_check(actor.state == VillagerFigure.State.RUN and (path.ends_with(suffix + ".png") or (profile_clip and gait_texture != null)),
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
		if profile_clip and VillagerFigure.gait_tex(actor.sprite_id, actor._view, actor._gait_frame) != null:
			frames_seen[actor._gait_frame] = true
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
	for frame in range(60):
		if actor.state == VillagerFigure.State.IDLE and actor._walk_weight < 0.02:
			break
		await get_tree().process_frame
	_check(actor.position.distance_to(origin + shift) < 0.3 and actor.state == VillagerFigure.State.IDLE,
		"arrives with correct footpoint " + suffix)
	var settled_weight := actor._walk_weight < 0.02
	var walkable_stand := view.crowd.navigation().is_walkable(actor.position)
	if not settled_weight or not walkable_stand:
		print("SETTLE_DIAG ", suffix, " walk_weight=", actor._walk_weight, " state=", actor.state,
			" position=", actor.position, " walkable=", walkable_stand)
	_check(settled_weight, "settled walk animation weight " + suffix)
	_check(walkable_stand, "stand point remains walkable " + suffix)


func _work(figure: VillagerFigure) -> void:
	for tool: String in ["bucket", "axe", "can", "oar", "chalk"]:
		figure.set_working(true, tool)
		await _time(0.18)
		if tool == "oar":
			_check(figure._fishing_rod.visible and figure._grip_overlay.visible and not figure._work_item.visible,
				"fishing uses the rod drawn from the hand instead of the oar sprite")
			await _resident_screen(figure, "tool-" + tool)
			continue
		if tool in ["bucket", "axe"]:
			var rig := figure._field_work
			_check(rig.visible and rig._item != null and rig._item.resource_path.ends_with("tool_" + tool + ".png"),
				"rigid work prop visible " + tool)
			var before := rig._item_at
			await _time(0.25)
			_check(before.distance_to(rig._item_at) > 0.2 and figure.position == figure._last_position,
				"rigid work moves the prop and keeps feet planted " + tool)
			for arm: PackedVector2Array in [rig._near_arm, rig._far_arm]:
				_check(is_equal_approx(arm[0].distance_to(arm[1]), rig._size.y * FieldWorkRig.UPPER_ARM)
					and is_equal_approx(arm[1].distance_to(arm[2]), rig._size.y * FieldWorkRig.LOWER_ARM),
					"upper arm and forearm keep their lengths " + tool)
			await _resident_screen(figure, "tool-" + tool)
			continue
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
		var body_before := figure._rig_body_motion
		await _time(0.25)
		_check(figure.position == figure._last_position and before.distance_to(figure._work_item.position) > 0.2,
			"hand moves without shifting the feet " + tool)
		_check((figure._rig_body_motion - body_before).length() > 0.1,
			"torso responds to the work phase " + tool)
		await _resident_screen(figure, "tool-" + tool)
		await _time(0.23)
	figure.set_working(false)
	await _time(0.16)
	_check(not figure._work_item.visible and not figure._fishing_rod.visible and not figure._field_work.visible, "tool clears after work")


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


func _resident_cases(view: VillageView, origin: Vector2, route_filter: String = "") -> void:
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
	var old_hero_hat := bot.hero_hat_id
	var old_spot := bot.position
	var cases := [
		["woman-walk", 1, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["f3-photo-walk", 3, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["f4-photo-walk", 4, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["f7-photo-walk", 7, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["f8-photo-walk", 8, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["f8-front-walk", 8, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["f7-front-walk", 7, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["f9-photo-walk", 9, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["f9-front-walk", 9, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["f10-front-walk", 10, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["f11-front-walk", 11, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["f1-front-walk", 1, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["f4-front-walk", 4, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["f12-front-walk", 12, 1.82, Vector2(0, -40), [Vector2(0, 56)]],
		["f2-front-walk", 2, 1.82, Vector2(0, -40), [Vector2(0, 56)]],
		["f5-front-walk", 5, 1.82, Vector2(0, -40), [Vector2(0, 56)]],
		["f3-front-walk", 3, 1.82, Vector2(0, -40), [Vector2(0, 56)]],
		["f6-front-walk", 6, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["f10-photo-walk", 10, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["f11-photo-walk", 11, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["f13-photo-walk", 13, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["f13-front-walk", 13, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["f14-front-walk", 14, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["f15-front-walk", 15, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["f16-front-walk", 16, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["f15-rear-walk", 15, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["f16-rear-walk", 16, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["f1-rear-walk", 1, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["f2-rear-walk", 2, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["f3-rear-walk", 3, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["f4-rear-walk", 4, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["f5-rear-walk", 5, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["f6-rear-walk", 6, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["f7-rear-walk", 7, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["f8-rear-walk", 8, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["f9-rear-walk", 9, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["f10-rear-walk", 10, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["f11-rear-walk", 11, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["f13-rear-walk", 13, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["f14-rear-walk", 14, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["f6-photo-walk", 6, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["merchant-walk", 203, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["merchant-front-walk", 203, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["merchant-rear-walk", 203, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["worker-walk", 204, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["worker-front-walk", 204, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["worker-rear-walk", 204, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["widow-walk", 202, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["widow-front-walk", 202, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["widow-rear-walk", 202, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["clerk-walk", 205, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["clerk-front-walk", 205, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["clerk-rear-walk", 205, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["f14-photo-walk", 14, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["f2-photo-walk", 2, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["lida-slow", 12, 1.82, Vector2(-60, 0), [Vector2(61, 0)]],
		["elder-walk", 5, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["f16-photo-walk", 16, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["f15-photo-walk", 15, 1.48, Vector2(59, 0), [Vector2(-61, 0)]],
		["lida-rear", 12, 1.04, Vector2(0, 40), [Vector2(0, -56)]],
		["f12-rear-walk", 12, 1.04, Vector2(0, 40), [Vector2(0, -56)]],
		["soldier-run-turn", 201, 1.02, Vector2(-58, 0), [Vector2.ZERO, RESIDENT_TURN, RESIDENT_RUN_END]],
		["soldier-walk", 201, 1.21, Vector2(-58, 0), [Vector2(62, 0)]],
		["soldier-front-walk", 201, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["soldier-rear-walk", 201, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["hero-m-front-walk", VillagerFigure.HERO_M, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["hero-m-rear-walk", VillagerFigure.HERO_M, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["hero-f-front-walk", VillagerFigure.HERO_F, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["hero-f-rear-walk", VillagerFigure.HERO_F, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
		["hero-m-beret-front-walk", VillagerFigure.HERO_M, 1.48, Vector2(0, -40), [Vector2(0, 56)]],
		["hero-m-beret-rear-walk", VillagerFigure.HERO_M, 1.48, Vector2(0, 40), [Vector2(0, -56)]],
	]
	for test: Array in cases:
		var title := String(test[0])
		if not route_filter.is_empty() and title != route_filter:
			continue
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
		bot.set_hero_hat("beret" if title.contains("-beret-") else "own")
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
		var route_speed := bot._route_speed
		var arrival_time := -1.0
		var anticipation_seen := false
		var turn_blend_frames := 0
		var sample_start_usec := Time.get_ticks_usec()
		var route_time := FolkMotion.route_duration(bot._path_length(path), float(test[2]))
		var sample_deadline := route_time + 0.30
		prior = start
		while time < sample_deadline:
			await get_tree().process_frame
			time = float(Time.get_ticks_usec() - sample_start_usec) / 1000000.0
			if bot._turn_from_texture != null and bot._turn_blend > 0.0 and bot._turn_blend < 1.0:
				turn_blend_frames += 1
			var displacement := bot.position - prior
			prior = bot.position
			if displacement.length_squared() > 0.04 and absf(bot.turn) >= 0.45:
				anticipation_seen = true
			if arrival_time < 0.0 and not bot._route_active:
				arrival_time = time
			if displacement.length_squared() > 0.04:
				if view_order.is_empty() or view_order[-1] != bot._view:
					view_order.append(bot._view)
				var texture := bot._active_texture()
				var texture_path := texture.resource_path if texture != null else ""
				seen[texture_path] = true
				if bot._gait_frame >= 0 and VillagerFigure.gait_tex(bot.sprite_id, bot._view, bot._gait_frame) != null:
					gait_seen[bot._gait_frame] = true
			if captures < 7 and time >= 0.10 + float(captures) * float(test[2]) / 8.0:
				await _resident_screen(bot, title + "-%d" % captures)
				captures += 1
		_check(bot.position.distance_to(path[-1]) < 0.4 and bot.state == VillagerFigure.State.IDLE, title + " stops on target")
		_check(route_speed > 0.0 and route_speed <= FolkMotion.MAX_TRAVEL_SPEED + 0.1,
			title + " route speed stays within the scene scale")
		if title.contains("-beret-"):
			_check(gait_seen.is_empty(), title + " draws the whole costume without mesh deformation")
			var costume_texture_seen := false
			for texture_path: String in seen:
				costume_texture_seen = costume_texture_seen or texture_path.contains("hero_m_beret")
			_check(costume_texture_seen, title + " keeps the selected costume while moving")
		elif title in ["merchant-walk", "worker-walk", "widow-walk", "clerk-walk",
			"merchant-front-walk", "worker-front-walk", "widow-front-walk", "clerk-front-walk", "soldier-front-walk",
			"merchant-rear-walk", "worker-rear-walk", "widow-rear-walk", "clerk-rear-walk", "soldier-rear-walk",
			"hero-m-front-walk", "hero-m-rear-walk", "hero-f-front-walk", "hero-f-rear-walk"]:
			_check(gait_seen.size() == VillagerFigure.GAIT_FRAMES,
				title + " displays all eight guest gait frames")
		else:
			_check(gait_seen.size() >= 4, title + " renders its expected gait")
		print("RESIDENT ", title, " route_speed=", snappedf(route_speed, 0.1), " directions=", view_order,
			" route_time=", snappedf(route_time, 0.01), " deadline=", snappedf(sample_deadline, 0.01),
			" textures=", seen.size(), " photo_frames=", gait_seen.size())
		if title == "soldier-run-turn":
			_check(view_order == PackedInt32Array([FolkMotion.View.SIDE, FolkMotion.View.REAR, FolkMotion.View.SIDE]),
				"soldier turns at both corners on a fast path")
			_check(anticipation_seen, "soldier looks toward the corner while still moving")
			_check(arrival_time >= 0.0 and arrival_time <= route_time + 0.18,
				"soldier finishes the turn without a standing pause")
			_check(turn_blend_frames >= 6,
				"direction changes blend the old and new photographic views over several frames (%d)" % turn_blend_frames)
		await _time(0.16)
		await _resident_screen(bot, title + "-end")
	bot.restore_alive(old_spot)
	bot.set_sprite(old_sprite)
	bot.set_hero_hat(old_hero_hat)


func _howto_label_bounds() -> void:
	Nav.show_howto()
	await _time(0.28)
	var screen := Nav.host.current as HowToScreen
	_check(screen != null and screen.art != null, "current help opens with its live illustration")
	if screen == null or screen.art == null:
		return
	for target_page: int in [0, 1, 4, 5]:
		while screen.page < target_page:
			screen.next_page()
			await _time(0.12)
		await _time(0.18)
		var art := screen.art
		var frame_rect := Rect2(Vector2.ZERO, art.size)
		var art_transform := art.get_global_transform_with_canvas()
		for figure: VillagerFigure in art.figures:
			var label_screen := figure._tag_global_rect(figure.label_rect_local())
			var a := art_transform.affine_inverse() * label_screen.position
			var b := art_transform.affine_inverse() * label_screen.end
			var label_in_art := Rect2(a, b - a).abs()
			_check(frame_rect.grow(0.5).encloses(label_in_art),
				"help nameplate remains inside %s illustration" % art.kind)
		await _screen("howto-" + art.kind)


func run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		_screens = args[-1] if args[-1] != "npc" else ""
	var howto_only := args.has("howto")
	var route_filter := ""
	var route_index := args.find("route")
	if route_index >= 0 and route_index + 1 < args.size():
		route_filter = String(args[route_index + 1])
	L.use("ru")
	Save.set_comics(false, true)
	Save.howto_seen = true
	Juice.instant = true
	Nav.start()
	var resident_only := args.has("npc") or howto_only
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
	if origin.is_finite() and resident_only and not howto_only:
		await _resident_cases(view, origin, route_filter)
	elif origin.is_finite() and not howto_only:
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
	await _howto_label_bounds()
	print("CAST_REWORK_CHECKS %d, FAILURES %d" % [_checked, _failed])
	get_tree().quit(0 if _failed == 0 else 1)
