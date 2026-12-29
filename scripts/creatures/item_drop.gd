class_name ItemDrop
extends Entity
## Dropped item stack: bobs and spins, merges with nearby equal stacks and is
## collected automatically by players walking over it.

var stack: Dictionary = {}
var pickup_delay := 0.5
var lifetime := 300.0
var _mesh: MeshInstance3D
var _merge_timer := 0.0


func setup(s: Dictionary) -> void:
	stack = s.duplicate()
	type_name = "item"
	half_width = 0.125
	height = 0.25
	max_health = 0
	gravity = 20.0


func _ready() -> void:
	super()
	_mesh = MeshInstance3D.new()
	_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh)
	_refresh_mesh()
	enable_shadow(0.45)


func _refresh_mesh() -> void:
	var id: String = stack.get("id", "stone")
	var b := Registry.item_block(id)
	if b > 0 and not Registry.is_flat_item(id):
		_mesh.mesh = Registry.block_cube_mesh(b)
		_mesh.scale = Vector3.ONE * 0.25
		_mesh.material_override = null
	else:
		_mesh.mesh = Registry.held_item_mesh(id)
		_mesh.scale = Vector3.ONE * 0.4
		_mesh.material_override = make_material(0.0)
	_mesh.position.y = 0.2


func tick(dt: float) -> void:
	super(dt)
	if puppet:
		return
	lifetime -= dt
	if pickup_delay > 0.0:
		pickup_delay -= dt
	if lifetime <= 0.0:
		dead = true
	_merge_timer -= dt
	if _merge_timer <= 0.0 and manager:
		_merge_timer = 1.0
		manager.try_merge_drop(self)


func _update_visuals(dt: float) -> void:
	super(dt)
	if _mesh:
		_mesh.rotation.y += dt * 1.5
		_mesh.position.y = 0.2 + sin(age * 2.5) * 0.06


func physics_step(dt: float) -> void:
	if in_water:
		velocity.y = lerpf(velocity.y, 1.2, dt * 4.0)
	super(dt)


func set_light(l: float) -> void:
	super(l)


func serialize() -> Dictionary:
	var d := super()
	d["stack"] = stack
	d["life"] = lifetime
	return d


func deserialize(d: Dictionary) -> void:
	super(d)
	stack = d.get("stack", {"id": "stone", "n": 1})
	lifetime = float(d.get("life", 300.0))
