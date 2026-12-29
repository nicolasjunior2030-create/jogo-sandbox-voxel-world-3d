class_name PlacePreview
extends Node3D
## Translucent copy of the block the held item would place, where it would go,
## turned the way it would face. Red when that spot is not allowed (something in
## the way, no support...). Fed each frame by Player from GameSession.plan_place,
## the same check the placement itself uses.

const OK_TINT := Color(1.0, 1.0, 1.0, 0.6)
const BAD_TINT := Color(1.0, 0.18, 0.12, 0.65)

var shown_block := -1        # block id on show, -1 when hidden
var shown_ok := true
var shown_pos := Vector3i.ZERO
var _parts: Array[MeshInstance3D] = []
var _mat: ShaderMaterial
var _meshes := {}            # block id -> Mesh


func _ready() -> void:
	top_level = true
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://shaders/place_preview.gdshader")
	_mat.set_shader_parameter("atlas", Registry.atlas_array)
	for i in 2:      # a door has two halves
		var mi := MeshInstance3D.new()
		mi.material_override = _mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.scale = Vector3.ONE * 0.996   # keeps its faces off the neighbours' faces
		add_child(mi)
		_parts.append(mi)
	hide_preview()


func show_plan(plan: Dictionary) -> void:
	if plan.is_empty():
		hide_preview()
		return
	var nid: int = plan["block"]
	var ok: bool = plan["ok"]
	_put(_parts[0], nid, plan["pos"], int(plan.get("facing", 0)))
	var upper = plan.get("upper")
	if upper is Array:
		_put(_parts[1], int(upper[1]), upper[0], 0)
	else:
		_parts[1].visible = false
	if ok != shown_ok or shown_block < 0:
		_mat.set_shader_parameter("tint", OK_TINT if ok else BAD_TINT)
		_mat.set_shader_parameter("tint_amount", 0.12 if ok else 0.6)
	shown_block = nid
	shown_ok = ok
	shown_pos = plan["pos"]
	visible = true


func hide_preview() -> void:
	visible = false
	shown_block = -1


func _put(mi: MeshInstance3D, nid: int, pos: Vector3i, facing: int) -> void:
	mi.mesh = _mesh_for(nid)
	mi.position = Vector3(pos) + Vector3(0.5, 0.5, 0.5)
	# a block with a front (furnace, chest...) shows it towards the player
	mi.rotation.y = facing * PI * 0.5 if Registry.front_tex[nid] >= 0 else 0.0
	mi.visible = true


func _mesh_for(nid: int) -> Mesh:
	if not _meshes.has(nid):
		_meshes[nid] = _cross_mesh(nid) if Registry.render_type[nid] == Registry.RT_CROSS else Registry.block_cube_mesh(nid)
	return _meshes[nid]


## Two crossed quads with the block's texture, like plants are drawn in the world.
func _cross_mesh(nid: int) -> ArrayMesh:
	var layer := float(Registry.face_tex[nid * 6])
	var flags := 1.0 if Registry.tint_mode[nid] != 0 else 0.0
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var d := 0.45
	for q in 2:
		var a := Vector3(-d, -0.5, -d) if q == 0 else Vector3(-d, -0.5, d)
		var b := Vector3(d, -0.5, d) if q == 0 else Vector3(d, -0.5, -d)
		for side in 2:      # both sides, since the material culls back faces
			var base := verts.size()
			var corners := [a + Vector3.UP, b + Vector3.UP, b, a] if side == 0 else [b + Vector3.UP, a + Vector3.UP, a, b]
			var cuv := [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]
			for k in 4:
				verts.append(corners[k])
				uvs.append(cuv[k])
				uv2.append(Vector2(layer, flags))
				cols.append(Color(1, 0, 1, 1))
			idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_TEX_UV2] = uv2
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m
