extends Node
## The jungle: biome, tall trees, vines and melons, the jungle temple and
## abandoned mineshafts (checked on generated chunks), then in a running
## world: vines and ladders fall when the wall behind them goes, vines grow
## longer when tapped and drop only with shears, jungle saplings, melons,
## and the new recipes.
##   godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_jungle.gd

var tree: SceneTree
var fails := 0
var s   # GameSession
var p: Player
var base: Vector3i
var gen: OverworldGenerator
var cache := {}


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


# ------------------------------------------------------------------ generated chunks
func chunk(k: Vector2i) -> Chunk:
	if not cache.has(k):
		var c := Chunk.new(k)
		gen.generate(c)
		cache[k] = c
	return cache[k]


func gb(x: int, y: int, z: int) -> int:
	if y < 0 or y >= Voxel.HEIGHT:
		return 0
	return chunk(Vector2i(x >> 4, z >> 4)).blocks[Voxel.idx(x & 15, y, z & 15)]


func be_at(q: Vector3i) -> Dictionary:
	return chunk(Vector2i(q.x >> 4, q.z >> 4)).block_entities.get(q, {})


func is_vine(b: int) -> bool:
	return Registry.block(b).get("hangs", false)


func vine_held(x: int, y: int, z: int) -> bool:
	var info := Registry.block(gb(x, y, z))
	var att: Array = info["attach"]
	var w := gb(x + int(att[0]), y + int(att[1]), z + int(att[2]))
	var up := gb(x, y + 1, z)
	return (Registry.solid[w] != 0 and Registry.liquid[w] == 0) or is_vine(up) or (Registry.solid[up] != 0 and Registry.liquid[up] == 0)


func check_generation() -> void:
	gen = OverworldGenerator.new(12345)
	print("-- jungle biome")
	var col := gen.column(128, -64)
	check(col[1] == OverworldGenerator.JUNGLE and gen.biome_name(col[1]) == "Selva", "seed 12345 has a jungle at (128, -64)")
	check(gen.precipitation(OverworldGenerator.JUNGLE, 70) == GeneratorBase.PRECIP_RAIN, "it rains in the jungle")
	var logs := 0
	var leaves := 0
	var vines := 0
	var melons := 0
	var unheld := 0
	var tall := 0
	var jcols := 0
	var LOG := B("jungle_log")
	var LEAF := B("jungle_leaves")
	var MELON := B("melon")
	for kz in range(-6, -1):
		for kx in range(6, 11):
			var c := chunk(Vector2i(kx, kz))
			for i in 256:
				if c.biome[i] == OverworldGenerator.JUNGLE:
					jcols += 1
			for lz in 16:
				for lx in 16:
					var run := 0
					for y in range(40, Voxel.HEIGHT):
						var b := c.blocks[Voxel.idx(lx, y, lz)]
						if b == LOG:
							logs += 1
							run += 1
							if run == 12:
								tall += 1
						else:
							run = 0
							if b == LEAF:
								leaves += 1
							elif b == MELON:
								melons += 1
							elif is_vine(b):
								vines += 1
								if kx > 6 and kx < 10 and kz > -6 and kz < -2 and not vine_held(kx * 16 + lx, y, kz * 16 + lz):
									unheld += 1
	print("    jungle columns %d, logs %d, leaves %d, vines %d, melons %d, trunks 12+ high %d" % [jcols, logs, leaves, vines, melons, tall])
	check(jcols > 2000, "most of the area is jungle")
	check(logs > 300 and leaves > 2000, "jungle trees grow there")
	check(tall >= 3, "some trees are giants, 12+ logs high")
	check(vines > 100, "vines hang from the trees")
	check(unheld == 0, "every vine is on a wall or hangs from one (%d loose)" % unheld)
	check(melons > 0, "melons grow on the ground")
	var g2 := OverworldGenerator.new(12345)
	var c2 := Chunk.new(Vector2i(8, -4))
	g2.generate(c2)
	check(c2.blocks == chunk(Vector2i(8, -4)).blocks, "the same seed gives the same jungle")

	print("-- jungle temple")
	var temples: Array = gen.structures.jungle_temples_near(Vector2i(7, -5), 9)   # chunk of (126, -80)
	check(temples.size() == 1, "a jungle temple near (126, -80)")
	if temples.size() == 1:
		var t: Dictionary = temples[0]
		var x: int = t["x"]
		var y0: int = t["y"]
		var z: int = t["z"]
		print("    temple at %d, %d, %d" % [x, y0, z])
		var stones := {}
		var chests := 0
		var looted := 0
		var outer_vines := 0
		var trees_inside := 0
		for dz in range(-8, 9):
			for dx in range(-7, 8):
				for y in range(y0 - 5, y0 + 13):
					var q := Vector3i(x + dx, y, z + dz)
					var b := gb(q.x, q.y, q.z)
					var nm := Registry.block_name(b)
					if nm in ["cobblestone", "mossy_cobblestone", "mossy_stone_bricks", "cracked_stone_bricks"]:
						stones[nm] = stones.get(nm, 0) + 1
					elif nm == "chest":
						chests += 1
						var items: Array = be_at(q).get("items", [])
						if items.any(func(st): return st != null):
							looted += 1
					elif is_vine(b):
						outer_vines += 1
					elif (b == LOG or b == LEAF) and absi(dx) <= 6 and absi(dz) <= 7 and y > y0:
						trees_inside += 1
		print("    stones ", stones)
		check(stones.size() == 4 and stones.get("mossy_stone_bricks", 0) > 50, "built of four kinds of old mossy stone")
		check(chests == 3 and looted == 3, "three chests with loot (%d, %d with items)" % [chests, looted])
		var sp := be_at(Vector3i(x, y0 - 3, z - 1))
		check(gb(x, y0 - 3, z - 1) == B("spawner") and sp.get("mob", "") == "spider", "a spider spawner in the cellar")
		check(gb(x, y0 + 2, z) == 0 and gb(x, y0 + 7, z) == 0 and gb(x, y0 - 2, z + 1) == 0, "ground floor, upper floor and cellar are open inside")
		var up_ok := true
		for y in range(y0 + 1, y0 + 6):
			up_ok = up_ok and gb(x + 3, y, z + 3) == B("ladder_e")
		var down_ok := true
		for y in range(y0 - 3, y0 + 1):
			down_ok = down_ok and gb(x - 3, y, z + 3) == B("ladder_w")
		check(up_ok and down_ok, "ladders lead up to the top floor and down to the cellar")
		check(gb(x, y0 + 2, z - 6) == 0 and gb(x, y0 + 1, z - 6) == 0, "the entrance is open")
		check(gb(x, y0 + 11, z) == B("lumen_crystal"), "a glowing crystal crowns the roof")
		check(outer_vines > 5, "vines grow on its walls (%d)" % outer_vines)
		check(trees_inside == 0, "no tree grows through it")

	print("-- abandoned mineshaft")
	var st: Structures = gen.structures
	var m: Dictionary = st.mineshaft_at_cell(Vector2i(0, -3))
	check(not m.is_empty(), "a mineshaft in cell (0, -3)")
	if m.is_empty():
		return
	var plan: Array = st.mineshaft_plan(m)
	var kinds := {}
	var far := false
	for sg in plan:
		kinds[sg["t"]] = kinds.get(sg["t"], 0) + 1
		var bx: Array = sg["box"]
		far = far or maxi(absi(bx[0] - m["x"]), absi(bx[3] - m["x"])) > Structures.MINESHAFT_REACH \
			or maxi(absi(bx[2] - m["z"]), absi(bx[5] - m["z"])) > Structures.MINESHAFT_REACH
	print("    mineshaft at %d, %d, %d: %s" % [m["x"], m["y"], m["z"], str(kinds)])
	check(plan.size() >= 10 and kinds.get("corr", 0) >= 5 and kinds.get("cross", 0) >= 1, "a room, corridors and crossings")
	check(not far, "everything within %d blocks of its room" % Structures.MINESHAFT_REACH)
	var overlaps := 0
	for i in plan.size():
		for j in range(i + 1, plan.size()):
			if Structures._boxes_overlap(plan[i]["box"], plan[j]["box"]):
				overlaps += 1
	check(overlaps == 0, "no two parts dug through each other")
	var mx: int = m["x"]
	var my: int = m["y"]
	var mz: int = m["z"]
	check(gb(mx, my + 1, mz) == 0 and gb(mx, my - 1, mz) == B("dirt"), "the central room is dug out, with a dirt floor")
	var supports := 0
	var good := 0
	var under_dungeon := 0
	var chest_ok := 0
	var chest_n := 0
	for sg in plan:
		if sg["t"] != "corr":
			continue
		var sv: Vector3i = sg["s"]
		var d: Vector2i = sg["d"]
		var pp := Vector2i(absi(d.y), absi(d.x))
		for i in range(2, int(sg["n"]), 4):
			var cx := sv.x + d.x * i
			var cz := sv.z + d.y * i
			if gb(cx, sv.y + 2, cz) in [B("cobblestone"), B("mossy_cobblestone")]:
				under_dungeon += 1   # a dungeon was generated across the corridor here
				continue
			supports += 1
			var open := func(b: int) -> bool: return b == 0 or (sg.has("spawner") and b == B("cobweb"))
			if gb(cx + pp.x, sv.y, cz + pp.y) == B("fence") and gb(cx - pp.x, sv.y + 1, cz - pp.y) == B("fence") \
					and gb(cx, sv.y + 2, cz) == B("oak_planks") and open.call(gb(cx, sv.y, cz)) and open.call(gb(cx, sv.y + 1, cz)):
				good += 1
		if sg.has("chest"):
			chest_n += 1
			var ci: int = sg["chest"]
			if ci % 4 == 2:
				ci += 1
			var w := 1 if ci % 2 == 0 else -1
			var cq := Vector3i(sv.x + d.x * ci + pp.x * w, sv.y, sv.z + d.y * ci + pp.y * w)
			if gb(cq.x, cq.y, cq.z) == B("chest") and (be_at(cq).get("items", []) as Array).any(func(it): return it != null):
				chest_ok += 1
	print("    supports %d/%d intact (%d more under a dungeon), chests %d/%d" % [good, supports, under_dungeon, chest_ok, chest_n])
	check(supports > 8 and good == supports, "corridors walk through fence-and-plank supports")
	check(chest_n == 0 or chest_ok == chest_n, "every corridor chest is there with loot")
	# a chunk the corridors cross comes out the same from a fresh generator (no shared plan cache)
	var crossed := Vector2i.ZERO
	for sg in plan:
		if sg["t"] == "corr":
			crossed = Vector2i(int(sg["s"].x) >> 4, int(sg["s"].z) >> 4)
			break
	var g3 := OverworldGenerator.new(12345)
	var c3 := Chunk.new(crossed)
	g3.generate(c3)
	check(c3.blocks == chunk(crossed).blocks, "the mineshaft is the same whichever chunk is generated first")


# ------------------------------------------------------------------ in a running world
func arena(r: int, height: int) -> void:
	for x in range(base.x - r, base.x + r + 1):
		for z in range(base.z - r, base.z + r + 1):
			s.world.set_block(x, base.y - 2, z, B("dirt"))
			s.world.set_block(x, base.y - 1, z, B("grass"))
			for y in range(base.y, base.y + height):
				s.world.set_block(x, y, z, 0)


func hold(id: String, n: int = 1) -> void:
	p.inventory.set_slot(0, Inventory.make(id, n) if id != "" else null)
	p.select_slot(0)


func side_target(q: Vector3i, n: Vector3i) -> Dictionary:
	return {"pos": q, "normal": n, "block": s.world.get_block_v(q), "point": Vector3(q) + Vector3(0.5, 0.5, 0.5), "dist": 2.0}


func top_target(q: Vector3i) -> Dictionary:
	return {"pos": q, "normal": Vector3i(0, 1, 0), "block": s.world.get_block_v(q), "point": Vector3(q) + Vector3(0.5, 1.0, 0.5), "dist": 2.0}


func use(target: Dictionary, id: String) -> Dictionary:
	hold(id, 16)
	var fx: Dictionary = s.use_item(p, target, id)
	s.apply_effects(p, fx)
	return fx


func drops_of(id: String) -> int:
	var n := 0
	for e in s.entities.entities:
		if e is ItemDrop and e.stack.get("id", "") == id:
			n += int(e.stack["n"])
	return n


func clear_drops() -> void:
	for e in s.entities.entities.duplicate():
		if e is ItemDrop:
			s.entities.remove_entity(e)
	await wait(0.1)


func recipe(result: String, station: String) -> Dictionary:
	for r in Crafting.recipes_for(station):
		if r["result"] == result:
			return r
	return {}


func check_world() -> void:
	Settings.data["render_distance"] = 3
	Settings.data["touch_controls"] = "on"
	var id := Game.create_world({"name": "Teste Selva", "seed": "4242", "mode": "survival", "difficulty": "normal"})
	Game.world_meta = SaveManager.load_world_meta(id)
	SaveManager.set_current(id)
	Game.session_kind = "single"
	s = load("res://scenes/world/game.tscn").instantiate()
	tree.root.add_child(s)
	check(await wait_until(func(): return not s.loading, 60.0), "world loaded")
	p = s.player
	s.rules["mob_spawning"] = false
	s.rules["weather_cycle"] = false
	await wait(0.5)
	base = Vector3i(floori(p.position.x), floori(p.position.y) + 6, floori(p.position.z))
	arena(9, 16)
	p.position = Vector3(base) + Vector3(-6.5, 0.05, -6.5)
	p.velocity = Vector3.ZERO
	await wait(0.6)
	var W = s.world

	print("-- vines")
	var stone := base + Vector3i(0, 4, 2)
	W.set_block(stone.x, stone.y, stone.z, B("stone"))
	use(side_target(stone, Vector3i(0, 0, -1)), "vine")
	var v0 := stone + Vector3i(0, 0, -1)
	check(W.get_block_v(v0) == B("vine_s"), "a vine goes on the side of a block, facing it")
	use(side_target(v0, Vector3i(0, 0, -1)), "vine")
	use(side_target(v0 + Vector3i(0, -1, 0), Vector3i(0, 0, -1)), "vine")
	check(W.get_block_v(v0 + Vector3i(0, -1, 0)) == B("vine_s") and W.get_block_v(v0 + Vector3i(0, -2, 0)) == B("vine_s"),
		"tapping a vine makes it grow down, block by block")
	var plan: Dictionary = s.plan_place(p, side_target(base + Vector3i(4, -1, 4), Vector3i(0, 1, 0)), "vine")
	check(plan.is_empty(), "vines do not go on top of blocks")
	await clear_drops()
	s.break_block(p, stone, "")
	await wait(0.2)
	check(W.get_block_v(v0) == 0 and W.get_block_v(v0 + Vector3i(0, -1, 0)) == 0 and W.get_block_v(v0 + Vector3i(0, -2, 0)) == 0,
		"removing the block brings the whole vine down")
	check(drops_of("vine") == 0, "fallen vines leave nothing behind")
	W.set_block(stone.x, stone.y, stone.z, B("stone"))
	use(side_target(stone, Vector3i(0, 0, -1)), "vine")
	s.break_block(p, v0, "")
	await wait(0.2)
	check(W.get_block_v(v0) == 0 and drops_of("vine") == 0, "cut by hand, a vine is lost")
	use(side_target(stone, Vector3i(0, 0, -1)), "vine")
	s.break_block(p, v0, "shears")
	await wait(0.2)
	check(drops_of("vine") == 1, "cut with shears, a vine drops itself")
	# a tall vine on a wall can be climbed
	var wall_x := base.x - 4
	for y in range(base.y, base.y + 5):
		W.set_block(wall_x, y, base.z, B("stone"))
	var vc := Vector3i(wall_x, base.y + 4, base.z - 1)
	use(side_target(Vector3i(wall_x, base.y + 4, base.z), Vector3i(0, 0, -1)), "vine")
	for k in 4:
		use(side_target(vc + Vector3i(0, -k, 0), Vector3i(0, 0, -1)), "vine")
	check(W.get_block_v(Vector3i(wall_x, base.y, base.z - 1)) == B("vine_s"), "a vine down a wall to the ground")
	p.position = Vector3(wall_x + 0.5, base.y + 0.05, base.z - 0.6)
	p.velocity = Vector3.ZERO
	await wait(0.3)
	check(p.on_ladder, "the player can climb a vine")
	p.position = Vector3(base) + Vector3(-6.5, 0.05, -6.5)
	await wait(0.2)
	# breaking a vine only takes the part that hangs from it
	var wall2 := base + Vector3i(4, 0, -4)
	W.set_block(wall2.x, wall2.y + 3, wall2.z, B("stone"))
	var v1 := wall2 + Vector3i(0, 3, -1)
	use(side_target(wall2 + Vector3i(0, 3, 0), Vector3i(0, 0, -1)), "vine")
	use(side_target(v1, Vector3i(0, 0, -1)), "vine")
	use(side_target(v1 + Vector3i(0, -1, 0), Vector3i(0, 0, -1)), "vine")
	s.break_block(p, v1 + Vector3i(0, -1, 0), "")
	await wait(0.2)
	check(W.get_block_v(v1) == B("vine_s") and W.get_block_v(v1 + Vector3i(0, -2, 0)) == 0, "cutting a vine drops what hangs below it, not above")

	print("-- ladders")
	await clear_drops()
	var ls := base + Vector3i(3, 0, 2)
	W.set_block(ls.x, ls.y, ls.z, B("stone"))
	use(side_target(ls, Vector3i(0, 0, -1)), "ladder")
	check(W.get_block_v(ls + Vector3i(0, 0, -1)) == B("ladder_s"), "a ladder on a wall")
	var torch := base + Vector3i(6, 0, 6)
	W.set_block(torch.x, torch.y, torch.z, B("torch"))
	plan = s.plan_place(p, side_target(torch, Vector3i(0, 0, 1)), "ladder")
	check(not plan.is_empty() and not plan["ok"] and str(plan["why"]).contains("parede"), "a ladder needs a solid wall, not a torch")
	s.break_block(p, ls, "")
	await wait(0.3)
	check(W.get_block_v(ls + Vector3i(0, 0, -1)) == 0 and drops_of("ladder") == 1, "without its wall the ladder falls and can be picked up")

	print("-- jungle sapling")
	var sap := base + Vector3i(-3, 0, 4)
	use(top_target(sap + Vector3i(0, -1, 0)), "jungle_sapling")
	check(W.get_block_v(sap) == B("jungle_sapling"), "a jungle sapling planted on grass")
	use(top_target(sap), "bone_meal")
	var h := 0
	while W.get_block(sap.x, sap.y + h, sap.z) == B("jungle_log"):
		h += 1
	var crown := 0
	for dz in range(-3, 4):
		for dx in range(-3, 4):
			for y in range(sap.y + h - 3, sap.y + h + 3):
				if W.get_block(sap.x + dx, y, sap.z + dz) == B("jungle_leaves"):
					crown += 1
	check(h >= 6 and crown > 30, "bone meal grows it into a jungle tree (%d logs, %d leaves)" % [h, crown])

	print("-- melons and recipes")
	await clear_drops()
	var mel := base + Vector3i(2, 0, -3)
	W.set_block(mel.x, mel.y, mel.z, B("melon"))
	s.break_block(p, mel, "wooden_axe")
	await wait(0.3)
	var slices := drops_of("melon_slice")
	check(slices >= 3 and slices <= 7, "a melon breaks into 3 to 7 slices (%d)" % slices)
	hold("melon_slice", 4)
	p.hunger = 10.0
	s.player_eat("melon_slice")
	check(is_equal_approx(p.hunger, 12.0) and p.inventory.count("melon_slice") == 3, "a slice is eaten: +2 hunger")
	p.inventory.clear()
	p.inventory.add_item("jungle_log", 2)
	var r := recipe("jungle_planks", "none")
	check(not r.is_empty() and Crafting.craft(r, p.inventory, 1) >= 0 and p.inventory.count("jungle_planks") == 4, "a jungle log makes 4 jungle planks")
	p.inventory.add_item("jungle_planks", 4)
	r = recipe("crafting_table", "none")
	check(not r.is_empty() and Crafting.craft(r, p.inventory, 1) >= 0 and p.inventory.has("crafting_table"), "jungle planks count as planks (crafting table)")
	p.inventory.clear()
	p.inventory.add_item("melon_slice", 9)
	r = recipe("melon", "crafting_table")
	check(not r.is_empty() and Crafting.craft(r, p.inventory, 1) >= 0 and p.inventory.count("melon") == 1, "9 slices make a melon")
	p.inventory.add_item("stone_bricks", 1)
	p.inventory.add_item("vine", 1)
	r = recipe("mossy_stone_bricks", "none")
	check(not r.is_empty() and Crafting.craft(r, p.inventory, 1) >= 0 and p.inventory.count("mossy_stone_bricks") == 1, "stone bricks and a vine make mossy stone bricks")
	check(Registry.smelt_result("stone_bricks").get("output", "") == "cracked_stone_bricks", "smelting stone bricks cracks them")
	check(MobSpawner.ANIMALS.has(MobSpawner.JUNGLE), "animals live in the jungle")
	s.world.shutdown()
	s.queue_free()
	await wait(0.3)
	SaveManager.delete_world(id)


func run(t: SceneTree) -> int:
	tree = t
	RenderingServer.render_loop_enabled = false  # no GPU here; logic still runs
	check_generation()
	await check_world()
	return fails
