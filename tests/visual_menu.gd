extends Node
## Screenshots of the main menu screens. Needs --fixed-fps 60 (rendering is
## off while waiting and on for the frames before each capture).
var tree: SceneTree
var finished := false


var lang_suffix := ""

func wait(sec: float) -> void:
	await tree.create_timer(sec).timeout


func shot(name: String) -> void:
	RenderingServer.render_loop_enabled = true
	for i in 6:
		await tree.process_frame
	DirAccess.make_dir_recursive_absolute("user://test_shots")
	tree.root.get_viewport().get_texture().get_image().save_png("user://test_shots/menu_%s%s.png" % [name, lang_suffix])
	print("shot ", name)
	RenderingServer.render_loop_enabled = false


## "-- --lang=en" after the test takes the pictures in that language.
func _apply_lang_arg() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--lang="):
			Settings.set_v("language", a.substr(7), false)
			lang_suffix = "_" + a.substr(7)


func run(t: SceneTree) -> int:
	tree = t
	_apply_lang_arg()
	RenderingServer.render_loop_enabled = false
	var menu = load("res://scenes/ui/main_menu.tscn").instantiate()
	tree.root.add_child(menu)
	await wait(6.0)
	await shot("main")
	# a game hosted on the network, for the multiplayer screen's list
	var lan := LanDiscovery.Host.new()
	lan.info = {"v": Net.PROTOCOL, "i": "shot1", "w": "Ilha da Ana", "h": "Ana", "p": Net.DEFAULT_PORT, "n": 2, "m": 9, "g": "survival"}
	lan.start()
	for scr in ["create", "worlds", "multiplayer", "settings", "credits"]:
		menu._show(scr)
		for i in 12:
			lan.poll(0.1)
			await wait(0.1)
		await shot(scr)
	lan.stop()
	# the dialog shown while getting back into a game after the connection dropped
	Game.reconnect = {"address": "127.0.0.1", "port": 24698, "tries": 2, "max": 10}
	menu._reconnect_try()
	await wait(0.4)
	await shot("reconnect")
	menu._cancel_connecting()
	menu.queue_free()
	await wait(0.3)
	finished = true
	return 0
