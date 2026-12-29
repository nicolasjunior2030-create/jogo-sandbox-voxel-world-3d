class_name Mesher
extends RefCounted
## Converts chunk sections (16^3) into vertex arrays. Runs on worker threads:
## only reads the immutable Registry tables and the snapshot it is given.
##
## Optimisations: hidden-face culling, per-vertex ambient occlusion (with
## anisotropy fix), empty-section skipping, padded neighbour buffers built
## with bulk row copies, three surfaces per section (opaque/cutout/translucent).

const PW := 18
const PA := PW * PW  # 324
const SURF_OPAQUE := 0
const SURF_CUTOUT := 1
const SURF_TRANS := 2

const FACE_SHADE := [0.8, 0.8, 1.0, 0.5, 0.65, 0.65]
const AO_CURVE := [0.42, 0.62, 0.8, 1.0]
const FACING_TO_FACE := [4, 0, 5, 1]

static var _init_done := false
## Settings "fancy_leaves" off: leaves are meshed as opaque cubes and faces
## between neighbouring leaves are culled (fewer triangles, no alpha test).
static var fast_leaves := false
static var _leaf := PackedByteArray()
static var OFF := PackedInt32Array()          # padded neighbour offsets per face
static var CORNERS: Array = []                # [face][4] Vector3 corners (0/1)
static var AO_OFF := PackedInt32Array()       # face*12 + k*3 + (s1, s2, c) offsets relative to the air cell
static var UVS := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)])


static func _static_init_tables() -> void:
	if _init_done:
		return
	OFF = PackedInt32Array([1, -1, PA, -PA, PW, -PW])
	CORNERS = [
		[Vector3(1, 1, 1), Vector3(1, 1, 0), Vector3(1, 0, 0), Vector3(1, 0, 1)],
		[Vector3(0, 1, 0), Vector3(0, 1, 1), Vector3(0, 0, 1), Vector3(0, 0, 0)],
		[Vector3(0, 1, 0), Vector3(1, 1, 0), Vector3(1, 1, 1), Vector3(0, 1, 1)],
		[Vector3(0, 0, 1), Vector3(1, 0, 1), Vector3(1, 0, 0), Vector3(0, 0, 0)],
		[Vector3(0, 1, 1), Vector3(1, 1, 1), Vector3(1, 0, 1), Vector3(0, 0, 1)],
		[Vector3(1, 1, 0), Vector3(0, 1, 0), Vector3(0, 0, 0), Vector3(1, 0, 0)],
	]
	var axis_step := [1, PA, PW]  # x, y, z padded strides
	var normal_axis := [0, 0, 1, 1, 2, 2]
	AO_OFF.resize(6 * 12)
	for f in 6:
		var na: int = normal_axis[f]
		var tangents := []
		for a in 3:
			if a != na:
				tangents.append(a)
		for k in 4:
			var c: Vector3 = CORNERS[f][k]
			var s1: int = (1 if c[tangents[0]] > 0.5 else -1) * int(axis_step[tangents[0]])
			var s2: int = (1 if c[tangents[1]] > 0.5 else -1) * int(axis_step[tangents[1]])
			AO_OFF[f * 12 + k * 3 + 0] = s1
			AO_OFF[f * 12 + k * 3 + 1] = s2
			AO_OFF[f * 12 + k * 3 + 2] = s1 + s2
	var lf := PackedByteArray()
	lf.resize(Registry.render_type.size())
	for i in lf.size():
		lf[i] = 1 if str(Registry.block(i).get("name", "")).ends_with("_leaves") else 0
	_leaf = lf
	_init_done = true


static func new_surface() -> Array:
	return [PackedVector3Array(), PackedColorArray(), PackedVector2Array(), PackedVector2Array(), PackedInt32Array()]


## snapshot: {"blocks": [9 PackedByteArray], "light": [9], "height": [9], "tint": PackedByteArray,
##            "meta": Dictionary, "mask": int, "counts": PackedInt32Array}
## returns {sy: [surface arrays or null] x3}
static func build(snap: Dictionary) -> Dictionary:
	_static_init_tables()
	var out := {}
	var hm := _padded_heightmap(snap["height"])
	var mask: int = snap["mask"]
	var counts: PackedInt32Array = snap["counts"]
	for sy in Voxel.SECTIONS:
		if (mask & (1 << sy)) == 0:
			continue
		if counts[sy] == 0:
			out[sy] = [null, null, null]
			continue
		out[sy] = build_section(snap, sy, hm)
	return out


static func _padded_heightmap(hs: Array) -> PackedInt32Array:
	var hm := PackedInt32Array()
	hm.resize(PA)
	for pz in PW:
		var z := pz - 1
		var ci := 0 if z < 0 else (2 if z > 15 else 1)
		var lz := (z + 16) & 15
		for px in PW:
			var x := px - 1
			var cj := 0 if x < 0 else (2 if x > 15 else 1)
			var lx := (x + 16) & 15
			var h: PackedByteArray = hs[ci * 3 + cj]
			hm[pz * PW + px] = h[(lz << 4) | lx]
	return hm


static func _padded(arrs: Array, y0: int, fill_below: int) -> PackedByteArray:
	var P := PackedByteArray()
	var below := PackedByteArray()
	below.resize(PA)
	below.fill(fill_below)
	var above := PackedByteArray()
	above.resize(PA)
	for py in PW:
		var y := y0 - 1 + py
		if y < 0:
			P.append_array(below)
			continue
		if y >= Voxel.HEIGHT:
			P.append_array(above)
			continue
		var ybase := y << 8
		for pz in PW:
			var z := pz - 1
			var ci := 0 if z < 0 else (2 if z > 15 else 1)
			var row := ybase | (((z + 16) & 15) << 4)
			var left: PackedByteArray = arrs[ci * 3]
			var mid: PackedByteArray = arrs[ci * 3 + 1]
			var right: PackedByteArray = arrs[ci * 3 + 2]
			P.append(left[row + 15])
			P.append_array(mid.slice(row, row + 16))
			P.append(right[row])
	return P


static func build_section(snap: Dictionary, sy: int, hm: PackedInt32Array) -> Array:
	var y0 := sy * Voxel.SECTION
	var P := _padded(snap["blocks"], y0, 36)
	var L := _padded(snap["light"], y0, 0)
	var tint: PackedByteArray = snap["tint"]
	var meta: Dictionary = snap["meta"]
	var surfs := [new_surface(), new_surface(), new_surface()]
	var RT := Registry.render_type
	var OPQ := Registry.opaque
	var CULL := Registry.cull_same
	var TINT := Registry.tint_mode
	var FT := Registry.face_tex
	var FRONT := Registry.front_tex
	var EM := Registry.emission
	var LIQ := Registry.liquid
	var off := OFF
	var LEAF := _leaf
	var fast := fast_leaves
	for ly in 16:
		var y := y0 + ly
		for lz in 16:
			var pbase := (ly + 1) * PA + (lz + 1) * PW + 1
			for lx in 16:
				var pi := pbase + lx
				var b := P[pi]
				if b == 0:
					continue
				var rt := RT[b]
				if rt == Registry.RT_CUBE or rt == Registry.RT_CUTOUT or rt == Registry.RT_TRANSLUCENT:
					var leafy := fast and LEAF[b] != 0
					var surf: Array = surfs[SURF_OPAQUE if (rt == Registry.RT_CUBE or leafy) else (SURF_CUTOUT if rt == Registry.RT_CUTOUT else SURF_TRANS)]
					var front_face := -1
					if FRONT[b] >= 0:
						front_face = FACING_TO_FACE[int(meta.get((y << 8) | (lz << 4) | lx, 0)) & 3]
					var tval := tint[(lz << 4) | lx] / 255.0
					for f in 6:
						var npi := pi + off[f]
						var n := P[npi]
						if OPQ[n] != 0:
							continue
						if n == b and CULL[b] != 0:
							continue
						if leafy and LEAF[n] != 0:
							continue
						var layer := FT[b * 6 + f]
						if f == front_face:
							layer = FRONT[b]
						var flags := 0
						var tm := TINT[b]
						if tm == 2 or (tm == 1 and f == 2):
							flags = 1
						var blk := L[npi]
						if EM[b] > blk:
							blk = EM[b]
						_emit_cube_face(surf, P, OPQ, hm, npi, lx, ly, lz, y, f, layer, flags, blk, tval)
				elif rt == Registry.RT_LIQUID:
					_emit_liquid(surfs, P, L, LIQ, OPQ, hm, pi, b, lx, ly, lz, y)
				elif rt == Registry.RT_CROSS:
					var light := _sky_level(hm, pi, y)
					var col := Color(light / 15.0, L[pi] / 15.0, 0.9, tint[(lz << 4) | lx] / 255.0)
					var flags := 1 if TINT[b] == 2 else 0
					_emit_cross(surfs[SURF_CUTOUT], lx, ly, lz, FT[b * 6], flags, col)
				elif rt == Registry.RT_BOX or rt == Registry.RT_TORCH or rt == Registry.RT_FENCE:
					var boxes: Array = Registry.block_boxes[b]
					if rt == Registry.RT_FENCE:
						boxes = _fence_boxes(P, pi, b)
					var front_face := -1
					if FRONT[b] >= 0:
						front_face = FACING_TO_FACE[int(meta.get((y << 8) | (lz << 4) | lx, 0)) & 3]
						if Registry.block(b).has("door"):
							front_face = 99  # all side faces use the door texture
					var blk := maxi(L[pi], EM[b])
					var sky := _sky_level(hm, pi, y)
					_emit_boxes(surfs[SURF_CUTOUT], P, L, OPQ, FT, FRONT, boxes, b, pi, lx, ly, lz, front_face, sky, blk, TINT[b], tint[(lz << 4) | lx] / 255.0)
	var res := []
	for s in surfs:
		res.append(_finish(s))
	return res


static func _finish(s: Array) -> Variant:
	var verts: PackedVector3Array = s[0]
	if verts.is_empty():
		return null
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = s[1]
	arr[Mesh.ARRAY_TEX_UV] = s[2]
	arr[Mesh.ARRAY_TEX_UV2] = s[3]
	arr[Mesh.ARRAY_INDEX] = s[4]
	return arr


static func _sky_level(hm: PackedInt32Array, pi: int, y: int) -> float:
	## approximate sky light of padded cell pi at world height y (0..15)
	var col := pi % PA
	var h := hm[col]
	if y >= h:
		return 15.0
	var depth := float(h - y)
	# light leaking from adjacent open columns
	var d2: float
	if col + 1 < PA:
		d2 = float(hm[col + 1] - y) + 1.0
		if d2 < depth:
			depth = d2
	if col >= 1:
		d2 = float(hm[col - 1] - y) + 1.0
		if d2 < depth:
			depth = d2
	if col + PW < PA:
		d2 = float(hm[col + PW] - y) + 1.0
		if d2 < depth:
			depth = d2
	if col >= PW:
		d2 = float(hm[col - PW] - y) + 1.0
		if d2 < depth:
			depth = d2
	if depth <= 0.0:
		return 14.0
	return maxf(0.0, 15.0 - depth * 1.5)


static func _emit_cube_face(surf: Array, P: PackedByteArray, OPQ: PackedByteArray, hm: PackedInt32Array, npi: int,
		lx: int, ly: int, lz: int, y: int, f: int, layer: int, flags: int, blk: int, tval: float) -> void:
	var verts: PackedVector3Array = surf[0]
	var cols: PackedColorArray = surf[1]
	var uvs: PackedVector2Array = surf[2]
	var uv2: PackedVector2Array = surf[3]
	var idx: PackedInt32Array = surf[4]
	var sky := _sky_level(hm, npi, y + Registry.FACE_DIRS[f].y) / 15.0
	var bl := blk / 15.0
	var shade: float = FACE_SHADE[f]
	var base := verts.size()
	var corners: Array = CORNERS[f]
	var p := Vector3(lx, ly, lz)
	var ao := PackedInt32Array([0, 0, 0, 0])
	var ab := f * 12
	for k in 4:
		var s1 := OPQ[P[npi + AO_OFF[ab + k * 3]]]
		var s2 := OPQ[P[npi + AO_OFF[ab + k * 3 + 1]]]
		var a := 0
		if s1 != 0 and s2 != 0:
			a = 0
		else:
			a = 3 - s1 - s2 - OPQ[P[npi + AO_OFF[ab + k * 3 + 2]]]
		ao[k] = a
		verts.append(p + corners[k])
		cols.append(Color(sky, bl, shade * AO_CURVE[a], tval))
		uv2.append(Vector2(layer, flags))
	uvs.append_array(UVS)
	if ao[0] + ao[2] < ao[1] + ao[3]:
		idx.append_array([base + 1, base + 2, base + 3, base + 1, base + 3, base])
	else:
		idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])


static func _emit_quad(surf: Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3, uv: PackedVector2Array, layer: int, flags: int, col: Color) -> void:
	var verts: PackedVector3Array = surf[0]
	var cols: PackedColorArray = surf[1]
	var base := verts.size()
	verts.append(a)
	verts.append(b)
	verts.append(c)
	verts.append(d)
	cols.append(col)
	cols.append(col)
	cols.append(col)
	cols.append(col)
	var uvs: PackedVector2Array = surf[2]
	uvs.append_array(uv)
	var u2 := Vector2(layer, flags)
	var uv2: PackedVector2Array = surf[3]
	uv2.append(u2)
	uv2.append(u2)
	uv2.append(u2)
	uv2.append(u2)
	var idx: PackedInt32Array = surf[4]
	idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])


static func _emit_cross(surf: Array, lx: int, ly: int, lz: int, layer: int, flags: int, col: Color) -> void:
	var p := Vector3(lx, ly, lz)
	var m := 0.15
	var a := p + Vector3(m, 1, m)
	var b := p + Vector3(1 - m, 1, 1 - m)
	var c := p + Vector3(1 - m, 0, 1 - m)
	var d := p + Vector3(m, 0, m)
	_emit_quad(surf, a, b, c, d, UVS, layer, flags, col)
	_emit_quad(surf, b, a, d, c, UVS, layer, flags, col)
	a = p + Vector3(m, 1, 1 - m)
	b = p + Vector3(1 - m, 1, m)
	c = p + Vector3(1 - m, 0, m)
	d = p + Vector3(m, 0, 1 - m)
	_emit_quad(surf, a, b, c, d, UVS, layer, flags, col)
	_emit_quad(surf, b, a, d, c, UVS, layer, flags, col)


static func _fence_boxes(P: PackedByteArray, pi: int, b: int) -> Array:
	var boxes: Array = [AABB(Vector3(6, 0, 6) / 16.0, Vector3(4, 16, 4) / 16.0)]
	var OPQ := Registry.opaque
	var RT := Registry.render_type
	var dirs := [[1, Vector3(10, 0, 7), Vector3(6, 0, 2)], [-1, Vector3(0, 0, 7), Vector3(6, 0, 2)],
		[PW, Vector3(7, 0, 10), Vector3(2, 0, 6)], [-PW, Vector3(7, 0, 0), Vector3(2, 0, 6)]]
	for d in dirs:
		var n := P[pi + int(d[0])]
		if RT[n] == Registry.RT_FENCE or OPQ[n] != 0:
			var pos: Vector3 = d[1]
			var size: Vector3 = d[2]
			boxes.append(AABB(Vector3(pos.x, 6, pos.z) / 16.0, Vector3(size.x, 3, size.z) / 16.0))
			boxes.append(AABB(Vector3(pos.x, 12, pos.z) / 16.0, Vector3(size.x, 3, size.z) / 16.0))
	return boxes


static func _emit_boxes(surf: Array, P: PackedByteArray, L: PackedByteArray, OPQ: PackedByteArray, FT: PackedInt32Array,
		FRONT: PackedInt32Array, boxes: Array, b: int, pi: int, lx: int, ly: int, lz: int, front_face: int, sky: float,
		blk: int, tm: int, tval: float) -> void:
	var p := Vector3(lx, ly, lz)
	for bx: AABB in boxes:
		var p0 := bx.position
		var p1 := bx.end
		for f in 6:
			# faces flush with the block boundary are hidden by opaque neighbours
			var flush := false
			match f:
				0: flush = p1.x >= 0.999
				1: flush = p0.x <= 0.001
				2: flush = p1.y >= 0.999
				3: flush = p0.y <= 0.001
				4: flush = p1.z >= 0.999
				5: flush = p0.z <= 0.001
			var npi := pi + OFF[f]
			if flush and OPQ[P[npi]] != 0:
				continue
			var layer := FT[b * 6 + f]
			if front_face == 99 and f != 2 and f != 3:
				layer = FRONT[b]
			elif f == front_face:
				layer = FRONT[b]
			var bl := maxi(blk, L[npi]) / 15.0
			var flags := 1 if (tm == 2 or (tm == 1 and f == 2)) else 0
			var col := Color(sky / 15.0, bl, FACE_SHADE[f], tval)
			var cs: Array = Registry._box_face(p + p0, p + p1, f)
			_emit_quad(surf, cs[0], cs[1], cs[2], cs[3], Registry._box_face_uv(bx, f), layer, flags, col)


static func _emit_liquid(surfs: Array, P: PackedByteArray, L: PackedByteArray, LIQ: PackedByteArray, OPQ: PackedByteArray,
		hm: PackedInt32Array, pi: int, b: int, lx: int, ly: int, lz: int, y: int) -> void:
	var kind := LIQ[b]
	var is_lava := kind == 2
	var surf: Array = surfs[SURF_OPAQUE if is_lava else SURF_TRANS]
	var level := Registry.liquid_level[b]
	var maxl := 4.0 if is_lava else 8.0
	var above := P[pi + PA]
	var h := 1.0
	if LIQ[above] != kind:
		h = clampf(0.9 * level / maxl, 0.15, 0.9)
	var layer := Registry.face_tex[b * 6 + 2]
	var p := Vector3(lx, ly, lz)
	var sky := _sky_level(hm, pi, y) / 15.0
	var blk := 1.0 if is_lava else L[pi] / 15.0
	for f in 6:
		var n := P[pi + OFF[f]]
		if LIQ[n] == kind:
			continue
		if OPQ[n] != 0:
			continue
		if f == 3 and n != 0 and Registry.solid[n] != 0:
			continue
		var flags := 2
		if f == 2 and not is_lava:
			flags = 2 | 4
		var col := Color(maxf(sky, _sky_level(hm, pi + OFF[f], y) / 15.0) if f != 3 else sky, maxf(blk, L[pi + OFF[f]] / 15.0), FACE_SHADE[f], 0.5)
		var cs: Array = Registry._box_face(p, p + Vector3(1, h, 1), f)
		var uv := UVS
		if f != 2 and f != 3:
			uv = PackedVector2Array([Vector2(0, 1 - h), Vector2(1, 1 - h), Vector2(1, 1), Vector2(0, 1)])
		_emit_quad(surf, cs[0], cs[1], cs[2], cs[3], uv, layer, flags, col)
		if f == 2 and not is_lava:
			# underside so the surface is visible from below the water
			_emit_quad(surf, cs[1], cs[0], cs[3], cs[2], uv, layer, flags, Color(col.r, col.g, 0.6, 0.5))
