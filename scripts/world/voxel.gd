class_name Voxel
## World constants and coordinate helpers shared by all world systems.

const CHUNK := 16
const HEIGHT := 128
const SECTION := 16
const SECTIONS := HEIGHT / SECTION
const CHUNK_VOLUME := CHUNK * CHUNK * HEIGHT
const SEA_LEVEL := 48

const DIM_OVERWORLD := "overworld"
const DIM_VOLCANIC := "volcanic"
const DIM_MYSTIC := "mystic"


static func idx(x: int, y: int, z: int) -> int:
	return (y << 8) | (z << 4) | x


static func chunk_of(wx: int, wz: int) -> Vector2i:
	return Vector2i(wx >> 4, wz >> 4)


static func chunk_of_pos(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x) >> 4, floori(p.z) >> 4)


static func block_pos(p: Vector3) -> Vector3i:
	return Vector3i(floori(p.x), floori(p.y), floori(p.z))


static func hash3(x: int, y: int, z: int, seed: int) -> int:
	var h: int = seed ^ (x * 73856093) ^ (y * 19349663) ^ (z * 83492791)
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return h & 0x7fffffff


static func hashf(x: int, y: int, z: int, seed: int) -> float:
	return float(hash3(x, y, z, seed) % 100000) / 100000.0
