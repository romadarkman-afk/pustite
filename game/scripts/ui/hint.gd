class_name Hint
extends Control
## Подсказка новичку: карточка со стрелкой к месту действия. Касания не перехватывает —
## игрок делает то, о чём она говорит, и она исчезает.
## Без контейнеров и без Label: фон и текст рисуются сами, тем же способом, каким
## считается их размер. Контейнер и Label с переносом считали высоту при нулевой
## ширине и раздувались на два экрана.

const PAD := Vector2(12, 8)
const ARROW := 12.0

const FONT_SIZE := 16

var text: String = ""
var card_rect: Rect2 = Rect2()
var _font: Font
var _text_size := Vector2.ZERO
var _arrow_up := true
var _arrow_x := 0.0
var _t := 0.0


func setup(t: String) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	text = t
	_font = ThemeFactory.font(700)
	if not Juice.instant:
		modulate.a = 0.0
		Juice.tween().tween_property(self, "modulate:a", 1.0, 0.35)


## Встать над прямоугольником target (координаты родителя) или под ним, стрелкой к нему.
func place(target: Rect2, width: float, below: bool, bounds := Rect2()) -> void:
	var host := get_parent() as Control
	if host == null or width <= 0.0:
		return
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		bounds = Rect2(Vector2.ZERO, host.size)
	var side := minf(12.0, maxf(4.0, (bounds.size.x - 120.0) * 0.5))
	var card_w := minf(width, maxf(0.0, bounds.size.x - side * 2.0))
	if card_w <= 0.0:
		return
	var inner := card_w - PAD.x * 2.0
	_text_size = _font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, inner, ThemeFactory.fs(FONT_SIZE))
	var h := ceilf(_text_size.y) + PAD.y * 2.0
	var total_h := h + ARROW
	var safe_top := bounds.position.y + 8.0
	var safe_bottom := bounds.end.y - 8.0
	var hud := host.get("field_hud_panel") as Control
	if hud != null and hud.is_visible_in_tree():
		var hud_top := hud.global_position.y - host.global_position.y
		safe_bottom = minf(safe_bottom, hud_top - 10.0)
	else:
		var footer := host.get("footer") as Control
		if footer != null and footer.is_visible_in_tree():
			var footer_top := footer.global_position.y - host.global_position.y
			safe_bottom = minf(safe_bottom, footer_top - 10.0)
	var target_point := Vector2(
		clampf(target.get_center().x, bounds.position.x + side, bounds.end.x - side),
		clampf(target.get_center().y, bounds.position.y + 8.0, bounds.end.y - 8.0)
	)
	var x := clampf(target_point.x - card_w * 0.5, bounds.position.x + side, maxf(bounds.position.x + side, bounds.end.x - card_w - side))
	var place_below := below
	var y := (target_point.y + ARROW) if place_below else (target_point.y - ARROW - total_h)
	if place_below and y + total_h > safe_bottom:
		place_below = false
		y = target_point.y - ARROW - total_h
	var max_y := maxf(safe_top, safe_bottom - total_h)
	y = clampf(y, safe_top, max_y)
	position = Vector2(x, y)
	size = Vector2(card_w, total_h)
	card_rect = Rect2(Vector2(0, ARROW if place_below else 0.0), Vector2(card_w, h))
	_arrow_up = place_below
	_arrow_x = clampf(target_point.x - x, 24.0, card_w - 24.0)
	queue_redraw()


func card_rect_global() -> Rect2:
	return Rect2(global_position + card_rect.position, card_rect.size)


func text_rect_global() -> Rect2:
	return Rect2(global_position + card_rect.position + PAD, _text_size)


func _process(delta: float) -> void:
	_t += delta
	queue_redraw()


func _draw() -> void:
	if card_rect.size.x <= 0.0:
		return
	PhotoArt.panel(self, card_rect, &"leather", Color(1.12, 1.01, 0.90, 0.94))
	draw_multiline_string(_font, card_rect.position + PAD + Vector2(0, _font.get_ascent(ThemeFactory.fs(FONT_SIZE))), text,
		HORIZONTAL_ALIGNMENT_LEFT, card_rect.size.x - PAD.x * 2.0, ThemeFactory.fs(FONT_SIZE), -1, ThemeFactory.BONE)
	var bob := sin(_t * 4.0) * 2.5
	var c := ThemeFactory.LAMP
	if _arrow_up:
		var top := card_rect.position.y
		draw_colored_polygon(PackedVector2Array([Vector2(_arrow_x - 10, top + 1), Vector2(_arrow_x + 10, top + 1), Vector2(_arrow_x, top - ARROW + 1 + bob)]), c)
	else:
		var bot := card_rect.end.y
		draw_colored_polygon(PackedVector2Array([Vector2(_arrow_x - 10, bot - 1), Vector2(_arrow_x + 10, bot - 1), Vector2(_arrow_x, bot + ARROW - 1 + bob)]), c)
