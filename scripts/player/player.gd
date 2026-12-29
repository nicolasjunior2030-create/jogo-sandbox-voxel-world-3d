class_name Player
extends Node3D
## First-person player: movement (walk, sprint, sneak, jump, swim, climb,
## fly), camera, block targeting, mining, placing, combat, survival stats
## (health, hunger, saturation, air, xp, status effects) and the animated
## first-person hand / held item.

signal stats_changed
signal died(cause: String)

const HALF_W := 0.3
const HEIGHT := 1.8
const SNEAK_HEIGHT := 1.5
const EYE := 1.62
const SNEAK_EYE := 1.32
const GRAVITY := 28.0
const JUMP_V := 8.6
const WALK := 4.3
const SPRINT := 5.7
const SNEAK_SPEED := 1.4
const FLY := 11.0
const SWIM := 2.4
const REACH := 5.0
const REACH_CREATIVE := 7.0

var session: Node
var world: World
var input := PlayerInput.new()
var inventory := Inventory.new(36)
var camera: Camera3D
var hand_root: Node3D
var _arm: MeshInstance3D
var _held: MeshInstance3D
var _held_id := "__none__"
var _hand_mat: ShaderMaterial
var _hand_block_mat: ShaderMaterial
var selection: MeshInstance3D
var preview: PlacePreview          # translucent block where the held item would go
var place_plan := {}               # what the held item would place on the target
var _sel_mat: ShaderMaterial

var velocity := Vector3.ZERO
var yaw := 0.0
var pitch := 0.0
var on_ground := false
var in_water := false
var head_in_water := false
var in_lava := false
var on_ladder := false
var flying := false
var sneaking := false
var sprinting := false
var fall_distance := 0.0
var walk_dist := 0.0
var _step_acc := 0.0
var _jump_timer := 0.0
var _last_jump_press := -10.0
var _jump_was := false
var player_name := "Jogador"
var mode := "survival"
var alive := true
var frozen := true               # until the world around is ready
var riding: Node = null
var last_attacker: Node = null
var last_attacked: Node = null
var net_swing := false

# survival
var health := 20.0
var max_health := 20.0
var hunger := 20.0
var saturation := 5.0
var exhaustion := 0.0
var air := 300.0
var xp_total := 0
var xp_level := 0
var xp_progress := 0.0
var absorption := 0.0
var effects: Dictionary = {}     # name -> {"t": seconds, "lvl": int}
var _regen_timer := 0.0
var _starve_timer := 0.0
var _drown_timer := 0.0
var _hazard_timer := 0.0
var _fire_time := 0.0
var invuln := 0.0
var spawn_point := Vector3.ZERO

# interaction
var target: Dictionary = {}
var target_entity: Node = null
var mining_pos := Vector3i(0, -999, 0)
var mining_progress := 0.0
var _mine_particle_t := 0.0
var _creative_break_cd := 0.0
var _use_cd := 0.0
var attack_cooldown := 0.0
var eat_time := 0.0
var bow_charge := 0.0
var swing := 1.0                  # 0..1 swing animation progress (1 = idle)
var _place_anim := 0.0
var _bob := 0.0
var damage_tilt := 0.0


func _ready() -> void:
	camera = Camera3D.new()
	camera.fov = float(Settings.get_v("fov", 75.0))
	camera.near = 0.05
	camera.far = 600.0
	camera.position = Vector3(0, EYE, 0)
	add_child(camera)
	_build_hand()
	_build_selection()
	preview = PlacePreview.new()
	preview.name = "PlacePreview"
	add_child(preview)
	inventory.changed.connect(_on_inventory_changed)
	Settings.changed.connect(func(): camera.fov = float(Settings.get_v("fov", 75.0)))


func _build_hand() -> void:
	hand_root = Node3D.new()
	camera.add_child(hand_root)
	_hand_mat = ShaderMaterial.new()
	_hand_mat.shader = preload("res://shaders/hand.gdshader")
	_hand_mat.render_priority = 10
	_hand_block_mat = ShaderMaterial.new()
	_hand_block_mat.shader = preload("res://shaders/hand_block.gdshader")
	_hand_block_mat.set_shader_parameter("atlas", Registry.atlas_array)
	_hand_block_mat.render_priority = 11
	_arm = MeshInstance3D.new()
	_arm.mesh = _box_mesh(Vector3(0.12, 0.12, 0.42), Color(0.86, 0.66, 0.52), Color(0.25, 0.45, 0.75), 0.16)
	_arm.material_override = _hand_mat
	_arm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hand_root.add_child(_arm)
	_held = MeshInstance3D.new()
	_held.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hand_root.add_child(_held)


static func _box_mesh(size: Vector3, col: Color, sleeve: Color, sleeve_len: float) -> ArrayMesh:
	## box with vertex colours (skin + sleeve on the back part) and normals
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var h := size / 2.0
	var faces := [
		[Vector3(1, 0, 0), [Vector3(h.x, h.y, h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z)], 0.8],
		[Vector3(-1, 0, 0), [Vector3(-h.x, h.y, -h.z), Vector3(-h.x, h.y, h.z), Vector3(-h.x, -h.y, h.z), Vector3(-h.x, -h.y, -h.z)], 0.8],
		[Vector3(0, 1, 0), [Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)], 1.0],
		[Vector3(0, -1, 0), [Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, -h.y, -h.z), Vector3(-h.x, -h.y, -h.z)], 0.55],
		[Vector3(0, 0, 1), [Vector3(-h.x, h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z)], 0.7],
		[Vector3(0, 0, -1), [Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z), Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z)], 0.7],
	]
	for f in faces:
		var vs: Array = f[1]
		var idx := [0, 1, 2, 0, 2, 3]
		for i in idx:
			var v: Vector3 = vs[i]
			var c := col
			if v.z > h.z - sleeve_len - 0.001 and (f[0] as Vector3).z >= 0.0:
				c = sleeve
			st.set_color(c * float(f[2]))
			st.set_normal(f[0])
			st.add_vertex(v)
	return st.commit()


func _build_selection() -> void:
	selection = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE * 1.004
	selection.mesh = bm
	_sel_mat = ShaderMaterial.new()
	_sel_mat.shader = preload("res://shaders/selection.gdshader")
	_sel_mat.set_shader_parameter("atlas", Registry.atlas_array)
	selection.material_override = _sel_mat
	selection.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	selection.visible = false
	selection.top_level = true
	add_child(selection)


# ------------------------------------------------------------------ input (desktop)
func _unhandled_input(event: InputEvent) -> void:
	if not alive or session == null or session.ui_blocking():
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var s := float(Settings.get_v("sensitivity", 0.25))
		input.look += event.relative * s
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			select_slot((inventory.selected + 8) % 9)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			select_slot((inventory.selected + 1) % 9)
	for i in 9:
		if event.is_action_pressed("hotbar_%d" % (i + 1)):
			select_slot(i)
	if event.is_action_pressed("hotbar_next"):
		select_slot((inventory.selected + 1) % 9)
	if event.is_action_pressed("hotbar_prev"):
		select_slot((inventory.selected + 8) % 9)
	if event.is_action_pressed("drop"):
		drop_held(Input.is_key_pressed(KEY_CTRL))
	if event.is_action_pressed("pick_block") and mode == "creative" and not target.is_empty():
		var nm := Registry.block_name(int(target["block"]))
		if Registry.has_item(nm):
			inventory.set_slot(inventory.selected, Inventory.make(nm, Registry.max_stack(nm)))


func _poll_desktop_input() -> void:
	if session.ui_blocking() or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		if not Settings.use_touch_controls():
			input.move = Vector2.ZERO
			input.attack = false
			input.use = false
			input.jump = false
		return
	var mv := Vector2(Input.get_axis("move_left", "move_right"), Input.get_axis("move_back", "move_forward"))
	input.move = mv.limit_length(1.0)
	var j := Input.is_action_pressed("jump")
	if j and not _jump_was:
		var now := Time.get_ticks_msec() / 1000.0
		if mode == "creative" and now - _last_jump_press < 0.3:
			input.fly_toggle_request = true
		_last_jump_press = now
	_jump_was = j
	input.jump = j
	input.sneak = Input.is_action_pressed("sneak")
	if Input.is_action_just_pressed("sprint"):
		input.sprint = true
	var a := Input.is_action_pressed("attack")
	if a and not input.attack:
		input.attack_pressed = true
	input.attack = a
	var u := Input.is_action_pressed("use")
	if u and not input.use:
		input.use_pressed = true
	input.use = u
	var gl := Vector2(Input.get_axis("look_left", "look_right"), Input.get_axis("look_up", "look_down"))
	if gl.length() > 0.1:
		input.look += gl * 180.0 * get_process_delta_time()


func select_slot(i: int) -> void:
	inventory.selected = clampi(i, 0, 8)
	inventory.changed.emit()
	eat_time = 0.0
	bow_charge = 0.0


func _on_inventory_changed() -> void:
	_refresh_held()
	stats_changed.emit()


func _refresh_held() -> void:
	var id := inventory.held_id()
	if id == _held_id:
		return
	_held_id = id
	if id == "":
		_held.mesh = null
		_arm.visible = true
		return
	var b := Registry.item_block(id)
	if b > 0 and not Registry.is_flat_item(id):
		_held.mesh = Registry.block_cube_mesh(b)
		_held.material_override = _hand_block_mat
		_held.scale = Vector3.ONE * 0.28
	else:
		_held.mesh = Registry.held_item_mesh(id)
		_held.material_override = _hand_mat
		_held.scale = Vector3.ONE * 0.5


# ------------------------------------------------------------------ main loop
func _process(delta: float) -> void:
	if session == null:
		return
	var dt := minf(delta, 0.05)
	if not Settings.use_touch_controls() or Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_poll_desktop_input()
	if alive and not session.ui_blocking():
		var inv_y := -1.0 if Settings.get_v("invert_y", false) else 1.0
		yaw -= deg_to_rad(input.look.x)
		pitch = clampf(pitch - deg_to_rad(input.look.y) * inv_y, deg_to_rad(-89.5), deg_to_rad(89.5))
	rotation = Vector3(0, yaw, 0)
	camera.rotation = Vector3(pitch, 0, damage_tilt)
	damage_tilt = lerpf(damage_tilt, 0.0, dt * 8.0)
	if alive and not frozen:
		if riding:
			_ride_step(dt)
		else:
			_movement(dt)
		_survival(dt)
		_interaction(dt)
	elif preview.visible:
		preview.hide_preview()
	_animate_hand(dt)
	input.consume_edges()


func _bbox_height() -> float:
	return SNEAK_HEIGHT if sneaking and not flying else HEIGHT


func _movement(dt: float) -> void:
	sneaking = input.sneak and not flying
	if input.fly_toggle_request and mode == "creative":
		flying = not flying
		velocity.y = 0.0
	if mode != "creative":
		flying = false
	# environment probes
	var feet := position + Vector3(0, 0.1, 0)
	var lq := world.liquid_at(feet)
	in_water = lq == 1
	in_lava = lq == 2
	var head_lq := world.liquid_at(camera.global_position)
	head_in_water = head_lq == 1
	session.sky.underwater = head_lq
	var bfeet := world.block_at_pos(position + Vector3(0, 0.3, 0))
	var bhead := world.block_at_pos(position + Vector3(0, 1.2, 0))
	on_ladder = Registry.block(bfeet).get("climbable", false) or Registry.block(bhead).get("climbable", false)
	var slow := float(Registry.block(bfeet).get("slow", 1.0))
	var below := world.block_at_pos(position - Vector3(0, 0.2, 0))
	slow = minf(slow, float(Registry.block(below).get("slow", 1.0)))
	var slippery: bool = Registry.block(below).get("slippery", false)
	# sprint state
	if input.move.y <= 0.1 or sneaking or (hunger <= 6.0 and mode == "survival"):
		input.sprint = false
	sprinting = input.sprint and input.move.y > 0.1
	# wish direction
	var fwd := -global_transform.basis.z
	var right := global_transform.basis.x
	fwd.y = 0
	right.y = 0
	var wish := (fwd.normalized() * input.move.y + right.normalized() * input.move.x)
	if wish.length() > 1.0:
		wish = wish.normalized()
	var speed := WALK
	if flying:
		speed = FLY * (1.6 if sprinting else 1.0)
	elif in_water or in_lava:
		speed = SWIM * (1.3 if sprinting else 1.0)
	elif sneaking:
		speed = SNEAK_SPEED
	elif sprinting:
		speed = SPRINT
	if effects.has("speed"):
		speed *= 1.0 + 0.2 * int(effects["speed"]["lvl"])
	if effects.has("slowness"):
		speed *= maxf(0.2, 1.0 - 0.2 * int(effects["slowness"]["lvl"]))
	speed *= slow
	var target_h := wish * speed
	var accel := 14.0 if on_ground else 3.5
	if slippery and on_ground:
		accel = 2.0
	if flying:
		accel = 7.0
	elif in_water:
		accel = 6.0
	var hv := Vector2(velocity.x, velocity.z).lerp(Vector2(target_h.x, target_h.z), 1.0 - exp(-accel * dt))
	velocity.x = hv.x
	velocity.z = hv.y
	# vertical
	_jump_timer -= dt
	if flying:
		var vy := 0.0
		if input.jump or input.fly_up:
			vy += FLY * 0.75
		if input.sneak or input.fly_down:
			vy -= FLY * 0.75
		velocity.y = lerpf(velocity.y, vy, 1.0 - exp(-8.0 * dt))
		fall_distance = 0.0
	elif in_water or in_lava:
		velocity.y -= GRAVITY * 0.18 * dt
		velocity.y = maxf(velocity.y, -3.0)
		if input.jump:
			velocity.y = lerpf(velocity.y, 3.6, 1.0 - exp(-8.0 * dt))
		fall_distance = 0.0
	elif on_ladder:
		if input.jump or (input.move.y > 0.1 and _touching_wall()):
			velocity.y = 3.0
		elif sneaking:
			velocity.y = 0.0
		else:
			velocity.y = maxf(velocity.y - GRAVITY * dt, -2.5)
		fall_distance = 0.0
	else:
		velocity.y -= GRAVITY * dt
		velocity.y = maxf(velocity.y, -70.0)
		if input.jump and on_ground and _jump_timer <= 0.0:
			velocity.y = JUMP_V * (1.0 if slow > 0.5 else 0.6)
			_jump_timer = 0.25
			add_exhaustion(0.2 if sprinting else 0.05)
			if sprinting:
				velocity.x += fwd.normalized().x * 2.0
				velocity.z += fwd.normalized().z * 2.0
		# auto-jump for touch controls
		elif Settings.use_touch_controls() and bool(Settings.get_v("auto_jump", true)) and on_ground and _jump_timer <= 0.0 and input.move.length() > 0.5 and _auto_jump_needed(wish):
			velocity.y = JUMP_V
			_jump_timer = 0.3
	var h := _bbox_height()
	var was_ground := on_ground
	var r := VoxelPhysics.move(world, position, velocity, HALF_W, h, dt, 0.6 if not flying else 0.0, sneaking and on_ground, on_ground)
	var old := position
	position = r["pos"]
	velocity = r["vel"]
	on_ground = r["on_ground"]
	if flying and on_ground and mode == "creative":
		flying = false
	var moved := position - old
	if position.y < old.y and not on_ground:
		fall_distance += old.y - position.y
	if on_ground:
		if not was_ground:
			_landed(fall_distance)
		fall_distance = 0.0
	var hd := Vector2(moved.x, moved.z).length()
	walk_dist += hd
	if sprinting:
		add_exhaustion(hd * 0.1)
	if on_ground and hd > 0.0:
		_step_acc += hd
		if _step_acc > (1.8 if not sneaking else 2.6):
			_step_acc = 0.0
			var gb := world.block_at_pos(position - Vector3(0, 0.1, 0))
			Audio.play_step(Registry.block(gb).get("sound", "stone"), position)
	elif in_water and hd > 0.0:
		_step_acc += hd
		if _step_acc > 2.5:
			_step_acc = 0.0
			Audio.play("swim", position, -8.0)
	# camera eye height (smooth sneak)
	var eye := SNEAK_EYE if sneaking else EYE
	camera.position.y = lerpf(camera.position.y, eye, 1.0 - exp(-14.0 * dt))
	if bool(Settings.get_v("view_bobbing", true)) and on_ground and not flying:
		_bob = lerpf(_bob, clampf(hd / maxf(dt, 0.001) / SPRINT, 0.0, 1.0), dt * 8.0)
	else:
		_bob = lerpf(_bob, 0.0, dt * 8.0)
	var bob_off := Vector3(sin(walk_dist * 2.2) * 0.035, -absf(cos(walk_dist * 2.2)) * 0.05, 0) * _bob
	camera.position.x = bob_off.x
	camera.position.y += bob_off.y * 0.5
	if position.y < -24.0:
		damage(1000.0, "void")


func _touching_wall() -> bool:
	var a := AABB(position - Vector3(HALF_W + 0.05, 0, HALF_W + 0.05), Vector3(HALF_W * 2 + 0.1, 1.0, HALF_W * 2 + 0.1))
	return world.collision_boxes(a).size() > 0


func _auto_jump_needed(wish: Vector3) -> bool:
	if wish.length() < 0.1:
		return false
	var ahead := position + wish.normalized() * 0.55
	var b1 := world.get_block(floori(ahead.x), floori(position.y + 0.1), floori(ahead.z))
	var b2 := world.get_block(floori(ahead.x), floori(position.y + 1.1), floori(ahead.z))
	var b3 := world.get_block(floori(ahead.x), floori(position.y + 2.1), floori(ahead.z))
	var full1 := Registry.solid[b1] != 0 and Registry.render_type[b1] != Registry.RT_FENCE and _box_top(b1) > 0.6
	return full1 and Registry.solid[b2] == 0 and Registry.solid[b3] == 0


static func _box_top(b: int) -> float:
	var t := 0.0
	for bx: AABB in Registry.collision_boxes[b]:
		t = maxf(t, bx.end.y)
	return t


func _landed(dist: float) -> void:
	if in_water or mode == "creative" or flying:
		return
	var dmg := floorf(dist - 3.0)
	if dmg > 0:
		damage(dmg, "fall")
		Audio.play("hurt_fall" if dmg > 4 else "hit", position)
	elif dist > 1.0:
		var gb := world.block_at_pos(position - Vector3(0, 0.1, 0))
		Audio.play_step(Registry.block(gb).get("sound", "stone"), position)


func _ride_step(dt: float) -> void:
	if not is_instance_valid(riding) or riding.dead:
		dismount()
		return
	riding.rider_input(input, yaw, dt)
	position = riding.position + Vector3(0, riding.height * 0.75, 0)
	if input.sneak:
		dismount()


func dismount() -> void:
	if riding and is_instance_valid(riding):
		riding.rider = null
		position = riding.position + Vector3(1.0, 0.2, 0)
	riding = null


# ------------------------------------------------------------------ survival
func add_exhaustion(v: float) -> void:
	if mode != "survival" and mode != "adventure":
		return
	if session.difficulty == "peaceful":
		return
	exhaustion += v
	if exhaustion >= 4.0:
		exhaustion -= 4.0
		if saturation > 0.0:
			saturation = maxf(0.0, saturation - 1.0)
		else:
			hunger = maxf(0.0, hunger - 1.0)
		stats_changed.emit()


func _survival(dt: float) -> void:
	if invuln > 0.0:
		invuln -= dt
	var survival := mode == "survival" or mode == "adventure"
	# effects
	for e in effects.keys():
		effects[e]["t"] = float(effects[e]["t"]) - dt
		if float(effects[e]["t"]) <= 0.0:
			effects.erase(e)
			if e == "absorption":
				absorption = 0.0
			stats_changed.emit()
	if effects.has("regeneration"):
		_regen_tick(dt, 1.25 / float(effects["regeneration"]["lvl"]))
	if effects.has("poison") and fmod(float(effects["poison"]["t"]), 1.25) < dt and health > 1.0:
		health = maxf(1.0, health - 1.0)
		stats_changed.emit()
	if effects.has("hunger"):
		add_exhaustion(dt * 0.5)
	if not survival:
		health = max_health
		hunger = 20.0
		air = 300.0
		return
	# natural regeneration
	if session.difficulty == "peaceful":
		_regen_tick(dt, 1.0)
		hunger = 20.0
	elif hunger >= 18.0 and health < max_health:
		_regen_timer += dt
		if _regen_timer >= 4.0:
			_regen_timer = 0.0
			heal(1.0)
			add_exhaustion(6.0)
	elif hunger <= 0.0:
		_starve_timer += dt
		if _starve_timer >= 4.0:
			_starve_timer = 0.0
			var floor_hp := 10.0 if session.difficulty == "easy" else (1.0 if session.difficulty == "normal" else 0.0)
			if health > floor_hp:
				damage(1.0, "starve")
	# air
	if head_in_water:
		air -= dt * 20.0
		if air <= 0.0:
			air = 0.0
			_drown_timer += dt
			if _drown_timer >= 1.0:
				_drown_timer = 0.0
				damage(2.0, "drown")
	else:
		air = minf(300.0, air + dt * 120.0)
	# hazards: lava, fire, cactus, magma
	_hazard_timer -= dt
	if in_lava:
		_fire_time = 8.0
		if _hazard_timer <= 0.0:
			_hazard_timer = 0.5
			damage(4.0, "lava")
	elif _hazard_timer <= 0.0:
		var touching := _touching_damage_block()
		if touching > 0:
			_hazard_timer = 0.5
			damage(float(touching), "cactus")
	if _fire_time > 0.0:
		_fire_time -= dt
		if in_water or (session and session.weather and session.weather.is_raining_on(position + Vector3(0, 1.6, 0))):
			_fire_time = 0.0
		elif fmod(_fire_time, 1.0) < dt:
			damage(1.0, "fire")


func _regen_tick(dt: float, period: float) -> void:
	_regen_timer += dt
	if _regen_timer >= period:
		_regen_timer = 0.0
		heal(1.0)


func _touching_damage_block() -> int:
	var a := AABB(position - Vector3(HALF_W + 0.02, 0.05, HALF_W + 0.02), Vector3(HALF_W * 2 + 0.04, 0.3 + _bbox_height() * 0.5, HALF_W * 2 + 0.04))
	var dmg := 0
	for y in range(floori(a.position.y), floori(a.end.y) + 1):
		for z in range(floori(a.position.z), floori(a.end.z) + 1):
			for x in range(floori(a.position.x), floori(a.end.x) + 1):
				var b := world.get_block(x, y, z)
				if b != 0 and Registry.liquid[b] == 0:
					dmg = maxi(dmg, int(Registry.block(b).get("damage", 0)))
	return dmg


func heal(v: float) -> void:
	if health >= max_health:
		return
	health = minf(max_health, health + v)
	stats_changed.emit()


func hurt(amount: float, source: Node, knock: Vector3, cause: String = "") -> bool:
	return damage(amount, cause, source, knock)


func center() -> Vector3:
	return position + Vector3(0, 0.9, 0)


func aabb() -> AABB:
	return AABB(position - Vector3(HALF_W, 0, HALF_W), Vector3(HALF_W * 2, _bbox_height(), HALF_W * 2))


func ignite(seconds: float) -> void:
	if mode == "creative" or in_water:
		return
	_fire_time = maxf(_fire_time, seconds)


func damage(amount: float, cause: String = "", source: Node = null, knock := Vector3.ZERO) -> bool:
	if source != null and source != self:
		last_attacker = source
	if not alive or mode == "creative" or mode == "spectator" or invuln > 0.0:
		if cause == "void" and alive and position.y < -60.0:
			position = spawn_point
		return false
	if cause != "void" and cause != "starve" and cause != "drown" and cause != "fall":
		var armor := inventory.armor_points()
		amount *= 1.0 - minf(20.0, armor) * 0.04
		if armor > 0:
			inventory.damage_armor(1)
	if absorption > 0.0:
		var a := minf(absorption, amount)
		absorption -= a
		amount -= a
	health -= amount
	invuln = 0.5
	damage_tilt = 0.12 if randf() < 0.5 else -0.12
	velocity += knock
	add_exhaustion(0.1)
	stats_changed.emit()
	Audio.play("hurt", position)
	if session and session.hud:
		session.hud.flash_damage()
	if health <= 0.0:
		health = 0.0
		_die(cause, source)
	return true


func _die(cause: String, _source: Node) -> void:
	alive = false
	flying = false
	dismount()
	died.emit(cause)


func respawn(at: Vector3) -> void:
	position = at
	velocity = Vector3.ZERO
	health = max_health
	hunger = 20.0
	saturation = 5.0
	air = 300.0
	effects.clear()
	absorption = 0.0
	_fire_time = 0.0
	fall_distance = 0.0
	alive = true
	invuln = 2.0
	stats_changed.emit()


func add_effect(name: String, seconds: float, level: int = 1) -> void:
	effects[name] = {"t": seconds, "lvl": level}
	if name == "absorption":
		absorption = 4.0 * level
	stats_changed.emit()


func eat(item_id: String) -> void:
	var it := Registry.item(item_id)
	hunger = minf(20.0, hunger + float(it.get("food", 0)))
	saturation = minf(hunger, saturation + float(it.get("saturation", 0)))
	for fx in it.get("effects", []):
		if randf() <= float(fx.get("chance", 1.0)):
			add_effect(fx["effect"], float(fx["time"]), int(fx.get("level", 1)))
	stats_changed.emit()


func add_xp(v: int) -> void:
	xp_total += v
	var lvl := 0
	var rest := xp_total
	while rest >= _xp_for_level(lvl):
		rest -= _xp_for_level(lvl)
		lvl += 1
	if lvl > xp_level:
		Audio.play("levelup", position)
	xp_level = lvl
	xp_progress = float(rest) / float(_xp_for_level(lvl))
	stats_changed.emit()


static func _xp_for_level(l: int) -> int:
	if l < 16:
		return 2 * l + 7
	if l < 31:
		return 5 * l - 38
	return 9 * l - 158


# ------------------------------------------------------------------ interaction
func eye_position() -> Vector3:
	return camera.global_position


func look_dir() -> Vector3:
	return -camera.global_transform.basis.z


func reach() -> float:
	return REACH_CREATIVE if mode == "creative" else REACH


func _interaction(dt: float) -> void:
	if session.ui_blocking():
		selection.visible = false
		preview.hide_preview()
		place_plan = {}
		return
	attack_cooldown = maxf(0.0, attack_cooldown - dt)
	_use_cd = maxf(0.0, _use_cd - dt)
	_creative_break_cd = maxf(0.0, _creative_break_cd - dt)
	var origin := eye_position()
	var dir := look_dir()
	target = world.raycast(origin, dir, reach())
	var ent = session.entities.raycast_entity(origin, dir, minf(reach(), 4.0), self)
	target_entity = null
	if ent != null:
		var ed: float = origin.distance_to(ent.center())
		if target.is_empty() or ed < float(target["dist"]) + 0.5:
			target_entity = ent
	# selection box
	if not target.is_empty() and target_entity == null:
		var b: int = target["block"]
		var boxes: Array = Registry.block_boxes[b]
		var bx: AABB = boxes[0] if boxes.size() == 1 else AABB(Vector3.ZERO, Vector3.ONE)
		if Registry.render_type[b] == Registry.RT_CROSS:
			bx = AABB(Vector3(0.15, 0, 0.15), Vector3(0.7, 0.8, 0.7))
		var p: Vector3i = target["pos"]
		selection.visible = true
		selection.global_position = Vector3(p) + bx.get_center()
		selection.scale = bx.size
	else:
		selection.visible = false
	# what the held item would place: preview, and the reason when not allowed
	place_plan = {}
	if target_entity == null and not target.is_empty() and mode != "spectator":
		var held := inventory.held_id()
		var tinfo := Registry.block(int(target["block"]))
		if not (tinfo.has("interact") and (not sneaking or held == "")):
			place_plan = session.plan_place(self, target, held)
	if not place_plan.is_empty() and bool(Settings.get_v("placement_preview", true)):
		preview.show_plan(place_plan)
	elif preview.visible:
		preview.hide_preview()
	# attack / mining
	if input.attack_pressed:
		swing = 0.0
		net_swing = true
		if target_entity != null:
			session.player_attack(target_entity)
			attack_cooldown = 0.45
	if input.attack and target_entity == null and not target.is_empty():
		_mine(dt)
	else:
		_reset_mining()
	# use
	var held_it := Registry.item(inventory.held_id())
	var is_food: bool = held_it.has("food") and (hunger < 20.0 or inventory.held_id() == "golden_apple" or mode != "survival" or held_it.get("effects", []).size() > 0)
	if input.use and is_food and (mode == "survival" or mode == "adventure"):
		var tgt_interactive := not target.is_empty() and Registry.block(int(target["block"])).has("interact") and not sneaking
		if not tgt_interactive:
			eat_time += dt
			if fmod(eat_time, 0.25) < dt:
				Audio.play("eat", position, -4.0)
			if eat_time >= 1.6:
				eat_time = 0.0
				session.player_eat(inventory.held_id())
			return
	else:
		eat_time = 0.0
	if held_it.get("use", "") == "bow":
		if input.use:
			bow_charge = minf(1.0, bow_charge + dt)
			return
		elif bow_charge > 0.1:
			session.player_shoot_bow(bow_charge)
			bow_charge = 0.0
			return
		bow_charge = 0.0
	if input.use_pressed or (input.use and _use_cd <= 0.0):
		# holding the button keeps placing: faster in creative mode
		_use_cd = 0.15 if mode == "creative" else 0.25
		if input.use_pressed:
			_use_cd = 0.3
		if target_entity != null and input.use_pressed:
			session.player_interact_entity(target_entity)
			swing = 0.0
		elif not place_plan.is_empty() and not place_plan["ok"]:
			if input.use_pressed:     # say why once, not at every repeat
				session.hud.toast(place_plan["why"])
				Audio.play("error", null, -10.0)
		elif session.player_use(target, inventory.held_id()):
			swing = 0.0
			_place_anim = 1.0


func _mine(dt: float) -> void:
	var p: Vector3i = target["pos"]
	var b: int = target["block"]
	if mode == "creative":
		if _creative_break_cd <= 0.0 and input.attack_pressed or (_creative_break_cd <= 0.0 and input.attack):
			if inventory.held_id().ends_with("_sword"):
				return
			session.player_break_block(p)
			_creative_break_cd = 0.22
			swing = 0.0
		return
	if not session.can_break(p, b):
		_reset_mining()
		return
	if p != mining_pos:
		mining_pos = p
		mining_progress = 0.0
	var t := Registry.mining_time(b, inventory.held_id())
	if in_water and not head_in_water:
		pass
	elif head_in_water:
		t *= 5.0
	if not on_ground and not flying and not in_water and not on_ladder:
		t *= 5.0
	if t == INF:
		return
	mining_progress += dt / t
	if swing >= 1.0:
		swing = 0.0
	_mine_particle_t -= dt
	if _mine_particle_t <= 0.0:
		_mine_particle_t = 0.2
		session.spawn_block_particles(p, b, 4)
		Audio.play_step(Registry.block(b).get("sound", "stone"), Vector3(p) + Vector3(0.5, 0.5, 0.5), -8.0)
	var stage := clampi(int(mining_progress * 5.0), 0, 4)
	_sel_mat.set_shader_parameter("crack_layer", float(Registry.tex_layer("crack_%d" % stage)))
	if mining_progress >= 1.0:
		session.player_break_block(p)
		add_exhaustion(0.005)
		_reset_mining()


func _reset_mining() -> void:
	mining_progress = 0.0
	mining_pos = Vector3i(0, -999, 0)
	_sel_mat.set_shader_parameter("crack_layer", -1.0)


func drop_held(all := false) -> void:
	var s = inventory.held()
	if s == null:
		return
	var n := int(s["n"]) if all else 1
	var drop: Dictionary = s.duplicate()
	drop["n"] = n
	inventory.consume_held(n)
	session.player_drop_stack(drop)


# ------------------------------------------------------------------ hand animation
func _animate_hand(dt: float) -> void:
	if swing < 1.0:
		swing = minf(1.0, swing + dt * 3.2)
	_place_anim = maxf(0.0, _place_anim - dt * 5.0)
	var held := inventory.held_id()
	var is_block := held != "" and Registry.item_block(held) > 0 and not Registry.is_flat_item(held)
	var s := sin(swing * PI)
	var s2 := sin(sqrt(swing) * PI)
	var bob := Vector3(sin(walk_dist * 2.2) * 0.012, -absf(cos(walk_dist * 2.2)) * 0.015, 0) * _bob
	var base := Vector3(0.42, -0.42, -0.62)
	var rot := Vector3(deg_to_rad(-s2 * 50.0), deg_to_rad(-s * 18.0), deg_to_rad(s * 12.0))
	var off := Vector3(-s * 0.18, s2 * 0.12, -s * 0.2)
	if eat_time > 0.0:
		off += Vector3(-0.22, 0.12 + sin(eat_time * 20.0) * 0.03, 0.15)
		rot += Vector3(0.4, 0.6, 0)
	if bow_charge > 0.0:
		off += Vector3(-0.25, 0.1, 0.1)
		rot += Vector3(0, 0.3, 0.2)
	off.y -= _place_anim * 0.08
	hand_root.position = base + off + bob
	hand_root.rotation = rot
	_arm.position = Vector3(0.05, -0.08, 0.15)
	_arm.rotation = Vector3(deg_to_rad(-15), deg_to_rad(10), 0)
	_arm.visible = held == "" or is_block
	if is_block:
		_held.position = Vector3(-0.02, 0.08, -0.12)
		_held.rotation = Vector3(0, deg_to_rad(45), 0)
	else:
		_held.position = Vector3(0.0, 0.1, -0.1)
		_held.rotation = Vector3(deg_to_rad(-10), deg_to_rad(-95), deg_to_rad(20))
	# light the hand like the world around the player
	var l := world.light_factor_at(position + Vector3(0, 1.4, 0), session.sky.daylight) if world else 1.0
	_hand_mat.set_shader_parameter("light_level", l)
	_hand_block_mat.set_shader_parameter("light_level", l)


# ------------------------------------------------------------------ persistence
func serialize() -> Dictionary:
	return {
		"pos": [position.x, position.y, position.z], "yaw": yaw, "pitch": pitch,
		"health": health, "hunger": hunger, "saturation": saturation, "air": air,
		"xp": xp_total, "inv": inventory.serialize(), "effects": effects.duplicate(true),
		"spawn": [spawn_point.x, spawn_point.y, spawn_point.z], "flying": flying, "alive": alive,
	}


func deserialize(d: Dictionary) -> void:
	var p: Array = d.get("pos", [0, 80, 0])
	position = Vector3(p[0], p[1], p[2])
	yaw = float(d.get("yaw", 0.0))
	pitch = float(d.get("pitch", 0.0))
	health = float(d.get("health", 20.0))
	hunger = float(d.get("hunger", 20.0))
	saturation = float(d.get("saturation", 5.0))
	air = float(d.get("air", 300.0))
	xp_total = 0
	add_xp(int(d.get("xp", 0)))
	inventory.deserialize(d.get("inv", {}))
	effects = d.get("effects", {})
	var sp: Array = d.get("spawn", p)
	spawn_point = Vector3(sp[0], sp[1], sp[2])
	flying = bool(d.get("flying", false))
	if health <= 0.0:
		health = max_health
	stats_changed.emit()
