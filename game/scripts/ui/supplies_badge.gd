class_name SuppliesBadge
extends Control
## Капсула дневных запасов: выполненные дела с водой, дровами, маслом и рыбой.
## Кнопка рядом показывает, как каждый припас влияет на ночь и настроение жителей.
## Кнопка справа отвечает за пояснение, сама шкала показывает ход работы.

var done: int = 0
var total: int = 0
var _font: Font
var _bump := 0.0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeFactory.font_bold()
	custom_minimum_size = Vector2(168, 48)
	size = custom_minimum_size


func set_value(d: int, t: int) -> void:
	var grew := d > done
	done = d
	total = t
	if grew and not Juice.instant:
		_bump = 1.0
	queue_redraw()


func text() -> String:
	return L.t("supplies", {"a": done, "b": total})


func _process(delta: float) -> void:
	if _bump > 0.0:
		_bump = maxf(0.0, _bump - delta * 2.5)
		queue_redraw()


func _draw() -> void:
	var s := 1.0 + 0.06 * _bump
	var r := Rect2(Vector2.ZERO, size)
	draw_set_transform(r.get_center() * (1.0 - s), 0.0, Vector2(s, s))
	PhotoArt.panel(self, r)
	# Значок и подпись сохраняют пропорции на узком экране.
	var c := Vector2(23, r.size.y * 0.5)
	var f := float(done) / float(total) if total > 0 else 0.0
	PhotoArt.draw_icon(self, "supplies", c, 31.5, Color(0.82, 0.80, 0.78).lerp(Color(1.2, 1.13, 0.98), f))
	var fs := maxi(12, roundi(16.0 * ThemeFactory.text_scale))
	var label := text()
	var max_text_width := r.size.x - 52.0
	while fs > 12 and _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x > max_text_width:
		fs -= 1
	draw_string(_font, Vector2(42, 22), label, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, ThemeFactory.BONE)
	var bar := Rect2(42, 29, r.size.x - 55, 6)
	Art.shape(self, Art.rrect(bar, 3.5), Color(1, 1, 1, 0.14), Color(0, 0, 0, 0), 0.0)
	if f > 0.0:
		Art.shape(self, Art.rrect(Rect2(bar.position, Vector2(maxf(7.0, bar.size.x * f), bar.size.y)), 3.5), ThemeFactory.LAMP, Color(0, 0, 0, 0), 0.0)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
