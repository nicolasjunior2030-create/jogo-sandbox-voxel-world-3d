extends Node
## Screenshots of the building preview: a valid block, a refused spot (red),
## a door and a furnace. Output: user://test_shots/build_*.png
##   xvfb-run -a godot --path . --rendering-driver opengl3 --fixed-fps 60 res://tests/runner.tscn -- --test=res://tests/visual_building.gd

var tree: SceneTree
var s
var finished := false


func wait(sec: float) -> void:
	await tree.create_timer(sec).timeout


func shot(name: String) -> void:
	RenderingServer.render_loop_enabled = true
	for i in 6:
		await tree.process_frame
	var img := tree.root.get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("user://test_shots")
	img.save_png("user://test_shots/build_%s.png" % name)
	print("shot ", name)
	RenderingServer.render_loop_enabled = false


func run(t: SceneTree) -> int:
	tree = t
	RenderingServer.render_loop_enabled = false
	Settings.data["render_distance"] = 4
	Settings.data["touch_controls"] = "on"
	var id := Game.create_world({"name": "Visual Construcao", "seed": "12345", "mode": "creative"})
	Game.world_meta = SaveManager.load_world_meta(id)
	Game.session_kind = "single"
	s = load("res://scenes/world/game.tscn").instantiate()
	tree.root.add_child(s)
	while s.loading:
		await wait(0.1)
	s.rules["mob_spawning"] = false
	s.rules["daylight_cycle"] = false
	s.sky.time_of_day = 0.2
	var p: Player = s.player
	var base := Vector3i(floori(p.position.x), floori(p.position.y) + 12, floori(p.position.z))
	for x in range(base.x - 6, base.x + 7):
		for z in range(base.z - 8, base.z + 4):
			s.world.set_block(x, base.y - 1, z, Registry.id_of("stone_bricks") if (x + z) % 2 == 0 else Registry.id_of("oak_planks"))
			for y in range(base.y, base.y + 6):
				s.world.set_block(x, y, z, 0)
	p.position = Vector3(base) + Vector3(0.5, 0.05, 0.5)
	p.velocity = Vector3.ZERO
	p.yaw = 0.0
	p.pitch = deg_to_rad(-40)
	for it in ["glass", "oak_door", "furnace", "torch"]:
		p.inventory.add_item(it, 8)
	p.inventory.set_slot(0, Inventory.make("glass", 8))
	p.select_slot(0)
	await wait(1.0)
	await shot("valid")
	p.inventory.set_slot(0, Inventory.make("wheat_seeds", 8))
	await wait(0.5)
	await shot("refused")
	p.inventory.set_slot(0, Inventory.make("oak_door", 1))
	await wait(0.5)
	await shot("door")
	p.yaw = deg_to_rad(30)
	p.inventory.set_slot(0, Inventory.make("furnace", 1))
	await wait(0.5)
	await shot("furnace")
	# signs: one on a wall, one standing, and the text editor
	var wall := base + Vector3i(0, 0, -4)
	for x in range(wall.x - 2, wall.x + 3):
		for y in range(wall.y, wall.y + 3):
			s.world.set_block(x, y, wall.z, Registry.id_of("oak_planks"))
	p.yaw = 0.0
	p.pitch = deg_to_rad(-6)
	var fx: Dictionary = s.use_item(p, {"pos": wall + Vector3i(-1, 1, 0), "normal": Vector3i(0, 0, 1), "block": Registry.id_of("oak_planks"),
		"point": Vector3(wall), "dist": 3.0}, "sign")
	s.apply_sign_text(p, wall + Vector3i(-1, 1, 1), ["Bem-vindo", "à minha", "casa!", ""])
	s.use_item(p, {"pos": base + Vector3i(1, -1, -2), "normal": Vector3i(0, 1, 0), "block": Registry.id_of("stone_bricks"),
		"point": Vector3(base), "dist": 3.0}, "sign")
	s.apply_sign_text(p, base + Vector3i(1, 0, -2), ["Mina", "→ norte", "", "perigo!"])
	p.inventory.set_slot(0, Inventory.make("sign", 4))
	await wait(1.0)
	await shot("signs")
	s.apply_effects(p, fx)
	await wait(0.3)
	await shot("sign_editor")
	s.ui.close_all()
	SaveManager.delete_world(id)
	finished = true
	return 0
