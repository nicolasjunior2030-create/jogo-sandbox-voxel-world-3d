class_name Structures
extends RefCounted
## Deterministic structure placement. Every structure is defined by its world
## position (derived from a seeded grid cell), so each chunk can independently
## stamp only the part of the structure that falls inside it.

var gen: GeneratorBase
var seed: int
var B: Dictionary

const VILLAGE_CELL := 352
const RUIN_CELL := 176
const TOWER_CELL := 240
const TEMPLE_CELL := 272
const DUNGEON_CELL := 64
const FORTRESS_CELL := 192
const SPIRE_CELL := 256
const JUNGLE_TEMPLE_CELL := 256
const MINESHAFT_CELL := 224
const MINESHAFT_REACH := 72     # how far corridors run from the central room

# mineshaft plans are worked out once and shared by the chunks they cross
# (chunks are generated on worker threads, hence the lock)
var _shaft_cache := {}
var _shaft_lock := Mutex.new()

# chunk being stamped
var _chunk: Chunk
var _ox := 0
var _oz := 0
var _blocks: PackedByteArray


func _init(g: GeneratorBase) -> void:
	gen = g
	seed = g.seed
	B = g.B


# ------------------------------------------------------------------ placement grid
func _cell_point(cx: int, cz: int, cell: int, salt: int, margin: int) -> Vector3i:
	## returns (x, z, valid) for the structure of a grid cell
	var h := Voxel.hash3(cx, salt, cz, seed)
	var x := cx * cell + margin + h % (cell - margin * 2)
	var z := cz * cell + margin + (h / 7919) % (cell - margin * 2)
	return Vector3i(x, z, h % 1000)


func _cells_near(chunk_key: Vector2i, cell: int, radius: int) -> Array:
	var x0 := chunk_key.x * 16 - radius
	var z0 := chunk_key.y * 16 - radius
	var x1 := chunk_key.x * 16 + 15 + radius
	var z1 := chunk_key.y * 16 + 15 + radius
	var out: Array = []
	for cz in range(floori(float(z0) / cell), floori(float(z1) / cell) + 1):
		for cx in range(floori(float(x0) / cell), floori(float(x1) / cell) + 1):
			out.append(Vector2i(cx, cz))
	return out


func _overlaps(chunk_key: Vector2i, x: int, z: int, radius: int) -> bool:
	var x0 := chunk_key.x * 16
	var z0 := chunk_key.y * 16
	return x + radius >= x0 and x - radius <= x0 + 15 and z + radius >= z0 and z - radius <= z0 + 15


func village_at_cell(c: Vector2i) -> Dictionary:
	if gen.dimension != Voxel.DIM_OVERWORLD:
		return {}
	var p := _cell_point(c.x, c.y, VILLAGE_CELL, 101, 64)
	if p.z > 700:
		return {}
	var og := gen as OverworldGenerator
	var col := og.column(p.x, p.y)
	var biome: int = col[1]
	var h: int = col[0]
	if not biome in [OverworldGenerator.PLAINS, OverworldGenerator.DESERT, OverworldGenerator.SNOWY, OverworldGenerator.FOREST]:
		return {}
	if h <= Voxel.SEA_LEVEL + 1 or h > Voxel.SEA_LEVEL + 24:
		return {}
	return {"x": p.x, "z": p.y, "y": h, "biome": biome, "id": "v%d_%d" % [c.x, c.y]}


func villages_near(chunk_key: Vector2i, radius: int = 48) -> Array:
	var out: Array = []
	for c in _cells_near(chunk_key, VILLAGE_CELL, radius):
		var v := village_at_cell(c)
		if not v.is_empty() and _overlaps(chunk_key, v["x"], v["z"], radius):
			out.append(v)
	return out


func exclusion_zones(chunk_key: Vector2i) -> Array:
	var zones: Array = []
	for v in villages_near(chunk_key, 46):
		zones.append(Vector3(v["x"], v["z"], 40))
	for t in jungle_temples_near(chunk_key, 15):
		zones.append(Vector3(t["x"], t["z"], 12))
	return zones


# ------------------------------------------------------------------ stamping helpers
func _begin(chunk: Chunk) -> void:
	_chunk = chunk
	_ox = chunk.key.x * 16
	_oz = chunk.key.y * 16
	_blocks = chunk.blocks


func put(x: int, y: int, z: int, id: int) -> void:
	var lx := x - _ox
	var lz := z - _oz
	if lx < 0 or lx > 15 or lz < 0 or lz > 15 or y < 0 or y >= Voxel.HEIGHT:
		return
	_blocks[(y << 8) | (lz << 4) | lx] = id


func put_if_air(x: int, y: int, z: int, id: int) -> void:
	var lx := x - _ox
	var lz := z - _oz
	if lx < 0 or lx > 15 or lz < 0 or lz > 15 or y < 0 or y >= Voxel.HEIGHT:
		return
	var i := (y << 8) | (lz << 4) | lx
	var cur := _blocks[i]
	if cur == 0 or Registry.replaceable[cur] != 0:
		_blocks[i] = id


func get_b(x: int, y: int, z: int) -> int:
	var lx := x - _ox
	var lz := z - _oz
	if lx < 0 or lx > 15 or lz < 0 or lz > 15 or y < 0 or y >= Voxel.HEIGHT:
		return -1
	return _blocks[(y << 8) | (lz << 4) | lx]


func inside(x: int, z: int) -> bool:
	return x >= _ox and x <= _ox + 15 and z >= _oz and z <= _oz + 15


func fill(x0: int, y0: int, z0: int, x1: int, y1: int, z1: int, id: int) -> void:
	for y in range(mini(y0, y1), maxi(y0, y1) + 1):
		for z in range(maxi(mini(z0, z1), _oz), mini(maxi(z0, z1), _oz + 15) + 1):
			for x in range(maxi(mini(x0, x1), _ox), mini(maxi(x0, x1), _ox + 15) + 1):
				put(x, y, z, id)


func put_meta(x: int, y: int, z: int, v: int) -> void:
	if inside(x, z) and y >= 0 and y < Voxel.HEIGHT:
		_chunk.meta[Voxel.idx(x - _ox, y, z - _oz)] = v


func chest(x: int, y: int, z: int, table: String, rng: RandomNumberGenerator, facing: int = 0) -> void:
	if not inside(x, z):
		return
	put(x, y, z, B["chest"])
	put_meta(x, y, z, facing)
	_chunk.block_entities[Vector3i(x, y, z)] = {"type": "chest", "items": Loot.roll(table, rng)}


func spawner(x: int, y: int, z: int, mob: String) -> void:
	if not inside(x, z):
		return
	put(x, y, z, B["spawner"])
	_chunk.block_entities[Vector3i(x, y, z)] = {"type": "spawner", "mob": mob, "cooldown": 0.0}


func npc(type: String, x: float, y: float, z: float, data: Dictionary) -> void:
	if not inside(floori(x), floori(z)):
		return
	var d := data.duplicate()
	d["type"] = type
	d["pos"] = [x, y, z]
	_chunk.pending_mobs.append(d)


func foundation(x: int, z: int, floor_y: int, id: int) -> void:
	if not inside(x, z):
		return
	var ground := gen.surface_height(x, z)
	var y := floor_y - 1
	var n := 0
	while y > ground - 1 and y > 0 and n < 12:
		var b := get_b(x, y, z)
		if b != 0 and Registry.liquid[b] == 0 and Registry.replaceable[b] == 0 and y <= ground:
			break
		put(x, y, z, id)
		y -= 1
		n += 1


# ------------------------------------------------------------------ main entry
func apply(chunk: Chunk) -> void:
	_begin(chunk)
	match gen.dimension:
		Voxel.DIM_OVERWORLD:
			_apply_overworld(chunk.key)
		Voxel.DIM_VOLCANIC:
			_apply_volcanic(chunk.key)
		Voxel.DIM_MYSTIC:
			_apply_mystic(chunk.key)
	chunk.blocks = _blocks


func _apply_overworld(key: Vector2i) -> void:
	for v in villages_near(key, 48):
		_build_village(v)
	# ruins
	for c in _cells_near(key, RUIN_CELL, 8):
		var p := _cell_point(c.x, c.y, RUIN_CELL, 202, 16)
		if p.z < 450 and _overlaps(key, p.x, p.y, 8):
			_build_ruin(p.x, p.y, p.z)
	# towers
	for c in _cells_near(key, TOWER_CELL, 5):
		var p := _cell_point(c.x, c.y, TOWER_CELL, 303, 16)
		if p.z < 380 and _overlaps(key, p.x, p.y, 5):
			_build_tower(p.x, p.y, p.z)
	# desert temples
	for c in _cells_near(key, TEMPLE_CELL, 8):
		var p := _cell_point(c.x, c.y, TEMPLE_CELL, 404, 16)
		if p.z < 600 and _overlaps(key, p.x, p.y, 8):
			_build_temple(p.x, p.y, p.z)
	# jungle temples
	for t in jungle_temples_near(key, 9):
		_build_jungle_temple(t)
	# abandoned mineshafts (before dungeons, so their rooms stay whole)
	for c in _cells_near(key, MINESHAFT_CELL, MINESHAFT_REACH):
		var m := mineshaft_at_cell(c)
		if not m.is_empty() and _overlaps(key, m["x"], m["z"], MINESHAFT_REACH):
			_build_mineshaft(m)
	# dungeons
	for c in _cells_near(key, DUNGEON_CELL, 5):
		var p := _cell_point(c.x, c.y, DUNGEON_CELL, 505, 8)
		if p.z < 420 and _overlaps(key, p.x, p.y, 5):
			_build_dungeon(p.x, p.y, p.z)


# ------------------------------------------------------------------ villages
func _style(biome: int) -> Dictionary:
	if biome == OverworldGenerator.DESERT:
		return {"floor": B["sandstone"], "wall": B["sandstone"], "corner": B["sandstone"], "roof": B["sandstone"],
			"found": B["sandstone"], "path": B["sandstone"], "slab": B["stone_slab"]}
	if biome == OverworldGenerator.SNOWY:
		return {"floor": B["spruce_planks"], "wall": B["spruce_planks"], "corner": B["spruce_log"], "roof": B["cobblestone"],
			"found": B["cobblestone"], "path": B["path"], "slab": B["stone_slab"]}
	return {"floor": B["oak_planks"], "wall": B["oak_planks"], "corner": B["oak_log"], "roof": B["spruce_planks"],
		"found": B["cobblestone"], "path": B["path"], "slab": B["oak_slab"]}


func _village_plan(v: Dictionary) -> Array:
	## deterministic list of buildings [{type, x, z, w, d, rot}]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(v["id"]) + str(seed))
	var plan: Array = []
	var dirs := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]
	var kinds := ["house", "house", "house", "big_house", "farm", "farm", "smithy", "library", "house", "big_house", "church"]
	var placed_church := false
	for di in 4:
		var d: Vector2i = dirs[di]
		var length := rng.randi_range(18, 30)
		plan.append({"type": "road", "x": v["x"], "z": v["z"], "dx": d.x, "dz": d.y, "len": length})
		var t := 7
		var side := 1
		while t < length - 2:
			var kind: String = kinds[rng.randi_range(0, kinds.size() - 1)]
			if kind == "church":
				if placed_church:
					kind = "house"
				placed_church = true
			var size: Vector2i = {"house": Vector2i(5, 5), "big_house": Vector2i(7, 7), "farm": Vector2i(9, 7), "smithy": Vector2i(7, 6),
				"library": Vector2i(7, 7), "church": Vector2i(5, 7)}[kind]
			var perp := Vector2i(-d.y, d.x) * side
			var cx: int = v["x"] + d.x * t + perp.x * (3 + maxi(size.x, size.y) / 2)
			var cz: int = v["z"] + d.y * t + perp.y * (3 + maxi(size.x, size.y) / 2)
			# rotation so the front (local -z) faces the road
			var rot := 0
			if perp == Vector2i(0, 1):
				rot = 0
			elif perp == Vector2i(-1, 0):
				rot = 1
			elif perp == Vector2i(0, -1):
				rot = 2
			else:
				rot = 3
			plan.append({"type": kind, "x": cx, "z": cz, "w": size.x, "d": size.y, "rot": rot, "i": plan.size(),
				"prof": ["farmer", "fisherman", "butcher"][rng.randi_range(0, 2)]})
			t += maxi(size.x, size.y) + 2
			side = -side
	return plan


func _build_village(v: Dictionary) -> void:
	var st := _style(v["biome"])
	var plan := _village_plan(v)
	var vx: int = v["x"]
	var vz: int = v["z"]
	# roads
	for p in plan:
		if p["type"] != "road":
			continue
		for t in range(0, int(p["len"])):
			for w in range(-1, 2):
				var x: int = vx + int(p["dx"]) * t + (int(p["dz"]) * w)
				var z: int = vz + int(p["dz"]) * t + (int(p["dx"]) * w)
				if not inside(x, z):
					continue
				var h := gen.surface_height(x, z)
				if h <= Voxel.SEA_LEVEL:
					put(x, Voxel.SEA_LEVEL, z, st["floor"])
				else:
					put(x, h, z, st["path"])
					for yy in range(h + 1, h + 4):
						var b := get_b(x, yy, z)
						if b > 0 and Registry.replaceable[b] != 0:
							put(x, yy, z, 0)
				if t == int(p["len"]) - 1 and w == 0 and h > Voxel.SEA_LEVEL:
					put(x, h + 1, z, B["fence"])
					put(x, h + 2, z, B["fence"])
					put(x, h + 3, z, B["torch"])
	# well at center
	var y0: int = v["y"]
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			foundation(vx + dx, vz + dz, y0 + 1, st["found"])
			put(vx + dx, y0, vz + dz, st["found"])
			for yy in range(y0 + 1, y0 + 5):
				put(vx + dx, yy, vz + dz, 0)
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			put(vx + dx, y0, vz + dz, B["water"])
			put(vx + dx, y0 - 1, vz + dz, B["water"])
			put(vx + dx, y0 - 2, vz + dz, st["found"])
	for c in [Vector2i(-2, -2), Vector2i(2, -2), Vector2i(-2, 2), Vector2i(2, 2)]:
		put(vx + c.x, y0 + 1, vz + c.y, B["fence"])
		put(vx + c.x, y0 + 2, vz + c.y, B["fence"])
	for dz in range(-2, 3):
		for dx in range(-2, 3):
			put(vx + dx, y0 + 3, vz + dz, st["slab"])
	put(vx, y0 + 4, vz, B["lumen_crystal"])
	# buildings
	for p in plan:
		if p["type"] == "road":
			continue
		var floor_y := gen.surface_height(int(p["x"]), int(p["z"]))
		floor_y = maxi(floor_y, Voxel.SEA_LEVEL + 1)
		_build_building(p, floor_y, st, v)


func _xf(p: Dictionary, lx: int, lz: int) -> Vector2i:
	## local building coords -> world (front of building = local z == 0)
	var w: int = p["w"]
	var d: int = p["d"]
	var ox: int = int(p["x"]) - w / 2
	var oz: int = int(p["z"]) - d / 2
	match int(p["rot"]):
		0: return Vector2i(ox + lx, oz + lz)
		1: return Vector2i(ox + (d - 1 - lz), oz + lx)
		2: return Vector2i(ox + (w - 1 - lx), oz + (d - 1 - lz))
		_: return Vector2i(ox + lz, oz + (w - 1 - lx))


func _bput(p: Dictionary, lx: int, y: int, lz: int, id: int) -> void:
	var w := _xf(p, lx, lz)
	put(w.x, y, w.y, id)


func _door(p: Dictionary, lx: int, y: int, lz: int) -> void:
	var axis := "x" if int(p["rot"]) % 2 == 0 else "z"
	_bput(p, lx, y, lz, B["door_%s_closed_lower" % axis])
	_bput(p, lx, y + 1, lz, B["door_%s_closed_upper" % axis])


func _build_building(p: Dictionary, y0: int, st: Dictionary, v: Dictionary) -> void:
	var w: int = p["w"]
	var d: int = p["d"]
	var kind: String = p["type"]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(str(v["id"]) + kind + str(p["i"]))
	var uid := "%s_b%d" % [v["id"], int(p["i"])]
	# foundation & clear volume
	var height := 7 if kind != "church" else 13
	for lz in d:
		for lx in w:
			var wp := _xf(p, lx, lz)
			foundation(wp.x, wp.y, y0, st["found"])
			for yy in range(y0 + 1, y0 + height + 1):
				put(wp.x, yy, wp.y, 0)
	if kind == "farm":
		for lz in d:
			for lx in w:
				var edge := lx == 0 or lz == 0 or lx == w - 1 or lz == d - 1
				if edge:
					_bput(p, lx, y0, lz, B["oak_log"])
				elif lx == w / 2:
					_bput(p, lx, y0, lz, B["water"])
				else:
					_bput(p, lx, y0, lz, B["farmland"])
					_bput(p, lx, y0 + 1, lz, B["wheat_%d" % rng.randi_range(1, 3)])
		var c := _xf(p, w / 2, 0)
		npc("villager", c.x + 0.5, y0 + 1.1, c.y - 1.5, {"profession": "farmer", "home": [c.x, y0 + 1, c.y - 1], "uid": uid})
		return
	# floor
	for lz in d:
		for lx in w:
			_bput(p, lx, y0, lz, st["floor"] if kind != "smithy" else B["cobblestone"])
	var wall_h := 3 if kind != "church" else 6
	var wall: int = st["wall"] if kind != "smithy" else B["cobblestone"]
	if kind == "church":
		wall = B["cobblestone"]
	for yy in range(1, wall_h + 1):
		for lz in d:
			for lx in w:
				var edge := lx == 0 or lz == 0 or lx == w - 1 or lz == d - 1
				if not edge:
					continue
				var corner := (lx == 0 or lx == w - 1) and (lz == 0 or lz == d - 1)
				var b: int = st["corner"] if corner else wall
				if not corner and yy == 2 and ((lz == d / 2 and (lx == 0 or lx == w - 1)) or (lx != w / 2 and lz == d - 1 and lx % 2 == 1)):
					b = B["glass"]
				if kind == "smithy" and lz == 0 and not corner:
					b = 0  # open front
				_bput(p, lx, y0 + yy, lz, b)
	if kind != "smithy":
		_door(p, w / 2, y0 + 1, 0)
	# roof (stepped pyramid)
	var ry := y0 + wall_h + 1
	var inset := 0
	while inset <= mini(w, d) / 2:
		for lz in range(inset, d - inset):
			for lx in range(inset, w - inset):
				_bput(p, lx, ry, lz, st["roof"] if inset < mini(w, d) / 2 else st["slab"])
		ry += 1
		inset += 1
	# interior
	var home := _xf(p, w / 2, d / 2)
	var prof: String = p["prof"]
	match kind:
		"house":
			_bput(p, 1, y0 + 1, d - 2, B["bed"])
			_bput(p, w - 2, y0 + 1, d - 2, B["crafting_table"])
			_bput(p, w - 2, y0 + 2, d - 2, B["torch"])
			if rng.randf() < 0.5:
				var cp := _xf(p, 1, 1)
				chest(cp.x, y0 + 1, cp.y, "village_house", rng)
		"big_house":
			_bput(p, 1, y0 + 1, d - 2, B["bed"])
			_bput(p, 2, y0 + 1, d - 2, B["bed"])
			_bput(p, w - 2, y0 + 1, d - 2, B["furnace"])
			_bput(p, w - 2, y0 + 1, d - 3, B["crafting_table"])
			_bput(p, w - 2, y0 + 2, d - 3, B["torch"])
			var cp := _xf(p, 1, 1)
			chest(cp.x, y0 + 1, cp.y, "village_house", rng)
		"smithy":
			_bput(p, 1, y0 + 1, d - 2, B["furnace"])
			_bput(p, 2, y0 + 1, d - 2, B["furnace"])
			_bput(p, w - 2, y0 + 1, d - 2, B["iron_block"] if rng.randf() < 0.2 else B["cobblestone"])
			_bput(p, w - 2, y0 + 2, d - 2, B["torch"])
			var cp := _xf(p, w - 2, 2)
			chest(cp.x, y0 + 1, cp.y, "smithy", rng)
			prof = "blacksmith"
		"library":
			for lx in range(1, w - 1):
				_bput(p, lx, y0 + 1, d - 2, B["bookshelf"])
				_bput(p, lx, y0 + 2, d - 2, B["bookshelf"])
			_bput(p, 1, y0 + 1, 2, B["crafting_table"])
			_bput(p, 1, y0 + 2, 2, B["torch"])
			prof = "librarian"
		"church":
			_bput(p, w / 2, y0 + 1, d - 2, B["gold_block"] if rng.randf() < 0.3 else B["stone_bricks"])
			_bput(p, w / 2, y0 + 2, d - 2, B["lumen_crystal"])
			for yy in range(wall_h + 1, wall_h + 6):
				_bput(p, 0, y0 + yy, d - 1, B["cobblestone"])
				_bput(p, w - 1, y0 + yy, d - 1, B["cobblestone"])
			prof = "cleric"
	npc("villager", home.x + 0.5, y0 + 1.1, home.y + 0.5, {"profession": prof, "home": [home.x, y0 + 1, home.y], "uid": uid})


# ------------------------------------------------------------------ other overworld structures
func _build_ruin(x: int, z: int, salt: int) -> void:
	var og := gen as OverworldGenerator
	var col := og.column(x, z)
	if col[0] <= Voxel.SEA_LEVEL or col[1] in [OverworldGenerator.OCEAN, OverworldGenerator.RIVER, OverworldGenerator.PEAKS]:
		return
	var y0: int = col[0]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(x, salt, z))
	var w := rng.randi_range(5, 8)
	var d := rng.randi_range(5, 8)
	for dz in range(-d, d + 1):
		for dx in range(-w, w + 1):
			var edge := absi(dx) == w or absi(dz) == d
			var px := x + dx
			var pz := z + dz
			if not inside(px, pz):
				continue
			var gy := gen.surface_height(px, pz)
			put(px, gy, pz, B["mossy_cobblestone"] if rng.randf() < 0.4 else B["stone_bricks"])
			if edge:
				var hh := rng.randi_range(0, 4)
				for yy in range(1, hh + 1):
					put(px, gy + yy, pz, B["mossy_cobblestone"] if rng.randf() < 0.35 else B["stone_bricks"])
			elif rng.randf() < 0.05:
				put(px, gy + 1, pz, B["cobweb"])
	chest(x, gen.surface_height(x, z) + 1, z, "ruins", rng)


func _build_tower(x: int, z: int, salt: int) -> void:
	var og := gen as OverworldGenerator
	var col := og.column(x, z)
	if col[0] <= Voxel.SEA_LEVEL + 1 or col[1] in [OverworldGenerator.OCEAN, OverworldGenerator.RIVER, OverworldGenerator.DESERT, OverworldGenerator.SWAMP, OverworldGenerator.BEACH]:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(x, salt, z))
	var y0: int = col[0]
	var H := 18
	for dz in range(-3, 4):
		for dx in range(-3, 4):
			if absi(dx) == 3 and absi(dz) == 3:
				continue
			var px := x + dx
			var pz := z + dz
			if not inside(px, pz):
				continue
			foundation(px, pz, y0, B["cobblestone"])
			var wall := absi(dx) == 3 or absi(dz) == 3 or (absi(dx) == 2 and absi(dz) == 3) or (absi(dx) == 3 and absi(dz) == 2)
			put(px, y0, pz, B["cobblestone"])
			for yy in range(1, H):
				if wall:
					var b: int = B["mossy_cobblestone"] if rng.randf() < 0.3 else B["cobblestone"]
					if yy % 6 == 3 and (dx == 0 or dz == 0):
						b = 0 if rng.randf() < 0.6 else B["glass"]
					if yy >= H - 1 and (dx + dz) % 2 == 0:
						b = 0
					put(px, y0 + yy, pz, b)
				else:
					var b2 := 0
					if yy == 6 or yy == 12 or yy == H - 2:
						b2 = B["oak_planks"]
					put(px, y0 + yy, pz, b2)
	# door gap and ladder along the north inner wall
	put(x, y0 + 1, z - 3, 0)
	put(x, y0 + 2, z - 3, 0)
	for yy in range(1, H - 1):
		put(x + 2, y0 + yy, z, B["ladder_e"])
	put(x - 1, y0 + 13, z - 1, B["torch"])
	chest(x - 1, y0 + H - 1, z + 1, "tower", rng)
	npc("skeleton", x + 0.5, y0 + 13.1, z + 0.5, {"uid": "tower_%d_%d" % [x, z]})


func _build_temple(x: int, z: int, salt: int) -> void:
	var og := gen as OverworldGenerator
	var col := og.column(x, z)
	if col[1] != OverworldGenerator.DESERT or col[0] <= Voxel.SEA_LEVEL:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(x, salt, z))
	var y0: int = col[0]
	var R := 7
	for layer in range(0, R + 1):
		var r := R - layer
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var px := x + dx
				var pz := z + dz
				if layer == 0:
					foundation(px, pz, y0, B["sandstone"])
				var hollow := layer >= 1 and layer <= 3 and absi(dx) < r - 1 and absi(dz) < r - 1
				put(px, y0 + layer, pz, 0 if hollow else B["sandstone"])
	# entrance
	for yy in range(1, 3):
		for dz in range(-R, -R + 3):
			put(x, y0 + yy, z + dz, 0)
	# decorated floor
	for dz in range(-3, 4):
		for dx in range(-3, 4):
			if (absi(dx) + absi(dz)) % 3 == 0:
				put(x + dx, y0, z + dz, B["wool_yellow"] if (dx + dz) % 2 == 0 else B["wool_blue"])
	put(x, y0 + 3, z, B["lumen_crystal"])
	chest(x - 3, y0 + 1, z + 3, "temple", rng)
	chest(x + 3, y0 + 1, z + 3, "temple", rng)
	npc("zombie", x + 0.5, y0 + 1.1, z + 0.5, {"uid": "temple_%d_%d" % [x, z]})


func _build_dungeon(x: int, z: int, salt: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(x, salt, z))
	var y0 := rng.randi_range(12, 36)
	if gen.surface_height(x, z) < y0 + 8:
		return
	for dy in range(-1, 6):
		for dz in range(-5, 6):
			for dx in range(-5, 6):
				var wall := dy == -1 or dy == 5 or absi(dx) == 5 or absi(dz) == 5
				var px := x + dx
				var pz := z + dz
				if not inside(px, pz):
					continue
				if wall:
					var cur := get_b(px, y0 + dy, pz)
					if cur == 0 and dy >= 0 and dy < 5 and rng.randf() < 0.15:
						continue  # leave openings into caves
					put(px, y0 + dy, pz, B["mossy_cobblestone"] if rng.randf() < 0.45 else B["cobblestone"])
				else:
					put(px, y0 + dy, pz, 0)
	spawner(x, y0, z, ["zombie", "skeleton", "spider"][rng.randi_range(0, 2)])
	chest(x - 4, y0, z, "dungeon", rng)
	chest(x + 4, y0, z + 2, "dungeon", rng)
	put(x + 3, y0, z - 3, B["torch"])


# ------------------------------------------------------------------ jungle temples
func jungle_temple_at_cell(c: Vector2i) -> Dictionary:
	if gen.dimension != Voxel.DIM_OVERWORLD:
		return {}
	var p := _cell_point(c.x, c.y, JUNGLE_TEMPLE_CELL, 606, 20)
	if p.z >= 650:
		return {}
	var col := (gen as OverworldGenerator).column(p.x, p.y)
	if col[1] != OverworldGenerator.JUNGLE or col[0] <= Voxel.SEA_LEVEL + 1:
		return {}
	return {"x": p.x, "z": p.y, "y": col[0]}


func jungle_temples_near(chunk_key: Vector2i, radius: int) -> Array:
	var out: Array = []
	for c in _cells_near(chunk_key, JUNGLE_TEMPLE_CELL, radius):
		var t := jungle_temple_at_cell(c)
		if not t.is_empty() and _overlaps(chunk_key, t["x"], t["z"], radius):
			out.append(t)
	return out


## Old stone in four kinds, picked per block so every chunk agrees.
func _old_stone(x: int, y: int, z: int) -> int:
	var h := Voxel.hash3(x, y, z, seed + 611) % 20
	if h < 7:
		return B["cobblestone"]
	if h < 13:
		return B["mossy_cobblestone"]
	if h < 18:
		return B["mossy_stone_bricks"]
	return B["cracked_stone_bricks"]


## Vine block hanging on the wall in direction d (x, z) from it.
func _vine_toward(d: Vector2i) -> int:
	if d == Vector2i(0, -1):
		return B["vine_n"]
	if d == Vector2i(1, 0):
		return B["vine_e"]
	if d == Vector2i(0, 1):
		return B["vine_s"]
	return B["vine_w"]


## Two floors and a hidden cellar of mossy stone. Ground floor: a chest and
## a ladder up; upper floor: a chest; cellar (through a hatch): the best
## chest, guarded by a spider spawner among cobwebs.
func _build_jungle_temple(t: Dictionary) -> void:
	var x: int = t["x"]
	var z: int = t["z"]
	var y0: int = t["y"]
	const HX := 5
	const HZ := 6
	# clear the site, then the platform and its foundation
	for dz in range(-HZ - 2, HZ + 3):
		for dx in range(-HX - 2, HX + 3):
			var px := x + dx
			var pz := z + dz
			if not inside(px, pz):
				continue
			for yy in range(y0 + 1, y0 + 13):
				put(px, yy, pz, 0)
			if absi(dx) <= HX + 1 and absi(dz) <= HZ + 1:
				put(px, y0, pz, _old_stone(px, y0, pz))
				foundation(px, pz, y0, _old_stone(px, y0 - 1, pz))
	for dz in range(-HZ, HZ + 1):
		for dx in range(-HX, HX + 1):
			var px := x + dx
			var pz := z + dz
			if not inside(px, pz):
				continue
			var outer := absi(dx) == HX or absi(dz) == HZ
			var upper := absi(dx) <= HX - 1 and absi(dz) <= HZ - 1
			var upper_wall := upper and (absi(dx) == HX - 1 or absi(dz) == HZ - 1)
			for yy in range(y0 + 1, y0 + 5):
				put(px, yy, pz, _old_stone(px, yy, pz) if outer else 0)
			put(px, y0 + 5, pz, _old_stone(px, y0 + 5, pz))           # floor of the upper level
			if upper:
				for yy in range(y0 + 6, y0 + 9):
					put(px, yy, pz, _old_stone(px, yy, pz) if upper_wall else 0)
				put(px, y0 + 9, pz, _old_stone(px, y0 + 9, pz))       # roof
			if absi(dx) <= 2 and absi(dz) <= 3:
				put(px, y0 + 10, pz, _old_stone(px, y0 + 10, pz))
			if absi(dx) <= 1 and absi(dz) <= 1:
				put(px, y0 + 11, pz, _old_stone(px, y0 + 11, pz))
	put(x, y0 + 11, z, B["lumen_crystal"])
	# entrances (front is -z), windows
	for dx in range(-1, 2):
		for yy in range(y0 + 1, y0 + 4):
			put(x + dx, yy, z - HZ, 0)
		for yy in range(y0 + 6, y0 + 8):
			put(x + dx, yy, z - HZ + 1, 0)
	for dz in [-3, 0, 3]:
		for yy in range(y0 + 2, y0 + 4):
			put(x - HX, yy, z + dz, 0)
			put(x + HX, yy, z + dz, 0)
	# pillars, and the ladder up (beside a pillar, through a hole in the floor)
	for p in [Vector2i(-2, -2), Vector2i(2, -2), Vector2i(-2, 2), Vector2i(4, 3)]:
		for yy in range(y0 + 1, y0 + 5):
			put(x + p.x, yy, z + p.y, _old_stone(x + p.x, yy, z + p.y))
	for yy in range(y0 + 1, y0 + 6):
		put(x + 3, yy, z + 3, B["ladder_e"])
	# cellar under the floor, reached through a hatch with a ladder
	for dz in range(-HZ + 1, HZ):
		for dx in range(-HX + 1, HX):
			var px := x + dx
			var pz := z + dz
			var wall := absi(dx) == HX - 1 or absi(dz) == HZ - 1
			for yy in range(y0 - 4, y0):
				put(px, yy, pz, _old_stone(px, yy, pz) if wall or yy == y0 - 4 else 0)
	for yy in range(y0 - 3, y0 + 1):
		put(x - 3, yy, z + 3, B["ladder_w"])
	for dz in range(-HZ + 2, HZ - 1):
		for dx in range(-HX + 2, HX - 1):
			if Voxel.hash3(x + dx, y0, z + dz, seed + 613) % 4 == 0 and not (dx == -3 and dz == 3):
				put(x + dx, y0 - 1, z + dz, B["cobweb"])
	spawner(x, y0 - 3, z - 1, "spider")
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(x, 606, z))
	chest(x + 2, y0 - 3, z + 3, "jungle_temple", rng)
	chest(x, y0 + 1, z + HZ - 1, "jungle_temple", rng)
	chest(x - 2, y0 + 6, z + HZ - 2, "jungle_temple", rng)
	for c in [Vector2i(-4, -5), Vector2i(4, -5), Vector2i(-4, 5)]:
		if Voxel.hash3(x + c.x, y0, z + c.y, seed + 617) % 3 != 0:
			put(x + c.x, y0 + 4, z + c.y, B["cobweb"])
	# vines down the outer walls
	for dz in range(-HZ, HZ + 1):
		for dx in range(-HX, HX + 1):
			var ring := 0
			if absi(dx) == HX or absi(dz) == HZ:
				ring = 1
			elif absi(dx) == HX - 1 or absi(dz) == HZ - 1:
				ring = 2
			if ring == 0:
				continue
			var out_d := Vector2i(signi(dx), 0) if absi(dx) == (HX if ring == 1 else HX - 1) else Vector2i(0, signi(dz))
			var top := y0 + (4 if ring == 1 else 8)
			var hv := Voxel.hash3(x + dx, top, z + dz, seed + 619)
			if hv % 100 >= 22:
				continue
			var vx := x + dx + out_d.x
			var vz := z + dz + out_d.y
			var vid := _vine_toward(-out_d)
			for k in 1 + hv % 4:
				if get_b(vx, top - k, vz) != 0:
					break
				put(vx, top - k, vz, vid)


# ------------------------------------------------------------------ abandoned mineshafts
const _MS_DIRS := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]


func mineshaft_at_cell(c: Vector2i) -> Dictionary:
	if gen.dimension != Voxel.DIM_OVERWORLD:
		return {}
	var p := _cell_point(c.x, c.y, MINESHAFT_CELL, 707, 24)
	if p.z >= 550:
		return {}
	var y := 14 + Voxel.hash3(p.x, 708, p.y, seed) % 14
	if gen.surface_height(p.x, p.y) < y + 14:
		return {}
	return {"x": p.x, "z": p.y, "y": y, "id": "m%d_%d" % [c.x, c.y]}


## Boxes are [x0, y0, z0, x1, y1, z1], inclusive, floor layer included (so
## no part lays its floor inside another).
static func _boxes_overlap(a: Array, b: Array) -> bool:
	return a[0] <= b[3] and b[0] <= a[3] and a[1] <= b[4] and b[1] <= a[4] and a[2] <= b[5] and b[2] <= a[5]


static func _plan_hits(plan: Array, box: Array, parent: int) -> bool:
	for i in plan.size():
		if i != parent and _boxes_overlap(plan[i]["box"], box):
			return true
	return false


## The whole layout of one mineshaft: a dirt room and a tree of corridors,
## crossings and stairways, laid out from the room by a seeded walk.
func mineshaft_plan(m: Dictionary) -> Array:
	_shaft_lock.lock()
	var cached = _shaft_cache.get(m["id"])
	_shaft_lock.unlock()
	if cached != null:
		return cached
	var x: int = m["x"]
	var y: int = m["y"]
	var z: int = m["z"]
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(x, 707, z))
	var plan: Array = [{"t": "room", "box": [x - 4, y - 1, z - 4, x + 4, y + 4, z + 4]}]
	var queue: Array = []
	for d: Vector2i in _MS_DIRS:
		if rng.randf() < 0.85:
			queue.append([Vector3i(x + d.x * 5, y, z + d.y * 5), d, 0, 0])
	while not queue.is_empty() and plan.size() < 44:
		var e: Array = queue.pop_front()
		var s: Vector3i = e[0]
		var d: Vector2i = e[1]
		var depth: int = e[2]
		var stairs := depth > 0 and s.y > 12 and rng.randf() < 0.18
		var n := rng.randi_range(4, 7) if stairs else 4 * rng.randi_range(2, 6) + 1
		var endp := s + Vector3i(d.x, 0, d.y) * (n - 1)
		if stairs:
			endp.y -= n - 1
		var w := Vector3i(absi(d.y), 0, absi(d.x))
		var box := [mini(s.x, endp.x) - w.x, endp.y - 1, mini(s.z, endp.z) - w.z,
			maxi(s.x, endp.x) + w.x, s.y + (3 if stairs else 2), maxi(s.z, endp.z) + w.z]
		if maxi(absi(box[0] - x), absi(box[3] - x)) > MINESHAFT_REACH - 2 \
				or maxi(absi(box[2] - z), absi(box[5] - z)) > MINESHAFT_REACH - 2 or endp.y < 6:
			continue
		if _plan_hits(plan, box, e[3]):
			continue
		var seg := {"t": "stairs" if stairs else "corr", "s": s, "d": d, "n": n, "box": box}
		if not stairs and rng.randf() < 0.25:
			seg["chest"] = rng.randi_range(1, n - 2)
		elif not stairs and n >= 9 and rng.randf() < 0.08:
			seg["spawner"] = rng.randi_range(3, n - 4)
		plan.append(seg)
		var idx := plan.size() - 1
		if depth >= 5:
			continue
		var r := rng.randf()
		if r < 0.5:
			var c := endp + Vector3i(d.x, 0, d.y) * 2
			var cbox := [c.x - 1, c.y - 1, c.z - 1, c.x + 1, c.y + 3, c.z + 1]
			if _plan_hits(plan, cbox, idx):
				continue
			plan.append({"t": "cross", "c": c, "box": cbox})
			var ci := plan.size() - 1
			for nd: Vector2i in [d, Vector2i(-d.y, d.x), Vector2i(d.y, -d.x)]:
				if rng.randf() < (0.75 if nd == d else 0.55):
					queue.append([c + Vector3i(nd.x, 0, nd.y) * 2, nd, depth + 1, ci])
		elif r < 0.8:
			queue.append([endp + Vector3i(d.x, 0, d.y), d, depth + 1, idx])
	_shaft_lock.lock()
	if _shaft_cache.size() > 32:
		_shaft_cache.clear()
	_shaft_cache[m["id"]] = plan
	_shaft_lock.unlock()
	return plan


func _build_mineshaft(m: Dictionary) -> void:
	for seg: Dictionary in mineshaft_plan(m):
		var b: Array = seg["box"]
		if b[3] < _ox or b[0] > _ox + 15 or b[5] < _oz or b[2] > _oz + 15:
			continue
		match seg["t"]:
			"room":
				for yy in range(b[1] + 1, b[4] + 1):
					fill(b[0], yy, b[2], b[3], yy, b[5], 0)
				fill(b[0], b[1], b[2], b[3], b[1], b[5], B["dirt"])
			"cross":
				for yy in range(b[1] + 1, b[4] + 1):
					fill(b[0], yy, b[2], b[3], yy, b[5], 0)
				_ms_floor(b[0], b[1], b[2], b[3], b[5])
				for corner in [Vector2i(b[0], b[2]), Vector2i(b[3], b[2]), Vector2i(b[0], b[5]), Vector2i(b[3], b[5])]:
					put(corner.x, b[4], corner.y, B["oak_planks"])
			"corr":
				_ms_corridor(seg)
			"stairs":
				_ms_stairs(seg)


## Planks under the open floor cells of a strip (bridges over caves and water).
func _ms_floor(x0: int, y: int, z0: int, x1: int, z1: int) -> void:
	for zz in range(z0, z1 + 1):
		for xx in range(x0, x1 + 1):
			var f := get_b(xx, y, zz)
			if f == 0 or (f > 0 and (Registry.liquid[f] != 0 or Registry.replaceable[f] != 0)):
				put(xx, y, zz, B["oak_planks"])


func _ms_corridor(seg: Dictionary) -> void:
	var s: Vector3i = seg["s"]
	var d: Vector2i = seg["d"]
	var n: int = seg["n"]
	var pp := Vector2i(absi(d.y), absi(d.x))
	for i in n:
		var cx := s.x + d.x * i
		var cz := s.z + d.y * i
		for w in range(-1, 2):
			var px := cx + pp.x * w
			var pz := cz + pp.y * w
			for h in 3:
				put(px, s.y + h, pz, 0)
			_ms_floor(px, s.y - 1, pz, px, pz)
		var hc := Voxel.hash3(cx, s.y, cz, seed + 717)
		if i % 4 == 2:
			for w in [-1, 1]:
				put(cx + pp.x * w, s.y, cz + pp.y * w, B["fence"])
				put(cx + pp.x * w, s.y + 1, cz + pp.y * w, B["fence"])
			for w in range(-1, 2):
				put(cx + pp.x * w, s.y + 2, cz + pp.y * w, B["oak_planks"])
			if hc % 8 == 0 and i + 1 < n:
				put(cx + d.x + pp.x, s.y, cz + d.y + pp.y, B["torch"])
		elif hc % 6 == 0:
			var w := 1 if (hc / 6) % 2 == 0 else -1
			put(cx + pp.x * w, s.y + 2, cz + pp.y * w, B["cobweb"])
	if seg.has("chest"):
		var i: int = seg["chest"]
		if i % 4 == 2:
			i += 1
		var w := 1 if i % 2 == 0 else -1
		var px := s.x + d.x * i + pp.x * w
		var pz := s.z + d.y * i + pp.y * w
		var crng := RandomNumberGenerator.new()
		crng.seed = hash(Vector3i(px, s.y, pz))
		chest(px, s.y, pz, "mineshaft", crng)
	if seg.has("spawner"):
		var i: int = seg["spawner"]
		var cx := s.x + d.x * i
		var cz := s.z + d.y * i
		for k in 16:
			var hv := Voxel.hash3(cx, s.y + k, cz, seed + 719)
			var along := (hv % 7) - 3
			var side := ((hv / 7) % 3) - 1
			var px := cx + d.x * along + pp.x * side
			var pz := cz + d.y * along + pp.y * side
			var py := s.y + (hv / 21) % 3
			if get_b(px, py, pz) == 0:
				put(px, py, pz, B["cobweb"])
		spawner(cx, s.y, cz, "spider")


func _ms_stairs(seg: Dictionary) -> void:
	var s: Vector3i = seg["s"]
	var d: Vector2i = seg["d"]
	var n: int = seg["n"]
	var pp := Vector2i(absi(d.y), absi(d.x))
	for i in n:
		var cx := s.x + d.x * i
		var cz := s.z + d.y * i
		var fy := s.y - i
		for w in range(-1, 2):
			var px := cx + pp.x * w
			var pz := cz + pp.y * w
			for h in 4:
				put(px, fy + h, pz, 0)
			var f := get_b(px, fy - 1, pz)
			if f == 0 or (f > 0 and Registry.liquid[f] != 0):
				put(px, fy - 1, pz, B["cobblestone"])


# ------------------------------------------------------------------ volcanic dimension
func _apply_volcanic(key: Vector2i) -> void:
	# spawn platform with return portal at (0, 0)
	if _overlaps(key, 0, 0, 4):
		var y0 := maxi(gen.surface_height(0, 0), 34)
		for dz in range(-3, 4):
			for dx in range(-3, 4):
				foundation(dx, dz, y0, B["basalt"])
				put(dx, y0, dz, B["basalt"])
				for yy in range(1, 5):
					put(dx, y0 + yy, dz, 0)
		put(0, y0 + 1, 2, B["ember_portal"])
		put(2, y0 + 1, -2, B["torch"])
		put(-2, y0 + 1, -2, B["torch"])
	for c in _cells_near(key, FORTRESS_CELL, 12):
		var p := _cell_point(c.x, c.y, FORTRESS_CELL, 606, 24)
		if c == Vector2i(0, 0):
			p = Vector3i(48, 40, 0)
		if p.z < 650 and _overlaps(key, p.x, p.y, 12):
			_build_fortress(p.x, p.y)


func _build_fortress(x: int, z: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(x, 606, z))
	var y0 := maxi(gen.surface_height(x, z), 36)
	var R := 11
	for dz in range(-R, R + 1):
		for dx in range(-R, R + 1):
			var px := x + dx
			var pz := z + dz
			if not inside(px, pz):
				continue
			foundation(px, pz, y0, B["basalt"])
			put(px, y0, pz, B["obsidian"] if (absi(dx) + absi(dz)) % 5 == 0 else B["basalt"])
			var edge := absi(dx) == R or absi(dz) == R
			for yy in range(1, 9):
				if edge:
					var b: int = B["basalt"]
					if yy == 8 and (dx + dz) % 2 == 0:
						b = 0
					if yy <= 3 and (dx == 0 or dz == 0):
						b = 0
					put(px, y0 + yy, pz, b)
				else:
					put(px, y0 + yy, pz, 0)
			if absi(dx) == 6 and absi(dz) == 6:
				for yy in range(1, 8):
					put(px, y0 + yy, pz, B["obsidian"])
				put(px, y0 + 8, pz, B["lumen_crystal"])
	put(x, y0 + 1, z, B["ember_altar"])
	for c in [Vector2i(-2, 0), Vector2i(2, 0), Vector2i(0, -2), Vector2i(0, 2)]:
		put(x + c.x, y0 + 1, z + c.y, B["magma"])
	chest(x - 8, y0 + 1, z + 8, "fortress", rng)
	chest(x + 8, y0 + 1, z - 8, "fortress", rng)
	npc("ember_imp", x + 5.5, y0 + 2.0, z + 5.5, {"uid": "fort_%d_%d_a" % [x, z]})
	npc("ash_walker", x - 5.5, y0 + 1.1, z - 5.5, {"uid": "fort_%d_%d_b" % [x, z]})


# ------------------------------------------------------------------ mystic dimension
func _apply_mystic(key: Vector2i) -> void:
	if _overlaps(key, 0, 0, 4):
		var y0 := 64
		put(0, y0 + 1, 2, B["mystic_portal"])
		put(2, y0 + 1, -2, B["lumen_crystal"])
		put(-2, y0 + 1, -2, B["lumen_crystal"])
	for c in _cells_near(key, SPIRE_CELL, 9):
		var p := _cell_point(c.x, c.y, SPIRE_CELL, 707, 32)
		if c == Vector2i(0, 0):
			p = Vector3i(0, 60, 0)
		if p.z < 650 and _overlaps(key, p.x, p.y, 9):
			_build_spire(p.x, p.y)


func _build_spire(x: int, z: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(x, 707, z))
	var y0 := 66
	# platform island
	for dz in range(-9, 10):
		for dx in range(-9, 10):
			var d2 := dx * dx + dz * dz
			if d2 > 81:
				continue
			var px := x + dx
			var pz := z + dz
			var depth := 4 + (81 - d2) / 12
			for yy in range(y0 - depth, y0):
				put(px, yy, pz, B["void_stone"])
			put(px, y0, pz, B["mystic_grass"] if d2 > 16 else B["crystal_block"])
			for yy in range(1, 12):
				put(px, y0 + yy, pz, 0)
	for k in 4:
		var a := k * PI / 2.0
		var cx := x + int(round(cos(a) * 6))
		var cz := z + int(round(sin(a) * 6))
		for yy in range(1, 9 + k):
			put(cx, y0 + yy, cz, B["crystal_block"] if yy % 3 else B["void_stone"])
	put(x, y0 + 1, z, B["mystic_altar"])
	chest(x + 3, y0 + 1, z + 3, "spire", rng)
	chest(x - 3, y0 + 1, z - 3, "spire", rng)
	npc("wisp", x + 4.5, y0 + 3.0, z - 4.5, {"uid": "spire_%d_%d" % [x, z]})
