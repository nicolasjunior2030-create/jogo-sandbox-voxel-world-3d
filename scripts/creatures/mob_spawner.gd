class_name MobSpawner
## Natural spawning around players, by dimension, biome, light level and
## difficulty, with per-player caps. Runs once per second on the server.

# biome ids (OverworldGenerator.BIOME_NAMES order)
const OCEAN := 0
const BEACH := 1
const PLAINS := 2
const FOREST := 3
const DESERT := 4
const TUNDRA := 5
const MOUNTAINS := 6
const SWAMP := 7
const RIVER := 8
const PEAKS := 9
const OLD_FOREST := 10
const FROZEN_OCEAN := 11
const ISLAND := 12
const JUNGLE := 13

const ANIMALS := {
	PLAINS: [["cow", 3], ["sheep", 3], ["pig", 2], ["chicken", 2], ["horse", 1], ["rabbit", 1]],
	FOREST: [["pig", 2], ["chicken", 2], ["cow", 1], ["wolf", 1], ["rabbit", 2]],
	OLD_FOREST: [["wolf", 2], ["pig", 1], ["rabbit", 1], ["cat", 1]],
	TUNDRA: [["rabbit", 3], ["wolf", 2], ["sheep", 1]],
	PEAKS: [["sheep", 1], ["rabbit", 1]],
	MOUNTAINS: [["sheep", 2], ["horse", 1], ["cow", 1]],
	DESERT: [["rabbit", 1]],
	SWAMP: [["chicken", 1], ["pig", 1], ["cat", 1]],
	BEACH: [["chicken", 1]],
	ISLAND: [["chicken", 2], ["pig", 1], ["cat", 1]],
	JUNGLE: [["chicken", 2], ["cat", 2], ["pig", 1], ["rabbit", 1]],
}


static func tick(em: EntityManager) -> void:
	var s = em.session
	if s == null or s.world == null or s.world.remote:
		return
	var cap := int(Settings.get_v("max_entities", 60))
	var mobs := 0
	for e in em.entities:
		if e is Mob:
			mobs += 1
	if mobs >= cap:
		return
	for p in s.all_players():
		if not p.alive:
			continue
		_around(em, s, p.position)


static func _around(em: EntityManager, s, center: Vector3) -> void:
	var world: World = s.world
	var dim := world.dimension
	var peaceful: bool = s.difficulty == "peaceful"
	var hostile_cap := 10 if dim == Voxel.DIM_OVERWORLD else 8
	if s.difficulty == "hard":
		hostile_cap += 4
	if not peaceful and em.count_mobs(true, center, 64.0) < hostile_cap:
		for i in 3:
			_try_hostile(em, s, center)
	if dim == Voxel.DIM_OVERWORLD and randf() < 0.08 and em.count_mobs(false, center, 64.0) < 10:
		_try_animals(em, s, center)


static func _random_column(center: Vector3, rmin: float, rmax: float) -> Vector2i:
	var a := randf() * TAU
	var r := randf_range(rmin, rmax)
	return Vector2i(floori(center.x + cos(a) * r), floori(center.z + sin(a) * r))


static func _dark_enough(world: World, s, x: int, y: int, z: int) -> bool:
	var blk := world.get_light(x, y, z)
	var sky: float = world.get_sky_light(x, y, z) * (s.sky.daylight if world.dimension == Voxel.DIM_OVERWORLD else 0.0)
	return blk <= 7 and sky <= 7.0


static func _try_hostile(em: EntityManager, s, center: Vector3) -> void:
	var world: World = s.world
	var c := _random_column(center, 24.0, 44.0)
	if not world.is_loaded(c.x, c.y):
		return
	var dim := world.dimension
	var surface := world.surface_y(c.x, c.y)
	var y := surface
	var underground := false
	if dim == Voxel.DIM_OVERWORLD and randf() < 0.55:
		# try a cave pocket below the surface
		y = randi_range(6, maxi(8, surface - 6))
		underground = true
	elif dim != Voxel.DIM_OVERWORLD:
		y = randi_range(maxi(4, floori(center.y) - 20), mini(Voxel.HEIGHT - 4, floori(center.y) + 20))
	# find a standable cell scanning down
	var found := -1
	for k in 12:
		var yy := y - k
		if yy < 2:
			break
		if Pathfinder.standable(world, c.x, yy, c.y, 2, true):
			found = yy
			break
	if found < 0:
		return
	if not _dark_enough(world, s, c.x, found, c.y):
		return
	var below := world.get_block(c.x, found - 1, c.y)
	var bname := Registry.block_name(below)
	if bname.ends_with("leaves") or bname == "glass" or bname.ends_with("planks") or bname == "farmland" or bname == "path":
		return   # no spawning on player-made style blocks / tree tops / village roads
	var pos := Vector3(c.x + 0.5, found, c.y + 0.5)
	if pos.distance_to(center) < 20.0:
		return
	var type := ""
	match dim:
		Voxel.DIM_OVERWORLD:
			if underground and found < 40:
				type = _pick([["zombie", 3], ["skeleton", 3], ["spider", 2], ["cave_crawler", 3]])
			else:
				type = _pick([["zombie", 4], ["skeleton", 3], ["spider", 2], ["night_wraith", 1]])
				if type == "night_wraith":
					if not s.sky.is_night():
						return
					pos.y += 10.0
		Voxel.DIM_VOLCANIC:
			type = _pick([["ash_walker", 3], ["ember_imp", 2]])
			if type == "ember_imp":
				pos.y += 2.0
		Voxel.DIM_MYSTIC:
			type = _pick([["wisp", 2], ["void_stalker", 2]])
			if type == "wisp":
				pos.y += 1.5
	if type == "":
		return
	var n := 1 if type in ["night_wraith", "void_stalker", "ember_imp"] else randi_range(1, 2)
	for i in n:
		em.spawn_mob(type, pos + Vector3(randf_range(-1, 1) * i, 0, randf_range(-1, 1) * i))


static func _try_animals(em: EntityManager, s, center: Vector3) -> void:
	var world: World = s.world
	var c := _random_column(center, 20.0, 48.0)
	if not world.is_loaded(c.x, c.y):
		return
	var y := world.surface_y(c.x, c.y)
	var below := world.get_block(c.x, y - 1, c.y)
	var bn := Registry.block_name(below)
	if bn != "grass" and bn != "snowy_grass" and bn != "sand" and bn != "snow" and bn != "mud":
		return
	if not Pathfinder.standable(world, c.x, y, c.y, 2, true):
		return
	var ch: Chunk = world.chunks.get(Vector2i(c.x >> 4, c.y >> 4))
	if ch == null:
		return
	var biome: int = ch.biome[((c.y & 15) << 4) | (c.x & 15)]
	var table: Array = ANIMALS.get(biome, [])
	if table.is_empty():
		return
	var type := _pick(table)
	var n := randi_range(2, 4) if type != "horse" and type != "cat" else randi_range(1, 2)
	for i in n:
		var p := Vector3(c.x + 0.5 + randf_range(-2, 2), y + 0.1, c.y + 0.5 + randf_range(-2, 2))
		if not Pathfinder.standable(world, floori(p.x), floori(p.y), floori(p.z), 2, true):
			p = Vector3(c.x + 0.5, y + 0.1, c.y + 0.5)
		var data := {"natural": true}
		if type == "rabbit" and (biome == TUNDRA or biome == PEAKS):
			data["variant"] = {"snow": true}
		if randf() < 0.15:
			data["baby"] = true
		em.spawn_mob(type, p, data)


static func _pick(table: Array) -> String:
	var total := 0
	for t in table:
		total += int(t[1])
	var r := randi_range(1, maxi(1, total))
	for t in table:
		r -= int(t[1])
		if r <= 0:
			return t[0]
	return table[0][0]
