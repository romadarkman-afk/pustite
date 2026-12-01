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
	if args.has("field-film"):
		var directory := args[-1]
		await field_film(directory)
	elif args.has("photo-film"):
		var directory := args[-1]
		await photo_film(directory)
	elif args.has("phase-film"):
		await phase_film(args[-1])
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
	view.set_village(def, def.shelters.size(), L.houses(def.houses_key))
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
		expect(figure.walk_to(destination), "actor %d starts route" % i)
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
			expect(terrain.is_walkable(now) and (now == prior or terrain.segment_clear(prior, now)),
				"%s crossed ground geometry at %s" % [figure.who, now])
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
	Nav.show_howto(true)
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
	view.set_map_markers(false)
	var fish := Game.m.job_index(&"fish")
	if fish >= 0:
		view.jobs_layer.focus_job(fish)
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
		await photograph(dir, id + "-day")
