class_name PhotoArt
extends RefCounted
## Общие фактуры интерфейса и атлас предметов 1894 года.

const LOGO_PATH := "res://assets/ui/photo_logo.png"
const MENU_PATH := "res://assets/ui/photo_menu_plaque.png"
const SYMBOLS_PATH := "res://assets/ui/photo_symbols.png"
const RESOURCE_ATLAS_PATH := "res://assets/ui/resource_items_atlas.png"
const RESOURCE_STATION_ATLAS_PATH := "res://assets/ui/resource_stations_atlas.png"
const TEXTURES := {
	&"wood": "res://assets/ui/photo_nameplate.png",
	&"leather": "res://assets/ui/photo_leather.png",
}
const CELLS := {
	"water": 0, "wood": 1, "lamp": 2, "talisman": 3, "fish": 4, "box": 5,
	"mark_eye": 6, "mark_street": 7, "mark_liar": 8, "mark_death": 9,
	"mark_fake": 10, "mark_sabotage": 11, "mark_tunnel": 12, "mark_pact": 13,
	"keyhole": 14, "info": 15, "map": 16, "book": 17, "gear": 18, "bell": 19,
	"door": 20, "knock": 21, "lock": 22, "candle": 23, "safe": 24, "heal": 25,
	"claw": 26, "moon": 27, "skull": 28, "fang": 29, "rain": 30, "mimic": 31,
	"alone": 32, "seat": 33, "seat_on": 34, "people": 35, "street": 36,
	"street_ok": 37, "fog": 38, "quiet": 39, "supplies": 40,
	"talisman_cracked": 41, "talisman_broken": 42, "box_open": 43,
	"liar": 8, "tunnel": 12, "pact": 13,
}
const CELL_SIZE := Vector2(96.0, 96.0)
const ATLAS_COLUMNS := 4
const RESOURCE_CELL_SIZE := Vector2(512.0, 512.0)
const RESOURCE_ATLAS_COLUMNS := 3
const RESOURCE_CELLS := {"water": 0, "wood": 1, "lamp": 2, "fish": 3, "talisman": 4}
const RESOURCE_STATION_CELLS := {"water": 0, "wood": 1, "lamp": 2, "fish": 3, "talisman": 4, "box": 5}

static var _symbols: Texture2D
static var _resources: Texture2D
static var _resource_stations: Texture2D
static var _textures: Dictionary = {}
static var _canvas_plates: Dictionary = {}


static func rect_for(kind: String) -> Rect2:
	var i := int(CELLS.get(kind, CELLS.info))
	return Rect2(Vector2(i % ATLAS_COLUMNS, floori(float(i) / ATLAS_COLUMNS)) * CELL_SIZE, CELL_SIZE)


static func _atlas() -> Texture2D:
	if _symbols == null:
		_symbols = load(SYMBOLS_PATH) as Texture2D
	return _symbols


static func resource_rect_for(kind: String) -> Rect2:
	if not RESOURCE_CELLS.has(kind):
		return Rect2()
	var i := int(RESOURCE_CELLS[kind])
	return Rect2(Vector2(i % RESOURCE_ATLAS_COLUMNS, floori(float(i) / RESOURCE_ATLAS_COLUMNS)) * RESOURCE_CELL_SIZE,
		RESOURCE_CELL_SIZE)


static func resource_atlas() -> Texture2D:
	if _resources == null:
		_resources = load(RESOURCE_ATLAS_PATH) as Texture2D
	return _resources


static func resource_station_rect_for(kind: String) -> Rect2:
	if not RESOURCE_STATION_CELLS.has(kind):
		return Rect2()
	var i := int(RESOURCE_STATION_CELLS[kind])
	return Rect2(Vector2(i % RESOURCE_ATLAS_COLUMNS, floori(float(i) / RESOURCE_ATLAS_COLUMNS)) * RESOURCE_CELL_SIZE,
		RESOURCE_CELL_SIZE)


static func resource_station_atlas() -> Texture2D:
	if _resource_stations == null:
		_resource_stations = load(RESOURCE_STATION_ATLAS_PATH) as Texture2D
	return _resource_stations


static func icon(kind: String) -> AtlasTexture:
	var symbol := AtlasTexture.new()
	symbol.atlas = _atlas()
	symbol.region = rect_for(kind)
	symbol.filter_clip = true
	return symbol


static func draw_icon(canvas: CanvasItem, kind: String, center: Vector2, extent: float,
		tint: Color = Color.WHITE) -> void:
	if kind == "box":
		var stations := resource_station_atlas()
		if stations != null:
			var box_size := Vector2.ONE * extent
			canvas.draw_texture_rect_region(stations, Rect2(center - box_size * 0.5, box_size), resource_station_rect_for(kind), tint)
			return
	if RESOURCE_CELLS.has(kind):
		var resources := resource_atlas()
		if resources != null:
			var size := Vector2.ONE * extent
			canvas.draw_texture_rect_region(resources, Rect2(center - size * 0.5, size), resource_rect_for(kind), tint)
			return
	var atlas := _atlas()
	if atlas == null:
		return
	var size := Vector2.ONE * extent
	canvas.draw_texture_rect_region(atlas, Rect2(center - size * 0.5, size), rect_for(kind), tint)


static func style(surface: StringName, shade: Color, padding: float = 0.0) -> StyleBoxTexture:
	if not _textures.has(surface):
		_textures[surface] = load(String(TEXTURES[surface])) as Texture2D
	var s := StyleBoxTexture.new()
	s.texture = _textures[surface]
	s.modulate_color = shade
	var leather := surface == &"leather"
	for side: Side in [SIDE_LEFT, SIDE_RIGHT]:
		s.set_texture_margin(side, 23.0 if leather else 17.0)
		s.set_content_margin(side, padding + 2.0 if padding > 0.0 else 0.0)
	for side: Side in [SIDE_TOP, SIDE_BOTTOM]:
		s.set_texture_margin(side, 15.0 if leather else 8.0)
		s.set_content_margin(side, padding)
	return s


static func panel(canvas: CanvasItem, rect: Rect2, surface: StringName = &"wood",
		shade: Color = Color.WHITE) -> void:
	var key := [surface, shade]
	if not _canvas_plates.has(key):
		_canvas_plates[key] = style(surface, shade)
	canvas.draw_style_box(_canvas_plates[key], rect)
