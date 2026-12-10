extends SceneTree

## Холодный ночной вариант сохраняет формы и освещённые окна дневной карты.
func _initialize() -> void:
	var source_texture := ResourceLoader.load("res://assets/village/realistic/ground_outer_skete_day.png") as Texture2D
	var source := source_texture.get_image() if source_texture != null else null
	if source == null or source.is_empty():
		push_error("Не удалось открыть дневную карту Внешнего Скита")
		quit(1)
		return
	var night := source.duplicate()
	for y in range(source.get_height()):
		for x in range(source.get_width()):
			var pixel := source.get_pixel(x, y)
			night.set_pixel(x, y, Color(
				pixel.r * 0.42 + pixel.b * 0.008,
				pixel.g * 0.47 + pixel.b * 0.018,
				pixel.b * 0.68 + 0.035,
				pixel.a))
	var error: Error = night.save_png("res://assets/village/realistic/ground_outer_skete_night.png")
	if error != OK:
		push_error("Не удалось записать ночную карту Внешнего Скита: %s" % error)
	quit(0 if error == OK else 1)
