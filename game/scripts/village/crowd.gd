
class_name Crowd
extends Node2D
## Жители на поле. Днём стоят кольцом вокруг колодца (вы — ближе всех к зрителю),
## по колоколу бегут к убежищам и встают у двери в порядке прибытия. Погибшие остаются надгробиями там,
## где их застала ночь. Изгнанные уходят в туман.
const ARC := 2.3          ## полудуга кольца, рад: задний сектор за колодцем пустой
const MAX_ACTIVE_FIDGETS := 2  ## свободные жители двигаются независимо, без синхронного «строя»
const MAX_LABEL_OFFSET := 56.0 ## запас, чтобы разнести соседние имена; при смещении рисуется указатель к фигуре
const MAX_LABEL_EDGE_OFFSET := 88.0 ## запас, чтобы целиком удержать плашку в поле у самого края
const MAX_NPC_LABEL_OFFSET := 56.0 ## имя хозяина локации не уходит далеко от его фигуры
var view: VillageView
var book: LookBook
var figures: Dictionary[int, VillagerFigure] = {}
var ring: Dictionary[int, Vector2] = {}
var day_life := false           ## днём жители переминаются, чешут затылок и шепчутся
var _whisper_in := 4.0
var _fidget_clock := 2.0
var _life_rng := RandomNumberGenerator.new()
var _visit_day := -1
var _visit_clock := 0.0
var _visit_after: Dictionary[int, float] = {}
var _visit_targets: Dictionary[int, Vector2] = {}
var _label_layout_clock := 0.0
var _indoors: Dictionary[int, int] = {}
var place_grade := Color.WHITE
var _layout_heights: Array[float] = []    ## рост жителей текущей расстановки (имя закрыто телом того, кто стоит ближе)
var whispers := 0               ## для самотеста
var flinched := 0               ## сколько жителей вздрогнули на последний колокол
var npc: Npc = null              ## хозяин места вне голосования (TASK-021): мельник, Игнат, начальник станции
var npcs: Dictionary[String, Npc] = {}   ## все хозяева места этой главы; npc — первый из них
var fx_frost := 0.0              ## иней и влага на фигурах (TASK-067), задаёт VillageView по погоде
var fx_wet := 0.0
func _ready() -> void:
	y_sort_enabled = true
func clear() -> void:
	_visit_day = -1
	_visit_after.clear()
	_visit_targets.clear()
	for f: VillagerFigure in figures.values():
		f.queue_free()
	figures.clear()
	ring.clear()
	_indoors.clear()
	day_life = false
	_fidget_clock = 2.0
	for n: Npc in npcs.values():
		n.queue_free()
	npcs.clear()
	npc = null
func populate(m: Match) -> void:
	clear()
	_life_rng.seed = absi(m.rng.seed) + 7919
	_fidget_clock = _life_rng.randf_range(1.2, 3.0)
	view.set_open_count(m.config.shelters)   # таблички этой партии — до расстановки
	var figs: Array[VillagerFigure] = []
	var used := {}          # картинки жителей: повтор, только когда подходящие кончились
	for named: Villager in m.villagers:      # закреплённые лица заняты заранее, чтобы пул их не раздал
		var named_id := VillagerFigure.named_sprite(named)
		if named_id > 0:
			used[named_id] = true
	for v: Villager in m.villagers:
		var f := VillagerFigure.new()
		var l := book.for_name(v.name, v.is_player).duplicate() as LookDef
		if not v.is_player:
			l.female = v.female
			l.age = 0 if v.age < 28 else (2 if v.age >= 55 else 1)
			l.height = clampf(l.height, 0.96, 1.06)
		f.setup(v.name, Cosmetics.dress(l, Save.hat) if v.is_player else l, v.is_player)
		f.set_fidget_seed(hash("%d:%d" % [v.id, m.rng.seed]))
		f.set_identity_color(v.id)
		if v.is_player:
			f.set_sprite(Cosmetics.avatar_sprite(Save.avatar_id, l))
			f.set_hero_hat(Save.hat if Save.avatar_id == "hero" else "own")
		else:
			var gs := VillagerFigure.guest_sprite(v.guest_id)
			f.sprite_id = gs if gs > 0 else VillagerFigure.pick_cast_sprite(v, used)
		f.modulate = _figure_tint()
		add_child(f)
		if v.is_player:
			f.set_lantern(Save.lantern)
			f.set_brooch(Save.brooch)
		figures[v.id] = f
		f.set_weather_fx(fx_frost, fx_wet)
		f.set_cast_shadow(view.shadow_alpha(view.night) if view != null else 0.0)
		figs.append(f)
	var widths: Array[float] = []
	for f: VillagerFigure in figs:
		widths.append(f.label_rect_local().size.x)        # ширина имени вместе с капсулой
	var heights: Array[float] = []
	for f: VillagerFigure in figs:
		heights.append(f.look.height if f.look != null else 1.0)
	var spots := layout_day(widths, heights)
	var square_center_x := view.def.square_center.x if view != null else 360.0
	for i in range(figs.size()):
		var ground := walk_clamp(spots[i])
		figs[i].position = ground
		ring[m.villagers[i].id] = ground
	for i in range(figs.size()):
		var ground := figs[i].position
		var gaze_x := square_center_x
		# У части жителей взгляд направлен на ближайшего соседа по ряду.
		# Это сохраняет ощущение общей площади, когда почти все стоят с одной стороны центра.
		if posmod(m.villagers[i].id + int(m.rng.seed), 3) == 0:
			var nearest_index := -1
			var nearest_cost := INF
			for j in range(figs.size()):
				if j == i:
					continue
				var other := figs[j].position
				var dy := absf(other.y - ground.y)
				var dx := absf(other.x - ground.x)
				if dy > 84.0 or dx < 12.0 or dx > 190.0:
					continue
				var cost := dx * dx + dy * dy * 1.5
				if cost < nearest_cost:
					nearest_cost = cost
					nearest_index = j
			if nearest_index >= 0:
				gaze_x = figs[nearest_index].position.x
		if absf(gaze_x - ground.x) < 20.0:
			gaze_x += 56.0 if i % 2 == 0 else -56.0
		figs[i].face_toward_x(gaze_x)
	for id: String in m.all_npcs():
		if not Npc.has_def(id):
			continue
		var n := Npc.new()
		n.setup(id)
		n.modulate = _figure_tint()
		add_child(n)
		n.position = walk_clamp(n.position)
		var npc_gaze_x := square_center_x
		if absf(npc_gaze_x - n.position.x) < 20.0:
			npc_gaze_x += 56.0 if posmod(id.hash(), 2) == 0 else -56.0
		n.face_toward_x(npc_gaze_x)
		n.set_weather_fx(fx_frost, fx_wet)
		npcs[id] = n
		if npc == null:
			npc = n
## Хозяин места получает тап, если он ближе жителя в зоне пересечения.
func npc_at(global_pos: Vector2) -> String:
	var resident_distance := INF
	for vid: int in figures:
		var figure: VillagerFigure = figures[vid]
		if not figure.visible or figure.shelter_position == VillagerFigure.ShelterPosition.INSIDE \
			or figure.state == VillagerFigure.State.DEAD or figure.state == VillagerFigure.State.GONE:
			continue
		var resident_hit := figure.hit_rect_global()
		if resident_hit.has_point(global_pos):
			resident_distance = minf(resident_distance, resident_hit.get_center().distance_to(global_pos))
	var best_id := ""
	var best_distance := INF
	for id: String in npcs:
		var n: Npc = npcs[id]
		var host_hit := n.hit_rect_global()
		if n.visible and host_hit.has_point(global_pos):
			var distance := host_hit.get_center().distance_to(global_pos)
			if distance < best_distance and distance < resident_distance:
				best_id = id
				best_distance = distance
	return best_id
## Днём — два ряда. Передний перед колодцем (вы в центре), задний на уровне колодца,
## место у самого колодца свободно. Шаг в ряду — по ширине имени, между рядами 76 px:
## имя заднего не прячется за спиной переднего.
const ROW_FRONT := 98.0
const ROW_BACK := -50.0
const WELL_GAP := 66.0
const GAP := 4.0
const MIN_W := 58.0        ## место под фигурку и колонку отметок справа от головы
## Ночью у двери: шаг шире самого длинного имени, ряды не налезают.
const QUEUE_COL := 72.0
const QUEUE_ROW := 122.0
## Прямоугольник, который занимает житель с именем шириной w: тело и подпись.
## Дневной ряд: прямоугольник по настоящей форме фигурки — справа колонка значков шире.
## Проверяется только против табличек, поэтому места в ряду меньше не становится.
static func fig_rect(p: Vector2, w: float) -> Rect2:
	var ww := maxf(w, MIN_W)
	var left := maxf(ww * 0.5, VillagerFigure.MARK_X + 14.0)
	var right := maxf(ww * 0.5, VillagerFigure.MARK_X + 14.0)
	# высота — по самому высокому жителю (рост до 1.07 с шапкой): иначе макушка задевает табличку дома
	var top := VillagerFigure.FIG_TOP * 1.08
	return Rect2(p.x - left, p.y - top, left + right, top + 27.0)
static func slot_rect(p: Vector2, w: float) -> Rect2:
	var ww := maxf(w, MIN_W)
	return Rect2(p.x - ww * 0.5, p.y - 90.0, ww, 117.0)
## Препятствия для расстановки: таблички открытых убежищ (и, если нужно, место игрока).
func obstacles(with_player: bool) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for i in range(view.open_count):
		out.append(view.shelter_label_rect_local(i).grow(4.0))
	# Оставляем место у дел свободным: иначе таблички работ и их физические
	# точки оказываются под жителями уже при начальной расстановке.
	if view.jobs_layer != null and view.jobs_layer.m != null:
		for job: JobDef in view.jobs_layer.m.jobs:
			var station := JobLayer.station_anchor(job)
			out.append(Rect2(station - Vector2(26.0, 38.0), Vector2(52.0, 54.0)))
	if with_player and figures.has(0):
		# настоящий прямоугольник твоей фигурки: тело, стрелка «ты» над головой, имя
		var f: VillagerFigure = figures[0]
		var p: Vector2 = ring.get(0, f.position)
		var r := f.body_rect_local().merge(f.label_rect_local())
		r.position += p
		out.append(r.grow(4.0))
	return out
func _free(r: Rect2, obs: Array[Rect2]) -> bool:
	for o: Rect2 in obs:
		if r.intersects(o):
			return false
	return true
## Последний запасной вариант: любое свободное место на площади, где житель виден целиком и не
## задевает уже расставленных, ближе к середине. Нужен, когда дома закрыли концы рядов.
func _any_spot(out: Array[Vector2], widths: Array[float], i: int, w: float, obs: Array[Rect2], walls: Array[Rect2]) -> Vector2:
	var taken: Array[Rect2] = obs.duplicate()
	for k in range(i):
		taken.append(fig_rect(out[k], maxf(widths[k], MIN_W)))
	var c := view.def.square_center
	var r := view.def.square_radii * Vector2(1.1, 1.3)
	var best := Vector2.INF
	var best_d := INF
	var y := c.y - r.y
	while y <= minf(c.y + r.y, view.def.camera_band.end.y - 30.0):
		var x := VillageView.SAFE_X.x + w * 0.5
		while x <= VillageView.SAFE_X.y - w * 0.5:
			var p := Vector2(x, y)
			var d := ((p - c) / r).length()
			if d <= 1.0 and d < best_d and _spot_ok(p, w, taken, walls) and _conflicts(p, w, out, widths, i) == 0:
				best = p
				best_d = d
			x += 8.0
		y += 8.0
	return best
## Прямоугольники имени (w — ширина с капсулой) и тела, как их считает фигурка: имя под ступнями,
## тело выше точки. У игрока над головой стрелка «ты», поэтому тело выше на 26.
static func _label_box(p: Vector2, w: float) -> Rect2:
	return Rect2(p.x - w * 0.5, p.y + 6.0, w, 21.0)
static func _body_box(p: Vector2, tall: bool, h: float = VillagerFigure.LOOK_HEIGHT_MAX) -> Rect2:
	var top := VillagerFigure.FIG_TOP * h + (26.0 if tall else 0.0)
	return Rect2(p.x - 23.0, p.y - top, 46.0, top + 2.0)
## Рост жителя номер k в текущей расстановке; не заданный считаем самым высоким.
func _h(k: int) -> float:
	return _layout_heights[k] if k < _layout_heights.size() else VillagerFigure.LOOK_HEIGHT_MAX
## Сколько уже стоящих мешают жителю в точке p: имена налезают друг на друга или имя дальнего
## закрыто телом ближнего. Игрок (индекс 0) выше остальных из-за стрелки «ты».
func _conflicts(p: Vector2, w: float, out: Array[Vector2], widths: Array[float], i: int) -> int:
	var n := 0
	var lp := _label_box(p, w).grow(2.0)
	var bp := _body_box(p, false, _h(i))
	for k in range(i):
		var q := out[k]
		var lq := _label_box(q, widths[k]).grow(2.0)
		if lp.intersects(lq):
			n += 1
		elif q.y > p.y + 0.5 and lp.intersects(_body_box(q, k == 0, _h(k))):
			n += 1
		elif p.y > q.y + 0.5 and lq.intersects(bp):
			n += 1
	return n
## Насколько жителя в точке p мешают уже стоящим: x — площадь настоящих наложений имён и тел,
## y — площадь наложений с запасом в 2 пикселя. Нужна, когда мест без помех нет: из плохих
## выбирается то, где имя закрыто меньше всего, а не просто с меньшим числом касаний.
func _overlap(p: Vector2, w: float, out: Array[Vector2], widths: Array[float], i: int) -> Vector2:
	var real := 0.0
	var margin := 0.0
	var lp := _label_box(p, w)
	var bp := _body_box(p, false, _h(i))
	for k in range(i):
		var q := out[k]
		var lq := _label_box(q, widths[k])
		var pairs: Array[Rect2] = [lp]
		var others: Array[Rect2] = [lq]
		if q.y > p.y + 0.5:
			pairs.append(lp)
			others.append(_body_box(q, k == 0, _h(k)))
		elif p.y > q.y + 0.5:
			pairs.append(lq)
			others.append(bp)
		for n in range(pairs.size()):
			var hit0 := pairs[n].intersection(others[n])
			if hit0.has_area():
				real += hit0.get_area()
			var hit2 := pairs[n].grow(2.0).intersection(others[n].grow(2.0))
			if hit2.has_area():
				margin += hit2.get_area()
	return Vector2(real, margin)
## Совсем последний вариант: свободное от домов место, где меньше всего помех именам, а среди
## равных самое далёкое от уже стоящих. Житель не прячется за церковью. Сначала ищем на площади,
## не нашли место без настоящих наложений: поле поиска шире, до краёв кадра.
func _roomiest_spot(out: Array[Vector2], widths: Array[float], i: int, obs: Array[Rect2], walls: Array[Rect2]) -> Vector2:
	var c := view.def.square_center
	var best := Vector2.INF
	var best_gap := -1.0
	var best_bad := INF
	var best_real := INF
	var top_limit := view.def.camera_band.position.y + VillagerFigure.FIG_TOP * 1.1 + 4.0
	for stretch: float in [1.0, 1.4, 1.8]:
		var r := view.def.square_radii * Vector2(1.1, 1.3) * stretch
		var y := maxf(c.y - r.y, top_limit)
		while y <= minf(c.y + r.y, view.def.camera_band.end.y - 30.0):
			var x := VillageView.SAFE_X.x + 30.0
			while x <= VillageView.SAFE_X.y - 30.0:
				var p := Vector2(x, y)
				if ((p - c) / r).length() <= 1.0 and not _hidden(p, true) and not _point_in_walls(p, walls) and _free(fig_rect(p, MIN_W), obs):
					var gap := INF
					for k in range(i):
						gap = minf(gap, Vector2((p.x - out[k].x) * 0.6, p.y - out[k].y).length())
					var ov := _overlap(p, widths[i], out, widths, i)
					var bad := ov.x * 10.0 + ov.y
					if bad < best_bad - 0.01 or (absf(bad - best_bad) <= 0.01 and gap > best_gap):
						best_bad = bad
						best_real = ov.x
						best_gap = gap
						best = p
				x += 8.0
			y += 8.0
		if best_real <= 0.0:
			break
	return best
## Стоял бы за домом или колодцем: ступни внутри картинки предмета, выше точки, где тот стоит.
## Резервная раскладка ищет свободную точку по всей видимой площади. Старый запасной
## вариант выбирал место с наименьшим перекрытием, из-за чего жители могли закрывать друг друга.
func _collision_free_spot(out: Array[Vector2], widths: Array[float], i: int, width: float, obs: Array[Rect2], walls: Array[Rect2]) -> Vector2:
	var center := view.def.square_center
	var radii := view.def.square_radii * Vector2(1.35, 1.45)
	var top := view.def.camera_band.position.y + VillagerFigure.FIG_TOP * VillagerFigure.LOOK_HEIGHT_MAX + 8.0
	var bottom := view.def.camera_band.end.y - 30.0
	var best := Vector2.INF
	var best_cost := INF
	for y in range(roundi(top), roundi(bottom) + 1, 10):
		for x in range(roundi(VillageView.SAFE_X.x + width * 0.5), roundi(VillageView.SAFE_X.y - width * 0.5) + 1, 10):
			var p := Vector2(x, y)
			var normalized := ((p - center) / radii).length_squared()
			if not _spot_ok(p, width, obs, walls) or _conflicts(p, width, out, widths, i) > 0:
				continue
			var nearest := INF
			for k in range(i):
				nearest = minf(nearest, p.distance_to(out[k]))
			var cost := normalized * 100.0 - minf(nearest, 180.0) * 0.08
			if cost < best_cost:
				best_cost = cost
				best = p
	return best
func _hidden(p: Vector2, check_torso: bool = false) -> bool:
	if view == null:
		return false
	if check_torso:
		var body_area := Rect2(p + Vector2(-16, -82), Vector2(32, 70))
		for lamp: Vector2 in view.def.lamps:
			if p.y < lamp.y and body_area.intersects(Rect2(lamp - Vector2(9, 82), Vector2(35, 83))):
				return true
	for z: Rect2 in view.hidden_zones():
		var torso := Rect2(p + Vector2(-16, -VillagerFigure.FIG_TOP * 0.94), Vector2(32, VillagerFigure.FIG_TOP * 0.78))
		if z.has_point(p) or (check_torso and p.y < z.end.y - 3.0 and torso.intersects(z)):
			return true
	return false
func _spot_ok(p: Vector2, w: float, obs: Array[Rect2], walls: Array[Rect2]) -> bool:
	return _free(fig_rect(p, w), obs) and not _hidden(p, true) and not _point_in_walls(p, walls)
## Дневная расстановка в два захода: сначала строго на площади; если все не поместились
## в два ряда (11–12 человек с длинными именами), ряды расширяются до краёв кадра.
func layout_day(widths: Array[float], heights: Array[float] = []) -> Array[Vector2]:
	_layout_heights = heights
	var walls := _walk_walls()
	if not view.def.gathering_spots.is_empty():
		var gathering := _gathering_layout(widths, walls)
		if gathering.size() == widths.size():
			return gathering
	if view.def.presentation_id == "monastery_infirmary_yard" and widths.size() <= 9:
		var infirmary_yard := _layout_infirmary_yard(widths, walls)
		if not infirmary_yard.is_empty():
			return infirmary_yard
	var strict := _layout_day(widths, false, walls)
	var back_y := view.def.square_center.y + ROW_BACK
	for p: Vector2 in strict:
		if p.y < back_y - 0.5:        # кто-то попал в запасной третий ряд — пробуем ряды пошире
			return _layout_day(widths, true, walls)
	return strict


func _gathering_layout(widths: Array[float], walls: Array[Rect2]) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var reserved := obstacles(false)
	for job in view.def.jobs:
		reserved.append(Rect2(JobLayer.station_anchor(job) - Vector2(22, 38), Vector2(44, 44)))
	var slots := view.def.gathering_spots
	for i in widths.size():
		var ideal := slots[i % slots.size()]
		var best := Vector2.INF
		# Сдвигаем только занятую позицию, сохраняя остальные группы.
		for radius in range(0, 241, 12):
			for step in (1 if radius == 0 else 16):
				var p := ideal + Vector2.RIGHT.rotated(TAU * step / 16.0) * radius
				if p.x < 72 or p.x > 648 or p.y < view.def.square_center.y - 180 or p.y > view.def.camera_band.end.y - 40:
					continue
				var shape := _body_box(p, i == 0, _h(i)).grow(6.0)
				if not _free(shape, reserved) or _hidden(p, true) or _point_in_walls(p, walls):
					continue
				if _conflicts(p, widths[i], result, widths, i) > 0:
					continue
				best = p
				break
			if best.is_finite():
				break
		if not best.is_finite():
			return []
		result.append(best)
		reserved.append(_body_box(best, i == 0, _h(i)).grow(10.0))
	return result


func _layout_infirmary_yard(widths: Array[float], walls: Array[Rect2]) -> Array[Vector2]:
	# Свободные места вокруг трёх дорожек, а не два ряда перед камерой.
	var authored := [Vector2(195, 340), Vector2(285, 320), Vector2(480, 335),
		Vector2(150, 395), Vector2(260, 380), Vector2(455, 392), Vector2(565, 385),
		Vector2(240, 465), Vector2(470, 455)]
	if widths.size() > authored.size():
		return []
	var obstacles_now := obstacles(false)
	var out: Array[Vector2] = []
	for i in range(widths.size()):
		var candidate: Vector2 = authored[i]
		if not _spot_ok(candidate, widths[i], obstacles_now, walls):
			return []
		if _conflicts(candidate, widths[i], out, widths, i) > 0:
			return []
		out.append(candidate)
	return out
func _layout_day(widths: Array[float], wide: bool, walls: Array[Rect2]) -> Array[Vector2]:
	var c := view.def.square_center
	var r := view.def.square_radii
	var a_y := c.y + ROW_FRONT
	var b_y := c.y + ROW_BACK
	# Передний ряд расположен перед нижними домами, иначе крыши закрывают плечи.
	var a_half := maxf(190.0, r.x * sqrt(maxf(0.0, 1.0 - pow(ROW_FRONT / r.y, 2.0))) - 6.0)
	var b_half := r.x * sqrt(1.0 - pow(ROW_BACK / r.y, 2.0)) - 6.0
	if wide:
		a_half = minf(c.x - VillageView.SAFE_X.x, VillageView.SAFE_X.y - c.x)   # передний ряд — на всю безопасную ширину
		b_half = c.x - VillageView.SAFE_X.x                                       # задний ряд — тоже
	var b_max := VillageView.SAFE_X.y
	var c_used: Array[Rect2] = []
	var out: Array[Vector2] = []
	out.resize(widths.size())
	if widths.is_empty():
		return out
	var w0 := maxf(widths[0], MIN_W) + GAP
	out[0] = walk_clamp(Vector2(c.x, a_y))
	var a_left := c.x - w0 * 0.5
	var a_right := c.x + w0 * 0.5
	var b_left := c.x - WELL_GAP
	var b_right := c.x + WELL_GAP
	var c_left := c.x - WELL_GAP
	var c_right := c.x + WELL_GAP
	var obs := obstacles(false)
	var a_open := [true, true]
	var b_open := [true, true]
	var side := 1
	for i in range(1, widths.size()):
		var w := maxf(widths[i], MIN_W) + GAP
		var placed := false
		for attempt in range(2):
			var sd := side if attempt == 0 else -side
			if sd > 0 and a_open[1] and a_right + w <= c.x + a_half:
				if _spot_ok(Vector2(a_right + w * 0.5, a_y), w - GAP, obs, walls) and _conflicts(Vector2(a_right + w * 0.5, a_y), w - GAP, out, widths, i) == 0:
					out[i] = Vector2(a_right + w * 0.5, a_y)
					a_right += w
					placed = true
				else:
					a_open[1] = false
			elif sd < 0 and a_open[0] and a_left - w >= c.x - a_half:
				if _spot_ok(Vector2(a_left - w * 0.5, a_y), w - GAP, obs, walls) and _conflicts(Vector2(a_left - w * 0.5, a_y), w - GAP, out, widths, i) == 0:
					out[i] = Vector2(a_left - w * 0.5, a_y)
					a_left -= w
					placed = true
				else:
					a_open[0] = false
			if placed:
				break
		if not placed:
			for attempt in range(2):
				var sd := side if attempt == 0 else -side
				if sd > 0 and b_open[1] and b_right + w <= minf(c.x + b_half, b_max):
					if _spot_ok(Vector2(b_right + w * 0.5, b_y), w - GAP, obs, walls) and _conflicts(Vector2(b_right + w * 0.5, b_y), w - GAP, out, widths, i) == 0:
						out[i] = Vector2(b_right + w * 0.5, b_y)
						b_right += w
						placed = true
					else:
						b_open[1] = false
				elif sd < 0 and b_open[0] and b_left - w >= c.x - b_half:
					if _spot_ok(Vector2(b_left - w * 0.5, b_y), w - GAP, obs, walls) and _conflicts(Vector2(b_left - w * 0.5, b_y), w - GAP, out, widths, i) == 0:
						out[i] = Vector2(b_left - w * 0.5, b_y)
						b_left -= w
						placed = true
					else:
						b_open[0] = false
				if placed:
					break
		if not placed:
			# запасной третий ряд позади: свободное место от центра в обе стороны, только в кадре.
			# Нет места на линии ряда — пробуем чуть ближе к колодцу (за ним, под табличкой дома)
			var y3 := b_y - QUEUE_ROW
			var best := Vector2.INF
			for dy: float in [0.0, 15.0, 30.0, 45.0]:
				for off in range(0, 320, 10):
					var xs3: Array[float] = []
					if off == 0 and dy > 0.0:
						xs3.append(c.x)       # ближе к колодцу середина ряда тоже годится
					for sgn: float in ([1.0, -1.0] if side > 0 else [-1.0, 1.0]):
						xs3.append(c.x + sgn * (WELL_GAP + w * 0.5 + off))
					for cx: float in xs3:
						if cx - w * 0.5 < VillageView.SAFE_X.x or cx + w * 0.5 > VillageView.SAFE_X.y:
							continue
						if _spot_ok(Vector2(cx, y3 + dy), w - GAP, obs + c_used, walls) \
								and _conflicts(Vector2(cx, y3 + dy), w - GAP, out, widths, i) == 0:
							best = Vector2(cx, y3 + dy)
							break
					if best != Vector2.INF:
						break
				if best != Vector2.INF:
					break
			if best == Vector2.INF:
				best = _any_spot(out, widths, i, w - GAP, obs + c_used, walls)
			if best == Vector2.INF:
				# мест без наложения нет: встаём туда, где просторнее всего, но не за дом и не в стену
				best = _collision_free_spot(out, widths, i, w - GAP, obs + c_used, walls)
			if best == Vector2.INF:
				best = _roomiest_spot(out, widths, i, obs, walls)
			if best == Vector2.INF:
				best = _visible_fallback_spot(c, w - GAP, walls, obs + c_used)
			out[i] = best
			c_used.append(fig_rect(best, w - GAP))
		side = -side
	return out
## Последний предохранитель: если дома заняли привычные ряды, ищем точку внутри видимого поля.
## Житель не должен пропасть в фасаде из-за неудачной раскладки.
func _visible_fallback_spot(center: Vector2, width: float, walls: Array[Rect2], obs: Array[Rect2]) -> Vector2:
	var top := view.def.camera_band.position.y + VillagerFigure.FIG_TOP * VillagerFigure.LOOK_HEIGHT_MAX + 8.0
	var bottom := view.def.camera_band.end.y - 30.0
	var best := Vector2.INF
	var best_cost := INF
	for y in range(roundi(top), roundi(bottom), 8):
		for x in range(roundi(VillageView.SAFE_X.x + width * 0.5), roundi(VillageView.SAFE_X.y - width * 0.5), 8):
			var p := Vector2(x, y)
			if _hidden(p, true) or _point_in_walls(p, walls):
				continue
			var rect := fig_rect(p, width)
			var cost := p.distance_to(center)
			for obstacle: Rect2 in obs:
				if rect.intersects(obstacle):
					cost += rect.intersection(obstacle).get_area() * 0.02
			if cost < best_cost:
				best_cost = cost
				best = p
	return best
## Очередь у двери: ряды по 3+ человек, от двери к площади. Ряд целиком сдвигается
## внутрь экрана. У домов перед площадью очередь стоит сбоку — иначе ушла бы за нижний край.
## avoid — точки, где уже кто-то стоит (например, вы): там очередь не встаёт.
func door_spots(house: int, n: int, avoid: Array[Rect2] = []) -> Array[Vector2]:
	var best: Array[Vector2] = []
	# самый широкий ряд: крайние фигуры вместе со своей шириной должны остаться в кадре
	var max_row := int((VillageView.SAFE_X.y - VillageView.SAFE_X.x - QUEUE_COL) / QUEUE_COL) + 1
	for per_row in range(mini(maxi(3, ceili(n / 2.0)), max_row), max_row + 1):
		var got := _door_rows(house, n, per_row, avoid)
		if got.size() >= n:
			return got
		if got.size() > best.size():
			best = got
	if best.size() < n:
		_fill_queue(house, n, best, avoid)
	return best
func _fill_queue(house: int, count: int, spots: Array[Vector2], avoid: Array[Rect2]) -> void:
	var threshold := navigation().entry(house)
	if not threshold.is_finite():
		return
	var occupied := avoid.duplicate()
	for p: Vector2 in spots:
		occupied.append(slot_rect(p, QUEUE_COL - 2.0))
	var walls := _walk_walls(house)
	var candidates: Array[Vector2] = []
	for y in range(194, 511, 12):
		for x in range(roundi(VillageView.SAFE_X.x), roundi(VillageView.SAFE_X.y) + 1, 12):
			candidates.append(Vector2(x, y))
	candidates.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		return a.distance_squared_to(threshold) < b.distance_squared_to(threshold))
	for p: Vector2 in candidates:
		var rect := slot_rect(p, QUEUE_COL - 2.0)
		if _free(rect, occupied) and not _hidden(p) and not _point_in_walls(p, walls):
			spots.append(p)
			occupied.append(rect)
			if spots.size() >= count:
				return
func _door_rows(house: int, n: int, per_row: int, avoid: Array[Rect2]) -> Array[Vector2]:
	var h: HouseDef = view.def.shelters[house]
	var c := view.def.square_center
	var walls := _walk_walls(house)
	var front := h.pos.y > c.y
	var out: Array[Vector2] = []
	var row := 0
	var band := view.def.camera_band
	while out.size() < n and row < 8:
		var xs: Array[float] = []
		for col in range(per_row):
			xs.append(h.pos.x + (col - (per_row - 1) * 0.5) * QUEUE_COL)
		# все очереди стоят на общей сетке уровней: люди из соседних очередей — ровно в линию
		# и не задевают друг друга именами и головами
		var k0 := ceili((h.pos.y + 20.0 - c.y - 66.0) / QUEUE_ROW)
		var base_y := c.y + 66.0 + (k0 + row) * QUEUE_ROW
		if front:
			var shift := signf(c.x - h.pos.x) * (h.size.x * 0.5 + QUEUE_COL * (per_row * 0.5 + 0.2))
			for k in range(xs.size()):
				xs[k] += shift
			var k1 := floori((h.pos.y - 4.0 - c.y - 66.0) / QUEUE_ROW)
			base_y = c.y + 66.0 + (k1 - row) * QUEUE_ROW
		var lo: float = xs.min()
		var hi: float = xs.max()
		var delta := 0.0
		if lo < VillageView.SAFE_X.x:
			delta = VillageView.SAFE_X.x - lo
		elif hi > VillageView.SAFE_X.y:
			delta = VillageView.SAFE_X.y - hi
		for x: float in xs:
			if out.size() >= n:
				break
			var p := Vector2(x + delta, base_y)
			var r := slot_rect(p, QUEUE_COL - 2.0)
			var inside := r.position.y >= band.position.y and r.end.y <= band.end.y - 2.0
			if inside and _free(r, avoid) and not _hidden(p) and not _point_in_walls(p, walls):
				out.append(p)
		row += 1
	return out
## Места очереди по порядку: первое — ближе всех к двери (там стоит хозяин), дальше — дальше.
func queue_spots(house: int, n: int, avoid: Array[Rect2] = []) -> Array[Vector2]:
	var door := navigation().entry(house)
	if n <= 0 or not door.is_finite():
		return []
	var reserved: Array[Rect2] = avoid.duplicate()
	var threshold := slot_rect(door, QUEUE_COL - 2.0)
	var first := _free(threshold, reserved)
	if first:
		reserved.append(threshold)
	var spots := door_spots(house, n - int(first), reserved)
	spots.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.distance_squared_to(door) < b.distance_squared_to(door))
	if first:
		spots.push_front(door)
	return spots
func door_spot(house: int, k: int) -> Vector2:
	var spots := door_spots(house, k + 1, _avoid())
	return spots[k] if k < spots.size() else navigation().entry(house)
func _avoid() -> Array[Rect2]:
	return obstacles(true)
## Кто под пальцем: ближайший к точке касания житель, в чью зону касания она попала. -1 — никто.
func figure_at(global_pos: Vector2) -> int:
	var best := -1
	var best_d := INF
	var priority := -1
	for vid: int in figures:
		var f: VillagerFigure = figures[vid]
		if not f.visible or f.shelter_position == VillagerFigure.ShelterPosition.INSIDE \
			or f.state == VillagerFigure.State.DEAD or f.state == VillagerFigure.State.GONE:
			continue
		if f.hit_label(global_pos):
			return vid
		var r := f.hit_rect_global()
		var badge := f.hit_badge(global_pos)
		if badge or r.has_point(global_pos):
			var rank := 2 if badge else (1 if f.body_rect_global().has_point(global_pos) else 0)
			var d := r.get_center().distance_squared_to(global_pos)
			if rank > priority or (rank == priority and d < best_d):
				priority = rank
				best_d = d
				best = vid
	return best# =============================================================# Ходьба и дела# =============================================================
var at_job: Dictionary[int, int] = {}      ## кто сейчас у какого дела
var day_jobs: Array[JobDef] = []           ## дела сегодняшнего дня — Nav ставит в начале дня
var _terrain: VillageNavigation
var _terrain_map: VillageDef
var _terrain_bank := ""
func navigation() -> VillageNavigation:
	if _terrain == null or _terrain_map != view.def or _terrain_bank != view.water_mask_path:
		_terrain_map = view.def
		_terrain_bank = view.water_mask_path
		_terrain = VillageNavigation.new()
		_terrain.setup(view)
	return _terrain
func play_footfall(figure: VillagerFigure) -> void:
	if Game.m == null or Game.m.phase not in [Match.Phase.DAY, Match.Phase.NIGHT] or not figure.at_field_edge_or_inside():
		return
	var player: VillagerFigure = figures.get(0)
	if not is_instance_valid(player):
		return
	var distance := player.position.distance_to(figure.position)
	if not figure.is_player and distance > 105.0:
		return
	var at := figure.position
	var surface: StringName = &"step_dirt"
	var rainy := int(view.weather_state.get("precip", Weather.Precip.NONE)) == Weather.Precip.RAIN
	if rainy or view.water_at(at + Vector2(-12, 0)) or view.water_at(at + Vector2(12, 0)):
		surface = &"step_wet"
	elif view.snow_cover > 0.25:
		surface = &"step_snow"
	for i in view.open_count:
		if navigation().entry(i).distance_squared_to(at) < 24.0 * 24.0:
			surface = &"step_wood"
			break
	Sfx.footfall(surface, figure.is_player, distance)
func walk_clamp(p: Vector2) -> Vector2:
	var result := navigation().nearest_ground(p)
	return result if result.is_finite() else navigation().nearest_ground(view.def.square_center)
func _point_in_walls(p: Vector2, walls: Array[Rect2]) -> bool:
	if not navigation().is_walkable(p):
		return true
	for wall: Rect2 in walls:
		if wall.has_point(p):
			return true
	return false
func walk_route(from: Vector2, destination: Vector2, door_house: int = -1) -> PackedVector2Array:
	var terrain := navigation()
	var target := destination
	if not terrain.is_walkable(target):
		target = terrain.entry(door_house) if door_house >= 0 else terrain.nearest_ground(target)
	if not target.is_finite():
		return PackedVector2Array()
	return terrain.path(from, target)
## У опустевшего дома никого не ставим в очередь. Само основание здания остаётся
## в физической геометрии независимо от состояния, а обычный проход перед ним открыт.
func _walk_walls(door_house: int = -1) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for i in range(view.def.shelters.size()):
		if i != door_house and view.dead_house(i):
			out.append(view.dead_zone(i))
	return out
func _segment_clear(a: Vector2, b: Vector2, _walls: Array[Rect2]) -> bool:
	return navigation().segment_clear(a, b)
## Место у дела: первый работник встаёт на само место, следующие — по бокам.
func job_spot(ji: int, vid: int) -> Vector2:
	var job: JobDef = day_jobs[ji] if ji < day_jobs.size() else view.def.jobs[ji]
	var k := 0
	for other: int in at_job:
		if other != vid and at_job[other] == ji:
			k += 1
	if job.kind == JobDef.Kind.FISH:
		var water := view.jobs_layer.fishing_water_point(job)
		if water.is_finite():
			var bank := _fishing_stand(job.pos, water, ji, vid)
			if bank.is_finite():
				return bank
	if job.kind == JobDef.Kind.WATER:
		return _visible_work_spot(JobLayer.station_anchor(job), k, [
			Vector2(34, 10), Vector2(-34, 10), Vector2(49, 18), Vector2(-49, 18)])
	if job.kind == JobDef.Kind.WOOD:
		return _visible_work_spot(job.pos, k, [
			Vector2(-38, 13), Vector2(38, 13), Vector2(-52, 33), Vector2(52, 33)])
	if job.kind == JobDef.Kind.LAMP:
		return _visible_work_spot(JobLayer.station_anchor(job), k, [
			Vector2(33, 6), Vector2(-36, 7), Vector2(49, 18), Vector2(-47, 19)])
	var offsets := [0.0, -50.0, 50.0, -100.0]
	return walk_clamp(job.pos + Vector2(offsets[k % offsets.size()], 0.0))


func _visible_work_spot(site: Vector2, order: int, offsets: Array[Vector2]) -> Vector2:
	# Для работы руками важна видимость корпуса над крышей, а не только
	# свободная клетка под подошвами. Пробуем обе стороны одного места.
	var candidates: Array[Vector2] = []
	for offset: Vector2 in offsets:
		var point := walk_clamp(site + offset)
		if absf(point.x - site.x) >= 24.0 and not _hidden(point, true):
			if not candidates.any(func(other: Vector2) -> bool: return other.distance_to(point) < 24.0):
				candidates.append(point)
	if order < candidates.size():
		return candidates[order]
	return walk_clamp(site + offsets[order % offsets.size()])


func _fishing_stand(site: Vector2, shore: Vector2, ji: int, vid: int) -> Vector2:
	var best := Vector2.INF
	var score := INF
	var terrain := navigation()
	for dx in range(-48, 49, 12):
		for dy in range(-48, 49, 12):
			var point := site + Vector2(dx, dy)
			var gap := point.distance_to(shore)
			if gap < 18.0 or gap > 70.0:
				continue
			var cost := point.distance_to(site) + absf(gap - 30.0) * 0.75
			if cost >= score or not terrain.is_walkable(point) or _hidden(point, true):
				continue
			for other: int in at_job:
				if other != vid and at_job[other] == ji and figures.has(other) and figures[other].position.distance_to(point) < 38:
					cost += 80.0
			if cost < score:
				best = point
				score = cost
	return best
## Бот идёт к делу и, дойдя, работает.
func send_to_job(vid: int, ji: int) -> void:
	if not figures.has(vid):
		Game.bot_job_arrived(vid, ji, false)
		return
	var f: VillagerFigure = figures[vid]
	if not is_instance_valid(f):
		Game.bot_job_arrived(vid, ji, false)
		return
	var spot := job_spot(ji, vid)
	at_job[vid] = ji
	f.set_working(false)
	var site: JobDef = day_jobs[ji] if ji >= 0 and ji < day_jobs.size() else null
	var t := VillagerFigure.tool_for(site.kind) if site != null else ""
	if not f.walk_to(spot, func() -> void:
		if at_job.get(vid, -1) == ji and f.position.distance_to(spot) < 2.0:
			if ji >= 0 and ji < day_jobs.size():
				f.look_at_x(day_jobs[ji].pos.x, 0.25)
			if Game.bot_job_arrived(vid, ji, true):
				f.set_working(true, t, site, Director.WORK_SEC)
			else:
				leave_job(vid)):
		at_job.erase(vid)
		Game.bot_job_arrived(vid, ji, false)
## Дело закончено: бот возвращается на своё место у колодца.
func leave_job(vid: int, counted: bool = false) -> void:
	var ji: int = at_job.get(vid, -1)
	at_job.erase(vid)
	if not figures.has(vid):
		return
	var f: VillagerFigure = figures[vid]
	f.set_working(false)
	if vid != 0 and ring.has(vid):
		if counted and ji >= 0 and ji < day_jobs.size():
			if deliver_supplies(vid, day_jobs[ji].kind):
				return
		f.walk_to(ring[vid])


func deliver_supplies(vid: int, kind: JobDef.Kind) -> bool:
	var m := Game.m
	if not day_life or Juice.instant or m == null or m.phase != Match.Phase.DAY or m.village != view.def:
		return false
	var f := figures.get(vid) as VillagerFigure
	if not is_instance_valid(f) or kind not in [JobDef.Kind.WATER, JobDef.Kind.WOOD, JobDef.Kind.FISH]:
		return false
	var available := float(m.config.day_seconds) - Game.day_t
	for task: Director.JobTask in Game.tasks:
		if task.vid == vid and not task.started:
			available = minf(available, task.start - Game.day_t)
	if available < 5.0:
		return false
	var best := minf(300.0, VillagerFigure.WALK_SPEED * (available - 2.0 - 2.0 * VillagerFigure.PARCEL_HANDLING_TIME))
	var destination := Vector2.INF
	var house := -1
	for i in range(view.open_count):
		if view.dead_house(i):
			continue
		var point := navigation().entry(i)
		if not point.is_finite() or not _visit_clear(point, f):
			continue
		var distance := f.position.distance_to(point)
		if distance >= best:
			continue
		var route := walk_route(f.position, point)
		if route.is_empty() or point.distance_to(route[-1]) > 2.0:
			continue
		var length := f._path_length(route)
		if length < best:
			best = length
			destination = point
			house = i
	if house < 0:
		return false
	var dropped := func() -> void:
		_visit_targets.erase(vid)
		if not day_life or Game.m != m or m.phase != Match.Phase.DAY:
			return
		view.place_delivery(house, kind, f.position, f._face, f._figure_height() * 0.97)
		if vid != 0 and not at_job.has(vid) and ring.has(vid):
			f.walk_to(ring[vid])
	if not f.carry_to(kind, destination, dropped):
		return false
	_visit_targets[vid] = destination
	return true
func stop_all_work() -> void:
	at_job.clear()
	for f: VillagerFigure in figures.values():
		f.set_working(false)
## Все, кто рядом, поворачиваются к точке x: к говорящему, к обвинённому, к изгнанному.
func turn_to(x: float, except: Array[int] = [], radius: float = 320.0, seconds: float = 2.5) -> void:
	for vid: int in figures:
		var f: VillagerFigure = figures[vid]
		if except.has(vid) or f.state == VillagerFigure.State.DEAD or f.state == VillagerFigure.State.GONE:
			continue
		if absf(f.position.x - x) <= radius:
			f.look_at_x(x, seconds)
## Ночью жители синеют вместе с посёлком. Красится каждая фигура: дома и колодец в этом же слое
## окрашивает сам посёлок, общий цвет слоя затемнил бы их дважды.
var night_tint := Color(1, 1, 1)
## Иней и влага на всех фигурах. Нули снимают шейдер совсем.
func set_weather_fx(frost: float, wet: float) -> void:
	fx_frost = frost
	fx_wet = wet
	for f: VillagerFigure in figures.values():
		f.set_weather_fx(frost, wet)
	for hn: Npc in npcs.values():
		hn.set_weather_fx(frost, wet)
func set_color_grade(grade: Color) -> void:
	place_grade = grade
	set_night(view.night if view != null else 0.0)
func set_night(n: float) -> void:
	night_tint = Color.WHITE.lerp(place_grade, 0.14).lerp(Color(0.76, 0.79, 0.91), n)
	var cast := view.shadow_alpha(n) if view != null else 0.0
	for f: VillagerFigure in figures.values():
		f.set_night(n)
		f.set_cast_shadow(cast)
		f.modulate = night_tint
	for hn: Npc in npcs.values():
		hn.modulate = night_tint
func _figure_tint() -> Color:
	return Color.WHITE.lerp(place_grade, 0.14).lerp(Color(0.76, 0.79, 0.91), view.night if view != null else 0.0)
func set_player_highlight(on: bool) -> void:
	if figures.has(0):
		figures[0].set_highlight(on)
func update_marks(d: Director, m: Match) -> void:
	if d == null or m == null:
		return
	for v: Villager in m.villagers:
		if not figures.has(v.id):
			continue
		var has_pact := not v.is_player and d.brains.has(v.id) and d.brains[v.id].pact_id == m.player().id
		figures[v.id].set_marks(d.eye_level(v.id) if v.alive else 0, d.badges(v.id) if v.alive else PackedStringArray(), has_pact and v.alive)
## Ночь: все бегут к домам, о которых говорили. player_house — куда идёшь ты
## (днём объявил или ночью выбрал тапом); ты первым в очереди к той двери.
func arrange_night(m: Match, player_house: int) -> void:
	var groups: Dictionary[int, Array] = {}
	var me := m.player()
	var me_goes := me.alive and player_house >= 0 and player_house < view.open_count
	if me_goes:
		groups[player_house] = [me.id]
	for v: Villager in m.alive_bots():
		if v.announced_house >= 0 and v.announced_house < view.open_count and figures.has(v.id):
			if not groups.has(v.announced_house):
				groups[v.announced_house] = []
			groups[v.announced_house].append(v.id)
	_place_groups(m, groups, func(_vid: int) -> Vector2: return Vector2(0.9, 0.0))
	_layout_name_plaques()
## Бег по колоколу: у каждой двери встают в порядке прибытия, первый — у самой двери.
## react и arrive — секунды от колокола: когда житель сорвался с места и когда он у двери.
## now — сколько уже прошло. Кто ещё не услышал колокол, стоит до своей секунды.
## Вызывается заново, когда игрок выбирает или меняет дом: очередь пересобирается на бегу.
func arrange_run(m: Match, choices: Dictionary[int, int], react: Dictionary[int, float], arrive: Dictionary[int, float], player_house: int, now: float) -> void:
	var groups: Dictionary[int, Array] = {}
	var me := m.player()
	var me_goes := me.alive and player_house >= 0 and player_house < view.open_count
	if not me_goes and figures.has(me.id):
		figures[me.id].stop_route()
	var who: Dictionary[int, int] = choices.duplicate()
	if me_goes:
		who[me.id] = player_house
	for vid: int in who:
		var h: int = who[vid]
		var v := m.get_villager(vid)
		if v == null or not v.alive or not figures.has(vid) or h < 0 or h >= view.open_count:
			continue
		if not groups.has(h):
			groups[h] = []
		groups[h].append(vid)
	for h: int in groups:
		(groups[h] as Array).sort_custom(func(a: int, b: int) -> bool: return arrive.get(a, 1.0e5) < arrive.get(b, 1.0e5))
	_place_groups(m, groups, func(vid: int) -> Vector2:
		var start := maxf(now, react.get(vid, now))
		return Vector2(maxf(0.25, arrive.get(vid, now + 1.0) - start), start - now))
	_layout_name_plaques()


func send_wanderers(m: Match) -> void:
	if m.wander_plan.is_empty():
		return
	var fish := m.job_index(&"fish")
	for vid: int in m.wander_plan:
		var actor: VillagerFigure = figures.get(vid)
		if actor == null:
			continue
		var shore := job_spot(fish, vid) if fish >= 0 else Campaign.boat_bank(m.chapter_id)
		if shore.is_finite():
			actor.walk_to(shore)


## Расставить группы у дверей. timing(vid) → (секунды бега, секунды ожидания перед стартом).
func _place_groups(m: Match, groups: Dictionary[int, Array], timing: Callable) -> void:
	var avoid := obstacles(false)
	var assigned: Dictionary[int, bool] = {}
	for h: int in groups:
		for vid: int in groups[h]:
			assigned[vid] = true
	for v: Villager in m.villagers:
		if not v.alive or assigned.has(v.id) or not figures.has(v.id):
			continue
		var f: VillagerFigure = figures[v.id]
		var p := f.position
		var occupied := f.body_rect_local().merge(f.label_rect_local())
		occupied.position += p
		avoid.append(occupied.grow(4.0))
	var leftovers: Array = []
	for h: int in groups:
		var ids: Array = groups[h]
		var spots := queue_spots(h, ids.size(), avoid)
		for k in range(ids.size()):
			if k < spots.size():
				_run_to_spot(int(ids[k]), spots[k], timing, h)
				avoid.append(slot_rect(spots[k], QUEUE_COL - 2.0))   # очередь у соседней двери обойдёт этих
			else:
				leftovers.append(int(ids[k]))
	# не поместился у своей двери — встаёт в ближайшее свободное место у другого дома
	for vid: int in leftovers:
		var order: Array = range(view.open_count)
		order.sort_custom(func(x: int, y: int) -> bool: return (groups.get(x, []) as Array).size() < (groups.get(y, []) as Array).size())
		for h2: int in order:
			var one := door_spots(h2, 1, avoid)
			if not one.is_empty():
				_run_to_spot(vid, one[0], timing, h2)
				avoid.append(slot_rect(one[0], QUEUE_COL - 2.0))
				break
func _run_to_spot(vid: int, spot: Vector2, timing: Callable, door_house: int) -> void:
	var f: VillagerFigure = figures[vid]
	if f.position.distance_to(spot) <= 2.0 and f.state == VillagerFigure.State.IDLE:
		return
	var tm: Vector2 = timing.call(vid)
	f.run_to(spot, tm.x, tm.y, door_house, f.wait_at_shelter)
func stage_boarding(m: Match, animated: bool) -> void:
	for seat: Match.Seat in m.seats:
		var threshold := navigation().entry(seat.house)
		var entry_id := seat.house
		for resident in seat.inside():
			if resident == null or not resident.alive or not figures.has(resident.id):
				continue
			_indoors[resident.id] = entry_id
			var open_door := func() -> void: view.pulse_threshold(entry_id)
			var latch := view.threshold_handle(entry_id) if threshold.is_finite() else Vector2.INF
			var inside := view.threshold_inside(entry_id, threshold)
			figures[resident.id].enter_shelter(threshold, animated, open_door if animated else Callable(), latch, inside)
func sync(m: Match, phase: Match.Phase) -> void:
	stop_all_work()
	if day_life and phase != Match.Phase.DAY:
		for actor: VillagerFigure in figures.values():
			if actor.strolling or actor.parcel >= 0:
				actor.stop_route()
				actor.strolling = false
		_visit_targets.clear()
	# Дневной тап может оставить длинный маршрут. При смене фазы останавливаем
	# его до показа нового экрана; ночной бег затем запускается заново по run-плану.
	if phase != Match.Phase.DAY and m.player().alive and figures.has(m.player().id):
		(figures[m.player().id] as VillagerFigure).stop_route()
	for n: Npc in npcs.values():
		n.visible = phase in [Match.Phase.DAY, Match.Phase.VOTE, Match.Phase.MORNING, Match.Phase.PROLOGUE]   # ночью хозяин у себя
	if phase in [Match.Phase.DOOR, Match.Phase.MORNING]:
		stage_boarding(m, false)
	for v: Villager in m.villagers:
		var f: VillagerFigure = figures.get(v.id)
		if f == null:
			continue
		if not v.alive:
			if _indoors.has(v.id):
				var point := navigation().entry(_indoors[v.id])
				f.restore_alive(point if point.is_finite() else ring[v.id])
				_indoors.erase(v.id)
			if v.exiled:
				f.walk_off(-1.0 if f.position.x < view.def.square_center.x else 1.0)
			else:
				f.die()
			continue
		if _indoors.has(v.id):
			if phase == Match.Phase.DAY:
				var house: int = _indoors[v.id]
				_indoors.erase(v.id)
				view.pulse_threshold(house)
				var entry := navigation().entry(house)
				f.exit_shelter(entry, ring[v.id], view.threshold_inside(house, entry))
			else:
				continue
			f.fidgets_on = true
			f.fidgets_managed = true
			f.set_cold(false)
			continue
		if f.state in [VillagerFigure.State.DEAD, VillagerFigure.State.GONE] or not f.visible or (f.body != null and not f.body.visible):
			f.restore_alive(ring.get(v.id, f.position))
		f.fidgets_on = phase == Match.Phase.DAY
		f.fidgets_managed = f.fidgets_on
		if not f.fidgets_on:
			f.fidget = ""
		match phase:
			Match.Phase.NIGHT:
				pass
			Match.Phase.DOOR:
				pass
			_:
				# Боты возвращаются в свою дневную точку. Героя двигают только
				# его команда, выбранный ночной дом и выход из убежища.
				if not v.is_player and f.position.distance_to(ring[v.id]) > 4.0:
					f.run_to(ring[v.id])
	day_life = phase == Match.Phase.DAY
	apply_moods(m)
	if phase == Match.Phase.NIGHT:
		flinch_all()
	# живой игрок: бег начнётся по колоколу (Nav вызовет arrange_run). Без игрока — все к своим домам.
	if phase == Match.Phase.NIGHT and not m.player().alive:
		arrange_night(m, -1)
	# ночью у двери все ёжатся от холода, днём отпускает
	var cold := phase == Match.Phase.NIGHT or phase == Match.Phase.DOOR
	for v: Villager in m.villagers:
		if figures.has(v.id):
			figures[v.id].set_cold(cold and v.alive)
	if phase == Match.Phase.MORNING:
		for v: Villager in m.villagers:
			if v.alive and figures.has(v.id):
				figures[v.id].scare()
## Чувства на поле (TASK-009): горе сутулится и смотрит в сторону, страх дрожит, ярость смотрит на обидчика.
func apply_moods(m: Match) -> void:
	for v: Villager in m.villagers:
		var f: VillagerFigure = figures.get(v.id)
		if f == null or v.is_player:
			continue
		f.mood = m.feelings.main(v.id) if v.alive else ""
		match f.mood:
			"rage":
				var foe: VillagerFigure = figures.get(int(m.feelings.rage_at.get(v.id, -1)))
				if foe != null:
					f.look_at_x(foe.position.x, 6.0)
			"grief", "despair":
				var cx: float = view.def.square_center.x if view != null else 0.0
				f.look_at_x(f.position.x + (200.0 if f.position.x >= cx else -200.0), 6.0)   # отвернулся от людей
## Колокол: все живые вздрагивают и отшатываются от колодца.
func flinch_all() -> void:
	var cx: float = view.def.square_center.x if view != null else 0.0
	flinched = 0
	for f: VillagerFigure in figures.values():
		if f.state == VillagerFigure.State.DEAD or f.state == VillagerFigure.State.GONE:
			continue
		f.set_emotion("shocked", 0.8)
		flinched += 1
		f.lean_for(-0.1 if f.position.x < cx else 0.1, 0.6)
func _process(delta: float) -> void:
	life_step(delta)
	_label_layout_clock -= delta
	if _label_layout_clock <= 0.0:
		_label_layout_clock = 0.10
		_layout_name_plaques()
## Подписи выбирают свободное место рядом со своим жителем. При упоре в край или соседа
## смещается только плашка, а тонкий шнурок остаётся привязан к фигуре.
func _layout_name_plaques() -> void:
	if view == null or view._field.size.x <= 0.0 or view._field.size.y <= 0.0:
		return
	var field := view.field_rect_global().grow(-5.0)
	var focus: VillagerFigure = figures.get(view.focused_resident)
	if focus == null:
		for candidate: VillagerFigure in figures.values():
			if candidate.is_player:
				focus = candidate
				break
	if focus == null and not figures.is_empty():
		focus = figures.values()[0]
	view.focus_around_actor(focus)
	var ordered: Array[VillagerFigure] = []
	var actor_boxes: Dictionary[VillagerFigure, Rect2] = {}
	var blockers := view.hidden_zones()
	for f: VillagerFigure in figures.values():
		if not is_instance_valid(f) or not f.visible or f.state == VillagerFigure.State.GONE:
			continue
		# Подпись может сместиться к краю экрана, поэтому любое видимое тело
		# учитывается как препятствие, даже если точка персонажа ушла за край поля.
		actor_boxes[f] = f.body_rect_global()
		var body_on_field := field.intersects(actor_boxes[f])
		var hidden := body_on_field and _actor_behind_prop(f, blockers)
		if hidden and view.actor_cover_revealed(f):
			hidden = false
		if hidden != f.occluded:
			f.occluded = hidden
			f.tag.queue_redraw()
		var show_name := body_on_field and (f.state != VillagerFigure.State.DEAD or view.show_all_markers or f.is_player)
		if f.map_show_name != show_name:
			f.map_show_name = show_name
			f.tag.queue_redraw()
		if show_name:
			ordered.append(f)
	ordered.sort_custom(func(a: VillagerFigure, b: VillagerFigure) -> bool:
		if a.is_player != b.is_player:
			return a.is_player
		if a == focus and b != focus:
			return true
		if b == focus and a != focus:
			return false
		# Подписи у края и длинные имена имеют меньше свободных позиций. Сначала
		# размещаем их, чтобы центральные имена не занимали единственные доступные места.
		var ar := actor_boxes[a]
		var br := actor_boxes[b]
		var a_edge := minf(minf(ar.position.x - field.position.x, field.end.x - ar.end.x), minf(ar.position.y - field.position.y, field.end.y - ar.end.y))
		var b_edge := minf(minf(br.position.x - field.position.x, field.end.x - br.end.x), minf(br.position.y - field.position.y, field.end.y - br.end.y))
		if absf(a_edge - b_edge) > 1.0:
			return a_edge < b_edge
		var a_width := a.label_rect_global().size.x
		var b_width := b.label_rect_global().size.x
		if absf(a_width - b_width) > 1.0:
			return a_width > b_width
		return a.position.distance_squared_to(view.def.square_center) < b.position.distance_squared_to(view.def.square_center))
	var occupied: Array[Rect2] = []
	# Подсказка обучения располагается поверх поля и перекрывает нижний ряд
	# жителей. Таблички имён должны учитывать её так же, как окна диалогов.
	var current_screen: Variant = Nav.host.current if Nav.host != null else null
	if current_screen is DayScreen:
		var day_screen := current_screen as DayScreen
		if is_instance_valid(day_screen.hint) and day_screen.hint.is_visible_in_tree():
			var hint_rect := day_screen.hint.get_global_rect()
			if field.intersects(hint_rect):
				occupied.append(hint_rect.grow(6.0))
	for i in range(view.open_count):
		var plaque := view.shelter_label_rect_global(i)
		if view.show_shelter_marker(i) and field.intersects(plaque):
			occupied.append(plaque.grow(2.0))
	# Таблички домов и знаки дел занимают отдельные прямоугольники выше. Крыши
	# остаются допустимым местом для таблички жителя: запрет на всю картинку дома
	# выталкивал имена стоящих у двери людей к краю экрана.
	if view.jobs_layer != null and view.jobs_layer.visible and view.jobs_layer.m != null:
		for i in range(view.jobs_layer.m.jobs.size()):
			var sign := view.jobs_layer.sign_rect_global(i)
			if field.intersects(sign):
				occupied.append(sign.grow(4.0))
	if Nav.bubbles != null:
		for bubble: Bubbles.Bubble in Nav.bubbles.alive():
			if field.intersects(bubble.rect):
				occupied.append(bubble.rect.grow(4.0))
	var candidates: Array[Vector2] = [Vector2.ZERO]
	var xs: Array[float] = [0.0, -32.0, 32.0, -64.0, 64.0, -96.0, 96.0]
	var ys: Array[float] = [0.0, 20.0, 38.0, 54.0, -42.0, 64.0, -64.0]
	for y: float in ys:
		for x: float in xs:
			candidates.append(Vector2(x, y))
	for f: VillagerFigure in ordered:
		var old_shift := f.label_shift
		var best_shift := old_shift
		var best_cost := INF
		var best_in_bounds_shift := old_shift
		var best_in_bounds_cost := INF
		var has_in_bounds_position := false
		var options: Array[Vector2] = [old_shift]
		# Подбирать сдвиг по границам реальных препятствий. Шаги сетки в 48 px
		# пропускали узкие свободные промежутки между фигурой и краем экрана.
		var base_rect := f.label_rect_global()
		var half := base_rect.size * 0.5
		var tag_transform := f.tag.get_global_transform_with_canvas()
		var tag_inverse := tag_transform.affine_inverse()
		var own_body: Rect2 = actor_boxes.get(f, Rect2())
		var targets: Array[Vector2] = []
		var obstacles: Array[Rect2] = occupied.duplicate()
		for actor: VillagerFigure in actor_boxes:
			if actor != f:
				obstacles.append(actor_boxes[actor])
		for obstacle: Rect2 in obstacles:
			var gap := 5.0
			targets.append(Vector2(obstacle.position.x - half.x - gap, base_rect.get_center().y))
			targets.append(Vector2(obstacle.end.x + half.x + gap, base_rect.get_center().y))
			targets.append(Vector2(base_rect.get_center().x, obstacle.position.y - half.y - gap))
			targets.append(Vector2(base_rect.get_center().x, obstacle.end.y + half.y + gap))
			targets.append(Vector2(obstacle.position.x - half.x - gap, obstacle.position.y - half.y - gap))
			targets.append(Vector2(obstacle.end.x + half.x + gap, obstacle.end.y + half.y + gap))
			targets.append(Vector2(obstacle.position.x - half.x - gap, obstacle.end.y + half.y + gap))
			targets.append(Vector2(obstacle.end.x + half.x + gap, obstacle.position.y - half.y - gap))
		for target: Vector2 in targets:
			if not field.encloses(Rect2(target - half, base_rect.size)):
				continue
			var edge_candidate := old_shift + tag_inverse.basis_xform(target - base_rect.get_center())
			if tag_transform.basis_xform(edge_candidate).length() <= MAX_LABEL_OFFSET and not options.has(edge_candidate):
				options.append(edge_candidate)
		for candidate: Vector2 in candidates:
			if not options.has(candidate):
				options.append(candidate)
		for candidate: Vector2 in options:
			if tag_transform.basis_xform(candidate).length() > MAX_LABEL_OFFSET:
				continue
			var rect := Rect2(base_rect.position + tag_transform.basis_xform(candidate - old_shift), base_rect.size)
			# label_shift задан в координатах карты. Считаем цену в экранных
			# пикселях, иначе на увеличенной карте подписи расходятся дальше.
			var cost := tag_transform.basis_xform(candidate).length() * 0.02
			if not field.encloses(rect):
				cost += 10000000.0
			for other: Rect2 in occupied:
				if rect.intersects(other):
					cost += 1000000.0 + rect.intersection(other).get_area() * 100.0
			for other_figure: VillagerFigure in actor_boxes:
				if other_figure == f:
					continue
				var body_rect := actor_boxes[other_figure]
				if rect.intersects(body_rect):
					cost += 2000000.0 + rect.intersection(body_rect).get_area() * 100.0
			# Отдельные имена остаются под ногами; варианты, закрывающие владельца,
			# исключаем из поиска соседнего свободного места.
			if own_body.has_area() and rect.intersects(own_body):
				continue
			if field.encloses(rect) and cost < best_in_bounds_cost:
				best_in_bounds_cost = cost
				best_in_bounds_shift = candidate
				has_in_bounds_position = true
			if cost < best_cost:
				best_cost = cost
				best_shift = candidate
			if cost < 0.01:
				break
		if best_cost >= 1000000.0:
			# В плотной ночной очереди редкая табличка могла остаться поверх чужого тела:
			# локальные смещения пропускали свободные карманы между фигурами. Ищем их по экранной сетке.
			# Ищем кольцами от центра и прекращаем поиск после первого свободного кольца.
			# Полный перебор всей сетки на каждом обновлении съедал время кадра в толпе.
			var radius := MAX_LABEL_OFFSET
			var step := 8.0
			var cells := ceili(radius / step)
			for ring in range(cells + 1):
				var ring_found := false
				for gy in range(-ring, ring + 1):
					for gx in range(-ring, ring + 1):
						if ring > 0 and maxi(absi(gx), absi(gy)) != ring:
							continue
						var screen_delta := Vector2(gx, gy) * step
						if screen_delta.length_squared() > radius * radius:
							continue
						var grid_rect := Rect2(base_rect.get_center() + screen_delta - half, base_rect.size)
						if not field.encloses(grid_rect):
							continue
						var blocked := false
						for other: Rect2 in occupied:
							if grid_rect.intersects(other):
								blocked = true
								break
						if blocked:
							continue
						for other_figure: VillagerFigure in actor_boxes:
							if other_figure != f and grid_rect.intersects(actor_boxes[other_figure]):
								blocked = true
								break
						if blocked:
							continue
						var grid_candidate := old_shift + tag_inverse.basis_xform(screen_delta)
						if tag_transform.basis_xform(grid_candidate).length() > MAX_LABEL_OFFSET:
							continue
						var grid_cost := tag_transform.basis_xform(grid_candidate).length() * 0.02
						if grid_cost < best_cost:
							best_cost = grid_cost
							best_shift = grid_candidate
							ring_found = true
				if ring_found:
					break
		if best_cost >= 1000000.0 and has_in_bounds_position:
			# Если свободного кармана нет, оставляем имя в поле и рядом с человеком.
			# Допустимое небольшое наложение лучше, чем плашка, уехавшая к краю карты.
			best_shift = best_in_bounds_shift
		elif not has_in_bounds_position:
			# У края экрана обычных 32 px может не хватить, чтобы вместить всю
			# табличку. Прижимаем её к границе поля и сохраняем короткий указатель.
			var min_position := field.position
			var max_position := Vector2(maxf(field.position.x, field.end.x - base_rect.size.x),
				maxf(field.position.y, field.end.y - base_rect.size.y))
			var clamped_position := Vector2(
				clampf(base_rect.position.x, min_position.x, max_position.x),
				clampf(base_rect.position.y, min_position.y, max_position.y))
			var edge_candidate := old_shift + tag_inverse.basis_xform(clamped_position - base_rect.position)
			if tag_transform.basis_xform(edge_candidate).length() <= MAX_LABEL_EDGE_OFFSET:
				f.label_shift = edge_candidate
				if f.tag != null and f.label_shift != old_shift:
					f.tag.queue_redraw()
				occupied.append(f.label_rect_global().grow(2.0))
				continue
			# При невозможной геометрии, например поле уже таблички, скрываем
			# плашку до изменения масштаба, чтобы текст не резался экраном.
			f.map_show_name = false
			f.label_shift = old_shift
			if f.tag != null:
				f.tag.queue_redraw()
			continue
		f.label_shift = best_shift
		if f.tag != null and f.label_shift != old_shift:
			f.tag.queue_redraw()
		if f.map_show_name:
			occupied.append(f.label_rect_global().grow(2.0))
	_layout_npc_plaques(field, occupied, actor_boxes)
func _layout_npc_plaques(field: Rect2, occupied: Array[Rect2], actor_boxes: Dictionary[VillagerFigure, Rect2]) -> void:
	var visible_npcs: Array[Npc] = []
	for candidate: Npc in npcs.values():
		if not is_instance_valid(candidate) or not candidate.visible:
			continue
		if field.intersects(candidate.body_rect_global()):
			visible_npcs.append(candidate)
		else:
			candidate.label_visible = false
	for current: Npc in visible_npcs:
		if not view.show_all_markers and current._glow <= 0.0:
			current.label_shift = Vector2.ZERO
			current.label_visible = false
			continue
		var transform := current._over.get_global_transform_with_canvas() if current._over != null else current.get_global_transform_with_canvas()
		var inverse := transform.affine_inverse()
		var old_shift := current.label_shift
		current.label_shift = Vector2.ZERO
		var base := current.label_rect_global()
		var best_delta := Vector2.ZERO
		var best_cost := INF
		var fallback_delta := Vector2.ZERO
		var fallback_cost := INF
		var step := 12.0
		var max_radius := MAX_NPC_LABEL_OFFSET
		var cells := ceili(max_radius / step)
		for ring in range(cells + 1):
			for gy in range(-ring, ring + 1):
				for gx in range(-ring, ring + 1):
					if maxi(absi(gx), absi(gy)) != ring:
						continue
					var delta := Vector2(gx, gy) * step
					if delta.length_squared() > max_radius * max_radius:
						continue
					var rect := Rect2(base.position + delta, base.size)
					if not field.encloses(rect):
						continue
					var cost := delta.length() * 0.04
					for blocker: Rect2 in occupied:
						if rect.intersects(blocker):
							cost += 1000000.0 + rect.intersection(blocker).get_area() * 100.0
					for body_rect: Rect2 in actor_boxes.values():
						if rect.intersects(body_rect.grow(2.0)):
							cost += 2000000.0 + rect.intersection(body_rect).get_area() * 100.0
					for other: Npc in visible_npcs:
						if other == current:
							continue
						var body_rect := other.body_rect_global().grow(2.0)
						if rect.intersects(body_rect):
							cost += 2000000.0 + rect.intersection(body_rect).get_area() * 100.0
					if cost < fallback_cost:
						fallback_cost = cost
						fallback_delta = delta
					if cost < best_cost:
						best_cost = cost
						best_delta = delta
			if best_cost < 1000000.0:
				break
		var clear_position := best_cost < 1000000.0
		current.label_visible = clear_position or is_finite(fallback_cost)
		var chosen_delta := best_delta if clear_position else fallback_delta
		current.label_shift = inverse.basis_xform(chosen_delta) if current.label_visible else Vector2.ZERO
		if current.label_shift != old_shift and current._over != null:
			current._over.queue_redraw()
		if current.label_visible:
			occupied.append(current.label_rect_global().grow(2.0))
func _actor_behind_prop(figure: VillagerFigure, blockers: Array[Rect2]) -> bool:
	if figure.is_player or figure.state == VillagerFigure.State.DEAD:
		return false
	var foot := view.to_local(figure.global_position)
	var height := figure.rendered_height()
	var head := foot - Vector2(0.0, height * 0.8)
	var chest := foot - Vector2(0.0, height * 0.48)
	for block: Rect2 in blockers:
		if foot.y < block.end.y - 3.0 and block.has_point(head) and block.has_point(chest):
			return true
	return false
## Раз в 6–12 секунд двое соседей по ряду шепчутся: один наклоняется к другому, второй поворачивает голову.
func life_step(delta: float) -> void:
	if not day_life:
		return
	_schedule_visits(delta)
	_schedule_fidget(delta)
	_whisper_in -= delta
	if _whisper_in > 0.0:
		return
	_whisper_in = randf_range(6.0, 12.0)
	var free: Array[VillagerFigure] = []
	for vid: int in figures:
		var f: VillagerFigure = figures[vid]
		if vid != 0 and f.is_free() and f.mood != "grief" and f.mood != "despair":
			free.append(f)                   # кто в горе, ни с кем не шепчется
	free.shuffle()
	for a: VillagerFigure in free:
		for b: VillagerFigure in free:
			if a != b and absf(a.position.y - b.position.y) < 30.0 and absf(a.position.x - b.position.x) < 150.0:
				if a.whisper_to(b.position.x):
					whispers += 1
				b.look_at_x(a.position.x, 1.6)
				return

# Жители подходят к близким или проверяют укрытие. Между визитами ищут
# свободный проход рядом. Прогулка уступает работе и не расходует случайные числа партии.
func _schedule_visits(delta: float) -> void:
	if Juice.instant or view == null or Nav.village != view or Game.m == null or Game.held():
		return
	var m := Game.m
	if m.phase != Match.Phase.DAY:
		return
	if _visit_day != m.day:
		_visit_day = m.day
		_visit_after.clear()
		_visit_targets.clear()
		_visit_clock = 3.0
	_visit_clock -= delta
	if _visit_clock > 0:
		return
	_visit_clock = 1.5
	for id: int in _visit_targets.keys():
		if not figures.has(id) or (not figures[id].strolling and figures[id].parcel < 0):
			_visit_targets.erase(id)
	if strollers() >= 2:
		return
	var duration := float(m.config.day_seconds)
	var left := duration - Game.day_t
	if left < 12.0:
		return
	var early := Game.day_t < duration * 0.55
	var residents := m.alive_bots()
	residents.sort_custom(func(a: Villager, b: Villager) -> bool:
		return _visit_after.get(a.id, 0.0) < _visit_after.get(b.id, 0.0))
	for v: Villager in residents:
		var f := figures.get(v.id) as VillagerFigure
		if f == null or not f.is_free() or f.highlight or at_job.has(v.id):
			continue
		var first_visit := float(posmod(v.id * 7 + m.day * 3, 10))
		if Game.day_t < _visit_after.get(v.id, first_visit):
			continue
		var window := left
		for task: Director.JobTask in Game.tasks:
			if task.vid == v.id and not task.done:
				window = minf(window, task.start - Game.day_t)
		if window < 8.0:
			continue
		var partner := v.grief_for if v.grief_days > 0 else v.partner_id
		var other := figures.get(partner) as VillagerFigure
		var grieving := v.grief_days > 0 and other != null and other.state == VillagerFigure.State.DEAD
		var social := early and other != null and other.is_free() and not other.is_player
		var focal := Vector2.INF
		if grieving or social:
			focal = other.position
		elif v.announced_house >= 0 and v.announced_house < view.open_count and not view.dead_house(v.announced_house):
			focal = navigation().entry(v.announced_house)
		elif early:
			focal = view.def.well
		var rest := 4.0 if grieving else 2.5
		var reach := minf(340.0, (window - rest - 2.0) * VillagerFigure.WALK_SPEED * 0.5)
		if not _start_visit(v.id, f, focal, other if social else null, grieving, rest, reach):
			continue
		_visit_after[v.id] = Game.day_t + _life_rng.randf_range(14.0, 20.0)
		_visit_clock = 2.5
		return


func _start_visit(vid: int, visitor: VillagerFigure, focal: Vector2, other: VillagerFigure, grieving: bool, rest: float, reach: float) -> bool:
	var candidates: Array[Vector2] = []
	if focal.is_finite() and visitor.position.distance_to(focal) < reach + 65.0:
		for offset: Vector2 in [Vector2(-58, 12), Vector2(58, 14), Vector2(0, 60)]:
			candidates.append(focal + offset)
	if not grieving:
		var side := _life_rng.randf_range(0.0, TAU)
		for step in range(8):
			var offset := Vector2.from_angle(side + step * TAU / 8.0) * Vector2(84.0, 61.0)
			candidates.append(visitor.position + offset)
	for point: Vector2 in candidates:
		if not _visit_clear(point, visitor):
			continue
		var focus := focal if focal.is_finite() else point
		var arrival := _visit_arrived.bind(visitor, focus, other, grieving, rest)
		if visitor.stroll(point - visitor.position, rest, arrival, reach):
			_visit_targets[vid] = point
			return true
	return false

func _visit_clear(point: Vector2, visitor: VillagerFigure) -> bool:
	if visitor.position.distance_to(point) < 38 or not navigation().is_walkable(point) or _hidden(point, true):
		return false
	for p: Vector2 in _visit_targets.values():
		if point.distance_to(p) < 54:
			return false
	for f: VillagerFigure in figures.values():
		if f != visitor and f.visible and absf(point.x - f.position.x) < 48 and absf(point.y - f.position.y) < 80:
			return false
	return true


func _visit_arrived(f: VillagerFigure, focal: Vector2, other: VillagerFigure, grieving: bool, rest: float) -> void:
	if not day_life:
		return
	if is_instance_valid(other) and other.is_free() and other.position.distance_to(f.position) < 95:
		f.whisper_to(other.position.x, rest)
		other.look_at_x(f.position.x, rest)
		whispers += 1
	else:
		f.look_at_x(focal.x, rest)
		if grieving:
			f.set_emotion("grief", rest)


func _schedule_fidget(delta: float) -> void:
	_fidget_clock -= delta
	if _fidget_clock > 0.0:
		return
	var active_count := 0
	var least_used := 2147483647
	var candidates: Array[VillagerFigure] = []
	for f: VillagerFigure in figures.values():
		if f.fidget != "":
			active_count += 1
			continue
		# Фоновые прогулки принадлежат жителям. Игрок управляет героем сам,
		# поэтому случайный выбор здесь ощущается как потеря контроля.
		if f.is_player or not f.is_free() or f.mood in ["grief", "despair"]:
			continue
		if f.fidget_count < least_used:
			least_used = f.fidget_count
			candidates.clear()
		if f.fidget_count == least_used:
			candidates.append(f)
	if active_count >= MAX_ACTIVE_FIDGETS:
		_fidget_clock = 0.25
		return
	if candidates.is_empty():
		_fidget_clock = _life_rng.randf_range(1.0, 2.5)
		return
	var pick := candidates[_life_rng.randi_range(0, candidates.size() - 1)]
	# иногда вместо действия прогулка: несколько шагов вбок и обратно, не больше двух гуляющих сразу
	if not Juice.instant and strollers() < 2 and _life_rng.randf() < 0.3:
		var side := -1.0 if _life_rng.randf() < 0.5 else 1.0
		var offset := Vector2(side * _life_rng.randf_range(16.0, 34.0), _life_rng.randf_range(-4.0, 4.0))
		if not _hidden(pick.position + offset, true) and pick.stroll(offset, _life_rng.randf_range(1.2, 3.0)):
			_fidget_clock = _life_rng.randf_range(0.9, 1.4)
			return
	pick.start_fidget()
	# Во время части бытовых жестов житель ненадолго переводит взгляд на соседа.
	# Так idle-поза не застывает в одном направлении после начальной расстановки.
	if posmod(pick.fidget_count, 3) == 0:
		var nearest: VillagerFigure = null
		var nearest_dx := INF
		for other: VillagerFigure in figures.values():
			if other == pick or not other.is_free() or other.mood in ["grief", "despair"]:
				continue
			var dx := absf(other.position.x - pick.position.x)
			if dx < 24.0 or dx > 144.0 or absf(other.position.y - pick.position.y) > 58.0:
				continue
			if dx < nearest_dx:
				nearest = other
				nearest_dx = dx
		if nearest != null:
			pick.look_at_x(nearest.position.x, _life_rng.randf_range(1.8, 2.8))
	_fidget_clock = _life_rng.randf_range(0.9, 1.4)
func strollers() -> int:
	var n := 0
	for f: VillagerFigure in figures.values():
		if f.strolling:
			n += 1
	return n
