extends Node
## Screenshots of the main menu screens. Needs --fixed-fps 60 (rendering is
## off while waiting and on for the frames before each capture).
var tree: SceneTree
var finished := false


func wait(sec: float) -> void:
	await tree.create_timer(sec).timeout


func shot(name: String) -> void:
	RenderingServer.render_loop_enabled = true
	for i in 6:
		await tree.process_frame
	DirAccess.make_dir_recursive_absolute("user://test_shots")
	tree.root.get_viewport().get_texture().get_image().save_png("user://test_shots/menu_%s.png" % name)
	print("shot ", name)
	RenderingServer.render_loop_enabled = false


func run(t: SceneTree) -> int:
	tree = t
	RenderingServer.render_loop_enabled = false
	var menu = load("res://scenes/ui/main_menu.tscn").instantiate()
	tree.root.add_child(menu)
	await wait(6.0)
	await shot("main")
	for scr in ["create", "worlds", "multiplayer", "settings", "credits"]:
		menu._show(scr)
		await wait(0.6)
		await shot(scr)
	menu.queue_free()
	await wait(0.3)
	finished = true
	return 0
