extends Node
## Test/benchmark launcher. Usage:
##   godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_core.gd
## The given script must define `func run(tree: SceneTree) -> int` (returns failures).

func _ready() -> void:
	var path := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--test="):
			path = a.substr(7)
	if path == "":
		path = "res://tests/test_core.gd"
	var scr = load(path)
	if scr == null or not (scr is GDScript) or not scr.can_instantiate():
		print("RUNNER: cannot load ", path)
		get_tree().quit(2)
		return
	var t = scr.new()
	if t is Node:
		add_child(t)
	var failures: int = await t.run(get_tree())
	print("RUNNER: %s finished with %d failure(s)" % [path, failures])
	get_tree().quit(1 if failures > 0 else 0)
