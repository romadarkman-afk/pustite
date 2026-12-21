class_name FolkMotion
extends RefCounted
## Опора и мах считаются по пройденному пути в единицах посёлка.

enum View { FRONT, SIDE, REAR }

const WALK_CYCLE := 51.0
const RUN_CADENCE := 2.65
const MAX_CYCLE_DISTANCE := 64.0
const MAX_TRAVEL_SPEED := 110.0
const TURN_LOOK_SECONDS := 0.12


static func view_for(direction: Vector2, previous: View) -> View:
	var threshold := 0.86 if previous == View.SIDE else 1.14
	if absf(direction.x) >= absf(direction.y) * threshold:
		return View.SIDE
	return View.REAR if direction.y < 0.0 else View.FRONT


## Поворот влево/вправо меняется только на боковом ракурсе. Небольшой боковой
## уклон пути при движении к камере не должен зеркалить персонажа.
static func facing_side(direction: Vector2, view: View, previous_side: float) -> float:
	if view == View.SIDE and absf(direction.x) > 0.01:
		return signf(direction.x)
	return previous_side


static func cycle_distance(speed: float) -> float:
	return clampf(speed / RUN_CADENCE, WALK_CYCLE, MAX_CYCLE_DISTANCE)


## Короткие команды не разгоняют фигуру выше заданной скорости.
static func route_duration(distance: float, requested: float) -> float:
	return maxf(maxf(requested, 0.012), maxf(0.0, distance) / MAX_TRAVEL_SPEED)


## x — сдвиг подошвы вдоль пути, y — высота стопы над землёй.
static func foot(cycle: float, span: float) -> Vector2:
	var phase := fposmod(cycle, 1.0)
	if phase < 0.5:
		return Vector2(span * (0.25 - phase), 0.0)
	var swing := (phase - 0.5) * 2.0
	var reach := (smoothstep(0.0, 1.0, swing) - 0.5) * span * 0.5
	return Vector2(reach, sin(PI * swing) * clampf(span * 0.10, 3.0, 6.0))


## x/y — сдвиг кисти относительно обычного хвата, z — угол инструмента.
const WOOD_IMPACT := 0.88


static func knock_pose(phase: float) -> Vector2:
	var lift := smoothstep(0.0, 0.24, phase) * (1.0 - smoothstep(0.68, 1.0, phase))
	var tap := smoothstep(0.24, 0.43, phase) * (1.0 - smoothstep(0.45, 0.68, phase))
	return Vector2(lift * 0.50 + tap * 0.50, tap)


static func fishing_pose(phase: float) -> Vector2:
	var cycle := fposmod(phase, 1.0)
	var windup := smoothstep(0.0, 0.17, cycle) * (1.0 - smoothstep(0.17, 0.32, cycle))
	var cast := smoothstep(0.17, 0.32, cycle) * (1.0 - smoothstep(0.66, 0.91, cycle))
	return Vector2(windup, cast)


static func working_hand(tool: String, phase: float) -> Vector3:
	var cycle := fposmod(phase, 1.0)
	var wave := sin(TAU * cycle)
	match tool:
		"axe":
			var ready := Vector3(5.0, 1.0, 1.25)
			var lifted := Vector3(4.0, -8.0, 0.18)
			var raised := Vector3(12.0, -27.0, -1.14)
			var impact := Vector3(16.0, 8.0, 1.20)
			var recoil := Vector3(12.0, 6.0, 1.43)
			if cycle < 0.31:
				return ready.lerp(lifted, smoothstep(0.0, 0.31, cycle))
			if cycle < 0.63:
				return lifted.lerp(raised, smoothstep(0.31, 0.63, cycle))
			if cycle < WOOD_IMPACT:
				return raised.lerp(impact, smoothstep(0.63, WOOD_IMPACT, cycle))
			if cycle < 0.94:
				return impact.lerp(recoil, smoothstep(WOOD_IMPACT, 0.94, cycle))
			return recoil.lerp(ready, smoothstep(0.94, 1.0, cycle))
		"bucket":
			var lift := 0.5 - 0.5 * cos(TAU * cycle)
			return Vector3(2.0 + 4.0 * lift, 6.0 - 11.0 * lift, -0.18 + 0.38 * lift)
		"can":
			var pour := smoothstep(0.0, 0.26, cycle) * (1.0 - smoothstep(0.64, 0.99, cycle))
			return Vector3(4.0 + 6.0 * pour, -4.0 - 3.0 * pour, pour * 0.88)
		"oar":
			var fishing := fishing_pose(cycle)
			return Vector3(2.0 - 5.0 * fishing.x + 6.0 * fishing.y, -3.0 - 9.0 * fishing.x - 4.0 * fishing.y, 0.0)
		"chalk":
			return Vector3(5.0 + 1.4 * wave, -7.0 - 2.3 * cos(TAU * 2.0 * cycle), -0.27 + wave * 0.51)
	return Vector3.ZERO


## Перенос корпуса под усилие каждого дела: sway, drop, наклон пояса.
static func working_body(tool: String, phase: float) -> Vector3:
	var cycle := fposmod(phase, 1.0)
	var wave := sin(TAU * cycle)
	match tool:
		"axe":
			var load := smoothstep(0.0, 0.54, cycle) * (1.0 - smoothstep(0.64, 0.9, cycle))
			var impact := exp(-pow((cycle - WOOD_IMPACT) / 0.035, 2.0))
			return Vector3(-4.2 * load + 5.7 * impact, 3.8 * impact, -0.13 * load + 0.19 * impact)
		"bucket":
			var lower := 0.5 - 0.5 * cos(TAU * cycle)
			return Vector3(3.2 * wave, 4.5 * lower, 0.16 * lower)
		"can":
			var pour := smoothstep(0.0, 0.26, cycle) * (1.0 - smoothstep(0.64, 0.99, cycle))
			return Vector3(4.0 * pour, 1.8 * pour, 0.13 * pour)
		"oar":
			var fishing := fishing_pose(cycle)
			return Vector3(-2.0 * fishing.x + 2.5 * fishing.y, 0.8 * fishing.y, -0.06 * fishing.x + 0.075 * fishing.y)
		"chalk":
			return Vector3(1.7 * wave, 0.0, 0.06 + 0.02 * wave)
	return Vector3.ZERO
