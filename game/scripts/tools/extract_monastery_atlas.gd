extends SceneTree

const SOURCE := "res://assets/village/realistic/maps/infirmary_yard_atlas.png"
const OUT := "res://assets/village/realistic/maps/"
const NAMES := ["infirmary_hut", "monks_refectory", "winter_bathhouse", "snow_bell_tower", "crypt_entry_winter"]
const CELL := 512
const INSET := 8

func _initialize() -> void:
	var atlas := Image.load_from_file(SOURCE)
	if atlas.is_empty():
		push_error("Unable to load structure atlas: " + SOURCE)
		quit(1)
		return
	for i in range(NAMES.size()):
		var tile := atlas.get_region(Rect2i((i % 3) * CELL + INSET, floori(float(i) / 3.0) * CELL + INSET, CELL - INSET * 2, CELL - INSET * 2))
		_remove_white_backdrop(tile)
		var bounds := _opaque_bounds(tile)
		if bounds.size.x <= 0 or bounds.size.y <= 0:
			push_error("Empty building sprite: " + NAMES[i])
			quit(1)
			return
		var padded := Rect2i(maxi(0, bounds.position.x - 6), maxi(0, bounds.position.y - 6), 0, 0)
		padded.size = Vector2i(mini(tile.get_width(), bounds.end.x + 6) - padded.position.x,
			mini(tile.get_height(), bounds.end.y + 6) - padded.position.y)
		var sprite := tile.get_region(padded)
		var err := sprite.save_png(OUT + NAMES[i] + "_day.png")
		if err != OK:
			push_error("Could not save " + NAMES[i] + ": " + str(err))
			quit(1)
			return
		print("ATLAS_SPRITE ", NAMES[i], " ", sprite.get_width(), "x", sprite.get_height())
	quit(0)


func _remove_white_backdrop(img: Image) -> void:
	var w := img.get_width()
	var h := img.get_height()
	var seen := PackedByteArray()
	seen.resize(w * h)
	var queue := PackedInt32Array()
	for x in range(w):
		var top := x
		var bottom := (h - 1) * w + x
		if _is_white_backdrop(img.get_pixel(x, 0)):
			seen[top] = 1
			queue.append(top)
		if _is_white_backdrop(img.get_pixel(x, h - 1)) and seen[bottom] == 0:
			seen[bottom] = 1
			queue.append(bottom)
	for y in range(h):
		var left := y * w
		var right := y * w + w - 1
		if _is_white_backdrop(img.get_pixel(0, y)) and seen[left] == 0:
			seen[left] = 1
			queue.append(left)
		if _is_white_backdrop(img.get_pixel(w - 1, y)) and seen[right] == 0:
			seen[right] = 1
			queue.append(right)
	var head := 0
	while head < queue.size():
		var key := queue[head]
		head += 1
		var x := key % w
		var y := key / w
		img.set_pixel(x, y, Color.TRANSPARENT)
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				if dx == 0 and dy == 0:
					continue
				var nx := x + dx
				var ny := y + dy
				if nx < 0 or ny < 0 or nx >= w or ny >= h:
					continue
				var next := ny * w + nx
				if seen[next] == 0 and _is_white_backdrop(img.get_pixel(nx, ny)):
					seen[next] = 1
					queue.append(next)
	# Remove the pale matte from antialiased edges while preserving isolated snow on the roofs.
	for y in range(1, h - 1):
		for x in range(1, w - 1):
			var c := img.get_pixel(x, y)
			if c.a <= 0.0:
				continue
			var next_to_clear := false
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					if img.get_pixel(x + dx, y + dy).a <= 0.0:
						next_to_clear = true
						break
				if next_to_clear:
					break
			if next_to_clear:
				var light := (c.r + c.g + c.b) / 3.0
				if light > 0.80:
					c.a *= clampf((1.0 - light) * 5.0, 0.0, 1.0)
					img.set_pixel(x, y, c)


func _is_white_backdrop(c: Color) -> bool:
	return c.r >= 0.92 and c.g >= 0.92 and c.b >= 0.92 and maxf(c.r, maxf(c.g, c.b)) - minf(c.r, minf(c.g, c.b)) < 0.09


func _opaque_bounds(img: Image) -> Rect2i:
	var min_x := img.get_width()
	var min_y := img.get_height()
	var max_x := -1
	var max_y := -1
	for y in range(img.get_height()):
		for x in range(img.get_width()):
			if img.get_pixel(x, y).a > 0.05:
				min_x = mini(min_x, x)
				min_y = mini(min_y, y)
				max_x = maxi(max_x, x)
				max_y = maxi(max_y, y)
	if max_x < 0:
		return Rect2i()
	return Rect2i(min_x, min_y, max_x - min_x + 1, max_y - min_y + 1)
