extends Node
## Systems not covered by test_gameplay: bed, farming, furnace, chest,
## liquids, spawner, natural night spawning, breeding, taming, riding, bow,
## boss altar and fight, portal block travel and death/respawn.
##   godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_systems.gd

var tree: SceneTree
var fails := 0
var finished := false
var s   # GameSession
var p: Player
var base: Vector3i   # arena centre (floor is at base.y - 1)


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


## flat grass arena of radius r around base, open sky above
func arena(r: int) -> void:
	for x in range(base.x - r, base.x + r + 1):
		for z in range(base.z - r, base.z + r + 1):
			s.world.set_block(x, base.y - 2, z, B("dirt"))
			s.world.set_block(x, base.y - 1, z, B("grass"))
			for y in range(base.y, base.y + 12):
				s.world.set_block(x, y, z, 0)


func top_target(q: Vector3i) -> Dictionary:
	return {"pos": q, "normal": Vector3i(0, 1, 0), "block": s.world.get_block_v(q), "point": Vector3(q) + Vector3(0.5, 1.0, 0.5), "dist": 2.0}


func hold(id: String, n: int = 1) -> void:
	p.inventory.set_slot(0, Inventory.make(id, n) if id != "" else null)
	p.select_slot(0)


func use_on(q: Vector3i, id: String) -> Dictionary:
	var fx: Dictionary = s.use_item(p, top_target(q), id)
	s.apply_effects(p, fx)
	return fx


func interact(e: Mob, id: String) -> Dictionary:
	var fx: Dictionary = s.interact_entity(p, e, id)
	s.apply_effects(p, fx)
	return fx


func clear_mobs() -> void:
	for e in s.entities.entities.duplicate():
		if e is Mob:
			s.entities.remove_entity(e)
	await wait(0.1)


func count_mobs(type: String, near: Vector3, r: float) -> int:
	var n := 0
	for e in s.entities.entities:
		if e is Mob and e.type_name == type and not e.dead and e.position.distance_to(near) < r:
			n += 1
	return n


func drops_of(id: String) -> int:
	var n := 0
	for e in s.entities.entities:
		if e is ItemDrop and e.stack.get("id", "") == id:
			n += int(e.stack["n"])
	return n


func run(t: SceneTree) -> int:
	tree = t
	RenderingServer.render_loop_enabled = false  # no GPU here; logic still runs
	Settings.data["touch_controls"] = "on"
	Settings.data["render_distance"] = 4
	var id := Game.create_world({"name": "Teste Sistemas", "seed": "2024", "mode": "survival", "difficulty": "normal"})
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
	arena(12)
	p.position = Vector3(base) + Vector3(0.5, 0.05, 0.5)
	p.velocity = Vector3.ZERO
	await wait(0.8)
	await clear_mobs()
	check(p.on_ground, "player on the test arena")

	print("-- bed")
	var bed := base + Vector3i(2, 0, 0)
	s.world.set_block(bed.x, bed.y, bed.z, B("bed"))
	s.sky.time_of_day = 0.75
	var day0: int = s.sky.day_count
	hold("")
	use_on(bed, "")
	check(s.sky.time_of_day < 0.05 and s.sky.day_count == day0 + 1, "sleeping at night skips to morning (day %d -> %d)" % [day0, s.sky.day_count])
	check(p.spawn_point.distance_to(Vector3(bed) + Vector3(0.5, 1.1, 0.5)) < 0.01, "bed sets the respawn point")
	var fx := use_on(bed, "")
	check(str(fx.get("msg", "")).contains("noite"), "cannot sleep during the day")

	print("-- farming")
	var soil := base + Vector3i(-2, -1, 0)
	hold("wooden_hoe")
	use_on(soil, "wooden_hoe")
	check(s.world.get_block_v(soil) == B("farmland"), "hoe turns grass into farmland")
	hold("wheat_seeds", 4)
	use_on(soil, "wheat_seeds")
	var crop := soil + Vector3i(0, 1, 0)
	check(s.world.get_block_v(crop) == B("wheat_0"), "seeds planted on farmland")
	check(p.inventory.count("wheat_seeds") == 3, "one seed consumed")
	hold("bone_meal", 8)
	var guard := 0
	while s.world.get_block_v(crop) != B("wheat_3") and guard < 6:
		use_on(crop, "bone_meal")
		guard += 1
	check(s.world.get_block_v(crop) == B("wheat_3"), "bone meal grows the wheat to maturity (%d uses)" % guard)
	s.break_block(p, crop, "")
	await wait(0.3)
	check(drops_of("wheat") >= 1, "mature wheat drops wheat")

	print("-- furnace")
	var fpos := base + Vector3i(0, 0, 3)
	s.world.set_block(fpos.x, fpos.y, fpos.z, B("furnace"))
	var tgt := top_target(fpos)
	fx = s.use_item(p, tgt, "")
	check(fx.get("open", {}).get("ui", "") == "furnace", "using a furnace opens its UI")
	s.ui.close_all()
	s.set_container(fpos, {"input": {"id": "iron_ore", "n": 2}, "fuel": {"id": "coal", "n": 1}, "output": null})
	Engine.time_scale = 8.0
	check(await wait_until(func(): return s.world.get_block_v(fpos) == B("furnace_lit"), 4.0), "furnace lights up while burning")
	var smelted := func():
		var out = s.world.get_block_entity(fpos).get("output")
		return out != null and out["id"] == "iron_ingot" and int(out["n"]) == 2
	# wait_until counts game time (time_scale 8): 2 items x 10 s
	check(await wait_until(smelted, 40.0), "2 iron ore smelted into 2 iron ingots")
	Engine.time_scale = 1.0
	var xp0: int = p.xp_total
	s.take_furnace_xp(fpos, p)
	check(p.xp_total > xp0, "smelting XP collected (%d -> %d)" % [xp0, p.xp_total])

	print("-- chest")
	var cpos := base + Vector3i(-3, 0, 3)
	s.world.set_block(cpos.x, cpos.y, cpos.z, B("chest"))
	fx = s.use_item(p, top_target(cpos), "")
	check(fx.get("open", {}).get("ui", "") == "chest" and (fx["open"]["data"]["items"] as Array).size() == 27, "chest opens with 27 slots")
	s.ui.close_all()
	var items: Array = []
	items.resize(27)
	items[0] = {"id": "diamond", "n": 3}
	s.set_container(cpos, {"items": items})
	s.break_block(p, cpos, "")
	await wait(0.3)
	check(drops_of("diamond") == 3, "breaking a chest spills its contents")

	print("-- liquids")
	var wpos := base + Vector3i(6, 0, -6)
	s.world.set_block(wpos.x, wpos.y, wpos.z, B("water"))
	s.world.schedule_liquid(wpos)
	var flowed := func():
		return Registry.liquid[s.world.get_block_v(wpos + Vector3i(1, 0, 0))] == 1 and Registry.liquid[s.world.get_block_v(wpos + Vector3i(0, 0, 2))] == 1
	check(await wait_until(flowed, 8.0), "water source spreads to its neighbours")
	var lpos := wpos + Vector3i(3, 0, 0)
	s.world.set_block(lpos.x, lpos.y, lpos.z, B("lava"))
	s.world.schedule_liquid(lpos)
	var hardened := func():
		for dx in range(-3, 4):
			for dz in range(-3, 4):
				var b: int = s.world.get_block_v(wpos + Vector3i(dx, 0, dz))
				if b == B("cobblestone") or b == B("obsidian") or b == B("stone"):
					return true
		return false
	check(await wait_until(hardened, 10.0), "water meeting lava turns into stone")

	print("-- spawner")
	await clear_mobs()
	var spos := base + Vector3i(-8, 0, -8)
	s.world.set_block(spos.x, spos.y, spos.z, B("spawner"))
	s.world.set_block_entity(spos, {"type": "spawner", "mob": "zombie", "cooldown": 0.0})
	s._tickers[spos] = "spawner"
	check(await wait_until(func(): return count_mobs("zombie", Vector3(spos), 10.0) > 0, 5.0), "spawner spawns zombies nearby")
	s.world.set_block(spos.x, spos.y, spos.z, 0)
	await clear_mobs()

	print("-- natural spawning at night")
	s.rules["mob_spawning"] = true
	s.sky.time_of_day = 0.75
	Engine.time_scale = 6.0
	var hostile_spawned := func():
		for e in s.entities.entities:
			if e is Mob and e.hostile and not e.dead:
				return true
		return false
	check(await wait_until(hostile_spawned, 10.0), "hostile creatures appear at night")
	Engine.time_scale = 1.0
	s.rules["mob_spawning"] = false
	s.sky.time_of_day = 0.25
	await clear_mobs()

	print("-- breeding")
	for e in s.entities.entities.duplicate():
		if e is ItemDrop:   # the wheat harvested earlier must not be picked up here
			s.entities.remove_entity(e)
	var c1: Mob = s.entities.spawn_mob("cow", Vector3(base) + Vector3(3.5, 0.1, -3.5))
	var c2: Mob = s.entities.spawn_mob("cow", Vector3(base) + Vector3(4.5, 0.1, -3.5))
	await wait(0.3)
	hold("wheat", 4)
	interact(c1, "wheat")
	interact(c2, "wheat")
	check(c1.love > 0.0 and c2.love > 0.0, "fed cows enter love mode")
	check(p.inventory.count("wheat") == 2, "wheat consumed (%d left)" % p.inventory.count("wheat"))
	Engine.time_scale = 4.0
	var baby_born := func():
		for e in s.entities.entities:
			if e is Mob and e.type_name == "cow" and e.baby:
				return true
		return false
	check(await wait_until(baby_born, 12.0), "a baby cow is born")
	Engine.time_scale = 1.0

	print("-- taming")
	var wolf: Mob = s.entities.spawn_mob("wolf", Vector3(base) + Vector3(-3.5, 0.1, -3.5))
	await wait(0.2)
	var tries := 0
	while not wolf.tamed and tries < 40:
		hold("bone", 1)
		interact(wolf, "bone")
		tries += 1
	check(wolf.tamed and wolf.owner_name == p.player_name, "wolf tamed with bones (%d tries)" % tries)

	print("-- riding")
	var horse: Mob = s.entities.spawn_mob("horse", Vector3(base) + Vector3(0.5, 0.1, -5.5))
	await wait(0.3)
	hold("")
	tries = 0
	while p.riding == null and tries < 40:
		interact(horse, "")
		tries += 1
	check(p.riding == horse, "mounted the horse after taming it (%d tries)" % tries)
	var h0 := horse.position
	p.yaw = 0.0
	p.input.move = Vector2(0, 1)
	await wait(1.5)
	p.input.move = Vector2.ZERO
	check(horse.position.distance_to(h0) > 2.0, "the horse carries the player (%.1f blocks)" % horse.position.distance_to(h0))
	check(p.position.distance_to(horse.position) < 2.5, "player stays on the horse")
	p.dismount()
	check(p.riding == null and horse.rider == null, "dismounted")
	await clear_mobs()

	print("-- bow")
	p.position = Vector3(base) + Vector3(0.5, 0.05, 0.5)
	p.yaw = 0.0
	p.pitch = 0.0
	await wait(0.3)
	var zombie: Mob = s.entities.spawn_mob("zombie", Vector3(base) + Vector3(0.5, 0.05, -6.5))
	zombie.frozen_ai = true
	await wait(0.3)
	p.inventory.set_slot(0, Inventory.make("bow", 1))
	p.inventory.set_slot(1, Inventory.make("arrow", 5))
	p.select_slot(0)
	var hp0 := zombie.health
	s.player_shoot_bow(1.0)
	check(p.inventory.count("arrow") == 4, "shooting uses an arrow")
	check(await wait_until(func(): return zombie.health < hp0, 3.0), "the arrow hits the zombie (%.1f -> %.1f)" % [hp0, zombie.health])
	await clear_mobs()

	print("-- boss altar")
	var apos := base + Vector3i(0, 0, 6)
	s.world.set_block(apos.x, apos.y, apos.z, B("ember_altar"))
	hold("ember_shard", 3)
	fx = use_on(apos, "ember_shard")
	check(s.active_boss == null and str(fx.get("msg", "")).contains("8"), "altar asks for 8 shards")
	hold("ember_shard", 8)
	fx = use_on(apos, "ember_shard")
	var boss: Mob = s.active_boss
	check(boss != null and boss.type_name == "magma_golem", "8 ember shards summon the Magma Golem")
	check(p.inventory.count("ember_shard") == 0, "shards consumed")
	await wait(0.5)
	check(s.ui.hud._boss_box.visible, "boss health bar shown")
	if boss:
		boss.frozen_ai = true
		var hits := 0
		while not boss.dead and boss.dying <= 0.0 and hits < 200:
			boss.invuln = 0.0
			boss.hurt(15.0, p, Vector3.ZERO, "player")
			hits += 1
			await tree.process_frame
		check(boss.dead or boss.dying > 0.0, "the boss can be defeated (%d hits)" % hits)
		check(await wait_until(func(): return s.progress.is_done("kill_magma_golem"), 5.0), "boss kill completes its objective")
		check(await wait_until(func(): return not s.ui.hud._boss_box.visible, 5.0), "boss bar hidden after the fight")
	await clear_mobs()

	print("-- portal block")
	p.position = Vector3(base) + Vector3(0.5, 0.05, 0.5)
	await wait(0.3)
	s.world.set_block(base.x, base.y, base.z, B("ember_portal"))
	check(await wait_until(func(): return s.world.dimension == Voxel.DIM_VOLCANIC, 15.0), "standing in an ember portal travels to the volcanic dimension")
	await wait_until(func(): return not s.loading, 60.0)
	s.travel_to(Voxel.DIM_OVERWORLD)
	check(await wait_until(func(): return s.world.dimension == Voxel.DIM_OVERWORLD and not s.loading, 60.0), "back in the overworld")
	await wait(6.0)  # portal cooldown

	print("-- death and respawn")
	s.world.set_block(base.x, base.y, base.z, 0)
	p.inventory.add_item("cobblestone", 10)
	p.position = Vector3(base) + Vector3(0.5, 0.05, 0.5)
	await wait(0.5)
	p.invuln = 0.0
	p.damage(100.0, "fall")
	await wait(0.3)
	check(not p.alive, "player dies")
	check(s.ui._death.visible, "death screen shown")
	check(drops_of("cobblestone") >= 10, "inventory dropped on death")
	check(p.inventory.count("cobblestone") == 0, "inventory emptied")
	s.respawn_player()
	await wait_until(func(): return not s.loading, 30.0)
	await wait(0.5)
	check(p.alive and p.health >= 20.0, "respawned with full health")
	check(p.position.distance_to(p.spawn_point) < 3.0, "respawned at the bed (%s)" % str(p.position))

	s.world.shutdown()
	s.queue_free()
	await wait(0.3)
	SaveManager.delete_world(id)
	finished = true
	return fails
