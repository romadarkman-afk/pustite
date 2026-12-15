class_name VillageProp
extends Node2D
## Предмет посёлка, который может закрыть жителя: дом, колодец, фонарь, поленница, бочка.
## Живёт в слое толпы с сортировкой по глубине: position — точка, где предмет стоит на земле,
## поэтому тот, кто стоит дальше этой точки, оказывается за предметом.
## Рисует VillageView в координатах посёлка (paint получает этот узел как холст).

var paint: Callable
var fog_strength := 0.0
var _fog_material: ShaderMaterial
var _snow := false

const DEPTH_FOG := preload("res://shaders/depth_fog.gdshader")


func _draw() -> void:
	_snow = false
	draw_set_transform(-position)
	paint.call(self)
	draw_set_transform(Vector2.ZERO)
	if not _snow and fog_strength <= 0.005:
		material = null


func snow_pass(texture: Texture2D) -> void:
	_snow = true
	if _fog_material == null:
		_fog_material = ShaderMaterial.new()
		_fog_material.shader = DEPTH_FOG
	_fog_material.set_shader_parameter("snow_tex", texture)
	material = _fog_material


func set_fog_strength(amount: float, tint: Color) -> void:
	fog_strength = clampf(amount, 0.0, 0.7)
	if fog_strength <= 0.005 and not _snow:
		material = null
		return
	if _fog_material == null:
		_fog_material = ShaderMaterial.new()
		_fog_material.shader = DEPTH_FOG
	_fog_material.set_shader_parameter("fog_strength", fog_strength)
	_fog_material.set_shader_parameter("fog_tint", tint)
	material = _fog_material
