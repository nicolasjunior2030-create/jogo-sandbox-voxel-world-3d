class_name MysticGenerator
extends GeneratorBase
## "Reino Místico": floating islands over an endless void, crystal groves,
## starlight ore and the Crystal Spire that holds the Void Warden altar.

enum { FLOATING_ISLES, CRYSTAL_GROVE, VOID_EXPANSE }
const BIOME_NAMES := ["Ilhas Flutuantes", "Bosque de Cristal", "Vastidão do Vazio"]
const MID := 62

var n_dens: FastNoiseLite
var n_dens2: FastNoiseLite
var n_biome: FastNoiseLite
var structures: Structures


func _init(world_seed: int) -> void:
	super(world_seed + 2000)
	dimension = Voxel.DIM_MYSTIC
	n_dens = make_noise(1, 0.018, 3)
	n_dens2 = make_noise(2, 0.007, 2)
	n_biome = make_noise(3, 0.005, 2)
	structures = Structures.new(self)


func biome_name(id: int) -> String:
	return BIOME_NAMES[id] if id >= 0 and id < BIOME_NAMES.size() else "?"


func density(x: float, y: float, z: float) -> float:
	var falloff := absf(y - MID) / 26.0
	var d := n_dens.get_noise_3d(x, y * 1.8, z) * 0.9 + n_dens2.get_noise_3d(x, y, z) * 0.7 - falloff * falloff * 0.9 - 0.12
	# guaranteed spawn island
	var r2 := x * x + z * z
	if r2 < 400.0 and y > 50 and y <= 64:
		d = maxf(d, 0.5 - r2 / 800.0 - (64.0 - y) / 30.0)
	if r2 < 400.0 and y > 64:
		d = minf(d, -0.1)
	return d


func surface_height(x: int, z: int) -> int:
	if x * x + z * z < 400:
		return 64
	for y in range(MID + 30, MID - 30, -2):
		if density(x, y, z) > 0.0:
			return y
	return MID


func find_spawn() -> Vector3:
	return Vector3(0.5, 65.2, 0.5)


func generate(chunk: Chunk) -> void:
	var ox := chunk.key.x * 16
	var oz := chunk.key.y * 16
	var blocks := chunk.blocks
	var VOID: int = B["void_stone"]
	var GRASS: int = B["mystic_grass"]
	var CRYSTAL: int = B["crystal_block"]
	var STAR: int = B["starlight_ore"]
	# density grid with step 4 between y 24..100
	var Y0 := 24
	var GY := 20
	var grid := PackedFloat32Array()
	grid.resize(25 * GY)
	for gz in 5:
		for gx in 5:
			for gy in GY:
				grid[(gz * 5 + gx) * GY + gy] = density(ox + gx * 4, Y0 + gy * 4, oz + gz * 4)
	for z in 16:
		var gz := z >> 2
		var fz := (z & 3) / 4.0
		for x in 16:
			var gx := x >> 2
			var fx := (x & 3) / 4.0
			var wx := ox + x
			var wz := oz + z
			var bio := n_biome.get_noise_2d(wx, wz) * 1.6
			var biome := FLOATING_ISLES if bio < 0.35 else CRYSTAL_GROVE
			chunk.biome[(z << 4) | x] = biome
			chunk.tint[(z << 4) | x] = 200
			var base := (z << 4) | x
			var i00 := (gz * 5 + gx) * GY
			var i10 := (gz * 5 + gx + 1) * GY
			var i01 := ((gz + 1) * 5 + gx) * GY
			var i11 := ((gz + 1) * 5 + gx + 1) * GY
			var air_above := 99
			for y in range(Y0 + (GY - 1) * 4 - 1, Y0, -1):
				var gy := (y - Y0) >> 2
				var fy := ((y - Y0) & 3) / 4.0
				var a := lerpf(lerpf(grid[i00 + gy], grid[i10 + gy], fx), lerpf(grid[i01 + gy], grid[i11 + gy], fx), fz)
				var b := lerpf(lerpf(grid[i00 + gy + 1], grid[i10 + gy + 1], fx), lerpf(grid[i01 + gy + 1], grid[i11 + gy + 1], fx), fz)
				var v := lerpf(a, b, fy)
				if v > 0.0:
					var blk := VOID
					if air_above > 0:
						blk = GRASS if biome == FLOATING_ISLES else CRYSTAL
					elif Voxel.hash3(wx, y, wz, seed) % 97 == 0:
						blk = STAR
					blocks[(y << 8) | base] = blk
					air_above = 0
				else:
					air_above += 1
	# trees & crystal spikes on top of grass
	for z in 16:
		for x in 16:
			var wx := ox + x
			var wz := oz + z
			var f := Voxel.hashf(wx, 4, wz, seed)
			if f > 0.03:
				continue
			var y := Voxel.HEIGHT - 2
			while y > 10 and blocks[Voxel.idx(x, y, z)] == 0:
				y -= 1
			var g := blocks[Voxel.idx(x, y, z)]
			if g == GRASS and x > 1 and x < 14 and z > 1 and z < 14 and wx * wx + wz * wz > 64:
				var th := 4 + Voxel.hash3(wx, 5, wz, seed) % 4
				for k in th:
					blocks[Voxel.idx(x, y + 1 + k, z)] = B["mystic_log"]
				for dy in range(th - 1, th + 2):
					for dz in range(-2, 3):
						for dx in range(-2, 3):
							if absi(dx) + absi(dz) > 3:
								continue
							var i := Voxel.idx(x + dx, y + 1 + dy, z + dz)
							if blocks[i] == 0:
								blocks[i] = B["mystic_leaves"]
			elif g == CRYSTAL:
				for k in 1 + Voxel.hash3(wx, 6, wz, seed) % 4:
					if y + 1 + k < Voxel.HEIGHT:
						blocks[Voxel.idx(x, y + 1 + k, z)] = CRYSTAL
	chunk.blocks = blocks
	structures.apply(chunk)


func environment_profile() -> Dictionary:
	return {"sky": false, "ambient_floor": Color(0.5, 0.45, 0.66), "dimension_mode": 2.0, "fog_color": Color(0.18, 0.1, 0.3), "sky_top": Color(0.05, 0.02, 0.15),
		"sky_horizon": Color(0.3, 0.15, 0.45), "ambient": 0.6, "fog_density": 1.2}
