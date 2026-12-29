class_name RemotePlayer
extends Node3D
## Another player in a multiplayer session. On the server it is the proxy of
## a connected client (position, held item, inventory snapshot reported by
## the client); on clients it displays the other players. Both show an
## animated box model with a name tag.

var peer_id := 0
var player_name := ""
var alive := true
var mode := "survival"
var sneaking := false
var on_ground := true
var yaw := 0.0
var pitch := 0.0
var held_id := ""
var health := 20.0
var last_attacker: Node = null
var last_attacked: Node = null
var target_pos := Vector3.ZERO
var player_data: Dictionary = {}
var session: Node
var dead := false
var swing_t := 1.0

var _model: Node3D
var _parts: Dictionary = {}
var _mat: ShaderMaterial
var _label: Label3D
var _held: MeshInstance3D
var _held_shown := "__"
var _last_pos := Vector3.ZERO
var _phase := 0.0
var _amount := 0.0
var _light_t := 0.0


func setup(id: int, pname: String) -> void:
	peer_id = id
	player_name = pname
	name = "Remote_%d" % id


func _ready() -> void:
	_mat = ShaderMaterial.new()
	_mat.shader = preload("res://shaders/entity.gdshader")
	_mat.set_shader_parameter("detail", 0.15)
	var h := hash(player_name)
	var shirt := Color.from_hsv(float(h % 360) / 360.0, 0.55, 0.75)
	var hair := Color.from_hsv(0.08, 0.6, 0.15 + float((h >> 9) % 50) / 100.0)
	var r := MobFactory.build("player", {"shirt": shirt, "hair": hair}, _mat)
	_model = r["root"]
	_parts = r["parts"]
	add_child(_model)
	_label = Label3D.new()
	_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # a player name
	_label.text = player_name
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.position = Vector3(0, 2.25, 0)
	_label.pixel_size = 0.006
	_label.font_size = 48
	_label.outline_size = 10
	_label.no_depth_test = false
	_label.modulate = Color(1, 1, 1, 0.95)
	add_child(_label)
	_held = MeshInstance3D.new()
	_held.scale = Vector3.ONE * 0.45
	if _parts.has("arm_r"):
		_parts["arm_r"].add_child(_held)
		_held.position = Vector3(0, -0.62, -0.12)
	target_pos = position
	_last_pos = position


func apply_state(pos: Vector3, y: float, p: float, held: String, flags: int, hp: float) -> void:
	target_pos = pos
	yaw = y
	pitch = p
	held_id = held
	sneaking = (flags & 1) != 0
	alive = (flags & 2) != 0
	on_ground = (flags & 4) != 0
	if (flags & 8) != 0:
		swing_t = 0.0
	mode = ["survival", "creative", "adventure", "spectator"][clampi((flags >> 4) & 3, 0, 3)]
	health = hp


func _process(dt: float) -> void:
	position = position.lerp(target_pos, clampf(dt * 14.0, 0.0, 1.0))
	rotation.y = lerp_angle(rotation.y, yaw, clampf(dt * 12.0, 0.0, 1.0))
	visible = alive and mode != "spectator"
	var moved := position - _last_pos
	_last_pos = position
	var hs := Vector2(moved.x, moved.z).length() / maxf(dt, 0.0001)
	_amount = lerpf(_amount, clampf(hs / 4.3, 0.0, 1.0), minf(1.0, dt * 8.0))
	_phase += hs * dt * 4.0
	swing_t = minf(1.0, swing_t + dt * 3.0)
	var sw := sin(_phase) * _amount
	var swing := sin(swing_t * PI) * 1.4 if swing_t < 1.0 else 0.0
	if _parts.has("leg_l"):
		_parts["leg_l"].rotation.x = 0.8 * sw
		_parts["leg_r"].rotation.x = -0.8 * sw
		_parts["arm_l"].rotation.x = -0.6 * sw
		_parts["arm_r"].rotation.x = 0.6 * sw + swing + (0.3 if held_id != "" else 0.0)
		_parts["head"].rotation.x = clampf(pitch, -1.3, 1.3)
	_model.rotation.x = 0.35 if sneaking else 0.0
	_model.position.y = -0.15 if sneaking else 0.0
	_label.position.y = 2.0 if sneaking else 2.25
	if held_id != _held_shown:
		_held_shown = held_id
		if held_id == "":
			_held.mesh = null
		else:
			var b := Registry.item_block(held_id)
			if b > 0 and not Registry.is_flat_item(held_id):
				_held.mesh = Registry.block_cube_mesh(b)
				_held.scale = Vector3.ONE * 0.25
				_held.material_override = null
			else:
				_held.mesh = Registry.held_item_mesh(held_id)
				_held.scale = Vector3.ONE * 0.45
				_held.material_override = _mat
	_light_t -= dt
	if _light_t <= 0.0 and session and session.world:
		_light_t = 0.25
		_mat.set_shader_parameter("light_level", session.world.light_factor_at(position + Vector3(0, 1, 0), session.sky.daylight))


func eye_position() -> Vector3:
	return position + Vector3(0, 1.32 if sneaking else 1.62, 0)


func look_dir() -> Vector3:
	return Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))


func center() -> Vector3:
	return position + Vector3(0, 0.9, 0)


func aabb() -> AABB:
	return AABB(position - Vector3(0.3, 0, 0.3), Vector3(0.6, 1.8, 0.6))


## Server-side damage: forwarded to the owning client, which applies armour
## and reports its health back.
func hurt(amount: float, source: Node, knock: Vector3, cause: String = "") -> bool:
	return damage(amount, cause, source, knock)


func damage(amount: float, cause: String = "", source: Node = null, knock := Vector3.ZERO) -> bool:
	if not alive or mode == "creative":
		return false
	last_attacker = source
	Net.send_damage(peer_id, amount, cause, knock)
	return true


func add_effect(effect: String, seconds: float, level: int = 1) -> void:
	Net.send_effect(peer_id, effect, seconds, level)


func ignite(seconds: float) -> void:
	Net.send_effect(peer_id, "fire", seconds, 1)
