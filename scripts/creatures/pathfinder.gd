class_name Pathfinder
## Bounded A* over the voxel grid for walking mobs. Nodes are the block
## cells where the mob's feet stand. Moves: 8 horizontal neighbours, step up
## one block, drop down up to `max_drop` blocks. Diagonals require both
## orthogonal cells to be passable (no corner cutting).

static var _doors := false

const DIRS := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1)]


static func passable(world: World, x: int, y: int, z: int) -> bool:
	var b := world.get_block(x, y, z)
	if b == 0:
		return true
	if Registry.solid[b] != 0:
		return _doors and Registry.block(b).has("door")
	return Registry.liquid[b] != 2 and Registry.block(b).get("damage", 0) == 0


static func standable(world: World, x: int, y: int, z: int, height: int, avoid_water: bool) -> bool:
	if not passable(world, x, y, z):
		return false
	for k in range(1, height):
		if not passable(world, x, y + k, z):
			return false
	var below := world.get_block(x, y - 1, z)
	if Registry.liquid[below] == 2 or Registry.block(below).get("damage", 0) > 0:
		return false
	if Registry.liquid[world.get_block(x, y, z)] == 1:
		return not avoid_water
	if Registry.render_type[below] == Registry.RT_FENCE:
		return false
	return Registry.solid[below] != 0


## Returns an Array of Vector3 waypoints (block centers) or [] when no path.
static func find(world: World, from: Vector3, to: Vector3, height: int = 2, max_nodes: int = 400,
		max_drop: int = 3, avoid_water: bool = true, doors: bool = false) -> Array:
	_doors = doors
	var start := Vector3i(floori(from.x), floori(from.y + 0.05), floori(from.z))
	var goal := Vector3i(floori(to.x), floori(to.y + 0.05), floori(to.z))
	if start == goal:
		return []
	var open: Array = [start]
	var g := {start: 0.0}
	var f := {start: _h(start, goal)}
	var came: Dictionary = {}
	var closed: Dictionary = {}
	var best := start
	var best_h := _h(start, goal)
	var iterations := 0
	while open.size() > 0 and iterations < max_nodes:
		iterations += 1
		# pick lowest f (open list is small; linear scan is fine)
		var bi := 0
		var bf: float = f[open[0]]
		for i in range(1, open.size()):
			var fv: float = f[open[i]]
			if fv < bf:
				bf = fv
				bi = i
		var cur: Vector3i = open[bi]
		open.remove_at(bi)
		if cur == goal or (absi(cur.x - goal.x) <= 1 and absi(cur.z - goal.z) <= 1 and absi(cur.y - goal.y) <= 1):
			return _rebuild(came, cur)
		closed[cur] = true
		var hc := _h(cur, goal)
		if hc < best_h:
			best_h = hc
			best = cur
		for d: Vector2i in DIRS:
			var diag := d.x != 0 and d.y != 0
			if diag:
				if not passable(world, cur.x + d.x, cur.y, cur.z) or not passable(world, cur.x, cur.y, cur.z + d.y):
					continue
				if not passable(world, cur.x + d.x, cur.y + 1, cur.z) or not passable(world, cur.x, cur.y + 1, cur.z + d.y):
					continue
			var nx := cur.x + d.x
			var nz := cur.z + d.y
			var nxt := Vector3i(-1, -1000, -1)
			if standable(world, nx, cur.y, nz, height, avoid_water):
				nxt = Vector3i(nx, cur.y, nz)
			elif not diag and passable(world, cur.x, cur.y + height, cur.z) and standable(world, nx, cur.y + 1, nz, height, avoid_water):
				nxt = Vector3i(nx, cur.y + 1, nz)
			else:
				for dy in range(1, max_drop + 1):
					if not passable(world, nx, cur.y - dy + height - 1, nz) and dy == 1:
						break
					if standable(world, nx, cur.y - dy, nz, height, avoid_water):
						nxt = Vector3i(nx, cur.y - dy, nz)
						break
					if not passable(world, nx, cur.y - dy, nz):
						break
			if nxt.y == -1000 or closed.has(nxt):
				continue
			var cost: float = g[cur] + (1.414 if diag else 1.0) + (0.5 if nxt.y != cur.y else 0.0)
			if not g.has(nxt) or cost < float(g[nxt]):
				g[nxt] = cost
				f[nxt] = cost + _h(nxt, goal)
				came[nxt] = cur
				if not open.has(nxt):
					open.append(nxt)
	# no full path: go to the closest explored node
	if best != start:
		return _rebuild(came, best)
	return []


static func _h(a: Vector3i, b: Vector3i) -> float:
	var dx := absf(a.x - b.x)
	var dz := absf(a.z - b.z)
	return maxf(dx, dz) + 0.414 * minf(dx, dz) + absf(a.y - b.y) * 0.5


static func _rebuild(came: Dictionary, cur: Vector3i) -> Array:
	var out: Array = []
	while came.has(cur):
		out.push_front(Vector3(cur.x + 0.5, cur.y, cur.z + 0.5))
		cur = came[cur]
	return out
