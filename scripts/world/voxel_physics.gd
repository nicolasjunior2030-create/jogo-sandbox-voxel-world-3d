class_name VoxelPhysics
## Axis-separated AABB collision against the voxel grid (no physics engine:
## cheaper on mobile and fully deterministic for multiplayer validation).

const EPS := 0.0001


## Moves an AABB (feet position `pos`, half width `hw`, height `h`) by vel*dt.
## Returns {pos, vel, on_ground, hit_h, hit_ceiling}
static func move(world: World, pos: Vector3, vel: Vector3, hw: float, h: float, dt: float,
		step_height: float = 0.0, sneak_guard: bool = false, on_ground_before: bool = false) -> Dictionary:
	var d := vel * dt
	var mn := Vector3(pos.x - hw, pos.y, pos.z - hw)
	var mx := Vector3(pos.x + hw, pos.y + h, pos.z + hw)
	var region := AABB(mn, mx - mn).merge(AABB(mn + d, mx - mn)).grow(step_height + 0.5)
	var boxes := world.collision_boxes(region)
	var want := d
	# sneak edge guard: cancel horizontal motion that would walk off a ledge
	if sneak_guard and on_ground_before:
		var step := 0.05
		while d.x != 0.0 and not _has_ground(boxes, mn + Vector3(d.x, 0, 0), mx + Vector3(d.x, 0, 0)):
			if absf(d.x) < step:
				d.x = 0.0
			else:
				d.x -= signf(d.x) * step
		while d.z != 0.0 and not _has_ground(boxes, mn + Vector3(0, 0, d.z), mx + Vector3(0, 0, d.z)):
			if absf(d.z) < step:
				d.z = 0.0
			else:
				d.z -= signf(d.z) * step
		want = d
	var res := _resolve(boxes, mn, mx, d)
	var moved: Vector3 = res[0]
	# step up (slabs, stairs, paths)
	if step_height > 0.0 and on_ground_before and (absf(moved.x - want.x) > EPS or absf(moved.z - want.z) > EPS):
		var up := _clip_axis(boxes, mn, mx, 1, step_height)
		var mn2 := mn + Vector3(0, up, 0)
		var mx2 := mx + Vector3(0, up, 0)
		var r2 := _resolve(boxes, mn2, mx2, Vector3(want.x, 0, want.z))
		var m2: Vector3 = r2[0]
		var mn3 := mn2 + m2
		var mx3 := mx2 + m2
		var down := _clip_axis(boxes, mn3, mx3, 1, -up - (want.y if want.y < 0 else 0.0))
		var total := Vector3(m2.x, up + down, m2.z)
		if Vector2(total.x, total.z).length_squared() > Vector2(moved.x, moved.z).length_squared() + EPS:
			moved = total
			res = [moved, false]
	var new_vel := vel
	var hit_h := false
	if absf(moved.x - want.x) > EPS:
		new_vel.x = 0.0
		hit_h = true
	if absf(moved.z - want.z) > EPS:
		new_vel.z = 0.0
		hit_h = true
	var on_ground := false
	var hit_ceiling := false
	if absf(moved.y - want.y) > EPS:
		if want.y < 0:
			on_ground = true
		else:
			hit_ceiling = true
		new_vel.y = 0.0
	elif want.y == 0.0 and on_ground_before:
		on_ground = _has_ground(boxes, mn + moved, mx + moved)
	return {"pos": pos + moved, "vel": new_vel, "on_ground": on_ground, "hit_h": hit_h, "hit_ceiling": hit_ceiling}


static func _resolve(boxes: Array, mn: Vector3, mx: Vector3, d: Vector3) -> Array:
	var dy := _clip_axis(boxes, mn, mx, 1, d.y)
	mn.y += dy
	mx.y += dy
	var dx := _clip_axis(boxes, mn, mx, 0, d.x)
	mn.x += dx
	mx.x += dx
	var dz := _clip_axis(boxes, mn, mx, 2, d.z)
	return [Vector3(dx, dy, dz), false]


static func _clip_axis(boxes: Array, mn: Vector3, mx: Vector3, axis: int, d: float) -> float:
	if d == 0.0:
		return 0.0
	var a1 := (axis + 1) % 3
	var a2 := (axis + 2) % 3
	for b: AABB in boxes:
		var bmn := b.position
		var bmx := b.end
		if mx[a1] <= bmn[a1] + EPS or mn[a1] >= bmx[a1] - EPS:
			continue
		if mx[a2] <= bmn[a2] + EPS or mn[a2] >= bmx[a2] - EPS:
			continue
		if d > 0.0 and mx[axis] <= bmn[axis] + EPS:
			d = minf(d, bmn[axis] - mx[axis])
		elif d < 0.0 and mn[axis] >= bmx[axis] - EPS:
			d = maxf(d, bmx[axis] - mn[axis])
	return d


static func _has_ground(boxes: Array, mn: Vector3, mx: Vector3) -> bool:
	var probe_mn := Vector3(mn.x, mn.y - 0.6, mn.z)
	for b: AABB in boxes:
		var bmn := b.position
		var bmx := b.end
		if mx.x <= bmn.x + EPS or probe_mn.x >= bmx.x - EPS:
			continue
		if mx.z <= bmn.z + EPS or probe_mn.z >= bmx.z - EPS:
			continue
		if bmx.y <= mn.y + EPS and bmx.y >= probe_mn.y:
			return true
	return false


static func intersects_solid(world: World, pos: Vector3, hw: float, h: float) -> bool:
	var a := AABB(Vector3(pos.x - hw, pos.y, pos.z - hw), Vector3(hw * 2, h, hw * 2))
	for b: AABB in world.collision_boxes(a):
		if b.intersects(a.grow(-0.001)):
			return true
	return false
