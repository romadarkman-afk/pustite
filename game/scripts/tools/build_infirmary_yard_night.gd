extends SceneTree

## Холодный вариант сохраняет следы на снегу и приглушает дневной свет двора.
func _initialize() -> void:
	var source_texture := ResourceLoader.load("res://assets/village/realistic/ground_infirmary_yard_day_v2.png") as Texture2D
	var source := source_texture.get_image() if source_texture != null else null
	if source == null or source.is_empty():
		push_error("Не удалось открыть карту Лазаретного двора")
		quit(1)
		return
	var night := source.duplicate()
	for y in range(source.get_height()):
		for x in range(source.get_width()):
			var pixel := source.get_pixel(x, y)
			var amber := clampf((pixel.r - pixel.b * 1.04) * 2.4, 0.0, 0.25)
			night.set_pixel(x, y, Color(
				pixel.r * 0.42 + amber,
				pixel.g * 0.47 + amber * 0.53,
				pixel.b * 0.68 + 0.035,
				pixel.a))
	var error: Error = night.save_png("res://assets/village/realistic/ground_infirmary_yard_night_v2.png")
	if error != OK:
		push_error("Не удалось записать ночную карту Лазаретного двора: %s" % error)
	quit(0 if error == OK else 1)
