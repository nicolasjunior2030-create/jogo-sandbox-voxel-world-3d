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
