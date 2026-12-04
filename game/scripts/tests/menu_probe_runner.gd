extends SceneTree
const Probe = preload("res://scripts/tests/menu_rework_probe.gd")
func _initialize() -> void:
	call_deferred("_start_probe")
func _start_probe() -> void:
	await process_frame
	get_root().add_child(Probe.new())
