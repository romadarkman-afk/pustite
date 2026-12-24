class_name FieldWorkRig
extends Node2D
## Рабочие позы из частей исходного спрайта. Плечо, предплечье и верх корпуса
## вращаются целиком. Земля, подпись, выбор цели и тень принадлежат VillagerFigure.

const AXE_REAR := Vector2(0.18, 0.84)
const AXE_FRONT := Vector2(0.27, 0.58)
const AXE_EDGE := Vector2(0.91, 0.19)
const AXE_SIZE := 0.47
const BUCKET_HANDLE := Vector2(0.5, 0.055)
const BUCKET_SIZE := 0.225
const CAN_GRIP := Vector2(0.12, 0.53)
const CAN_TIP := Vector2(0.97, 0.03)
const CAN_HEIGHT := 0.165
const PARCEL_FOOT_X := 0.17
const POUR := 0.44
const CAST_LANDS := 0.48
const CAST_LIFT := 0.83
const UPPER_ARM := 0.172
const LOWER_ARM := 0.161
const SLEEVES := preload("res://assets/folk/realistic/items/work_sleeves.png")
const UPPER_REGION := Rect2(107, 34, 310, 664)
const FOREARM_REGION := Rect2(641, 26, 270, 667)
const BARE_GRIP_REGION := Rect2(1150, 232, 391, 305)
const GLOVE_REGION := Rect2(1702, 232, 398, 321)
const DARK_COATS := [2, 8, 9, 12, 13, 16, 202, 205]
const LIGHT_COATS := [3, 6, 14, 15, 102]

# Левая и правая границы плеч и талии в исходных портретах. Срезы убирают
# стоячие руки, фонарь, клюку и лопату. У каждого остаются лицо и своя одежда.
const CUTS := {
	1: Vector4(0.25, 0.77, 0.25, 0.77), 2: Vector4(0.29, 0.84, 0.31, 0.79),
	3: Vector4(0.21, 0.82, 0.23, 0.80), 4: Vector4(0.21, 0.81, 0.25, 0.77),
	5: Vector4(0.35, 0.82, 0.36, 0.84), 6: Vector4(0.24, 0.78, 0.25, 0.76),
	7: Vector4(0.15, 0.83, 0.20, 0.79), 8: Vector4(0.19, 0.82, 0.22, 0.80),
	9: Vector4(0.28, 0.82, 0.26, 0.81), 10: Vector4(0.20, 0.65, 0.20, 0.67),
	11: Vector4(0.30, 0.79, 0.24, 0.79), 12: Vector4(0.23, 0.82, 0.22, 0.84),
	13: Vector4(0.27, 0.77, 0.27, 0.77), 14: Vector4(0.32, 0.82, 0.31, 0.85),
	15: Vector4(0.21, 0.82, 0.23, 0.79), 16: Vector4(0.24, 0.83, 0.23, 0.81),
	101: Vector4(0.15, 0.48, 0.14, 0.52), 102: Vector4(0.28, 0.58, 0.23, 0.62),
	201: Vector4(0.20, 0.81, 0.21, 0.84), 202: Vector4(0.21, 0.83, 0.23, 0.84),
	203: Vector4(0.24, 0.78, 0.25, 0.82), 204: Vector4(0.23, 0.81, 0.24, 0.79),
	205: Vector4(0.25, 0.79, 0.24, 0.78),
}
const LOWER_CUTS := {
	2: Vector2(0.31, 0.95), 5: Vector2(0.33, 1.0), 7: Vector2(0.14, 0.94),
	14: Vector2(0.26, 1.0), 101: Vector2(0.02, 0.64), 102: Vector2(0.03, 0.67),
	204: Vector2(0.20, 1.0),
}
# Перед грудью у этих исходников книга, корзина или сложенные руки. В рабочем
# костюме их область закрывает соседний участок той же ткани.
const APRONS := [3, 6, 8, 9, 10, 11, 12, 13, 102, 202, 203, 205]

var _source: Texture2D
var _head: Texture2D
var _item: Texture2D
var _id := 0
var _size := Vector2.ZERO
var _cut := Vector4.ZERO
var _waist := Vector2.ZERO
var _chest_rotation := 0.0
var _chest_shift := Vector2.ZERO
var _near_shoulder := Vector2.ZERO
var _far_shoulder := Vector2.ZERO
var _grip := Vector2.ZERO
var _other_grip := Vector2.ZERO
var _item_at := Vector2.ZERO
var _item_angle := 0.0
var _strike := Vector2.ZERO
var _water_line := false
var _is_axe := false
var _kind := ""
var _phase := 0.0
var _target := Vector2.ZERO
var _parcel_height := 0.0
var _parcel_anchor := Vector2.ZERO
var _cast_tip := Vector2.ZERO
var _cast_float := Vector2.ZERO
var _stride: Texture2D
var _sleeve_tint := Color.WHITE
var _far_arm := PackedVector2Array()
var _near_arm := PackedVector2Array()


func configure(source: Texture2D, head: Texture2D, id: int, height: float, item: Texture2D) -> void:
	_source = source
	_head = head
	_item = item
	_id = id
	_size = source.get_size() * (height / source.get_height())
	_cut = CUTS.get(id, Vector4(0.22, 0.80, 0.24, 0.78))
	_waist = _point(Vector2((_cut.z + _cut.w) * 0.5, 0.56))
	_sleeve_tint = Color(0.55, 0.58, 0.62) if id in DARK_COATS else Color.WHITE
	if id in LIGHT_COATS:
		_sleeve_tint = Color(1.37, 1.30, 1.17)

func apply_pose(kind: String, phase: float, strike: Vector2, tap: Vector2, bench: Vector2) -> void:
	if _source == null or _item == null:
		return
	_kind = kind
	_water_line = false
	_stride = null
	_is_axe = kind == "axe"
	_strike = strike
	var h := _size.y
	var p := clampf(phase, 0.0, 1.0)
	var load := smoothstep(0.08, 0.60, p)
	if _is_axe:
		var swing := smoothstep(0.62, FolkMotion.WOOD_IMPACT, p)
		var settle := smoothstep(FolkMotion.WOOD_IMPACT, 1.0, p)
		_chest_rotation = lerpf(lerpf(-0.15 * load, 0.27, swing), 0.0, settle)
		_chest_shift = Vector2(lerpf(lerpf(-0.022, -0.054, load), 0.04, swing) * (1.0 - settle),
			lerpf(0.0, 0.035, swing) * (1.0 - settle)) * h
	else:
		var reach := smoothstep(0.0, 0.27, p) * (1.0 - smoothstep(0.40, 0.68, p))
		var set_down := smoothstep(0.73, 0.92, p) * (1.0 - smoothstep(0.95, 1.0, p))
		_chest_rotation = 0.36 * reach + 0.46 * set_down
		_chest_shift = Vector2(0.035 * (reach + set_down), 0.039 * reach + 0.088 * set_down) * h
	# Руки вращаются от плеч на повернувшемся корпусе. Длина костей задана
	# от роста один раз для всего цикла, кисти привязаны к реквизиту.
	_shoulders()
	if _is_axe:
		_axe_pose(p, h)
	else:
		_water_pose(p, h, tap, bench)
	_finish_pose(1.0 if _is_axe else -1.0)


func _shoulders() -> void:
	_near_shoulder = _upper_point(_point(Vector2(lerpf(_cut.x, _cut.y, 0.77), 0.275)))
	_far_shoulder = _upper_point(_point(Vector2(lerpf(_cut.x, _cut.y, 0.19), 0.285)))


func _finish_pose(elbow_side: float = -1.0) -> void:
	_near_arm = _arm(_near_shoulder, _grip, _size.y, elbow_side)
	_far_arm = _arm(_far_shoulder, _other_grip, _size.y, -1.0)
	queue_redraw()


func pose_oil(phase: float, port: Vector2) -> void:
	_kind = "can"
	_phase = phase
	_target = port
	_water_line = false
	_stride = null
	var h := _size.y
	var reach := smoothstep(0.07, 0.38, phase) * (1.0 - smoothstep(0.68, 0.98, phase))
	var pour := smoothstep(0.31, POUR, phase) * (1.0 - smoothstep(0.62, 0.77, phase))
	_chest_rotation = 0.49 * reach
	_chest_shift = Vector2(0.052, 0.164) * h * reach
	_shoulders()
	var size := _item_size(CAN_HEIGHT)
	_item_angle = lerpf(-0.15, 0.63, pour)
	var tip := ((CAN_TIP - CAN_GRIP) * size).rotated(_item_angle)
	var brace := Vector2(0.45, 0.72)
	var offset := ((brace - CAN_GRIP) * size).rotated(_item_angle)
	var fill := port - Vector2(0, 2.0) - tip
	var idle := _waist + Vector2(0.12, -0.07) * h
	_item_at = _reachable(idle.lerp(fill, reach), _near_shoulder, _far_shoulder - offset, h)
	_grip = _item_at
	_other_grip = _grip + offset
	_finish_pose()


func pose_fishing(phase: float, water: Vector2) -> void:
	_kind = "oar"
	_phase = phase
	_target = water
	_water_line = false
	_stride = null
	var h := _size.y
	var draw_back := smoothstep(0.04, 0.23, phase)
	var cast := smoothstep(0.24, 0.36, phase)
	var lift := smoothstep(CAST_LIFT, 0.97, phase)
	_chest_rotation = -0.13 * draw_back + 0.28 * cast - 0.14 * lift
	_chest_shift = Vector2(-0.013 + 0.036 * cast, 0.014 * cast) * h
	_shoulders()
	var wrist := _waist + Vector2(lerpf(0.07, 0.22, cast), -0.22 - 0.12 * draw_back + 0.19 * cast - 0.1 * lift) * h
	var angle := lerpf(lerpf(-0.93, -2.02, draw_back), -0.27, cast) - 0.72 * lift
	var direction := Vector2.RIGHT.rotated(angle)
	var offset := direction * h * 0.105
	_grip = _reachable(wrist, _near_shoulder, _far_shoulder + offset, h)
	_other_grip = _grip - offset
	_cast_tip = _grip + direction * h * 0.73 + Vector2(0, h * 0.025 * cast)
	var flight := smoothstep(0.31, CAST_LANDS, phase)
	var flying := _cast_tip.lerp(water, flight) - Vector2(0, sin(flight * PI) * h * 0.13)
	_cast_float = flying.lerp(_cast_tip + Vector2(0, h * 0.16), lift)
	_finish_pose()


func pose_door(phase: float, latch: Vector2) -> void:
	_kind = "door"
	_phase = phase
	_target = latch
	_water_line = false
	_stride = null
	# Высота ручки меняется от дома к дому. Низкую ручку берут с наклоном,
	# а у высокой плечо остаётся над опорной ногой.
	var low := smoothstep(-0.60, -0.29, latch.y / _size.y)
	_chest_rotation = phase * lerpf(0.14, 0.48, low)
	_chest_shift = Vector2(0.005, lerpf(0.02, 0.193, low)) * _size.y * phase
	_shoulders()
	var near_idle := _near_shoulder + Vector2(0.039, 0.267) * _size.y
	_grip = near_idle.lerp(latch, phase)
	_other_grip = _far_shoulder + Vector2(0.043, 0.268) * _size.y
	_finish_pose()


func pose_parcel(lift: float, stride: Texture2D, step: float, parcel: int) -> void:
	_kind = "parcel"
	_phase = lift
	_water_line = false
	_stride = stride
	var h := _size.y
	var bend := smoothstep(0.0, 0.32, lift) * (1.0 - smoothstep(0.43, 0.98, lift))
	_chest_rotation = 0.66 * bend
	_chest_shift = Vector2(0.015 * sin(step), 0.252 * bend + 0.011 * absf(sin(step))) * h
	_shoulders()
	var layout := parcel_layout(parcel)
	_parcel_height = layout.z
	_parcel_anchor = Vector2(layout.x, layout.y)
	var size := _item_size(_parcel_height)
	var place := Vector2(PARCEL_FOOT_X * h, -(1.0 - _parcel_anchor.y) * size.y)
	var carried := _waist + Vector2(0.145, -0.045 + 0.015 * sin(step)) * h
	var offset := Vector2(-size.x * 0.42, size.y * (0.27 if parcel == JobDef.Kind.WATER else 0.04))
	var raised := smoothstep(0.38, 0.96, lift)
	var desired := place.lerp(carried, raised)
	var release := 1.0 - smoothstep(0.05, 0.31, lift)
	if raised == 0.0:
		# У земли дальняя рука доходит до груза за счёт наклона, пока сам груз стоит.
		var reach := (UPPER_ARM + LOWER_ARM - 0.002) * h
		var far := place + offset - _far_shoulder
		_chest_shift += (far - far.limit_length(reach)) * (1.0 - release)
		_shoulders()
	_item_at = _reachable(desired, _near_shoulder, _far_shoulder - offset, h) if raised > 0.0 else place
	_grip = _item_at.lerp(_near_shoulder + Vector2(0.09, 0.24) * h, release)
	_other_grip = (_item_at + offset).lerp(_far_shoulder + Vector2(0.06, 0.25) * h, release)
	_item_angle = 0.0
	_finish_pose()


static func parcel_layout(parcel: int) -> Vector3:
	match parcel:
		JobDef.Kind.WATER: return Vector3(BUCKET_HANDLE.x, BUCKET_HANDLE.y, 0.215)
		JobDef.Kind.FISH: return Vector3(0.70, 0.41, 0.19)
	return Vector3(0.72, 0.56, 0.27)


## Ошибка контакта измеряется в самой позе, в координатах спрайта.
func contact_error() -> float:
	if _kind == "can" and _phase >= POUR and _phase <= 0.60:
		var tip := _item_at + ((CAN_TIP - CAN_GRIP) * _item_size(CAN_HEIGHT)).rotated(_item_angle)
		return tip.distance_to(_target - Vector2(0, 2.0))
	if _kind == "oar" and _phase >= CAST_LANDS and _phase <= CAST_LIFT:
		return _cast_float.distance_to(_target)
	if _kind == "door" and _phase >= 0.999:
		return _near_arm[2].distance_to(_target)
	return INF


func _axe_pose(p: float, h: float) -> void:
	var size := _item_size(AXE_SIZE)
	var edge := (AXE_EDGE - AXE_REAR) * size
	var grip_delta := (AXE_FRONT - AXE_REAR) * size
	var up := smoothstep(0.10, 0.60, p)
	var swing := smoothstep(0.61, FolkMotion.WOOD_IMPACT, p)
	var down := smoothstep(FolkMotion.WOOD_IMPACT, 1.0, p)
	_item_angle = lerpf(lerpf(0.62, -0.52, up), _impact_angle(edge, grip_delta, h), swing)
	_item_angle = lerpf(_item_angle, 0.62, down)
	var ready := _waist + Vector2(0.13, -0.135) * h
	var raised := _waist + Vector2(0.055, -0.49) * h
	var hit := _strike - edge.rotated(_item_angle)
	var wrist := ready.lerp(raised, up).lerp(hit, swing).lerp(ready, down)
	var front_offset := grip_delta.rotated(_item_angle)
	_item_at = _reachable(wrist, _near_shoulder, _far_shoulder - front_offset, h)
	_grip = _item_at
	_other_grip = _item_at + front_offset


func _impact_angle(edge: Vector2, grip_delta: Vector2, h: float) -> float:
	var best := INF
	var angle := 1.65
	var limit := (UPPER_ARM + LOWER_ARM) * h
	for i in range(13):
		var candidate := 1.39 + 0.046 * i
		var wrist := _strike - edge.rotated(candidate)
		var over := maxf(0.0, wrist.distance_to(_near_shoulder) - limit)
		over += maxf(0.0, (wrist + grip_delta.rotated(candidate)).distance_to(_far_shoulder) - limit)
		var cost := over * 3.0 + absf(candidate - 1.66)
		if cost < best:
			best = cost
			angle = candidate
	return angle


func blade_error() -> float:
	if not _is_axe or _item == null:
		return 0.0
	var edge := (AXE_EDGE - AXE_REAR) * _item_size(AXE_SIZE)
	return (_item_at + edge.rotated(_item_angle)).distance_to(_strike)


func _water_pose(p: float, h: float, tap: Vector2, bench: Vector2) -> void:
	# Фазы: опустить к воде, подтянуть за верёвку, взять за дужку,
	# поставить наполненное ведро. На Мельничном дворе источник открытый.
	var dip := smoothstep(0.03, 0.28, p)
	var lift := smoothstep(0.34, 0.64, p)
	var set_down := smoothstep(0.72, 0.93, p)
	var top := Vector2(maxf(tap.x, h * 0.18), tap.y)
	var starting := top - Vector2(h * 0.025, h * 0.18)
	var immersed := top - Vector2(0.0, h * 0.035)
	var raised := _waist + Vector2(h * 0.31, -h * 0.055)
	var resting := bench - Vector2(h * 0.06, _item_size(BUCKET_SIZE).y * (1.0 - BUCKET_HANDLE.y))
	var handle := starting.lerp(immersed, dip).lerp(raised, lift).lerp(resting, set_down)
	var rope := Vector2(-0.03, -0.145).lerp(Vector2.ZERO, smoothstep(0.51, 0.65, p)) * h
	var far := Vector2(0.018, -0.067).lerp(Vector2(0.055, 0.075), smoothstep(0.53, 0.70, p)) * h
	_water_line = p < 0.65
	if _water_line:
		far.x = 0.0
	var release := smoothstep(0.92, 0.985, p)
	_item_angle = lerpf(-0.10, 0.045, lift) * sin(p * TAU) * (1.0 - set_down)
	var held := _reachable(handle + rope, _near_shoulder, _far_shoulder - far, h) - rope
	_item_at = held.lerp(resting, release)
	_grip = _item_at + rope
	_other_grip = _grip + far
	if release > 0.0:
		var reach := (UPPER_ARM + LOWER_ARM - 0.001) * h
		_grip = _grip.lerp(_near_shoulder + Vector2(h * 0.07, h * 0.23), release)
		_other_grip = _other_grip.lerp(_far_shoulder + Vector2(h * 0.08, h * 0.24), release)
		_grip = _near_shoulder + (_grip - _near_shoulder).limit_length(reach)
		_other_grip = _far_shoulder + (_other_grip - _far_shoulder).limit_length(reach)


static func _reachable(target: Vector2, first: Vector2, second: Vector2, height: float) -> Vector2:
	var reach := height * (UPPER_ARM + LOWER_ARM - 0.001)
	for i in range(4):
		target = first + (target - first).limit_length(reach)
		target = second + (target - second).limit_length(reach)
	return target


static func _arm(start: Vector2, goal: Vector2, height: float, elbow_side: float) -> PackedVector2Array:
	var upper := UPPER_ARM * height
	var lower := LOWER_ARM * height
	var aim := goal - start
	var direction := aim.normalized() if aim.length_squared() > 0.001 else Vector2.DOWN
	var distance := clampf(aim.length(), absf(upper - lower) + 0.02, upper + lower - 0.001)
	var projection := (upper * upper + distance * distance - lower * lower) / (2.0 * distance)
	var bend := sqrt(maxf(0.0, upper * upper - projection * projection))
	var elbow := start + direction * projection + direction.orthogonal() * bend * elbow_side
	return PackedVector2Array([start, elbow, start + direction * distance])


func _point(uv: Vector2) -> Vector2:
	return (uv - Vector2(0.5, 1.0)) * _size


func _upper_point(point: Vector2) -> Vector2:
	return _waist + _chest_shift + (point - _waist).rotated(_chest_rotation)


func _item_size(height: float) -> Vector2:
	return _item.get_size() * (_size.y * height / _item.get_height())


func _photo(points: PackedVector2Array, uvs: PackedVector2Array, texture: Texture2D, tint := Color.WHITE) -> void:
	draw_polygon(points, PackedColorArray([tint]), uvs, texture)


func _cutout(uvs: PackedVector2Array, upper: bool) -> void:
	var points := PackedVector2Array()
	for uv: Vector2 in uvs:
		points.append(_upper_point(_point(uv)) if upper else _point(uv))
	_photo(points, uvs, _source)


func _draw() -> void:
	if _source == null or _near_arm.is_empty():
		return
	var edge: Vector2 = LOWER_CUTS.get(_id, Vector2(0.02, 0.98))
	if _stride != null:
		var gait_size := _stride.get_size()
		var width := gait_size.x * _size.y / gait_size.y
		draw_texture_rect_region(_stride, Rect2(-width * 0.5, -_size.y * 0.48, width, _size.y * 0.48),
			Rect2(0.0, gait_size.y * 0.52, gait_size.x, gait_size.y * 0.48))
	else:
		_cutout(PackedVector2Array([
			Vector2(_cut.z, 0.565), Vector2(_cut.w, 0.565),
			Vector2(edge.y, 0.70), Vector2(edge.y, 1.0),
			Vector2(edge.x, 1.0), Vector2(edge.x, 0.71),
		]), false)
	_draw_sleeve(_far_arm, Color(0.79, 0.77, 0.73))
	_cutout(PackedVector2Array([
		Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(1.0, 0.213),
		Vector2(_cut.y, 0.252), Vector2(_cut.y, 0.34), Vector2(_cut.w, 0.646),
		Vector2(_cut.z, 0.646), Vector2(_cut.x, 0.34), Vector2(_cut.x, 0.252),
		Vector2(0.0, 0.213),
	]), true)
	if _id in APRONS:
		_draw_clear_apron()
	if _head != null:
		_draw_head()
	_draw_sleeve(_near_arm, Color.WHITE)
	if _water_line:
		var top := _other_grip if _other_grip.y < _grip.y else _grip
		draw_line(top, _item_at, Color("2c2015"), 2.15, true)
		draw_line(top - Vector2(0.35, 0.0), _item_at - Vector2(0.35, 0.0), Color("a89471"), 0.7, true)
	match _kind:
		"axe": _draw_held_item(AXE_SIZE, AXE_REAR)
		"bucket": _draw_held_item(BUCKET_SIZE, BUCKET_HANDLE)
		"can":
			_draw_held_item(CAN_HEIGHT, CAN_GRIP)
			if _phase >= POUR and _phase <= 0.62:
				var tip := _item_at + ((CAN_TIP - CAN_GRIP) * _item_size(CAN_HEIGHT)).rotated(_item_angle)
				draw_line(tip, _target, Color("d7ac62"), 0.95, true)
		"oar": _draw_cast()
		"parcel": _draw_held_item(_parcel_height, _parcel_anchor)
	_draw_hand(_far_arm[2], _far_arm[2] - _far_arm[1], Color(0.82, 0.80, 0.76))
	_draw_hand(_near_arm[2], _near_arm[2] - _near_arm[1], Color.WHITE)


func _draw_held_item(height: float, anchor: Vector2) -> void:
	var size := _item_size(height)
	draw_set_transform(_item_at, _item_angle)
	draw_texture_rect(_item, Rect2(-anchor * size, size), false)
	draw_set_transform(Vector2.ZERO)


func _draw_cast() -> void:
	var butt := _other_grip.lerp(_grip, -0.8)
	var bend := _grip.lerp(_cast_tip, 0.68) - Vector2(0, _size.y * 0.025)
	var points := PackedVector2Array([butt, _other_grip, _grip, bend, _cast_tip])
	draw_polyline(points, Color("342519"), 2.15, true)
	draw_polyline(points, Color("a5814e"), 0.85, true)
	var sag := _cast_tip.lerp(_cast_float, 0.55) + Vector2(0, 2.8)
	draw_polyline(PackedVector2Array([_cast_tip, sag, _cast_float]), Color(0.92, 0.89, 0.81, 0.75), 0.84, true)
	if _phase < CAST_LANDS or _phase > CAST_LIFT:
		draw_line(_cast_float - Vector2(0, 2.6), _cast_float, Color("bd6b47"), 1.8, true)


func _draw_clear_apron() -> void:
	var center := (_cut.z + _cut.w) * 0.5
	var half := (_cut.w - _cut.z) * 0.46
	var band := PackedVector2Array([
		Vector2(center - half, 0.355), Vector2(center + half, 0.355),
		Vector2(center + half, 0.575), Vector2(center - half, 0.575),
	])
	var uvs := PackedVector2Array([
		Vector2(center - half, 0.565), Vector2(center + half, 0.565),
		Vector2(center + half, 0.715), Vector2(center - half, 0.715),
	])
	var points := PackedVector2Array()
	for uv: Vector2 in band:
		points.append(_upper_point(_point(uv)))
	_photo(points, uvs, _source, Color(0.93, 0.91, 0.88))


func _draw_head() -> void:
	var src_height := _head.get_height() * 0.21
	var ratio := _size.y * 0.208 / src_height
	var width := _head.get_width() * ratio
	var at := _upper_point(_point(Vector2(0.5, 0.0)))
	draw_set_transform(at, _chest_rotation)
	draw_texture_rect_region(_head, Rect2(-width * 0.5, 0.0, width, _size.y * 0.208),
		Rect2(0.0, 0.0, _head.get_width(), src_height))
	draw_set_transform(Vector2.ZERO)


func _draw_sleeve(arm: PackedVector2Array, tint: Color) -> void:
	_draw_segment(arm[0], arm[1], UPPER_REGION, _size.y * 0.026, _sleeve_tint * tint)
	_draw_segment(arm[1], arm[2], FOREARM_REGION, _size.y * 0.026, _sleeve_tint * tint)


func _draw_segment(a: Vector2, b: Vector2, region: Rect2, overlap: float, tint: Color) -> void:
	var length := a.distance_to(b) + overlap
	var width := length * region.size.x / region.size.y
	draw_set_transform(a, (b - a).angle() - PI * 0.5)
	draw_texture_rect_region(SLEEVES, Rect2(-width * 0.5, -overlap * 0.55, width, length), region, tint)
	draw_set_transform(Vector2.ZERO)


func _draw_hand(at: Vector2, forearm: Vector2, tint: Color) -> void:
	var region := GLOVE_REGION if _id in DARK_COATS else BARE_GRIP_REGION
	var width := _size.y * 0.073
	var size := region.size * (width / region.size.x)
	draw_set_transform(at, forearm.angle())
	draw_texture_rect_region(SLEEVES, Rect2(-size * Vector2(0.53, 0.50), size), region, tint)
	draw_set_transform(Vector2.ZERO)
