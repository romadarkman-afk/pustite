class_name VillageNavigation
extends RefCounted
## Проходимость в координатах земли. Один граф для жителя и героя, независимо
## от масштаба камеры и от того, какая часть спрайта закрывает персонажа.

const CELL := 14.0
const FOOT := Vector2(7.0, 4.0)
const WATER_STEP := 4.0
const LIMITS := Rect2(20.0, 152.0, 680.0, 435.0)
const NEIGHBORS: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.DOWN, Vector2i(1, 1), Vector2i(-1, 1)]
const PROP_FEET := {
	"prop_boat": Vector2(0.82, 0.26),
	"prop_nets": Vector2(0.76, 0.32),
	"prop_millstones": Vector2(0.88, 0.32),
	"prop_cart": Vector2(0.78, 0.38),
	"prop_haystack": Vector2(0.84, 0.32),
	"prop_scarecrow": Vector2(0.24, 0.20),
	"prop_graves": Vector2(0.86, 0.26),
	"prop_bench": Vector2(0.85, 0.21),
	"prop_trough": Vector2(0.87, 0.27),
	"prop_crates": Vector2(0.80, 0.37),
	"prop_kennel": Vector2(0.82, 0.34),
	"prop_stump_axe": Vector2(0.62, 0.35),
	"prop_laundry": Vector2(0.84, 0.19),
}
const STATION_FEET := {
	JobDef.Kind.WATER: Vector2(30.0, 18.0),
	JobDef.Kind.WOOD: Vector2(50.0, 30.0),
	JobDef.Kind.LAMP: Vector2(48.0, 18.0),
	JobDef.Kind.FISH: Vector2(55.0, 20.0),
	JobDef.Kind.TALISMAN: Vector2(48.0, 18.0),
	JobDef.Kind.BOX: Vector2(56.0, 24.0),
}

## Контур включает место для ног. Прямоугольник нужен лишь для быстрого отбора.
class Obstacle:
	var id: String
	var polygon: PackedVector2Array
	var bounds: Rect2

	func _init(key: String, shape: PackedVector2Array) -> void:
		id = key
		polygon = shape
		bounds = Rect2(shape[0], Vector2.ZERO)
		for p in shape:
			bounds = bounds.expand(p)
		bounds = bounds.grow(0.01)


var obstacles: Array[Obstacle] = []
var _visual_clearances: Array[Obstacle] = []
var _entries: PackedVector2Array
var _bounds := LIMITS
var _origin := Vector2.ZERO
var _dimensions := Vector2i.ZERO
var _graph: AStar2D
var _water: Image
var _water_rect: Rect2


func setup(view: VillageView) -> void:
	_visual_clearances.clear()
	obstacles.clear()
	_entries.clear()
	_graph = null
	_water = view.water_image()
	_water_rect = view.def.ground_rect
	_bounds = view.def.walk_bounds.intersection(view.def.ground_rect.grow(-3.0))
	if view.def.rails_y >= 0.0:
		_bounds.end.y = minf(_bounds.end.y, view.def.rails_y - 8.0)
	var house_id := 0
	for house: HouseDef in view.def.shelters + view.def.decor:
		var art := view.house_rect(house)
		var width := art.size.x
		var y := view.house_depth_y(house)
		var depth := clampf(art.size.y * 0.29, 22.0, 66.0)
		var left := art.position.x + width * 0.12
		var right := art.end.x - width * 0.10
		var skew := width * 0.10
		var flip := -1.0 if view.door_rect(house).get_center().x > art.get_center().x else 1.0
		var front_left := left + (skew if flip > 0.0 else 0.0)
		var front_right := right - (skew if flip < 0.0 else 0.0)
		obstacles.append(Obstacle.new("house_%d" % house_id, PackedVector2Array([
			Vector2(left - FOOT.x, y - depth - FOOT.y),
			Vector2(right + FOOT.x, y - depth - FOOT.y),
			Vector2(front_right + FOOT.x, y + FOOT.y),
			Vector2(front_left - FOOT.x, y + FOOT.y),
		])))
		house_id += 1
	# Основание колодца остаётся твёрдым на всех картах.
	_add_base("well", view.def.well + Vector2(0.0, 4.0), Vector2(58.0, 34.0))
	for i in view.def.lamps.size():
		_add_base("lamp_%d" % i, view.def.lamps[i], Vector2(11.0, 8.0))
	for i in view.def.props.size():
		var prop := view.def.props[i]
		var id := String(prop.id)
		var dimensions: Vector2 = PROP_FEET.get(id, Vector2(0.72, 0.24))
		_add_base("%s_%d" % [id, i], prop.pos, dimensions * float(prop.get("w", 60.0)))
	for i in view.def.fences.size():
		var fence := view.fence_rect(view.def.fences[i])
		_add_base("fence_%d" % i, Vector2(fence.get_center().x, fence.end.y), Vector2(fence.size.x, 9.0))
	for job in view.def.jobs:
		if STATION_FEET.has(job.kind):
			var footprint: Vector2 = STATION_FEET[job.kind]
			_add_base("station_" + String(job.id), JobLayer.station_anchor(job), footprint)
	# Учитываем точки, где крыша закрывала бы голову и корпус. Узкая зона
	# совпадает с видимым силуэтом дома и оставляет проходы у берега открытыми.
	var zone_id := 0
	var figure_height := VillagerFigure.FIG_TOP * VillagerFigure.LOOK_HEIGHT_MAX
	for house: HouseDef in view.def.shelters + view.def.decor:
		var hidden := view.house_occlusion_rect(house)
		var top := maxf(hidden.position.y + figure_height * 0.8, _bounds.position.y)
		var bottom := minf(hidden.end.y - 3.0, _bounds.end.y)
		if bottom <= top or hidden.size.x <= 0.0:
			zone_id += 1
			continue
		var clear_rect := Rect2(Vector2(hidden.position.x, top), Vector2(hidden.size.x, bottom - top))
		_visual_clearances.append(Obstacle.new("visual_occlusion_%d" % zone_id, PackedVector2Array([
			clear_rect.position,
			Vector2(clear_rect.end.x, clear_rect.position.y),
			clear_rect.end,
			Vector2(clear_rect.position.x, clear_rect.end.y),
		])))
		zone_id += 1
	for i in view.def.shelters.size():
		var door := view.door_rect(view.def.shelters[i])
		var here := Vector2(door.get_center().x, obstacles[i].bounds.end.y + 3.0)
		_entries.append(nearest_ground(here, 1.0, 90.0))


func _add_base(id: String, front: Vector2, dimensions: Vector2) -> void:
	var rect := Rect2(front + Vector2(-dimensions.x * 0.5, -dimensions.y) - FOOT, dimensions + FOOT * 2.0)
	var corner := minf(rect.size.x * 0.16, 9.0)
	obstacles.append(Obstacle.new(id, PackedVector2Array([
		Vector2(rect.position.x + corner, rect.position.y),
		Vector2(rect.end.x - corner, rect.position.y),
		Vector2(rect.end.x, rect.get_center().y),
		Vector2(rect.end.x - corner, rect.end.y),
		Vector2(rect.position.x + corner, rect.end.y),
		Vector2(rect.position.x, rect.get_center().y),
	])))


func entry(house: int) -> Vector2:
	return _entries[house] if house >= 0 and house < _entries.size() else Vector2.INF


func bounds() -> Rect2:
	return _bounds


func _water_at(p: Vector2) -> bool:
	var uv := (p - _water_rect.position) / _water_rect.size
	var x := floori(uv.x * _water.get_width())
	var y := floori(uv.y * _water.get_height())
	return x >= 0 and y >= 0 and x < _water.get_width() and y < _water.get_height() and _water.get_pixel(x, y).r > 0.5


func _dry(p: Vector2) -> bool:
	if _water == null:
		return true
	for offset: Vector2 in [Vector2.ZERO, Vector2(FOOT.x, 0), Vector2(-FOOT.x, 0), Vector2(0, FOOT.y), Vector2(0, -FOOT.y)]:
		if _water_at(p + offset):
			return false
	return true


func is_walkable(p: Vector2, respect_visual_clearance := true) -> bool:
	if not _bounds.has_point(p) or not _dry(p):
		return false
	for obstacle in obstacles:
		if obstacle.bounds.has_point(p) and Geometry2D.is_point_in_polygon(p, obstacle.polygon):
			return false
	if respect_visual_clearance:
		for obstacle in _visual_clearances:
			if obstacle.bounds.has_point(p) and Geometry2D.is_point_in_polygon(p, obstacle.polygon):
				return false
	return true


## Пересечение оснований проверяется по рёбрам, берег проверяется с шагом меньше размера ступни.
func segment_clear(a: Vector2, b: Vector2, respect_visual_clearance := true) -> bool:
	if not _bounds.has_point(a) or not _bounds.has_point(b):
		return false
	var span := Rect2(a, b - a).abs().grow(0.01)
	for obstacle in obstacles:
		if not obstacle.bounds.intersects(span):
			continue
		var poly := obstacle.polygon
		if Geometry2D.is_point_in_polygon(a, poly) or Geometry2D.is_point_in_polygon(b, poly):
			return false
		for i in poly.size():
			if Geometry2D.segment_intersects_segment(a, b, poly[i], poly[(i + 1) % poly.size()]) != null:
				return false
	if respect_visual_clearance:
		for obstacle in _visual_clearances:
			if not obstacle.bounds.intersects(span):
				continue
			var poly := obstacle.polygon
			if Geometry2D.is_point_in_polygon(a, poly) or Geometry2D.is_point_in_polygon(b, poly):
				return false
			for i in poly.size():
				if Geometry2D.segment_intersects_segment(a, b, poly[i], poly[(i + 1) % poly.size()]) != null:
					return false
	if _water != null:
		var steps := maxi(1, ceili(a.distance_to(b) / WATER_STEP))
		for i in range(steps + 1):
			if not _dry(a.lerp(b, float(i) / steps)):
				return false
	return true


## Для тапа по крыше, воде или за краем карты ищется реальное соседнее место.
## bias_y > 0 предпочитает сторону перед фасадом у точки входа.
func nearest_ground(p: Vector2, bias_y := 0.0, radius := 162.0) -> Vector2:
	p = p.clamp(_bounds.position + Vector2.ONE, _bounds.end - Vector2.ONE)
	if is_walkable(p):
		return p
	var best := Vector2.INF
	var best_cost := INF
	for r: float in range(3, ceili(radius) + 1, 3):
		if r > best_cost + 5.0:
			break
		for i in 24:
			var offset := Vector2.RIGHT.rotated(TAU * i / 24.0) * r
			if not is_walkable(p + offset):
				continue
			var cost := r + maxf(0.0, -offset.y) * bias_y
			if cost < best_cost:
				best_cost = cost
				best = p + offset
	return best


func _build_graph(respect_visual_clearance := true) -> void:
	_graph = AStar2D.new()
	_origin = _bounds.position + Vector2.ONE * 2.0
	_dimensions = Vector2i((_bounds.size / CELL).ceil())
	for y in _dimensions.y:
		for x in _dimensions.x:
			var p := _origin + Vector2(x, y) * CELL
			if is_walkable(p, respect_visual_clearance):
				_graph.add_point(_id(Vector2i(x, y)), p)
	for id in _graph.get_point_ids():
		var xy := Vector2i(id % _dimensions.x, id / _dimensions.x)
		var from := _graph.get_point_position(id)
		for offset in NEIGHBORS:
			var next := xy + offset
			if not Rect2i(Vector2i.ZERO, _dimensions).has_point(next):
				continue
			var neighbor := _id(next)
			if _graph.has_point(neighbor) and segment_clear(from, _graph.get_point_position(neighbor), respect_visual_clearance):
				_graph.connect_points(id, neighbor)


func _id(index: Vector2i) -> int:
	return index.x + index.y * _dimensions.x


func _connect_endpoint(id: int, at: Vector2, respect_visual_clearance := true) -> bool:
	_graph.add_point(id, at)
	var center := Vector2i(((at - _origin) / CELL).round())
	var connected := false
	for radius in range(1, 5):
		var extent := Vector2i.ONE * radius
		var region := Rect2i(center - extent, extent * 2 + Vector2i.ONE).intersection(Rect2i(Vector2i.ZERO, _dimensions))
		for y in range(region.position.y, region.end.y):
			for x in range(region.position.x, region.end.x):
				var other := _id(Vector2i(x, y))
				if _graph.has_point(other) and segment_clear(at, _graph.get_point_position(other), respect_visual_clearance):
					_graph.connect_points(id, other)
					connected = true
		if connected:
			break
	return connected


## Пустой массив означает недостижимую цель. Частичный путь не выдаётся за прибытие.
func path(from: Vector2, target: Vector2) -> PackedVector2Array:
	if not is_walkable(from) or not is_walkable(target):
		return PackedVector2Array()
	if segment_clear(from, target):
		return PackedVector2Array([target])
	if _graph == null:
		_build_graph()
	var strict_graph := _graph
	var route := _path_in_graph(from, target, true)
	if not route.is_empty() or _visual_clearances.is_empty():
		return route
	# Если силуэты перекрыли все обходы, физическая проходимость сохраняется.
	# Обычное обновление карты в этом случае делает закрывающий дом прозрачным.
	_graph = null
	_build_graph(false)
	var visible_fallback := _path_in_graph(from, target, false)
	_graph = strict_graph
	return visible_fallback


func _path_in_graph(from: Vector2, target: Vector2, respect_visual_clearance: bool) -> PackedVector2Array:
	var start := _dimensions.x * _dimensions.y
	var finish := start + 1
	var starts := _connect_endpoint(start, from, respect_visual_clearance)
	var ends := _connect_endpoint(finish, target, respect_visual_clearance)
	var steps := _graph.get_point_path(start, finish) if starts and ends else PackedVector2Array()
	_graph.remove_point(start)
	_graph.remove_point(finish)
	var route := PackedVector2Array()
	var index := 0
	while index + 1 < steps.size():
		var next := steps.size() - 1
		while next > index + 1 and not segment_clear(steps[index], steps[next], respect_visual_clearance):
			next -= 1
		route.append(steps[next])
		index = next
	return route
