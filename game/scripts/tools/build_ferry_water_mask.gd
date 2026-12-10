extends SceneTree

## Белая зона повторяет реку на отдельной карте Старого Перевоза.
func _initialize() -> void:
	var image := Image.create(1448, 1086, false, Image.FORMAT_RGBA8)
	for y in range(image.get_height()):
		var shoreline := clampf(246.0 - float(y) * 0.17 + sin(float(y) * 0.022) * 12.0, 38.0, 256.0)
		for x in range(image.get_width()):
			var water := float(x) < shoreline
			image.set_pixel(x, y, Color(1.0, 1.0, 1.0, 1.0) if water else Color(0.0, 0.0, 0.0, 1.0))
	var error := image.save_png("res://assets/village/water_ground_old_ferry_photo.png")
	if error != OK:
		push_error("Не удалось записать маску реки Старого Перевоза: %s" % error)
	quit(0 if error == OK else 1)
