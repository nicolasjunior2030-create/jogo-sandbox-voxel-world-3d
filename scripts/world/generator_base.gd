class_name GeneratorBase
extends RefCounted
## Base class of dimension terrain generators. Generators are deterministic
## (same seed + chunk key = same blocks) and thread-safe: generate() may run on
## several WorkerThreadPool threads at once, so it must not mutate shared state.

var seed: int = 0
var dimension: String = Voxel.DIM_OVERWORLD
var B: Dictionary = {}  # block name -> id cache
var options: Dictionary = {}  # world generation settings chosen at world creation


func _init(world_seed: int) -> void:
	seed = world_seed
	for n in Registry.block_ids:
		B[n] = Registry.block_ids[n]


func make_noise(offset: int, freq: float, octaves: int = 3, type: int = FastNoiseLite.TYPE_SIMPLEX_SMOOTH, fractal: int = FastNoiseLite.FRACTAL_FBM) -> FastNoiseLite:
	var n := FastNoiseLite.new()
	n.seed = seed + offset * 7919
	n.noise_type = type
	n.frequency = freq
	n.fractal_type = fractal
	n.fractal_octaves = octaves
	return n


## Applies world-creation options (structures, caves, biome_scale...).
func configure(opts: Dictionary) -> void:
	options = opts.duplicate()


## Fill `chunk` with terrain. Override.
func generate(_chunk: Chunk) -> void:
	pass


## Approximate surface height (used for spawn search and structures).
func surface_height(_x: int, _z: int) -> int:
	return Voxel.SEA_LEVEL


func find_spawn() -> Vector3:
	return Vector3(0.5, surface_height(0, 0) + 1, 0.5)


func biome_name(_id: int) -> String:
	return ""


## What falls from the sky in bad weather over a biome at height y:
## PRECIP_NONE, PRECIP_RAIN or PRECIP_SNOW. Dimensions without weather return none.
const PRECIP_NONE := 0
const PRECIP_RAIN := 1
const PRECIP_SNOW := 2


func precipitation(_biome: int, _y: int) -> int:
	return PRECIP_NONE


## Optional sky / fog settings of the dimension.
func environment_profile() -> Dictionary:
	return {}
