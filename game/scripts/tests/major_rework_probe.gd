extends Node
## Запуск: godot --path game res://scenes/qa_major_rework.tscn -- routes
## Для кадров: ... -- field-film <путь к папке>. Запись с --write-movie работает в том же режиме.

const MAPS := ["village_default", "village_mill", "village_monastery", "village_station"]
const AXES := [Vector2.RIGHT, Vector2.DOWN, Vector2(0.8, 0.6), Vector2(0.8, -0.6)]
const RIVER_SAMPLES := {
	"village_default": Vector2(0.060, 0.447),
	"village_mill": Vector2(0.116, 0.336),
	"village_station": Vector2(0.121, 0.305),
}

var errors := PackedStringArray()
var checks := 0


func _ready() -> void:
	run.call_deferred()


func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		errors.append(label)
		print("FAIL " + label)


func run() -> void:
	var args := OS.get_cmdline_user_args()
	L.use("ru")
	Save.set_comics(false, true)
	Save.howto_seen = true
	if args.has("large-text"):
		Save.text_size = 2
		ThemeFactory.text_scale = ThemeFactory.TEXT_SCALES[2]
	Juice.instant = true
	Nav.start()
	expect(is_instance_valid(Nav.village) and is_instance_valid(Nav.host), "project initialized")
	if args.has("tall"):
		get_tree().root.content_scale_size = Vector2i(600, 1300)
		get_tree().root.size = Vector2i(432, 936)
		Nav.frame.debug_insets = Vector4(0, 32, 0, 14)
		Nav.frame.refresh()
	if args.has("resource-marker"):
		await resource_marker_probe(args[-1])
	elif args.has("ferry-location"):
		await ferry_location_probe(args[-1])
	elif args.has("flooded-location"):
		await flooded_location_probe(args[-1])
	elif args.has("rotten-causeway"):
		await rotten_causeway_probe(args[-1])
	elif args.has("outer-skete"):
		await outer_skete_probe(args[-1])
	elif args.has("infirmary-yard"):
		await infirmary_yard_probe(args[-1])
	elif args.has("chapter-structures"):
		await chapter_structure_probe(args[-1])
	elif args.has("winter-buildings"):
		await winter_buildings_probe(args[-1])
	elif args.has("solo-refresh"):
		await solo_refresh_probe(args[-1])
	elif args.has("pending-questions"):
		pending_question_probe()
	elif args.has("work-sounds"):
		await work_sound_probe()
	elif args.has("marker-map-audit"):
		await marker_map_audit(args[-1])
	elif args.has("provision-story"):
		provision_story_probe()
	elif args.has("field-film"):
		var directory := args[-1]
		await field_film(directory)
	elif args.has("foliage-motion"):
		await foliage_motion_probe(args[-1])
	elif args.has("winter-roof-film"):
		await winter_roof_film(args[-1])
	elif args.has("fish-film"):
		await fish_film(args[-1])
	elif args.has("wood-activity"):
		await wood_activity_probe(args[-1])
	elif args.has("home-scale-film"):
		await home_scale_film(args[-1])
	elif args.has("map-scale-audit") or args.has("--map-scale-audit"):
		var map_scale_index := args.find("map-scale-audit")
		if map_scale_index < 0:
			map_scale_index = args.find("--map-scale-audit")
		var output_dir := str(args[map_scale_index + 1]) if map_scale_index + 1 < args.size() else ""
		await map_scale_audit(output_dir)
	elif args.has("player-idle"):
		await player_idle_probe()
	elif args.has("resident-clearance"):
		await resident_clearance_probe()
	elif args.has("fish-map-audit"):
		await fish_map_audit()
	elif args.has("photo-film"):
		var directory := args[-1]
		await photo_film(directory)
	elif args.has("phase-film"):
		await phase_film(args[-1])
	elif args.has("day-life"):
		await day_life_film(args[-1])
	else:
		for id: String in MAPS:
			await probe_map(id)
		await simultaneous_routes()
	print("REWORK_CHECKS %d, FAILURES %d" % [checks, errors.size()])
	if Game.m != null:
		Juice.instant = true
		Nav.show_menu()
		await wait_frames(8)
	get_tree().quit(0 if errors.is_empty() else 1)


func wait_frames(frames: int) -> void:
	for i in frames:
		await get_tree().process_frame


func pending_question_probe() -> void:
	var match_state := Match.new()
	var asker := Villager.new(41, "Лида", false)
	var question := ChatLine.say(asker, "Ты мне поможешь?")
	question.asks_player = true
	question.question_kind = "help"
	match_state.chat.append(question)
	expect(match_state.unanswered_player_questions().size() == 1,
		"unanswered resident question is restored from chat")
	question.question_answered = true
	expect(match_state.unanswered_player_questions().is_empty(),
		"answered resident question is removed from pending queue")


func check_route(terrain: VillageNavigation, view: VillageView, start: Vector2, end: Vector2) -> bool:
	var route := terrain.path(start, end)
	if route.is_empty() or not route[-1].is_equal_approx(end):
		return false
	var from := start
	for to: Vector2 in route:
		var steps := maxi(1, ceili(from.distance_to(to) / 2.0))
		for step in range(steps + 1):
			var p := from.lerp(to, float(step) / steps)
			if view.water_at(p):
				return false
			for block: VillageNavigation.Obstacle in terrain.obstacles:
				if block.bounds.has_point(p) and Geometry2D.is_point_in_polygon(p, block.polygon):
					return false
		from = to
	return true


func cross_endpoint(terrain: VillageNavigation, center: Vector2, half_box: Vector2, axis: Vector2) -> Vector2:
	var exit_x := half_box.x / absf(axis.x) if absf(axis.x) > 0.001 else INF
	var exit_y := half_box.y / absf(axis.y) if absf(axis.y) > 0.001 else INF
	var edge := minf(exit_x, exit_y)
	for pad in range(5, 75, 3):
		var point := center + axis * (edge + pad)
		if terrain.is_walkable(point):
			return point
	return Vector2.INF


func nearest_fishing_bank(view: VillageView, water: Vector2) -> Vector2:
	if not water.is_finite():
		return Vector2.INF
	var terrain := view.crowd.navigation()
	for radius in range(4, 97, 4):
		for i in 36:
			var point := water + Vector2.RIGHT.rotated(TAU * float(i) / 36.0) * radius
			if terrain.is_walkable(point):
				return point
	return terrain.nearest_ground(water)


func actor_occluded(view: VillageView, foot: Vector2) -> bool:
	var height := VillagerFigure.FIG_TOP * VillagerFigure.LOOK_HEIGHT_MAX
	var head := foot - Vector2(0.0, height * 0.8)
	var chest := foot - Vector2(0.0, height * 0.48)
	for zone: Rect2 in view.hidden_zones():
		if foot.y < zone.end.y - 3.0 and zone.has_point(head) and zone.has_point(chest):
			return true
	return false


func visible_route(view: VillageView, terrain: VillageNavigation, start: Vector2, target: Vector2) -> bool:
	var route := terrain.path(start, target)
	if route.is_empty() or not route[-1].is_equal_approx(target):
		return false
	var previous := start
	for endpoint: Vector2 in route:
		var steps := maxi(1, ceili(previous.distance_to(endpoint) / 4.0))
		for sample in range(steps + 1):
			if actor_occluded(view, previous.lerp(endpoint, float(sample) / steps)):
				return false
		previous = endpoint
	return true


func resident_clearance_probe() -> void:
	var multi_house_cover_cases := 0
	var probe_actor := VillagerFigure.new()
	probe_actor.visible = true
	Nav.village.crowd.add_child(probe_actor)
	for id: String in MAPS:
		var def := load("res://config/" + id + ".tres") as VillageDef
		var view := Nav.village
		view.set_village(def, def.shelters.size(), L.houses(def.houses_key))
		var terrain := view.crowd.navigation()
		var start := terrain.nearest_ground(def.square_center)
		expect(start.is_finite() and not actor_occluded(view, start), "%s starts outside building silhouettes" % id)
		var routes := 0
		for job: JobDef in def.jobs:
			var target := terrain.nearest_ground(job.pos)
			if not target.is_finite():
				expect(false, "%s %s has no visible work approach" % [id, job.id])
				continue
			expect(visible_route(view, terrain, start, target),
				"%s %s route reaches its work site without hiding the resident behind a building" % [id, job.id])
			routes += 1
		for house in def.shelters.size():
			var door := terrain.entry(house)
			expect(door.is_finite() and visible_route(view, terrain, start, door),
				"%s shelter %d route stays visible up to its door" % [id, house])
		var actor := probe_actor
		if not view._house_props.is_empty():
			var prior_position := actor.position
			var found_single := false
			var single_cover: HouseDef
			for foot_y in range(160, 590, 4):
				if found_single:
					break
				for foot_x in range(24, 696, 4):
					actor.position = Vector2(float(foot_x), float(foot_y))
					var covers := view._covering_houses(actor)
					if not covers.is_empty():
						found_single = true
						single_cover = covers[0]
						break
			if found_single:
				multi_house_cover_cases += 1
				var overlapping_cover := single_cover.duplicate(true) as HouseDef
				overlapping_cover.pos -= Vector2(8.0, 0.0)
				var second_facade := VillageProp.new()
				view.crowd.add_child(second_facade)
				view._house_props[overlapping_cover] = second_facade
				var overlapping_count := view._covering_houses(actor).size()
				expect(overlapping_count >= 2,
					"%s detects two overlapping house silhouettes" % id)
				view.focus_around_actor(actor)
				var all_covers_revealed := true
				for cover: HouseDef in view._covering_houses(actor):
					if not view._revealed_houses.has(cover) \
						or float(view._house_props[cover].modulate.a) < 0.70 \
						or float(view._house_props[cover].modulate.a) > VillageView.SELECTED_OCCLUSION_ALPHA + 0.01:
						all_covers_revealed = false
				expect(all_covers_revealed,
					"%s reveals every house covering one resident silhouette" % id)
				view._house_props.erase(overlapping_cover)
				second_facade.queue_free()
				actor.position = prior_position
				view.focus_around_actor(null)
				await wait_frames(1)
			else:
				actor.position = prior_position
		print("RESIDENT_CLEARANCE map=%s routes=%d" % [id, routes])
	expect(multi_house_cover_cases > 0,
		"at least one map exercises simultaneous overlap by multiple houses")
	probe_actor.queue_free()


func probe_map(id: String) -> void:
	var def := load("res://config/" + id + ".tres") as VillageDef
	var view := Nav.village
	await check_ground_bottom(view, "default")
	view.set_village(def, def.shelters.size(), L.houses(def.houses_key))
	var expected_smoke := 0
	for house: HouseDef in def.shelters:
		var chimney: Vector2 = house.art_chimney if not house.art.is_empty() else VillageView.CHIMNEY.get(house.kind, Vector2(-1, -1))
		if chimney.x >= 0.0:
			expected_smoke += 1
	expect(view.smoke_count() == expected_smoke, "%s background-only buildings emit no smoke" % id)
	var terrain := view.crowd.navigation()
	var safe := terrain.nearest_ground(def.square_center)
	var visible_crossings := 0
	var bounded := 0
	var on_water := 0
	for obstacle: VillageNavigation.Obstacle in terrain.obstacles:
		var center := Vector2.ZERO
		for p: Vector2 in obstacle.polygon:
			center += p
		center /= obstacle.polygon.size()
		expect(not terrain.is_walkable(center), "%s %s footprint allows walking" % [id, obstacle.id])
		expect(terrain.path(safe, center).is_empty(), "%s %s invalid target returns a path" % [id, obstacle.id])
		var sides := 0
		var unreachable_sides := 0
		var detours := 0
		for axis: Vector2 in AXES:
			var a := cross_endpoint(terrain, center, obstacle.bounds.size * 0.5, axis)
			var b := cross_endpoint(terrain, center, obstacle.bounds.size * 0.5, -axis)
			if a.is_finite() and b.is_finite():
				expect(not terrain.segment_clear(a, b), "%s %s permits straight crossing" % [id, obstacle.id])
				var a_reachable := check_route(terrain, view, safe, a)
				var b_reachable := check_route(terrain, view, safe, b)
				if not a_reachable or not b_reachable:
					# У мельничной реки часть края площади отделена водой. Не требуем
					# обход между берегами, если одна сторона недостижима с площади.
					unreachable_sides += 1
					continue
				sides += 1
				if check_route(terrain, view, a, b):
					detours += 1
					expect(check_route(terrain, view, b, a), "%s %s reverse route unsafe" % [id, obstacle.id])
				else:
					expect(false, "%s %s lacks a detour from %s to %s" % [id, obstacle.id, a, b])
		print("FOOTPRINT %s %s two_sides=%d detours=%d unreachable_sides=%d" % [id, obstacle.id, sides, detours, unreachable_sides])
		if sides == 0:
			bounded += 1
		else:
			visible_crossings += sides
	for house in def.shelters.size():
		var entry := terrain.entry(house)
		expect(entry.is_finite() and check_route(terrain, view, safe, entry), "%s bad approach %d" % [id, house])
	for j: JobDef in def.jobs:
		var station := terrain.nearest_ground(j.pos)
		expect(station.is_finite() and check_route(terrain, view, safe, station), "%s unreachable %s" % [id, j.id])
		if j.kind == JobDef.Kind.FISH:
			var water := view.jobs_layer.fishing_water_point(j)
			expect(water.is_finite() and water.distance_to(j.pos) <= 48.0 and view.water_at(water),
				"%s fish task has no nearby water point: %s" % [id, water])
			var bank := nearest_fishing_bank(view, water)
			print("FISH_BANK map=%s old=%s water=%s bank=%s old_distance=%.1f shore_distance=%.1f" % [
				id, j.pos, water, bank, j.pos.distance_to(water), bank.distance_to(water)])
			expect(bank.is_finite() and j.pos.distance_to(bank) <= 24.0,
				"%s fishing worker stands at the marked bank" % id)
	var area := terrain.bounds()
	var atlas := def.ground_rect
	if RIVER_SAMPLES.has(id):
		var uv: Vector2 = RIVER_SAMPLES[id]
		var channel := atlas.position + uv * atlas.size
		expect(view.water_at(channel) and terrain.path(safe, channel).is_empty(), id + " river is protected")
	if id == "village_mill":
		var bridge := atlas.position + Vector2(0.352, 0.791) * atlas.size
		expect(not view.water_at(bridge), "the planked bridge stays dry in the effect mask")
	if id == "village_monastery":
		expect(view.water_mask_path.is_empty(), "monastery has no invisible river")
	for y in range(ceili(area.position.y), floori(area.end.y), 11):
		for x in range(ceili(area.position.x), floori(area.end.x), 11):
			var point := Vector2(x, y)
			if view.water_at(point):
				on_water += 1
				expect(not terrain.is_walkable(point), "%s river point walkable %s" % [id, point])
	print("MAP %s obstacles=%d crossings=%d at_edge=%d water_samples=%d" %
		[id, terrain.obstacles.size(), visible_crossings, bounded, on_water])


func player_idle_probe() -> void:
	await start_day("a1c2")
	var crowd: Crowd = Nav.village.crowd
	var player := crowd.figures.get(0) as VillagerFigure
	expect(player != null, "solo scene has a player figure")
	if player == null:
		return
	var origin := player.position
	player.working = false
	player.state = VillagerFigure.State.IDLE
	player.fidget = ""
	player.strolling = false
	for resident_id: int in crowd.figures:
		var resident := crowd.figures[resident_id] as VillagerFigure
		if resident != player:
			resident.working = true
	for attempt in 48:
		player.fidget = ""
		player.strolling = false
		crowd._fidget_clock = 0.0
		crowd._schedule_fidget(0.0)
		expect(not player.strolling and player.fidget.is_empty(),
			"ambient schedule never starts player movement or gestures")
		await wait_frames(1)
	expect(player.position.distance_to(origin) < 0.1,
		"player stays where input left them while the village idles")
	print("PLAYER_IDLE position=%s attempts=48" % player.position)


func fish_map_audit() -> void:
	var view := Nav.village
	for id: String in MAPS:
		var def := load("res://config/" + id + ".tres") as VillageDef
		view.set_village(def, def.shelters.size(), L.houses(def.houses_key))
		await wait_frames(2)
		var river_life: RiverLife = view.get_node_or_null("RiverLife") as RiverLife
		expect(river_life != null and (not def.river or not river_life._spots.is_empty()),
			"%s river has visible surface-life locations" % id)
		if river_life != null:
			var all_spots_are_water := true
			for spot in river_life._spots:
				all_spots_are_water = all_spots_are_water and view.water_at(spot)
			expect(all_spots_are_water and (def.river or river_life._spots.is_empty()),
				"%s fish never surfaces outside mapped water" % id)
		for job: JobDef in def.jobs:
			if job.kind != JobDef.Kind.FISH:
				continue
			var water := view.jobs_layer.fishing_water_point(job)
			var bank := nearest_fishing_bank(view, water)
			var terrain: VillageNavigation = view.crowd.navigation()
			var safe := terrain.nearest_ground(def.square_center)
			print("FISH_BANK map=%s old=%s water=%s bank=%s old_distance=%.1f shore_distance=%.1f" % [
				id, job.pos, water, bank, job.pos.distance_to(water), bank.distance_to(water)])
			expect(water.is_finite() and bank.is_finite() and view.water_at(water)
				and bank.distance_to(water) < 70.0 and job.pos.distance_to(bank) <= 24.0,
				"%s map has no reachable river bank for fishing" % id)
			expect(safe.is_finite() and check_route(terrain, view, safe, bank),
				"%s fishing bank is not reachable by a safe ground route" % id)
		if not def.river:
			var has_fishing := def.jobs.any(func(job: JobDef) -> bool: return job.kind == JobDef.Kind.FISH)
			expect(not has_fishing, "%s has no fish job without a visible river" % id)


func start_day(chapter: String) -> void:
	Game.start(Campaign.config(chapter), "", Campaign.chapter(chapter))
	await wait_frames(12)
	for steps in range(8):
		if Game.m.phase != Match.Phase.PROLOGUE:
			break
		Game.proceed()
		await wait_frames(10)
	print("START_DAY chapter=%s expected_map=%s game_map=%s view_map=%s same_match=%s figures=%d phase=%s" % [
		chapter, Game.chapter.get("world", {}).get("base_map", ""), Game.m.village.houses_key,
		Nav.village.def.houses_key, Nav._populated_for == Game.m, Nav.village.crowd.figures.size(),
		Match.Phase.keys()[Game.m.phase]])
	expect(Nav._populated_for == Game.m
		and Nav.village.crowd.figures.size() == Game.m.villagers.size(),
		"chapter map and resident cast are synced to the current match")
	Game.hold(&"qa_day")
	await wait_frames(14)


func solo_refresh_probe(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	Save.solo_last_map = ""
	var progress := Save.campaign_stars.duplicate()
	Weather.enabled = true
	Weather.forced_season = Weather.Season.WINTER
	for map_id: String in ["mill", "monastery", "station", "default"]:
		Nav.show_menu()
		await wait_frames(5)
		Nav.handle_intent(Intent.START_SOLO, {}, Nav.host.current)
		await wait_frames(16)
		if Game.m != null and Game.m.phase == Match.Phase.PROLOGUE:
			Game.proceed()
			await wait_frames(16)
		expect(Game.m != null and Game.m.phase == Match.Phase.DAY and Game.chapter.is_empty(),
			"new bot match opens the field without entering the campaign")
		if Game.m == null:
			return
		Game.hold(&"qa_solo_refresh")
		var view := Nav.village
		var art := ["mill_yard_watermill", "cathedral_burning_snow", "rail_terminal_snow", "winter_yard_home"]
		expect(view.def.shelters[0].art == art[Campaign.SOLO_MAP_IDS.find(map_id)],
			map_id + " shows the new art in a bot match")
		expect(Save.solo_last_map == map_id and Save.campaign_stars == progress,
			map_id + " rotates without changing campaign progress")
		if map_id == "station":
			expect((view.ground_texture().resource_path).ends_with("ground_rail_platform.jpg"),
				"solo station uses the platform background")
		if map_id in ["monastery", "station"]:
			expect(int(view.weather_state.get("precip", 0)) == Weather.Precip.SNOW,
				map_id + " uses its snow profile")
		view.follow = null
		view.frame_to(view._field, view._vp_w, 0.0)
		await photograph(dir, "bots-" + map_id)
		var scenery := view.def.presentation_id
		Game._write_day_checkpoint()
		Game.abandon(true)
		expect(Game.resume_day_checkpoint(), map_id + " checkpoint resumes")
		await wait_frames(10)
		expect(Game.m != null and Game.chapter.is_empty() and Nav.village.def.presentation_id == scenery
			and Nav.village.def.shelters[0].art == art[Campaign.SOLO_MAP_IDS.find(map_id)],
			map_id + " resumes with the same map and facades")
		if map_id == "mill" and Game.m != null:
			await solo_wood_probe(dir)
	Weather.forced_season = -1


func solo_wood_probe(dir: String) -> void:
	var view := Nav.village
	var player: VillagerFigure = view.crowd.figures[0]
	var wood := Game.m.job_index(&"wood")
	if wood < 0:
		expect(false, "solo mill has a woodcutting job")
		return
	Game.hold(&"qa_solo_refresh")
	Juice.instant = false
	view.follow = null
	view.frame_to(view._field, view._vp_w, 0.0, 1.65, Game.m.jobs[wood].pos.x)
	Nav.go_work(wood)
	var speed := player._route_speed
	expect(speed >= 90.0, "walk to wood uses the faster field pace")
	print("SOLO_WALK speed=%.1f" % speed)
	var film := OS.get_cmdline_user_args().has("solo-film")
	var walk_frames := 0
	while not player.working and walk_frames < 390:
		if film and walk_frames % 2 == 0:
			await photograph(dir, "film-%03d" % floori(float(walk_frames) / 2.0))
		await wait_frames(1)
		walk_frames += 1
	expect(player.working and player.tool == "axe", "the normal wood command arrives and starts chopping")
	if not player.working:
		Juice.instant = true
		return
	if film:
		for frame in range(ceili(float(walk_frames) / 2.0), ceili(float(walk_frames) / 2.0) + 32):
			await photograph(dir, "film-%03d" % frame)
			await wait_frames(1)
	for side: float in [-1.0, 1.0]:
		player._chop_side = side
		for pose: float in [0.20, 0.59, 0.74, FolkMotion.WOOD_IMPACT, 0.96]:
			player._work = pose
			player._update_field_work()
			if is_equal_approx(pose, FolkMotion.WOOD_IMPACT):
				var error := player._field_work.blade_error()
				print("SOLO_AXE side=%.0f contact_error=%.2f" % [side, error])
				expect(error <= 2.0, "axe reaches the log on either side")
			player.set_process(false)
			player.queue_redraw()
			await photograph(dir, "wood-%d-%03d" % [int(side), roundi(pose * 100)])
			player.set_process(true)
	Juice.instant = true


## Реальные главы, оба освещения, материал снега и подходы к откалиброванным входам.
func winter_buildings_probe(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	Weather.enabled = true
	for chapter: String in ["a3c1", "a3c2", "a3c3", "a4c3"]:
		await start_day(chapter)
		var view := Nav.village
		var map := view.def
		view.follow = null
		view.frame_to(view._field, view._vp_w, 0.0)
		view.set_weather(Weather.state(chapter, 3))
		Nav.bubbles.clear()
		Nav.bubbles.visible = false
		var terrain := view.crowd.navigation()
		var actor: VillagerFigure = view.crowd.figures[Game.m.player().id]
		var origin := terrain.nearest_ground(actor.position)
		for figure: VillagerFigure in view.crowd.figures.values():
			figure.set_process(false)
			figure.set_physics_process(false)
		for house: HouseDef in map.shelters + map.decor:
			var art := view._art(house)
			var texture := view._tex.get(String(art[0]) + "_day") as Texture2D
			var image := texture.get_image() if texture != null else null
			if image != null and image.is_compressed():
				image.decompress()
			expect(image != null and image.detect_alpha() != Image.ALPHA_NONE, chapter + " alpha sprite " + house.art)
			var door := view.door_rect(house)
			var threshold := Vector2(door.get_center().x, door.end.y)
			expect(threshold.distance_to(house.pos) < 0.1, chapter + " threshold " + house.art)
			if house in map.shelters:
				var entry := terrain.entry(map.shelters.find(house))
				var reachable := check_route(terrain, view, origin, entry)
				expect(reachable,
					chapter + " accessible approach " + house.art)
				if not reachable:
					print("WINTER_ROUTE_FAILED points=%s start_walk=%s end_walk=%s" % [
						terrain.path(origin, entry), terrain.is_walkable(origin), terrain.is_walkable(entry)])
				print("WINTER_ROUTE %s %s origin=%s entry=%s" % [chapter, house.art, origin, entry])
			print("WINTER_BUILDING %s %s rect=%s door=%s actor_h=%.1f" % [
				chapter, house.art, view.house_rect(house), door, actor.rendered_height()])
		view.night = 0.0
		await wait_frames(8)
		for prop: VillageProp in view._props:
			expect(not prop._snow, chapter + " baked snow has no second roof pass")
		await photograph(dir, chapter + "-day")
		view.night = 1.0
		await wait_frames(8)
		await photograph(dir, chapter + "-night")
		if chapter in ["a3c3", "a4c3"]:
			for figure: VillagerFigure in view.crowd.figures.values():
				figure.visible = figure == actor
			for i in map.shelters.size():
				var house: HouseDef = map.shelters[i]
				actor.position = house.pos + Vector2(60, 16)
				actor.state = VillagerFigure.State.IDLE
				view.night = 0.0
				view.frame_to(view._field, view._vp_w, 0.0, 1.5, house.pos.x)
				await wait_frames(4)
				await photograph(dir, "%s-door-%d" % [chapter, i])


func chapter_structure_probe(dir: String) -> void:
	await start_day("a3c3")
	var expected := ["cathedral_burning_snow", "cells_barricaded_snow", "refectory_siege_snow", "belltower_broken_snow", "crypt_open_snow"]
	var map := Campaign.village_for_chapter("a3c3")
	expect(map != null and map.shelters.size() >= expected.size(), "final monastery chapter has its full structure set")
	if map == null:
		return
	for i in range(expected.size()):
		var house: HouseDef = map.shelters[i]
		var art_path := "res://assets/village/realistic/maps/%s_day.png" % expected[i]
		expect(house.art == expected[i] and ResourceLoader.exists(art_path),
			"a3c3 structure %s resolves to its chapter-specific sprite" % expected[i])
		expect(house.art_door.size.x > 0.0 and house.art_door.size.y > 0.0,
			"a3c3 structure %s keeps a usable door interaction" % expected[i])
	var view := Nav.village
	if view != null:
		view.jobs_layer.visible = false
		Nav.bubbles.visible = false
		if not dir.is_empty():
			DirAccess.make_dir_recursive_absolute(dir)
			await photograph(dir, "a3c3-ash-monastery-buildings")


func ferry_location_probe(dir: String) -> void:
	await start_day("a1c3")
	var map := Campaign.village_for_chapter("a1c3")
	expect(map != null and map.presentation_id == "old_ferry",
		"chapter 3 loads its own Old Ferry village layout")
	expect(map != null and Game.chapter.get("map", "") == "ferry",
		"chapter 3 no longer falls back to the shared starter settlement")
	expect(Nav.village.def.presentation_id == "old_ferry" and Game.m.village.presentation_id == "old_ferry",
		"the live village view uses the chapter's dedicated map definition")
	if map == null:
		return
	var expected := ["ferryman_hut", "salt_warehouse", "fish_drying_shed", "ferry_watchtower", "root_cellar"]
	expect(map.shelters.size() == expected.size(), "Old Ferry has five authored shelter sites")
	for i in range(mini(expected.size(), map.shelters.size())):
		var house: HouseDef = map.shelters[i]
		var art_path := "res://assets/village/realistic/maps/%s_day.png" % expected[i]
		var art := Nav.village._art(house)
		var texture := Nav.village._tex.get(String(art[0]) + "_day") as Texture2D
		expect(house.art == expected[i] and ResourceLoader.exists(art_path) and texture != null,
			"Old Ferry shelter %s loads its own building sprite" % expected[i])
		expect(house.art_door.size.x > 0.0 and house.art_door.size.y > 0.0,
			"Old Ferry shelter %s has a door interaction zone" % expected[i])
		expect(Nav.village._title(i) == house.title,
			"Old Ferry shelter %s displays its authored location name" % expected[i])
	var ground := Nav.village._tex.get("ground_day") as Texture2D
	expect(ground != null and ground.resource_path.ends_with("ground_old_ferry_day.png"),
		"Old Ferry uses its new riverbank ground plate")
	expect(Nav.village.water_mask_path.ends_with("water_ground_old_ferry_photo.png"),
		"Old Ferry uses its own shoreline mask")
	var fishing := Nav.village.water_image()
	var fish_job: JobDef
	for job: JobDef in Game.m.jobs:
		if job.kind == JobDef.Kind.FISH:
			fish_job = job
			break
	var fish_point := Nav.village.jobs_layer.fishing_water_point(fish_job) if fish_job != null else Vector2.INF
	expect(fishing != null and fish_point.is_finite() and fish_point.distance_to(fish_job.pos) < 70.0,
		"the fishing point resolves to the river near the new ferry shore")
	if fish_point.is_finite():
		expect(Nav.village.water_at(fish_point), "the new ferry fishing point is inside the mapped river")
	var terrain := Nav.village.crowd.navigation()
	var start := terrain.nearest_ground(map.square_center)
	for i in map.shelters.size():
		var entry := terrain.entry(i)
		expect(entry.is_finite() and check_route(terrain, Nav.village, start, entry),
			"Old Ferry shelter %d has a clear route to its door" % i)
	for job: JobDef in map.jobs:
		var station := terrain.nearest_ground(job.pos)
		expect(station.is_finite() and check_route(terrain, Nav.village, start, station),
			"Old Ferry work site %s is reachable on foot" % job.id)
	if not dir.is_empty():
		DirAccess.make_dir_recursive_absolute(dir)
		Nav.village.set_map_markers(true)
		Nav.bubbles.visible = false
		await photograph(dir, "a1c3-old-ferry-integrated")


func flooded_location_probe(dir: String) -> void:
	await start_day("a2c2")
	var map := Campaign.village_for_chapter("a2c2")
	expect(map != null and map.presentation_id == "flooded_sloboda",
		"chapter 2 of act II loads the dedicated Flooded Sloboda layout")
	expect(map != null and Game.chapter.get("map", "") == "flooded",
		"Flooded Sloboda no longer reuses the Mill Yard layout")
	expect(Nav.village.def.presentation_id == "flooded_sloboda",
		"the live village view uses the flooded chapter map")
	if map == null:
		return
	var expected := ["flooded_inn", "stone_distillery", "net_loft", "barge_storehouse", "flooded_belfry"]
	expect(map.shelters.size() == expected.size(), "Flooded Sloboda has five authored shelter sites")
	for i in range(mini(expected.size(), map.shelters.size())):
		var house: HouseDef = map.shelters[i]
		var art_path := "res://assets/village/realistic/maps/%s_day.png" % expected[i]
		var art := Nav.village._art(house)
		var texture := Nav.village._tex.get(String(art[0]) + "_day") as Texture2D
		expect(house.art == expected[i] and ResourceLoader.exists(art_path) and texture != null,
			"Flooded Sloboda shelter %s loads its own building sprite" % expected[i])
		expect(house.art_door.size.x > 0.0 and house.art_door.size.y > 0.0,
			"Flooded Sloboda shelter %s has a door interaction zone" % expected[i])
		expect(Nav.village._title(i) == house.title,
			"Flooded Sloboda shelter %s displays its authored location name" % expected[i])
	var ground := Nav.village._tex.get("ground_day") as Texture2D
	expect(ground != null and ground.resource_path.ends_with("ground_flooded_sloboda_day.png"),
		"Flooded Sloboda uses its new terrain plate")
	expect(Nav.village.water_mask_path.ends_with("water_ground_flooded_sloboda_photo.png"),
		"Flooded Sloboda uses its own flood mask")
	var fish_job: JobDef
	for job: JobDef in map.jobs:
		if job.kind == JobDef.Kind.FISH:
			fish_job = job
			break
	var fish_point := Nav.village.jobs_layer.fishing_water_point(fish_job) if fish_job != null else Vector2.INF
	expect(fish_point.is_finite() and fish_point.distance_to(fish_job.pos) < 70.0
		and Nav.village.water_at(fish_point),
		"Flooded Sloboda fishing resolves to nearby mapped water")
	var terrain := Nav.village.crowd.navigation()
	var start := terrain.nearest_ground(map.square_center)
	for i in map.shelters.size():
		var entry := terrain.entry(i)
		expect(entry.is_finite() and check_route(terrain, Nav.village, start, entry),
			"Flooded Sloboda shelter %d has a clear route to its door" % i)
	for job: JobDef in map.jobs:
		var station := terrain.nearest_ground(job.pos)
		expect(station.is_finite() and check_route(terrain, Nav.village, start, station),
			"Flooded Sloboda work site %s is reachable on foot" % job.id)
	if not dir.is_empty():
		DirAccess.make_dir_recursive_absolute(dir)
		Nav.village.set_map_markers(true)
		Nav.bubbles.visible = false
		await photograph(dir, "a2c2-flooded-sloboda-integrated")


func rotten_causeway_probe(dir: String) -> void:
	await start_day("a2c3")
	var map := Campaign.village_for_chapter("a2c3")
	expect(map != null and map.presentation_id == "rotting_causeway",
		"chapter 3 of act II loads its dedicated Rotten Causeway map")
	expect(Game.chapter.get("map", "") == "rotten_causeway"
		and Nav.village.def.presentation_id == "rotting_causeway",
		"Rotten Causeway does not reuse the Mill Yard layout")
	if map == null:
		return
	var expected := ["hunter_cabin", "charcoal_hut", "waystation", "stilt_cache", "wayside_shrine"]
	expect(map.shelters.size() == expected.size(), "Rotten Causeway has five authored shelter sites")
	for i in range(mini(expected.size(), map.shelters.size())):
		var house: HouseDef = map.shelters[i]
		var path := "res://assets/village/realistic/maps/%s_day.png" % expected[i]
		var art := Nav.village._art(house)
		var texture := Nav.village._tex.get(String(art[0]) + "_day") as Texture2D
		expect(house.art == expected[i] and ResourceLoader.exists(path) and texture != null,
			"Rotten Causeway shelter %s loads its own building sprite" % expected[i])
		expect(house.art_door.size.x > 0.0 and house.art_door.size.y > 0.0
			and Nav.village._title(i) == house.title,
			"Rotten Causeway shelter %s has a door and readable location name" % expected[i])
	var ground := Nav.village._tex.get("ground_day") as Texture2D
	expect(ground != null and ground.resource_path.ends_with("ground_rotten_causeway_day.png"),
		"Rotten Causeway uses its new autumn marsh environment")
	expect(Nav.village.water_mask_path.ends_with("water_ground_rotten_causeway.png"),
		"Rotten Causeway uses its separate marsh water mask")
	var fish: JobDef
	for job: JobDef in map.jobs:
		if job.kind == JobDef.Kind.FISH:
			fish = job
			break
	expect(fish != null and Game.m.jobs.any(func(job: JobDef) -> bool: return job.kind == JobDef.Kind.FISH),
		"Rotten Causeway keeps fishing available in the active chapter")
	var water := Nav.village.jobs_layer.fishing_water_point(fish) if fish != null else Vector2.INF
	expect(water.is_finite() and Nav.village.water_at(water)
		and water.distance_to(fish.pos) < 70.0,
		"Rotten Causeway fishing point resolves to nearby mapped marsh water")
	var terrain := Nav.village.crowd.navigation()
	var start := terrain.nearest_ground(map.square_center)
	for i in map.shelters.size():
		var door := terrain.entry(i)
		expect(door.is_finite() and check_route(terrain, Nav.village, start, door),
			"Rotten Causeway shelter %d has a clear route to its door" % i)
	for job: JobDef in map.jobs:
		var station := terrain.nearest_ground(job.pos)
		expect(station.is_finite() and check_route(terrain, Nav.village, start, station),
			"Rotten Causeway work site %s is reachable on foot" % job.id)
	if not dir.is_empty():
		DirAccess.make_dir_recursive_absolute(dir)
		Nav.village.set_map_markers(true)
		Nav.bubbles.visible = false
		await photograph(dir, "a2c3-rotten-causeway-integrated")


func outer_skete_probe(dir: String) -> void:
	await start_day("a3c1")
	var map := Campaign.village_for_chapter("a3c1")
	expect(map != null and map.presentation_id == "outer_skete",
		"chapter 1 of act III loads the dedicated Outer Skete map")
	expect(Game.chapter.get("map", "") == "outer_skete"
		and Nav.village.def.presentation_id == "outer_skete",
		"Outer Skete no longer reuses the shared monastery courtyard")
	if map == null:
		return
	var expected := ["outer_pilgrim_house", "outer_gate_tower", "outer_bakery", "outer_candle_shed", "outer_wood_belfry"]
	expect(map.shelters.size() == expected.size(), "Outer Skete has five authored shelter sites")
	for i in range(mini(expected.size(), map.shelters.size())):
		var house: HouseDef = map.shelters[i]
		var path := "res://assets/village/realistic/maps/%s_day.png" % expected[i]
		var art := Nav.village._art(house)
		var texture := Nav.village._tex.get(String(art[0]) + "_day") as Texture2D
		expect(house.art == expected[i] and ResourceLoader.exists(path) and texture != null,
			"Outer Skete shelter %s loads its own winter sprite" % expected[i])
		expect(house.art_door.size.x > 0.0 and house.art_door.size.y > 0.0
			and Nav.village._title(i) == house.title,
			"Outer Skete shelter %s has a door and chapter name" % expected[i])
	var day := Nav.village._tex.get("ground_day") as Texture2D
	var night := Nav.village._tex.get("ground_night") as Texture2D
	expect(day != null and day.resource_path.ends_with("ground_outer_skete_day.png")
		and night != null and night.resource_path.ends_with("ground_outer_skete_night.png"),
		"Outer Skete loads separate day and night terrain")
	expect(map.jobs.size() == 3 and not map.river,
		"winter work sites match this landlocked location")
	var terrain := Nav.village.crowd.navigation()
	var start := terrain.nearest_ground(map.square_center)
	for i in map.shelters.size():
		var door := terrain.entry(i)
		expect(door.is_finite() and check_route(terrain, Nav.village, start, door),
			"Outer Skete shelter %d has a clear route to its door" % i)
	for job: JobDef in map.jobs:
		var station := terrain.nearest_ground(job.pos)
		expect(station.is_finite() and check_route(terrain, Nav.village, start, station),
			"Outer Skete work site %s is reachable on foot" % job.id)
	if not dir.is_empty():
		DirAccess.make_dir_recursive_absolute(dir)
		Nav.village.set_map_markers(true)
		Nav.bubbles.visible = false
		await photograph(dir, "a3c1-outer-skete-integrated")


func infirmary_yard_probe(dir: String) -> void:
	await start_day("a3c2")
	var map := Campaign.village_for_chapter("a3c2")
	expect(map != null and map.presentation_id == "monastery_infirmary_yard",
		"chapter a3c2 uses its own infirmary-yard location")
	expect(map != null and map.shelters.size() == 3 and map.decor.size() == 2,
		"three sleeping shelters share the courtyard with two small edge landmarks")
	if map == null:
		return
	var view := Nav.village
	if view == null:
		return
	view.follow = null
	view.frame_to(view._field, view._vp_w, 0.0)
	for house: HouseDef in map.shelters + map.decor:
		var rect := view.house_rect(house)
		expect(rect.position.x >= 0.0 and rect.end.x <= 720.0,
			"%s façade stays inside the map width" % house.art)
		expect(rect.position.y >= 120.0 and rect.end.y <= 520.0,
			"%s façade fits the playable map height" % house.art)
		expect(ResourceLoader.exists("res://assets/village/realistic/maps/%s_day.png" % house.art),
			"%s has an integrated chapter sprite" % house.art)
	expect(map.jobs.size() == 3 and map.jobs.all(func(job: JobDef) -> bool: return Rect2(0, 120, 720, 400).has_point(job.pos)),
		"all courtyard work sites sit inside the visible field")
	view.jobs_layer.visible = true
	Nav.bubbles.visible = true
	await wait_frames(3)
	if not dir.is_empty():
		DirAccess.make_dir_recursive_absolute(dir)
		await photograph(dir, "a3c2-infirmary-yard-integrated")


func map_scale_audit(dir: String) -> void:
	await start_day("a1c2")
	if not dir.is_empty():
		DirAccess.make_dir_recursive_absolute(dir)
	var view := Nav.village
	Nav.bubbles.clear()
	Nav.bubbles.visible = false
	view.jobs_layer.visible = false
	for figure: VillagerFigure in view.crowd.figures.values():
		figure.visible = false
		figure.set_process(false)
		figure.set_physics_process(false)
	var saved_chapter := Game.chapter
	for map_id: String in Campaign.MAPS:
		var visual_chapter: String = {"default": "a1c2", "mill": "a2c1", "monastery": "a3c2", "station": "a4c1"}.get(map_id, "")
		Game.chapter = Campaign.chapter(visual_chapter) if not visual_chapter.is_empty() else {}
		var map := Campaign.village_for_chapter(visual_chapter) if map_id == "default" else (load(Campaign.MAPS[map_id]) as VillageDef)
		view.set_village(map, map.shelters.size(), L.houses(map.houses_key))
		await wait_frames(24)
		if map_id == "monastery":
			for ground_key: String in ["ground_day", "ground_night"]:
				var monastery_ground := view._tex.get(ground_key) as Texture2D
				expect(monastery_ground != null and monastery_ground.resource_path.ends_with("ground_monastery_%s.png" % ground_key.trim_prefix("ground_")),
					"monastery loads the redesigned " + ground_key + " ground layer")
				if monastery_ground != null:
					var ground_image := monastery_ground.get_image()
					expect(ground_image != null and ground_image.get_width() >= 1400 and ground_image.get_height() >= 1000,
					"monastery " + ground_key + " layer keeps the high-resolution artwork")
		if map_id == "station":
			for ground_key: String in ["ground_day", "ground_night"]:
				var station_ground := view._tex.get(ground_key) as Texture2D
				expect(station_ground != null and station_ground.resource_path.ends_with("ground_station_%s.png" % ground_key.trim_prefix("ground_")),
					"station loads the redesigned " + ground_key + " ground layer")
				if station_ground != null:
					var ground_image := station_ground.get_image()
					expect(ground_image != null and ground_image.get_width() >= 1400 and ground_image.get_height() >= 1000,
						"station " + ground_key + " layer keeps the high-resolution artwork")
			expect(map.shelters[0].art == "station_house_adult" and map.shelters[3].art == "station_hut_tall",
				"station map selects both rebuilt house assets")
			for asset_name: String in ["station_house_adult", "station_hut_tall", "station_warehouse_adult"]:
				var station_art := load("res://assets/village/realistic/maps/%s_day.png" % asset_name) as Texture2D
				expect(station_art != null, "station uses the new high-detail asset: " + asset_name)
				if station_art != null:
					var station_image := station_art.get_image()
					expect(station_image != null and station_image.get_width() >= 1200 and station_image.get_pixel(0, 0).a < 0.01,
						"station asset is high-resolution with transparent cutout background: " + asset_name)
			var water_tower_art := load("res://assets/village/realistic/maps/station_water_adult_day.png") as Texture2D
			expect(map.shelters[1].art == "station_water_adult" and water_tower_art != null
				and water_tower_art.get_width() >= 1100 and water_tower_art.get_image().get_pixel(0, 0).a < 0.01,
				"station water tower uses the revised transparent photoreal cutout")
			expect(is_equal_approx(map.shelters[1].art_door.size.y, 0.43),
				"water tower doorway bounds match the visible adult-height opening")
			expect(map.shelters[2].art == "station_warehouse_adult"
				and is_equal_approx(map.shelters[2].art_door.size.y, 0.48),
				"station warehouse uses the new cutout and door bounds match its visible opening")
		if map_id == "default":
			var apiary_art := load("res://assets/village/realistic/maps/a1c2_apiary_house_day.png") as Texture2D
			expect(map.shelters[0].art == "a1c2_apiary_house" and view._title(0) == "Дом пасечника"
				and apiary_art != null and apiary_art.get_width() >= 1400
				and apiary_art.get_image().get_pixel(0, 0).a < 0.01,
				"chapter 2 displays its own transparent apiary house")
			expect(is_equal_approx(map.shelters[0].art_door.size.y, 0.43),
				"apiary doorway bounds match the adult-height opening")
			var tar_kiln_art := load("res://assets/village/realistic/maps/a1c2_tar_kiln_day.png") as Texture2D
			expect(map.shelters[1].art == "a1c2_tar_kiln" and map.shelters[1].title == "Смолокурня"
				and tar_kiln_art != null and tar_kiln_art.get_width() >= 1400
				and tar_kiln_art.get_image().get_pixel(0, 0).a < 0.01,
				"chapter 2 displays its own transparent tar-kiln building")
			expect(is_equal_approx(map.shelters[1].art_door.position.x, 0.70)
				and is_equal_approx(map.shelters[1].art_door.size.y, 0.42),
				"tar-kiln doorway bounds match the adult-height opening")
			var chapter_ground := view._tex.get("ground_day") as Texture2D
			expect(chapter_ground != null and chapter_ground.resource_path.ends_with("ground_a1c2_burnt.png"),
				"chapter 2 selects its own burnt-settlement ground artwork")
			var river_uv: Vector2 = RIVER_SAMPLES["village_default"]
			var river_point := view.def.ground_rect.position + river_uv * view.def.ground_rect.size
			expect(view._photo_ground and view.water_at(river_point),
				"chapter 2 artwork keeps the photo-ground rendering path and mapped river water")
			var church_art := load("res://assets/village/realistic/proportions/church_adult_day.png") as Texture2D
			expect(church_art != null and church_art.get_width() >= 1200 and church_art.get_image().get_pixel(0, 0).a < 0.01,
				"default church uses the rebuilt high-resolution transparent cutout")
		if map_id == "mill":
			var miller_art := load("res://assets/village/realistic/maps/miller_tall_adult_day.png") as Texture2D
			expect(miller_art != null and miller_art.get_width() >= 1200 and miller_art.get_image().get_pixel(0, 0).a < 0.01,
				"miller house uses the revised transparent adult-door cutout")
			expect(is_equal_approx(map.shelters[0].art_door.size.y, 0.34),
				"miller doorway bounds match the visible adult-height opening")
			var watermill_art := load("res://assets/village/realistic/maps/mill_adult_day.png") as Texture2D
			expect(watermill_art != null and watermill_art.get_width() >= 1200 and watermill_art.get_image().get_pixel(0, 0).a < 0.01,
				"watermill uses the revised transparent adult-door cutout")
			expect(map.shelters[1].art == "mill_adult" and is_equal_approx(map.shelters[1].art_door.size.y, 0.38),
				"watermill doorway bounds match the visible entrance")
		for i in range(map.shelters.size()):
			var house: HouseDef = map.shelters[i]
			var door := view.door_rect(house)
			var house_bounds := view.house_rect(house)
			if map_id == "monastery":
				expect(house_bounds.position.x >= 40.0 and house_bounds.end.x <= map.square_center.x * 2.0 - 40.0,
					"monastery shelter artwork stays inside the map: " + house.title)
			expect(door.size.y >= 61.5,
				"%s entrance remains at least 61.5 logical pixels tall" % house.title)
			if map_id == "default" and house.kind == HouseDef.Kind.CHURCH and house.art.is_empty():
				expect(door.size.y >= VillagerFigure.FIG_TOP * 0.85,
					"default church entrance approaches adult height")
			if map_id == "mill" and i == 1:
				expect(door.size.y >= VillagerFigure.FIG_TOP * 0.85,
					"watermill entrance approaches adult height")
			expect(house_bounds.position.y >= -10.0,
				"%s roof stays within the upper playable map margin" % house.title)
			if map_id == "station" and i in [0, 3]:
				expect(door.size.y >= VillagerFigure.FIG_TOP * 0.75,
					"rebuilt station entrance approaches three-quarters of actor height: " + house.title)
			if map_id == "station" and i == 1:
				expect(door.size.y >= VillagerFigure.FIG_TOP * 0.85,
					"water tower entrance approaches adult height")
				expect(house_bounds.end.x <= 700.0,
					"water tower artwork stays inside the station map edge")
			print("MAP_DOOR id=%s title=%s figure_h=%.1f door_h=%.1f door_w=%.1f house=%s" % [
				map_id, house.title, VillagerFigure.FIG_TOP, door.size.y, door.size.x, view.house_rect(house)])
		if not dir.is_empty():
			await photograph(dir, "scale-%s" % map_id)
			if map_id in ["monastery", "station"]:
				view.night = 1.0
				await wait_frames(10)
				await photograph(dir, "scale-%s-night" % map_id)
				view.night = 0.0
	Game.chapter = saved_chapter


	if not dir.is_empty():
		await start_day("a1c2")
		view = Nav.village
		var default_map: VillageDef = Game.m.village
		await wait_frames(24)
		var church: HouseDef
		for house: HouseDef in default_map.shelters:
			if house.kind == HouseDef.Kind.CHURCH:
				church = house
				break
		if church != null:
			var church_door := view.door_rect(church)
			var church_player: VillagerFigure = view.crowd.figures[Game.m.player().id]
			for figure: VillagerFigure in view.crowd.figures.values():
				figure.visible = figure == church_player
				figure.set_process(false)
				figure.set_physics_process(false)
			church_player.position = church_door.get_center() + Vector2(40.0, church_door.size.y * 0.5 + 14.0)
			church_player.state = VillagerFigure.State.IDLE
			view.follow = null
			view.frame_to(view._field, view._vp_w, 0.0, 1.5, church.pos.x)
			await wait_frames(8)
			print("CHURCH_CLOSEUP door_h=%.1f actor_h=%.1f door=%s house=%s" % [
				church_door.size.y, VillagerFigure.FIG_TOP, church_door, view.house_rect(church)])
			await photograph(dir, "church-person-door-scale")
		await start_day("a4c1")
		view = Nav.village
		var station: VillageDef = Game.m.village
		var station_home: HouseDef = station.shelters[0]
		var station_door := view.door_rect(station_home)
		var station_player: VillagerFigure = view.crowd.figures[Game.m.player().id]
		for figure: VillagerFigure in view.crowd.figures.values():
			figure.visible = figure == station_player
		station_player.set_process(false)
		station_player.set_physics_process(false)
		station_player.position = station_door.get_center() + Vector2(102.0, station_door.size.y * 0.5 + 18.0)
		station_player.state = VillagerFigure.State.IDLE
		view.follow = null
		view.frame_to(view._field, view._vp_w, 0.0, 1.5, station_home.pos.x)
		await wait_frames(8)
		print("STATION_CLOSEUP door_h=%.1f actor_h=%.1f door=%s house=%s" % [
			station_door.size.y, VillagerFigure.FIG_TOP, station_door, view.house_rect(station_home)])
		await photograph(dir, "station-person-door-scale")
		await start_day("a2c1")
		view = Nav.village
		var mill: VillageDef = Game.m.village
		var home: HouseDef = mill.shelters[0]
		var doorway := view.door_rect(home)
		var player: VillagerFigure = view.crowd.figures[Game.m.player().id]
		for figure: VillagerFigure in view.crowd.figures.values():
			figure.visible = figure == player
		player.set_process(false)
		player.set_physics_process(false)
		player.position = doorway.get_center() + Vector2(36.0, doorway.size.y * 0.5 + 12.0)
		player.state = VillagerFigure.State.IDLE
		view.follow = null
		view.frame_to(view._field, view._vp_w, 0.0, 1.5, home.pos.x)
		await wait_frames(8)
		print("MILLER_CLOSEUP door_h=%.1f actor_h=%.1f door=%s house=%s" % [
			doorway.size.y, VillagerFigure.FIG_TOP, doorway, view.house_rect(home)])
		await photograph(dir, "miller-person-door-scale")


func wood_activity_probe(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	await start_day("a1c2")
	var view := Nav.village
	var job: JobDef
	for candidate: JobDef in Game.m.jobs:
		if candidate.kind == JobDef.Kind.WOOD:
			job = candidate
			break
	expect(job != null, "chapter has a woodcutting site")
	if job == null:
		return
	var figure: VillagerFigure = view.crowd.figures[Game.m.player().id]
	figure.position = view.crowd.job_spot(Game.m.job_index(&"wood"), Game.m.player().id)
	figure.look_at_x(job.pos.x, 0.0)
	expect(figure.position.distance_to(job.pos) >= 20.0, "woodcutter stands beside the woodpile with room for the axe")
	figure.set_working(true, "axe")
	figure._work = 0.87
	view.jobs_layer._wood_chips.clear()
	view.jobs_layer._wood_phase.erase(figure.get_instance_id())
	view.jobs_layer._step_wood_work(1.0 / 60.0)
	expect(view.jobs_layer._wood_chips.is_empty(), "wood chips wait for the axe impact phase")
	figure._work = 0.89
	view.jobs_layer._step_wood_work(1.0 / 60.0)
	expect(view.jobs_layer._wood_chips.size() == 4, "axe impact releases four visible wood chips")
	expect(view.jobs_layer._wood_site_pulses.has(Game.m.job_index(&"wood")), "woodpile reacts with a brief impact pulse")
	expect(Sfx.SOUNDS.has(&"hammer"), "wood impact uses a registered impact sound")
	view.follow = null
	view.frame_to(view._field, view._vp_w, 0.0, 2.0, job.pos.x)
	await wait_frames(3)
	figure._work = FolkMotion.WOOD_IMPACT
	figure._update_field_work()
	var rig := figure._field_work
	expect(rig.visible and rig._item != null, "woodcutter shows the axe prop during the contact pose")
	expect(rig.blade_error() <= 2.0, "the blade contacts the log")
	expect(rig._near_arm[2].distance_to(rig._grip) <= 0.25
		and rig._far_arm[2].distance_to(rig._other_grip) <= 0.25,
		"both hands hold the axe at impact")
	for arm: PackedVector2Array in [rig._near_arm, rig._far_arm]:
		expect(is_equal_approx(arm[0].distance_to(arm[1]), rig._size.y * FieldWorkRig.UPPER_ARM)
			and is_equal_approx(arm[1].distance_to(arm[2]), rig._size.y * FieldWorkRig.LOWER_ARM),
			"arm lengths stay fixed at impact")
	await photograph(dir, "wood-impact")
	figure.set_working(false)


func simultaneous_routes() -> void:
	await start_day("a1c2")
	expect(Nav.host.current is DayScreen, "Fog opens at playable DayScreen")
	if not Nav.host.current is DayScreen:
		return
	var view := Nav.village
	var crowd := view.crowd
	var terrain := crowd.navigation()
	var target_by_figure: Dictionary[VillagerFigure, Vector2] = {}
	var old_by_figure: Dictionary[VillagerFigure, Vector2] = {}
	var waypoints := [Vector2(270, 424), Vector2(575, 371), Vector2(290, 320),
		Vector2(480, 438), Vector2(227, 366), Vector2(437, 337)]
	crowd.day_life = false
	Juice.instant = false
	var i := 0
	for figure: VillagerFigure in crowd.figures.values():
		var destination := terrain.nearest_ground(waypoints[i % waypoints.size()])
		var start_walkable := terrain.is_walkable(figure.position)
		var planned_route := terrain.path(figure.position, destination) if destination.is_finite() else PackedVector2Array()
		print("SIMULTANEOUS_ROUTE actor=%d name=%s map=%s start=%s start_ok=%s target=%s target_ok=%s points=%d" % [
			i, figure.who, view.def.resource_path, figure.position, start_walkable, destination,
			terrain.is_walkable(destination), planned_route.size()])
		if not start_walkable:
			for obstacle: VillageNavigation.Obstacle in terrain.obstacles:
				if obstacle.bounds.has_point(figure.position) and Geometry2D.is_point_in_polygon(figure.position, obstacle.polygon):
					print("SIMULTANEOUS_ROUTE_BLOCK actor=%s obstacle=%s bounds=%s" % [figure.who, obstacle.id, obstacle.bounds])
		expect(start_walkable, "%s begins route on walkable ground at %s" % [figure.who, figure.position])
		expect(figure.walk_to(destination), "actor %d starts route to %s" % [i, destination])
		target_by_figure[figure] = destination
		old_by_figure[figure] = figure.position
		i += 1
	var actor: VillagerFigure = crowd.figures[0]
	var phase_time := 0.0
	var rerouted := false
	while phase_time < 7.0:
		await get_tree().process_frame
		phase_time += get_process_delta_time()
		for figure: VillagerFigure in target_by_figure:
			var now := figure.position
			var prior := old_by_figure[figure]
			if now.distance_squared_to(prior) > 0.0001:
				expect(terrain.is_walkable(now) and terrain.segment_clear(prior, now),
					"%s crossed ground geometry from %s to %s" % [figure.who, prior, now])
			old_by_figure[figure] = now
		if phase_time > 0.32 and not rerouted:
			rerouted = true
			target_by_figure[actor] = terrain.nearest_ground(Vector2(563, 368))
			expect(actor.walk_to(target_by_figure[actor]), "retarget on mid-stride")
	for figure: VillagerFigure in target_by_figure:
		expect(figure.position.distance_to(target_by_figure[figure]) < 1.0, "%s arrived at final point" % figure.who)
	var door := terrain.entry(0)
	var near := terrain.nearest_ground(door + Vector2(0, 20))
	actor.restore_alive(near)
	actor.enter_shelter(door, true)
	await get_tree().create_timer(0.77).timeout
	expect(actor.shelter_position == VillagerFigure.ShelterPosition.INSIDE and not actor.visible and actor.position.distance_to(door) < 1.0,
		"selected actor disappeared at threshold after movement")
	actor.exit_shelter(door, near)
	await get_tree().create_timer(0.55).timeout
	expect(actor.shelter_position == VillagerFigure.ShelterPosition.OUTSIDE and actor.visible and actor.position.distance_to(near) < 1.0,
		"selected actor exits at its own threshold")
	Game.release(&"qa_day")


## Проверяет весь путь от среднего сбора главы до настроения и ночного решения жителей.
func provision_story_probe() -> void:
	var config := (load("res://config/balance_7.tres") as GameConfig).duplicate() as GameConfig
	config.players = 12
	config.monsters = 1
	var m := Match.new()
	var stable_cast: Array[int] = []
	stable_cast.assign(range(11))
	m.cast = stable_cast
	m.start(config, 98122)
	m.begin_day()
	var humans: Array[Villager] = []
	var monsters: Array[Villager] = []
	for v: Villager in m.alive():
		m.feelings.set_f(v.id, Feelings.F.HOPE, 0.35)
		m.feelings.set_f(v.id, Feelings.F.TRUST, 0.20)
		m.feelings.set_f(v.id, Feelings.F.DESPAIR, 0.25)
		if v.is_upyr:
			monsters.append(v)
		else:
			humans.append(v)
	expect(not humans.is_empty() and not monsters.is_empty(), "campaign supplies fixture contains humans and an upyr")

	# Порог усредняет завершённые дни главы; границы 0.35 и 0.70 должны быть однозначными.
	m.resource_total_by_kind.fill(100)
	m.resource_day_active = true
	m.resource_day_count = 0
	m.resource_day_sum = 0.0
	m.resource_done_by_kind.fill(70)
	expect(is_equal_approx(m.resource_average(), 0.70) and m.resource_grade() == "steady",
		"70% chapter supply grade is steady")
	m.resource_done_by_kind.fill(35)
	expect(is_equal_approx(m.resource_average(), 0.35) and m.resource_grade() == "mixed",
		"35% chapter supply grade is mixed")
	m.resource_done_by_kind.fill(34)
	expect(m.resource_average() < 0.35 and m.resource_grade() == "scarce",
		"below 35% chapter supply grade is scarce")

	# След главы выбирается по ближайшей предыдущей записи и не протекает назад.
	var prior_memory := Save.campaign_memory.duplicate(true)
	Save.campaign_memory.assign([
		{"ch": "a1c1", "kind": "provisions_scarce", "who": -1, "day": 28, "knew": []},
		{"ch": "a1c2", "kind": "provisions_steady", "who": -1, "day": 74, "knew": []},
	])
	expect(Campaign.provision_before("a1c1").is_empty(), "first chapter has no supply legacy")
	expect(Campaign.provision_before("a1c2") == "scarce" and Campaign.provision_before("a1c3") == "steady",
		"next chapter reads the latest prior supply grade")
	Save.campaign_memory.assign(prior_memory)

	var steady_ok := true
	var steady_details := PackedStringArray()
	for v: Villager in humans:
		m.feelings.set_f(v.id, Feelings.F.HOPE, 0.35)
		m.feelings.set_f(v.id, Feelings.F.TRUST, 0.20)
		m.feelings.set_f(v.id, Feelings.F.DESPAIR, 0.25)
	m.provision_legacy = "steady"
	Campaign.apply_provision_legacy(m)
	for v: Villager in humans:
		var hope_gain := m.feelings.get_f(v.id, Feelings.F.HOPE) - 0.35
		var trust_gain := m.feelings.get_f(v.id, Feelings.F.TRUST) - 0.20
		var despair_change := m.feelings.get_f(v.id, Feelings.F.DESPAIR) - 0.25
		steady_details.append("%s persona=%d hope=%.3f trust=%.3f despair=%.3f" % [v.name, v.persona, hope_gain, trust_gain, despair_change])
		steady_ok = steady_ok and hope_gain >= 0.071 and hope_gain <= 0.157 \
			and trust_gain >= 0.041 and trust_gain <= 0.071 and is_equal_approx(despair_change, -0.10)
	for v: Villager in monsters:
		steady_ok = steady_ok and is_equal_approx(m.feelings.get_f(v.id, Feelings.F.HOPE), 0.35) \
			and is_equal_approx(m.feelings.get_f(v.id, Feelings.F.TRUST), 0.20) \
			and is_equal_approx(m.feelings.get_f(v.id, Feelings.F.DESPAIR), 0.25)
	expect(steady_ok, "strong previous supplies raise human hope and trust, lower despair, and leave the upyr unchanged")
	if not steady_ok:
		print("PROVISION_STEADY_DETAILS " + " | ".join(steady_details))

	var mixed_ok := true
	for v: Villager in m.alive():
		m.feelings.set_f(v.id, Feelings.F.HOPE, 0.35)
		m.feelings.set_f(v.id, Feelings.F.TRUST, 0.20)
		m.feelings.set_f(v.id, Feelings.F.DESPAIR, 0.25)
	m.provision_legacy = "mixed"
	Campaign.apply_provision_legacy(m)
	for v: Villager in humans:
		var hope_gain := m.feelings.get_f(v.id, Feelings.F.HOPE) - 0.35
		mixed_ok = mixed_ok and hope_gain >= 0.023 and hope_gain <= 0.053 \
			and is_equal_approx(m.feelings.get_f(v.id, Feelings.F.TRUST), 0.20) \
			and is_equal_approx(m.feelings.get_f(v.id, Feelings.F.DESPAIR), 0.25)
	for v: Villager in monsters:
		mixed_ok = mixed_ok and is_equal_approx(m.feelings.get_f(v.id, Feelings.F.HOPE), 0.35)
	expect(mixed_ok, "mixed previous supplies add a smaller hope effect for humans only")

	var scarce_ok := true
	for v: Villager in m.alive():
		m.feelings.set_f(v.id, Feelings.F.HOPE, 0.35)
		m.feelings.set_f(v.id, Feelings.F.TRUST, 0.20)
		m.feelings.set_f(v.id, Feelings.F.DESPAIR, 0.25)
	m.provision_legacy = "scarce"
	Campaign.apply_provision_legacy(m)
	for v: Villager in humans:
		var despair_gain := m.feelings.get_f(v.id, Feelings.F.DESPAIR) - 0.25
		scarce_ok = scarce_ok and is_equal_approx(m.feelings.get_f(v.id, Feelings.F.HOPE), 0.29) \
			and despair_gain >= 0.139 and despair_gain <= 0.169 \
			and is_equal_approx(m.feelings.get_f(v.id, Feelings.F.TRUST), 0.20)
	for v: Villager in monsters:
		scarce_ok = scarce_ok and is_equal_approx(m.feelings.get_f(v.id, Feelings.F.DESPAIR), 0.25)
	expect(scarce_ok, "scarce previous supplies raise human despair and do not alter the upyr")
	expect(L.t("supply.legacy.scarce").contains("реке") and L.t("supply.legacy.steady").contains("доверие"),
		"prologue text names the story consequence for scarce and strong supplies")

	# Сильное отчаяние должно перейти в реальный ночной план похода к реке.
	var director := Director.new()
	director.attach(m)
	for v: Villager in m.alive_bots():
		m.feelings.set_f(v.id, Feelings.F.DESPAIR, 0.50)
	director._plan_wander()
	var none_before_supply := m.wander_plan.is_empty()
	for v: Villager in m.alive_bots():
		m.feelings.set_f(v.id, Feelings.F.DESPAIR, 0.50)
	m.provision_legacy = "scarce"
	Campaign.apply_provision_legacy(m)
	director._plan_wander()
	expect(none_before_supply and not m.wander_plan.is_empty(),
		"scarce carryover can change the next night's resident plan to seek the river voice")

	m.provision_legacy = ""


## Проверяет попадание рабочих звуков в игровой цикл и их пространственную точку.
func work_sound_probe() -> void:
	await start_day("a1c2")
	var view := Nav.village
	var layer := view.jobs_layer
	var actor: VillagerFigure = view.crowd.figures.get(0)
	if actor == null:
		expect(false, "work sound probe finds the player")
		return
	var old_position := actor.position
	var expected := {
		JobDef.Kind.WATER: ["bucket", "water_drip", 0.34],
		JobDef.Kind.WOOD: ["axe", "hammer", 0.88],
		JobDef.Kind.LAMP: ["can", "candle_wick", FieldWorkRig.POUR],
		JobDef.Kind.FISH: ["oar", "water_drip", FieldWorkRig.CAST_LANDS],
		JobDef.Kind.TALISMAN: ["chalk", "scratch", 0.42],
	}
	for kind: int in expected:
		var job_index := -1
		for i in Game.m.jobs.size():
			if Game.m.jobs[i].kind == kind:
				job_index = i
				break
		expect(job_index >= 0, "chapter a1c2 contains work kind %s" % JobDef.Kind.keys()[kind])
		if job_index < 0:
			continue
		var job: JobDef = Game.m.jobs[job_index]
		var cue: Array = expected[kind]
		actor.position = job.pos
		actor.set_working(true, String(cue[0]))
		var instance_id := actor.get_instance_id()
		var contact_phase := float(cue[2])
		var expected_site := layer._work_sound_position(actor, String(cue[0]))
		layer._work_sound_phase[instance_id] = contact_phase - 0.02
		actor._work = contact_phase + 0.02
		Sfx.played.clear()
		layer._step_work_sounds()
		expect(Sfx.played.has(StringName(cue[1])), "%s contact plays %s" % [cue[0], cue[1]])
		var spatial_players := view.find_children("*", "AudioStreamPlayer2D", false, false)
		expect(not spatial_players.is_empty(), "%s sound is positioned in the village map" % cue[0])
		if not spatial_players.is_empty():
			var player := spatial_players.back() as AudioStreamPlayer2D
			expect(player.max_distance >= 400.0 and player.stream != null,
				"%s sound has an audible radius and a loaded recording" % cue[0])
			expect(player.position.distance_to(expected_site) <= 1.0,
				"%s sound is anchored to its interaction point" % cue[0])
		actor.set_working(false)
		layer._work_sound_phase.erase(instance_id)
	actor.position = old_position


func check_ground_bottom(view: VillageView, label: String) -> void:
	var local_bottom := view.ground_draw_bottom_local()
	var screen_bottom := view.to_global(Vector2(0.0, local_bottom)).y
	expect(screen_bottom >= get_viewport().get_visible_rect().end.y - 1.0,
		"%s map ground does not reach the bottom edge (%.1f px)" % [label, screen_bottom])
	if DisplayServer.get_name() == "headless":
		print("GROUND_TEXTURE_CHECK_SKIPPED_HEADLESS %s" % label)
		return
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if image == null or image.is_empty():
		expect(false, "%s map bottom could not be inspected" % label)
		return
	var texture_range := 0.0
	for offset in range(6, mini(50, image.get_height()), 4):
		var darkest := INF
		var brightest := -INF
		for x in range(8, image.get_width() - 8, 8):
			var c := image.get_pixel(x, image.get_height() - offset)
			var luma := c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722
			darkest = minf(darkest, luma)
			brightest = maxf(brightest, luma)
		texture_range = maxf(texture_range, brightest - darkest)
	expect(texture_range > 0.008,
		"%s map bottom is a flat strip, not visible ground texture (range %.4f)" % [label, texture_range])


func photograph(dir: String, name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var result := get_viewport().get_texture().get_image().save_png(dir.path_join(name + ".png"))
	expect(result == OK, "capture " + name)


func photo_film(dir: String) -> void:
	Nav.show_menu()
	Juice.instant = false
	await get_tree().create_timer(2.1).timeout
	await photograph(dir, "menu")
	var menu := Nav.host.current as MenuScreen
	var online := menu.find_child("Online", true, false) as Button
	expect(online != null and online.disabled, "Online remains an inactive tile")
	menu._advance_menu_art()
	await get_tree().create_timer(2.6).timeout
	expect(menu._menu_art_front == 1 and menu._menu_art_nodes[0].texture == null,
		"menu crossfade finished and old frame was released")
	await photograph(dir, "menu-rotation")
	for kind: String in Glyph.KINDS:
		expect(PhotoArt.CELLS.has(kind), "photographic icon " + kind)
	Nav.show_settings()
	await get_tree().create_timer(0.8).timeout
	await photograph(dir, "settings")
	Nav.show_campaign()
	await get_tree().create_timer(0.8).timeout
	await photograph(dir, "campaign")
	Nav.show_howto()
	await get_tree().create_timer(0.85).timeout
	var guide := Nav.host.current as HowToScreen
	expect(guide != null, "real tutorial screen")
	if guide != null:
		for i in range(guide.page_count()):
			await get_tree().create_timer(0.65).timeout
			await photograph(dir, "guide-%d" % (i + 1))
			if i == 4:
				var row := guide.find_child("Row_mark_death", true, false) as Button
				if row != null:
					row.pressed.emit()
					await wait_frames(4)
					await photograph(dir, "guide-clue")
			if i < guide.page_count() - 1:
				guide.next_page()
	Juice.instant = true
	await start_day("a1c2")
	Juice.instant = false
	var view := Nav.village
	await get_tree().create_timer(1.0).timeout
	expect(view._photo_ground, "Fog uses its new landscape")
	expect(view.jobs_layer._sites.size() == Game.m.jobs.size()
		and view.jobs_layer._sites.all(func(site: VillageProp) -> bool: return site.get_parent() == view.crowd),
		"physical resource props share field depth sorting")
	await photograph(dir, "fog-play")
	view.set_map_markers(true)
	await get_tree().create_timer(1.0).timeout
	await photograph(dir, "fog-markers")
	var fish := Game.m.job_index(&"fish")
	if fish >= 0:
		view.set_map_markers(true)
		view.pan_by(480.0)
		view.jobs_layer.focus_job(fish)
		await wait_frames(2)
		var fish_sign := view.jobs_layer.sign_rect_global(fish)
		var fish_purpose := view.jobs_layer._purpose_text(Game.m.jobs[fish])
		var field := view.field_rect_global().grow(-5.0)
		expect(fish_sign.has_area() and field.intersection(fish_sign).get_area() >= fish_sign.get_area() * 0.98,
			"focused offscreen resource keeps a full sign inside the map frame")
		expect(fish_sign.size.x >= 218.0 and fish_sign.size.y >= 78.0
			and fish_purpose.contains("10 п.п.") and fish_purpose.contains("12 п.п."),
			"fish marker shows a readable explanation of the next catch (%s)" % fish_purpose)
		await photograph(dir, "resource-purpose-fish")


	var prior_event := Game.m.night_event
	Game.m.night_event = Match.Event.RAIN
	var rainy_wood := Game.m.resource_info_line(JobDef.Kind.WOOD)
	expect(rainy_wood.contains("риск −0 п.п."), "rainy resource explanation reports zero wood risk reduction")
	Game.m.night_event = prior_event
	view.set_weather({"active": true, "precip": Weather.Precip.RAIN, "power": 0.78, "wind": 0.66, "fog": 0.30})
	view.pan_by(-315.0)
	await get_tree().create_timer(1.5).timeout
	await photograph(dir, "fog-rain")
	await door_film(dir, "izba", 1)
	for id: String in ["a2c1", "a3c1", "a4c1"]:
		Juice.instant = true
		await start_day(id)
		Juice.instant = false
		var landscape := view.ground_texture()
		expect(landscape != null and landscape.get_width() >= 1000 and landscape.get_height() >= 700,
			id + " has a full-resolution landscape layer")
		await get_tree().create_timer(1.0).timeout
		await photograph(dir, id + "-day")
		view.set_mood(0.97, 0.58)
		await get_tree().create_timer(0.85).timeout
		await photograph(dir, id + "-night")
		await door_film(dir, id, 3 if id == "a2c1" else 1)
	Game.release(&"qa_day")


func marker_map_audit(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	expect(JobLayer.JOB_ICON_EXTENT >= 36.0,
		"resource task icons use the enlarged screen-readable size")
	for chapter: String in ["a1c2", "a2c1", "a3c1", "a4c1"]:
		await start_day(chapter)
		var view := Nav.village
		view.set_map_markers(true)
		if chapter == "a1c2":
			for i in view.def.shelters.size():
				var house: HouseDef = view.def.shelters[i]
				var art: Array = view._art(house)
				var texture := view._tex.get(String(art[0]) + "_day") as Texture2D
				expect(not house.art.is_empty() and texture != null,
					"chapter 2 structure %d loads its bespoke artwork" % i)
				print("CHAPTER_STRUCTURE index=%d id=%s art=%s texture=%s bounds=%s" % [
					i, house.title, house.art, texture.resource_path if texture != null else "missing", view.house_rect(house)])
		for job: JobDef in Game.m.jobs:
			var prop_height := JobLayer.station_height(job)
			expect(prop_height >= 36.0 and prop_height <= 64.0,
				"%s %s work prop stays within the adult-scale range" % [chapter, JobLayer.key_for(job.kind)])
			if job.kind == JobDef.Kind.WATER:
				expect(prop_height <= 44.0, "%s water bucket remains below half adult height" % chapter)
			elif job.kind == JobDef.Kind.WOOD:
				expect(prop_height <= 40.0, "%s firewood stack remains below half adult height" % chapter)
		Nav.bubbles.clear()
		await wait_frames(4)
		view.crowd._layout_name_plaques()
		view.jobs_layer.invalidate_markers()
		await wait_frames(2)
		view.crowd._layout_name_plaques()
		var field := view.field_rect_global().grow(-5.0)
		var hud := Rect2()
		if Nav.host.current is DayScreen:
			var day := Nav.host.current as DayScreen
			if is_instance_valid(day.field_hud_panel) and day.field_hud_panel.is_visible_in_tree():
				hud = day.field_hud_panel.get_global_rect()
		var safe := field
		if hud.has_area():
			safe.end.y = minf(safe.end.y, hud.position.y - 5.0)
			safe.size.y = maxf(0.0, safe.end.y - safe.position.y)
		var signs: Array[Rect2] = []
		var expanded_signs := 0
		for i in Game.m.jobs.size():
			var marker := view.jobs_layer.sign_rect_global(i)
			var anchor := view.get_global_transform_with_canvas() * JobLayer.station_anchor(Game.m.jobs[i])
			if view.field_rect_global().grow(12.0).has_point(anchor):
				expect(marker.has_area(), "%s visible work site %s keeps its task marker" % [chapter, Game.m.jobs[i].id])
			if not marker.has_area():
				continue
			print("MARKER_TETHER chapter=%s job=%s gap=%.1fpx" % [chapter, Game.m.jobs[i].id, marker.get_center().distance_to(anchor)])
			signs.append(marker)
			if marker.size.x > JobLayer.COMPACT_W + 1.0:
				expanded_signs += 1
			expect(safe.encloses(marker), "%s task marker %s stays in the field and clear of lower controls" % [chapter, Game.m.jobs[i].id])
			for figure: VillagerFigure in view.crowd.figures.values():
				if not figure.is_visible_in_tree() or not figure.at_field_edge_or_inside():
					continue
				expect(not marker.intersects(figure.body_rect_global()),
						"%s task marker %s avoids resident %s" % [chapter, Game.m.jobs[i].id, str(figure.who)])
				if figure.map_show_name:
					expect(not marker.intersects(figure.label_rect_global()),
						"%s task marker %s avoids resident name %s" % [chapter, Game.m.jobs[i].id, str(figure.who)])
		for i in signs.size():
			for j in range(i + 1, signs.size()):
				expect(not signs[i].intersects(signs[j]), "%s task markers %d and %d stay separate" % [chapter, i, j])
		var labels: Array[Rect2] = []
		for figure: VillagerFigure in view.crowd.figures.values():
			if not figure.map_show_name or not figure.is_visible_in_tree():
				continue
			var label := figure.label_rect_global()
			expect(field.encloses(label), "%s resident name %s stays on screen" % [chapter, str(figure.who)])
			for marker: Rect2 in signs:
				expect(not marker.intersects(label), "%s resident name %s avoids task markers" % [chapter, str(figure.who)])
			for obstacle: Rect2 in labels:
				expect(not obstacle.intersects(label), "%s resident name plaques stay separate" % chapter)
			labels.append(label)
		var shelter_labels: Array[Rect2] = []
		for i in view.open_count:
			var plaque := view.shelter_label_rect_global(i)
			if not view.field_rect_global().intersects(plaque):
				continue
			expect(safe.encloses(plaque), "%s shelter label %d stays in the field" % [chapter, i])
			for other_plaque: Rect2 in shelter_labels:
				expect(not plaque.intersects(other_plaque), "%s shelter labels stay separate" % chapter)
			for marker: Rect2 in signs:
				expect(not marker.intersects(plaque), "%s shelter label %d avoids task markers" % [chapter, i])
			for figure: VillagerFigure in view.crowd.figures.values():
				if figure.is_visible_in_tree() and figure.at_field_edge_or_inside():
					if plaque.intersects(figure.body_rect_global()):
						var base_rect := view._shelter_label_base_rect_local(i)
						var map_transform := view.get_global_transform_with_canvas()
						var base_origin := map_transform * base_rect.position
						var plaque_shift := plaque.position - base_origin
						print("SHELTER_LABEL_BODY_OVERLAP chapter=%s house=%d label=%s resident=%s body=%s" % [
							chapter, i, plaque, str(figure.who), figure.body_rect_global()])
						print("SHELTER_LABEL_SHIFT chapter=%s house=%d base=%s screen_shift=%s" % [chapter, i, base_rect, plaque_shift])
					expect(not plaque.intersects(figure.body_rect_global()), "%s shelter label %d avoids residents" % [chapter, i])
					if figure.map_show_name:
						expect(not plaque.intersects(figure.label_rect_global()), "%s shelter label %d avoids resident names" % [chapter, i])
			shelter_labels.append(plaque)
		var npc_labels: Array[Rect2] = []
		for npc: Npc in view.crowd.npcs.values():
			if not npc.visible or (not view.show_all_markers and npc._glow <= 0.0):
				continue
			var label := npc.label_rect_global()
			if not view.field_rect_global().intersects(label):
				continue
			expect(safe.encloses(label), "%s host label %s stays inside the field" % [chapter, npc.who])
			var label_offset := label.get_center().distance_to(npc.get_global_transform_with_canvas().origin)
			expect(label_offset <= Crowd.MAX_NPC_LABEL_OFFSET + 36.0, "%s host label %s stays within tether reach: %.1f px" % [chapter, npc.who, label_offset])
			if label.intersects(npc.body_rect_global()):
				print("HOST_LABEL_OWNER_OVERLAP chapter=%s host=%s label=%s body=%s shift=%s" % [chapter, npc.who, label, npc.body_rect_global(), npc.label_shift])
			expect(not label.intersects(npc.body_rect_global()), "%s host label %s clears its owner" % [chapter, npc.who])
			for marker: Rect2 in signs:
				expect(not marker.intersects(label), "%s host label %s avoids task markers" % [chapter, npc.who])
			for plaque: Rect2 in shelter_labels:
				expect(not plaque.intersects(label), "%s host label %s avoids shelter labels" % [chapter, npc.who])
			for figure: VillagerFigure in view.crowd.figures.values():
				if not figure.is_visible_in_tree() or not figure.at_field_edge_or_inside():
					continue
				if label.intersects(figure.body_rect_global()):
					print("HOST_LABEL_BODY_OVERLAP chapter=%s host=%s resident=%s label=%s body=%s offset=%.1f" % [
						chapter, npc.who, str(figure.who), label, figure.body_rect_global(), label_offset])
				expect(not label.intersects(figure.body_rect_global()), "%s host label %s avoids residents" % [chapter, npc.who])
				if figure.map_show_name:
					expect(not label.intersects(figure.label_rect_global()), "%s host label %s avoids resident names" % [chapter, npc.who])
			for other: Rect2 in npc_labels:
				expect(not label.intersects(other), "%s host labels stay separate" % chapter)
			npc_labels.append(label)
		print("MARKER_MAP_AUDIT chapter=%s jobs=%d visible_signs=%d names=%d hud=%s" % [
			chapter, Game.m.jobs.size(), signs.size(), labels.size() + npc_labels.size(), hud])
		expect(expanded_signs == 0,
			"%s all-markers mode keeps task cards compact until a job is selected" % chapter)
		await photograph(dir, chapter + "-all-markers")
		if Game.m.jobs.size() >= 3:
			view.jobs_layer.focused_job = 0
			view.jobs_layer.suggested_job = 1
			view.jobs_layer.progress_job = 2
			view.jobs_layer.invalidate_markers()
			await wait_frames(2)
			var details := 0
			for i in Game.m.jobs.size():
				if view.jobs_layer._wants_caption(i):
					details += 1
			expect(details == 1 and view.jobs_layer._wants_caption(2) and view.jobs_layer._shows_purpose(2),
				"%s only the active job gets one expanded detail card" % chapter)
			var detail_rect := view.jobs_layer.sign_rect_global(2)
			expect(safe.encloses(detail_rect),
				"%s expanded task card stays inside the usable map frame" % chapter)
			if Nav.bubbles != null:
				for bubble: Bubbles.Bubble in Nav.bubbles.alive():
					if field.intersects(bubble.rect):
						expect(not detail_rect.intersects(bubble.rect.grow(8.0)),
							"%s expanded task card clears dialogue bubbles" % chapter)
			if Nav.host.current is DayScreen:
				var detail_day := Nav.host.current as DayScreen
				if is_instance_valid(detail_day.hint) and detail_day.hint.is_visible_in_tree():
					expect(not detail_rect.intersects(detail_day.hint.get_global_rect().grow(6.0)),
						"%s expanded task card clears tutorial hint" % chapter)
			var detail_reason := view.jobs_layer._purpose_text(Game.m.jobs[2])
			var detail_font_size := maxi(9, roundi(float(JobLayer.PURPOSE_SIZE) * ThemeFactory.text_scale))
			var detail_text_width := maxf(100.0, detail_rect.size.x - JobLayer.PURPOSE_TEXT_GUTTER)
			var detail_text_height := ThemeFactory.font_bold().get_multiline_string_size(detail_reason,
				HORIZONTAL_ALIGNMENT_LEFT, detail_text_width, detail_font_size, -1, JobLayer.PURPOSE_BREAKS).y
			expect(detail_rect.size.y + 0.5 >= detail_text_height + 48.0,
				"%s expanded task card fits its full wrapped purpose text (card %.1f, text %.1f)" % [chapter, detail_rect.size.y, detail_text_height])
			await photograph(dir, chapter + "-single-detail")
			view.jobs_layer.focused_job = -1
			view.jobs_layer.suggested_job = -1
			view.jobs_layer.progress_job = -1
			view.jobs_layer.invalidate_markers()


func resource_marker_probe(dir: String) -> void:
	var water_prop := JobDef.new()
	water_prop.kind = JobDef.Kind.WATER
	var wood_prop := JobDef.new()
	wood_prop.kind = JobDef.Kind.WOOD
	expect(is_equal_approx(JobLayer.station_height(water_prop), 42.0),
		"water bucket prop uses the reduced adult-scale height")
	expect(is_equal_approx(JobLayer.station_height(wood_prop), 38.0),
		"firewood prop stays below half the adult figure height")
	# Полевая проверка должна показывать учебную карточку независимо от сохранённой истории тестера.
	for hint_id: String in ["day", "guide_contact", "guide_move", "guide_supplies", "guide_skip"]:
		Save.hints_seen.erase(hint_id)
	await start_day("a1c2")
	var day := Nav.host.current as DayScreen
	if day != null and is_instance_valid(day.field_hud_panel):
		Nav.toast("Утром улов меняет надежду жителей.", 2.0)
		await wait_frames(2)
		var toast_panel := Nav.get("_toast_panel") as PanelContainer
		var toast_rect := toast_panel.get_global_rect() if is_instance_valid(toast_panel) else Rect2()
		var hud_rect := day.field_hud_panel.get_global_rect()
		expect(toast_rect.has_area() and toast_rect.end.y <= hud_rect.position.y - 8.0,
			"temporary notifications stay above the lower day controls")
		if is_instance_valid(day.hint) and day.hint.is_visible_in_tree():
			expect(not toast_rect.intersects(day.hint.get_global_rect()),
				"temporary notifications stay clear of the active tutorial hint")
		await photograph(dir, "notification-above-hud")
		if is_instance_valid(toast_panel):
			toast_panel.modulate.a = 0.0
			var toast_tween := Nav.get("_toast_motion") as Tween
			if toast_tween != null:
				toast_tween.kill()
	if day != null and not Nav.village.def.shelters.is_empty():
		var ward_marker := JobDef.new()
		ward_marker.kind = JobDef.Kind.TALISMAN
		ward_marker.house = 0
		var expected_marker := L.t("job.talisman.marker").format({"house": Nav.village._title(0)})
		expect(Nav.village.jobs_layer._marker_title(ward_marker) == expected_marker,
			"ward task marker identifies both the repair and its house")
	var tutorial_rect := Rect2()
	var tutorial_visible := false
	if day != null and is_instance_valid(day.hint) and day.hint.is_visible_in_tree():
		var tree := get_tree()
		var initial_size := tree.root.size
		var initial_scale := tree.root.content_scale_factor
		for profile: Vector2i in [Vector2i(432, 936), Vector2i(720, 1280), Vector2i(1080, 2340)]:
			tree.root.size = profile
			await wait_frames(3)
			Nav.frame.refresh()
			await wait_frames(3)
			day._reposition_hint()
			var hint_rect := day.hint.get_global_rect()
			var local_hint_rect := Rect2(day.hint.position, day.hint.size)
			expect(day.hint.size.x <= 420.5,
				"%dx%d day tutorial hint leaves more of the village visible" % [profile.x, profile.y])
			expect(day.hint_bounds().encloses(local_hint_rect),
				"%dx%d day tutorial hint stays inside the map field" % [profile.x, profile.y])
			if is_instance_valid(day.journal_button) and day.journal_button.is_visible_in_tree():
				expect(not hint_rect.intersects(day.journal_button.get_global_rect()),
					"%dx%d day tutorial hint does not cover the journal row" % [profile.x, profile.y])
		tutorial_rect = day.hint.get_global_rect()
		tutorial_visible = true
		tree.root.size = initial_size
		tree.root.content_scale_factor = initial_scale
		await wait_frames(3)
		Nav.frame.refresh()
		await wait_frames(3)
	elif day != null:
		var contact := day.get("_guide_contact") as Control
		if is_instance_valid(contact) and contact.is_visible_in_tree():
			tutorial_rect = contact.get_global_rect()
			tutorial_visible = true
		else:
			var chapter_strip := day.get("_chapter_strip") as Control
			if is_instance_valid(chapter_strip) and chapter_strip.is_visible_in_tree():
				tutorial_rect = chapter_strip.get_global_rect()
				tutorial_visible = true
		expect(tutorial_visible, "day tutorial guide is visible for layout acceptance")
	else:
		expect(false, "day tutorial guide is visible for layout acceptance")
	var view := Nav.village
	view.set_map_markers(true)
	var fish := Game.m.job_index(&"fish")
	if fish < 0:
		expect(false, "Fog chapter contains a fishing task")
		return
	var marker_tree := get_tree()
	var marker_initial_size := marker_tree.root.size
	for marker_profile: Vector2i in [Vector2i(432, 936), Vector2i(720, 1280), Vector2i(1080, 2340)]:
		marker_tree.root.size = marker_profile
		await wait_frames(3)
		Nav.frame.refresh()
		await wait_frames(3)
		view.pan_by(480.0)
		await wait_frames(3)
		view.crowd._layout_name_plaques()
		var safe_labels := view.field_rect_global().grow(-5.0)
		for figure: VillagerFigure in view.crowd.figures.values():
			if figure.is_visible_in_tree() and figure.map_show_name and safe_labels.intersects(figure.label_rect_global()):
				expect(safe_labels.encloses(figure.label_rect_global()),
					"%dx%d panned resident name %s stays visible" % [marker_profile.x, marker_profile.y, str(figure.who)])
		for house_index in view.open_count:
			if view.show_shelter_marker(house_index):
				var house_label := view.shelter_label_rect_global(house_index)
				if safe_labels.intersects(house_label):
					expect(safe_labels.encloses(house_label),
						"%dx%d panned shelter label %s stays visible" % [marker_profile.x, marker_profile.y, view._title(house_index)])
	marker_tree.root.size = marker_initial_size
	await wait_frames(3)
	Nav.frame.refresh()
	await wait_frames(3)
	view.pan_by(480.0)
	view.jobs_layer.focus_job(fish)
	await wait_frames(3)
	var fish_sign := view.jobs_layer.sign_rect_global(fish)
	var fish_purpose := view.jobs_layer._purpose_text(Game.m.jobs[fish])
	var field := view.field_rect_global().grow(-5.0)
	var fish_station := view.get_global_transform_with_canvas() * JobLayer.station_anchor(Game.m.jobs[fish])
	if fish_sign.has_area():
		expect(field.encloses(fish_sign), "nearby focused offscreen resource keeps its sign inside the map frame")
		expect(fish_sign.get_center().distance_to(fish_station) <= JobLayer.MARKER_REACH + 1.0,
			"focused sign stays within reach of its offscreen work station")
	else:
		expect(not view.field_rect_global().grow(12.0).has_point(fish_station),
			"a far offscreen work station has no detached edge card")
	view.frame_to(view._field, view._vp_w, 0.0, 1.0, Game.m.jobs[fish].pos.x)
	view.browsing = true
	view.jobs_layer.invalidate_markers()
	await wait_frames(2)
	fish_sign = view.jobs_layer.sign_rect_global(fish)
	await photograph(dir, "resource-purpose-fish-focused")
	expect(fish_sign.has_area() and view.field_rect_global().grow(-5.0).encloses(fish_sign),
		"focused fish task becomes visible when its station is framed")
	expect(fish_sign.size.x >= 218.0 and fish_sign.size.y >= 78.0
		and fish_purpose.contains("10 п.п.") and fish_purpose.contains("12 п.п."),
		"fish marker shows a readable explanation of the next catch (%s)" % fish_purpose)
	var marker_rects: Array[Rect2] = []
	var marker_bounds_ok := true
	var marker_hud_clear := true
	var marker_building_clear := true
	var marker_actor_clear := true
	var visible_station_markers := true
	var day_hud_rect := Rect2()
	if day != null and is_instance_valid(day.field_hud_panel) and day.field_hud_panel.is_visible_in_tree():
		day_hud_rect = day.field_hud_panel.get_global_rect()
	for i in Game.m.jobs.size():
		var marker := view.jobs_layer.sign_rect_global(i)
		var station := view.get_global_transform_with_canvas() * JobLayer.station_anchor(Game.m.jobs[i])
		if view.field_rect_global().grow(12.0).has_point(station) and not marker.has_area():
			visible_station_markers = false
			print("MISSING_RESOURCE_MARKER %s station=%s field=%s" % [Game.m.jobs[i].id, station, view.field_rect_global()])
		if marker.has_area() and view.field_rect_global().grow(12.0).has_point(station):
			var tether := marker.get_center().distance_to(station)
			expect(tether <= JobLayer.MARKER_REACH + 1.0,
				"%s work marker stays within %d px of its station (%.1f px)" % [Game.m.jobs[i].id, int(JobLayer.MARKER_REACH), tether])
		if not marker.has_area():
			continue
		marker_rects.append(marker)
		marker_bounds_ok = marker_bounds_ok and field.encloses(marker)
		if day_hud_rect.has_area() and day_hud_rect.intersects(marker):
			marker_hud_clear = false
			print("RESOURCE_MARKER_HUD_OVERLAP job=%s marker=%s hud=%s" % [Game.m.jobs[i].id, marker, day_hud_rect])
		# Dense maps may need the opaque, focused effect card to cover static scenery.
		# All ordinary plaques still stay clear of buildings and building names.
		if i != fish or not view.jobs_layer._shows_purpose(i):
			var obstacle_index := 0
			for obstacle: Rect2 in view.jobs_layer._screen_obstacles():
				if marker.intersects(obstacle):
					marker_building_clear = false
					print("RESOURCE_MARKER_OVERLAP job=%s marker=%s obstacle=%d rect=%s" % [
						Game.m.jobs[i].id, marker, obstacle_index, obstacle])
				obstacle_index += 1
		for actor: Rect2 in view.jobs_layer._actor_obstacles:
			if marker.intersects(actor):
				marker_actor_clear = false
	var job_cards_clear := true
	for i in marker_rects.size():
		for j in range(i + 1, marker_rects.size()):
			if marker_rects[i].intersects(marker_rects[j]):
				job_cards_clear = false
	expect(marker_bounds_ok, "all visible job markers stay inside the map frame")
	expect(marker_hud_clear, "resource placards stay above the lower day controls")
	expect(job_cards_clear, "job markers do not overlap one another")
	expect(marker_building_clear, "job markers avoid building art and building names")
	expect(marker_actor_clear, "job markers avoid visible residents and their names")
	expect(visible_station_markers, "visible resource stations always keep a marker")
	if tutorial_rect.has_area():
		expect(not fish_sign.intersects(tutorial_rect),
			"focused resource explanation stays clear of the tutorial card")
	var hidden_test_actor: VillagerFigure = null
	var hidden_test_id := -1
	for resident_id: int in view.crowd.figures:
		var figure: VillagerFigure = view.crowd.figures[resident_id]
		if figure.visible and not figure.is_player and figure.state == VillagerFigure.State.IDLE:
			hidden_test_actor = figure
			hidden_test_id = resident_id
			break
	if hidden_test_actor != null and not view.def.shelters.is_empty():
		var prior_position := hidden_test_actor.position
		var prior_focus := view.focused_resident
		var second_hidden_actor: VillagerFigure
		var second_prior_position := Vector2.ZERO
		var second_house: HouseDef
		var second_prop: VillageProp
		var test_house: HouseDef
		var test_foot := Vector2.ZERO
		var test_position_found := false
		for candidate_house: HouseDef in view.def.shelters + view.def.decor:
			var candidate_zone := view.house_occlusion_rect(candidate_house)
			for foot_y in range(floori(candidate_zone.end.y) - 3, floori(candidate_zone.position.y), -1):
				var candidate_foot := Vector2(candidate_zone.get_center().x, float(foot_y))
				hidden_test_actor.position = candidate_foot
				if hidden_test_actor.at_field_edge_or_inside() \
					and view.crowd._actor_behind_prop(hidden_test_actor, view.hidden_zones()):
					test_house = candidate_house
					test_foot = candidate_foot
					test_position_found = true
					break
			if test_house != null:
				break
		if not test_position_found or test_house == null:
			hidden_test_actor.position = prior_position
			expect(false, "occlusion probe places a visible resident behind a house")
			return
		hidden_test_actor.position = test_foot
		view.focused_resident = hidden_test_id
		view.crowd._layout_name_plaques()
		var actor_hit := hidden_test_actor.hit_rect_global().get_center()
		var covered_house: VillageProp = view._house_props.get(test_house)
		for resident_id: int in view.crowd.figures:
			var candidate_actor: VillagerFigure = view.crowd.figures[resident_id]
			if candidate_actor == hidden_test_actor or not candidate_actor.visible \
				or candidate_actor.state != VillagerFigure.State.IDLE:
				continue
			var candidate_prior_position := candidate_actor.position
			for candidate_house: HouseDef in view.def.shelters + view.def.decor:
				if candidate_house == test_house:
					continue
				var candidate_zone := view.house_occlusion_rect(candidate_house)
				for foot_y in range(floori(candidate_zone.end.y) - 3, floori(candidate_zone.position.y), -1):
					for foot_x: float in [candidate_zone.position.x + candidate_zone.size.x * 0.3, candidate_zone.get_center().x, candidate_zone.position.x + candidate_zone.size.x * 0.7]:
						candidate_actor.position = Vector2(foot_x, float(foot_y))
						if candidate_actor.at_field_edge_or_inside() \
							and view.crowd._actor_behind_prop(candidate_actor, view.hidden_zones()) \
							and view._covering_house(candidate_actor) == candidate_house:
							second_hidden_actor = candidate_actor
							second_prior_position = candidate_prior_position
							second_house = candidate_house
							break
					if second_hidden_actor != null:
						break
				if second_hidden_actor != null:
					break
			if second_hidden_actor != candidate_actor:
				candidate_actor.position = candidate_prior_position
			if second_hidden_actor != null:
				break
		if second_hidden_actor != null:
			view.crowd._layout_name_plaques()
		expect(not hidden_test_actor.occluded, "revealed resident is available for speech and selection")
		expect(hidden_test_actor.map_show_name and hidden_test_actor.tag.visible,
			"resident name stays visible and selectable when the body passes behind a house")
		var hidden_label_shift_px := hidden_test_actor.label_shift_screen()
		print("RESIDENT_LABEL_SHIFT name=%s screen_px=%.1f" % [hidden_test_actor.who, hidden_label_shift_px])
		expect(hidden_label_shift_px <= Crowd.MAX_LABEL_OFFSET,
			"resident name plaque stays within %.0f screen px of the figure (shift %.1f px)" % [Crowd.MAX_LABEL_OFFSET, hidden_label_shift_px])
		var hidden_label_gap := hidden_test_actor.label_rect_global().get_center().distance_to(hidden_test_actor.get_global_transform_with_canvas().origin)
		expect(hidden_label_gap <= Crowd.MAX_LABEL_OFFSET + 28.0,
			"resident name plaque remains attached after edge clamping (gap %.1f px)" % hidden_label_gap)
		expect(view.crowd.figure_at(actor_hit) == hidden_test_id,
			"resident behind a house remains selectable from its visible marker")
		expect(covered_house != null and covered_house.modulate.a >= 0.70
			and covered_house.modulate.a <= VillageView.SELECTED_OCCLUSION_ALPHA + 0.01,
			"the focused resident remains visible while the house facade stays solid")
		if second_hidden_actor != null:
			second_prop = view._house_props.get(second_house)
			expect(not second_hidden_actor.occluded and second_prop != null
				and second_prop.modulate.a >= 0.78
				and second_prop.modulate.a <= VillageView.OCCLUSION_ALPHA + 0.01,
				"another resident stays visible behind a mostly solid house facade")
			var second_label_shift_px := second_hidden_actor.label_shift_screen()
			print("RESIDENT_LABEL_SHIFT name=%s screen_px=%.1f" % [second_hidden_actor.who, second_label_shift_px])
			expect(second_label_shift_px <= Crowd.MAX_LABEL_OFFSET,
				"second resident name plaque stays within %.0f screen px of the figure (shift %.1f px)" % [Crowd.MAX_LABEL_OFFSET, second_label_shift_px])
			var second_label_gap := second_hidden_actor.label_rect_global().get_center().distance_to(second_hidden_actor.get_global_transform_with_canvas().origin)
			expect(second_label_gap <= Crowd.MAX_LABEL_OFFSET + 28.0,
				"second resident name plaque remains attached after edge clamping (gap %.1f px)" % second_label_gap)
			if day != null and is_instance_valid(day.hint):
				day.hint.hide()
			Nav.bubbles.clear()
			var revealed_bubble := Nav.bubbles.say(second_hidden_actor.who, "Я здесь, за домом.",
				second_hidden_actor.head_global(), false, second_hidden_actor)
			await wait_frames(2)
			expect(revealed_bubble != null and Nav.bubbles._speaker_on_field(revealed_bubble),
				"a resident revealed behind an unselected house can speak")
			if revealed_bubble != null:
				expect(view.field_rect_global().intersects(revealed_bubble.rect),
					"revealed resident dialogue stays anchored inside the village field")
				var nearest_dialogue_point := Vector2(
					clampf(revealed_bubble.anchor.x, revealed_bubble.rect.position.x, revealed_bubble.rect.end.x),
					clampf(revealed_bubble.anchor.y, revealed_bubble.rect.position.y, revealed_bubble.rect.end.y))
				var dialogue_gap_px := revealed_bubble.anchor.distance_to(nearest_dialogue_point)
				print("RESIDENT_DIALOGUE_GAP name=%s screen_px=%.1f" % [second_hidden_actor.who, dialogue_gap_px])
				expect(dialogue_gap_px <= 100.0,
					"resident dialogue window stays within 100 screen px of the speaker (gap %.1f px)" % dialogue_gap_px)
			var old_bubble_anchor := revealed_bubble.anchor if revealed_bubble != null else Vector2.ZERO
			var move_toward_center := signf(view.def.square_center.x - second_hidden_actor.position.x)
			if move_toward_center == 0.0:
				move_toward_center = 1.0
			second_hidden_actor.position += Vector2(move_toward_center * 24.0, 0.0)
			view.crowd._layout_name_plaques()
			Nav.bubbles.tick(0.016)
			var moved_label := second_hidden_actor.label_rect_global()
			var moved_label_gap := moved_label.get_center().distance_to(second_hidden_actor.get_global_transform_with_canvas().origin)
			expect(view.field_rect_global().encloses(moved_label)
				and moved_label_gap <= Crowd.MAX_LABEL_OFFSET + 28.0,
				"resident name plaque stays visible and tethered after movement near the field edge")
			if revealed_bubble != null:
				expect(revealed_bubble.anchor.distance_to(second_hidden_actor.head_global()) < 0.1
					and revealed_bubble.anchor.distance_to(old_bubble_anchor) >= 8.0,
					"resident dialogue follows the speaker as they move")
		else:
			expect(false, "occlusion probe places a second resident behind another house")
		await photograph(dir, "resident-behind-house-selected")
		Nav.bubbles.clear()
		hidden_test_actor.position = prior_position
		if second_hidden_actor != null:
			second_hidden_actor.position = second_prior_position
		view.focused_resident = prior_focus
		view.crowd._layout_name_plaques()
		if not view._revealed_houses.has(test_house):
			expect(covered_house == null or covered_house.modulate.a >= 0.99,
				"house facade returns to full opacity after the resident leaves")
		if second_prop != null and not view._revealed_houses.has(second_house):
			expect(second_prop.modulate.a >= 0.99,
				"unselected house facade returns to full opacity after the resident leaves")
	else:
		expect(false, "occlusion probe has an idle resident and a shelter")
	var speaker: VillagerFigure = null
	for figure: VillagerFigure in view.crowd.figures.values():
		if figure.is_visible_in_tree() and figure.at_field_edge_or_inside():
			speaker = figure
			break
	if speaker != null:
		Nav.bubbles.say(speaker.who, "Подойди к воде. До колокола ещё есть время.", speaker.head_global(), false, speaker)
		view.jobs_layer.invalidate_markers()
		await wait_frames(2)
		var live_bubbles := Nav.bubbles.alive()
		expect(not live_bubbles.is_empty(), "dialogue marker collision probe created a visible resident bubble")
		view.crowd._layout_name_plaques()
		var signs_clear := true
		var labels_clear := true
		for i in Game.m.jobs.size():
			var marker := view.jobs_layer.sign_rect_global(i)
			if marker.has_area():
				for bubble: Bubbles.Bubble in live_bubbles:
					if marker.intersects(bubble.rect):
						signs_clear = false
		for figure: VillagerFigure in view.crowd.figures.values():
			if figure.map_show_name and figure.is_visible_in_tree():
				for bubble: Bubbles.Bubble in live_bubbles:
					if figure.label_rect_global().intersects(bubble.rect):
						labels_clear = false
						print("LABEL_BUBBLE_OVERLAP resident=%s label=%s bubble=%s speaker=%s visible=%s occluded=%s" % [
							str(figure.who), str(figure.label_rect_global()), str(bubble.rect), str(bubble.who),
							str(bubble.fig != null and is_instance_valid(bubble.fig) and bubble.fig.is_visible_in_tree()),
							str(figure.occluded)])
		expect(signs_clear, "resource placards do not cover resident dialogue")
		expect(labels_clear, "resident name plaques do not cover dialogue")
		fish_sign = view.jobs_layer.sign_rect_global(fish)
		expect(fish_sign.has_area() and view.field_rect_global().grow(-5.0).encloses(fish_sign),
			"focused fish task remains reachable after avoiding a dialogue bubble")
		Nav.bubbles.clear()
		var speakers: Array[VillagerFigure] = []
		for figure: VillagerFigure in view.crowd.figures.values():
			if figure.is_visible_in_tree() and figure.at_field_edge_or_inside() and figure.map_show_name:
				speakers.append(figure)
		var first_speaker: VillagerFigure
		var second_speaker: VillagerFigure
		var closest_pair := INF
		for i in speakers.size():
			for j in range(i + 1, speakers.size()):
				var distance := speakers[i].head_global().distance_to(speakers[j].head_global())
				if distance < closest_pair:
					closest_pair = distance
					first_speaker = speakers[i]
					second_speaker = speakers[j]
		expect(first_speaker != null and second_speaker != null,
			"dense dialogue probe finds two visible residents")
		if first_speaker != null and second_speaker != null:
			Nav.bubbles.say(first_speaker.who, "Я видел свет у реки. Там кто-то был.",
				first_speaker.head_global(), false, first_speaker)
			Nav.bubbles.say(second_speaker.who, "До темноты успеем проверить дорогу.",
				second_speaker.head_global(), false, second_speaker)
			view.jobs_layer.invalidate_markers()
			await wait_frames(3)
			view.crowd._layout_name_plaques()
			var busy_bubbles := Nav.bubbles.alive()
			var bubbles_clear := busy_bubbles.size() == 2
			var bubbles_near := busy_bubbles.size() == 2
			for bubble: Bubbles.Bubble in busy_bubbles:
				var nearest := Vector2(clampf(bubble.anchor.x, bubble.rect.position.x, bubble.rect.end.x),
					clampf(bubble.anchor.y, bubble.rect.position.y, bubble.rect.end.y))
				var gap := nearest.distance_to(bubble.anchor)
				print("DENSE_BUBBLE speaker=%s rect=%s gap_px=%.1f" % [bubble.who, bubble.rect, gap])
				bubbles_near = bubbles_near and gap <= Bubbles.MAX_SPEAKER_GAP
				if not view.field_rect_global().encloses(bubble.rect):
					bubbles_clear = false
				var collisions := PackedStringArray()
				for i in Game.m.jobs.size():
					var marker := view.jobs_layer.sign_rect_global(i)
					if marker.has_area() and marker.intersects(bubble.rect):
						bubbles_clear = false
						collisions.append("job:%d" % i)
				for figure: VillagerFigure in view.crowd.figures.values():
					if figure.is_visible_in_tree() and figure.body_rect_global().intersects(bubble.rect):
						bubbles_clear = false
						collisions.append("body:%s" % str(figure.who))
					if figure.map_show_name and figure.is_visible_in_tree() \
						and figure.label_rect_global().intersects(bubble.rect):
						bubbles_clear = false
						collisions.append("name:%s" % str(figure.who))
				for house_index in view.open_count:
					if not view.show_shelter_marker(house_index):
						continue
					var shelter_label := view.shelter_label_rect_global(house_index)
					if shelter_label.has_area() and shelter_label.intersects(bubble.rect):
						bubbles_clear = false
						collisions.append("shelter:%s" % view._title(house_index))
				for other: Bubbles.Bubble in busy_bubbles:
					if other != bubble and other.rect.intersects(bubble.rect):
						bubbles_clear = false
						collisions.append("bubble:%s" % other.who)
				if not collisions.is_empty():
					print("DENSE_BUBBLE_COLLISION speaker=%s blockers=%s rect=%s" % [bubble.who, collisions, bubble.rect])
			expect(busy_bubbles.size() == 2,
				"two nearby residents keep separate visible dialogue windows")
			expect(bubbles_clear,
				"dialogue windows avoid task cards, resident and shelter labels, one another, and the field edge")
			expect(bubbles_near,
				"dense-scene dialogue remains within %d screen px of each speaker" % int(Bubbles.MAX_SPEAKER_GAP))
			await photograph(dir, "dense-dialogue-layout")
			Nav.bubbles.clear()
	else:
		expect(false, "dialogue collision probe has a visible resident")
	await photograph(dir, "resource-purpose-fish")


func door_film(dir: String, label: String, number: int) -> void:
	var seat := Match.Seat.new()
	seat.house = 0
	seat.host = Game.m.player()
	seat.queue.assign(Game.m.alive_bots().slice(0, number))
	var scene := DoorScreen.new()
	scene.role = Match.DoorRole.HOST
	scene.seat = seat
	for person: Villager in seat.queue:
		scene.pleas[person.id] = "Открой. На тропе кто-то ходит."
	Save.mark_hint("guide_door")
	Save.mark_hint("door")
	Nav.show(scene)
	await get_tree().create_timer(0.9).timeout
	expect(scene._portraits.size() == number, label + " entrance shows all requested portraits")
	await photograph(dir, label + "-door-closed")
	if number == 1 and not seat.queue.is_empty():
		var person := seat.queue[0]
		scene.show_inspection(person.id, &"voice")
		await get_tree().create_timer(0.6).timeout
		await photograph(dir, label + "-door-inspect")
	scene.open_fx.emit(0.55)
	await get_tree().create_timer(0.62).timeout
	expect(Nav.atmos._door_open.modulate.a >= 0.90, label + " open doorway artwork")
	await photograph(dir, label + "-door-open")
	if label == "izba":
		var visitors := Game.m.alive_bots()
		if visitors.size() >= 2:
			var guest_seat := Match.Seat.new()
			guest_seat.house = 0
			guest_seat.host = visitors[0]
			guest_seat.queue.assign([Game.m.player()])
			var guest_scene := DoorScreen.new()
			guest_scene.role = Match.DoorRole.GUEST
			guest_scene.seat = guest_seat
			Nav.show(guest_scene)
			await get_tree().create_timer(0.9).timeout
			expect(Nav.atmos._door_paths.closed == Atmosphere.DOOR_EXTERIOR_CLOSED_PATH,
				"guest sees the outside face of the door")
			await photograph(dir, "izba-guest-outside-closed")
			guest_scene.open_fx.emit(0.55)
			await get_tree().create_timer(0.62).timeout
			expect(Nav.atmos._door_paths.open == Atmosphere.DOOR_EXTERIOR_OPEN_PATH
				and Nav.atmos._door_open.modulate.a >= 0.90,
				"admitted guest sees the doorway open into the house")
			await photograph(dir, "izba-guest-outside-open")


## Идём через игровые действия и сохраняем первое утро, изгнание и итог партии.
func phase_film(dir: String) -> void:
	for hint: String in ["day", "night", "door", "morning", "guide_skip", "guide_door"]:
		Save.mark_hint(hint)
	await start_day("a1c2")
	Game.release(&"qa_day")
	var _morning_seen := false
	var _vote_seen := false
	var _door_seen := false
	for step in range(32):
		await wait_frames(12)
		match Game.m.phase:
			Match.Phase.DAY:
				Game.end_day()
			Match.Phase.VOTE:
				if not _vote_seen:
					_vote_seen = true
					await photograph(dir, "vote-before")
				Game.vote(-1)
				await wait_frames(6)
				await photograph(dir, "vote-result")
				Game.proceed()
			Match.Phase.NIGHT:
				Game.choose_house(0)
			Match.Phase.DOOR:
				if not _door_seen:
					_door_seen = true
					await photograph(dir, "door-real-phase")
				var seat := Game.m.player_seat()
				if seat != null and seat.host.is_player:
					var admitted: Array[int] = []
					if not seat.knockers().is_empty():
						admitted.append(seat.knockers()[0].id)
					Game.admit(admitted)
				else:
					if seat != null and not seat.decided:
						var pleas := Phrases.player_pleas()
						Game.plea(String(pleas[0].id))
					Game.proceed()
			Match.Phase.MORNING:
				var dawn := Nav.host.current as MorningScreen
				expect(is_instance_valid(dawn), "the played night opened the morning screen")
				if dawn == null:
					return
				await dismiss_morning_scene(dawn)
				if not _morning_seen:
					_morning_seen = true
					await photograph(dir, "morning")
					if is_instance_valid(dawn._details_toggle):
						dawn._details_toggle.button_pressed = true
						await wait_frames(6)
						expect(dawn._details.visible, "details toggle revealed the night record")
						if dawn._details.get_child_count() > 0:
							dawn.scroll.ensure_control_visible(dawn._details.get_child(0) as Control)
							await wait_frames(2)
						await photograph(dir, "morning-expanded")
				Game.proceed()
			Match.Phase.OVER:
				expect(Nav.host.current is EndScreen, "gameplay flow reached its result screen")
				await photograph(dir, "result")
				await alternative_end_art(dir)
				break
	expect(_morning_seen, "morning came from a played night")
	expect(Game.m.phase == Match.Phase.OVER, "played the chapter through the result")


## Второй вариант иллюстрации открываем в том же интерфейсе, отдельно от сыгранного итога.
func alternative_end_art(dir: String) -> void:
	var played_winner := Game.m.winner
	var chapter_result := Game.chapter_result
	Game.m.winner = Match.Team.UPYRI if played_winner == Match.Team.PEOPLE else Match.Team.PEOPLE
	Game.chapter_result = {}
	var preview := EndScreen.new()
	Nav.show(preview)
	await wait_frames(8)
	var art := preview.find_child("EndArt", true, false) as TextureRect
	var expected: String = EndScreen.END_ART[Game.m.winner == Match.Team.PEOPLE]
	expect(art != null and art.texture != null and art.texture.resource_path == expected
		and art.texture.get_size() == Vector2(1440, 960), "other ending uses the new illustration")
	await photograph(dir, "result-other-art")
	Game.m.winner = played_winner
	Game.chapter_result = chapter_result


func dismiss_morning_scene(dawn: MorningScreen) -> void:
	for attempt in range(8):
		var scene := dawn.find_child("Scene_*", true, false) as ScenePlayer
		if scene == null:
			return
		scene.skip()
		if scene._choices.visible and scene._choices.get_child_count() > 0:
			var choice := scene._choices.get_child(0) as Button
			choice.pressed.emit()
		await wait_frames(6)
	expect(dawn.find_child("Scene_*", true, false) == null, "morning is visible after the story choices")


func field_film(dir: String) -> void:
	if not dir.is_empty():
		DirAccess.make_dir_recursive_absolute(dir)
	Nav.show_menu()
	Juice.instant = false
	await get_tree().create_timer(4.0).timeout
	await photograph(dir, "menu")
	Juice.instant = true
	await start_day("a1c2")
	Juice.instant = false
	await get_tree().create_timer(1.0).timeout
	var day := Nav.host.current as DayScreen
	var hud := day.field_hud_panel.get_global_rect() if is_instance_valid(day.field_hud_panel) else Rect2()
	print("FIELD_FILM_GEOMETRY viewport=%s frame=%s host=%s screen=%s spacer=%s hud=%s map=%s scrim=%s" % [
		get_viewport().get_visible_rect(), Nav.frame.get_global_rect(), Nav.host.get_global_rect(),
		day.get_global_rect(), day.field_spacer.get_global_rect(), hud, Nav.village.field_rect_global(), Nav.scrim.top])
	await photograph(dir, "fog-day")
	var view := Nav.village
	var player: VillagerFigure = view.crowd.figures[0]
	view.set_weather({"active": true, "precip": Weather.Precip.RAIN, "power": 0.84, "wind": 0.7, "fog": 0.38})
	view.pan_by(-290.0)
	await get_tree().create_timer(1.2).timeout
	await photograph(dir, "fog-river-rain-1")
	await get_tree().create_timer(1.1).timeout
	await photograph(dir, "fog-river-rain-2")
	Nav.walk_player(view.to_global(Vector2(580, 390)))
	await get_tree().create_timer(4.0).timeout
	expect(view.crowd.navigation().is_walkable(player.position), "recorded player remains on walkable terrain")
	await photograph(dir, "fog-follow")
	view.set_map_markers(true)
	await get_tree().create_timer(1.4).timeout
	await photograph(dir, "fog-all-markers")
	view.set_map_markers(false)
	for id: String in ["a2c1", "a3c1", "a4c1"]:
		Juice.instant = true
		await start_day(id)
		Juice.instant = false
		await get_tree().create_timer(1.9).timeout
		await check_ground_bottom(Nav.village, id)
		await photograph(dir, id + "-day")


## Ветер заметен на переднем плане, а дальний фон остаётся спокойным.
## Проверяются именно экранные смещения, поскольку широкая панорама усиливает UV-деформацию.
func foliage_motion_probe(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var ground := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	ground.fill(Color(0.25, 0.42, 0.18, 1.0))
	var water_mask := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	water_mask.fill(Color.BLACK)
	water_mask.fill_rect(Rect2i(0, 0, 64, 128), Color.WHITE)
	var shoreline_grass := GroundFx.grass_spots(ground, Rect2(0, 0, 128, 128), 91, 48, Rect2(), water_mask)
	var all_water := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	all_water.fill(Color.WHITE)
	var water_grass := GroundFx.grass_spots(ground, Rect2(0, 0, 128, 128), 92, 48, Rect2(), all_water)
	expect(not shoreline_grass.is_empty(), "grass remains on the vegetated river bank")
	expect(water_grass.is_empty(), "grass placement rejects the river and its marked bank")
	for spot: Vector3 in shoreline_grass:
		expect(spot.x >= 66.0, "grass stays clear of the water edge")
	Nav.show_menu()
	Juice.instant = true
	await start_day("a1c2")
	Save.set_simplified_graphics(false)
	Nav.set_simplified_graphics(false)
	var view := Nav.village
	view.set_weather({"active": true, "precip": Weather.Precip.NONE, "power": 0.0, "wind": 0.72, "fog": 0.0,
		"season": Weather.Season.SUMMER})
	await wait_frames(4)
	expect(not view.ground_fx._grass_dry and view.ground_fx.tuft_count() > 0,
		"summer vegetation atlas is loaded")
	await photograph(dir, "foliage-summer-atlas")
	view.set_weather({"active": true, "precip": Weather.Precip.NONE, "power": 0.0, "wind": 0.72, "fog": 0.0,
		"season": Weather.Season.WINTER})
	await wait_frames(4)
	expect(view.ground_fx._grass_dry and view.ground_fx.tuft_count() > 0,
		"autumn and winter vegetation atlas is loaded")
	var ground_material := view._surface.material as ShaderMaterial
	var ground_strength := float(ground_material.get_shader_parameter("forest_strength"))
	var sky_strength := float(view._backdrop._sky_material.get_shader_parameter("strength")) if view._backdrop._sky_material != null else INF
	var sway_envelope := 0.10
	var foreground_px := 0.0
	for child: Node in view._vegetation.get_children():
		var plant := child as Sprite2D
		if plant == null or plant == view._vegetation._treeline or plant.texture == null:
			continue
		var material := plant.material as ShaderMaterial
		if material == null:
			continue
		var flexibility := float(material.get_shader_parameter("flexibility"))
		foreground_px = maxf(foreground_px, plant.texture.get_width() * plant.scale.x * flexibility * sway_envelope * view.scale.x)
	var ground_px := view._ground_draw_rect().size.x * ground_strength * 1.42 * view.scale.x
	var sky_px := 1150.0 * sky_strength * 1.25 * view.scale.x
	var treeline_px := 0.0
	if view._vegetation._treeline != null:
		var tree := view._vegetation._treeline
		var material := tree.material as ShaderMaterial
		var flexibility := float(material.get_shader_parameter("flexibility"))
		treeline_px = tree.texture.get_width() * tree.scale.x * flexibility * sway_envelope * view.scale.x
	var far_px := maxf(maxf(ground_px, sky_px), treeline_px)
	print("FOLIAGE_MOTION wind=0.72 foreground=%.2fpx ground=%.2fpx sky=%.2fpx treeline=%.2fpx simplified=%s" % [
		foreground_px, ground_px, sky_px, treeline_px, view.simplified_graphics])
	expect(foreground_px >= 1.5, "near vegetation has visible wind motion at strong wind")
	expect(far_px < foreground_px * 0.75, "distant forest moves visibly less than near vegetation")
	expect(ground_strength <= 0.0022 and sky_strength <= 0.0008,
		"wide background layers keep their screen-space sway restrained")
	if DisplayServer.get_name() == "headless":
		print("FOLIAGE_PIXEL_CHANGE skipped=headless_renderer")
		return
	await RenderingServer.frame_post_draw
	var before := get_viewport().get_texture().get_image()
	await photograph(dir, "foliage-strong-wind-1")
	await get_tree().create_timer(1.2).timeout
	await RenderingServer.frame_post_draw
	var after := get_viewport().get_texture().get_image()
	var changed_pixels := 0
	for child: Node in view._vegetation.get_children():
		var plant := child as Sprite2D
		if plant == null or plant == view._vegetation._treeline or plant.texture == null:
			continue
		var transform := plant.get_global_transform_with_canvas()
		var local := plant.get_rect()
		var first := transform * local.position
		var last := transform * local.end
		var screen_rect := Rect2(first, last - first).abs().intersection(Rect2(Vector2.ZERO, before.get_size()))
		changed_pixels += _changed_pixels(before, after, screen_rect)
	print("FOLIAGE_PIXEL_CHANGE changed=%d" % changed_pixels)
	expect(changed_pixels >= 45, "wind changes visible pixels on foreground plants between frames")
	await photograph(dir, "foliage-strong-wind-2")


func _changed_pixels(before: Image, after: Image, rect: Rect2) -> int:
	var changed := 0
	var start := Vector2i(maxi(0, floori(rect.position.x)), maxi(0, floori(rect.position.y)))
	var finish := Vector2i(mini(before.get_width(), ceili(rect.end.x)), mini(before.get_height(), ceili(rect.end.y)))
	for y in range(start.y, finish.y, 2):
		for x in range(start.x, finish.x, 2):
			var a := before.get_pixel(x, y)
			var b := after.get_pixel(x, y)
			if absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) > 0.12:
				changed += 1
	return changed


## Кадр зимней карты для визуальной проверки снега на скатах домов.
func winter_roof_film(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	Nav.show_menu()
	Juice.instant = true
	await start_day("a1c2")
	var view := Nav.village
	var winter_map := load("res://config/village_station.tres") as VillageDef
	view.set_village(winter_map, winter_map.shelters.size(), L.houses(winter_map.houses_key))
	view.set_weather({"active": true, "season": Weather.Season.WINTER,
		"precip": Weather.Precip.SNOW, "cover": 1.0, "power": 0.0,
		"wind": 0.14, "fog": 0.12})
	await wait_frames(8)
	expect(view.snow_cover >= 0.99, "winter roof capture has full snow cover")
	var profiled := 0
	for house: HouseDef in winter_map.shelters + winter_map.decor:
		var art := view._art(house)
		var key := String(art[0]).trim_prefix("maps/")
		if VillageView.ROOF_SNOW_PROFILES.has(key):
			profiled += 1
		print("WINTER_ROOF house=%s key=%s rect=%s profile=%s" % [house.title, key,
			view.house_rect(house), VillageView.ROOF_SNOW_PROFILES.has(key)])
	expect(profiled == winter_map.shelters.size() + winter_map.decor.size(),
		"every winter station building has a roof profile")
	print("WINTER_ROOF texture=%s snow=%.2f profiled=%d/%d" % [
		view._snow_roof_texture, view.snow_cover, profiled, winter_map.shelters.size() + winter_map.decor.size()])
	await photograph(dir, "winter-roofs")


## Кадр рыбалки проверяет, что рябь возникает в самой реке рядом с работником.
func fish_film(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	Nav.show_menu()
	Juice.instant = true
	await start_day("a1c2")
	var view := Nav.village
	var fish_index := Game.m.job_index(&"fish")
	expect(fish_index >= 0, "playable chapter has a fishing task")
	if fish_index < 0:
		return
	var job: JobDef = Game.m.jobs[fish_index]
	var water := view.jobs_layer.fishing_water_point(job)
	var bank := nearest_fishing_bank(view, water)
	var river_life: RiverLife = view.get_node_or_null("RiverLife") as RiverLife
	print("FISH_FILM map=%s mask=%s job=%s water=%s is_water=%s bank=%s" % [
		view.def.resource_path, view.water_mask_path, job.pos, water, view.water_at(water), bank])
	expect(water.is_finite() and view.water_at(water) and bank.is_finite(), "fishing feedback point lies beside a walkable river bank")
	expect(river_life != null and not river_life._spots.is_empty(), "river surface life uses water-mask locations")
	var fisher: VillagerFigure = view.crowd.figures[Game.m.player().id]
	fisher.position = bank
	view.follow = fisher
	view.resume_follow()
	fisher.set_working(true, "oar")
	view.jobs_layer.focus_job(fish_index)
	view.jobs_layer.set_progress(fish_index, 0.62)
	if Nav.host.current is DayScreen:
		var day := Nav.host.current as DayScreen
		if is_instance_valid(day.hint):
			day.hint.hide()
	await wait_frames(72)
	print("FISH_CAMERA actor=%s actor_screen=%s follow=%s cam_x=%.2f target=%.2f zoom=%.2f framing=%s water_screen=%s field=%s" % [
		fisher.position, view.get_global_transform_with_canvas() * fisher.position, view.follow, view.cam_x, view._clamp_cam(fisher.position.x, view.scale.x),
		view.scale.x, view._framing, view.get_global_transform_with_canvas() * water, view.field_rect_global()])
	var field := view.field_rect_global()
	var actor_screen: Vector2 = view.get_global_transform_with_canvas() * fisher.position
	var water_screen: Vector2 = view.get_global_transform_with_canvas() * water
	expect(field.has_point(actor_screen) and field.has_point(water_screen),
		"fisher and visible river feedback fit inside the camera field together")
	if river_life != null:
		var fish_local := RiverLife.fish_rect(water, 0.48)
		var fish_a: Vector2 = view.get_global_transform_with_canvas() * fish_local.position
		var fish_b: Vector2 = view.get_global_transform_with_canvas() * fish_local.end
		var fish_screen := Rect2(fish_a, fish_b - fish_a).abs()
		expect(river_life._fish != null and fish_screen.size.x >= 70.0 and field.intersects(fish_screen)
			and RiverLife.EVENT_GAP.y <= 15.0,
			"fish surface event is loaded, readable at camera zoom, and appears often enough to notice")
	await photograph(dir, "fish-river-feedback-fixed")
	if river_life != null and not river_life._spots.is_empty():
		river_life._at = river_life._spots[0]
		river_life._elapsed = RiverLife.SHOW_TIME * 0.48
		river_life.queue_redraw()
		await wait_frames(2)
		await photograph(dir, "fish-surface-animation")


## Кадр для сверки роста человека с новой дверью жилого дома.
func home_scale_film(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	await start_day("a1c2")
	var view := Nav.village
	var home: HouseDef
	for house: HouseDef in view.def.shelters:
		if house.kind == HouseDef.Kind.HOME:
			home = house
			break
	expect(home != null, "default village has a resident home")
	if home == null:
		return
	var doorway := view.door_rect(home)
	expect(absf(doorway.size.y - VillagerFigure.FIG_TOP) <= 12.0,
		"resident-height door (%0.1f) matches figure height (%0.1f)" % [doorway.size.y, VillagerFigure.FIG_TOP])
	var actor: VillagerFigure = view.crowd.figures[Game.m.player().id]
	actor.set_process(false)
	actor.set_physics_process(false)
	actor.position = doorway.get_center() + Vector2(30.0, doorway.size.y * 0.5 + 12.0)
	actor.state = VillagerFigure.State.IDLE
	view.follow = null
	view.frame_to(view._field, view._vp_w, 0.0, 1.15, home.pos.x)
	await wait_frames(8)
	print("HOME_SCALE door=%s figure=%s house=%s" % [doorway, VillagerFigure.FIG_TOP, view.house_rect(home)])
	await photograph(dir, "human-and-door-scale")


## Реальная дневная фаза: кадры, движения жителей и расписание работ.
## Время ускорено только в этом прогоне; игровой экран и обработчики остаются настоящими.
func day_life_film(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	Nav.show_menu()
	Juice.instant = false
	await wait_frames(2)
	var old_time_scale := Engine.time_scale
	Engine.time_scale = 3.0
	await start_day("a1c2")
	var day_screen := Nav.host.current as DayScreen
	if day_screen != null and is_instance_valid(day_screen.hint) and is_instance_valid(day_screen.field_hud_panel):
		var hint_rect := day_screen.hint.card_rect_global()
		var hud_rect := day_screen.field_hud_panel.get_global_rect()
		print("DAY_LIFE_HINT hint=%s hud=%s field=%s footer=%s overlap=%s" % [
			hint_rect, hud_rect, day_screen.field_spacer.get_global_rect(),
			day_screen.footer.get_global_rect(), hint_rect.intersects(hud_rect)])
		expect(not hint_rect.intersects(hud_rect), "tutorial card stays clear of the lower day controls")
	Game.release(&"qa_day")
	# Случайные встречи и находка могут открыть отдельные экраны, поэтому для чистой записи
	# проверяем обычный ход дня и штатное расписание жителей.
	Game.meeting_check_at = -1.0
	Game.box_at = -1.0
	Game.exchange_at = -1.0
	Game.exchanges_left = 0
	var crowd := Nav.village.crowd
	var known_started: Dictionary[int, bool] = {}
	var known_finished: Dictionary[int, bool] = {}
	var start_times: Array[float] = []
	var peak_fidgets := 0
	var peak_strollers := 0
	var working_frames := 0
	var moving_during_work_frames := 0
	var finished_tasks := 0
	var captures := 0
	var milestones := [6.0, 35.0, 65.0]
	var milestone_names := ["early", "middle", "late"]
	var milestone_index := 0
	while Game.day_t < 76.0 and Game.m.phase == Match.Phase.DAY:
		var active_fidgets := 0
		var active_strollers := 0
		var working := 0
		var moving := 0
		for f: VillagerFigure in crowd.figures.values():
			if f.fidget != "":
				active_fidgets += 1
			if f.strolling:
				active_strollers += 1
			if f.working:
				working += 1
			if f.state == VillagerFigure.State.RUN:
				moving += 1
		peak_fidgets = maxi(peak_fidgets, active_fidgets)
		peak_strollers = maxi(peak_strollers, active_strollers)
		working_frames += 1 if working > 0 else 0
		moving_during_work_frames += 1 if moving > 0 and working == 0 else 0
		for i in range(Game.tasks.size()):
			var task: Director.JobTask = Game.tasks[i]
			if task.started and not known_started.has(i):
				known_started[i] = true
				start_times.append(task.start)
			if task.done and not known_finished.has(i):
				known_finished[i] = true
				finished_tasks += 1
		while milestone_index < milestones.size() and Game.day_t >= milestones[milestone_index]:
			var tag: String = milestone_names[milestone_index]
			if day_screen != null and is_instance_valid(day_screen.hint) and is_instance_valid(day_screen.field_hud_panel):
				var live_hint_rect := day_screen.hint.card_rect_global()
				var live_hud_rect := day_screen.field_hud_panel.get_global_rect()
				print("DAY_LIFE_HINT_AT day_t=%.1f hint=%s hud=%s overlap=%s" % [
					Game.day_t, live_hint_rect, live_hud_rect, live_hint_rect.intersects(live_hud_rect)])
				expect(not live_hint_rect.intersects(live_hud_rect),
					"tutorial stays clear of controls as the lower panel changes at %.1f" % Game.day_t)
			print("DAY_LIFE_FRAME phase=%s day_t=%.1f started=%d finished=%d fidgets=%d walkers=%d workers=%d runners=%d" % [
				Match.Phase.keys()[Game.m.phase], Game.day_t, start_times.size(), finished_tasks,
				active_fidgets, active_strollers, working, moving])
			await photograph(dir, "day-" + tag)
			captures += 1
			milestone_index += 1
		await get_tree().process_frame
	Engine.time_scale = old_time_scale
	var earliest: float = INF
	var latest: float = -INF
	for start_time: float in start_times:
		earliest = minf(earliest, start_time)
		latest = maxf(latest, start_time)
	expect(Game.day_t >= 65.0, "day-life run reaches late day")
	expect(earliest <= 5.5, "first resident job starts near dawn (%.1f)" % earliest)
	expect(latest >= 35.0, "resident jobs remain scheduled into the later day (%.1f)" % latest)
	expect(peak_fidgets >= 2 and peak_fidgets <= Crowd.MAX_ACTIVE_FIDGETS,
		"day gestures animate concurrently within the cap (%d)" % peak_fidgets)
	expect(working_frames > 0 and moving_during_work_frames > 0,
		"residents travel to jobs and visibly work during the day")
	expect(finished_tasks > 0, "resident jobs complete through the live game loop")
	if DisplayServer.get_name() != "headless":
		expect(captures == 3, "early, middle, and late day frames were captured (%d)" % captures)
	print("DAY_LIFE_SUMMARY day=%.1f starts=%d first=%.1f last=%.1f peak_fidgets=%d peak_walkers=%d workers_frames=%d moving_frames=%d finished=%d captures=%d" % [
		Game.day_t, start_times.size(), earliest, latest, peak_fidgets, peak_strollers,
		working_frames, moving_during_work_frames, finished_tasks, captures])
