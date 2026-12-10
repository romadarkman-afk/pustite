class_name Bubbles
extends Control
## Реплики пузырями над головами говорящих — в экранных координатах, чтобы текст
## был одного читаемого размера на любом телефоне. Пузыри не налезают друг на друга:
## новый поднимается над старыми, а если места в поле нет — уходит самый старый.

const FONT_SIZE := 13        ## компактнее, но учитывает настройку масштаба текста
const NAME_SIZE := 10
const PAD := Vector2(9, 6)
const MAX_ON_SCREEN := 2
const PREVIEW_LINES := 2
const BREAK_FLAGS := TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
const GAP := 6.0
const MAX_SHARE := 0.15     ## длинная реплика расширяется, чтобы занимать меньше высоты
const WIDE_SHARE := 0.68     ## ограничивает площадь карты под пузырями
const MAX_SPEAKER_GAP := 64.0 ## максимальное расстояние от хвостика до говорящего, экранные px
const STACK_SPEAKER_GAP := 84.0 ## запас только для второго окна в тесной сцене
const LAYOUT_STEP := 12.0
const FADE_IN := 0.18
const FADE_OUT := 0.2

class Bubble:
	var who: String
	var text: String          ## короткая видимая часть
	var full_text: String     ## полная реплика для чтения
	var entry: ChatLine       ## исходная строка журнала
	var mine: bool
	var rect: Rect2
	var anchor: Vector2
	var offset: Vector2 ## исходный отступ от головы; ограничение поля не накапливает дрейф
	var tail_x: float
	var age: float = 0.0
	var life: float = 4.0
	var alpha: float = 0.0
	var dying: bool = false
	var order: int = 0
	var text_w: float = 0.0
	var fig: Node2D            ## кто говорит: пузырь едет за ним и за камерой
	var fsize: int = FONT_SIZE ## размер текста на момент реплики
	var nsize: int = NAME_SIZE
	var speaker_gap_limit := 64.0

var field: Rect2 = Rect2()
var bubbles: Array[Bubble] = []
var _font: Font
var _order := 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeFactory.font_bold()


func clear() -> void:
	bubbles.clear()
	queue_redraw()


func alive() -> Array[Bubble]:
	var out: Array[Bubble] = []
	for b: Bubble in bubbles:
		if not b.dying:
			out.append(b)
	return out


## Новая реплика. head — точка над головой говорящего в координатах экрана.
func say(who: String, text: String, head: Vector2, mine: bool, fig: Node2D = null, entry: ChatLine = null) -> Bubble:
	if field.size.x <= 0.0:
		return null
	for b: Bubble in bubbles:
		if b.who == who and not b.dying:
			_kill(b)
	var fsz := ThemeFactory.fs(FONT_SIZE)
	var nsz := ThemeFactory.fs(NAME_SIZE)
	var speaker_gap_limit := MAX_SPEAKER_GAP
	var maxw := minf(240.0 * ThemeFactory.text_scale, field.size.x * minf(0.52, 0.44 * ThemeFactory.text_scale))
	var inner := maxf(1.0, maxw - PAD.x * 2.0)
	# На карте показываем до двух строк; целая реплика остаётся в журнале и открывается по нажатию.
	var preview := _preview(text, inner, fsz)
	var ts := _font.get_multiline_string_size(preview, HORIZONTAL_ALIGNMENT_LEFT, inner, fsz, -1, BREAK_FLAGS)
	var nw := _font.get_string_size(who, HORIZONTAL_ALIGNMENT_LEFT, -1, nsz).x
	var w := minf(field.size.x - 8.0, ceilf(maxf(ts.x, nw)) + PAD.x * 2.0)
	var h := ceilf(ts.y) + nsz + 4.0 + PAD.y * 2.0
	var bubble_size := Vector2(w, h)
	var r := _place_near_speaker(head, bubble_size, fig, null, false)
	if not r.has_area():
		# Если полное окно не помещается между жителями и метками, сначала
		# пробуем короткую однострочную реплику. Полный текст остаётся в журнале.
		# В тесном месте оставляем одну короткую строку. Весь текст уже сохранён
		# в журнале; узкое окно даёт соседнему говорящему шанс остаться на экране.
		var compact_w := maxf(nw + PAD.x * 2.0, minf(w, maxf(104.0, field.size.x * 0.16)))
		inner = maxf(1.0, compact_w - PAD.x * 2.0)
		preview = _preview(text, inner, fsz, 1)
		ts = _font.get_multiline_string_size(preview, HORIZONTAL_ALIGNMENT_LEFT, inner, fsz, -1, BREAK_FLAGS)
		w = minf(field.size.x - 8.0, ceilf(maxf(ts.x, nw)) + PAD.x * 2.0)
		h = ceilf(ts.y) + nsz + 4.0 + PAD.y * 2.0
		bubble_size = Vector2(w, h)
		r = _place_near_speaker(head, bubble_size, fig, null, false)
	if not r.has_area():
		# В тесной сцене поднимаем старую реплику на одну ступень. Это сохраняет
		# обе реплики, когда их говорящие стоят рядом и обычные позиции совпали.
		for prior: Bubble in alive():
			var original_offset := prior.offset
			var original_rect := prior.rect
			for delta: Vector2 in [Vector2(-32, 0), Vector2(32, 0), Vector2(-52, -12), Vector2(52, -12), Vector2(-48, 16), Vector2(48, 16), Vector2(0, -16)]:
				prior.offset = original_offset + delta
				var shifted := _place_near_speaker(prior.anchor, prior.rect.size, prior.fig, prior, false)
				if not shifted.has_area():
					continue
				prior.rect = shifted
				prior.offset = shifted.position - prior.anchor
				r = _place_near_speaker(head, bubble_size, fig, null, false)
				if r.has_area():
					queue_redraw()
					break
				prior.offset = original_offset
				prior.rect = original_rect
			if r.has_area():
				break
	if not r.has_area() and not alive().is_empty():
		# Сохраняем обе соседние реплики, если места для них нет в обычном радиусе.
		# Дополнительный отступ используется только для нового окна в этой тесной сцене.
		var stacked := _place_near_speaker(head, bubble_size, fig, null, false, false, STACK_SPEAKER_GAP)
		if stacked.has_area():
			r = stacked
			speaker_gap_limit = STACK_SPEAKER_GAP
	while not r.has_area() and not alive().is_empty():
		_kill(_oldest())
		r = _place_near_speaker(head, bubble_size, fig, null, false)
		speaker_gap_limit = MAX_SPEAKER_GAP
	if not r.has_area():
		# Последняя попытка держит реплику рядом с говорящим, если свободное
		# место заняли карточка дела, подпись или фигура. Карточка дела после
		# появления реплики пересчитает своё положение; расстояние до говорящего
		# и границы поля всё равно проверяются.
		r = _place_near_speaker(head, bubble_size, fig, null, true, true)
	if not r.has_area():
		queue_redraw()
		return null
	var hit := _first_overlap(r)
	while hit != null:
		_kill(hit)
		r = _place_near_speaker(head, bubble_size, fig, null, false)
		if not r.has_area():
			queue_redraw()
			return null
		hit = _first_overlap(r)
	var b := Bubble.new()
	b.who = who
	b.text = preview
	b.full_text = text
	b.entry = entry
	b.mine = mine
	b.rect = r
	b.anchor = head
	b.offset = r.position - head
	b.tail_x = clampf(head.x, r.position.x + 14.0, r.end.x - 14.0)
	b.life = clampf(1.8 + 0.045 * text.length(), 2.6, 5.2)
	b.text_w = inner
	b.fsize = fsz
	b.nsize = nsz
	b.fig = fig
	b.speaker_gap_limit = speaker_gap_limit
	_order += 1
	b.order = _order
	bubbles.append(b)
	if Nav.village != null and Nav.village.jobs_layer != null:
		Nav.village.jobs_layer.invalidate_markers()
	while alive().size() > MAX_ON_SCREEN:
		_kill(_oldest())
	queue_redraw()
	return b


## Подбирает границу по реальной ширине шрифта, учитывая переносы и крупный текст.
func _preview(text: String, width: float, font_size: int, max_lines: int = PREVIEW_LINES) -> String:
	var full := _font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, -1, BREAK_FLAGS)
	var line_limit := _font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, max_lines, BREAK_FLAGS)
	if full.y <= line_limit.y + 0.5 and full.x <= width + 0.5:
		return text
	var low := 0
	var high := text.length()
	while low < high:
		var middle: int = (low + high + 1) >> 1
		var sample := text.substr(0, middle).strip_edges() + "…"
		var measured := _font.get_multiline_string_size(sample, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, -1, BREAK_FLAGS)
		if measured.y <= line_limit.y + 0.5 and measured.x <= width + 0.5:
			low = middle
		else:
			high = middle - 1
	var shown := text.substr(0, low).strip_edges()
	var boundary := maxi(shown.rfind(" "), shown.rfind("\n"))
	if boundary > 0 and shown.length() - boundary <= 10:
		shown = shown.left(boundary).strip_edges()
	return shown + "…"


## Выбираем ближайшее свободное место у говорящего; имя, фигуры и дела остаются видны.
func _place_near_speaker(head: Vector2, bubble_size: Vector2, speaker: Node2D,
		moving: Bubble = null, allow_overlaps: bool = false, ignore_jobs: bool = false,
		max_speaker_gap: float = MAX_SPEAKER_GAP) -> Rect2:
	var w := bubble_size.x
	var h := bubble_size.y
	var safe := Rect2(field.position + Vector2(4.0, 2.0), field.size - Vector2(8.0, 6.0))
	var preferred := head + Vector2(-w * 0.5, -h - 12.0)
	var offsets: Array[Vector2] = [
		Vector2(-w * 0.5, -h - 10.0),
		Vector2(-w - 14.0, -h - 10.0),
		Vector2(14.0, -h - 10.0),
		Vector2(-w * 0.5, -h - 28.0),
		Vector2(-w * 0.5, -h - 46.0),
		Vector2(-w * 0.72, -h - 10.0),
		Vector2(-w * 0.28, -h - 10.0),
		Vector2(-w * 0.5, -h - 68.0),
		Vector2(-w - 14.0, -h - 42.0),
		Vector2(14.0, -h - 42.0)
	]
	var candidates: Array[Vector2] = []
	if moving != null:
		candidates.append(head + moving.offset)
	for offset: Vector2 in offsets:
		candidates.append(head + offset)
	var near_candidate_count := candidates.size()
	# Вокруг головы проверяем всю ближайшую свободную область, а не только десять
	# заранее выбранных положений. Особенно помогает, когда рядом лежат карточки дел.
	var min_x := maxf(safe.position.x, head.x - w - max_speaker_gap)
	var max_x := minf(safe.end.x - w, head.x + max_speaker_gap)
	var min_y := maxf(safe.position.y, head.y - h - max_speaker_gap)
	var max_y := minf(safe.end.y - h, head.y - h - 4.0)
	var y := min_y
	while y <= max_y:
		var x := min_x
		while x <= max_x:
			candidates.append(Vector2(x, y))
			x += LAYOUT_STEP
		y += LAYOUT_STEP
	var obstacles := _scene_obstacles(speaker, ignore_jobs)
	var other_bubbles: Array[Rect2] = []
	for other: Bubble in bubbles:
		if other != moving and not other.dying and _speaker_on_field(other):
			other_bubbles.append(other.rect.grow(GAP))
	var best_clear := Rect2()
	var best_clear_cost := INF
	var best_fallback := Rect2()
	var best_fallback_cost := INF
	for candidate_index in candidates.size():
		var candidate: Vector2 = candidates[candidate_index]
		var pos := candidate
		pos.x = clampf(pos.x, safe.position.x, safe.end.x - w)
		pos.y = clampf(pos.y, safe.position.y, maxf(safe.position.y, safe.end.y - h))
		var rect := Rect2(pos, bubble_size)
		if rect.end.y > head.y:
			continue
		var nearest := Vector2(clampf(head.x, rect.position.x, rect.end.x), clampf(head.y, rect.position.y, rect.end.y))
		var speaker_gap := nearest.distance_to(head)
		if speaker_gap > max_speaker_gap or rect.grow(8.0).has_point(head):
			continue
		var blocked := false
		var blocker_penalty := 0.0
		for blocker: Rect2 in obstacles:
			if rect.intersects(blocker):
				blocked = true
				blocker_penalty += 100000.0 + rect.intersection(blocker).get_area() * 5.0
		for prior: Rect2 in other_bubbles:
			if rect.intersects(prior):
				blocked = true
				blocker_penalty += 100000.0 + rect.intersection(prior).get_area() * 5.0
		var cost := pos.distance_to(preferred) + speaker_gap * 2.0 + blocker_penalty
		if blocked:
			if cost < best_fallback_cost:
				best_fallback_cost = cost
				best_fallback = rect
			continue
		if cost < best_clear_cost:
			best_clear_cost = cost
			best_clear = rect
			if candidate_index < near_candidate_count:
				return rect
	if best_clear.has_area():
		return best_clear
	# У верхнего края поля над головой может не хватить места для карточки.
	# В таком случае ставим её сбоку, сохраняя зазор от говорящего и остальных фигур.
	var side_clear := Rect2()
	var side_clear_cost := INF
	var side_fallback := Rect2()
	var side_fallback_cost := INF
	for x: float in [head.x - w - 12.0, head.x + 12.0]:
		# Боковой вариант всё равно держим выше головы, чтобы хвостик не
		# проходил через персонажа и пузырь не закрывал его имя.
		for y_offset: float in [-h - 8.0, -h - 28.0]:
			var pos := Vector2(x, head.y + y_offset)
			pos.x = clampf(pos.x, safe.position.x, safe.end.x - w)
			pos.y = clampf(pos.y, safe.position.y, safe.end.y - h)
			var rect := Rect2(pos, bubble_size)
			var nearest := Vector2(clampf(head.x, rect.position.x, rect.end.x), clampf(head.y, rect.position.y, rect.end.y))
			if nearest.distance_to(head) > max_speaker_gap or rect.grow(8.0).has_point(head):
				continue
			var overlap_cost := 0.0
			for blocker: Rect2 in obstacles:
				if rect.intersects(blocker):
					overlap_cost += 100000.0 + rect.intersection(blocker).get_area() * 5.0
			for prior: Rect2 in other_bubbles:
				if rect.intersects(prior):
					overlap_cost += 100000.0 + rect.intersection(prior).get_area() * 5.0
			var cost := pos.distance_to(preferred) + nearest.distance_to(head) * 2.0
			if overlap_cost == 0.0 and cost < side_clear_cost:
				side_clear_cost = cost
				side_clear = rect
			var fallback_cost := cost + overlap_cost
			if fallback_cost < side_fallback_cost:
				side_fallback_cost = fallback_cost
				side_fallback = rect
	if side_clear.has_area():
		return side_clear
	if allow_overlaps and side_fallback.has_area():
		return side_fallback
	return best_fallback if allow_overlaps else Rect2()


func _scene_obstacles(speaker: Node2D, ignore_jobs: bool = false) -> Array[Rect2]:
	var out: Array[Rect2] = []
	if Nav.village == null:
		return out
	var view := Nav.village
	if view.crowd != null:
		for figure: VillagerFigure in view.crowd.figures.values():
			if not is_instance_valid(figure) or not figure.is_visible_in_tree():
				continue
			var body := figure.body_rect_global()
			var label := figure.label_rect_global()
			if field.intersects(body):
				out.append(body.grow(4.0))
			if figure.map_show_name and field.intersects(label):
				out.append(label.grow(4.0))
		for npc: Npc in view.crowd.npcs.values():
			if not is_instance_valid(npc) or not npc.is_visible_in_tree():
				continue
			var body := npc.body_rect_global()
			var label := npc.label_rect_global()
			if field.intersects(body):
				out.append(body.grow(4.0))
			if npc.label_visible and field.intersects(label):
				out.append(label.grow(4.0))
	if speaker is VillagerFigure:
		var own := (speaker as VillagerFigure).body_rect_global()
		if field.intersects(own):
			out.append(own.grow(4.0))
	var current_screen: Variant = Nav.host.current if Nav.host != null else null
	if current_screen is DayScreen:
		var day_screen := current_screen as DayScreen
		if is_instance_valid(day_screen.hint) and day_screen.hint.is_visible_in_tree():
			out.append(day_screen.hint.get_global_rect().grow(6.0))
	# Названия домов должны оставаться читаемыми, когда рядом говорят жители.
	# Иначе окно реплики закрывает табличку и выглядит оторванным от сцены.
	for i in range(view.open_count):
		var house_label := view.shelter_label_rect_global(i)
		if view.show_shelter_marker(i) and field.intersects(house_label):
			out.append(house_label.grow(6.0))
	if not ignore_jobs and view.jobs_layer != null and view.jobs_layer.visible and view.jobs_layer.m != null:
		for i in range(view.jobs_layer.m.jobs.size()):
			var marker := view.jobs_layer.sign_rect_global(i)
			if field.intersects(marker):
				out.append(marker.grow(8.0))
	return out


func _speaker_on_field(b: Bubble) -> bool:
	if is_instance_valid(b.fig) and b.fig is VillagerFigure:
		var figure := b.fig as VillagerFigure
		# Проверяем голову с тем же запасом, что и раскладка окна. Иначе пузырь
		# исчезал сразу после выхода тела за край, хотя указатель уже умеет вести
		# от окна к краю экрана и показывать направление на говорящего.
		var head := figure.head_global()
		return figure.is_visible_in_tree() and field.grow(b.speaker_gap_limit + 4.0).has_point(head)
	return not is_instance_valid(b.fig) or field.grow(10.0).has_point(b.anchor)


## Экранные координаты совпадают с координатами поля в Nav.
func bubble_at(point: Vector2) -> Bubble:
	for i in range(bubbles.size() - 1, -1, -1):
		var bubble := bubbles[i]
		if not bubble.dying and bubble.rect.has_point(point) and _speaker_on_field(bubble):
			return bubble
	return null


## Переставляет пузырь за говорящим и наезжает на соседа — встать над ним.
## Если сверху места нет, гаснет более старый пузырь: реплика остаётся над говорящим.
func _unstack(b: Bubble) -> void:
	var moved := _place_near_speaker(b.anchor, b.rect.size, b.fig, b, false, false, b.speaker_gap_limit)
	if not moved.has_area():
		moved = _place_near_speaker(b.anchor, b.rect.size, b.fig, b, true, true, b.speaker_gap_limit)
	if not moved.has_area():
		_kill(b)
		return
	var hit := _first_overlap(moved, b)
	while hit != null:
		if hit.order < b.order:
			_kill(hit)
		else:
			_kill(b)
			return
		moved = _place_near_speaker(b.anchor, b.rect.size, b.fig, b, false, false, b.speaker_gap_limit)
		if not moved.has_area():
			_kill(b)
			return
		hit = _first_overlap(moved, b)
	b.rect = moved
	b.offset = b.rect.position - b.anchor
	b.tail_x = clampf(b.anchor.x, b.rect.position.x + 14.0, b.rect.end.x - 14.0)
func _first_overlap(r: Rect2, ignored: Bubble = null) -> Bubble:
	for b: Bubble in bubbles:
		if b != ignored and not b.dying and b.rect.grow(GAP * 0.5).intersects(r.grow(GAP * 0.5)):
			return b
	return null


## Если движущийся житель попал в тесное место, сокращаем только экранный анонс.
## Полная реплика остаётся в журнале и открывается по нажатию на окно.
func _compact_near_speaker(b: Bubble, head: Vector2) -> bool:
	if b == null or _font == null:
		return false
	var name_width := _font.get_string_size(b.who, HORIZONTAL_ALIGNMENT_LEFT, -1, b.nsize).x
	var compact_width := maxf(name_width + PAD.x * 2.0,
		minf(b.rect.size.x, maxf(104.0, field.size.x * 0.16)))
	var inner := maxf(1.0, compact_width - PAD.x * 2.0)
	var preview := _preview(b.full_text, inner, b.fsize, 1)
	var measured := _font.get_multiline_string_size(preview, HORIZONTAL_ALIGNMENT_LEFT, inner, b.fsize, -1, BREAK_FLAGS)
	var width := minf(field.size.x - 8.0, ceilf(maxf(measured.x, name_width)) + PAD.x * 2.0)
	var height := ceilf(measured.y) + b.nsize + 4.0 + PAD.y * 2.0
	var compact_rect := _place_near_speaker(head, Vector2(width, height), b.fig, b, false, false, b.speaker_gap_limit)
	if not compact_rect.has_area():
		return false
	b.text = preview
	b.text_w = inner
	b.rect = compact_rect
	b.anchor = head
	b.offset = compact_rect.position - head
	b.tail_x = clampf(head.x, compact_rect.position.x + 14.0, compact_rect.end.x - 14.0)
	return true


func _oldest() -> Bubble:
	var best: Bubble = null
	for b: Bubble in bubbles:
		if not b.dying and (best == null or b.order < best.order):
			best = b
	return best


func _kill(b: Bubble) -> void:
	if b != null:
		b.dying = true
		queue_redraw()


## Время идёт — пузыри появляются, живут и гаснут. Самотесты зовут напрямую.
func tick(delta: float) -> void:
	if bubbles.is_empty():
		return
	var changed := false
	for b: Bubble in bubbles:
		if b.fig != null and is_instance_valid(b.fig) and b.fig.has_method("head_global"):
			var h: Vector2 = b.fig.head_global()
			if h.distance_squared_to(b.anchor) > 0.01:
				b.anchor = h
				# Положение пересчитывается от головы и исходного отступа.
				# Clamp больше не сдвигает пузырь навсегда к краю экрана.
				var moved := _place_near_speaker(h, b.rect.size, b.fig, b, false, false, b.speaker_gap_limit)
				if not moved.has_area():
					if _compact_near_speaker(b, h):
						moved = b.rect
					else:
						moved = _place_near_speaker(h, b.rect.size, b.fig, b, true, true, b.speaker_gap_limit)
						if not moved.has_area():
							_kill(b)
							continue
				b.rect = moved
				_unstack(b)
				b.tail_x = clampf(h.x, b.rect.position.x + 14.0, b.rect.end.x - 14.0)
				changed = true
	for b: Bubble in bubbles:
		b.age += delta
		if not b.dying and b.age >= b.life:
			b.dying = true
		var target := 0.0 if b.dying else 1.0
		var step := delta / (FADE_OUT if b.dying else FADE_IN)
		var na := move_toward(b.alpha, target, step)
		if na != b.alpha:
			b.alpha = na
			changed = true
	var before := bubbles.size()
	bubbles = bubbles.filter(func(b: Bubble) -> bool: return not (b.dying and b.alpha <= 0.0))
	if changed or bubbles.size() != before:
		queue_redraw()


func _process(delta: float) -> void:
	tick(delta)


func _draw() -> void:
	for b: Bubble in bubbles:
		if b.alpha <= 0.0 or not _speaker_on_field(b):
			continue
		var bg := ThemeFactory.MINE if b.mine else ThemeFactory.PANEL_2
		var edge := ThemeFactory.LAMP_D if b.mine else ThemeFactory.EDGE
		var r := b.rect
		var point := b.anchor
		var on_screen := Vector2(
			clampf(point.x, field.position.x, field.end.x),
			clampf(point.y, field.position.y, field.end.y)
		)
		if not r.has_point(on_screen):
			var dx := r.position.x - on_screen.x if on_screen.x < r.position.x else (on_screen.x - r.end.x if on_screen.x > r.end.x else 0.0)
			var dy := r.position.y - on_screen.y if on_screen.y < r.position.y else (on_screen.y - r.end.y if on_screen.y > r.end.y else 0.0)
			var tip := Vector2.ZERO
			var base_a := Vector2.ZERO
			var base_b := Vector2.ZERO
			if absf(dy) >= absf(dx):
				var tx := clampf(on_screen.x, r.position.x + 14.0, r.end.x - 14.0)
				if on_screen.y >= r.end.y:
					tip = Vector2(tx, r.end.y + 8.0)
					base_a = Vector2(tx - 6.0, r.end.y - 1.0)
					base_b = Vector2(tx + 6.0, r.end.y - 1.0)
				else:
					tip = Vector2(tx, r.position.y - 8.0)
					base_a = Vector2(tx - 6.0, r.position.y + 1.0)
					base_b = Vector2(tx + 6.0, r.position.y + 1.0)
			else:
				var ty := clampf(on_screen.y, r.position.y + 10.0, r.end.y - 10.0)
				if on_screen.x >= r.end.x:
					tip = Vector2(r.end.x + 8.0, ty)
					base_a = Vector2(r.end.x - 1.0, ty - 6.0)
					base_b = Vector2(r.end.x - 1.0, ty + 6.0)
				else:
					tip = Vector2(r.position.x - 8.0, ty)
					base_a = Vector2(r.position.x + 1.0, ty - 6.0)
					base_b = Vector2(r.position.x + 1.0, ty + 6.0)
			var link_end := on_screen if point.distance_squared_to(on_screen) > 0.01 else point
			draw_colored_polygon(PackedVector2Array([base_a, base_b, tip]), Color(bg, 0.72 * b.alpha))
			draw_line(tip, link_end, Color(edge.lightened(0.18), 0.84 * b.alpha), 2.0, true)
		if point.x < field.position.x or point.x > field.end.x:
			var left := point.x < field.position.x
			var ax := r.position.x - 2.0 if left else r.end.x + 2.0
			var ay := clampf(on_screen.y, r.position.y + 8.0, r.end.y - 8.0)
			var direction := -1.0 if left else 1.0
			draw_colored_polygon(PackedVector2Array([Vector2(ax, ay - 7.0), Vector2(ax, ay + 7.0), Vector2(ax + direction * 9.0, ay)]), Color(edge, b.alpha))
	for b: Bubble in bubbles:
		var a := b.alpha
		if a <= 0.0 or not _speaker_on_field(b):
			continue
		var s := 0.9 + 0.1 * a
		var c := b.rect.get_center()
		draw_set_transform(c - c * s, 0.0, Vector2(s, s))
		var shade := Color(1.20, 1.04, 0.88) if b.mine else Color(0.97, 0.94, 0.92)
		shade.a = roundf(a * 16.0) / 16.0
		PhotoArt.panel(self, b.rect, &"leather", shade)
		var x := b.rect.position.x + PAD.x
		var y := b.rect.position.y + PAD.y
		draw_string(_font, Vector2(x, y + _font.get_ascent(b.nsize)), b.who, HORIZONTAL_ALIGNMENT_LEFT, -1, b.nsize,
			Color(ThemeFactory.LAMP if b.mine else ThemeFactory.LAMP_D, a))
		draw_multiline_string(_font, Vector2(x, y + b.nsize + 4.0 + _font.get_ascent(b.fsize)), b.text,
			HORIZONTAL_ALIGNMENT_LEFT, b.text_w, b.fsize, -1, Color(ThemeFactory.BONE, a), BREAK_FLAGS)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
