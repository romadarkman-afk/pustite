extends Node
## Снимает обычное главное меню и проверяет его снег на основном рендерере.

var checks := 0
var failures := 0


func _ready() -> void:
	run.call_deferred()


func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FAIL ", label)


func run() -> void:
	Save.simplified_graphics = false
	L.use("ru")
	Nav.start()
	await get_tree().process_frame
	Nav.show_menu()
	await get_tree().create_timer(2.0).timeout
	var menu := Nav.host.current as MenuScreen
	expect(menu != null, "обычное меню загружено")
	if menu != null:
		var snow := menu.find_child("MenuSnow", true, false) as WeatherOverlay
		expect(snow != null, "меню показывает слоистый снег")
		if snow != null:
			expect(snow.emitter_names() == PackedStringArray(["flakes_far", "flakes_near"]),
				"эмиттеры дальнего и ближнего снега созданы")
			var all_crystal := true
			for child: Node in snow.get_children():
				if child is CPUParticles2D:
					var particles := child as CPUParticles2D
					var material := particles.material as CanvasItemMaterial
					all_crystal = all_crystal and particles.texture != null and \
						particles.texture.resource_path.ends_with("snow_crystal_sheet_v2.png") and \
						material != null and material.particles_anim_h_frames == 4 and material.particles_anim_v_frames == 4
			expect(all_crystal and snow.particle_total() >= 10,
				"все частицы используют атлас кристаллического снега")
		var frost := menu._frost
		expect(frost != null and frost.FLAKE_ATLAS.resource_path.ends_with("snow_crystal_sheet_v2.png"),
			"осевший снег использует форму кристаллов, а не круги")
		await RenderingServer.frame_post_draw
		var args := OS.get_cmdline_user_args()
		if not args.is_empty():
			var path := String(args[-1])
			var frame := get_viewport().get_texture().get_image()
			var visible_samples := 0
			for y in range(0, frame.get_height(), 32):
				for x in range(0, frame.get_width(), 32):
					if frame.get_pixel(x, y).get_luminance() > 0.045:
						visible_samples += 1
			expect(visible_samples > 80, "снимок содержит видимое меню и фон")
			expect(frame.save_png(path) == OK, "кадр главного меню сохранён")
			var positions_before := frost.flakes.duplicate()
			await get_tree().create_timer(0.8).timeout
			var moved := false
			for i in mini(positions_before.size(), frost.flakes.size()):
				var a: Vector4 = positions_before[i]
				var b: Vector4 = frost.flakes[i]
				moved = moved or not a.is_equal_approx(b)
			expect(moved, "оседающие хлопья действительно перемещаются под действием ветра")
			await RenderingServer.frame_post_draw
			var motion_path := path.get_basename() + "-motion.png"
			expect(get_viewport().get_texture().get_image().save_png(motion_path) == OK,
				"движение снега сохранено вторым кадром")
	print("MENU_REWORK_CHECKS %d, FAILURES %d" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)
