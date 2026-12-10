class_name RiverLife
extends Node2D
## Редкая вспышка рыбы над настоящей водой карты. Координаты берутся из маски реки,
## поэтому эффект не плавает над дорогой и не появляется на карте без водоёма.

const FISH_PATH := "res://assets/village/realistic/fx/fish_surface.png"
const SAMPLE_STEP := 18
const MIN_GAP := 210.0
const EVENT_GAP := Vector2(9.0, 14.0)
const SHOW_TIME := 1.48
const FISH_SIZE := Vector2(84.0, 56.0)
const FISH_HOP := 29.0

var view: VillageView
var _fish: Texture2D
var _rng := RandomNumberGenerator.new()
var _spots := PackedVector2Array()
var _next_event := 0.0
var _elapsed := -1.0
var _at := Vector2.ZERO
var _direction := 1.0


func setup(owner_view: VillageView) -> void:
	view = owner_view
	_fish = load(FISH_PATH) as Texture2D
	_rng.randomize()
	_refresh_spots()
	_schedule()


func refresh() -> void:
	_refresh_spots()
	_elapsed = -1.0
	_schedule()


func _refresh_spots() -> void:
	_spots.clear()
	if view == null or view.water_mask_path.is_empty():
		return
	var water := view.water_image()
	if water == null or water.is_empty():
		return
	var bounds: Rect2 = view.def.ground_rect
	var seed_text := String(view.def.ground)
	var seed_value := absi(seed_text.hash())
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + 619
	var candidates := PackedVector2Array()
	for y in range(SAMPLE_STEP, water.get_height() - SAMPLE_STEP, SAMPLE_STEP):
		for x in range(SAMPLE_STEP, water.get_width() - SAMPLE_STEP, SAMPLE_STEP):
			if water.get_pixel(x, y).r < 0.72:
				continue
			var p := bounds.position + Vector2(float(x) / water.get_width(), float(y) / water.get_height()) * bounds.size
			var bank_nearby := false
			for offset in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
				var bank := Vector2i(x, y) + Vector2i(offset * SAMPLE_STEP)
				if water.get_pixel(bank.x, bank.y).r < 0.28:
					bank_nearby = true
					break
			if bank_nearby:
				candidates.append(p)
	if candidates.is_empty():
		return
	# Редкие точки с равномерным шагом, чтобы рыба не появлялась группой.
	var first := rng.randi_range(0, candidates.size() - 1)
	_spots.append(candidates[first])
	for _i in range(1, mini(9, candidates.size())):
		var best := Vector2.ZERO
		var best_distance := -1.0
		for _attempt in range(36):
			var candidate := candidates[rng.randi_range(0, candidates.size() - 1)]
			var nearest := 99999.0
			for chosen in _spots:
				nearest = minf(nearest, candidate.distance_to(chosen))
			if nearest > best_distance:
				best = candidate
				best_distance = nearest
		if best_distance < MIN_GAP:
			break
		_spots.append(best)


func _schedule() -> void:
	_next_event = _rng.randf_range(EVENT_GAP.x, EVENT_GAP.y)


static func fish_rect(at: Vector2, t: float) -> Rect2:
	var rise := sin(clampf(t, 0.0, 1.0) * PI)
	var size := FISH_SIZE * (0.72 + rise * 0.28)
	var center := at + Vector2(0.0, -rise * FISH_HOP)
	return Rect2(center - size * 0.5, size)


func _process(delta: float) -> void:
	if _fish == null or _spots.is_empty():
		return
	if _elapsed < 0.0:
		_next_event -= delta
		if _next_event <= 0.0:
			_at = _spots[_rng.randi_range(0, _spots.size() - 1)]
			_direction = -1.0 if _rng.randf() < 0.5 else 1.0
			_elapsed = 0.0
			_schedule()
			queue_redraw()
		return
	_elapsed += delta
	if _elapsed >= SHOW_TIME:
		_elapsed = -1.0
	queue_redraw()


func _draw() -> void:
	if _elapsed < 0.0 or _fish == null:
		return
	var t := clampf(_elapsed / SHOW_TIME, 0.0, 1.0)
	var rise := sin(t * PI)
	var fade := clampf(minf(t / 0.15, (1.0 - t) / 0.28), 0.0, 1.0)
	var rect := fish_rect(_at, t)
	var size := rect.size
	var center := rect.get_center()
	var tint := Color(0.98, 1.0, 1.0, fade)
	draw_set_transform(center, sin(t * TAU) * 0.055 * _direction, Vector2.ONE)
	draw_texture_rect(_fish, Rect2(-size * 0.5, size), false, tint)
	draw_set_transform(Vector2.ZERO)
	# Два быстрых размыкающихся кольца остаются в точке удара о воду.
	if t > 0.34:
		var ripple := clampf((t - 0.34) / 0.66, 0.0, 1.0)
		var rx := 7.0 + ripple * 17.0
		var ry := 2.2 + ripple * 4.3
		draw_set_transform(_at, 0.0, Vector2(rx, ry))
		draw_arc(Vector2.ZERO, 1.0, -0.22, PI + 0.22, 24,
			Color(0.70, 0.82, 0.84, (1.0 - ripple) * 0.48), 0.10, true)
		draw_arc(Vector2.ZERO, 0.62, PI + 0.4, TAU - 0.4, 18,
			Color(0.76, 0.86, 0.87, (1.0 - ripple) * 0.34), 0.10, true)
		draw_set_transform(Vector2.ZERO)
