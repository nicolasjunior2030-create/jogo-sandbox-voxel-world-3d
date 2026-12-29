extends Node
## Loads every GDScript and shader in the project and reports the ones that
## fail to compile.

func _collect(dir: String, out: Array) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".gd") or f.ends_with(".gdshader"):
			out.append(dir.path_join(f))
	for sub in d.get_directories():
		if sub.begins_with(".") or sub == "addons":
			continue
		_collect(dir.path_join(sub), out)


func run(_tree: SceneTree) -> int:
	var files: Array = []
	for root in ["res://autoload", "res://scripts", "res://shaders", "res://tests"]:
		_collect(root, files)
	var fails := 0
	for f in files:
		var r = load(f)
		if r == null:
			print("FAIL load ", f)
			fails += 1
		elif r is GDScript and not (r as GDScript).can_instantiate():
			print("FAIL compile ", f)
			fails += 1
	print("compiled %d files, %d failures" % [files.size(), fails])
	return fails
