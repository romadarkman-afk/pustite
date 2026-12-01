class_name Glyph
extends Control
## Предметы из атласа для экрана ночи, осмотра, справочника и настроек.

const KINDS: PackedStringArray = ["door", "knock", "lock", "alone", "seat", "seat_on", "fang", "mimic", "people",
	"skull", "street", "street_ok", "safe", "liar", "claw", "talisman", "talisman_cracked", "talisman_broken",
	"heal", "tunnel", "pact", "fog", "moon", "quiet", "rain", "bell", "info",
	"mark_eye", "mark_pact", "mark_street", "mark_liar", "mark_death", "mark_fake", "mark_tunnel", "mark_sabotage", "book", "map", "gear"]

var kind := "door"
var col := ThemeFactory.BONE


static func make(k: String, px: float = 44.0, c: Color = ThemeFactory.BONE) -> Glyph:
	var g := Glyph.new()
	g.kind = k
	g.col = c
	g.custom_minimum_size = Vector2(px, px)
	g.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	g.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return g


## Цвет значка по смыслу: смерть и угроза — красным, спасение — тёплым светом.
static func tint(k: String) -> Color:
	match k:
		"skull", "fang", "claw", "mimic", "talisman_broken", "liar": return ThemeFactory.BLOOD
		"safe", "street_ok", "heal", "seat_on", "pact": return ThemeFactory.LAMP
	return ThemeFactory.BONE


func set_kind(k: String) -> void:
	if k != kind:
		kind = k
		queue_redraw()


func _draw() -> void:
	var side := minf(size.x, size.y)
	var center := size * 0.5
	if kind == "mark_eye":
		VillagerFigure.paint_eye(self, center, 3, side / 42.0)
		return
	var tint := Color(1.12, 1.10, 1.06, col.a)
	if col.is_equal_approx(ThemeFactory.BLOOD):
		tint = Color(1.18, 0.87, 0.82, col.a)
	elif col.is_equal_approx(ThemeFactory.LAMP):
		tint = Color(1.15, 1.08, 0.86, col.a)
	PhotoArt.draw_icon(self, kind, center, side * 0.94, tint)
