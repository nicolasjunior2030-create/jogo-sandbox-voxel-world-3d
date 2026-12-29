class_name Entity
extends Node3D
## Base of every dynamic world object (mobs, dropped items, xp orbs,
## projectiles). Uses VoxelPhysics for movement and vertex-light shading
## sampled from the voxel light at its position.

var uid := 0
var type_name := "entity"
var velocity := Vector3.ZERO
var on_ground := false
var hit_wall := false
var half_width := 0.3
var height := 1.0
var health := 10.0
var max_health := 10.0
var gravity := 28.0
var step_height := 0.0
var in_water := false
var in_lava := false
var dead := false
var age := 0.0
var world: World
var manager: Node
var hurt_timer := 0.0
var invuln := 0.0
var fire_time := 0.0
var fall_distance := 0.0
var materials: Array = []
var puppet := false             # multiplayer client copy (no simulation)
var net_target_pos := Vector3.ZERO
var net_target_yaw := 0.0
var yaw := 0.0
var persistent := false
var _light_timer := 0.0
var _env_timer := 0.0
var _shadow: MeshInstance3D
var _shadow_size := 0.0

## Settings "shadows": soft round shadow under entities (blocks use baked light).
static var shadows_enabled := true
static var _shadow_mesh: QuadMesh
static var _shadow_mat: ShaderMaterial


func _ready() -> void:
	net_target_pos = position


func make_material(detail := 0.18) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = preload("res://shaders/entity.gdshader")
	m.set_shader_parameter("detail", detail)
	materials.append(m)
	return m


func set_light(l: float) -> void:
	for m: ShaderMaterial in materials:
		m.set_shader_parameter("light_level", l)


func set_flash(a: float) -> void:
	for m: ShaderMaterial in materials:
		m.set_shader_parameter("flash", Color(1.0, 0.15, 0.1, a))


func aabb() -> AABB:
	return AABB(position - Vector3(half_width, 0, half_width), Vector3(half_width * 2, height, half_width * 2))


func center() -> Vector3:
	return position + Vector3(0, height * 0.5, 0)


func tick(dt: float) -> void:
	## called by EntityManager every frame
	age += dt
	if puppet:
		position = position.lerp(net_target_pos, clampf(dt * 12.0, 0.0, 1.0))
		rotation.y = lerp_angle(rotation.y, net_target_yaw, clampf(dt * 10.0, 0.0, 1.0))
		_update_visuals(dt)
		return
	if hurt_timer > 0.0:
		hurt_timer -= dt
		set_flash(clampf(hurt_timer * 2.0, 0.0, 0.6))
	if invuln > 0.0:
		invuln -= dt
	_env_timer -= dt
	if _env_timer <= 0.0:
		_env_timer = 0.1
		_sample_environment()
	physics_step(dt)
	_environment_damage(dt)
	_update_visuals(dt)


func _update_visuals(dt: float) -> void:
	_light_timer -= dt
	if _light_timer <= 0.0 and world:
		_light_timer = 0.25
		var sky = manager.session.sky if manager and manager.session else null
		var dl: float = sky.daylight if sky else 1.0
		set_light(world.light_factor_at(center(), dl))
	if _shadow_size > 0.0:
		_update_shadow()


## Adds a blob shadow of the given diameter (in blocks).
func enable_shadow(diameter: float) -> void:
	_shadow_size = diameter
	if _shadow_mesh == null:
		_shadow_mesh = QuadMesh.new()
		_shadow_mesh.size = Vector2.ONE
		_shadow_mesh.orientation = PlaneMesh.FACE_Y
		_shadow_mat = ShaderMaterial.new()
		_shadow_mat.shader = preload("res://shaders/blob_shadow.gdshader")
	_shadow = MeshInstance3D.new()
	_shadow.name = "Shadow"
	_shadow.mesh = _shadow_mesh
	_shadow.material_override = _shadow_mat
	_shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shadow.visible = false
	add_child(_shadow)


func _update_shadow() -> void:
	if not shadows_enabled or world == null or dead:
		_shadow.visible = false
		return
	# find the floor under the entity (up to 4 blocks down)
	var x := floori(position.x)
	var z := floori(position.z)
	var y := floori(position.y + 0.05)
	var top := -1000.0
	for i in 5:
		var b := world.get_block(x, y - i, z)
		if b != 0 and Registry.solid[b] != 0:
			var bx: Array = Registry.block_boxes[b]
			var h := 1.0
			if bx.size() > 0:
				h = (bx[0] as AABB).end.y
			top = float(y - i) + h
			if top > position.y + 0.05:
				top = -1000.0
				continue
			break
	if top < -999.0:
		_shadow.visible = false
		return
	var drop := position.y - top
	var k := clampf(1.0 - drop / 4.0, 0.0, 1.0)
	_shadow.visible = k > 0.05
	_shadow.position = Vector3(0, top - position.y + 0.03, 0)
	_shadow.scale = Vector3.ONE * _shadow_size * (0.5 + 0.5 * k)


func _sample_environment() -> void:
	if world == null:
		return
	var lq := world.liquid_at(position + Vector3(0, 0.2, 0))
	in_water = lq == 1
	in_lava = lq == 2
	if in_water:
		fire_time = 0.0


func physics_step(dt: float) -> void:
	if world == null:
		return
	if not world.is_loaded(floori(position.x), floori(position.z)):
		return
	var g := gravity
	if in_water or in_lava:
		g *= 0.25
		velocity.y = maxf(velocity.y, -3.0)
		velocity.x *= 1.0 - minf(1.0, dt * 3.0)
		velocity.z *= 1.0 - minf(1.0, dt * 3.0)
	velocity.y -= g * dt
	velocity.y = maxf(velocity.y, -60.0)
	var was_ground := on_ground
	var r := VoxelPhysics.move(world, position, velocity, half_width, height, dt, step_height, false, on_ground)
	var old_y := position.y
	position = r["pos"]
	velocity = r["vel"]
	on_ground = r["on_ground"]
	hit_wall = r["hit_h"]
	if position.y < old_y and not on_ground:
		fall_distance += old_y - position.y
	if in_water or in_lava:
		fall_distance = 0.0
	if on_ground and not was_ground:
		on_landed(fall_distance)
		fall_distance = 0.0
	elif on_ground:
		fall_distance = 0.0
	if on_ground:
		var f := 1.0 - minf(1.0, dt * 10.0)
		velocity.x *= f
		velocity.z *= f
	if position.y < -20.0:
		hurt(1000.0, null, Vector3.ZERO, "void")


func ignite(seconds: float) -> void:
	fire_time = maxf(fire_time, seconds)


func on_landed(dist: float) -> void:
	if dist > 3.5 and max_health > 0:
		hurt(floorf(dist - 3.0), null, Vector3.ZERO, "fall")


func _environment_damage(dt: float) -> void:
	if in_lava:
		fire_time = 8.0
		if invuln <= 0.0:
			hurt(4.0, null, Vector3.ZERO, "lava")
	if fire_time > 0.0:
		fire_time -= dt
		if fmod(fire_time, 1.0) < dt and invuln <= 0.0:
			hurt(1.0, null, Vector3.ZERO, "fire")


func hurt(amount: float, source: Node, knock: Vector3, cause: String = "") -> bool:
	if dead or invuln > 0.0 or max_health <= 0:
		return false
	health -= amount
	hurt_timer = 0.35
	invuln = 0.4
	velocity += knock
	on_hurt(amount, source, cause)
	if health <= 0.0:
		die(source, cause)
	return true


func on_hurt(_amount: float, _source: Node, _cause: String) -> void:
	pass


func die(_source: Node, _cause: String) -> void:
	dead = true


func serialize() -> Dictionary:
	return {"type": type_name, "pos": [position.x, position.y, position.z], "hp": health, "yaw": rotation.y}


func deserialize(d: Dictionary) -> void:
	var p: Array = d.get("pos", [0, 0, 0])
	position = Vector3(p[0], p[1], p[2])
	health = float(d.get("hp", max_health))
	rotation.y = float(d.get("yaw", 0.0))


func net_state() -> Array:
	return [uid, position.x, position.y, position.z, rotation.y, health]
