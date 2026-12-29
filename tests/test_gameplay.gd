extends Node
## End-to-end gameplay test: creates a world, loads the real game scene and
## drives the player through movement, jumping, mining, pickup, placing,
## crafting, UI screens, eating, mobs, saving/reloading and dimension travel.
##   godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_gameplay.gd

var tree: SceneTree
var fails := 0
var finished := false
var game: Node
var s   # GameSession


func check(cond: bool, what: String) -> void:
	if cond:
		print("  PASS ", what)
	else:
		print("  FAIL ", what)
		fails += 1


func wait(sec: float) -> void:
	await tree.create_timer(sec).timeout


func wait_loaded(timeout := 60.0) -> bool:
	var t := 0.0
	while s.loading and t < timeout:
		await wait(0.1)
		t += 0.1
	return not s.loading


func start(id: String) -> void:
	Game.world_meta = SaveManager.load_world_meta(id)
	SaveManager.set_current(id)
	Game.session_kind = "single"
	game = load("res://scenes/world/game.tscn").instantiate()
	tree.root.add_child(game)
	s = game


func stop() -> void:
	s.save_game()
	s.world.shutdown()
	game.queue_free()
	await wait(0.3)


func run(t: SceneTree) -> int:
	tree = t
	# headless CI: skip drawing frames (no GPU), game logic keeps running
	RenderingServer.render_loop_enabled = false
	Settings.data["touch_controls"] = "on"   # drive player.input directly
	Settings.data["render_distance"] = 4
	var id := Game.create_world({"name": "Teste Automatico", "seed": "12345", "mode": "survival", "difficulty": "normal"})
	check(id != "", "world created (%s)" % id)
	start(id)
	var t0 := Time.get_ticks_msec()
	check(await wait_loaded(), "world loaded in %d ms" % (Time.get_ticks_msec() - t0))
	var p: Player = s.player
	await wait(1.0)
	check(p.on_ground, "player standing on ground at %s" % str(p.position))
	check(not s.ui.is_blocking(), "no blocking UI after load")

	print("-- movement")
	var start_pos := p.position
	p.input.move = Vector2(0, 1)
	await wait(1.2)
	p.input.move = Vector2.ZERO
	var moved := Vector2(p.position.x - start_pos.x, p.position.z - start_pos.z).length()
	check(moved > 2.0, "walked %.2f blocks forward" % moved)
	await wait(0.6)
	# make sure there is headroom (the walk may end under a tree canopy)
	for dy in range(2, 5):
		s.world.set_block(floori(p.position.x), floori(p.position.y) + dy, floori(p.position.z), 0)
	await wait(0.1)
	var y0 := p.position.y
	var st0 := "og=%s water=%s vel=%s jt=%.2f" % [p.on_ground, p.in_water, str(p.velocity), p._jump_timer]
	p.input.jump = true
	await wait(0.25)
	var y1 := p.position.y
	p.input.jump = false
	check(y1 > y0 + 0.4, "jump raised player by %.2f (%s)" % [y1 - y0, st0])
	await wait(1.0)
	check(p.on_ground, "landed after jump")
	p.input.sprint = true
	start_pos = p.position
	p.input.move = Vector2(0, 1)
	await wait(1.0)
	p.input.move = Vector2.ZERO
	p.input.sprint = false
	moved = Vector2(p.position.x - start_pos.x, p.position.z - start_pos.z).length()
	check(moved > 3.5, "sprinted %.2f blocks in 1 s" % moved)

	print("-- mining")
	await wait(0.5)
	p.pitch = deg_to_rad(-89.0)
	p.input.look = Vector2.ZERO
	await wait(0.2)
	check(not p.target.is_empty(), "looking at a block below: %s" % (Registry.block_name(int(p.target["block"])) if not p.target.is_empty() else "-"))
	var tp: Vector3i = p.target.get("pos", Vector3i.ZERO)
	var tb: int = int(p.target.get("block", 0))
	var drop_id := ""
	var drops: Array = Registry.block_drops(tb, "", RandomNumberGenerator.new())
	print("    drops: ", drops)
	if drops.size() > 0:
		drop_id = drops[0]["id"]
	var before := p.inventory.count(drop_id) if drop_id != "" else 0
	p.input.attack = true
	p.input.attack_pressed = true
	var mt := 0.0
	while s.world.get_block_v(tp) == tb and mt < 6.0:
		await wait(0.1)
		mt += 0.1
	p.input.attack = false
	check(s.world.get_block_v(tp) != tb, "mined %s in %.1f s" % [Registry.block_name(tb), mt])
	await wait(1.5)
	if drop_id != "":
		check(p.inventory.count(drop_id) > before, "picked up %s (%d)" % [drop_id, p.inventory.count(drop_id)])

	print("-- placing")
	p.inventory.set_slot(0, Inventory.make("cobblestone", 10))
	p.select_slot(0)
	# step away from the hole and look at the ground in front
	p.pitch = deg_to_rad(-30.0)
	await wait(0.3)
	if not p.target.is_empty():
		var tgt: Dictionary = p.target.duplicate()
		var place_at: Vector3i = tgt["pos"] + tgt["normal"]
		var ok: bool = s.player_use(tgt, "cobblestone")
		check(ok and s.world.get_block_v(place_at) == Registry.id_of("cobblestone"), "placed cobblestone at %s" % str(place_at))
		check(p.inventory.count("cobblestone") == 9, "cobblestone consumed (9 left)")
		# break it back with an item drop
		s.player_break_block(place_at)
		check(s.world.get_block_v(place_at) == 0, "broke placed block")
	else:
		check(false, "target for placing")

	print("-- crafting")
	p.inventory.clear()
	p.inventory.add_item("oak_log", 4)
	var planks_r: Dictionary = {}
	for r in Crafting.recipes_for("none"):
		if r["result"] == "oak_planks":
			planks_r = r
	check(not planks_r.is_empty(), "planks recipe available without a table")
	check(Crafting.craft(planks_r, p.inventory, 2) >= 0 and p.inventory.count("oak_planks") == 8, "crafted 8 planks from 2 logs")
	var table_r: Dictionary = {}
	for r in Crafting.recipes_for("none"):
		if r["result"] == "crafting_table":
			table_r = r
	check(not table_r.is_empty() and Crafting.craft(table_r, p.inventory, 1) >= 0 and p.inventory.has("crafting_table"), "crafted crafting table")
	var pick_r: Dictionary = {}
	for r in Crafting.recipes_for("crafting_table"):
		if r["result"] == "wooden_pickaxe":
			pick_r = r
	p.inventory.add_item("stick", 2)
	p.inventory.add_item("oak_planks", 3)
	check(Crafting.can_craft(pick_r, p.inventory), "can craft wooden pickaxe at a table")
	check(Crafting.craft(pick_r, p.inventory, 1) >= 0 and p.inventory.has("wooden_pickaxe"), "crafted wooden pickaxe")
	check(not Crafting.recipes_for("none").has(pick_r), "pickaxe recipe requires a table")

	print("-- UI screens")
	s.ui.open_inventory()
	await wait(0.2)
	check(s.ui.inventory.visible and s.ui.is_blocking(), "inventory screen opens")
	s.ui.inventory.close()
	await wait(0.1)
	check(not s.ui.inventory.visible, "inventory screen closes")
	s.ui.open_block_ui({"ui": "crafting", "pos": Vector3i.ZERO, "data": {}})
	await wait(0.2)
	check(s.ui.inventory.mode == "crafting" and s.ui.inventory._recipe_grid.get_child_count() > 20, "crafting table UI lists %d recipes" % s.ui.inventory._recipe_grid.get_child_count())
	s.ui.close_all()
	p.mode = "creative"
	s.ui.open_inventory()
	await wait(0.3)
	check(s.ui.inventory._recipe_grid.get_child_count() >= 90, "creative palette shows %d items" % s.ui.inventory._recipe_grid.get_child_count())
	s.ui.close_all()
	p.mode = "survival"
	s.ui.open_pause()
	await wait(0.1)
	check(s.ui.is_blocking(), "pause menu opens")
	s.ui.open_settings()
	await wait(0.1)
	s.ui.close_all()
	check(not s.ui.is_blocking(), "pause/settings close")
	s.ui.open_chat("")
	s.ui._send_chat("/tempo noite")
	check(s.sky.is_night(), "chat command /tempo noite works")
	s.ui._send_chat("/tempo dia")

	print("-- eating / damage")
	p.hunger = 10.0
	p.inventory.set_slot(0, Inventory.make("bread", 2))
	p.select_slot(0)
	p.input.use = true
	await wait(2.0)
	p.input.use = false
	check(p.hunger > 10.0 and p.inventory.count("bread") == 1, "ate bread (hunger %.1f)" % p.hunger)
	var hp := p.health
	p.invuln = 0.0
	p.damage(4.0, "test")
	check(p.health < hp, "damage applied (%.1f -> %.1f)" % [hp, p.health])

	print("-- creatures")
	# open arena: flatten a 20x20 area around the player so the test does not
	# depend on trees blocking line of sight
	var cx := floori(p.position.x)
	var cz := floori(p.position.z)
	var gy := floori(p.position.y)
	for x in range(cx - 10, cx + 11):
		for z in range(cz - 10, cz + 11):
			s.world.set_block(x, gy - 1, z, Registry.id_of("grass"))
			for y in range(gy, gy + 8):
				s.world.set_block(x, y, z, 0)
	await wait(0.5)
	var cow: Mob = s.entities.spawn_mob("cow", p.position + Vector3(3, 0.2, 0))
	var zombie: Mob = s.entities.spawn_mob("zombie", p.position + Vector3(-8, 0.2, 0))
	var cow_start := cow.position
	s.sky.time_of_day = 0.75
	p.health = 20.0
	p.invuln = 0.0
	var zd0 := zombie.position.distance_to(p.position)
	await wait(4.0)
	check(is_instance_valid(cow) and not cow.dead, "cow alive and simulated")
	if is_instance_valid(zombie) and not zombie.dead:
		var zd1 := zombie.position.distance_to(p.position)
		check(zombie.target == p and (zd1 < zd0 - 1.0 or p.health < 20.0), "zombie detects and chases player (%.1f -> %.1f, hp %.1f)" % [zd0, zd1, p.health])
	# kill the zombie with a sword
	p.inventory.set_slot(1, Inventory.make("diamond_sword", 1))
	p.select_slot(1)
	var hits := 0
	while is_instance_valid(zombie) and not zombie.dead and hits < 10:
		s._attack(p, zombie, "diamond_sword", false)
		hits += 1
		zombie.invuln = 0.0
		await wait(0.1)
	check(not is_instance_valid(zombie) or zombie.dead or zombie.dying > 0.0, "zombie killed in %d hits" % hits)
	s.sky.time_of_day = 0.1
	var villager: Mob = s.entities.spawn_mob("villager", p.position + Vector3(2, 0.5, 2), {"profession": "farmer"})
	await wait(0.5)
	var fx: Dictionary = s.interact_entity(p, villager, "")
	check(fx.has("trade_open") and (fx["trade_open"]["trades"] as Array).size() > 0, "villager offers trades")
	check(cow_start != cow.position, "cow wandered/moved")

	print("-- save / reload")
	p.inventory.clear()
	p.inventory.add_item("diamond", 7)
	var save_pos := p.position
	s.world.set_block(int(save_pos.x) + 2, 100, int(save_pos.z), Registry.id_of("gold_block"))
	check(s.save_game(), "save_game ok")
	await stop()
	start(id)
	check(await wait_loaded(), "world reloaded")
	p = s.player
	check(p.inventory.count("diamond") == 7, "inventory persisted")
	check(p.position.distance_to(save_pos) < 1.5, "position persisted (%s vs %s)" % [str(p.position), str(save_pos)])
	check(s.world.get_block(int(save_pos.x) + 2, 100, int(save_pos.z)) == Registry.id_of("gold_block"), "modified block persisted")

	print("-- dimensions")
	for dim in [Voxel.DIM_VOLCANIC, Voxel.DIM_MYSTIC, Voxel.DIM_OVERWORLD]:
		s.travel_to(dim)
		var ok := await wait_loaded()
		await wait(0.5)
		check(ok and s.world.dimension == dim, "travelled to %s (player at %s)" % [dim, str(s.player.position)])
		check(not VoxelPhysics.intersects_solid(s.world, s.player.position, 0.3, 1.8), "player not stuck in %s" % dim)
	check(s.player.position.distance_to(save_pos) < 6.0, "returned near the overworld position")

	await stop()
	SaveManager.delete_world(id)
	finished = true
	return fails
