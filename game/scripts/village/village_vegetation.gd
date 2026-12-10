class_name VillageVegetation
extends Node2D
## Корни в мировых координатах. Крупные растения на берегах и за постройками,
## низкие пучки травы у края троп. Здесь нет игровых препятствий.

const SPRUCE := 0
const BIRCH := 1
const REEDS := 2
const ART := [
	preload("res://assets/village/realistic/plants/spruce.png"),
	preload("res://assets/village/realistic/plants/birch.png"),
	preload("res://assets/village/realistic/plants/reeds.png"),
]
const WIND := preload("res://shaders/canopy_wind.gdshader")
const FLEXIBILITY := [0.67, 0.92, 1.2]
const TREELINE_PATH := "res://assets/village/realistic/plants/treeline.png"

# Species, root, height, distance (0 at the front, 1 at the far plane).
const PLANTS := {
	"ground": [
		[BIRCH, Vector2(67, 176), 90.0, 0.82],
		[BIRCH, Vector2(556, 176), 84.0, 0.9],
		[SPRUCE, Vector2(672, 191), 113.0, 0.88],
		[REEDS, Vector2(11, 253), 28.0, 0.55],
		[REEDS, Vector2(-18, 315), 46.0, 0.22],
		[REEDS, Vector2(-48, 518), 46.0, 0.08],
		[REEDS, Vector2(688, 573), 32.0, 0.16],
	],
	"ground_mill": [
		[BIRCH, Vector2(172, 181), 106.0, 0.72],
		[SPRUCE, Vector2(533, 164), 130.0, 0.86],
		[SPRUCE, Vector2(666, 219), 108.0, 0.92],
		[REEDS, Vector2(72, 268), 32.0, 0.62],
		[REEDS, Vector2(94, 415), 44.0, 0.33],
		[REEDS, Vector2(303, 514), 31.0, 0.35],
		[REEDS, Vector2(665, 584), 43.0, 0.16],
	],
	"ground_monastery": [
		[SPRUCE, Vector2(182, 139), 130.0, 0.92],
		[SPRUCE, Vector2(626, 167), 109.0, 0.92],
		[BIRCH, Vector2(500, 189), 94.0, 0.64],
		[REEDS, Vector2(57, 514), 26.0, 0.15],
		[REEDS, Vector2(693, 512), 28.0, 0.27],
		[REEDS, Vector2(188, 575), 24.0, 0.32],
	],
	"ground_station": [
		[BIRCH, Vector2(417, 149), 97.0, 0.9],
		[SPRUCE, Vector2(644, 208), 119.0, 0.85],
		[REEDS, Vector2(33, 238), 30.0, 0.62],
		[REEDS, Vector2(-18, 394), 37.0, 0.26],
		[REEDS, Vector2(54, 539), 29.0, 0.09],
		[REEDS, Vector2(710, 535), 29.0, 0.16],
	],
}

var _scene: VillageView
var _treeline: Sprite2D


func rebuild(scene: VillageView) -> void:
	name = "Vegetation"
	_scene = scene
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	_treeline = null
	if not _scene._ground_is_composite and ResourceLoader.exists(TREELINE_PATH):
		_treeline = _forest_layer()
	set_process(_treeline != null)
	var map: Array = PLANTS.get(_scene.def.ground, [])
	for i in range(map.size()):
		var placement: Array = map[i]
		var species: int = placement[0]
		var at: Vector2 = placement[1]
		var height: float = placement[2]
		var distance: float = placement[3]
		var plant := Sprite2D.new()
		plant.name = "Plant%d" % i
		plant.texture = ART[species]
		plant.position = at
		plant.offset.y = -plant.texture.get_height() * 0.49
		var scale_factor := height / plant.texture.get_height()
		plant.scale = Vector2.ONE * scale_factor
		plant.flip_h = i % 2 == 1
		plant.set_meta("depth", distance)
		var mat := ShaderMaterial.new()
		mat.shader = WIND
		mat.set_shader_parameter("phase", i * 2.399 + at.x * 0.009)
		mat.set_shader_parameter("flexibility", float(FLEXIBILITY[species]) * lerpf(1.1, 0.63, distance))
		plant.material = mat
		add_child(plant)
	apply_state()


func _forest_layer() -> Sprite2D:
	var layer := Sprite2D.new()
	layer.name = "MiddleForest"
	layer.texture = load(TREELINE_PATH) as Texture2D
	layer.offset.y = -layer.texture.get_height() * 0.5
	layer.position = Vector2(VillageView.LOGICAL.x * 0.5, _scene.def.ground_rect.position.y + 89.0)
	var mat := ShaderMaterial.new()
	mat.shader = WIND
	mat.set_shader_parameter("phase", 3.2)
	mat.set_shader_parameter("flexibility", 0.018)
	layer.material = mat
	add_child(layer)
	return layer


func _process(_delta: float) -> void:
	if not is_instance_valid(_treeline):
		return
	var centre := VillageView.LOGICAL.x * 0.5
	var slide := (_scene.cam_x - centre) * 0.18 if _scene.parallax else 0.0
	_treeline.position.x = centre + slide
	var width := maxf(_scene._ground_draw_rect().size.x + 200.0, 1130.0)
	_treeline.scale = Vector2(width, 296.0) / _treeline.texture.get_size()


func apply_state() -> void:
	if _scene == null:
		return
	var wind := float(_scene.weather_state.get("wind", 0.16))
	var night := _scene.night
	var day_color := Color("a0a592").lerp(_scene.def.color_grade, 0.2) * _scene.season_mod()
	var dark_color := Color("5d6c87")
	for plant: Sprite2D in get_children():
		var mat := plant.material as ShaderMaterial
		mat.set_shader_parameter("wind", wind * (0.6 if _scene.simplified_graphics else 1.0))
		mat.set_shader_parameter("fog_strength", _scene.fog_depth_strength(plant.position.y))
		mat.set_shader_parameter("fog_tint", _scene.fog_tint())
		if plant == _treeline:
			var forest_tint := Color("a6b2ae").lerp(Color("445570"), night)
			forest_tint.a = 0.8
			plant.modulate = forest_tint
			mat.set_shader_parameter("snow", _scene.snow_cover * 0.22)
			continue
		var depth := float(plant.get_meta("depth"))
		var tint := day_color.lerp(dark_color, night)
		tint.a = lerpf(0.91, 0.72, depth)
		plant.modulate = tint
		mat.set_shader_parameter("snow", _scene.snow_cover)
