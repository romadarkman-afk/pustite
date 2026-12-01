class_name CandleToggle
extends Button
## TASK-073: свеча в шапке двери. Тап меняет огонь по кругу: обычный, выше, ниже.
## Размер язычка света и яркость меняются вместе с огнём в комнате.

const LEVEL_SCALE: Array[float] = [0.65, 1.0, 1.4]

var level := 0:
	set(v):
		level = clampi(v, -1, 1)
		queue_redraw()
var _time := 0.0


func _init() -> void:
	theme_type_variation = &"Ghost"
	custom_minimum_size = Vector2(ThemeFactory.TOUCH, ThemeFactory.TOUCH)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	draw.connect(_paint)


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _paint() -> void:
	var c := Vector2(size.x * 0.5, size.y * 0.50)
	var k: float = LEVEL_SCALE[level + 1]
	var wav := sin(_time * 8.1) * 0.10 + sin(_time * 13.7) * 0.06
	var radius := 11.0 + 8.0 * k
	Art.glow(self, c + Vector2(0.0, -10.0), radius, Color(1.0, 0.66, 0.25, 0.15 + 0.22 * k + wav * 0.12))
	PhotoArt.draw_icon(self, "candle", c, 41.0 + k * 8.0, Color(1.03 + k * 0.22, 0.91 + k * 0.19, 0.86 + k * 0.09))
