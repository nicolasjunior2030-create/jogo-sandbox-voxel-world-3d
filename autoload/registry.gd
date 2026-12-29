extends Node
## Central data registry: blocks, items, recipes, smelting, trades, textures and
## shared materials. All lookup tables used by worker threads (meshing,
## generation) are plain packed arrays that are never modified after _ready().

const BLOCKS_JSON := "res://resources/blocks/blocks.json"
const ITEMS_JSON := "res://resources/items/items.json"
const RECIPES_JSON := "res://resources/recipes/recipes.json"
const ATLAS_PNG := "res://assets/textures/blocks_atlas.png"
const ATLAS_JSON := "res://assets/textures/blocks_atlas.json"
const ITEMS_PNG := "res://assets/textures/items_atlas.png"
const ITEMS_ATLAS_JSON := "res://assets/textures/items_atlas.json"
const ICONS_PNG := "res://assets/textures/icons_atlas.png"
const ICONS_JSON := "res://assets/textures/icons_atlas.json"

# render types
enum { RT_NONE, RT_CUBE, RT_CUTOUT, RT_TRANSLUCENT, RT_LIQUID, RT_CROSS, RT_BOX, RT_TORCH, RT_FENCE }
const RENDER_NAMES := {"none": RT_NONE, "cube": RT_CUBE, "cutout": RT_CUTOUT, "translucent": RT_TRANSLUCENT,
	"liquid": RT_LIQUID, "cross": RT_CROSS, "box": RT_BOX, "torch": RT_TORCH, "fence": RT_FENCE}
# faces: 0 +X, 1 -X, 2 +Y, 3 -Y, 4 +Z, 5 -Z
const FACE_DIRS := [Vector3i(1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(0, 0, -1)]

var blocks: Array = []            # id -> Dictionary (or null)
var block_ids: Dictionary = {}    # name -> id
var items: Dictionary = {}        # item name -> Dictionary
var item_order: Array = []        # display order for creative inventory
var crafting: Array = []
var smelting: Array = []
var tags: Dictionary = {}
var trades: Dictionary = {}

# --- packed lookup tables (index = block id) ---
var opaque := PackedByteArray()       # full opaque cube: hides neighbour faces, casts AO
var solid := PackedByteArray()        # has collision
var render_type := PackedByteArray()
var emission := PackedByteArray()     # block light emitted 0..15
var sky_block := PackedByteArray()    # stops sky light (heightmap)
var liquid := PackedByteArray()       # 0 none, 1 water, 2 lava
var liquid_level := PackedByteArray()
var replaceable := PackedByteArray()
var cull_same := PackedByteArray()
var tint_mode := PackedByteArray()    # 0 none, 1 top only, 2 all faces
var face_tex := PackedInt32Array()    # id*6+face -> layer
var front_tex := PackedInt32Array()   # id -> layer of the front face (-1 = none)
var block_boxes: Array = []           # id -> Array of AABB (in block units 0..1)
var collision_boxes: Array = []       # id -> Array of AABB
var hardness := PackedFloat32Array()
var avg_color := PackedColorArray()   # particle colour per block

var tex_layers: Dictionary = {}       # texture name -> layer index
var atlas_array: Texture2DArray
var mat_opaque: ShaderMaterial
var mat_cutout: ShaderMaterial
var mat_translucent: ShaderMaterial
var mat_entity: ShaderMaterial
var icon_texture: Texture2D
var icon_map: Dictionary = {}
var items_image: Image
var items_map: Dictionary = {}
var _icon_cache: Dictionary = {}
var _held_mesh_cache: Dictionary = {}
var ready_ok := false

const AIR := 0


func _ready() -> void:
	_load_textures()
	_load_blocks()
	_load_items()
	_load_recipes()
	_build_materials()
	ready_ok = true
	Log.info("Registry: %d blocks, %d items, %d recipes, %d smelting" % [block_ids.size(), items.size(), crafting.size(), smelting.size()])


static func _read_json(path: String) -> Variant:
	var txt := FileAccess.get_file_as_string(path)
	if txt.is_empty():
		push_error("Registry: cannot read " + path)
		return {}
	var j = JSON.parse_string(txt)
	if j == null:
		push_error("Registry: invalid JSON " + path)
		return {}
	return j


# ------------------------------------------------------------------ textures
func _load_textures() -> void:
	var meta: Dictionary = _read_json(ATLAS_JSON)
	tex_layers = meta.get("tiles", {})
	var tile: int = int(meta.get("tile", 16))
	var cols: int = int(meta.get("columns", 16))
	var count: int = int(meta.get("count", 0))
	var tex: Texture2D = load(ATLAS_PNG)
	var img: Image = tex.get_image()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var layers: Array[Image] = []
	for i in count:
		var r := Rect2i((i % cols) * tile, (i / cols) * tile, tile, tile)
		var sub := img.get_region(r)
		sub.convert(Image.FORMAT_RGBA8)
		sub.generate_mipmaps()
		layers.append(sub)
	atlas_array = Texture2DArray.new()
	atlas_array.create_from_images(layers)
	# icons
	icon_texture = load(ICONS_PNG)
	icon_map = _read_json(ICONS_JSON).get("tiles", {})
	var it: Texture2D = load(ITEMS_PNG)
	items_image = it.get_image()
	if items_image.is_compressed():
		items_image.decompress()
	items_image.convert(Image.FORMAT_RGBA8)
	items_map = _read_json(ITEMS_ATLAS_JSON).get("tiles", {})
	# average colours for particles are computed from the tile images
	_tile_images = layers


var _tile_images: Array[Image] = []


func tex_layer(name: String) -> int:
	return int(tex_layers.get(name, 0))


func _avg_tile_color(layer: int) -> Color:
	if layer < 0 or layer >= _tile_images.size():
		return Color.GRAY
	var im: Image = _tile_images[layer]
	var acc := Color(0, 0, 0, 0)
	var n := 0
	for y in range(0, 16, 2):
		for x in range(0, 16, 2):
			var c := im.get_pixel(x, y)
			if c.a > 0.5:
				acc += c
				n += 1
	if n == 0:
		return Color.GRAY
	return Color(acc.r / n, acc.g / n, acc.b / n, 1.0)


# ------------------------------------------------------------------ blocks
func _load_blocks() -> void:
	var data: Dictionary = _read_json(BLOCKS_JSON)
	blocks.resize(256)
	opaque.resize(256)
	solid.resize(256)
	render_type.resize(256)
	emission.resize(256)
	sky_block.resize(256)
	liquid.resize(256)
	liquid_level.resize(256)
	replaceable.resize(256)
	cull_same.resize(256)
	tint_mode.resize(256)
	face_tex.resize(256 * 6)
	front_tex.resize(256)
	hardness.resize(256)
	avg_color.resize(256)
	block_boxes.resize(256)
	collision_boxes.resize(256)
	front_tex.fill(-1)
	for b in data.get("blocks", []):
		var id: int = int(b["id"])
		blocks[id] = b
		block_ids[b["name"]] = id
		var rt: int = RENDER_NAMES.get(b.get("render", "cube"), RT_CUBE)
		render_type[id] = rt
		var is_opaque: bool = b.get("opaque", rt == RT_CUBE)
		opaque[id] = 1 if is_opaque else 0
		var is_solid: bool = b.get("solid", rt != RT_NONE)
		solid[id] = 1 if is_solid else 0
		emission[id] = int(b.get("light", 0))
		sky_block[id] = 1 if b.get("sky_block", is_opaque) else 0
		var lq: String = b.get("liquid", "")
		liquid[id] = 1 if lq == "water" else (2 if lq == "lava" else 0)
		liquid_level[id] = int(b.get("level", 0))
		replaceable[id] = 1 if b.get("replaceable", false) or id == 0 else 0
		cull_same[id] = 1 if b.get("cull_same", rt == RT_TRANSLUCENT or rt == RT_LIQUID) else 0
		var tm: String = b.get("tint", "")
		tint_mode[id] = 1 if tm == "grass_top" else (2 if tm == "all" else 0)
		hardness[id] = float(b.get("hardness", 1.0))
		var tex: Dictionary = b.get("tex", {})
		var all_t: String = tex.get("all", tex.get("side", "stone"))
		var side := tex_layer(tex.get("side", all_t))
		var top := tex_layer(tex.get("top", all_t))
		var bottom := tex_layer(tex.get("bottom", all_t))
		face_tex[id * 6 + 0] = side
		face_tex[id * 6 + 1] = side
		face_tex[id * 6 + 2] = top
		face_tex[id * 6 + 3] = bottom
		face_tex[id * 6 + 4] = side
		face_tex[id * 6 + 5] = side
		if tex.has("front"):
			front_tex[id] = tex_layer(tex["front"])
		if tex.has("door"):
			front_tex[id] = tex_layer(tex["door"])
		avg_color[id] = _avg_tile_color(top if rt != RT_CROSS else side)
		var bx: Array = []
		if b.has("boxes"):
			for arr in b["boxes"]:
				bx.append(AABB(Vector3(arr[0], arr[1], arr[2]) / 16.0, Vector3(arr[3] - arr[0], arr[4] - arr[1], arr[5] - arr[2]) / 16.0))
		elif rt == RT_TORCH:
			bx.append(AABB(Vector3(7, 0, 7) / 16.0, Vector3(2, 10, 2) / 16.0))
		else:
			bx.append(AABB(Vector3.ZERO, Vector3.ONE))
		block_boxes[id] = bx
		var cb: Array = []
		if is_solid:
			if b.has("collision_height"):
				cb.append(AABB(Vector3(0.375, 0, 0.375), Vector3(0.25, float(b["collision_height"]) / 16.0, 0.25)))
			else:
				cb = bx.duplicate()
		collision_boxes[id] = cb
	# air
	block_ids["air"] = 0


func block(id: int) -> Dictionary:
	var b = blocks[id] if id >= 0 and id < 256 else null
	return b if b != null else {}


func id_of(name: String) -> int:
	return int(block_ids.get(name, -1))


func block_name(id: int) -> String:
	var b := block(id)
	return b.get("name", "unknown")


func is_liquid(id: int) -> bool:
	return liquid[id] != 0


# ------------------------------------------------------------------ items
func _load_items() -> void:
	# block items first (in id order)
	for id in 256:
		var b = blocks[id]
		if b == null or id == 0:
			continue
		if b.get("item", true) == false:
			continue
		var d := {"name": b["name"], "display": b["display"], "block": id, "stack": 64, "fuel": int(b.get("fuel", 0))}
		items[b["name"]] = d
		item_order.append(b["name"])
	var data: Dictionary = _read_json(ITEMS_JSON)
	for it in data.get("items", []):
		var d: Dictionary = it.duplicate()
		if not d.has("stack"):
			d["stack"] = 64
		if d.has("places"):
			var p: String = d["places"]
			if block_ids.has(p):
				d["block"] = block_ids[p]
			d["place_family"] = p
		if items.has(d["name"]):
			items[d["name"]].merge(d, true)
		else:
			items[d["name"]] = d
			item_order.append(d["name"])


func item(name: String) -> Dictionary:
	return items.get(name, {})


func has_item(name: String) -> bool:
	return items.has(name)


## The item's name in the current language.
func item_display(name: String) -> String:
	return Lang.t(item_source_name(name))


## The name as written in the game (Portuguese), for messages that other
## players translate for themselves.
func item_source_name(name: String) -> String:
	return item(name).get("display", name)


func max_stack(name: String) -> int:
	return int(item(name).get("stack", 64))


func item_block(name: String) -> int:
	return int(item(name).get("block", -1))


func item_icon(name: String) -> Texture2D:
	if _icon_cache.has(name):
		return _icon_cache[name]
	var idx: int = int(icon_map.get(name, -1))
	if idx < 0:
		# fall back to the block the item places
		var b := item_block(name)
		if b > 0 and icon_map.has(block_name(b)):
			idx = int(icon_map[block_name(b)])
	var at := AtlasTexture.new()
	at.atlas = icon_texture
	if idx >= 0:
		at.region = Rect2((idx % 16) * 32, (idx / 16) * 32, 32, 32)
	else:
		at.region = Rect2(0, 0, 32, 32)
	_icon_cache[name] = at
	return at


func tag_matches(tag_or_name: String, name: String) -> bool:
	if tag_or_name.begins_with("#"):
		var t: String = tag_or_name.substr(1)
		if tags.has(t) and name in tags[t]:
			return true
		var it := item(name)
		return t in it.get("tags", [])
	return tag_or_name == name


func fuel_value(name: String) -> float:
	return float(item(name).get("fuel", 0))


# ------------------------------------------------------------------ recipes
func _load_recipes() -> void:
	var data: Dictionary = _read_json(RECIPES_JSON)
	crafting = data.get("crafting", [])
	smelting = data.get("smelting", [])
	tags = data.get("tags", {})
	trades = data.get("trades", {})
	# validate: every recipe result and ingredient must exist
	for r in crafting:
		if not items.has(r["result"]):
			Log.warn("Recipe result missing item: " + str(r["result"]))
		for ing in r["ingredients"]:
			if not ing.begins_with("#") and not items.has(ing):
				Log.warn("Recipe ingredient missing: %s (in %s)" % [ing, r["result"]])


func smelt_result(name: String) -> Dictionary:
	for s in smelting:
		if tag_matches(s["input"], name):
			return s
	return {}


# ------------------------------------------------------------------ tools / mining
func mining_time(block_id: int, tool_name: String) -> float:
	## seconds to break block_id with the given held item ("" = hand)
	var h: float = hardness[block_id]
	if h < 0:
		return INF
	if h == 0:
		return 0.05
	var b := block(block_id)
	var it := item(tool_name)
	var speed := 1.0
	var can_harvest := can_harvest(block_id, tool_name)
	if it.has("tool") and b.get("tool", "") == it["tool"]:
		speed = float(it.get("speed", 1.0))
	elif it.get("tool", "") == "sword" and b.get("tool", "") == "sword":
		speed = 15.0
	var t := h * (1.5 if can_harvest else 5.0) / speed
	return max(t, 0.05)


func can_harvest(block_id: int, tool_name: String) -> bool:
	var b := block(block_id)
	if not b.has("tool_level"):
		return true
	var it := item(tool_name)
	return it.get("tool", "") == b.get("tool", "") and int(it.get("tool_level", -1)) >= int(b["tool_level"])


func block_drops(block_id: int, tool_name: String, rng: RandomNumberGenerator) -> Array:
	## returns Array of item stacks {"id": item_name, "n": count}
	var b := block(block_id)
	if b.is_empty():
		return []
	if not can_harvest(block_id, tool_name):
		return []
	var it := item(tool_name)
	# shears/silk: leaves drop themselves with shears
	if it.get("tool", "") == "shears" and b.get("tool", "") == "shears":
		if items.has(b["name"]):
			return [{"id": b["name"], "n": 1}]
		if b.has("shear_drop"):      # vines: the item, not the wall-facing block
			return [{"id": str(b["shear_drop"]), "n": 1}]
	var d = b.get("drops", null)
	if d == null:
		return [{"id": b["name"], "n": 1}] if items.has(b["name"]) else []
	if d is String:
		if d == "":
			return []
		return [{"id": d, "n": 1}]
	var out: Array = []
	for e in d:
		var chance: float = float(e.get("chance", 1.0))
		if rng.randf() > chance:
			continue
		var c = e.get("count", 1)
		var n := 1
		if c is Array:
			n = rng.randi_range(int(c[0]), int(c[1]))
		else:
			n = int(c)
		if n > 0:
			out.append({"id": e["item"], "n": n})
	return out


# ------------------------------------------------------------------ materials
func _build_materials() -> void:
	mat_opaque = ShaderMaterial.new()
	mat_opaque.shader = load("res://shaders/block_opaque.gdshader")
	mat_opaque.set_shader_parameter("atlas", atlas_array)
	mat_cutout = ShaderMaterial.new()
	mat_cutout.shader = load("res://shaders/block_cutout.gdshader")
	mat_cutout.set_shader_parameter("atlas", atlas_array)
	mat_translucent = ShaderMaterial.new()
	mat_translucent.shader = load("res://shaders/block_translucent.gdshader")
	mat_translucent.set_shader_parameter("atlas", atlas_array)
	mat_translucent.render_priority = 1
	mat_entity = ShaderMaterial.new()
	mat_entity.shader = load("res://shaders/entity.gdshader")


# ------------------------------------------------------------------ held item meshes
func item_sprite_image(name: String) -> Image:
	## 16x16 sprite of an item, or of the cross/torch texture of a block item
	if items_map.has(name):
		var idx: int = int(items_map[name])
		return items_image.get_region(Rect2i((idx % 16) * 16, (idx / 16) * 16, 16, 16))
	var b := item_block(name)
	if b > 0:
		var layer: int = face_tex[b * 6 + 0]
		if front_tex[b] >= 0 and (render_type[b] == RT_BOX and block(b).has("door")):
			layer = front_tex[b]
		if layer < _tile_images.size():
			var im: Image = _tile_images[layer].duplicate()
			im.clear_mipmaps()
			return im
	return null


func is_flat_item(name: String) -> bool:
	## true when the item is held/dropped as an extruded sprite (not a cube)
	var b := item_block(name)
	if b <= 0:
		return true
	var rt := render_type[b]
	return rt == RT_CROSS or rt == RT_TORCH or name in ["ladder", "oak_door"]


func held_item_mesh(name: String) -> Mesh:
	## extruded 3D mesh made from the item sprite pixels (vertex coloured)
	if _held_mesh_cache.has(name):
		return _held_mesh_cache[name]
	var img := item_sprite_image(name)
	var mesh: Mesh = null
	if img != null:
		mesh = _extrude_image(img)
	_held_mesh_cache[name] = mesh
	return mesh


func _extrude_image(img: Image) -> ArrayMesh:
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var px := 1.0 / 16.0
	var depth := px
	var w := img.get_width()
	var h := img.get_height()
	var solidp := func(x: int, y: int) -> bool:
		return x >= 0 and y >= 0 and x < w and y < h and img.get_pixel(x, y).a > 0.5
	for y in h:
		for x in w:
			var c := img.get_pixel(x, y)
			if c.a <= 0.5:
				continue
			c.a = 1.0
			var x0 := x * px - 0.5
			var x1 := x0 + px
			var y1 := 0.5 - y * px
			var y0 := y1 - px
			var z0 := -depth * 0.5
			var z1 := depth * 0.5
			# front (+z) and back (-z)
			_quad(verts, cols, idx, Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y0, z1), Vector3(x0, y0, z1), c)
			_quad(verts, cols, idx, Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3(x0, y0, z0), Vector3(x1, y0, z0), c * 0.8)
			if not solidp.call(x - 1, y):
				_quad(verts, cols, idx, Vector3(x0, y1, z0), Vector3(x0, y1, z1), Vector3(x0, y0, z1), Vector3(x0, y0, z0), c * 0.7)
			if not solidp.call(x + 1, y):
				_quad(verts, cols, idx, Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(x1, y0, z0), Vector3(x1, y0, z1), c * 0.7)
			if not solidp.call(x, y - 1):
				_quad(verts, cols, idx, Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1), c * 0.95)
			if not solidp.call(x, y + 1):
				_quad(verts, cols, idx, Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y0, z0), Vector3(x0, y0, z0), c * 0.6)
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	if verts.size() > 0:
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


static func _quad(verts: PackedVector3Array, cols: PackedColorArray, idx: PackedInt32Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	var base := verts.size()
	verts.append(a)
	verts.append(b)
	verts.append(c)
	verts.append(d)
	col.a = 1.0
	for i in 4:
		cols.append(col)
	idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])


func block_cube_mesh(block_id: int) -> ArrayMesh:
	## small textured cube (uses the block shader) for held blocks / drops
	var key := "cube_%d" % block_id
	if _held_mesh_cache.has(key):
		return _held_mesh_cache[key]
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var cols := PackedColorArray()
	var idx := PackedInt32Array()
	var boxes: Array = block_boxes[block_id]
	var shades := [0.8, 0.8, 1.0, 0.55, 0.65, 0.65]
	for bx: AABB in boxes:
		var p0 := bx.position - Vector3(0.5, 0.5, 0.5)
		var p1 := bx.end - Vector3(0.5, 0.5, 0.5)
		for f in 6:
			var layer := face_tex[block_id * 6 + f]
			if f == 4 and front_tex[block_id] >= 0:
				layer = front_tex[block_id]
			var flags := 0.0
			if tint_mode[block_id] == 2 or (tint_mode[block_id] == 1 and f == 2):
				flags = 1.0
			var corners := _box_face(p0, p1, f)
			var base := verts.size()
			for k in 4:
				verts.append(corners[k])
				cols.append(Color(1.0, 0.0, shades[f], 0.7))
				uv2.append(Vector2(layer, flags))
			uvs.append_array(_box_face_uv(bx, f))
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
	var rt := render_type[block_id]
	m.surface_set_material(0, mat_cutout if (rt == RT_CUTOUT or rt == RT_BOX) else (mat_translucent if rt == RT_TRANSLUCENT else mat_opaque))
	_held_mesh_cache[key] = m
	return m


static func _box_face(p0: Vector3, p1: Vector3, f: int) -> Array:
	# returns 4 corners in clockwise order seen from outside (top-left first)
	match f:
		0: return [Vector3(p1.x, p1.y, p1.z), Vector3(p1.x, p1.y, p0.z), Vector3(p1.x, p0.y, p0.z), Vector3(p1.x, p0.y, p1.z)]
		1: return [Vector3(p0.x, p1.y, p0.z), Vector3(p0.x, p1.y, p1.z), Vector3(p0.x, p0.y, p1.z), Vector3(p0.x, p0.y, p0.z)]
		2: return [Vector3(p0.x, p1.y, p0.z), Vector3(p1.x, p1.y, p0.z), Vector3(p1.x, p1.y, p1.z), Vector3(p0.x, p1.y, p1.z)]
		3: return [Vector3(p0.x, p0.y, p1.z), Vector3(p1.x, p0.y, p1.z), Vector3(p1.x, p0.y, p0.z), Vector3(p0.x, p0.y, p0.z)]
		4: return [Vector3(p0.x, p1.y, p1.z), Vector3(p1.x, p1.y, p1.z), Vector3(p1.x, p0.y, p1.z), Vector3(p0.x, p0.y, p1.z)]
		_: return [Vector3(p1.x, p1.y, p0.z), Vector3(p0.x, p1.y, p0.z), Vector3(p0.x, p0.y, p0.z), Vector3(p1.x, p0.y, p0.z)]


static func _box_face_uv(bx: AABB, f: int) -> PackedVector2Array:
	var a := bx.position
	var b := bx.end
	var u0: float
	var u1: float
	var v0: float
	var v1: float
	match f:
		0:
			u0 = 1.0 - b.z; u1 = 1.0 - a.z; v0 = 1.0 - b.y; v1 = 1.0 - a.y
		1:
			u0 = a.z; u1 = b.z; v0 = 1.0 - b.y; v1 = 1.0 - a.y
		2:
			u0 = a.x; u1 = b.x; v0 = a.z; v1 = b.z
		3:
			u0 = a.x; u1 = b.x; v0 = 1.0 - b.z; v1 = 1.0 - a.z
		4:
			u0 = a.x; u1 = b.x; v0 = 1.0 - b.y; v1 = 1.0 - a.y
		_:
			u0 = 1.0 - b.x; u1 = 1.0 - a.x; v0 = 1.0 - b.y; v1 = 1.0 - a.y
	return PackedVector2Array([Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1)])
