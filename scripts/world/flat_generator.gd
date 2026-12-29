class_name FlatGenerator
extends GeneratorBase
## "Plano" world type: bedrock, stone, dirt and grass layers with scattered
## flowers; ideal for creative building.

const GROUND := 40


func _init(world_seed: int) -> void:
	super(world_seed)
	dimension = Voxel.DIM_OVERWORLD


func surface_height(_x: int, _z: int) -> int:
	return GROUND


func find_spawn() -> Vector3:
	return Vector3(0.5, GROUND + 1.2, 0.5)


func biome_name(_id: int) -> String:
	return "Plano"


func precipitation(_biome: int, _y: int) -> int:
	return PRECIP_RAIN


func generate(chunk: Chunk) -> void:
	var blocks := chunk.blocks
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(chunk.key.x, seed, chunk.key.y))
	for z in 16:
		for x in 16:
			var base := (z << 4) | x
			blocks[base] = B["bedrock"]
			for y in range(1, GROUND - 3):
				blocks[(y << 8) | base] = B["stone"]
			for y in range(GROUND - 3, GROUND):
				blocks[(y << 8) | base] = B["dirt"]
			blocks[(GROUND << 8) | base] = B["grass"]
			chunk.tint[base] = 170
			chunk.biome[base] = 2
			var r := rng.randf()
			if r < 0.02:
				blocks[((GROUND + 1) << 8) | base] = B["tall_grass"]
			elif r < 0.025:
				blocks[((GROUND + 1) << 8) | base] = B[["flower_red", "flower_yellow", "flower_blue"][rng.randi() % 3]]
	chunk.blocks = blocks
