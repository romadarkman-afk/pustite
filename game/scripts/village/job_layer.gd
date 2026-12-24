class_name JobLayer
extends Node2D
## Места работы: предметы на земле и подсказки с названием и остатком дел.
## Маркер привязан к координатам посёлка; касание работает по указателю и рабочей точке.

const ICON_Y := -62.0
const SIGN_H := 34.0
const COMPACT_W := 96.0
const SITE_PIN_SIZE := 44.0
const COMPACT_PIN_SIZE := 52.0
const EMERGENCY_PIN_SIZE := 28.0
const JOB_ICON_EXTENT := 36.0
const TOUCH_SIZE := 84.0
const MARKER_REACH := 88.0
const DETAIL_MARKER_REACH := 96.0
const STATION_OFFSET := Vector2(-19, 2)
const WATER_BENCH := preload("res://assets/village/realistic/prop_bench.png")
const WATER_BENCH_OFFSET := Vector2(0, 14)
const WATER_BENCH_HEIGHT := 19.0
const STATION_DIR := "res://assets/village/realistic/jobs/"
const PURPOSE_SIZE := 11
const PURPOSE_BREAKS := TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
const PURPOSE_TEXT_GUTTER := 73.0
const PURPOSE_TEXT_MAX_HEIGHT := 86.0

var view: VillageView
var m: Match
var progress_job: int = -1
var progress: float = 0.0
var focused_job := -1
var suggested_job := -1
var _focus_left := 0.0
var _pops: Array[Dictionary] = []
var _t := 0.0
var _font: Font
var _marker_rects: Array[Rect2] = []
var _layout_frame := -1
var _layout_transform := Transform2D.IDENTITY
var _layout_match: Match
var _actor_obstacles: Array[Rect2] = []
var _site_jobs: Array[JobDef] = []
var _sites: Array[VillageProp] = []
var _site_states: PackedInt32Array = []
var _station_art: Dictionary = {}
var _fish_water_cache: Dictionary = {}
var _wood_phase: Dictionary = {}
var _work_sound_phase: Dictionary = {}
var _wood_chips: Array[Dictionary] = []
var _wood_site_pulses: Dictionary = {}
var _wood_rng := RandomNumberGenerator.new()


func _ready() -> void:
	_font = ThemeFactory.font_bold()
	_wood_rng.randomize()


func _sign_width(title: String, with_reason: bool = false) -> float:
	var f := _font if _font != null else ThemeFactory.font_bold()
	var size := maxi(10, roundi(11.0 * ThemeFactory.text_scale))
	return clampf(f.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x + 38.0, 76.0, COMPACT_W) if not with_reason else clampf(
		f.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x + 74.0, 220.0, 236.0)


func _fit_marker_text(value: String, available: float, size: int) -> String:
	if _font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x <= available:
		return value
	var shortened := value
	while shortened.length() > 1 and _font.get_string_size(shortened + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > available:
		shortened = shortened.left(shortened.length() - 1)
	return shortened + "…"


func _wants_caption(i: int) -> bool:
	# Режим всех отметок раскрывает только значки. Длинные карточки дел
	# открываются у одного главного дела: иначе выбор, подсказка и выполнение
	# нескольких дел одновременно снова загромождают тесную карту.
	return i == _caption_job()


func _shows_purpose(i: int) -> bool:
	return i == _caption_job()


func _caption_job() -> int:
	# Активная работа важнее подсказки, подсказка важнее прежнего фокуса.
	for i: int in [progress_job, suggested_job, focused_job]:
		if i >= 0 and m != null and i < m.jobs.size():
			return i
	return -1


func _purpose_key(kind: JobDef.Kind) -> String:
	match kind:
		JobDef.Kind.TALISMAN: return "ward"
		JobDef.Kind.BOX: return "box"
		_: return key_for(kind)


func _purpose_text(job: JobDef) -> String:
	if m != null:
		var tip := m.resource_task_tip(job.kind)
		if not tip.is_empty():
			return tip
	return L.t("supply.tip." + _purpose_key(job.kind))


func _detail_height(job: JobDef, width: float) -> float:
	var font := _font if _font != null else ThemeFactory.font_bold()
	var reason := _purpose_text(job)
	var reason_size := _purpose_font_size(job, width)
	var inner := maxf(100.0, width - PURPOSE_TEXT_GUTTER)
	var text_h := font.get_multiline_string_size(reason, HORIZONTAL_ALIGNMENT_LEFT, inner,
		reason_size, -1, PURPOSE_BREAKS).y
	return clampf(maxf(78.0, text_h + 42.0), 78.0, 132.0)


func _purpose_font_size(job: JobDef, width: float) -> int:
	var font := _font if _font != null else ThemeFactory.font_bold()
	var inner := maxf(100.0, width - PURPOSE_TEXT_GUTTER)
	var reason := _purpose_text(job)
	var size := maxi(8, roundi(float(PURPOSE_SIZE) * ThemeFactory.text_scale))
	while size > 8:
		var height := font.get_multiline_string_size(reason, HORIZONTAL_ALIGNMENT_LEFT, inner,
			size, -1, PURPOSE_BREAKS).y
		if height <= PURPOSE_TEXT_MAX_HEIGHT:
			break
		size -= 1
	return size


func focus_job(i: int) -> void:
	focused_job = i
	_focus_left = 3.6 if i >= 0 else 0.0
	invalidate_markers()


func invalidate_markers() -> void:
	_layout_frame = -1
	queue_redraw()


func _marker_title(job: JobDef) -> String:
	if job.house >= 0 and view != null and job.house < view.def.shelters.size():
		if job.kind == JobDef.Kind.TALISMAN:
			return L.t("job.talisman.marker").format({"house": view._title(job.house)})
		return view._title(job.house)
	return L.t("job.short.%s" % key_for(job.kind))


static func key_for(kind: JobDef.Kind) -> String:
	match kind:
		JobDef.Kind.WATER: return "water"
		JobDef.Kind.WOOD: return "wood"
		JobDef.Kind.LAMP: return "lamp"
		JobDef.Kind.TALISMAN: return "talisman"
		JobDef.Kind.FISH: return "fish"
		_: return "box"


## Фиксированный экранный размер независимо от приближения камеры.
func _ui_scale() -> float:
	return 1.0 / maxf(absf(view.scale.x), 0.5) if view != null else 1.0


## Положение таблички задаётся в экранных координатах, чтобы зум карты не раздувал её.
func icon_pos(ji: int) -> Vector2:
	if m == null or ji < 0 or ji >= m.jobs.size():
		return Vector2.ZERO
	var rect := sign_rect_global(ji)
	if not rect.has_area():
		return m.jobs[ji].pos + Vector2(0, ICON_Y)
	return get_global_transform_with_canvas().affine_inverse() * rect.get_center()


func _layout_markers() -> void:
	var frame := Engine.get_process_frames()
	var transform := get_global_transform_with_canvas()
	if _layout_frame == frame and _layout_transform == transform and _layout_match == m and _marker_rects.size() == m.jobs.size():
		return
	_layout_frame = frame
	_layout_transform = transform
	_layout_match = m
	_marker_rects.clear()
	_marker_rects.resize(m.jobs.size())
	_actor_obstacles.clear()
	var field := view.field_rect_global() if view != null else Rect2()
	var safe := field.grow(-5.0)
	var current_screen: Variant = Nav.host.current if Nav.host != null else null
	var obstacles: Array[Rect2] = []
	var hard_obstacles: Array[Rect2] = []
	var protected_obstacles: Array[Rect2] = []
	if field.has_area():
		obstacles = _screen_obstacles()
		if view.crowd != null:
			for figure: VillagerFigure in view.crowd.figures.values():
				if figure.is_visible_in_tree() and figure.at_field_edge_or_inside():
					var body_rect := figure.body_rect_global()
					_actor_obstacles.append(body_rect.grow(2.0))
					if figure.working and figure.tool == "axe":
						var strike := figure.get_global_transform_with_canvas() * figure.strike_point()
						var pad := figure.get_global_transform_with_canvas().get_scale().abs() * Vector2(19, 32)
						_actor_obstacles.append(Rect2(strike - pad, 2.0 * pad))
					if figure.map_show_name:
						_actor_obstacles.append(figure.label_rect_global().grow(1.0))
			for npc: Npc in view.crowd.npcs.values():
				if not is_instance_valid(npc) or not npc.is_visible_in_tree():
					continue
				var body_rect := npc.body_rect_global()
				if field.intersects(body_rect):
					_actor_obstacles.append(body_rect.grow(2.0))
				var name_rect := npc.label_rect_global()
				if npc.label_visible and field.intersects(name_rect):
					_actor_obstacles.append(name_rect.grow(1.0))
		hard_obstacles = _actor_obstacles.duplicate()
		var boat_marker := boat_rect_global()
		if boat_marker.has_area():
			hard_obstacles.append(boat_marker.grow(3.0))
		for site: JobDef in m.jobs:
			if site.kind == JobDef.Kind.WOOD:
				var wood := transform * station_anchor(site)
				var extent := transform.get_scale().abs() * Vector2(23, station_height(site))
				hard_obstacles.append(Rect2(wood - extent, Vector2(extent.x * 2, extent.y)))
		if Nav.bubbles != null:
			for bubble: Bubbles.Bubble in Nav.bubbles.alive():
				if field.intersects(bubble.rect):
					protected_obstacles.append(bubble.rect.grow(8.0))
		if current_screen is DayScreen:
			var day_screen := current_screen as DayScreen
			if is_instance_valid(day_screen.field_hud_panel) and day_screen.field_hud_panel.is_visible_in_tree():
				var hud_rect := day_screen.field_hud_panel.get_global_rect()
				if field.intersects(hud_rect):
					safe.end.y = minf(safe.end.y, hud_rect.position.y - 5.0)
					safe.size.y = maxf(0.0, safe.end.y - safe.position.y)
			if is_instance_valid(day_screen.hint) and day_screen.hint.is_visible_in_tree():
				protected_obstacles.append(day_screen.hint.get_global_rect().grow(6.0))
	var occupied: Array[Rect2] = []
	var offsets: Array[Vector2] = [
		Vector2(0, 19), Vector2(-35, 22), Vector2(35, 22),
		Vector2(0, -34), Vector2(-43, -28), Vector2(43, -28),
		Vector2(0, 48), Vector2(-53, 0), Vector2(53, 0),
		Vector2(0, -108), Vector2(-86, -108), Vector2(86, -108),
		Vector2(0, -174), Vector2(-86, -174), Vector2(86, -174),
		Vector2(0, 112), Vector2(-86, 112), Vector2(86, 112),
		Vector2(0, -236), Vector2(-118, -204), Vector2(118, -204),
		Vector2(-168, -126), Vector2(168, -126), Vector2(-168, 0), Vector2(168, 0),
		Vector2(-168, 126), Vector2(168, 126), Vector2(-118, 204), Vector2(118, 204),
		Vector2(0, 236)
	]
	var order: Array[int] = []
	for i in m.jobs.size():
		if i == focused_job or i == suggested_job or i == progress_job:
			order.append(i)
	for i in m.jobs.size():
		if _wants_caption(i) and i != focused_job and i != suggested_job and i != progress_job:
			order.append(i)
	for i in m.jobs.size():
		if not _wants_caption(i):
			order.append(i)
	for i: int in order:
		var job: JobDef = m.jobs[i]
		var anchor := transform * station_anchor(job)
		var full := _wants_caption(i)
		var details := _shows_purpose(i)
		var sign_w := _sign_width(_marker_title(job), details) if full else COMPACT_W
		var sign_h := _detail_height(job, sign_w) if details else SIGN_H
		# Не выбранные дела не занимают место широкими плашками. Игрок может
		# нажать на деревянный значок, чтобы раскрыть название и пользу ресурса.
		var size := Vector2(sign_w, sign_h) if full else Vector2.ONE * COMPACT_PIN_SIZE
		if not field.has_area():
			_marker_rects[i] = Rect2(anchor + Vector2(0, ICON_Y) - size * 0.5, size)
			continue
		var anchor_visible := field.grow(12.0).has_point(anchor)
		var priority_marker := i == focused_job or i == suggested_job or i == progress_job
		# Не держим выбранную карточку у края, если её рабочая точка ушла за кадр:
		# допускаем только близкую точку, к которой карточка всё ещё можно привязать.
		if not anchor_visible and not priority_marker:
			_marker_rects[i] = Rect2()
			continue
		if not anchor_visible:
			var nearest_center := anchor.clamp(safe.position + size * 0.5, safe.end - size * 0.5)
			if nearest_center.distance_to(anchor) > MARKER_REACH:
				_marker_rects[i] = Rect2()
				continue
		var best := _best_marker_rect(anchor, size, anchor_visible, safe, occupied,
			obstacles, hard_obstacles, offsets, false, false, true, protected_obstacles,
			DETAIL_MARKER_REACH if full else MARKER_REACH)
		var expanded_offsets: Array[Vector2] = []
		if not best.has_area() and anchor_visible:
			expanded_offsets = _expanded_marker_offsets(anchor, size, anchor_visible, safe, offsets)
			best = _best_marker_rect(anchor, size, anchor_visible, safe, occupied,
				obstacles, hard_obstacles, expanded_offsets, false, false, true, protected_obstacles,
				DETAIL_MARKER_REACH if full else MARKER_REACH)
		if not best.has_area() and full and priority_marker:
			if expanded_offsets.is_empty():
				expanded_offsets = _expanded_marker_offsets(anchor, size, anchor_visible, safe, offsets)
			best = _best_marker_rect(anchor, size, anchor_visible, safe, occupied,
				obstacles, hard_obstacles, expanded_offsets, false, false, true, protected_obstacles,
				DETAIL_MARKER_REACH)
		# Подробная карточка уступает место компактному значку ниже, если свободный
		# прямоугольник нашёлся только поверх здания или подписи дома.
		if not best.has_area() and full:
			var compact_size := Vector2.ONE * COMPACT_PIN_SIZE
			best = _best_marker_rect(anchor, compact_size, anchor_visible, safe, occupied,
				obstacles, hard_obstacles, offsets, false, false, true, protected_obstacles)
		if not best.has_area():
			var compact_size := Vector2.ONE * COMPACT_PIN_SIZE
			var compact_offsets := _expanded_marker_offsets(anchor, compact_size, anchor_visible, safe, offsets)
			best = _best_marker_rect(anchor, compact_size, anchor_visible, safe,
				occupied, obstacles, hard_obstacles, compact_offsets, false, false, true, protected_obstacles)
		if not best.has_area() and anchor_visible:
			# Ищем дополнительное место по всему полю в радиусе от точки действия.
			var fallback_size := Vector2.ONE * COMPACT_PIN_SIZE
			var fallback_offsets := _expanded_marker_offsets(anchor, fallback_size, anchor_visible, safe, offsets)
			best = _best_marker_rect(anchor, fallback_size, anchor_visible, safe,
				occupied, obstacles, hard_obstacles, fallback_offsets, false, false, true, protected_obstacles)
		if not best.has_area() and anchor_visible:
			# Редкий запасной вариант: маленький знак у самого места работы.
			var pin_size := Vector2.ONE * SITE_PIN_SIZE
			var pin_offsets := _expanded_marker_offsets(anchor, pin_size, anchor_visible, safe, offsets)
			best = _best_marker_rect(anchor, pin_size, anchor_visible, safe, occupied,
				obstacles, hard_obstacles, pin_offsets, false, false, true, protected_obstacles)
		if not best.has_area() and anchor_visible:
			# Последний вариант сохраняет указатель у станции даже в тесной сцене.
			# Масштабируем и графику, чтобы этот знак оставался компактным.
			var emergency_size := Vector2.ONE * EMERGENCY_PIN_SIZE
			var emergency_offsets := _expanded_marker_offsets(anchor, emergency_size, anchor_visible, safe, offsets)
			best = _best_marker_rect(anchor, emergency_size, anchor_visible, safe, occupied,
				obstacles, hard_obstacles, emergency_offsets, false, false, true, protected_obstacles)
		_marker_rects[i] = best
		if best.has_area():
			occupied.append(best.grow(5.0))


func _expanded_marker_offsets(anchor: Vector2, size: Vector2, anchor_visible: bool,
		safe: Rect2, initial: Array[Vector2]) -> Array[Vector2]:
	var offsets := initial.duplicate()
	var minimum := safe.position + size * 0.5
	var maximum := safe.end - size * 0.5
	var origin := anchor if anchor_visible else anchor.clamp(minimum, maximum)
	var step := 24.0
	var y := minimum.y
	while y <= maximum.y:
		var x := minimum.x
		while x <= maximum.x:
			offsets.append(Vector2(x, y) - origin)
			x += step
		y += step
	if not is_equal_approx(fposmod(maximum.x - minimum.x, step), 0.0):
		y = minimum.y
		while y <= maximum.y:
			offsets.append(Vector2(maximum.x, y) - origin)
			y += step
	if not is_equal_approx(fposmod(maximum.y - minimum.y, step), 0.0):
		var edge_x := minimum.x
		while edge_x <= maximum.x:
			offsets.append(Vector2(edge_x, maximum.y) - origin)
			edge_x += step
	offsets.append(maximum - origin)
	return offsets


func _best_marker_rect(anchor: Vector2, size: Vector2, anchor_visible: bool, safe: Rect2,
		occupied: Array[Rect2], obstacles: Array[Rect2], actors: Array[Rect2],
		offsets: Array[Vector2], allow_obstacle_overlap: bool, allow_actor_overlap: bool = false,
		respect_reach: bool = true, protected: Array[Rect2] = [], max_reach: float = MARKER_REACH) -> Rect2:
	if safe.size.x < size.x or safe.size.y < size.y:
		return Rect2()
	var minimum := safe.position + size * 0.5
	var maximum := safe.end - size * 0.5
	var layout_anchor := anchor if anchor_visible else anchor.clamp(minimum, maximum)
	var best := Rect2()
	var best_cost := INF
	for offset: Vector2 in offsets:
		var center := (layout_anchor + offset).clamp(minimum, maximum)
		if respect_reach and center.distance_to(anchor) > max_reach:
			continue
		var rect := Rect2(center - size * 0.5, size)
		if occupied.any(func(other: Rect2) -> bool: return rect.intersects(other)):
			continue
		if protected.any(func(other: Rect2) -> bool: return rect.intersects(other)):
			continue
		# Сначала держим знак у самой точки работы. Небольшой вес первого
		# предпочтительного смещения сохраняет единый ритм, когда места достаточно.
		var cost := center.distance_squared_to(layout_anchor) + center.distance_squared_to(layout_anchor + offsets[0]) * 0.08
		var obstacle_hit := false
		var hard_obstacle_hit := false
		for blocker: Rect2 in obstacles:
			if rect.intersects(blocker):
				obstacle_hit = true
				cost += 1000000.0 + rect.intersection(blocker).get_area() * 100.0
		for actor: Rect2 in actors:
			if rect.intersects(actor):
				hard_obstacle_hit = true
				cost += 2000000.0 + rect.intersection(actor).get_area() * 100.0
		if hard_obstacle_hit and not allow_actor_overlap:
			continue
		if obstacle_hit and not allow_obstacle_overlap:
			continue
		if cost < best_cost:
			best_cost = cost
			best = rect
	return best


## Постройки и их подписи не зависят от движения жителей и не раскачивают таблички.
func _screen_obstacles() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for i in range(view.open_count):
		var plaque := view.shelter_label_rect_global(i)
		if view.show_shelter_marker(i) and view.field_rect_global().intersects(plaque):
			out.append(plaque.grow(6.0))
	for house: HouseDef in view.def.shelters:
		_add_house_obstacle(out, house)
	for house: HouseDef in view.def.decor:
		_add_house_obstacle(out, house)
	return out


func _add_house_obstacle(out: Array[Rect2], house: HouseDef) -> void:
	var local_rect := view.house_rect(house)
	var transform := view.get_global_transform_with_canvas()
	var a := transform * local_rect.position
	var b := transform * local_rect.end
	var screen_rect := Rect2(a, b - a).abs()
	if view.field_rect_global().intersects(screen_rect):
		out.append(screen_rect.grow(3.0))


## Точный прямоугольник таблички в экранных координатах.
func sign_rect_global(ji: int) -> Rect2:
	if m == null or ji < 0 or ji >= m.jobs.size():
		return Rect2()
	_layout_markers()
	return _marker_rects[ji]


## Указатель дела — увеличенная зона касания вокруг таблички.
func icon_rect_global(ji: int) -> Rect2:
	var sign := sign_rect_global(ji)
	if not sign.has_area():
		return Rect2()
	var size := Vector2(maxf(sign.size.x, TOUCH_SIZE), maxf(sign.size.y, TOUCH_SIZE))
	return Rect2(sign.get_center() - size * 0.5, size)


## Сначала проверяем видимую табличку, потом расширенную область и рабочую точку.
func marker_at(global_pos: Vector2) -> int:
	var best := -1
	var distance := INF
	for i in range(m.jobs.size()):
		var marker := sign_rect_global(i)
		if marker.has_point(global_pos):
			return i
		var hit := icon_rect_global(i)
		if hit.has_point(global_pos):
			var candidate := hit.get_center().distance_squared_to(global_pos)
			if candidate < distance:
				best = i
				distance = candidate
	return best


func job_at(global_pos: Vector2) -> int:
	if not visible or m == null or m.jobs.size() != m.job_left.size():
		return -1
	var marker := marker_at(global_pos)
	if marker >= 0:
		return marker
	var best := -1
	var distance := INF
	var transform := get_global_transform_with_canvas()
	for i in range(m.jobs.size()):
		var spot := transform * (station_anchor(m.jobs[i]) + Vector2(0, -16))
		var offset := spot.distance_squared_to(global_pos)
		if offset <= 26.0 * 26.0 and offset < distance:
			best = i
			distance = offset
	return best


## «+1» — припасы приняты, «×» — работа пропала, «−1» — дело испорчено, «!» — ящик открыт.
const POP_TEXT := {"done": "+1", "fail": "×", "spoil": "−1", "box": "!"}


func pop(ji: int, kind: String) -> void:
	var text: String = POP_TEXT.get(kind, "·")
	var col := Color(0.75, 0.75, 0.82)
	match kind:
		"done", "box": col = ThemeFactory.LAMP
		"spoil": col = Color("e0533f")
	_pops.append({"pos": icon_pos(ji) + Vector2(0, -sign_rect_global(ji).size.y * 0.5 - 8.0) * _ui_scale(), "text": text, "col": col, "t": 0.0})
	queue_redraw()


func set_progress(ji: int, p: float) -> void:
	progress_job = ji
	progress = p
	queue_redraw()


func _process(delta: float) -> void:
	_sync_stations()
	if not visible:
		return
	_t += delta
	_step_wood_work(delta)
	_step_work_sounds()
	if _focus_left > 0.0:
		_focus_left -= delta
		if _focus_left <= 0.0:
			focus_job(-1)
	for p: Dictionary in _pops:
		p.t = float(p.t) + delta
	_pops = _pops.filter(func(p: Dictionary) -> bool: return float(p.t) < 1.4)
	queue_redraw()


## Топор касается полена на той же фазе, когда заканчивается замах.
## Эффект привязан к рабочему месту и запускается только у занятого дровосека.
func _step_wood_work(delta: float) -> void:
	var active: Dictionary = {}
	if view == null or view.crowd == null or m == null:
		_wood_phase.clear()
		return
	for figure: VillagerFigure in view.crowd.figures.values():
		if not figure.working or figure.tool != "axe":
			continue
		var id := figure.get_instance_id()
		active[id] = true
		var phase := fposmod(figure._work, 1.0)
		if _wood_phase.has(id):
			var previous: float = _wood_phase[id]
			if _crossed_work_phase(previous, phase, FolkMotion.WOOD_IMPACT):
				_spawn_wood_chips(figure)
		_wood_phase[id] = phase
	for id: Variant in _wood_phase.keys():
		if not active.has(id):
			_wood_phase.erase(id)
	for i in range(_wood_chips.size() - 1, -1, -1):
		var chip: Dictionary = _wood_chips[i]
		chip.t = float(chip.t) + delta
		chip.pos = (chip.pos as Vector2) + (chip.vel as Vector2) * delta
		chip.vel = (chip.vel as Vector2) + Vector2(0.0, 100.0) * delta
		chip.angle = float(chip.angle) + float(chip.spin) * delta
		if float(chip.t) >= float(chip.life):
			_wood_chips.remove_at(i)
		else:
			_wood_chips[i] = chip
	for raw_i: Variant in _wood_site_pulses.keys():
		var i := int(raw_i)
		var elapsed := float(_wood_site_pulses[raw_i]) + delta
		if i >= _sites.size() or elapsed >= 0.18:
			if i < _sites.size():
				_sites[i].scale = Vector2.ONE
			_wood_site_pulses.erase(raw_i)
			continue
		_wood_site_pulses[raw_i] = elapsed
		var strength := sin(PI * elapsed / 0.18)
		_sites[i].scale = Vector2(1.0 + 0.024 * strength, 1.0 - 0.04 * strength)
	if not _wood_chips.is_empty():
		queue_redraw()


func _spawn_wood_chips(figure: VillagerFigure) -> void:
	var target_index := -1
	var best_distance := 92.0
	for i in m.jobs.size():
		var job: JobDef = m.jobs[i]
		if job.kind != JobDef.Kind.WOOD:
			continue
		var distance := figure.position.distance_to(job.pos)
		if distance < best_distance:
			target_index = i
			best_distance = distance
	if target_index < 0:
		return
	_wood_site_pulses[target_index] = 0.0
	figure.split_log()
	var origin := to_local(figure.to_global(figure.strike_point()))
	for _i in range(4):
		var angle := _wood_rng.randf_range(-2.85, -0.3)
		var speed := _wood_rng.randf_range(24.0, 52.0)
		_wood_chips.append({
			"pos": origin + Vector2(_wood_rng.randf_range(-4.0, 4.0), 0.0),
			"vel": Vector2.RIGHT.rotated(angle) * speed,
			"t": 0.0,
			"life": _wood_rng.randf_range(0.28, 0.46),
			"angle": _wood_rng.randf_range(-PI, PI),
			"spin": _wood_rng.randf_range(-8.0, 8.0),
			"size": _wood_rng.randf_range(2.2, 4.5),
			"tone": _wood_rng.randi_range(0, 2),
		})
	queue_redraw()


## Рабочие звуки привязаны к моменту контакта инструмента с местом действия.
## AudioStreamPlayer2D учитывает расстояние и положение карты.
func _step_work_sounds() -> void:
	var active: Dictionary = {}
	if view == null or view.crowd == null:
		_work_sound_phase.clear()
		return
	for figure: VillagerFigure in view.crowd.figures.values():
		if not figure.working:
			continue
		var cue := _work_sound_cue(figure.tool)
		if cue.is_empty():
			continue
		var id := figure.get_instance_id()
		active[id] = true
		var phase := fposmod(figure._work, 1.0)
		if _work_sound_phase.has(id):
			var previous: float = _work_sound_phase[id]
			if _crossed_work_phase(previous, phase, float(cue.phase)):
				var site := _work_sound_position(figure, figure.tool)
				if site.is_finite():
					Sfx.play_at(StringName(cue.sound), view, site,
						_wood_rng.randf_range(0.94, 1.06), float(cue.vol), 420.0)
		_work_sound_phase[id] = phase
	for id: Variant in _work_sound_phase.keys():
		if not active.has(id):
			_work_sound_phase.erase(id)


func _work_sound_cue(tool: String) -> Dictionary:
	match tool:
		"axe": return {"phase": FolkMotion.WOOD_IMPACT, "sound": "hammer", "vol": -16.0}
		"bucket": return {"phase": 0.34, "sound": "water_drip", "vol": -20.0}
		"can": return {"phase": FieldWorkRig.POUR, "sound": "candle_wick", "vol": -21.0}
		"oar": return {"phase": FieldWorkRig.CAST_LANDS, "sound": "water_drip", "vol": -20.0}
		"chalk": return {"phase": 0.42, "sound": "scratch", "vol": -19.0}
	return {}


func _work_sound_position(figure: VillagerFigure, tool: String) -> Vector2:
	if m == null:
		return Vector2.INF
	var desired_kind := JobDef.Kind.WATER
	match tool:
		"axe": desired_kind = JobDef.Kind.WOOD
		"can": desired_kind = JobDef.Kind.LAMP
		"oar": desired_kind = JobDef.Kind.FISH
		"chalk": desired_kind = JobDef.Kind.TALISMAN
	var nearest: JobDef
	var nearest_distance := INF
	for job: JobDef in m.jobs:
		if job.kind != desired_kind:
			continue
		var distance := figure.position.distance_to(job.pos)
		if distance < nearest_distance:
			nearest = job
			nearest_distance = distance
	if nearest == null or nearest_distance > 100.0:
		return Vector2.INF
	if tool == "oar":
		return figure.fishing_water if figure.fishing_water.is_finite() else fishing_water_point(nearest)
	if tool == "axe":
		return view.to_local(figure.to_global(figure.strike_point()))
	if tool == "bucket" and figure._water_contact.is_finite():
		return view.to_local(view.crowd.to_global(figure._water_contact))
	if tool == "can":
		var port := figure._oil_port
		return view.to_local(view.crowd.to_global(port)) if port.is_finite() else lamp_fill_point(nearest)
	return nearest.pos


static func _crossed_work_phase(previous: float, phase: float, cue_phase: float) -> bool:
	if phase >= previous:
		return previous < cue_phase and phase >= cue_phase
	return cue_phase > previous or cue_phase <= phase


func _draw_wood_chips() -> void:
	var colors := [Color("d4ad76"), Color("a77b4d"), Color("705238")]
	for chip: Dictionary in _wood_chips:
		var life := maxf(float(chip.life), 0.01)
		var fade := 1.0 - clampf(float(chip.t) / life, 0.0, 1.0)
		var size := float(chip.size)
		var center: Vector2 = chip.pos
		var shape := PackedVector2Array([
			center + Vector2(-size, -size * 0.24).rotated(float(chip.angle)),
			center + Vector2(size * 1.35, 0.0).rotated(float(chip.angle)),
			center + Vector2(-size * 0.2, size * 0.38).rotated(float(chip.angle)),
		])
		draw_colored_polygon(shape, Color(colors[int(chip.tone)], fade))


func _draw() -> void:
	if view == null or m == null:
		return
	var ink := Art.INK
	_draw_wood_chips()
	_draw_fishing_activity()
	_draw_boat_marker()
	for i in range(m.jobs.size()):
		var j: JobDef = m.jobs[i]
		var left := m.job_left[i] if i < m.job_left.size() else 0
		var done := left <= 0
		var site := station_anchor(j)
		var marker := sign_rect_global(i)
		if not marker.has_area():
			continue
		var c := icon_pos(i)
		var full := _wants_caption(i) and marker.size.x > COMPACT_W + 1.0
		if marker.size.x < COMPACT_W - 1.0:
			_draw_site_pin(j, c, done, marker.size.x / SITE_PIN_SIZE)
		elif full:
			_draw_sign(j, c, site, left, done, _shows_purpose(i))
		else:
			_draw_pin(j, c, site, left, done, marker.size)
		if i == progress_job and progress >= 0.0:
			var ui_scale := _ui_scale()
			draw_set_transform(c * (1.0 - ui_scale), 0.0, Vector2.ONE * ui_scale)
			var w := marker.size.x - 3.0
			var p := c + Vector2(0.0, 18.0)
			draw_rect(Rect2(p.x - w * 0.5, p.y, w, 3.5), Color(ink, 0.85))
			draw_rect(Rect2(p.x - w * 0.5, p.y, w * clampf(progress, 0.0, 1.0), 3.5), ThemeFactory.LAMP)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	for p: Dictionary in _pops:
		var t: float = p.t
		var ui_scale := _ui_scale()
		var pc: Vector2 = p.pos + Vector2(0, -28.0 * t * ui_scale)
		var al := clampf(1.6 - t * 1.4, 0.0, 1.0)
		var txt: String = p.text
		var w := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
		draw_set_transform(pc * (1.0 - ui_scale), 0.0, Vector2.ONE * ui_scale)
		draw_string_outline(_font, Vector2(-w * 0.5, 0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, 5, Color(ink, al))
		draw_string(_font, Vector2(-w * 0.5, 0), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(p.col, al))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func boat_rect_global() -> Rect2:
	if not visible or view == null or m == null or not m.can_examine_boat():
		return Rect2()
	var safe := view.field_rect_global().grow(-5.0)
	if Nav.host != null and Nav.host.current is DayScreen:
		var hud := (Nav.host.current as DayScreen).field_hud_panel
		if is_instance_valid(hud) and hud.is_visible_in_tree() and safe.intersects(hud.get_global_rect()):
			safe.end.y = minf(safe.end.y, hud.get_global_rect().position.y - 5)
	var bank := Campaign.boat_bank(m.chapter_id)
	if not bank.is_finite():
		return Rect2()
	var anchor := view.get_global_transform_with_canvas() * bank
	if not safe.has_point(anchor):
		return Rect2()
	var size := Vector2.ONE * 46
	for displacement: Vector2 in [Vector2(-30, -15), Vector2(-14, -43), Vector2(30, -22), Vector2(27, 24)]:
		var shape := Rect2(anchor + displacement - size * 0.5, size)
		if safe.encloses(shape) and not _actor_obstacles.any(func(rect: Rect2) -> bool: return rect.intersects(shape)):
			return shape
	return Rect2()


func _draw_boat_marker() -> void:
	var marker := boat_rect_global()
	if not marker.has_area():
		return
	var inverse := get_global_transform_with_canvas().affine_inverse()
	var from := inverse * marker.position
	var rect := Rect2(from, inverse * marker.end - from)
	var anchor := inverse * (view.get_global_transform_with_canvas() * Campaign.boat_bank(m.chapter_id))
	draw_line(rect.get_center(), anchor, Color(ThemeFactory.LAMP, 0.71), 1.7, true)
	draw_circle(anchor, 2.5, ThemeFactory.LAMP, true, -1.0, true)
	PhotoArt.panel(self, rect, &"wood", Color(1.33, 1.16, 0.91))
	PhotoArt.draw_icon(self, "keyhole", rect.get_center(), rect.size.y * 0.68, Color(1.26, 1.16, 0.96))


## Поплавок и рябь используют ту же точку, к которой протянута леска.
func _draw_fishing_activity() -> void:
	if view == null or view.crowd == null:
		return
	var canvas_from_world := get_global_transform().affine_inverse() * view.get_global_transform()
	for figure: VillagerFigure in view.crowd.figures.values():
		if not figure.working or figure.tool != "oar" or not figure.fishing_water.is_finite():
			continue
		var real_cast := figure._uses_work_rig()
		if real_cast and (figure._work < FieldWorkRig.CAST_LANDS or figure._work > FieldWorkRig.CAST_LIFT):
			continue
		var point := canvas_from_world * figure.fishing_water
		var pulse := fposmod((figure._work - FieldWorkRig.CAST_LANDS) * 2.8, 1.0) if real_cast else fposmod(figure._work - 0.25, 1.0)
		var alpha := 0.56 * (1.0 - pulse)
		for ring in 2:
			var radius := 3.0 + pulse * 13.0 + ring * 4.0
			draw_colored_polygon(Art.ellipse(point, Vector2(radius, radius * 0.37), 20), Color(0.58, 0.75, 0.83, alpha * 0.12))
			var outline := Art.ellipse(point, Vector2(radius, radius * 0.37), 20)
			outline.append(outline[0])
			draw_polyline(outline, Color(0.67, 0.82, 0.88, alpha * (0.91 - ring * 0.26)), 1.1, true)
		draw_line(point + Vector2(0.5, 1), point + Vector2(-0.5, -4.5), Color("b46546"), 2.0, true)
		draw_circle(point + Vector2(-0.5, -3.2), 1.2, Color("e6c594"), true, -1.0, true)


func fishing_cast(figure: VillagerFigure) -> Vector2:
	var jobs := view.crowd.day_jobs
	var closest: JobDef
	var distance := 150.0
	for job: JobDef in jobs:
		if job.kind == JobDef.Kind.FISH and job.pos.distance_to(figure.position) < distance:
			closest = job
			distance = job.pos.distance_to(figure.position)
	if closest == null:
		return Vector2.INF
	var shore := fishing_water_point(closest)
	if not shore.is_finite():
		return shore
	var outward := figure.position.direction_to(shore)
	var best := shore
	for offset: float in [10.0, 20.0, 28.0]:
		var water := shore + outward * offset
		if not view.water_at(water):
			break
		best = water
	for other: VillagerFigure in view.crowd.figures.values():
		if other != figure and other.working and other.fishing_water.distance_to(best) < 13:
			for shift: float in [-16, 16, -27, 27]:
				var candidate := best + outward.orthogonal() * shift
				if view.water_at(candidate):
					return candidate
	return best


## Точка ловли ищется по водной маске карты и остаётся у ближайшего берега.
func fishing_water_point(job: JobDef) -> Vector2:
	if view == null or view.water_image() == null:
		return Vector2.INF
	var cache_key := view.water_mask_path + ":" + str(view.def.ground_rect) + ":" + str(job.pos)
	if _fish_water_cache.has(cache_key):
		return _fish_water_cache[cache_key]
	var water_image := view.water_image()
	var ground := view.def.ground_rect
	var best := Vector2.INF
	var best_distance := INF
	for y in range(1, water_image.get_height() - 1):
		for x in range(1, water_image.get_width() - 1):
			if water_image.get_pixel(x, y).r <= 0.5:
				continue
			var candidate := ground.position + Vector2(
				(float(x) + 0.5) / water_image.get_width() * ground.size.x,
				(float(y) + 0.5) / water_image.get_height() * ground.size.y)
			var distance := candidate.distance_squared_to(job.pos)
			if distance >= best_distance:
				continue
			best = candidate
			best_distance = distance
	_fish_water_cache[cache_key] = best
	return best


func _draw_pin(job: JobDef, c: Vector2, site: Vector2, left: int, done: bool, marker_size: Vector2) -> void:
	var ui_scale := _ui_scale()
	draw_set_transform(c * (1.0 - ui_scale), 0.0, Vector2.ONE * ui_scale)
	var rect := Rect2(c - marker_size * 0.5, marker_size)
	var edge := Color(ThemeFactory.LAMP_D, 0.83 if not done else 0.48)
	var sign_dir := (site - c).normalized()
	var peg := Vector2(clampf(sign_dir.x * 15.0, -10.0, 10.0), signf(sign_dir.y) * SIGN_H * 0.5)
	draw_colored_polygon(PackedVector2Array([c + peg - Vector2(4.0, 0), c + peg + Vector2(4.0, 0),
		c + peg + Vector2(sign_dir.x * 5.0, signf(sign_dir.y) * 5.0)]), edge)
	PhotoArt.panel(self, rect, &"wood", Color(0.71, 0.72, 0.73, 0.92) if done else Color(1.24, 1.14, 1.01))
	var icon_center := Vector2(rect.position.x + 16.0, c.y - 1.0)
	draw_job_icon(self, job.kind, icon_center, done)
	var title := _marker_title(job)
	var available := maxf(36.0, marker_size.x - 34.0)
	var title_size := 11
	while title_size > 9 and _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size).x > available:
		title_size -= 1
	title = _fit_marker_text(title, available, title_size)
	var title_pos := Vector2(rect.position.x + 29.0, c.y + 4.0)
	draw_string_outline(_font, title_pos, title, HORIZONTAL_ALIGNMENT_LEFT, available, title_size, 2, Color(Art.INK, 0.95))
	draw_string(_font, title_pos, title, HORIZONTAL_ALIGNMENT_LEFT, available, title_size, ThemeFactory.BONE)
	var pieces := mini(4, maxi(1, job.portions))
	for n in pieces:
		var x := c.x + (n - (pieces - 1) * 0.5) * 5.4
		draw_circle(Vector2(x, rect.end.y - 4.0), 1.45, ThemeFactory.LAMP if n < left else Color("665c48"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_site_pin(job: JobDef, center: Vector2, done: bool, scale_factor: float = 1.0) -> void:
	var ui_scale := _ui_scale()
	var pin_scale := ui_scale * clampf(scale_factor, 0.5, 1.0)
	draw_set_transform(center * (1.0 - pin_scale), 0.0, Vector2.ONE * pin_scale)
	var rect := Rect2(center - Vector2.ONE * 25.0, Vector2.ONE * 50.0)
	PhotoArt.panel(self, rect, &"wood", Color(0.76, 0.77, 0.78, 0.88) if done else Color(1.16, 1.06, 0.92))
	draw_job_icon(self, job.kind, center, done)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_sign(j: JobDef, c: Vector2, _site: Vector2, left: int, done: bool, show_purpose: bool = false) -> void:
	var ui_scale := _ui_scale()
	draw_set_transform(c * (1.0 - ui_scale), 0.0, Vector2.ONE * ui_scale)
	var width := _sign_width(_marker_title(j))
	if show_purpose:
		width = _sign_width(_marker_title(j), true)
	var height := _detail_height(j, width) if show_purpose else SIGN_H
	var r := Rect2(c.x - width * 0.5, c.y - height * 0.5, width, height)
	var alpha := 0.68 if done else 1.0
	var edge := Color(ThemeFactory.LAMP_D, 0.76 * alpha)
	var direction := (_site - c).normalized()
	var stem := Vector2(clampf(direction.x * 26.0, -width * 0.36, width * 0.36), height * 0.5 * (1.0 if direction.y > 0.0 else -1.0))
	var base := c + stem
	var tip := base + Vector2(direction.x * 9.0, signf(direction.y) * 7.0)
	draw_colored_polygon(PackedVector2Array([base - Vector2(5, 0), base + Vector2(5, 0), tip]), edge)
	PhotoArt.panel(self, r, &"wood", Color(1.27, 1.13, 0.94, alpha))
	draw_job_icon(self, j.kind, Vector2(r.position.x + 19.0, r.get_center().y), done)
	var text_x := r.position.x + 42.0
	var title := _marker_title(j)
	var available := width - PURPOSE_TEXT_GUTTER
	var size := maxi(9, roundi(11.0 * ThemeFactory.text_scale))
	while size > 9 and _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > available:
		size -= 1
	title = _fit_marker_text(title, available, size)
	var baseline := Vector2(text_x, r.position.y + 13.0)
	draw_string_outline(_font, baseline, title, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 2, Color(Art.INK, 0.95 * alpha))
	draw_string(_font, baseline, title, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(ThemeFactory.BONE, alpha))
	if show_purpose:
		var reason := _purpose_text(j)
		var reason_size := _purpose_font_size(j, width)
		var reason_pos := Vector2(text_x, r.position.y + 17.0 + _font.get_ascent(reason_size))
		draw_multiline_string(_font, reason_pos, reason, HORIZONTAL_ALIGNMENT_LEFT, available,
			reason_size, -1, Color(ThemeFactory.BONE.lightened(0.10), alpha), PURPOSE_BREAKS)
	var count := "%d/%d" % [j.portions - maxi(left, 0), j.portions]
	draw_string(_font, Vector2(r.end.x - 27.0, r.end.y - 4.0), count, HORIZONTAL_ALIGNMENT_RIGHT, 26.0, 8, Color(ThemeFactory.LAMP, alpha))
	if done:
		var stamp := Vector2(r.end.x - 11.0, r.position.y + 9.0)
		draw_circle(stamp, 5.5, Color("20150f", 0.96))
		draw_arc(stamp, 5.5, 0.0, TAU, 16, Color(ThemeFactory.LAMP_D, 0.9), 1.0, true)
		draw_polyline(PackedVector2Array([stamp + Vector2(-2.5, 0), stamp + Vector2(-0.5, 2.0), stamp + Vector2(3.0, -2.0)]), Color("6da56a"), 1.8, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Опорная точка предмета рядом с проходом к месту работы.
static func station_anchor(job: JobDef) -> Vector2:
	if job.kind == JobDef.Kind.FISH:
		return job.pos + Vector2(-26.0, 2.0)
	return job.pos + STATION_OFFSET


static func lamp_fill_point(job: JobDef) -> Vector2:
	# Крышка резервуара на фото фонаря в атласе рабочих мест.
	return station_anchor(job) + Vector2(-0.094, -0.452) * station_height(job)


## Предметы сортируются по глубине вместе с домами и жителями. Метки остаются поверх поля.
func _sync_stations() -> void:
	if view == null or view.crowd == null:
		return
	if m == null:
		for p: VillageProp in _sites:
			p.hide()
		return
	if _site_jobs != m.jobs:
		for p: VillageProp in _sites:
			p.queue_free()
		_sites.clear()
		_site_jobs = m.jobs.duplicate()
		_site_states.resize(_site_jobs.size())
		_site_states.fill(-1)
		for i in _site_jobs.size():
			var job := _site_jobs[i]
			var prop := VillageProp.new()
			prop.position = station_anchor(job)
			prop.paint = func(canvas: CanvasItem) -> void: _paint_station(canvas, i)
			view.crowd.add_child(prop)
			_sites.append(prop)
	for i in _sites.size():
		var prop := _sites[i]
		prop.show()
		var state := _station_state(i)
		if state != _site_states[i]:
			_site_states[i] = state
			prop.queue_redraw()


func _station_state(i: int) -> int:
	var job := _site_jobs[i]
	match job.kind:
		JobDef.Kind.BOX: return int(m.box_opened_by >= 0)
		JobDef.Kind.TALISMAN:
			if job.house >= 0 and job.house < m.talisman.size():
				return m.talisman[job.house]
	return 0 if i < m.job_left.size() and m.job_left[i] > 0 else 1


func _paint_station(canvas: CanvasItem, i: int) -> void:
	if i >= _site_jobs.size() or canvas.is_queued_for_deletion():
		return
	var job := _site_jobs[i]
	var state := _site_states[i]
	var key := key_for(job.kind)
	var atlas := PhotoArt.resource_station_atlas()
	var use_atlas := atlas != null
	if job.kind == JobDef.Kind.TALISMAN and state < 2:
		use_atlas = false
	if job.kind == JobDef.Kind.BOX and state <= 0:
		use_atlas = false
	var tex: Texture2D
	var source := Rect2()
	if use_atlas:
		source = PhotoArt.resource_station_rect_for(key)
		tex = atlas
	else:
		if job.kind == JobDef.Kind.TALISMAN:
			key = "ward_broken" if state <= 0 else "ward_cracked"
		elif job.kind == JobDef.Kind.BOX:
			key = "chest"
		if not _station_art.has(key):
			_station_art[key] = load(STATION_DIR + key + ".png") as Texture2D
		tex = _station_art[key]
	if tex == null:
		return
	var p := station_anchor(job)
	var height := station_height(job)
	var source_size := source.size if use_atlas else tex.get_size()
	if not use_atlas:
		source = Rect2(Vector2.ZERO, source_size)
	var art_size := source_size * (height / source_size.y)
	Art.shape(canvas, Art.ellipse(p, Vector2(art_size.x * 0.54, 4.3), 14), Color(0.025, 0.022, 0.02, 0.42), Color.TRANSPARENT, 0.0)
	var tint := Color.WHITE if state <= 0 or job.kind == JobDef.Kind.TALISMAN else Color(0.85, 0.83, 0.80)
	canvas.draw_texture_rect_region(tex, Rect2(p - Vector2(art_size.x * 0.5, art_size.y), art_size), source, tint)
	if job.kind == JobDef.Kind.WATER:
		var bench_size := WATER_BENCH.get_size() * (WATER_BENCH_HEIGHT / WATER_BENCH.get_height())
		var foot := p + WATER_BENCH_OFFSET
		canvas.draw_texture_rect(WATER_BENCH, Rect2(foot - Vector2(bench_size.x * 0.5, bench_size.y), bench_size), false)


static func station_height(job: JobDef) -> float:
	match job.kind:
		# Реквизит сопоставлен с ростом фигуры (88 единиц): ведро на подставке
		# и поленница остаются ниже пояса взрослого, а не спорят с персонажем по масштабу.
		JobDef.Kind.WATER: return 42.0
		JobDef.Kind.WOOD: return 38.0
		JobDef.Kind.LAMP: return 58.0
		JobDef.Kind.FISH: return 26.0
		JobDef.Kind.TALISMAN: return 52.0
		JobDef.Kind.BOX: return 58.0
	return 54.0


static func draw_job_icon(canvas: CanvasItem, kind: JobDef.Kind, center: Vector2, dim: bool = false) -> void:
	PhotoArt.draw_icon(canvas, key_for(kind), center, JOB_ICON_EXTENT,
		Color(0.82, 0.79, 0.74, 0.82) if dim else Color(1.30, 1.23, 1.12))
