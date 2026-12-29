class_name XPOrb
extends Entity
## Experience orb that flies towards the nearest player.

var value := 1
var _mesh: MeshInstance3D


func _ready() -> void:
	super()
	type_name = "xp"
	half_width = 0.1
	height = 0.2
	max_health = 0
	gravity = 10.0
	_mesh = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE * 0.18
	_mesh.mesh = bm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = Color(0.6, 1.0, 0.3)
	_mesh.material_override = m
	_mesh.position.y = 0.1
	add_child(_mesh)


func tick(dt: float) -> void:
	super(dt)
	if puppet:
		return
	if _mesh:
		_mesh.rotation.y += dt * 3.0
		var c := 0.75 + 0.25 * sin(age * 6.0)
		(_mesh.material_override as StandardMaterial3D).albedo_color = Color(0.5 * c, 1.0 * c, 0.25)
	if age > 300.0:
		dead = true
	if manager:
		var p: Node3D = manager.nearest_player(position, 7.0)
		if p:
			var to: Vector3 = (p.position + Vector3(0, 0.8, 0)) - position
			var d := to.length()
			velocity = velocity.lerp(to.normalized() * clampf(10.0 - d, 3.0, 10.0), dt * 5.0)


func set_light(_l: float) -> void:
	pass
