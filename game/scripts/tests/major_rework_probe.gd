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
	elif args.has("marker-map-audit"):
		await marker_map_audit(args[-1])
	elif args.has("provision-story"):
		provision_story_probe()
	elif args.has("field-film"):
		var directory := args[-1]
		await field_film(directory)
	elif args.has("foliage-motion"):
		await foliage_motion_probe(args[-1])
	elif args.has("photo-film"):
		var directory := args[-1]
		await photo_film(directory)
	elif args.has("phase-film"):
		await phase_film(args[-1])
	elif args.has("day-life"):
		await day_life_film(args[-1])
	else:
		for id: String in MAPS:
			probe_map(id)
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
		var detours := 0
		for axis: Vector2 in AXES:
			var a := cross_endpoint(terrain, center, obstacle.bounds.size * 0.5, axis)
			var b := cross_endpoint(terrain, center, obstacle.bounds.size * 0.5, -axis)
			if a.is_finite() and b.is_finite():
				sides += 1
				expect(not terrain.segment_clear(a, b), "%s %s permits straight crossing" % [id, obstacle.id])
				if check_route(terrain, view, a, b):
					detours += 1
					expect(check_route(terrain, view, b, a), "%s %s reverse route unsafe" % [id, obstacle.id])
				else:
					expect(false, "%s %s lacks a detour from %s to %s" % [id, obstacle.id, a, b])
		print("FOOTPRINT %s %s two_sides=%d detours=%d" % [id, obstacle.id, sides, detours])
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


func check_ground_bottom(view: VillageView, label: String) -> void:
	await RenderingServer.frame_post_draw
	var local_bottom := view.ground_draw_bottom_local()
	var screen_bottom := view.to_global(Vector2(0.0, local_bottom)).y
	expect(screen_bottom >= get_viewport().get_visible_rect().end.y - 1.0,
		"%s map ground does not reach the bottom edge (%.1f px)" % [label, screen_bottom])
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
		expect(fish_sign.size.x >= 258.0 and fish_sign.size.y >= 84.0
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
		expect(view._photo_ground, id + " uses photographic landscape")
		await get_tree().create_timer(1.0).timeout
		await photograph(dir, id + "-day")
		view.set_mood(0.97, 0.58)
		await get_tree().create_timer(0.85).timeout
		await photograph(dir, id + "-night")
		await door_film(dir, id, 3 if id == "a2c1" else 1)
	Game.release(&"qa_day")


func marker_map_audit(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	for chapter: String in ["a1c2", "a2c1", "a3c1", "a4c1"]:
		await start_day(chapter)
		var view := Nav.village
		view.set_map_markers(true)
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
		for i in Game.m.jobs.size():
			var marker := view.jobs_layer.sign_rect_global(i)
			var anchor := view.get_global_transform_with_canvas() * JobLayer.station_anchor(Game.m.jobs[i])
			if view.field_rect_global().grow(12.0).has_point(anchor):
				expect(marker.has_area(), "%s visible work site %s keeps its task marker" % [chapter, Game.m.jobs[i].id])
			if not marker.has_area():
				continue
			signs.append(marker)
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
			expect(label_offset <= 190.0, "%s host label %s stays within tether reach" % [chapter, npc.who])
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
		await photograph(dir, chapter + "-all-markers")


func resource_marker_probe(dir: String) -> void:
	# Полевая проверка должна показывать учебную карточку независимо от сохранённой истории тестера.
	for hint_id: String in ["day", "guide_contact", "guide_move", "guide_supplies", "guide_skip"]:
		Save.hints_seen.erase(hint_id)
	await start_day("a1c2")
	var day := Nav.host.current as DayScreen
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
	view.pan_by(480.0)
	view.jobs_layer.focus_job(fish)
	await wait_frames(3)
	var fish_sign := view.jobs_layer.sign_rect_global(fish)
	var fish_purpose := view.jobs_layer._purpose_text(Game.m.jobs[fish])
	var field := view.field_rect_global().grow(-5.0)
	await photograph(dir, "resource-purpose-fish-focused")
	expect(fish_sign.has_area() and field.intersection(fish_sign).get_area() >= fish_sign.get_area() * 0.98,
		"focused offscreen resource keeps a full sign inside the map frame")
	expect(fish_sign.size.x >= 258.0 and fish_sign.size.y >= 84.0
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
		expect(hidden_label_shift_px <= 120.0,
			"resident name plaque stays within 120 screen px of the figure (shift %.1f px)" % hidden_label_shift_px)
		expect(view.crowd.figure_at(actor_hit) == hidden_test_id,
			"resident behind a house remains selectable from its visible marker")
		expect(covered_house != null and covered_house.modulate.a <= 0.32,
			"the focused resident reveals the house enough to read their full figure")
		if second_hidden_actor != null:
			second_prop = view._house_props.get(second_house)
			expect(not second_hidden_actor.occluded and second_prop != null and second_prop.modulate.a <= 0.42,
				"a second resident behind another house remains visible without selecting them")
			var second_label_shift_px := second_hidden_actor.label_shift_screen()
			print("RESIDENT_LABEL_SHIFT name=%s screen_px=%.1f" % [second_hidden_actor.who, second_label_shift_px])
			expect(second_label_shift_px <= 120.0,
				"second resident name plaque stays within 120 screen px of the figure (shift %.1f px)" % second_label_shift_px)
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
			var old_label_center := second_hidden_actor.label_rect_global().get_center()
			var old_bubble_anchor := revealed_bubble.anchor if revealed_bubble != null else Vector2.ZERO
			second_hidden_actor.position += Vector2(12.0, 0.0)
			view.crowd._layout_name_plaques()
			Nav.bubbles.tick(0.016)
			expect(second_hidden_actor.label_rect_global().get_center().distance_to(old_label_center) >= 8.0,
				"resident name plaque follows the moving resident")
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
				for i in Game.m.jobs.size():
					var marker := view.jobs_layer.sign_rect_global(i)
					if marker.has_area() and marker.intersects(bubble.rect):
						bubbles_clear = false
				for figure: VillagerFigure in view.crowd.figures.values():
					if figure.is_visible_in_tree() and figure.body_rect_global().intersects(bubble.rect):
						bubbles_clear = false
					if figure.map_show_name and figure.is_visible_in_tree() \
						and figure.label_rect_global().intersects(bubble.rect):
						bubbles_clear = false
				for other: Bubbles.Bubble in busy_bubbles:
					if other != bubble and other.rect.intersects(bubble.rect):
						bubbles_clear = false
			expect(busy_bubbles.size() == 2,
				"two nearby residents keep separate visible dialogue windows")
			expect(bubbles_clear,
				"dialogue windows avoid task cards, names, one another, and the field edge")
			expect(bubbles_near,
				"dense-scene dialogue remains within 132 screen px of each speaker")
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
	Nav.show_menu()
	Juice.instant = true
	await start_day("a1c2")
	var view := Nav.village
	view.set_weather({"active": true, "precip": Weather.Precip.NONE, "power": 0.0, "wind": 0.72, "fog": 0.0})
	await wait_frames(4)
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
	await photograph(dir, "foliage-strong-wind-1")
	await get_tree().create_timer(1.2).timeout
	await photograph(dir, "foliage-strong-wind-2")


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
