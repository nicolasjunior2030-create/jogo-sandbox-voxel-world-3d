class_name Projectile
extends Entity
## Arrows, fireballs, eggs and void orbs. Swept collision against blocks
## (voxel raycast) and entities (AABB ray test).

var kind := "arrow"
var damage := 4.0
var owner_entity: Node = null
var stuck := false
var _mesh: MeshInstance3D
var light_emit := false


func setup(k: String, vel: Vector3, dmg: float, owner_node: Node) -> void:
	kind = k
	type_name = "projectile"
	velocity = vel
	damage = dmg
	owner_entity = owner_node
	max_health = 0
	half_width = 0.1
	height = 0.2
	match k:
		"arrow":
			gravity = 18.0
		"egg":
			gravity = 20.0
		_:
			gravity = 0.0
			light_emit = true


func _ready() -> void:
	super()
	_mesh = MeshInstance3D.new()
	var bm := BoxMesh.new()
	var col := Color(0.6, 0.45, 0.25)
	match kind:
		"arrow":
			bm.size = Vector3(0.06, 0.06, 0.6)
		"egg":
			bm.size = Vector3.ONE * 0.15
			col = Color(0.95, 0.9, 0.8)
		"fireball":
			bm.size = Vector3.ONE * 0.4
			col = Color(1.0, 0.5, 0.1)
		"void_orb":
			bm.size = Vector3.ONE * 0.45
			col = Color(0.6, 0.2, 1.0)
		_:
			bm.size = Vector3.ONE * 0.3
	_mesh.mesh = bm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	_mesh.material_override = m
	add_child(_mesh)


func set_light(_l: float) -> void:
	pass


func tick(dt: float) -> void:
	age += dt
	if puppet:
		position = position.lerp(net_target_pos, clampf(dt * 15.0, 0.0, 1.0))
		return
	if age > (60.0 if kind == "arrow" else 8.0):
		dead = true
		return
	if stuck:
		return
	velocity.y -= gravity * dt
	var step := velocity * dt
	var dist := step.length()
	if dist > 0.0001 and world:
		var hit := world.raycast(position, step / dist, dist + 0.05)
		# entities
		if manager:
			var e = manager.raycast_entity(position, step / dist, dist + 0.3, owner_entity)
			if e != null and (hit.is_empty() or position.distance_to(e.center()) < float(hit["dist"]) + 0.3):
				_hit_entity(e)
				return
		if not hit.is_empty():
			position = hit["point"] - step.normalized() * 0.05
			_hit_block(hit)
			return
	position += step
	if velocity.length() > 0.1:
		look_at(position + velocity, Vector3.UP if absf(velocity.normalized().y) < 0.99 else Vector3.RIGHT)


func _hit_entity(e: Node) -> void:
	var knock := velocity.normalized() * 4.0
	knock.y = 3.0
	if kind == "egg":
		e.hurt(0.0, owner_entity, knock * 0.3, "projectile")
	else:
		e.hurt(damage, owner_entity, knock, "projectile")
		if kind == "fireball" and e.has_method("ignite"):
			e.ignite(4.0)
	if manager:
		manager.on_projectile_hit(self, e.position)
	dead = true


func _hit_block(hit: Dictionary) -> void:
	if manager:
		manager.on_projectile_hit(self, hit["point"])
	if kind == "arrow":
		stuck = true
		velocity = Vector3.ZERO
	else:
		dead = true
