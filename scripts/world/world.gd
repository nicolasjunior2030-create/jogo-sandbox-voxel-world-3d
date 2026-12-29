class_name World
extends Node3D
## Chunk manager and voxel world API.
## - Streams chunks around focus points with WorkerThreadPool (generation,
##   disk loading and meshing run off the main thread).
## - Owns block access, block light propagation, liquids, falling blocks,
##   random ticks (crops, saplings, grass) and block entities.

signal block_changed(pos: Vector3i, old_id: int, new_id: int)
signal chunk_ready(key: Vector2i)
signal block_entity_changed(pos: Vector3i)

var dimension := Voxel.DIM_OVERWORLD
var world_seed := 0
var generator: GeneratorBase
var chunks: Dictionary = {}          # Vector2i -> Chunk
var render_distance := 6
var max_tasks := 3
var remote := false                  # true on multiplayer clients
var is_server := true
var save_enabled := true
var focus_points: Array = []         # Array of [Vector3, bool mesh]
var spawned_uids: Dictionary = {}    # structure NPC uids already spawned (persisted)

var _mutex := Mutex.new()
var _gen_results: Array = []
var _mesh_results: Array = []
var _pending_gen: Dictionary = {}    # key -> true
var _pending_mesh: Dictionary = {}   # key -> true
var _active_tasks: Array = []        # task ids
var _liquid_queue: Dictionary = {}   # Vector3i -> true
var _liquid_timer := 0.0
var _lava_timer := 0.0
var _gravity_queue: Dictionary = {}
var _gravity_timer := 0.0
var _tick_timer := 0.0
var _rng := RandomNumberGenerator.new()
var growth_boost := 1.0               # crops grow faster while it rains (set by Weather)
var _sections_root: Node3D
var _closing := false
var stats := {"gen_ms": 0.0, "mesh_ms": 0.0, "chunks": 0, "meshes": 0}

const RANDOM_TICK_RADIUS := 4
const RANDOM_TICKS_PER_SECTION := 2


func _ready() -> void:
	Mesher._static_init_tables()
	_sections_root = Node3D.new()
	_sections_root.name = "Sections"
	add_child(_sections_root)
	max_tasks = clampi(OS.get_processor_count() - 1, 1, 4)
	if OS.has_feature("web"):
		# The web build has no worker threads: each task runs inline on the main
		# thread, so keep it to one chunk job per frame.
		max_tasks = 1
	_rng.randomize()


var _light_floor := 0.06


func setup(dim: String, seed_value: int, opts: Dictionary = {}) -> void:
	dimension = dim
	world_seed = seed_value
	match dim:
		Voxel.DIM_VOLCANIC:
			generator = VolcanicGenerator.new(seed_value)
		Voxel.DIM_MYSTIC:
			generator = MysticGenerator.new(seed_value)
		_:
			if opts.get("world_type", "default") == "flat":
				generator = FlatGenerator.new(seed_value)
			else:
				generator = OverworldGenerator.new(seed_value)
	generator.configure(opts)
	var af: Color = generator.environment_profile().get("ambient_floor", Color(0, 0, 0))
	_light_floor = maxf(0.06, af.v)


func _exit_tree() -> void:
	shutdown()


func shutdown() -> void:
	_closing = true
	for t in _active_tasks:
		WorkerThreadPool.wait_for_task_completion(t)
	_active_tasks.clear()


# ------------------------------------------------------------------ streaming
func set_focus(points: Array) -> void:
	focus_points = points


func _process(delta: float) -> void:
	if generator == null or _closing:
		return
	_reap_tasks()
	_integrate_results()
	_schedule()
	if remote:
		return
	_liquid_timer += delta
	if _liquid_timer >= 0.25:
		_liquid_timer = 0.0
		_process_liquids(1)
	_lava_timer += delta
	if _lava_timer >= 0.75:
		_lava_timer = 0.0
		_process_liquids(2)
	_gravity_timer += delta
	if _gravity_timer >= 0.08:
		_gravity_timer = 0.0
		_process_gravity()
	if is_server:
		_tick_timer += delta
		if _tick_timer >= 0.5:
			_tick_timer = 0.0
			_random_ticks()


func _reap_tasks() -> void:
	var still: Array = []
	for t in _active_tasks:
		if WorkerThreadPool.is_task_completed(t):
			WorkerThreadPool.wait_for_task_completion(t)
		else:
			still.append(t)
	_active_tasks = still


func _schedule() -> void:
	if focus_points.is_empty():
		return
	# collect wanted chunks
	var wanted: Dictionary = {}
	var order: Array = []
	for fp in focus_points:
		var c := Voxel.chunk_of_pos(fp[0])
		var r: int = render_distance + 1 if fp[1] else 3
		for dz in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var d2 := dx * dx + dz * dz
				if d2 > (r + 0.5) * (r + 0.5):
					continue
				var k := Vector2i(c.x + dx, c.y + dz)
				if not wanted.has(k) or wanted[k] > d2:
					if not wanted.has(k):
						order.append(k)
					wanted[k] = d2
	order.sort_custom(func(a, b): return wanted[a] < wanted[b])
	# generation
	for k in order:
		if _active_tasks.size() >= max_tasks:
			break
		if chunks.has(k) or _pending_gen.has(k):
			continue
		_pending_gen[k] = true
		var t := WorkerThreadPool.add_task(_task_generate.bind(k), false, "gen")
		_active_tasks.append(t)
	# meshing (only chunks inside the render distance of a meshing focus)
	var mesh_candidates: Array = []
	for k in chunks:
		var ch: Chunk = chunks[k]
		if ch.mesh_dirty == 0 or _pending_mesh.has(k) or ch.remote_wait:
			continue
		if not _in_mesh_range(k):
			continue
		if not _neighbors_ready(k):
			continue
		mesh_candidates.append(k)
	mesh_candidates.sort_custom(func(a, b): return _mesh_priority(a) < _mesh_priority(b))
	for k in mesh_candidates:
		if _active_tasks.size() >= max_tasks + 1:
			break
		var ch: Chunk = chunks[k]
		var snap := _snapshot(k, ch.mesh_dirty)
		ch.mesh_dirty = 0
		_pending_mesh[k] = true
		var t := WorkerThreadPool.add_task(_task_mesh.bind(k, snap), false, "mesh")
		_active_tasks.append(t)
	# unloading
	var to_unload: Array = []
	for k in chunks:
		var keep := false
		for fp in focus_points:
			var c := Voxel.chunk_of_pos(fp[0])
			var r: int = (render_distance + 3) if fp[1] else 5
			if absi(k.x - c.x) <= r and absi(k.y - c.y) <= r:
				keep = true
				break
		if not keep:
			to_unload.append(k)
	for k in to_unload:
		unload_chunk(k)


func _mesh_priority(k: Vector2i) -> float:
	var best := INF
	for fp in focus_points:
		if not fp[1]:
			continue
		var c := Voxel.chunk_of_pos(fp[0])
		best = minf(best, float((k - c).length_squared()))
	var ch: Chunk = chunks[k]
	if ch.meshed:
		best -= 10000.0  # edits of visible chunks first
	return best


func _in_mesh_range(k: Vector2i) -> bool:
	for fp in focus_points:
		if not fp[1]:
			continue
		var c := Voxel.chunk_of_pos(fp[0])
		if absi(k.x - c.x) <= render_distance and absi(k.y - c.y) <= render_distance:
			return true
	return false


func _neighbors_ready(k: Vector2i) -> bool:
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var n := Vector2i(k.x + dx, k.y + dz)
			if not chunks.has(n):
				return false
			if (chunks[n] as Chunk).remote_wait:
				return false
	return true


func _snapshot(k: Vector2i, mask: int) -> Dictionary:
	var bl: Array = []
	var li: Array = []
	var hs: Array = []
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var ch: Chunk = chunks[Vector2i(k.x + dx, k.y + dz)]
			bl.append(ch.blocks.duplicate())
			li.append(ch.light.duplicate())
			hs.append(ch.heightmap.duplicate())
	var c: Chunk = chunks[k]
	return {"blocks": bl, "light": li, "height": hs, "tint": c.tint.duplicate(), "meta": c.meta.duplicate(),
		"mask": mask, "counts": c.section_count.duplicate()}


# ------------------------------------------------------------------ worker tasks
func _task_generate(k: Vector2i) -> void:
	if _closing:
		return
	var t0 := Time.get_ticks_usec()
	var ch := Chunk.new(k)
	var loaded := false
	if not remote:
		var data := SaveManager.load_chunk_bytes(dimension, k)
		if data.size() > 0:
			loaded = ch.deserialize(data)
			if not loaded:
				Log.warn("Corrupted chunk %s, regenerating" % str(k))
	if not loaded:
		ch = Chunk.new(k)
		generator.generate(ch)
	ch.finalize_generation()
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	_mutex.lock()
	_gen_results.append([k, ch, ms])
	_mutex.unlock()


func _task_mesh(k: Vector2i, snap: Dictionary) -> void:
	if _closing:
		return
	var t0 := Time.get_ticks_usec()
	var res := Mesher.build(snap)
	var ms := (Time.get_ticks_usec() - t0) / 1000.0
	_mutex.lock()
	_mesh_results.append([k, res, ms])
	_mutex.unlock()


func _integrate_results() -> void:
	_mutex.lock()
	var gens := _gen_results
	var meshes := _mesh_results
	_gen_results = []
	_mesh_results = []
	_mutex.unlock()
	for r in gens:
		var k: Vector2i = r[0]
		_pending_gen.erase(k)
		var ch: Chunk = r[1]
		stats["gen_ms"] = lerpf(stats["gen_ms"], r[2], 0.1)
		chunks[k] = ch
		ch.mesh_dirty = (1 << Voxel.SECTIONS) - 1
		if remote:
			ch.remote_wait = true
			Net.request_chunk(dimension, k)
		_on_chunk_integrated(ch)
		chunk_ready.emit(k)
	var t0 := Time.get_ticks_msec()
	for r in meshes:
		var k: Vector2i = r[0]
		_pending_mesh.erase(k)
		stats["mesh_ms"] = lerpf(stats["mesh_ms"], r[2], 0.1)
		if not chunks.has(k):
			continue
		_apply_mesh(chunks[k], r[1])
	stats["chunks"] = chunks.size()
	if Time.get_ticks_msec() - t0 > 30:
		Log.debug("mesh upload took %d ms" % (Time.get_ticks_msec() - t0))


func _on_chunk_integrated(ch: Chunk) -> void:
	# schedule liquids that may flow at load (only around edits, not natural terrain)
	if is_server and ch.pending_mobs.size() > 0:
		var g := get_parent()
		if g and g.has_method("spawn_structure_mobs"):
			g.spawn_structure_mobs(ch.pending_mobs, self)
		ch.pending_mobs.clear()
	# block entities that need ticking (furnaces) are tracked by the game
	var gm := get_parent()
	if gm and gm.has_method("on_chunk_loaded"):
		gm.on_chunk_loaded(ch)


func _apply_mesh(ch: Chunk, res: Dictionary) -> void:
	var origin := Vector3(ch.key.x * 16, 0, ch.key.y * 16)
	for sy in res:
		var surfaces: Array = res[sy]
		var mi: MeshInstance3D = ch.sections[sy]
		var has_any := surfaces[0] != null or surfaces[1] != null or surfaces[2] != null
		if not has_any:
			if mi:
				mi.queue_free()
				ch.sections[sy] = null
			continue
		var mesh := ArrayMesh.new()
		var mats := [Registry.mat_opaque, Registry.mat_cutout, Registry.mat_translucent]
		for i in 3:
			if surfaces[i] != null:
				mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, surfaces[i])
				mesh.surface_set_material(mesh.get_surface_count() - 1, mats[i])
		if mi == null:
			mi = MeshInstance3D.new()
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.position = origin + Vector3(0, sy * Voxel.SECTION, 0)
			_sections_root.add_child(mi)
			ch.sections[sy] = mi
		mi.mesh = mesh
	ch.meshed = true
	stats["meshes"] = _sections_root.get_child_count()


## Rebuilds every loaded mesh (after a change of mesher options).
func remesh_all() -> void:
	for ch: Chunk in chunks.values():
		if ch.generated:
			ch.mesh_dirty = (1 << Voxel.SECTIONS) - 1


func unload_chunk(k: Vector2i) -> void:
	var ch: Chunk = chunks.get(k)
	if ch == null:
		return
	if ch.modified and save_enabled and not remote:
		SaveManager.save_chunk(dimension, ch)
		ch.modified = false
	var gm := get_parent()
	if gm and gm.has_method("on_chunk_unloaded"):
		gm.on_chunk_unloaded(ch)
	for mi in ch.sections:
		if mi:
			(mi as Node).queue_free()
	chunks.erase(k)


func save_all() -> int:
	var n := 0
	if remote or not save_enabled:
		return 0
	for k in chunks:
		var ch: Chunk = chunks[k]
		if ch.modified:
			if SaveManager.save_chunk(dimension, ch):
				ch.modified = false
				n += 1
	return n


func clear_all() -> void:
	shutdown()
	for k in chunks.keys():
		var ch: Chunk = chunks[k]
		for mi in ch.sections:
			if mi:
				(mi as Node).queue_free()
	chunks.clear()
	_pending_gen.clear()
	_pending_mesh.clear()
	_gen_results.clear()
	_mesh_results.clear()
	_closing = false


func is_area_ready(p: Vector3, radius: int = 1) -> bool:
	var c := Voxel.chunk_of_pos(p)
	for dz in range(-radius, radius + 1):
		for dx in range(-radius, radius + 1):
			var ch: Chunk = chunks.get(Vector2i(c.x + dx, c.y + dz))
			if ch == null or ch.remote_wait:
				return false
	return true


func is_chunk_meshed(p: Vector3) -> bool:
	var ch: Chunk = chunks.get(Voxel.chunk_of_pos(p))
	return ch != null and ch.meshed


func loading_progress(p: Vector3) -> float:
	var c := Voxel.chunk_of_pos(p)
	var total := 0
	var done := 0
	var r := mini(render_distance, 3)
	for dz in range(-r, r + 1):
		for dx in range(-r, r + 1):
			total += 1
			var ch: Chunk = chunks.get(Vector2i(c.x + dx, c.y + dz))
			if ch and ch.meshed:
				done += 1
	return float(done) / float(total)


# ------------------------------------------------------------------ multiplayer (client side)
## Applies authoritative chunk data from the server. Empty data means the
## server copy is unmodified, so the locally generated terrain is correct.
func apply_remote_chunk(k: Vector2i, data: PackedByteArray) -> void:
	var ch: Chunk = chunks.get(k)
	if ch == null:
		return
	if data.size() > 0:
		var nc := Chunk.new(k)
		if nc.deserialize(data):
			nc.finalize_generation()
			ch.blocks = nc.blocks
			ch.tint = nc.tint
			ch.biome = nc.biome
			ch.meta = nc.meta
			ch.block_entities = nc.block_entities
			ch.light = nc.light
			ch.heightmap = nc.heightmap
			ch.section_count = nc.section_count
			ch.emitters = nc.emitters
	ch.modified = false
	ch.remote_wait = false
	ch.mesh_dirty = (1 << Voxel.SECTIONS) - 1
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			var n: Chunk = chunks.get(k + Vector2i(dx, dz))
			if n and n != ch:
				n.mesh_dirty = (1 << Voxel.SECTIONS) - 1


## Block update received from the server (no local simulation scheduling).
func apply_remote_block(p: Vector3i, id: int, meta_v: int) -> void:
	set_block(p.x, p.y, p.z, id, true, false)
	if meta_v >= 0:
		set_block_meta(p, meta_v)


# ------------------------------------------------------------------ block access
func get_block(x: int, y: int, z: int) -> int:
	if y < 0 or y >= Voxel.HEIGHT:
		return 0
	var ch: Chunk = chunks.get(Vector2i(x >> 4, z >> 4))
	if ch == null:
		return 0
	return ch.blocks[(y << 8) | ((z & 15) << 4) | (x & 15)]


func get_block_v(p: Vector3i) -> int:
	return get_block(p.x, p.y, p.z)


func is_loaded(x: int, z: int) -> bool:
	return chunks.has(Vector2i(x >> 4, z >> 4))


func get_light(x: int, y: int, z: int) -> int:
	if y < 0 or y >= Voxel.HEIGHT:
		return 0
	var ch: Chunk = chunks.get(Vector2i(x >> 4, z >> 4))
	if ch == null:
		return 0
	return ch.light[(y << 8) | ((z & 15) << 4) | (x & 15)]


func get_sky_light(x: int, y: int, z: int) -> float:
	## 0..15 approximate sky light at a position (heightmap based)
	var ch: Chunk = chunks.get(Vector2i(x >> 4, z >> 4))
	if ch == null:
		return 15.0
	var h: int = ch.heightmap[((z & 15) << 4) | (x & 15)]
	if y >= h:
		return 15.0
	return maxf(0.0, 15.0 - (h - y) * 1.5)


func light_factor_at(p: Vector3, daylight: float) -> float:
	## brightness 0..1 for entity shading at a world position
	var x := floori(p.x)
	var y := floori(p.y + 0.5)
	var z := floori(p.z)
	var sky := get_sky_light(x, y, z) * daylight
	var blk := float(get_light(x, y, z))
	var l := maxf(sky, blk) / 15.0
	return clampf(pow(0.8, (1.0 - l) * 15.0), _light_floor, 1.0)


func get_block_meta(p: Vector3i) -> int:
	var ch: Chunk = chunks.get(Vector2i(p.x >> 4, p.z >> 4))
	if ch == null:
		return 0
	return int(ch.meta.get(Voxel.idx(p.x & 15, p.y, p.z & 15), 0))


func set_block_meta(p: Vector3i, v: int) -> void:
	var ch: Chunk = chunks.get(Vector2i(p.x >> 4, p.z >> 4))
	if ch == null:
		return
	ch.meta[Voxel.idx(p.x & 15, p.y, p.z & 15)] = v
	ch.modified = true
	_mark_dirty(p)


func surface_y(x: int, z: int) -> int:
	var ch: Chunk = chunks.get(Vector2i(x >> 4, z >> 4))
	if ch == null:
		return generator.surface_height(x, z) + 1
	var y := Voxel.HEIGHT - 1
	while y > 0:
		var b := ch.blocks[(y << 8) | ((z & 15) << 4) | (x & 15)]
		if b != 0 and Registry.solid[b] != 0:
			return y + 1
		y -= 1
	return 0


## Main block mutation entry point. Returns false when the chunk isn't loaded.
func set_block(x: int, y: int, z: int, id: int, notify := true, schedule := true) -> bool:
	if y < 0 or y >= Voxel.HEIGHT:
		return false
	var key := Vector2i(x >> 4, z >> 4)
	var ch: Chunk = chunks.get(key)
	if ch == null:
		return false
	var lx := x & 15
	var lz := z & 15
	var i := (y << 8) | (lz << 4) | lx
	var old := ch.blocks[i]
	if old == id:
		return true
	ch.blocks[i] = id
	ch.modified = true
	var sy := y >> 4
	if old == 0:
		ch.section_count[sy] += 1
	elif id == 0:
		ch.section_count[sy] -= 1
	if id == 0 or Registry.front_tex[id] < 0:
		ch.meta.erase(i)
	# heightmap
	var hi := (lz << 4) | lx
	var h: int = ch.heightmap[hi]
	var old_h := h
	if Registry.sky_block[id] != 0 and y + 1 > h:
		h = y + 1
	elif Registry.sky_block[id] == 0 and y + 1 == h:
		var yy := y - 1
		h = 0
		while yy >= 0:
			if Registry.sky_block[ch.blocks[(yy << 8) | hi]] != 0:
				h = yy + 1
				break
			yy -= 1
	ch.heightmap[hi] = h
	# block entities
	var p := Vector3i(x, y, z)
	if ch.block_entities.has(p) and Registry.block_name(id) != str(ch.block_entities[p].get("block", Registry.block_name(old))):
		var be: Dictionary = ch.block_entities[p]
		ch.block_entities.erase(p)
		block_entity_changed.emit(p)
		var gm := get_parent()
		if gm and gm.has_method("on_block_entity_removed"):
			gm.on_block_entity_removed(p, be)
	# light
	_update_light_after_change(p, ch, i, old, id)
	# dirty sections
	_mark_dirty(p)
	if old_h != h:
		var lo := mini(old_h, h) - 1
		var hi2 := maxi(old_h, h)
		var s0 := clampi(lo >> 4, 0, Voxel.SECTIONS - 1)
		var s1 := clampi(hi2 >> 4, 0, Voxel.SECTIONS - 1)
		for s in range(s0, s1 + 1):
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					var nc: Chunk = chunks.get(Vector2i((x + dx) >> 4, (z + dz) >> 4))
					if nc:
						nc.mesh_dirty |= 1 << s
	if schedule:
		_schedule_neighbors(p)
	if notify:
		block_changed.emit(p, old, id)
	return true


func set_block_v(p: Vector3i, id: int) -> bool:
	return set_block(p.x, p.y, p.z, id)


func _mark_dirty(p: Vector3i) -> void:
	var lx := p.x & 15
	var lz := p.z & 15
	var sy := p.y >> 4
	var ly := p.y & 15
	var masks := 1 << sy
	if ly == 0 and sy > 0:
		masks |= 1 << (sy - 1)
	if ly == 15 and sy < Voxel.SECTIONS - 1:
		masks |= 1 << (sy + 1)
	var dxs := [0]
	var dzs := [0]
	if lx == 0:
		dxs.append(-1)
	elif lx == 15:
		dxs.append(1)
	if lz == 0:
		dzs.append(-1)
	elif lz == 15:
		dzs.append(1)
	for dz in dzs:
		for dx in dxs:
			var nc: Chunk = chunks.get(Vector2i((p.x >> 4) + dx, (p.z >> 4) + dz))
			if nc:
				nc.mesh_dirty |= masks


func _schedule_neighbors(p: Vector3i) -> void:
	for d in [Vector3i.ZERO, Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
		var q: Vector3i = p + d
		var b := get_block_v(q)
		if Registry.liquid[b] != 0:
			_liquid_queue[q] = true
		if Registry.block(b).get("falling", false):
			_gravity_queue[q] = true
		if Registry.block(b).get("needs_support", false) and d != Vector3i(0, -1, 0):
			var below := get_block(q.x, q.y - 1, q.z)
			if Registry.solid[below] == 0 or Registry.liquid[below] != 0:
				_break_unsupported(q, b)
		elif Registry.block(b).has("attach") and not attached_ok(q, b):
			_break_unsupported(q, b)


## Ladders and vines need the wall behind them; a vine may instead hang
## from the vine (or the block) right above it.
func attached_ok(q: Vector3i, b: int) -> bool:
	var info := Registry.block(b)
	var att: Array = info.get("attach", [])
	if att.size() < 3:
		return true
	var w := get_block(q.x + int(att[0]), q.y + int(att[1]), q.z + int(att[2]))
	if Registry.solid[w] != 0 and Registry.liquid[w] == 0:
		return true
	if info.get("hangs", false):
		var up := get_block(q.x, q.y + 1, q.z)
		if Registry.block(up).get("hangs", false) or (Registry.solid[up] != 0 and Registry.liquid[up] == 0):
			return true
	return false


func _break_unsupported(q: Vector3i, b: int) -> void:
	# vines below a broken vine lose their hold too, so let the update run on
	set_block(q.x, q.y, q.z, 0, true, Registry.block(b).get("hangs", false))
	var gm := get_parent()
	if gm and gm.has_method("drop_block_items"):
		gm.drop_block_items(q, b, "")


# ------------------------------------------------------------------ block light (cross-chunk BFS)
func _set_light_raw(x: int, y: int, z: int, v: int) -> void:
	var ch: Chunk = chunks.get(Vector2i(x >> 4, z >> 4))
	if ch == null or y < 0 or y >= Voxel.HEIGHT:
		return
	ch.light[(y << 8) | ((z & 15) << 4) | (x & 15)] = v
	_mark_dirty(Vector3i(x, y, z))


func _update_light_after_change(p: Vector3i, ch: Chunk, i: int, old: int, id: int) -> void:
	var em_old: int = Registry.emission[old]
	var em_new: int = Registry.emission[id]
	if em_old > 0:
		ch.emitters.erase(i)
	if em_new > 0:
		ch.emitters[i] = em_new
	var op_changed: bool = Registry.opaque[old] != Registry.opaque[id]
	if em_old == 0 and em_new == 0 and not op_changed:
		return
	var cur := get_light(p.x, p.y, p.z)
	# quick exit: nothing lit around and no emitter involved
	if em_old == 0 and em_new == 0 and cur == 0:
		var any := false
		for d in Registry.FACE_DIRS:
			if get_light(p.x + d.x, p.y + d.y, p.z + d.z) > 0:
				any = true
				break
		if not any:
			return
	var add_queue: Array = []
	if cur > 0 and (em_old > 0 or Registry.opaque[id] != 0 or em_new < cur):
		_remove_light(p, cur, add_queue)
	if em_new > 0:
		_set_light_raw(p.x, p.y, p.z, em_new)
		add_queue.append(p)
	if Registry.opaque[id] == 0:
		for d in Registry.FACE_DIRS:
			var q: Vector3i = p + d
			if get_light(q.x, q.y, q.z) > 1:
				add_queue.append(q)
	_propagate_light(add_queue)


func _remove_light(start: Vector3i, value: int, add_queue: Array) -> void:
	var queue: Array = [[start, value]]
	_set_light_raw(start.x, start.y, start.z, 0)
	var head := 0
	var guard := 0
	while head < queue.size() and guard < 40000:
		guard += 1
		var e: Array = queue[head]
		head += 1
		var p: Vector3i = e[0]
		var v: int = e[1]
		for d in Registry.FACE_DIRS:
			var q: Vector3i = p + d
			var nl := get_light(q.x, q.y, q.z)
			if nl == 0:
				continue
			if nl < v:
				_set_light_raw(q.x, q.y, q.z, 0)
				queue.append([q, nl])
				var em: int = Registry.emission[get_block_v(q)]
				if em > 0:
					_set_light_raw(q.x, q.y, q.z, em)
					add_queue.append(q)
			else:
				add_queue.append(q)


func _propagate_light(queue: Array) -> void:
	var head := 0
	var guard := 0
	var op := Registry.opaque
	while head < queue.size() and guard < 60000:
		guard += 1
		var p: Vector3i = queue[head]
		head += 1
		var l := get_light(p.x, p.y, p.z)
		if l <= 1:
			continue
		for d in Registry.FACE_DIRS:
			var q: Vector3i = p + d
			if q.y < 0 or q.y >= Voxel.HEIGHT:
				continue
			var b := get_block_v(q)
			if op[b] != 0:
				continue
			if get_light(q.x, q.y, q.z) + 2 <= l:
				_set_light_raw(q.x, q.y, q.z, l - 1)
				queue.append(q)


# ------------------------------------------------------------------ raycast
## DDA voxel traversal. Returns {} or {pos, normal, block, point, dist}
func raycast(origin: Vector3, dir: Vector3, max_dist: float, include_liquids := false) -> Dictionary:
	dir = dir.normalized()
	var p := Vector3i(floori(origin.x), floori(origin.y), floori(origin.z))
	var step := Vector3i(1 if dir.x > 0 else -1, 1 if dir.y > 0 else -1, 1 if dir.z > 0 else -1)
	var t_delta := Vector3(absf(1.0 / dir.x) if dir.x != 0 else INF, absf(1.0 / dir.y) if dir.y != 0 else INF, absf(1.0 / dir.z) if dir.z != 0 else INF)
	var t_max := Vector3(
		((p.x + 1 - origin.x) if dir.x > 0 else (origin.x - p.x)) * t_delta.x,
		((p.y + 1 - origin.y) if dir.y > 0 else (origin.y - p.y)) * t_delta.y,
		((p.z + 1 - origin.z) if dir.z > 0 else (origin.z - p.z)) * t_delta.z)
	var normal := Vector3i.ZERO
	var t := 0.0
	var guard := 0
	while t <= max_dist and guard < 256:
		guard += 1
		var b := get_block(p.x, p.y, p.z)
		if b != 0:
			var rt := Registry.render_type[b]
			var lq := Registry.liquid[b] != 0
			if (not lq) or include_liquids:
				if rt == Registry.RT_CUBE or rt == Registry.RT_CUTOUT or rt == Registry.RT_TRANSLUCENT or lq:
					return {"pos": p, "normal": normal, "block": b, "point": origin + dir * t, "dist": t}
				# partial blocks: test their boxes
				var boxes: Array = Registry.block_boxes[b]
				if rt == Registry.RT_CROSS:
					boxes = [AABB(Vector3(0.15, 0, 0.15), Vector3(0.7, 0.8, 0.7))]
				elif rt == Registry.RT_TORCH:
					boxes = [AABB(Vector3(0.3, 0, 0.3), Vector3(0.4, 0.7, 0.4))]
				for bx: AABB in boxes:
					var wb := AABB(bx.position + Vector3(p), bx.size)
					var hit = wb.intersects_ray(origin, dir)
					if hit != null:
						var hp: Vector3 = hit
						var dist := origin.distance_to(hp)
						if dist <= max_dist:
							var n := _box_hit_normal(wb, hp)
							return {"pos": p, "normal": n if n != Vector3i.ZERO else normal, "block": b, "point": hp, "dist": dist}
		if t_max.x < t_max.y and t_max.x < t_max.z:
			p.x += step.x
			t = t_max.x
			t_max.x += t_delta.x
			normal = Vector3i(-step.x, 0, 0)
		elif t_max.y < t_max.z:
			p.y += step.y
			t = t_max.y
			t_max.y += t_delta.y
			normal = Vector3i(0, -step.y, 0)
		else:
			p.z += step.z
			t = t_max.z
			t_max.z += t_delta.z
			normal = Vector3i(0, 0, -step.z)
	return {}


static func _box_hit_normal(b: AABB, hp: Vector3) -> Vector3i:
	var e := 0.002
	if absf(hp.x - b.position.x) < e:
		return Vector3i(-1, 0, 0)
	if absf(hp.x - b.end.x) < e:
		return Vector3i(1, 0, 0)
	if absf(hp.y - b.position.y) < e:
		return Vector3i(0, -1, 0)
	if absf(hp.y - b.end.y) < e:
		return Vector3i(0, 1, 0)
	if absf(hp.z - b.position.z) < e:
		return Vector3i(0, 0, -1)
	if absf(hp.z - b.end.z) < e:
		return Vector3i(0, 0, 1)
	return Vector3i.ZERO


# ------------------------------------------------------------------ collision
func collision_boxes(region: AABB) -> Array:
	## world-space AABBs of solid blocks intersecting `region`
	var out: Array = []
	var x0 := floori(region.position.x)
	var y0 := floori(region.position.y)
	var z0 := floori(region.position.z)
	var x1 := floori(region.end.x)
	var y1 := floori(region.end.y)
	var z1 := floori(region.end.z)
	var solid := Registry.solid
	for y in range(maxi(y0, 0), mini(y1, Voxel.HEIGHT - 1) + 1):
		for z in range(z0, z1 + 1):
			for x in range(x0, x1 + 1):
				var b := get_block(x, y, z)
				if b == 0:
					if not is_loaded(x, z):
						out.append(AABB(Vector3(x, y, z), Vector3.ONE))  # unloaded = wall
					continue
				if solid[b] == 0:
					continue
				var rt := Registry.render_type[b]
				if rt == Registry.RT_CUBE or rt == Registry.RT_CUTOUT or rt == Registry.RT_TRANSLUCENT:
					out.append(AABB(Vector3(x, y, z), Vector3.ONE))
				else:
					var cbs: Array = Registry.collision_boxes[b]
					if rt == Registry.RT_FENCE:
						out.append(AABB(Vector3(x + 0.375, y, z + 0.375), Vector3(0.25, 1.5, 0.25)))
						for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
							var n := get_block(x + d.x, y, z + d.z)
							if Registry.render_type[n] == Registry.RT_FENCE or Registry.opaque[n] != 0:
								var c := Vector3(x + 0.5, y, z + 0.5) + Vector3(d) * 0.3125
								out.append(AABB(c - Vector3(0.125 + absf(d.x) * 0.1875, 0, 0.125 + absf(d.z) * 0.1875), Vector3(0.25 + absf(d.x) * 0.375, 1.5, 0.25 + absf(d.z) * 0.375)))
						continue
					for cb: AABB in cbs:
						out.append(AABB(cb.position + Vector3(x, y, z), cb.size))
	return out


func block_at_pos(p: Vector3) -> int:
	return get_block(floori(p.x), floori(p.y), floori(p.z))


func liquid_at(p: Vector3) -> int:
	return Registry.liquid[block_at_pos(p)]


# ------------------------------------------------------------------ block entities
func get_block_entity(p: Vector3i) -> Dictionary:
	var ch: Chunk = chunks.get(Vector2i(p.x >> 4, p.z >> 4))
	if ch == null:
		return {}
	return ch.block_entities.get(p, {})


func set_block_entity(p: Vector3i, data: Dictionary) -> void:
	var ch: Chunk = chunks.get(Vector2i(p.x >> 4, p.z >> 4))
	if ch == null:
		return
	if data.is_empty():
		ch.block_entities.erase(p)
	else:
		ch.block_entities[p] = data
	ch.modified = true
	block_entity_changed.emit(p)


func all_block_entities(types: Array) -> Array:
	var out: Array = []
	for k in chunks:
		var ch: Chunk = chunks[k]
		for p in ch.block_entities:
			var e: Dictionary = ch.block_entities[p]
			if e.get("type", "") in types:
				out.append([p, e])
	return out


# ------------------------------------------------------------------ liquids
func schedule_liquid(p: Vector3i) -> void:
	_liquid_queue[p] = true


func _liquid_ids(kind: int) -> Array:
	# [source_id, flow ids by level (index = level)]
	if kind == 1:
		return [Registry.id_of("water"), 8]
	return [Registry.id_of("lava"), 4]


func liquid_id(kind: int, level: int) -> int:
	if kind == 1:
		if level >= 8:
			return Registry.id_of("water")
		return Registry.id_of("water_flow_%d" % level)
	if level >= 4:
		return Registry.id_of("lava")
	return Registry.id_of("lava_flow_%d" % level)


func _process_liquids(kind: int) -> void:
	if not is_server:
		return
	var todo: Array = []
	for p in _liquid_queue.keys():
		var b := get_block_v(p)
		if Registry.liquid[b] == kind or (Registry.liquid[b] == 0):
			todo.append(p)
	var budget := 160
	for p: Vector3i in todo:
		if budget <= 0:
			break
		budget -= 1
		_liquid_queue.erase(p)
		_liquid_step(p, kind)


func _liquid_step(p: Vector3i, kind: int) -> void:
	var b := get_block_v(p)
	var LQ := Registry.liquid
	if LQ[b] != kind:
		return
	var maxl := 8 if kind == 1 else 4
	var level: int = Registry.liquid_level[b]
	var is_source := level >= maxl
	# interactions with the other liquid
	for d in Registry.FACE_DIRS:
		var q: Vector3i = p + d
		var nb := get_block_v(q)
		if LQ[nb] != 0 and LQ[nb] != kind:
			if kind == 2:
				# lava touching water
				set_block(p.x, p.y, p.z, Registry.id_of("obsidian") if is_source else Registry.id_of("cobblestone"))
				return
			elif d != Vector3i(0, 1, 0):
				var nl: int = Registry.liquid_level[nb]
				set_block(q.x, q.y, q.z, Registry.id_of("obsidian") if nl >= 4 else Registry.id_of("cobblestone"))
	if not is_source:
		# recompute level from neighbours
		var above := get_block(p.x, p.y + 1, p.z)
		var new_level := 0
		if LQ[above] == kind:
			new_level = maxl - 1
		var sources := 0
		for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
			var nb := get_block_v(p + d)
			if LQ[nb] == kind:
				var nl: int = Registry.liquid_level[nb]
				if nl >= maxl:
					sources += 1
				new_level = maxi(new_level, nl - (1 if kind == 1 else 1))
		if kind == 1 and sources >= 2:
			var below := get_block(p.x, p.y - 1, p.z)
			if Registry.solid[below] != 0 or below == Registry.id_of("water"):
				new_level = maxl
		if new_level <= 0:
			set_block(p.x, p.y, p.z, 0)
			return
		new_level = mini(new_level, maxl if (kind == 1 and sources >= 2) else maxl - 1)
		if new_level != level:
			set_block(p.x, p.y, p.z, liquid_id(kind, new_level))
			level = new_level
	# flow down first
	var below_p := Vector3i(p.x, p.y - 1, p.z)
	var below := get_block_v(below_p)
	if p.y > 0 and _can_flow_into(below, kind):
		_flow_into(below_p, below, kind, maxl - 1)
		return
	if level <= 1:
		return
	if LQ[below] == kind and Registry.liquid_level[below] >= maxl - 1 and not is_source:
		return
	for d in [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]:
		var q: Vector3i = p + d
		var nb := get_block_v(q)
		if not is_loaded(q.x, q.z):
			continue
		if _can_flow_into(nb, kind):
			_flow_into(q, nb, kind, level - 1)
		elif LQ[nb] == kind and Registry.liquid_level[nb] < level - 1:
			set_block(q.x, q.y, q.z, liquid_id(kind, level - 1))


func _can_flow_into(b: int, kind: int) -> bool:
	if b == 0:
		return true
	if Registry.liquid[b] != 0:
		return false
	return Registry.replaceable[b] != 0 or (Registry.solid[b] == 0 and Registry.render_type[b] == Registry.RT_CROSS)


func _flow_into(q: Vector3i, old: int, kind: int, level: int) -> void:
	if old != 0:
		var gm := get_parent()
		if gm and gm.has_method("drop_block_items"):
			gm.drop_block_items(q, old, "")
	set_block(q.x, q.y, q.z, liquid_id(kind, level))


# ------------------------------------------------------------------ gravity (sand, gravel)
func _process_gravity() -> void:
	if not is_server or _gravity_queue.is_empty():
		return
	var items := _gravity_queue.keys()
	_gravity_queue.clear()
	for p: Vector3i in items:
		var b := get_block_v(p)
		if not Registry.block(b).get("falling", false):
			continue
		var below := get_block(p.x, p.y - 1, p.z)
		if p.y > 0 and (below == 0 or Registry.liquid[below] != 0 or Registry.replaceable[below] != 0):
			set_block(p.x, p.y, p.z, 0)
			set_block(p.x, p.y - 1, p.z, b)
			_gravity_queue[Vector3i(p.x, p.y - 1, p.z)] = true


# ------------------------------------------------------------------ random ticks
func _random_ticks() -> void:
	var GRASS := Registry.id_of("grass")
	var DIRT := Registry.id_of("dirt")
	var FARMLAND := Registry.id_of("farmland")
	var CACTUS := Registry.id_of("cactus")
	var w0 := Registry.id_of("wheat_0")
	var w3 := Registry.id_of("wheat_3")
	for fp in focus_points:
		var c := Voxel.chunk_of_pos(fp[0])
		for dz in range(-RANDOM_TICK_RADIUS, RANDOM_TICK_RADIUS + 1):
			for dx in range(-RANDOM_TICK_RADIUS, RANDOM_TICK_RADIUS + 1):
				var ch: Chunk = chunks.get(Vector2i(c.x + dx, c.y + dz))
				if ch == null:
					continue
				for sy in Voxel.SECTIONS:
					if ch.section_count[sy] == 0:
						continue
					for n in RANDOM_TICKS_PER_SECTION:
						var lx := _rng.randi_range(0, 15)
						var lz := _rng.randi_range(0, 15)
						var y := sy * 16 + _rng.randi_range(0, 15)
						var b := ch.blocks[Voxel.idx(lx, y, lz)]
						if b == 0:
							continue
						var wx := ch.key.x * 16 + lx
						var wz := ch.key.y * 16 + lz
						if b >= w0 and b < w3:
							if get_block(wx, y - 1, wz) == FARMLAND and _rng.randf() < 0.35 * growth_boost:
								set_block(wx, y, wz, b + 1)
						elif Registry.block(b).get("sapling", false):
							if _rng.randf() < 0.12:
								_grow_tree(Vector3i(wx, y, wz))
						elif b == GRASS:
							var above := get_block(wx, y + 1, wz)
							if Registry.opaque[above] != 0:
								set_block(wx, y, wz, DIRT)
							else:
								var q := Vector3i(wx + _rng.randi_range(-1, 1), y + _rng.randi_range(-1, 1), wz + _rng.randi_range(-1, 1))
								if get_block_v(q) == DIRT and Registry.opaque[get_block(q.x, q.y + 1, q.z)] == 0 and get_block(q.x, q.y + 1, q.z) == 0:
									set_block(q.x, q.y, q.z, GRASS)
						elif b == CACTUS and _rng.randf() < 0.05:
							if get_block(wx, y + 1, wz) == 0 and get_block(wx, y - 1, wz) == CACTUS and get_block(wx, y - 2, wz) != CACTUS:
								set_block(wx, y + 1, wz, CACTUS)


func _grow_tree(p: Vector3i) -> bool:
	if Registry.block(get_block_v(p)).get("tree", "oak") == "jungle":
		return _grow_jungle_tree(p)
	var h := 4 + _rng.randi_range(0, 2)
	for k in range(1, h + 2):
		var b := get_block(p.x, p.y + k, p.z)
		if b != 0 and Registry.replaceable[b] == 0:
			return false
	var LOG := Registry.id_of("oak_log")
	var LEAF := Registry.id_of("oak_leaves")
	var top := p.y + h
	for yy in range(top - 2, top + 2):
		var rr := 2 if yy < top else 1
		for dz in range(-rr, rr + 1):
			for dx in range(-rr, rr + 1):
				if absi(dx) == rr and absi(dz) == rr and _rng.randf() < 0.5:
					continue
				var b := get_block(p.x + dx, yy, p.z + dz)
				if b == 0 or Registry.replaceable[b] != 0:
					set_block(p.x + dx, yy, p.z + dz, LEAF)
	for k in h:
		set_block(p.x, p.y + k, p.z, LOG)
	return true


## Jungle tree from a sapling: tall trunk, wide canopy, vines hanging from it.
func _grow_jungle_tree(p: Vector3i) -> bool:
	var h := 6 + _rng.randi_range(0, 3)
	for k in range(1, h + 2):
		var b := get_block(p.x, p.y + k, p.z)
		if b != 0 and Registry.replaceable[b] == 0:
			return false
	var LOG := Registry.id_of("jungle_log")
	var LEAF := Registry.id_of("jungle_leaves")
	var top := p.y + h
	for yy in range(top - 2, top + 2):
		var rr := 3 if yy < top - 1 else (2 if yy < top + 1 else 1)
		for dz in range(-rr, rr + 1):
			for dx in range(-rr, rr + 1):
				if absi(dx) == rr and absi(dz) == rr:
					continue
				var b := get_block(p.x + dx, yy, p.z + dz)
				if b == 0 or Registry.replaceable[b] != 0:
					set_block(p.x + dx, yy, p.z + dz, LEAF)
	for k in h:
		set_block(p.x, p.y + k, p.z, LOG)
	# vines down the outside of the canopy
	var sides := [[Vector3i(0, 0, 1), "vine_n"], [Vector3i(-1, 0, 0), "vine_e"], [Vector3i(0, 0, -1), "vine_s"], [Vector3i(1, 0, 0), "vine_w"]]
	for i in 6:
		var s: Array = sides[_rng.randi_range(0, 3)]
		var d: Vector3i = s[0]
		var along := _rng.randi_range(-2, 2)
		var q := Vector3i(p.x + d.x * 4 + absi(d.z) * along, top - 2, p.z + d.z * 4 + absi(d.x) * along)
		if get_block(q.x - d.x, q.y, q.z - d.z) != LEAF:
			continue
		var vid := Registry.id_of(s[1])
		for k in _rng.randi_range(2, 5):
			if get_block(q.x, q.y - k, q.z) != 0:
				break
			set_block(q.x, q.y - k, q.z, vid)
	return true


func bone_meal(p: Vector3i) -> bool:
	var b := get_block_v(p)
	var w0 := Registry.id_of("wheat_0")
	var w3 := Registry.id_of("wheat_3")
	if b >= w0 and b < w3:
		set_block(p.x, p.y, p.z, mini(w3, b + _rng.randi_range(1, 2)))
		return true
	if Registry.block(b).get("sapling", false):
		return _grow_tree(p)
	if b == Registry.id_of("grass"):
		for n in 8:
			var q := p + Vector3i(_rng.randi_range(-2, 2), 1, _rng.randi_range(-2, 2))
			if get_block_v(q) == 0 and get_block(q.x, q.y - 1, q.z) == b:
				set_block(q.x, q.y, q.z, Registry.id_of("tall_grass") if _rng.randf() < 0.8 else Registry.id_of("flower_yellow"))
		return true
	return false


# ------------------------------------------------------------------ doors
func toggle_door(p: Vector3i) -> bool:
	var b := get_block_v(p)
	var d: Dictionary = Registry.block(b).get("door", {})
	if d.is_empty():
		return false
	var lower := p if d["half"] == "lower" else p - Vector3i(0, 1, 0)
	var axis: String = d["axis"]
	var opened: bool = not d["open"]
	var st := "open" if opened else "closed"
	set_block(lower.x, lower.y, lower.z, Registry.id_of("door_%s_%s_lower" % [axis, st]))
	set_block(lower.x, lower.y + 1, lower.z, Registry.id_of("door_%s_%s_upper" % [axis, st]))
	return true
