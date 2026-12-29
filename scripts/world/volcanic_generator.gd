class_name VolcanicGenerator
extends GeneratorBase
## "Reino de Brasa": ash plains, basalt fields, lava seas, floating ash crags
## with lumen crystals, ember ore and basalt fortresses guarding the boss altar.

enum { ASH_PLAINS, BASALT_FIELDS, LAVA_SEA, MAGMA_PEAKS }
const BIOME_NAMES := ["Planícies de Cinzas", "Campos de Basalto", "Mar de Lava", "Picos de Magma"]
const LAVA_LEVEL := 31

var n_height: FastNoiseLite
var n_ridge: FastNoiseLite
var n_biome: FastNoiseLite
var n_cave: FastNoiseLite
var n_crag: FastNoiseLite
var n_patch: FastNoiseLite
var structures: Structures


func _init(world_seed: int) -> void:
	super(world_seed + 1000)
	dimension = Voxel.DIM_VOLCANIC
	n_height = make_noise(1, 0.008, 4)
	n_ridge = make_noise(2, 0.012, 3, FastNoiseLite.TYPE_SIMPLEX_SMOOTH, FastNoiseLite.FRACTAL_RIDGED)
	n_biome = make_noise(3, 0.004, 2)
	n_cave = make_noise(4, 0.03, 2)
	n_crag = make_noise(5, 0.02, 2)
	n_patch = make_noise(6, 0.07, 1)
	structures = Structures.new(self)


func biome_name(id: int) -> String:
	return BIOME_NAMES[id] if id >= 0 and id < BIOME_NAMES.size() else "?"


func column(x: int, z: int) -> Array:
	var b := n_biome.get_noise_2d(x, z) * 1.6
	var h := 40.0 + n_height.get_noise_2d(x, z) * 22.0
	var biome := ASH_PLAINS
	if b < -0.35:
		biome = LAVA_SEA
		h -= 14.0
	elif b > 0.4:
		biome = MAGMA_PEAKS
		var r := 1.0 - absf(n_ridge.get_noise_2d(x, z))
		h += r * r * 45.0
	elif b > 0.05:
		biome = BASALT_FIELDS
		h += 4.0
	# keep the spawn area dry
	var d2 := float(x * x + z * z)
	if d2 < 900.0:
		h = lerpf(maxf(h, 38.0), h, d2 / 900.0)
	return [clampi(int(h), 4, Voxel.HEIGHT - 8), biome]


func surface_height(x: int, z: int) -> int:
	return int(column(x, z)[0])


func find_spawn() -> Vector3:
	return Vector3(0.5, surface_height(0, 0) + 1.2, 0.5)


func generate(chunk: Chunk) -> void:
	var ox := chunk.key.x * 16
	var oz := chunk.key.y * 16
	var blocks := chunk.blocks
	var ASH: int = B["ashstone"]
	var BASALT: int = B["basalt"]
	var LAVA: int = B["lava"]
	var MAGMA: int = B["magma"]
	var SCORCH: int = B["scorched_sand"]
	var BEDROCK: int = B["bedrock"]
	var LUMEN: int = B["lumen_crystal"]
	var OBS: int = B["obsidian"]
	var heights := PackedInt32Array()
	heights.resize(256)
	for z in 16:
		for x in 16:
			var wx := ox + x
			var wz := oz + z
			var col := column(wx, wz)
			var h: int = col[0]
			var biome: int = col[1]
			heights[(z << 4) | x] = h
			chunk.biome[(z << 4) | x] = biome
			chunk.tint[(z << 4) | x] = 40
			var patch := n_patch.get_noise_2d(wx, wz)
			var top := ASH
			match biome:
				BASALT_FIELDS: top = BASALT
				MAGMA_PEAKS: top = MAGMA if patch > 0.3 else BASALT
				_:
					if patch > 0.45:
						top = SCORCH
			var base := (z << 4) | x
			blocks[base] = BEDROCK
			for y in range(1, h + 1):
				var b := ASH
				if y < 3 and Voxel.hash3(wx, y, wz, seed) % 2 == 0:
					b = BEDROCK
				elif y == h:
					b = top
				elif biome == BASALT_FIELDS and y > h - 6:
					b = BASALT
				blocks[(y << 8) | base] = b
				# caves
				if y > 4 and y < h - 2:
					var c := n_cave.get_noise_3d(wx, y * 1.5, wz)
					if c > 0.42:
						blocks[(y << 8) | base] = LAVA if y <= 12 else 0
			if h < LAVA_LEVEL:
				for y in range(h + 1, LAVA_LEVEL + 1):
					blocks[(y << 8) | base] = LAVA
				if h >= LAVA_LEVEL - 2:
					blocks[(h << 8) | base] = MAGMA
			# basalt pillars
			if biome == BASALT_FIELDS and Voxel.hashf(wx, 1, wz, seed) < 0.02:
				var ph := 3 + Voxel.hash3(wx, 2, wz, seed) % 7
				for k in ph:
					if h + 1 + k < Voxel.HEIGHT:
						blocks[((h + 1 + k) << 8) | base] = BASALT
			# floating ash crags with lumen crystals underneath
			var cr := n_crag.get_noise_2d(wx, wz)
			if cr > 0.38:
				var cy := 86 + int(n_height.get_noise_2d(wx * 2, wz * 2) * 8.0)
				var thick := int((cr - 0.38) * 30.0)
				for k in range(-thick, thick / 2 + 1):
					var yy := cy + k
					if yy > h + 3 and yy < Voxel.HEIGHT:
						blocks[(yy << 8) | base] = ASH if k > -thick else LUMEN
				if Voxel.hashf(wx, 3, wz, seed) < 0.15 and cy - thick - 1 > h + 3:
					blocks[((cy - thick - 1) << 8) | base] = LUMEN
	# ores
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(chunk.key.x, seed, chunk.key.y))
	for spec in [[B["ember_ore"], 10, 8, 80, 5], [B["gold_ore"], 6, 8, 70, 6], [OBS, 3, 5, 40, 5], [B["coal_ore"], 4, 10, 90, 6]]:
		for n in int(spec[1]):
			var x := rng.randi_range(0, 15)
			var z := rng.randi_range(0, 15)
			var y := rng.randi_range(int(spec[2]), int(spec[3]))
			for k in rng.randi_range(2, int(spec[4])):
				if x >= 0 and x < 16 and z >= 0 and z < 16 and y > 0 and y < Voxel.HEIGHT:
					var i := Voxel.idx(x, y, z)
					if blocks[i] == ASH or blocks[i] == BASALT:
						blocks[i] = spec[0]
				match rng.randi_range(0, 5):
					0: x += 1
					1: x -= 1
					2: y += 1
					3: y -= 1
					4: z += 1
					_: z -= 1
	# sparse fire mushrooms and dead bushes
	for z in 16:
		for x in 16:
			var h: int = heights[(z << 4) | x]
			if h <= LAVA_LEVEL or h + 1 >= Voxel.HEIGHT:
				continue
			var i := Voxel.idx(x, h + 1, z)
			if blocks[i] != 0:
				continue
			var f := Voxel.hashf(ox + x, 9, oz + z, seed)
			if f < 0.01:
				blocks[i] = B["mushroom_red"]
			elif f < 0.025:
				blocks[i] = B["dead_bush"]
	chunk.blocks = blocks
	structures.apply(chunk)


func environment_profile() -> Dictionary:
	return {"sky": false, "ambient_floor": Color(0.62, 0.48, 0.42), "dimension_mode": 1.0, "fog_color": Color(0.45, 0.12, 0.05), "sky_top": Color(0.25, 0.05, 0.03),
		"sky_horizon": Color(0.6, 0.18, 0.06), "ambient": 0.55, "fog_density": 1.8}
