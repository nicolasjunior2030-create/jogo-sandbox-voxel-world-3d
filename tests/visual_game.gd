extends Node
## Screenshots of the real game scene (HUD, touch controls, creatures,
## screens, dimensions). Output: user://test_shots/game_*.png
##   xvfb-run -a godot --path . --rendering-driver opengl3 --fixed-fps 60 res://tests/runner.tscn -- --test=res://tests/visual_game.gd
## Rendering is switched off while waiting (no GPU in CI) and on for the last
## frames before each capture; this relies on --fixed-fps.

var tree: SceneTree
var s
var finished := false


var lang_suffix := ""

func wait(sec: float) -> void:
	await tree.create_timer(sec).timeout


func shot(name: String) -> void:
	RenderingServer.render_loop_enabled = true
	for i in 6:
		await tree.process_frame
	var img := tree.root.get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("user://test_shots")
	img.save_png("user://test_shots/game_%s%s.png" % [name, lang_suffix])
	print("shot ", name)
	RenderingServer.render_loop_enabled = false


func wait_loaded() -> void:
	while s.loading:
		await wait(0.1)
	await wait(1.5)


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
	Settings.data["touch_controls"] = "on"
	Settings.data["render_distance"] = 6
	var id := Game.create_world({"name": "Visual", "seed": "12345", "mode": "survival"})
	Game.world_meta = SaveManager.load_world_meta(id)
	Game.session_kind = "single"
	s = load("res://scenes/world/game.tscn").instantiate()
	tree.root.add_child(s)
	await wait_loaded()
	var p: Player = s.player
	p.inventory.add_item("diamond_pickaxe", 1)
	p.inventory.add_item("oak_planks", 64)
	p.inventory.add_item("torch", 32)
	p.inventory.add_item("bread", 12)
	p.inventory.add_item("iron_sword", 1)
	p.inventory.armor[1] = Inventory.make("iron_chestplate", 1)
	p.health = 15.0
	p.hunger = 17.0
	p.add_xp(40)
	p.pitch = deg_to_rad(-12)
	await wait(2.0)
	await shot("hud_day")
	# creatures lineup on an open platform in the sky
	var save_pos := p.position
	var px := floori(p.position.x)
	var pz := floori(p.position.z)
	var py := 100
	for x in range(px - 14, px + 15):
		for z in range(pz - 16, pz + 4):
			s.world.set_block(x, py - 1, z, Registry.id_of("grass"))
	p.position = Vector3(px + 0.5, py, pz + 0.5)
	p.yaw = 0.0
	p.pitch = deg_to_rad(-14)
	var kinds := ["cow", "pig", "sheep", "chicken", "horse", "wolf", "cat", "rabbit", "villager", "zombie", "skeleton", "spider", "cave_crawler", "night_wraith", "ash_walker", "wisp", "void_stalker"]
	var mobs: Array = []
	var i := 0
	for k in kinds:
		var row := 0 if i < 9 else 1
		var col := i if i < 9 else i - 9
		var n := 9 if row == 0 else kinds.size() - 9
		var pos := Vector3(px + 0.5 + (col - (n - 1) / 2.0) * 2.0, py + (1.5 if k in ["night_wraith", "wisp"] else 0.0), pz + 0.5 - 6.0 - row * 4.0)
		var m: Mob = s.entities.spawn_mob(k, pos)
		m.frozen_ai = true
		m.rotation.y = PI
		m.yaw = PI
		mobs.append(m)
		i += 1
	await wait(1.0)
	await shot("creatures")
	for m in mobs:
		m.dead = true
	p.position = save_pos
	await wait(0.3)
	# screens
	s.ui.open_inventory()
	await wait(0.3)
	await shot("inventory")
	# mid-drag: the torches follow the pointer, the slot under it lights up
	var scr: InventoryScreen = s.ui.inventory
	var src: Control = scr._inv_slots[2]
	var dst: Control = scr._inv_slots[22]
	var a: Vector2 = src.get_global_transform_with_canvas() * (src.size / 2.0)
	var b: Vector2 = dst.get_global_transform_with_canvas() * (dst.size / 2.0) + Vector2(6, 4)
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = a
	ev.global_position = a
	tree.root.push_input(ev, true)
	for k in range(1, 9):
		var mm := InputEventMouseMotion.new()
		mm.button_mask = MOUSE_BUTTON_MASK_LEFT
		mm.position = a.lerp(b, k / 8.0)
		mm.global_position = mm.position
		tree.root.push_input(mm, true)
		await tree.process_frame
	await wait(0.2)
	await shot("inventory_drag")
	var up := ev.duplicate()
	up.pressed = false
	up.position = b
	up.global_position = b
	tree.root.push_input(up, true)
	await wait(0.1)
	s.ui.close_all()
	s.ui.open_block_ui({"ui": "crafting", "pos": Vector3i.ZERO, "data": {}})
	await wait(0.3)
	await shot("crafting")
	s.ui.close_all()
	s.ui.open_block_ui({"ui": "furnace", "pos": Vector3i.ZERO, "data": {"type": "furnace", "input": {"id": "iron_ore", "n": 5}, "fuel": {"id": "coal", "n": 3}, "output": {"id": "iron_ingot", "n": 2}, "burn": 5.0, "burn_max": 10.0, "cook": 4.0}})
	await wait(0.3)
	await shot("furnace")
	s.ui.close_all()
	s.ui.open_pause()
	await wait(0.3)
	await shot("pause")
	s.ui.open_settings()
	await wait(0.3)
	await shot("settings")
	s.ui.close_all()
	# night
	s.sky.time_of_day = 0.62
	await wait(1.0)
	await shot("night")
	s.sky.time_of_day = 0.1
	# bosses + dimension creatures in the volcanic dimension
	s.travel_to(Voxel.DIM_VOLCANIC)
	await wait_loaded()
	p.pitch = deg_to_rad(-8)
	var g: Mob = s.entities.spawn_mob("magma_golem", s.player.position + (-s.player.global_transform.basis.z) * 10.0 + Vector3(0, 0.1, 0))
	g.frozen_ai = true
	var imp: Mob = s.entities.spawn_mob("ember_imp", s.player.position + (-s.player.global_transform.basis.z) * 6.0 + Vector3(3, 2.0, 0))
	imp.frozen_ai = true
	await wait(1.0)
	await shot("volcanic")
	s.travel_to(Voxel.DIM_MYSTIC)
	await wait_loaded()
	var w: Mob = s.entities.spawn_mob("void_warden", s.player.position + (-s.player.global_transform.basis.z) * 10.0 + Vector3(0, 1.0, 0))
	w.frozen_ai = true
	await wait(1.0)
	await shot("mystic")
	s.world.shutdown()
	SaveManager.delete_world(id)
	finished = true
	return 0
