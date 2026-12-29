extends Node
## Building: the block preview, invalid spots (shown in red and explained),
## placement rules (support, doors, ladders, stairs and fronts facing the
## player) and placing repeatedly while the button is held.
##   godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_building.gd

var tree: SceneTree
var fails := 0
var finished := false
var s   # GameSession
var p: Player
var base: Vector3i


func check(cond: bool, what: String) -> void:
	print(("  PASS " if cond else "  FAIL ") + what)
	if not cond:
		fails += 1


func wait(sec: float) -> void:
	await tree.create_timer(sec).timeout


func wait_until(cond: Callable, timeout: float) -> bool:
	var t := 0.0
	while not cond.call() and t < timeout:
		await wait(0.1)
		t += 0.1
	return cond.call()


func B(n: String) -> int:
	return Registry.id_of(n)


func arena(r: int) -> void:
	for x in range(base.x - r, base.x + r + 1):
		for z in range(base.z - r, base.z + r + 1):
			s.world.set_block(x, base.y - 2, z, B("dirt"))
			s.world.set_block(x, base.y - 1, z, B("grass"))
			for y in range(base.y, base.y + 10):
				s.world.set_block(x, y, z, 0)


func hold(id: String, n: int = 1) -> void:
	p.inventory.set_slot(0, Inventory.make(id, n) if id != "" else null)
	p.select_slot(0)


func look(yaw_deg: float, pitch_deg: float) -> void:
	p.yaw = deg_to_rad(yaw_deg)
	p.pitch = deg_to_rad(pitch_deg)
	await wait(0.15)


func top_target(q: Vector3i) -> Dictionary:
	return {"pos": q, "normal": Vector3i(0, 1, 0), "block": s.world.get_block_v(q), "point": Vector3(q) + Vector3(0.5, 1.0, 0.5), "dist": 2.0}


func side_target(q: Vector3i, n: Vector3i) -> Dictionary:
	return {"pos": q, "normal": n, "block": s.world.get_block_v(q), "point": Vector3(q) + Vector3(0.5, 0.5, 0.5), "dist": 2.0}


func press_use() -> void:
	p.input.use = true
	p.input.use_pressed = true
	await tree.process_frame
	await tree.process_frame
	p.input.use = false


## Holds the use button for some seconds while clearing each block placed at q,
## so the spot stays free; returns how many times a block was placed there.
func hold_counting(q: Vector3i, seconds: float) -> int:
	var n := 0
	var t0 := Time.get_ticks_msec()
	p.input.use = true
	p.input.use_pressed = true
	while Time.get_ticks_msec() - t0 < int(seconds * 1000.0):
		await tree.process_frame
		if s.world.get_block_v(q) == B("oak_planks"):
			n += 1
			s.world.set_block(q.x, q.y, q.z, 0)
	p.input.use = false
	await tree.process_frame
	return n


func last_toast() -> String:
	var box: Node = s.hud._toast_box
	if box.get_child_count() == 0:
		return ""
	var bg := box.get_child(box.get_child_count() - 1)
	return (bg.get_child(0) as Label).text


func run(t: SceneTree) -> int:
	tree = t
	RenderingServer.render_loop_enabled = false  # no GPU here; logic still runs
	Settings.data["render_distance"] = 3
	Settings.data["placement_preview"] = true
	Settings.data["touch_controls"] = "on"   # input comes from the test, not the mouse
	var id := Game.create_world({"name": "Teste Construcao", "seed": "31337", "mode": "survival", "difficulty": "normal"})
	Game.world_meta = SaveManager.load_world_meta(id)
	SaveManager.set_current(id)
	Game.session_kind = "single"
	s = load("res://scenes/world/game.tscn").instantiate()
	tree.root.add_child(s)
	check(await wait_until(func(): return not s.loading, 60.0), "world loaded")
	p = s.player
	s.rules["mob_spawning"] = false
	await wait(0.5)
	base = Vector3i(floori(p.position.x), floori(p.position.y) + 6, floori(p.position.z))
	arena(8)
	p.position = Vector3(base) + Vector3(0.5, 0.05, 0.5)
	p.velocity = Vector3.ZERO
	await wait(0.6)
	check(p.on_ground, "player on the test floor")

	print("-- preview")
	hold("oak_planks", 64)
	await look(0, -45)
	check(not p.target.is_empty(), "looking at the floor ahead")
	var q: Vector3i = p.target["pos"] + p.target["normal"]
	check(p.preview.visible and p.preview.shown_block == B("oak_planks"), "preview of the held block is shown")
	check(p.preview.shown_pos == q and p.preview.shown_ok, "preview sits where the block will go (%s)" % str(q))
	await press_use()
	check(s.world.get_block_v(q) == B("oak_planks"), "the block is placed where the preview was")
	check(p.inventory.count("oak_planks") == 63, "one plank used")
	hold("")
	await wait(0.15)
	check(not p.preview.visible, "no preview with an empty hand")
	hold("diamond_pickaxe")
	await wait(0.15)
	check(not p.preview.visible, "no preview for items that place nothing")
	s.world.set_block(q.x, q.y, q.z, 0)

	print("-- invalid spots")
	hold("oak_planks", 64)
	await look(0, -89)
	check(p.preview.visible and not p.preview.shown_ok, "placing inside yourself shows a red preview")
	check(p.place_plan.get("why", "") == "Há alguém no caminho.", "and says why: '%s'" % p.place_plan.get("why", ""))
	var feet := Vector3i(base.x, base.y, base.z)
	await press_use()
	check(s.world.get_block_v(feet) == 0 and p.inventory.count("oak_planks") == 64, "nothing placed, nothing used")
	check(last_toast() == "Há alguém no caminho.", "a tap on a red spot explains it (toast '%s')" % last_toast())
	var cow: Mob = s.entities.spawn_mob("cow", Vector3(base) + Vector3(0.5, 0.05, -2.5))
	cow.frozen_ai = true
	await wait(0.2)
	var cow_cell := Vector3i(base.x, base.y, base.z - 3)
	var plan: Dictionary = s.plan_place(p, top_target(cow_cell + Vector3i(0, -1, 0)), "oak_planks")
	check(not plan["ok"], "a creature in the way blocks the spot too")
	check(s.use_item(p, top_target(cow_cell + Vector3i(0, -1, 0)), "oak_planks").is_empty(), "and the host refuses that placement")
	s.entities.remove_entity(cow)
	var floor_q := Vector3i(base.x + 3, base.y - 1, base.z)
	plan = s.plan_place(p, top_target(floor_q), "wheat_seeds")
	check(not plan["ok"] and plan["why"] == "Sementes só crescem em terra arada.", "seeds on grass: '%s'" % plan.get("why", ""))
	s.world.set_block(floor_q.x, floor_q.y, floor_q.z, B("farmland"))
	plan = s.plan_place(p, top_target(floor_q), "wheat_seeds")
	check(plan["ok"] and plan["name"] == "wheat_0", "seeds on farmland are fine")
	plan = s.plan_place(p, top_target(floor_q + Vector3i(1, 0, 0)), "oak_sapling")
	check(plan["ok"], "saplings on grass are fine")
	s.world.set_block(floor_q.x + 2, floor_q.y, floor_q.z, B("glass"))
	plan = s.plan_place(p, top_target(floor_q + Vector3i(2, 0, 0)), "oak_sapling")
	check(not plan["ok"] and plan["why"].begins_with("Mudas"), "saplings on glass are not: '%s'" % plan.get("why", ""))

	print("-- doors, ladders, stairs, fronts")
	var door_q := Vector3i(base.x - 3, base.y - 1, base.z - 3)
	s.world.set_block(door_q.x, door_q.y + 2, door_q.z, B("stone"))
	plan = s.plan_place(p, top_target(door_q), "oak_door")
	check(not plan["ok"] and plan["why"] == "Não há espaço para a porta.", "door under a low ceiling: '%s'" % plan.get("why", ""))
	s.world.set_block(door_q.x, door_q.y + 2, door_q.z, 0)
	plan = s.plan_place(p, top_target(door_q), "oak_door")
	check(plan["ok"] and plan["upper"] is Array and plan["upper"][0] == door_q + Vector3i(0, 2, 0), "door has room for both halves")
	var wall := Vector3i(base.x + 3, base.y, base.z - 3)
	s.world.set_block(wall.x, wall.y, wall.z, B("stone"))
	plan = s.plan_place(p, side_target(wall, Vector3i(0, 0, 1)), "ladder")
	check(plan["ok"] and plan["name"] == "ladder_n", "ladder on a wall (%s)" % plan.get("name", ""))
	check(s.plan_place(p, top_target(wall), "ladder").is_empty(), "no ladder on top of a block")
	await look(0, -45)      # facing north (-z)
	plan = s.plan_place(p, top_target(floor_q + Vector3i(0, 0, -2)), "oak_stairs")
	check(plan["ok"] and plan["name"] == "oak_stairs_n", "stairs follow the look direction (%s)" % plan.get("name", ""))
	await look(90, -45)     # facing west (-x)
	plan = s.plan_place(p, top_target(floor_q + Vector3i(0, 0, -2)), "oak_stairs")
	check(plan["name"] == "oak_stairs_w", "turned west: %s" % plan.get("name", ""))
	plan = s.plan_place(p, top_target(floor_q + Vector3i(0, 0, -2)), "furnace")
	check(plan["ok"] and plan["facing"] == 1, "a furnace faces the player (facing %d)" % plan.get("facing", -1))
	hold("furnace")
	await wait(0.15)
	check(p.preview.shown_block == B("furnace") and is_equal_approx(p.preview._parts[0].rotation.y, PI * 0.5), "the preview shows the furnace turned the same way")
	hold("oak_door")
	await wait(0.15)
	check(p.preview.visible and p.preview._parts[1].visible, "a door preview shows both halves")

	print("-- interactive blocks")
	await look(0, -45)
	var tq: Vector3i = p.target["pos"]
	s.world.set_block(tq.x, tq.y, tq.z, B("crafting_table"))
	hold("oak_planks", 64)
	await wait(0.15)
	check(not p.preview.visible, "no preview on a crafting table (a tap opens it)")
	p.input.sneak = true
	await wait(0.2)
	check(p.preview.visible and p.preview.shown_ok, "sneaking shows the preview on it")
	p.input.sneak = false
	s.world.set_block(tq.x, tq.y, tq.z, B("grass"))
	await wait(0.2)

	print("-- holding to build")
	await look(0, -45)
	var hold_q: Vector3i = p.target["pos"] + p.target["normal"]
	var before := p.inventory.count("oak_planks")
	var n_surv := await hold_counting(hold_q, 1.4)
	check(n_surv >= 5 and before - p.inventory.count("oak_planks") == n_surv, "holding the button keeps placing (%d blocks in 1.4 s)" % n_surv)
	p.mode = "creative"
	before = p.inventory.count("oak_planks")
	var n_crea := await hold_counting(hold_q, 1.4)
	check(n_crea > n_surv and p.inventory.count("oak_planks") == before, "faster in creative and nothing used (%d blocks)" % n_crea)
	p.mode = "survival"

	print("-- setting")
	Settings.set_v("placement_preview", false, false)
	await look(90, -45)
	check(not p.preview.visible, "'Prévia do bloco ao construir' off hides it")
	var q2: Vector3i = p.target["pos"] + p.target["normal"]
	await press_use()
	check(s.world.get_block_v(q2) == B("oak_planks"), "placing still works without the preview")
	Settings.set_v("placement_preview", true, false)
	s.queue_free()
	await wait(0.3)
	SaveManager.delete_world(id)
	finished = true
	return fails
