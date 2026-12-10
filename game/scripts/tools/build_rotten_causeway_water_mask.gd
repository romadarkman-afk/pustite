extends SceneTree

## Вода отмечает боковые топи; центральная гать и тропы к домам остаются сушей.
func _initialize() -> void:
	var image := Image.create(1448, 1086, false, Image.FORMAT_RGBA8)
	for y in range(image.get_height()):
		var left_edge := 93.0 + sin(float(y) * 0.019) * 20.0
		var right_edge := 1354.0 - sin(float(y) * 0.016) * 22.0
		for x in range(image.get_width()):
			var water := float(x) < left_edge or float(x) > right_edge
			if y < 70 or y > 1010:
				water = water or (x < 180 or x > 1260)
			image.set_pixel(x, y, Color.WHITE if water else Color.BLACK)
	var error := image.save_png("res://assets/village/water_ground_rotten_causeway.png")
	if error != OK:
		push_error("Не удалось записать маску Гнилой Гати: %s" % error)
	quit(0 if error == OK else 1)
