class_name OverworldGenerator
extends GeneratorBase
## Main world: continents, oceans, islands, rivers, mountains, biomes, caves,
## ores, vegetation and structures (villages, ruins, temples, dungeons...).

# biome ids are saved with the chunks: only append new ones
enum { OCEAN, BEACH, PLAINS, FOREST, DESERT, SNOWY, MOUNTAINS, SWAMP, RIVER, PEAKS, ANCIENT_FOREST, FROZEN_OCEAN, ISLAND, JUNGLE }
const BIOME_NAMES := ["Oceano", "Praia", "Planície", "Floresta", "Deserto", "Tundra Nevada", "Montanhas", "Pântano",
	"Rio", "Picos Nevados", "Floresta Ancestral", "Oceano Congelado", "Ilha", "Selva"]

var n_cont: FastNoiseLite
var n_mount: FastNoiseLite
var n_mmask: FastNoiseLite
var n_detail: FastNoiseLite
var n_temp: FastNoiseLite
var n_humid: FastNoiseLite
var n_river: FastNoiseLite
var n_island: FastNoiseLite
var n_special: FastNoiseLite
var n_cave1: FastNoiseLite
var n_cave2: FastNoiseLite
var n_cheese: FastNoiseLite
var n_patch: FastNoiseLite
var structures: Structures

const SEA := Voxel.SEA_LEVEL


func _init(world_seed: int) -> void:
	super(world_seed)
	dimension = Voxel.DIM_OVERWORLD
	n_cont = make_noise(1, 0.0016, 4)
	n_mount = make_noise(2, 0.0045, 4, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, FastNoiseLite.FRACTAL_RIDGED)
	n_mmask = make_noise(3, 0.0022, 2)
	n_detail = make_noise(4, 0.018, 3)
	n_temp = make_noise(5, 0.0011, 2)
	n_humid = make_noise(6, 0.0013, 2)
	n_river = make_noise(7, 0.0021, 2)
	n_island = make_noise(8, 0.012, 2)
	n_special = make_noise(9, 0.0025, 2)
	n_cave1 = make_noise(10, 0.022, 1)
	n_cave2 = make_noise(11, 0.022, 1)
	n_cheese = make_noise(12, 0.028, 2)
	n_patch = make_noise(13, 0.06, 1)
	structures = Structures.new(self)


func configure(opts: Dictionary) -> void:
	super(opts)
	var sc := float(opts.get("biome_scale", 1.0))
	if sc != 1.0 and sc > 0.0:
		for n: FastNoiseLite in [n_cont, n_temp, n_humid, n_mmask, n_special]:
			n.frequency /= sc


func biome_name(id: int) -> String:
	return BIOME_NAMES[id] if id >= 0 and id < BIOME_NAMES.size() else "?"


func precipitation(biome: int, y: int) -> int:
	if biome == DESERT:
		return PRECIP_NONE
	if biome == SNOWY or biome == PEAKS or biome == FROZEN_OCEAN or y > SEA + 52:
		return PRECIP_SNOW
	return PRECIP_RAIN


## Returns [height:int, biome:int, tint:float, mountain_weight:float]
func column(x: int, z: int) -> Array:
	var c := n_cont.get_noise_2d(x, z) * 1.4
	var h: float
	if c < -0.25:
		h = SEA - 4 + (c + 0.25) * 55.0
	elif c < -0.1:
		h = lerp(float(SEA - 4), float(SEA + 2), (c + 0.25) / 0.15)
	else:
		h = SEA + 2 + (c + 0.1) * 28.0
	var mm := n_mmask.get_noise_2d(x, z) * 1.5
	var mw := smoothstep(-0.05, 0.3, c) * smoothstep(0.0, 0.45, mm)
	var ridge := 1.0 - absf(n_mount.get_noise_2d(x, z))
	ridge = ridge * ridge
	h += mw * ridge * 58.0
	var d := n_detail.get_noise_2d(x, z)
	h += d * (3.0 + 7.0 * mw)
	var t := n_temp.get_noise_2d(x, z) * 1.6
	var u := n_humid.get_noise_2d(x, z) * 1.6
	# swamp flattening
	var swamp := 0.0
	if u > 0.35 and t > -0.1 and c > -0.05 and mw < 0.25:
		swamp = smoothstep(0.35, 0.6, u) * (1.0 - mw * 4.0)
		h = lerp(h, SEA + 0.6 + d * 1.5, swamp)
	# rivers
	var r := absf(n_river.get_noise_2d(x, z))
	var is_river := false
	if c > -0.12 and r < 0.055:
		var k := r / 0.055
		k = k * k * (3.0 - 2.0 * k)
		var target := float(SEA - 3)
		if h > target:
			h = lerp(target, h, k)
		is_river = r < 0.03
	# islands
	var island := false
	if c < -0.32:
		var isl := n_island.get_noise_2d(x, z)
		if isl > 0.42:
			var ih := SEA - 6 + (isl - 0.42) * 70.0 * smoothstep(-0.32, -0.5, c)
			if ih > h:
				h = ih
				island = h > SEA
	var hi := clampi(int(h), 3, Voxel.HEIGHT - 6)
	# biome
	var biome := PLAINS
	var sp := n_special.get_noise_2d(x, z) * 1.6
	if hi < SEA - 1 and c < -0.08 and not is_river:
		biome = FROZEN_OCEAN if t < -0.45 else OCEAN
	elif is_river and hi <= SEA:
		biome = RIVER
	elif island:
		biome = ISLAND
	elif hi <= SEA + 1 and c < -0.02:
		biome = BEACH
	elif hi > SEA + 44:
		biome = PEAKS
	elif mw > 0.45 and hi > SEA + 16:
		biome = MOUNTAINS
	elif t > 0.35 and u < 0.05:
		biome = DESERT
	elif t < -0.38:
		biome = SNOWY
	elif swamp > 0.5:
		biome = SWAMP
	elif t > 0.3 and u > 0.15:
		biome = JUNGLE
	elif sp > 0.55 and u > -0.1:
		biome = ANCIENT_FOREST
	elif u > 0.0:
		biome = FOREST
	var tint := clampf(0.55 + u * 0.45 - maxf(0.0, t - 0.15) * 0.9, 0.0, 1.0)
	if biome == SNOWY or biome == PEAKS:
		tint = 0.3
	elif biome == SWAMP:
		tint = 0.85
	elif biome == ANCIENT_FOREST or biome == JUNGLE:
		tint = 0.95 if biome == ANCIENT_FOREST else 1.0
	elif biome == DESERT:
		tint = 0.0
	return [hi, biome, tint, mw]


func surface_height(x: int, z: int) -> int:
	return int(column(x, z)[0])


func find_spawn() -> Vector3:
	# spiral search for dry land with a pleasant biome
	var best := Vector3(0.5, 80, 0.5)
	for r in range(0, 2000, 16):
		for i in 8:
			var a := i * TAU / 8.0
			var x := int(cos(a) * r)
			var z := int(sin(a) * r)
			var col := column(x, z)
			var h: int = col[0]
			var b: int = col[1]
			if h > SEA + 1 and h < SEA + 30 and b in [PLAINS, FOREST, SNOWY, DESERT, ANCIENT_FOREST]:
				return Vector3(x + 0.5, h + 1.2, z + 0.5)
			if r == 0:
				best = Vector3(x + 0.5, maxi(h, SEA) + 2, z + 0.5)
	return best


# ------------------------------------------------------------------ generation
func generate(chunk: Chunk) -> void:
	var ox := chunk.key.x * 16
	var oz := chunk.key.y * 16
	var blocks := chunk.blocks
	# padded column data for trees (pad 3)
	var PAD := 3
	var PW := 16 + PAD * 2
	var heights := PackedInt32Array()
	var biomes := PackedInt32Array()
	heights.resize(PW * PW)
	biomes.resize(PW * PW)
	var mws := PackedFloat32Array()
	mws.resize(PW * PW)
	for pz in PW:
		for px in PW:
			var col := column(ox + px - PAD, oz + pz - PAD)
			var pi := pz * PW + px
			heights[pi] = col[0]
			biomes[pi] = col[1]
			mws[pi] = col[3]
			if px >= PAD and px < PAD + 16 and pz >= PAD and pz < PAD + 16:
				var ci := ((pz - PAD) << 4) | (px - PAD)
				chunk.tint[ci] = int(clampf(col[2], 0.0, 1.0) * 255.0)
				chunk.biome[ci] = col[1]
	var STONE: int = B["stone"]
	var DIRT: int = B["dirt"]
	var GRASS: int = B["grass"]
	var SAND: int = B["sand"]
	var GRAVEL: int = B["gravel"]
	var CLAY: int = B["clay"]
	var SANDSTONE: int = B["sandstone"]
	var SNOWG: int = B["snowy_grass"]
	var SNOW: int = B["snow"]
	var WATER: int = B["water"]
	var ICE: int = B["ice"]
	var BEDROCK: int = B["bedrock"]
	var MUD: int = B["mud"]
	var LAVA: int = B["lava"]
	# --- terrain columns
	for z in 16:
		for x in 16:
			var pi := (z + PAD) * PW + (x + PAD)
			var h: int = heights[pi]
			var biome: int = biomes[pi]
			var wx := ox + x
			var wz := oz + z
			var patch := n_patch.get_noise_2d(wx, wz)
			var top := GRASS
			var filler := DIRT
			var depth := 3
			match biome:
				OCEAN, FROZEN_OCEAN, RIVER:
					if h < SEA - 12:
						top = GRAVEL if patch > 0.0 else SAND
					else:
						top = CLAY if patch > 0.55 else (GRAVEL if patch < -0.45 else SAND)
					filler = SAND
				BEACH:
					top = SAND
					filler = SAND
					depth = 4
				DESERT:
					top = SAND
					filler = SAND
					depth = 4
				SNOWY:
					top = SNOWG
				PEAKS:
					top = SNOW if h > SEA + 50 else STONE
					filler = STONE
				MOUNTAINS:
					# steep slopes are bare stone
					var slope := absi(heights[pi + 1] - heights[pi - 1]) + absi(heights[pi + PW] - heights[pi - PW])
					if slope > 5:
						top = STONE
						filler = STONE
					elif h > SEA + 38:
						top = SNOWG
				SWAMP:
					if patch > 0.25:
						top = MUD
						filler = MUD
				ISLAND:
					top = GRASS if h > SEA + 1 else SAND
					filler = DIRT if h > SEA + 1 else SAND
			if h < SEA and top == GRASS:
				top = DIRT if patch > 0.0 else SAND
			if (biome == SNOWY) and h < SEA:
				top = GRAVEL
			var base := (z << 4) | x
			blocks[base] = BEDROCK
			for y in range(1, h + 1):
				var b := STONE
				if y < 4 and Voxel.hash3(wx, y, wz, seed) % 3 == 0:
					b = BEDROCK
				elif y == h:
					b = top
				elif y > h - depth:
					b = filler
				elif biome == DESERT and y > h - depth - 4:
					b = SANDSTONE
				blocks[(y << 8) | base] = b
			if h < SEA:
				for y in range(h + 1, SEA + 1):
					blocks[(y << 8) | base] = WATER
				if biome == FROZEN_OCEAN or (biome == RIVER and n_temp.get_noise_2d(wx, wz) * 1.6 < -0.38):
					blocks[(SEA << 8) | base] = ICE
			elif biome == SNOWY and h == SEA:
				pass
	if options.get("caves", true):
		_carve_caves(chunk, heights, PAD, PW, LAVA, WATER)
	_place_ores(chunk, heights, biomes, PAD, PW)
	# structures first get exclusion zones so vegetation stays out of villages
	var zones: Array = structures.exclusion_zones(chunk.key) if options.get("structures", true) else []
	_place_vegetation(chunk, heights, biomes, PAD, PW, zones)
	if options.get("structures", true):
		structures.apply(chunk)
	# snow layer on top of cold biomes (after trees, converts exposed grass)
	for z in 16:
		for x in 16:
			var b: int = biomes[(z + PAD) * PW + (x + PAD)]
			if b == SNOWY:
				var h: int = heights[(z + PAD) * PW + (x + PAD)]
				var i := Voxel.idx(x, h, z)
				if blocks[i] == GRASS:
					blocks[i] = SNOWG
	chunk.blocks = blocks


func _carve_caves(chunk: Chunk, heights: PackedInt32Array, PAD: int, PW: int, LAVA: int, WATER: int) -> void:
	var ox := chunk.key.x * 16
	var oz := chunk.key.y * 16
	var blocks := chunk.blocks
	# low-res density grid: x,z step 4 (5 pts), y step 4 (33 pts)
	var GY := 33
	var grid := PackedFloat32Array()
	grid.resize(5 * 5 * GY)
	for gz in 5:
		for gx in 5:
			var wx := ox + gx * 4
			var wz := oz + gz * 4
			for gy in GY:
				var wy := gy * 4
				var a := n_cave1.get_noise_3d(wx, wy * 1.6, wz)
				var b := n_cave2.get_noise_3d(wx, wy * 1.6, wz)
				var tunnel := a * a + b * b - 0.012
				var dens := tunnel
				if wy < 44:
					var ch := n_cheese.get_noise_3d(wx, wy * 2.0, wz)
					dens = minf(dens, (0.5 - ch) * 0.25)
				grid[(gz * 5 + gx) * GY + gy] = dens
	var col := PackedFloat32Array()
	col.resize(GY)
	var bedrock: int = B["bedrock"]
	var water_ids := Registry.liquid
	for z in 16:
		var gz := z >> 2
		var fz := (z & 3) / 4.0
		for x in 16:
			var gx := x >> 2
			var fx := (x & 3) / 4.0
			var h: int = heights[(z + PAD) * PW + (x + PAD)]
			var top_limit := h
			if h <= SEA + 2:
				top_limit = h - 5
			var i00 := (gz * 5 + gx) * GY
			var i10 := (gz * 5 + gx + 1) * GY
			var i01 := ((gz + 1) * 5 + gx) * GY
			var i11 := ((gz + 1) * 5 + gx + 1) * GY
			for gy in GY:
				var a := lerpf(grid[i00 + gy], grid[i10 + gy], fx)
				var b := lerpf(grid[i01 + gy], grid[i11 + gy], fx)
				col[gy] = lerpf(a, b, fz)
			var base := (z << 4) | x
			for y in range(1, mini(top_limit + 1, Voxel.HEIGHT - 1)):
				var gy := y >> 2
				var v := lerpf(col[gy], col[mini(gy + 1, GY - 1)], (y & 3) / 4.0)
				if v < 0.0:
					var i := (y << 8) | base
					var cur := blocks[i]
					if cur == bedrock or cur == 0 or water_ids[cur] != 0:
						continue
					# don't open caves right under water
					if y + 1 < Voxel.HEIGHT and water_ids[blocks[i + 256]] != 0:
						continue
					blocks[i] = LAVA if y <= 9 else 0
	chunk.blocks = blocks


func _place_ores(chunk: Chunk, heights: PackedInt32Array, biomes: PackedInt32Array, PAD: int, PW: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(chunk.key.x, seed, chunk.key.y))
	var blocks := chunk.blocks
	var STONE: int = B["stone"]
	var specs := [
		[B["coal_ore"], 18, 5, 110, 9],
		[B["iron_ore"], 12, 5, 64, 6],
		[B["gold_ore"], 3, 5, 32, 6],
		[B["diamond_ore"], 2, 3, 15, 4],
		[B["dirt"], 6, 5, 90, 16],
		[B["gravel"], 5, 5, 90, 14],
		[B["clay"], 1, 30, 50, 8],
	]
	for s in specs:
		var ore: int = s[0]
		for n in int(s[1]):
			var x := rng.randi_range(0, 15)
			var z := rng.randi_range(0, 15)
			var y := rng.randi_range(int(s[2]), int(s[3]))
			var size: int = rng.randi_range(maxi(1, int(s[4]) / 2), int(s[4]))
			for k in size:
				if x >= 0 and x < 16 and z >= 0 and z < 16 and y > 0 and y < Voxel.HEIGHT:
					var i := Voxel.idx(x, y, z)
					if blocks[i] == STONE:
						blocks[i] = ore
				match rng.randi_range(0, 5):
					0: x += 1
					1: x -= 1
					2: y += 1
					3: y -= 1
					4: z += 1
					_: z -= 1
	# emeralds: single blocks in mountains
	var b0: int = biomes[(8 + PAD) * PW + 8 + PAD]
	if b0 == MOUNTAINS or b0 == PEAKS:
		for n in 3:
			var x := rng.randi_range(0, 15)
			var z := rng.randi_range(0, 15)
			var y := rng.randi_range(5, 60)
			var i := Voxel.idx(x, y, z)
			if blocks[i] == STONE:
				blocks[i] = B["emerald_ore"]
	chunk.blocks = blocks


func _in_zones(wx: int, wz: int, zones: Array) -> bool:
	for zn in zones:
		var dx: int = wx - int(zn.x)
		var dz: int = wz - int(zn.y)
		if dx * dx + dz * dz < int(zn.z) * int(zn.z):
			return true
	return false


func _place_vegetation(chunk: Chunk, heights: PackedInt32Array, biomes: PackedInt32Array, PAD: int, PW: int, zones: Array) -> void:
	var ox := chunk.key.x * 16
	var oz := chunk.key.y * 16
	var blocks := chunk.blocks
	var GRASS: int = B["grass"]
	var SNOWG: int = B["snowy_grass"]
	var SAND: int = B["sand"]
	var DIRT: int = B["dirt"]
	var MUD: int = B["mud"]
	for pz in PW:
		for px in PW:
			var pi := pz * PW + px
			var h: int = heights[pi]
			if h <= SEA:
				continue
			var biome: int = biomes[pi]
			var wx := ox + px - PAD
			var wz := oz + pz - PAD
			var r := Voxel.hashf(wx, 7, wz, seed)
			var density := 0.0
			match biome:
				PLAINS: density = 0.004
				FOREST: density = 0.045
				ANCIENT_FOREST: density = 0.05
				JUNGLE: density = 0.085
				SNOWY: density = 0.014
				MOUNTAINS: density = 0.012
				SWAMP: density = 0.02
				ISLAND: density = 0.02
				DESERT: density = 0.006
			var inside := px >= PAD and px < PAD + 16 and pz >= PAD and pz < PAD + 16
			if r < density:
				if zones.size() > 0 and _in_zones(wx, wz, zones):
					continue
				var lx := px - PAD
				var lz := pz - PAD
				# ground block must be suitable (only checkable inside chunk; outside assume ok)
				if inside:
					var g := blocks[Voxel.idx(lx, h, lz)]
					if biome == DESERT:
						if g != SAND:
							continue
					elif g != GRASS and g != SNOWG and g != DIRT and g != MUD:
						continue
				var r2 := Voxel.hashf(wx, 11, wz, seed)
				match biome:
					DESERT:
						if inside:
							var hh := 1 + int(r2 * 3.0)
							for k in hh:
								_put_block(blocks, lx, h + 1 + k, lz, B["cactus"], false)
					SNOWY, MOUNTAINS:
						_tree_spruce(blocks, lx, h + 1, lz, 6 + int(r2 * 4.0))
					FOREST:
						if r2 < 0.3:
							_tree_birch(blocks, lx, h + 1, lz, 5 + int(r2 * 6.0))
						else:
							_tree_oak(blocks, lx, h + 1, lz, 4 + int(r2 * 3.0), 2)
					JUNGLE:
						if r2 < 0.14:
							_tree_jungle_giant(blocks, lx, h + 1, lz, 14 + int(r2 * 50.0))
						elif r2 < 0.55:
							_tree_jungle(blocks, lx, h + 1, lz, 5 + int(r2 * 8.0))
						else:
							_jungle_bush(blocks, lx, h + 1, lz)
					ANCIENT_FOREST:
						if r2 < 0.35:
							_tree_oak(blocks, lx, h + 1, lz, 9 + int(r2 * 8.0), 3)
						elif r2 < 0.6:
							_tree_spruce(blocks, lx, h + 1, lz, 10 + int(r2 * 6.0))
						else:
							_tree_oak(blocks, lx, h + 1, lz, 5 + int(r2 * 3.0), 2)
					_:
						_tree_oak(blocks, lx, h + 1, lz, 4 + int(r2 * 3.0), 2)
				continue
			if not inside:
				continue
			# ground flora (inside chunk only)
			var lx2 := px - PAD
			var lz2 := pz - PAD
			var gi := Voxel.idx(lx2, h, lz2)
			var ground := blocks[gi]
			var above := gi + 256
			if above >= blocks.size() or blocks[above] != 0:
				continue
			var f := Voxel.hashf(wx, 3, wz, seed)
			if ground == GRASS:
				var grass_d := 0.25 if biome == PLAINS else (0.15 if biome in [FOREST, ANCIENT_FOREST, SWAMP] else 0.08)
				if biome == JUNGLE:
					grass_d = 0.32
				if f < grass_d:
					blocks[above] = B["tall_grass"]
				elif f < grass_d + 0.012:
					var fl := Voxel.hash3(wx, 5, wz, seed) % 3
					blocks[above] = [B["flower_red"], B["flower_yellow"], B["flower_blue"]][fl]
				elif f < grass_d + 0.016 and biome in [FOREST, SWAMP, ANCIENT_FOREST]:
					blocks[above] = B["mushroom_red"] if Voxel.hash3(wx, 9, wz, seed) % 2 == 0 else B["mushroom_brown"]
				elif f > 0.9985 and biome == PLAINS:
					blocks[above] = B["pumpkin"]
				elif f > 0.993 and biome == JUNGLE:
					blocks[above] = B["melon"]
			elif ground == SAND and biome == DESERT and f < 0.01:
				blocks[above] = B["dead_bush"]
	chunk.blocks = blocks


static func _put_block(blocks: PackedByteArray, x: int, y: int, z: int, id: int, only_air: bool) -> void:
	if x < 0 or x > 15 or z < 0 or z > 15 or y < 0 or y >= Voxel.HEIGHT:
		return
	var i := (y << 8) | (z << 4) | x
	if only_air:
		var cur := blocks[i]
		if cur != 0 and Registry.replaceable[cur] == 0:
			return
	blocks[i] = id


func _tree_oak(blocks: PackedByteArray, x: int, y: int, z: int, height: int, radius: int) -> void:
	var LOG: int = B["oak_log"]
	var LEAF: int = B["oak_leaves"]
	var top := y + height
	for yy in range(top - radius - 1, top + 2):
		var dy := yy - (top - 1)
		var rr := radius if yy < top else radius - 1
		for dz in range(-rr, rr + 1):
			for dx in range(-rr, rr + 1):
				if absi(dx) == rr and absi(dz) == rr and (Voxel.hash3(x + dx, yy, z + dz, seed) % 3 != 0 or dy > 0):
					continue
				_put_block(blocks, x + dx, yy, z + dz, LEAF, true)
	for k in height:
		_put_block(blocks, x, y + k, z, LOG, false)
	if radius >= 3:
		# branches for giant trees
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			for k in 2:
				_put_block(blocks, x + d.x * (k + 1), top - 3, z + d.y * (k + 1), LOG, false)


func _tree_birch(blocks: PackedByteArray, x: int, y: int, z: int, height: int) -> void:
	var LOG: int = B["birch_log"]
	var LEAF: int = B["birch_leaves"]
	var top := y + height
	for yy in range(top - 3, top + 1):
		var rr := 2 if yy < top - 1 else 1
		for dz in range(-rr, rr + 1):
			for dx in range(-rr, rr + 1):
				if absi(dx) == rr and absi(dz) == rr:
					continue
				_put_block(blocks, x + dx, yy, z + dz, LEAF, true)
	for k in height:
		_put_block(blocks, x, y + k, z, LOG, false)


func _tree_spruce(blocks: PackedByteArray, x: int, y: int, z: int, height: int) -> void:
	var LOG: int = B["spruce_log"]
	var LEAF: int = B["spruce_leaves"]
	var top := y + height
	_put_block(blocks, x, top, z, LEAF, true)
	_put_block(blocks, x, top + 1, z, LEAF, true)
	var rr := 0
	var yy := top - 1
	while yy > y + 1:
		var r := rr % 3 + (1 if rr > 3 else 0)
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				if absi(dx) + absi(dz) > r + 1:
					continue
				_put_block(blocks, x + dx, yy, z + dz, LEAF, true)
		rr += 1
		yy -= 1
	for k in height:
		_put_block(blocks, x, y + k, z, LOG, false)


# ------------------------------------------------------------------ jungle trees
# Everything a tree places stays within 3 blocks of its trunk origin, the
# margin generate() scans around the chunk, so trees never break at borders.

## Vine strand hanging down from (x, y, z) while the cells are free.
static func _hang_vine(blocks: PackedByteArray, x: int, y: int, z: int, vid: int, length: int) -> void:
	if x < 0 or x > 15 or z < 0 or z > 15:
		return
	for k in length:
		var yy := y - k
		if yy < 1 or yy >= Voxel.HEIGHT:
			return
		var i := (yy << 8) | (z << 4) | x
		if blocks[i] != 0:
			return
		blocks[i] = vid


## Vine block id for a cell whose support is in direction d.
func _vine_for(d: Vector2i) -> int:
	if d == Vector2i(0, -1):
		return B["vine_n"]
	if d == Vector2i(1, 0):
		return B["vine_e"]
	if d == Vector2i(0, 1):
		return B["vine_s"]
	return B["vine_w"]


const _DIRS4 := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


## Round crown of leaves around (cx, cz) (world-relative to the trunk origin x, z);
## returns nothing, cells kept within [-3, 3] of the origin.
func _crown(blocks: PackedByteArray, x: int, y: int, z: int, cx: float, cz: float, r: float, leaf: int) -> void:
	for dz in range(-3, 4):
		for dx in range(-3, 4):
			var ddx := dx - cx
			var ddz := dz - cz
			if ddx * ddx + ddz * ddz <= r * r:
				_put_block(blocks, x + dx, y, z + dz, leaf, true)


## Vines hanging from the edge of a crown layer: free cells next to a crown cell.
func _crown_vines(blocks: PackedByteArray, x: int, y: int, z: int, cx: float, cz: float, r: float, chance: float) -> void:
	for dz in range(-3, 4):
		for dx in range(-3, 4):
			var ddx := dx - cx
			var ddz := dz - cz
			if ddx * ddx + ddz * ddz <= r * r:
				continue
			for d: Vector2i in _DIRS4:
				var nx := dx + d.x - cx
				var nz := dz + d.y - cz
				if nx * nx + nz * nz <= r * r:
					var hv := Voxel.hash3(x + dx, y, z + dz, seed + 77)
					if float(hv % 1000) / 1000.0 < chance:
						_hang_vine(blocks, x + dx, y, z + dz, _vine_for(d), 2 + hv % 6)
					break


func _tree_jungle(blocks: PackedByteArray, x: int, y: int, z: int, height: int) -> void:
	var LOG: int = B["jungle_log"]
	var LEAF: int = B["jungle_leaves"]
	var top := y + height
	_crown(blocks, x, top - 2, z, 0.0, 0.0, 2.3, LEAF)
	_crown(blocks, x, top - 1, z, 0.0, 0.0, 2.3, LEAF)
	_crown(blocks, x, top, z, 0.0, 0.0, 1.5, LEAF)
	_crown(blocks, x, top + 1, z, 0.0, 0.0, 1.0, LEAF)
	for k in height:
		_put_block(blocks, x, y + k, z, LOG, false)
	_crown_vines(blocks, x, top - 2, z, 0.0, 0.0, 2.3, 0.3)
	# vines climbing the trunk
	for d: Vector2i in _DIRS4:
		var hv := Voxel.hash3(x + d.x, y, z + d.y, seed + 91)
		if hv % 3 == 0:
			var from := y + hv % 3
			_hang_vine(blocks, x + d.x, top - 3, z + d.y, _vine_for(-d), top - 3 - from)


func _tree_jungle_giant(blocks: PackedByteArray, x: int, y: int, z: int, height: int) -> void:
	var LOG: int = B["jungle_log"]
	var LEAF: int = B["jungle_leaves"]
	var top := y + height
	# crown centred between the four trunk logs
	_crown(blocks, x, top - 2, z, 0.5, 0.5, 2.9, LEAF)
	_crown(blocks, x, top - 1, z, 0.5, 0.5, 3.0, LEAF)
	_crown(blocks, x, top, z, 0.5, 0.5, 2.6, LEAF)
	_crown(blocks, x, top + 1, z, 0.5, 0.5, 1.6, LEAF)
	# side branches with small leaf clumps halfway up
	for b in 2:
		var hb := Voxel.hash3(x, y + b, z, seed + 53)
		var by := y + height / 3 + (hb % maxi(1, height / 3))
		var d: Vector2i = _DIRS4[hb % 4]
		var bx := x + (2 if d.x > 0 else (-1 if d.x < 0 else hb % 2))
		var bz := z + (2 if d.y > 0 else (-1 if d.y < 0 else (hb / 4) % 2))
		_put_block(blocks, bx, by, bz, LOG, false)
		for ly in range(by, by + 2):
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					if absi(dx) + absi(dz) + (ly - by) <= 2:
						_put_block(blocks, bx + dx, ly + 1 if dx == 0 and dz == 0 else ly, bz + dz, LEAF, true)
	# 2x2 trunk, reaching down on slopes
	for dz in 2:
		for dx in 2:
			for k in range(-3, 0):
				_put_block(blocks, x + dx, y + k, z + dz, LOG, true)
			for k in height:
				_put_block(blocks, x + dx, y + k, z + dz, LOG, false)
	_crown_vines(blocks, x, top - 2, z, 0.5, 0.5, 2.9, 0.45)
	# vines up the trunk
	for side in [[Vector2i(-1, 0), Vector2i(0, 1)], [Vector2i(2, 0), Vector2i(0, 1)], [Vector2i(0, -1), Vector2i(1, 0)], [Vector2i(0, 2), Vector2i(1, 0)]]:
		var o: Vector2i = side[0]
		var along: Vector2i = side[1]
		var toward := Vector2i(-signi(o.x), -signi(o.y))   # from the vine to the trunk
		for i in 2:
			var vx := x + o.x + along.x * i
			var vz := z + o.y + along.y * i
			var hv := Voxel.hash3(vx, y, vz, seed + 97)
			if hv % 2 == 0:
				_hang_vine(blocks, vx, top - 3 - hv % 4, vz, _vine_for(toward), height - 4)


func _jungle_bush(blocks: PackedByteArray, x: int, y: int, z: int) -> void:
	_put_block(blocks, x, y, z, B["jungle_log"], false)
	var r := 1.6 + float(Voxel.hash3(x, y, z, seed + 31) % 3) * 0.3
	_crown(blocks, x, y, z, 0.0, 0.0, r, B["jungle_leaves"])
	_crown(blocks, x, y + 1, z, 0.0, 0.0, r - 0.8, B["jungle_leaves"])


func environment_profile() -> Dictionary:
	return {"sky": true, "fog_density": 1.0, "dimension_mode": 0.0}
