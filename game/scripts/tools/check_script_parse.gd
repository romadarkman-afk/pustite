extends SceneTree

const SCRIPT_PATH := "res://scripts/tests/self_test.gd"


func _init() -> void:
	var script := GDScript.new()
	script.set_path(SCRIPT_PATH)
	script.source_code = FileAccess.get_file_as_string(SCRIPT_PATH)
	var result := script.reload()
	print("GDScript parse check: %s (%s)" % [SCRIPT_PATH, error_string(result)])
	quit(0 if result == OK else 1)
