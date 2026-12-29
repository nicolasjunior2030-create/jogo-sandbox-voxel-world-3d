class_name Chunk
extends RefCounted
## One 16 x 128 x 16 column of voxels.
## blocks/light are indexed with Voxel.idx(x, y, z) = (y << 8) | (z << 4) | x.

var key: Vector2i
var blocks := PackedByteArray()
var light := PackedByteArray()        # block light 0..15
var heightmap := PackedByteArray()    # 256: first y above the highest sky-blocking block
var tint := PackedByteArray()         # 256: biome grass tint (0 dry .. 255 lush)
var biome := PackedByteArray()        # 256: biome id
var meta: Dictionary = {}             # idx -> int (orientation of furnaces, chests...)
var section_count := PackedInt32Array()
var emitters: Dictionary = {}         # idx -> light level
var modified := false                 # differs from generated terrain (needs saving)
var generated := false
var mesh_dirty := 0                   # bitmask of sections to rebuild
var mesh_pending := false
var meshed := false
var sections: Array = []              # MeshInstance3D per section (or null)
var block_entities: Dictionary = {}   # Vector3i (world) -> Dictionary
var pending_mobs: Array = []          # mobs to spawn when the chunk is integrated (villagers...)
var remote_wait := false              # multiplayer: waiting for server data
var last_tick := 0


func _init(k: Vector2i = Vector2i.ZERO) -> void:
	key = k
	blocks.resize(Voxel.CHUNK_VOLUME)
	light.resize(Voxel.CHUNK_VOLUME)
	heightmap.resize(256)
	tint.resize(256)
	biome.resize(256)
	section_count.resize(Voxel.SECTIONS)
	sections.resize(Voxel.SECTIONS)


func get_block(x: int, y: int, z: int) -> int:
	if y < 0 or y >= Voxel.HEIGHT:
		return 0
	return blocks[(y << 8) | (z << 4) | x]


func set_block_raw(x: int, y: int, z: int, id: int) -> void:
	blocks[(y << 8) | (z << 4) | x] = id


func world_origin() -> Vector3i:
	return Vector3i(key.x * Voxel.CHUNK, 0, key.y * Voxel.CHUNK)


func recompute_counts() -> void:
	section_count.fill(0)
	for sy in Voxel.SECTIONS:
		var start := sy * 4096
		var cnt := 4096 - blocks.slice(start, start + 4096).count(0)
		section_count[sy] = cnt


func recompute_heightmap() -> void:
	var sb := Registry.sky_block
	for z in 16:
		for x in 16:
			var h := 0
			var y := Voxel.HEIGHT - 1
			while y >= 0:
				if sb[blocks[(y << 8) | (z << 4) | x]] != 0:
					h = y + 1
					break
				y -= 1
			heightmap[(z << 4) | x] = h


func recompute_emitters() -> void:
	emitters.clear()
	var em := Registry.emission
	var lq := Registry.liquid
	for i in blocks.size():
		var b := blocks[i]
		if b != 0 and em[b] > 0:
			# lava interior blocks are skipped (only surfaces need to emit)
			if lq[b] == 2:
				var y := i >> 8
				if y + 1 < Voxel.HEIGHT and lq[blocks[i + 256]] == 2:
					continue
			emitters[i] = em[b]


func compute_light_local() -> void:
	## flood fill block light inside this chunk only (used after generation)
	light.fill(0)
	if emitters.is_empty():
		return
	var op := Registry.opaque
	var queue := PackedInt32Array()
	for i in emitters:
		light[i] = emitters[i]
		queue.append(i)
	var head := 0
	while head < queue.size():
		var i: int = queue[head]
		head += 1
		var l: int = light[i]
		if l <= 1:
			continue
		var nl := l - 1
		var x := i & 15
		var z := (i >> 4) & 15
		var y := i >> 8
		if x > 0:
			var n := i - 1
			if light[n] < nl and op[blocks[n]] == 0:
				light[n] = nl
				queue.append(n)
		if x < 15:
			var n := i + 1
			if light[n] < nl and op[blocks[n]] == 0:
				light[n] = nl
				queue.append(n)
		if z > 0:
			var n := i - 16
			if light[n] < nl and op[blocks[n]] == 0:
				light[n] = nl
				queue.append(n)
		if z < 15:
			var n := i + 16
			if light[n] < nl and op[blocks[n]] == 0:
				light[n] = nl
				queue.append(n)
		if y > 0:
			var n := i - 256
			if light[n] < nl and op[blocks[n]] == 0:
				light[n] = nl
				queue.append(n)
		if y < Voxel.HEIGHT - 1:
			var n := i + 256
			if light[n] < nl and op[blocks[n]] == 0:
				light[n] = nl
				queue.append(n)


func finalize_generation() -> void:
	recompute_counts()
	recompute_heightmap()
	recompute_emitters()
	compute_light_local()
	generated = true


# ------------------------------------------------------------------ serialization
func serialize() -> PackedByteArray:
	var d := {
		"v": 1,
		"b": blocks.compress(FileAccess.COMPRESSION_DEFLATE),
		"bs": blocks.size(),
		"t": tint,
		"bi": biome,
		"m": meta,
		"be": _serialize_entities(),
	}
	return var_to_bytes(d)


func _serialize_entities() -> Array:
	var out: Array = []
	for p in block_entities:
		var e: Dictionary = block_entities[p].duplicate(true)
		e["pos"] = [p.x, p.y, p.z]
		out.append(e)
	return out


func deserialize(data: PackedByteArray) -> bool:
	var d = bytes_to_var(data)
	if typeof(d) != TYPE_DICTIONARY or not d.has("b"):
		return false
	var raw: PackedByteArray = d["b"]
	var dec := raw.decompress(int(d.get("bs", Voxel.CHUNK_VOLUME)), FileAccess.COMPRESSION_DEFLATE)
	if dec.size() != Voxel.CHUNK_VOLUME:
		return false
	blocks = dec
	if d.has("t") and (d["t"] as PackedByteArray).size() == 256:
		tint = d["t"]
	if d.has("bi") and (d["bi"] as PackedByteArray).size() == 256:
		biome = d["bi"]
	meta = d.get("m", {})
	block_entities.clear()
	for e in d.get("be", []):
		var p: Array = e["pos"]
		var ed: Dictionary = e.duplicate(true)
		ed.erase("pos")
		block_entities[Vector3i(int(p[0]), int(p[1]), int(p[2]))] = ed
	modified = true
	return true
