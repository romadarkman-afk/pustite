extends SceneTree

## Консервативная маска паводка: река и затопленные края остаются непроходимыми,
## сухой центральный проход и настилы сохраняют маршрут между убежищами.
func _initialize() -> void:
	var image := Image.create(1448, 1086, false, Image.FORMAT_RGBA8)
	for y in range(image.get_height()):
		var left_edge := 144.0 + sin(float(y) * 0.021) * 18.0
		var right_edge := 1324.0 - sin(float(y) * 0.017) * 16.0
		for x in range(image.get_width()):
			var water := float(x) < left_edge or float(x) > right_edge
			if y < 36 or y > 1050:
				water = water or (x < 270 or x > 1180)
			image.set_pixel(x, y, Color.WHITE if water else Color.BLACK)
	var error := image.save_png("res://assets/village/water_ground_flooded_sloboda_photo.png")
	if error != OK:
		push_error("Не удалось записать маску паводка: %s" % error)
	quit(0 if error == OK else 1)
