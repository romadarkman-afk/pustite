class_name JobLayer
extends Node2D
## Места работы: предметы на земле и подсказки с названием и остатком дел.
## Маркер привязан к координатам посёлка; касание работает по указателю и рабочей точке.

const ICON_Y := -62.0
const SIGN_H := 28.0
const COMPACT_W := 34.0
const TOUCH_SIZE := 84.0
const MARKER_REACH := 72.0
const STATION_OFFSET := Vector2(-19, 2)
const STATION_DIR := "res://assets/village/realistic/jobs/"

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


func _ready() -> void:
	_font = ThemeFactory.font_bold()


func _sign_width(title: String) -> float:
	var f := _font if _font != null else ThemeFactory.font_bold()
	var size := maxi(10, roundi(11.0 * ThemeFactory.text_scale))
	return clampf(f.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x + 41.0, 68.0, 130.0)


func _wants_caption(i: int) -> bool:
	return view.show_all_markers or i == focused_job or i == suggested_job


func focus_job(i: int) -> void:
	focused_job = i
	_focus_left = 3.6 if i >= 0 else 0.0
	invalidate_markers()


func invalidate_markers() -> void:
	_layout_frame = -1
	queue_redraw()


func _marker_title(job: JobDef) -> String:
	if job.house >= 0 and view != null and job.house < view.def.shelters.size():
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
	_actor_obstacles.clear()
	var field := view._field if view != null else Rect2()
	var safe := field.grow(-5.0)
	var obstacles: Array[Rect2] = []
	if field.has_area():
		obstacles = _screen_obstacles()
		if view.crowd != null:
			for figure: VillagerFigure in view.crowd.figures.values():
				if figure.is_visible_in_tree() and figure.at_field_edge_or_inside():
					var body_rect := figure.body_rect_global()
					var head := figure.head_global()
					var width := clampf(body_rect.size.x * 0.38, 14.0, 36.0)
					_actor_obstacles.append(Rect2(head - Vector2(width * 0.5, 2.0),
						Vector2(width, body_rect.size.y * 0.28 + 5.0)))
					if figure.map_show_name:
						_actor_obstacles.append(figure.label_rect_global().grow(1.0))
	var occupied: Array[Rect2] = []
	var offsets: Array[Vector2] = [
		Vector2(0, 19), Vector2(-35, 22), Vector2(35, 22),
		Vector2(0, -34), Vector2(-43, -28), Vector2(43, -28),
		Vector2(0, 48), Vector2(-53, 0), Vector2(53, 0)
	]
	for i in m.jobs.size():
		var job: JobDef = m.jobs[i]
		var anchor := transform * station_anchor(job)
		var full := _wants_caption(i)
		var size := Vector2(_sign_width(_marker_title(job)) if full else COMPACT_W, SIGN_H)
		if not field.has_area():
			_marker_rects.append(Rect2(anchor + Vector2(0, ICON_Y) - size * 0.5, size))
			continue
		var best := Rect2()
		var best_cost := INF
		if field.grow(12.0).has_point(anchor) and safe.size.x >= size.x and safe.size.y >= size.y:
			for offset: Vector2 in offsets:
				var minimum := safe.position + size * 0.5
				var maximum := safe.end - size * 0.5
				var center := (anchor + offset).clamp(minimum, maximum)
				if center.distance_to(anchor) > MARKER_REACH:
					continue
				var rect := Rect2(center - size * 0.5, size)
				if occupied.any(func(other: Rect2) -> bool: return rect.intersects(other)):
					continue
				var cost := center.distance_squared_to(anchor + offsets[0])
				for blocker: Rect2 in obstacles:
					if rect.intersects(blocker):
						cost += 600.0 + rect.intersection(blocker).get_area() * 5.0
				for actor: Rect2 in _actor_obstacles:
					if rect.intersects(actor):
						cost += 1050.0 + rect.intersection(actor).get_area() * 10.0
				if cost < best_cost:
					best_cost = cost
					best = rect
		_marker_rects.append(best)
		if best.has_area():
			occupied.append(best.grow(5.0))


## Постройки и их подписи не зависят от движения жителей и не раскачивают таблички.
func _screen_obstacles() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for i in range(view.open_count):
		var plaque := view.shelter_label_rect_global(i)
		if view.show_shelter_marker(i) and view._field.intersects(plaque):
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
	if view._field.intersects(screen_rect):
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
	_pops.append({"pos": icon_pos(ji) + Vector2(0, -SIGN_H * 0.5 - 8.0) * _ui_scale(), "text": text, "col": col, "t": 0.0})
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
	if _focus_left > 0.0:
		_focus_left -= delta
		if _focus_left <= 0.0:
			focus_job(-1)
	for p: Dictionary in _pops:
		p.t = float(p.t) + delta
	_pops = _pops.filter(func(p: Dictionary) -> bool: return float(p.t) < 1.4)
	queue_redraw()


func _draw() -> void:
	if view == null or m == null:
		return
	var ink := Art.INK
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
		if full:
			_draw_sign(j, c, site, left, done)
		else:
			_draw_pin(j, c, site, left, done)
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


func _draw_pin(job: JobDef, c: Vector2, site: Vector2, left: int, done: bool) -> void:
	var ui_scale := _ui_scale()
	draw_set_transform(c * (1.0 - ui_scale), 0.0, Vector2.ONE * ui_scale)
	var rect := Rect2(c - Vector2(COMPACT_W, SIGN_H) * 0.5, Vector2(COMPACT_W, SIGN_H))
	var edge := Color(ThemeFactory.LAMP_D, 0.83 if not done else 0.48)
	var sign_dir := (site - c).normalized()
	var peg := Vector2(clampf(sign_dir.x * 12.0, -8.0, 8.0), signf(sign_dir.y) * SIGN_H * 0.5)
	draw_colored_polygon(PackedVector2Array([c + peg - Vector2(3.5, 0), c + peg + Vector2(3.5, 0),
		c + peg + Vector2(sign_dir.x * 4.0, signf(sign_dir.y) * 4.0)]), edge)
	PhotoArt.panel(self, rect, &"wood", Color(0.71, 0.72, 0.73, 0.92) if done else Color(1.24, 1.14, 1.01))
	draw_job_icon(self, job.kind, c - Vector2(0, 3), done)
	var pieces := mini(4, maxi(1, job.portions))
	for n in pieces:
		var x := c.x + (n - (pieces - 1) * 0.5) * 5.4
		draw_circle(Vector2(x, rect.end.y - 4.0), 1.45, ThemeFactory.LAMP if n < left else Color("665c48"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_sign(j: JobDef, c: Vector2, _site: Vector2, left: int, done: bool) -> void:
	var ui_scale := _ui_scale()
	draw_set_transform(c * (1.0 - ui_scale), 0.0, Vector2.ONE * ui_scale)
	var width := _sign_width(_marker_title(j))
	var r := Rect2(c.x - width * 0.5, c.y - SIGN_H * 0.5, width, SIGN_H)
	var alpha := 0.68 if done else 1.0
	var edge := Color(ThemeFactory.LAMP_D, 0.76 * alpha)
	var direction := (_site - c).normalized()
	var stem := Vector2(clampf(direction.x * 26.0, -width * 0.36, width * 0.36), SIGN_H * 0.5 * (1.0 if direction.y > 0.0 else -1.0))
	var base := c + stem
	var tip := base + Vector2(direction.x * 9.0, signf(direction.y) * 7.0)
	draw_colored_polygon(PackedVector2Array([base - Vector2(5, 0), base + Vector2(5, 0), tip]), edge)
	PhotoArt.panel(self, r, &"wood", Color(1.27, 1.13, 0.94, alpha))
	draw_job_icon(self, j.kind, Vector2(r.position.x + 17.0, r.get_center().y), done)
	var text_x := r.position.x + 31.0
	var title := _marker_title(j)
	var available := width - 39.0
	var size := maxi(9, roundi(11.0 * ThemeFactory.text_scale))
	while size > 9 and _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > available:
		size -= 1
	var baseline := Vector2(text_x, r.position.y + 13.0)
	draw_string_outline(_font, baseline, title, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 2, Color(Art.INK, 0.95 * alpha))
	draw_string(_font, baseline, title, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(ThemeFactory.BONE, alpha))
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
	match job.kind:
		JobDef.Kind.TALISMAN: key = "ward"
		JobDef.Kind.BOX: key = "chest_open" if state > 0 else "chest"
	if not _station_art.has(key):
		_station_art[key] = load(STATION_DIR + key + ".png") as Texture2D
	var tex: Texture2D = _station_art[key]
	if tex == null:
		return
	var p := station_anchor(job)
	var height := 30.0
	match job.kind:
		JobDef.Kind.WATER, JobDef.Kind.TALISMAN: height = 39.0
		JobDef.Kind.WOOD: height = 42.0
		JobDef.Kind.LAMP: height = 47.0
		JobDef.Kind.BOX: height = 43.0 if state > 0 else 35.0
	var art_size := tex.get_size() * (height / tex.get_height())
	Art.shape(canvas, Art.ellipse(p, Vector2(art_size.x * 0.54, 4.3), 14), Color(0.025, 0.022, 0.02, 0.42), Color.TRANSPARENT, 0.0)
	canvas.draw_texture_rect(tex, Rect2(p - Vector2(art_size.x * 0.5, art_size.y), art_size), false,
		Color.WHITE if state <= 0 or job.kind == JobDef.Kind.TALISMAN else Color(0.85, 0.83, 0.80))


static func draw_job_icon(canvas: CanvasItem, kind: JobDef.Kind, center: Vector2, dim: bool = false) -> void:
	PhotoArt.draw_icon(canvas, key_for(kind), center, 23.0,
		Color(0.75, 0.72, 0.67, 0.75) if dim else Color(1.22, 1.16, 1.07))
