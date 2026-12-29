class_name Mob
extends Entity
## Living creature with a procedural box model and a behaviour-driven AI:
## passive animals (wander, panic, tempt, breed, grow), neutral creatures
## (retaliate, tame, follow, sit), hostiles (detect, chase with A*, melee,
## ranged, leap, climb, swoop, teleport) and rideable mounts.

var def: Dictionary = {}
var display := ""
var ai := "passive"
var hostile := false
var speed := 2.0
var attack_damage := 2.0
var flies := false
var fire_immune := false
var burns := false
var climbs := false
var glow := 0.0
var variant: Dictionary = {}
var model: Node3D
var parts: Dictionary = {}
var mat: ShaderMaterial
var detect_range := 16.0

# AI
var target: Node3D = null
var frozen_ai := false            # debug/screenshot: keep the mob still (no AI, no physics)
var provoked_by: Node3D = null
var anger_time := 0.0
var panic_time := 0.0
var panic_from := Vector3.ZERO
var move_goal := Vector3.INF
var goal_speed := 1.0
var goal_stop := 0.6
var path: Array = []
var path_timer := 0.0
var think_timer := 0.0
var idle_time := 0.0
var attack_cd := 0.0
var ranged_cd := 2.0
var special_cd := 5.0
var stuck_time := 0.0
var _progress_pos := Vector3.ZERO
var knock_time := 0.0
var look_at_pos := Vector3.INF
var swing_t := 1.0
var swoop_state := 0
var swoop_timer := 0.0
var leap_cd := 0.0
var eat_anim := 0.0
var _despawn_timer := 1.0

# animal state
var baby := false
var grow := 0.0
var love := 0.0
var breed_cd := 0.0
var tamed := false
var owner_name := ""
var sitting := false
var sheared := false
var egg_timer := 0.0
var rider: Node = null
var temper := 0
var natural := true
var struct_uid := ""

# visuals
var dying := 0.0
var walk_phase := 0.0
var walk_amount := 0.0
var sound_cd := 0.0
var _last_pos := Vector3.ZERO
var _net_flags := 0

const GROW_TIME := 600.0
const LOVE_TIME := 30.0
const BREED_COOLDOWN := 300.0


func configure(t: String, d: Dictionary) -> void:
	type_name = t
	def = d
	display = d.get("display", t)
	ai = d.get("ai", "passive")
	hostile = ai == "hostile" or ai == "boss"
	speed = float(d.get("speed", 2.0))
	attack_damage = float(d.get("damage", 2.0))
	half_width = float(d.get("w", 0.3))
	height = float(d.get("h", 1.0))
	max_health = float(d.get("hp", 10))
	health = max_health
	flies = d.get("flies", false)
	fire_immune = d.get("fire_immune", false)
	burns = d.get("burns", false)
	climbs = d.get("climbs", false)
	glow = float(d.get("glow", 0.0))
	step_height = 0.0
	if flies:
		gravity = 0.0
	detect_range = 24.0 if ai == "boss" else 16.0
	sound_cd = randf_range(4.0, 14.0)
	egg_timer = randf_range(300.0, 600.0)
	match t:
		"horse":
			variant["color"] = MobFactory.HORSE_COLORS[randi() % MobFactory.HORSE_COLORS.size()]
		"cat":
			variant["color"] = MobFactory.CAT_COLORS[randi() % MobFactory.CAT_COLORS.size()]
		"sheep":
			var r := randf()
			variant["wool"] = "white" if r < 0.8 else ("black" if r < 0.9 else ["red", "blue", "yellow", "green"][randi() % 4])


func apply_data(d: Dictionary) -> void:
	## structure spawn data or saved state (called before _ready)
	if d.has("hp"):
		health = float(d["hp"])
	if d.has("yaw"):
		rotation.y = float(d["yaw"])
		yaw = rotation.y
	baby = bool(d.get("baby", baby))
	grow = float(d.get("grow", 0.0))
	tamed = bool(d.get("tamed", false))
	owner_name = str(d.get("owner", ""))
	sitting = bool(d.get("sitting", false))
	sheared = bool(d.get("sheared", false))
	temper = int(d.get("temper", 0))
	natural = bool(d.get("natural", not d.has("uid")))
	struct_uid = str(d.get("uid", ""))
	breed_cd = float(d.get("breed_cd", 0.0))
	if struct_uid != "":
		persistent = true
	if d.has("variant"):
		var v: Dictionary = d["variant"]
		for k in v:
			if k == "color" and typeof(v[k]) == TYPE_ARRAY:
				variant[k] = Color(v[k][0], v[k][1], v[k][2])
			else:
				variant[k] = v[k]
	if tamed and type_name == "wolf":
		max_health = 20.0
		health = minf(float(d.get("hp", 20.0)), 20.0)


func _ready() -> void:
	super()
	_last_pos = position
	_progress_pos = position
	_build_model()
	enable_shadow(half_width * 3.2 * (0.55 if baby else 1.0))


func _build_model() -> void:
	if model:
		model.queue_free()
	mat = make_material(0.16)
	materials = [mat]
	var r := MobFactory.build(def.get("model", "cow"), variant, mat)
	model = r["root"]
	parts = r["parts"]
	add_child(model)
	_refresh_model_state()


func _refresh_model_state() -> void:
	if model == null:
		return
	model.scale = Vector3.ONE * (0.55 if baby else 1.0)
	if parts.has("head") and baby:
		parts["head"].scale = Vector3.ONE * 1.35
	if parts.has("wool"):
		parts["wool"].visible = not sheared
	if parts.has("collar"):
		parts["collar"].visible = tamed


func set_light(l: float) -> void:
	super(maxf(l, glow))


func is_baby() -> bool:
	return baby


func should_save() -> bool:
	if dying > 0.0:
		return false
	return not hostile or persistent


func serialize() -> Dictionary:
	var d := super()
	var v := {}
	for k in variant:
		var val = variant[k]
		v[k] = [val.r, val.g, val.b] if val is Color else val
	d.merge({"variant": v, "baby": baby, "grow": grow, "tamed": tamed, "owner": owner_name, "sitting": sitting,
		"sheared": sheared, "temper": temper, "natural": natural, "breed_cd": breed_cd})
	if struct_uid != "":
		d["uid"] = struct_uid
	return d


func net_state() -> Array:
	var flags := 0
	if dying > 0.0:
		flags |= 1
	if sitting:
		flags |= 2
	if sheared:
		flags |= 4
	if baby:
		flags |= 8
	if tamed:
		flags |= 16
	if swing_t < 0.5:
		flags |= 32
	if fire_time > 0.0:
		flags |= 64
	return [uid, position.x, position.y, position.z, rotation.y, health, flags]


func apply_net_flags(flags: int) -> void:
	if flags == _net_flags:
		return
	var was_dying := (_net_flags & 1) != 0
	_net_flags = flags
	sitting = (flags & 2) != 0
	sheared = (flags & 4) != 0
	baby = (flags & 8) != 0
	tamed = (flags & 16) != 0
	if (flags & 32) != 0:
		swing_t = 0.0
	if (flags & 1) != 0 and not was_dying:
		dying = 0.001
	_refresh_model_state()


# ------------------------------------------------------------------ main tick
func tick(dt: float) -> void:
	age += dt
	if dying > 0.0:
		_death_anim(dt)
		return
	if puppet:
		position = position.lerp(net_target_pos, clampf(dt * 12.0, 0.0, 1.0))
		rotation.y = lerp_angle(rotation.y, net_target_yaw, clampf(dt * 10.0, 0.0, 1.0))
		_animate(dt)
		_update_visuals(dt)
		return
	if frozen_ai:
		_animate(dt)
		_update_visuals(dt)
		return
	if hurt_timer > 0.0:
		hurt_timer -= dt
		set_flash(clampf(hurt_timer * 2.0, 0.0, 0.6))
	elif fire_time > 0.0:
		set_flash(0.25 + 0.1 * sin(age * 20.0))
	else:
		set_flash(0.0)
	if invuln > 0.0:
		invuln -= dt
	attack_cd -= dt
	ranged_cd -= dt
	special_cd -= dt
	leap_cd -= dt
	knock_time -= dt
	anger_time -= dt
	panic_time -= dt
	path_timer -= dt
	idle_time -= dt
	eat_anim -= dt
	swing_t = minf(1.0, swing_t + dt * 3.0)
	if breed_cd > 0.0:
		breed_cd -= dt
	if love > 0.0:
		love -= dt
		if fmod(age, 1.0) < dt and manager:
			manager.burst(center() + Vector3(0, height * 0.5, 0), Color(1.0, 0.3, 0.4), 3, 1.0)
	if baby:
		grow += dt
		if grow >= GROW_TIME:
			baby = false
			_refresh_model_state()
	_env_timer -= dt
	if _env_timer <= 0.0:
		_env_timer = 0.1
		_sample_environment()
	think_timer -= dt
	if think_timer <= 0.0:
		think_timer = 0.2 + randf() * 0.05
		if rider == null:
			_think()
		_misc_think()
	if rider == null:
		_steer(dt)
	physics_step(dt)
	_environment_damage(dt)
	_animate(dt)
	_update_visuals(dt)
	_ambient_sound(dt)
	_despawn_check(dt)


func physics_step(dt: float) -> void:
	if def.get("slow_fall", false) and velocity.y < -2.5:
		velocity.y = -2.5
	if climbs and hit_wall and move_goal != Vector3.INF:
		velocity.y = maxf(velocity.y, 3.2)
	if in_water and not flies:
		# float / swim towards the surface
		velocity.y = lerpf(velocity.y, 2.2, minf(1.0, dt * 4.0))
	super(dt)


func ignite(seconds: float) -> void:
	if not fire_immune:
		fire_time = maxf(fire_time, seconds)


func _environment_damage(dt: float) -> void:
	if fire_immune:
		fire_time = 0.0
		return
	if dying > 0.0:
		return
	if fire_time > 0.0:
		var ses := _session()
		if ses and ses.weather and ses.weather.is_raining_on(position + Vector3(0, height, 0)):
			fire_time = 0.0
	super(dt)


# ------------------------------------------------------------------ thinking
func _session() -> Node:
	return manager.session if manager else null


func _valid_target(t: Node) -> bool:
	if t == null or not is_instance_valid(t):
		return false
	if t is Player:
		return t.alive and t.mode != "creative" and t.mode != "spectator"
	if t is Entity:
		return not t.dead and (t as Entity).get("dying") != null and float(t.get("dying")) <= 0.0
	return t.get("alive") == true


func _target_pos(t: Node3D) -> Vector3:
	return t.position


func _think() -> void:
	match ai:
		"hostile":
			_think_hostile()
		"neutral":
			_think_neutral()
		"passive":
			_think_passive()


func _find_player(radius: float, need_los := true) -> Node3D:
	var s := _session()
	if s == null:
		return null
	var best: Node3D = null
	var bd := radius * radius
	for p in s.all_players():
		if not _valid_target(p):
			continue
		var d2: float = p.position.distance_squared_to(position)
		var r2 := bd
		if p.get("sneaking") == true:
			r2 *= 0.5
		if d2 < r2 and (not need_los or can_see(p)):
			bd = d2
			best = p
	return best


func can_see(t: Node3D) -> bool:
	var eye := position + Vector3(0, height * 0.85, 0)
	var tp := t.position + Vector3(0, 1.5 if t is Player else 0.5, 0)
	var d := eye.distance_to(tp)
	if d < 0.5:
		return true
	var hit := world.raycast(eye, (tp - eye) / d, d)
	return hit.is_empty()


func _think_hostile() -> void:
	if def.get("day_neutral", false) and provoked_by == null and _is_bright():
		target = null
		_wander()
		return
	if provoked_by != null and anger_time > 0.0 and _valid_target(provoked_by):
		target = provoked_by
	if target != null and (not _valid_target(target) or target.position.distance_to(position) > detect_range * 1.6):
		target = null
		path.clear()
	if target == null:
		target = _find_player(detect_range)
	if target == null and type_name == "zombie" and randf() < 0.3:
		for e in manager.entities:
			if e is Villager and not e.dead and e.dying <= 0.0 and e.position.distance_squared_to(position) < 144.0:
				target = e
				break
	if target != null:
		_combat()
	else:
		_wander()


func _think_neutral() -> void:
	if provoked_by != null and anger_time > 0.0 and _valid_target(provoked_by):
		target = provoked_by
		_combat()
		return
	provoked_by = null
	target = null
	if tamed:
		_think_pet()
		return
	if love > 0.0 and _seek_mate():
		return
	_wander()


func _think_passive() -> void:
	if panic_time > 0.0:
		var away := position - panic_from
		away.y = 0
		if away.length() < 0.1:
			away = Vector3(randf() - 0.5, 0, randf() - 0.5)
		_set_goal(position + away.normalized() * 6.0, 1.7, 0.3)
		return
	if tamed:
		_think_pet()
		return
	if love > 0.0 and _seek_mate():
		return
	var tempter := _find_tempter()
	if tempter:
		look_at_pos = tempter.position + Vector3(0, 1.5, 0)
		if tempter.position.distance_to(position) > 2.2:
			_set_goal(tempter.position, 1.1, 1.8)
		else:
			_clear_goal()
		return
	if def.get("skittish", false):
		var p := _find_player(5.0, false)
		if p and p.get("sneaking") != true:
			panic_from = p.position
			panic_time = 2.0
			return
	_wander()


func _think_pet() -> void:
	var s := _session()
	var ownr: Node3D = s.player_by_name(owner_name) if s else null
	if sitting:
		_clear_goal()
		if ownr:
			look_at_pos = ownr.position + Vector3(0, 1.5, 0)
		return
	if ownr == null or not ownr.get("alive"):
		_wander()
		return
	# defend the owner
	if type_name == "wolf":
		for key in ["last_attacker", "last_attacked"]:
			var e = ownr.get(key)
			if e != null and is_instance_valid(e) and e != self and _valid_target(e) and not (e is Mob and (e as Mob).tamed and (e as Mob).owner_name == owner_name):
				if e.position.distance_to(position) < 16.0:
					target = e
					_combat()
					return
	if love > 0.0 and _seek_mate():
		return
	var d := ownr.position.distance_to(position)
	if d > 20.0 and ownr.get("on_ground") == true:
		_teleport_near(ownr.position, 3)
	elif d > 5.0:
		_set_goal(ownr.position, 1.4, 2.5)
	elif d < 3.0:
		_clear_goal()
		look_at_pos = ownr.position + Vector3(0, 1.5, 0)


func _find_tempter() -> Node3D:
	var tempt: Array = def.get("tempt", []) + def.get("breed", [])
	if tempt.is_empty():
		return null
	var s := _session()
	if s == null:
		return null
	for p in s.all_players():
		if not p.alive or p.position.distance_to(position) > 8.0:
			continue
		if s.player_held_id(p) in tempt:
			return p
	return null


func _seek_mate() -> bool:
	var best: Mob = null
	var bd := 64.0
	for e in manager.entities:
		if e == self or not (e is Mob) or e.dead:
			continue
		var m := e as Mob
		if m.type_name != type_name or m.love <= 0.0 or m.baby:
			continue
		var d2 := m.position.distance_squared_to(position)
		if d2 < bd:
			bd = d2
			best = m
	if best == null:
		return false
	if bd < 1.6:
		love = 0.0
		best.love = 0.0
		breed_cd = BREED_COOLDOWN
		best.breed_cd = BREED_COOLDOWN
		var data := {"baby": true}
		if tamed:
			data["tamed"] = true
			data["owner"] = owner_name
		if type_name == "sheep":
			data["variant"] = {"wool": variant.get("wool", "white") if randf() < 0.5 else best.variant.get("wool", "white")}
		manager.spawn_mob(type_name, (position + best.position) * 0.5 + Vector3(0, 0.2, 0), data)
		manager.spawn_xp(position, randi_range(1, 7))
		manager.burst(center() + Vector3(0, 0.5, 0), Color(1.0, 0.3, 0.4), 10, 2.0)
		return true
	_set_goal(best.position, 1.0, 0.8)
	return true


func _misc_think() -> void:
	var s := _session()
	# daylight burning
	if burns and s and world.dimension == Voxel.DIM_OVERWORLD and not in_water and s.sky.daylight > 0.65:
		if world.get_sky_light(floori(position.x), floori(position.y + height), floori(position.z)) >= 14.5 \
				and not s.weather.is_raining_on(position + Vector3(0, height, 0)):
			fire_time = maxf(fire_time, 3.0)
	# chickens lay eggs
	if def.get("eggs", false) and not baby:
		egg_timer -= 0.2
		if egg_timer <= 0.0:
			egg_timer = randf_range(300.0, 600.0)
			manager.spawn_drop(position + Vector3(0, 0.3, 0), {"id": "egg", "n": 1})
			Audio.play("pop", position, -6.0)
	# sheep regrow wool by eating grass
	if type_name == "sheep" and sheared and randf() < 0.01 and on_ground:
		var p := Vector3i(floori(position.x), floori(position.y - 0.2), floori(position.z))
		if world.get_block_v(p) == Registry.id_of("grass"):
			world.set_block(p.x, p.y, p.z, Registry.id_of("dirt"))
			sheared = false
			eat_anim = 1.2
			_refresh_model_state()
	if type_name == "sheep" and not sheared and randf() < 0.004:
		eat_anim = 1.2


func _is_bright() -> bool:
	var s := _session()
	if s == null:
		return true
	var x := floori(position.x)
	var y := floori(position.y + 0.5)
	var z := floori(position.z)
	return world.get_sky_light(x, y, z) * s.sky.daylight >= 9.0


# ------------------------------------------------------------------ combat
func _combat() -> void:
	if target == null:
		return
	var tp := _target_pos(target)
	var to := tp - position
	var dist := to.length()
	var hd := Vector2(to.x, to.z).length()
	look_at_pos = tp + Vector3(0, 1.4, 0)
	if def.get("teleports", false) and special_cd <= 0.0 and (dist > 10.0 or randf() < 0.15):
		special_cd = randf_range(4.0, 8.0)
		_teleport_near(tp, 5)
		return
	if flies:
		_fly_combat(tp, dist)
		return
	var ranged: String = def.get("ranged", "")
	if ranged != "":
		var los := can_see(target)
		if los and dist < 16.0 and ranged_cd <= 0.0:
			ranged_cd = randf_range(1.6, 2.6)
			shoot(ranged, target)
		if dist < 5.0 and los:
			_set_goal(position - to.normalized() * 4.0, 1.0, 0.3)
		elif dist > 11.0 or not los:
			_chase(tp)
		else:
			# strafe
			var side := Vector3(-to.z, 0, to.x).normalized() * (1.0 if int(age / 3.0) % 2 == 0 else -1.0)
			_set_goal(position + side * 3.0, 0.7, 0.3)
		return
	# melee
	if def.get("leap", false) and on_ground and leap_cd <= 0.0 and hd > 1.8 and hd < 4.5:
		leap_cd = randf_range(2.0, 3.5)
		var dir := Vector3(to.x, 0, to.z).normalized()
		velocity = dir * 6.5 + Vector3(0, 5.5, 0)
		knock_time = 0.5
	var reach := half_width + 0.9 + (0.6 if ai == "boss" else 0.0)
	if hd < reach and absf(to.y) < height + 0.5:
		_clear_goal()
		if attack_cd <= 0.0:
			attack_cd = 1.0 if ai != "boss" else 1.6
			melee(target)
	else:
		_chase(tp)


func _chase(tp: Vector3) -> void:
	var hd := Vector2(tp.x - position.x, tp.z - position.z).length()
	if path_timer <= 0.0:
		path_timer = 0.7 + randf() * 0.3
		if hd > 1.5 and (hit_wall or absf(tp.y - position.y) > 1.2 or not path.is_empty() or stuck_time > 0.5):
			path = Pathfinder.find(world, position, tp, ceili(height), 300, 3, true)
		else:
			path.clear()
	move_goal = tp
	goal_speed = 1.25 if ai == "hostile" else 1.0
	goal_stop = 0.2


func _fly_combat(tp: Vector3, dist: float) -> void:
	if def.get("swoop", false):
		swoop_timer -= 0.2
		match swoop_state:
			0:
				var ang := age * 0.6
				_set_goal(tp + Vector3(cos(ang) * 7.0, 7.0, sin(ang) * 7.0), 1.0, 0.5)
				if swoop_timer <= 0.0:
					swoop_state = 1
					swoop_timer = 3.0
			1:
				_set_goal(tp + Vector3(0, 1.0, 0), 1.6, 0.0)
				if dist < 1.4 and attack_cd <= 0.0:
					attack_cd = 1.0
					melee(target)
					swoop_state = 2
					swoop_timer = 1.5
				elif swoop_timer <= 0.0:
					swoop_state = 2
					swoop_timer = 1.5
			2:
				_set_goal(position + Vector3(0, 6, 0), 1.2, 0.5)
				if swoop_timer <= 0.0:
					swoop_state = 0
					swoop_timer = randf_range(3.0, 6.0)
		return
	var ranged: String = def.get("ranged", "")
	var hover := tp + Vector3(0, 3.0, 0)
	if ranged != "":
		var flat := position - tp
		flat.y = 0
		if flat.length() < 0.1:
			flat = Vector3(1, 0, 0)
		hover = tp + flat.normalized() * 7.0 + Vector3(0, 3.5, 0)
		if ranged_cd <= 0.0 and dist < 18.0 and can_see(target):
			ranged_cd = randf_range(2.5, 3.5)
			shoot(ranged, target)
		_set_goal(hover, 0.9, 0.5)
	else:
		_set_goal(tp + Vector3(0, 0.8, 0), 1.2, 0.0)
		if dist < half_width + 1.2 and attack_cd <= 0.0:
			attack_cd = 1.0
			melee(target)


func melee(t: Node3D) -> void:
	swing_t = 0.0
	var s := _session()
	if s == null:
		return
	var knock := (t.position - position)
	knock.y = 0
	knock = knock.normalized() * (6.0 if ai == "boss" else 3.5) + Vector3(0, 4.0, 0)
	s.mob_attack(self, t, attack_damage, knock)
	if def.get("ignites", false) and t.has_method("ignite"):
		t.ignite(4.0)
	if def.has("poison") and t.has_method("add_effect") and s.difficulty != "easy":
		t.add_effect("poison", float(def["poison"]), 1)


func shoot(kind: String, t: Node3D) -> void:
	var s := _session()
	if s == null:
		return
	var eye := position + Vector3(0, height * 0.8, 0)
	var tp := t.position + Vector3(0, 1.2 if t is Player else 0.5, 0)
	var to := tp - eye
	var d := to.length()
	var spd := 22.0 if kind == "arrow" else 12.0
	var vel := to / maxf(d, 0.01) * spd
	if kind == "arrow":
		var tt := d / spd
		vel.y += 0.5 * 18.0 * tt
		var spread := {"easy": 0.1, "normal": 0.06, "hard": 0.03}.get(s.difficulty, 0.06) as float
		vel += Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * spd * spread
	var dmg: float = s.scale_damage(attack_damage if kind != "fireball" else 5.0)
	manager.spawn_projectile(kind, eye + to.normalized() * 0.6, vel, dmg, self)
	Audio.play("bow" if kind == "arrow" else "fireball", eye, -2.0)
	swing_t = 0.0


func _teleport_near(p: Vector3, r: int) -> bool:
	for i in 12:
		var x := floori(p.x) + randi_range(-r, r)
		var z := floori(p.z) + randi_range(-r, r)
		for dy in range(4, -6, -1):
			var y := floori(p.y) + dy
			if Pathfinder.standable(world, x, y, z, ceili(height), true):
				if manager:
					manager.burst(center(), Color(0.6, 0.2, 1.0), 14, 3.0)
				position = Vector3(x + 0.5, y, z + 0.5)
				velocity = Vector3.ZERO
				path.clear()
				Audio.play("teleport", position, -4.0)
				if manager:
					manager.burst(center(), Color(0.6, 0.2, 1.0), 14, 3.0)
				return true
	return false


# ------------------------------------------------------------------ movement
func _set_goal(p: Vector3, spd: float, stop: float) -> void:
	if move_goal == Vector3.INF or move_goal.distance_squared_to(p) > 1.0:
		path.clear()
	move_goal = p
	goal_speed = spd
	goal_stop = stop


func _clear_goal() -> void:
	move_goal = Vector3.INF
	path.clear()


func _wander() -> void:
	if move_goal != Vector3.INF:
		return
	if idle_time > 0.0:
		return
	if randf() < 0.35:
		idle_time = randf_range(2.0, 7.0)
		return
	if flies:
		var g := position + Vector3(randf_range(-10, 10), randf_range(-3, 4), randf_range(-10, 10))
		var ground := world.surface_y(floori(g.x), floori(g.z))
		g.y = clampf(g.y, ground + 2.0, ground + 12.0)
		_set_goal(g, 0.6, 0.8)
		return
	for i in 6:
		var x := floori(position.x) + randi_range(-8, 8)
		var z := floori(position.z) + randi_range(-8, 8)
		for dy in range(3, -4, -1):
			var y := floori(position.y) + dy
			if Pathfinder.standable(world, x, y, z, ceili(height), true):
				_set_goal(Vector3(x + 0.5, y, z + 0.5), 0.7 if ai != "hostile" else 0.6, 0.5)
				if absi(y - floori(position.y)) > 0:
					path = Pathfinder.find(world, position, move_goal, ceili(height), 150, 2, true)
				return
	idle_time = randf_range(1.0, 3.0)


func _steer(dt: float) -> void:
	if sitting or knock_time > 0.0:
		if on_ground and sitting:
			velocity.x = 0.0
			velocity.z = 0.0
		return
	if move_goal == Vector3.INF:
		if flies:
			velocity = velocity.lerp(Vector3(0, sin(age * 1.5) * 0.3, 0), minf(1.0, dt * 3.0))
		return
	var wp := move_goal
	if not path.is_empty():
		wp = path[0]
		if Vector2(wp.x - position.x, wp.z - position.z).length() < 0.35 and absf(wp.y - position.y) < 1.1:
			path.pop_front()
			if not path.is_empty():
				wp = path[0]
			else:
				wp = move_goal
	var to := wp - position
	var spd := speed * goal_speed
	if baby:
		spd *= 1.25
	if flies:
		var d3 := to.length()
		if (move_goal - position).length() < goal_stop:
			_clear_goal()
			return
		var want := to / maxf(d3, 0.001) * spd
		velocity = velocity.lerp(want, minf(1.0, dt * 4.0))
		if hit_wall:
			velocity.y = maxf(velocity.y, 2.5)
		_face_dir(Vector3(velocity.x, 0, velocity.z), dt)
		return
	var flat := Vector3(to.x, 0, to.z)
	var dist := flat.length()
	var gd := Vector2(move_goal.x - position.x, move_goal.z - position.z).length()
	if gd < goal_stop and path.is_empty():
		_clear_goal()
		velocity.x *= 0.5
		velocity.z *= 0.5
		return
	var dir := flat / maxf(dist, 0.001)
	# don't walk off cliffs while wandering
	if goal_speed < 1.0 and on_ground and _cliff_ahead(dir):
		_clear_goal()
		idle_time = 1.0
		return
	var want_v := dir * spd
	if in_water:
		want_v *= 0.6
	var accel := 10.0 if on_ground else 3.0
	velocity.x = lerpf(velocity.x, want_v.x, minf(1.0, dt * accel))
	velocity.z = lerpf(velocity.z, want_v.z, minf(1.0, dt * accel))
	if on_ground:
		var need_jump := hit_wall or (wp.y > position.y + 0.5 and dist < 1.5)
		if def.get("hop", false):
			need_jump = true
		if need_jump:
			velocity.y = 8.0 if not def.get("hop", false) else 6.0
	_face_dir(dir, dt)
	# stuck detection
	stuck_time += dt
	if stuck_time > 2.0:
		if position.distance_to(_progress_pos) < 0.8:
			path.clear()
			if goal_speed < 1.0:
				_clear_goal()
				idle_time = 1.0
			else:
				path_timer = 0.0
		stuck_time = 0.0
		_progress_pos = position


func _cliff_ahead(dir: Vector3) -> bool:
	var a := position + dir * (half_width + 0.4)
	var x := floori(a.x)
	var z := floori(a.z)
	var y := floori(position.y)
	for k in range(1, 4):
		var b := world.get_block(x, y - k, z)
		if Registry.solid[b] != 0 or Registry.liquid[b] == 1:
			return false
		if Registry.liquid[b] == 2:
			return true
	return Registry.solid[world.get_block(x, y, z)] == 0


func _face_dir(dir: Vector3, dt: float) -> void:
	if dir.length_squared() < 0.0001:
		return
	var want := atan2(-dir.x, -dir.z)
	rotation.y = lerp_angle(rotation.y, want, minf(1.0, dt * 8.0))
	yaw = rotation.y


# ------------------------------------------------------------------ riding
func rider_input(inp: PlayerInput, ryaw: float, dt: float) -> void:
	rotation.y = lerp_angle(rotation.y, ryaw, minf(1.0, dt * 6.0))
	yaw = rotation.y
	var fwd := Vector3(-sin(ryaw), 0, -cos(ryaw))
	var right := Vector3(cos(ryaw), 0, -sin(ryaw))
	var wish := fwd * inp.move.y + right * inp.move.x * 0.6
	var spd := 7.5 if inp.sprint else 6.0
	velocity.x = lerpf(velocity.x, wish.x * spd, minf(1.0, dt * 5.0))
	velocity.z = lerpf(velocity.z, wish.z * spd, minf(1.0, dt * 5.0))
	if inp.jump and on_ground:
		velocity.y = 10.0
	elif on_ground and hit_wall and wish.length() > 0.3:
		velocity.y = 8.0


# ------------------------------------------------------------------ damage / death
func hurt(amount: float, source: Node, knock: Vector3, cause: String = "") -> bool:
	if dying > 0.0 or dead:
		return false
	if fire_immune and (cause == "lava" or cause == "fire"):
		return false
	if tamed and source is Player and (source as Player).player_name == owner_name and not (source as Player).sneaking:
		return false
	if not super(amount, source, knock, cause):
		return false
	knock_time = 0.35 if knock.length() > 0.1 else 0.0
	sitting = false
	if source is Node3D and source != self:
		var src := source as Node3D
		if ai == "passive":
			panic_time = 5.0
			panic_from = src.position
		else:
			provoked_by = src
			anger_time = 25.0
			if type_name == "wolf" and not tamed:
				for e in manager.entities:
					if e is Mob and e.type_name == "wolf" and not e.tamed and e.position.distance_to(position) < 12.0:
						e.provoked_by = src
						e.anger_time = 25.0
	if health > 0.0:
		_play_sound("hurt")
	return true


func die(source: Node, cause: String) -> void:
	if dying > 0.0:
		return
	dying = 0.001
	health = 0.0
	if rider and is_instance_valid(rider) and rider.has_method("dismount"):
		rider.dismount()
	_play_sound("death")
	var s := _session()
	var by_player := source is Player or (source is Projectile and (source as Projectile).owner_entity is Player)
	if s and not puppet:
		if not baby:
			for d in def.get("drops", []):
				var chance := float(d[3]) if d.size() > 3 else 1.0
				if randf() > chance:
					continue
				var n := randi_range(int(d[1]), int(d[2]))
				var id: String = d[0]
				if fire_time > 0.0 or cause == "lava" or cause == "fire":
					var sm := Registry.smelt_result(id)
					if not sm.is_empty():
						id = sm["output"]
				if n > 0:
					manager.spawn_drop(center(), {"id": id, "n": n})
			if type_name == "sheep" and not sheared:
				manager.spawn_drop(center(), {"id": "wool_" + str(variant.get("wool", "white")), "n": 1})
		var xpr: Array = def.get("xp", [0, 0])
		if by_player and not baby:
			manager.spawn_xp(center(), randi_range(int(xpr[0]), int(xpr[1])))
		s.on_mob_died(self, source, cause)


func _death_anim(dt: float) -> void:
	dying += dt
	set_flash(0.5)
	if model:
		model.rotation.z = lerpf(model.rotation.z, PI * 0.5, minf(1.0, dt * 6.0))
		model.position.y = lerpf(model.position.y, half_width, minf(1.0, dt * 6.0))
	if dying > 0.7:
		if manager:
			manager.burst(center(), Color(0.9, 0.9, 0.9), 12, 2.0)
		dead = true


func _play_sound(kind: String) -> void:
	Audio.play_mob(def.get("sound", "mob"), kind, center(), 1.5 if baby else 1.0)


func _ambient_sound(dt: float) -> void:
	sound_cd -= dt
	if sound_cd <= 0.0:
		sound_cd = randf_range(8.0, 20.0)
		_play_sound("idle")


func _despawn_check(dt: float) -> void:
	if not hostile or persistent or not natural:
		return
	_despawn_timer -= dt
	if _despawn_timer > 0.0:
		return
	_despawn_timer = 1.0
	var p: Node3D = manager.nearest_player(position, 72.0) if manager else null
	if p == null:
		dead = true
		return
	if p.position.distance_to(position) > 32.0 and randf() < 1.0 / 30.0:
		dead = true


# ------------------------------------------------------------------ interaction
## Called on the server when a player uses an item on this mob. Returns an
## effects dictionary the session applies to the player's inventory:
## {"consume": n, "give": [stacks], "replace": stack, "mount": true, "msg": String, "trade": true}
func interact(player: Node, held_id: String) -> Dictionary:
	var pname: String = player.player_name
	var tame_item: String = def.get("tame", "")
	var breed_items: Array = def.get("breed", def.get("tempt", []))
	# shearing
	if held_id == "shears" and def.get("shear", false) and not sheared and not baby:
		sheared = true
		_refresh_model_state()
		manager.spawn_drop(center(), {"id": "wool_" + str(variant.get("wool", "white")), "n": randi_range(1, 3)})
		Audio.play("shear", position)
		return {"damage_tool": 1}
	# milking
	if held_id == "bucket" and def.get("milk", false) and not baby:
		Audio.play("milk", position)
		return {"consume": 1, "give": [{"id": "milk_bucket", "n": 1}]}
	# taming
	if tame_item != "" and held_id == tame_item and not tamed:
		if randf() < float(def.get("tame_chance", 0.33)):
			tamed = true
			owner_name = pname
			sitting = true
			provoked_by = null
			target = null
			if type_name == "wolf":
				max_health = 20.0
				health = 20.0
			_refresh_model_state()
			manager.burst(center() + Vector3(0, 0.5, 0), Color(1.0, 0.3, 0.4), 12, 2.0)
			return {"consume": 1, "msg": Lang.fmt("%s domesticado!", [[display]])}
		manager.burst(center() + Vector3(0, 0.5, 0), Color(0.4, 0.4, 0.4), 6, 1.5)
		return {"consume": 1}
	# feeding / breeding
	if held_id in breed_items and held_id != "":
		if health < max_health and (tamed or ai == "passive"):
			health = minf(max_health, health + 4.0)
			manager.burst(center() + Vector3(0, 0.5, 0), Color(0.4, 1.0, 0.4), 6, 1.5)
			if love <= 0.0 and not baby and breed_cd <= 0.0:
				love = LOVE_TIME
			return {"consume": 1}
		if baby:
			grow += GROW_TIME * 0.1
			return {"consume": 1}
		if love <= 0.0 and breed_cd <= 0.0 and (ai == "passive" or tamed):
			love = LOVE_TIME
			return {"consume": 1}
		return {}
	# pets: sit toggle
	if tamed and def.get("pet", false) and owner_name == pname:
		sitting = not sitting
		_clear_goal()
		return {"msg": "%s %s" % [display, "sentado" if sitting else "seguindo"]}
	# mounting horses
	if def.get("rideable", false) and not baby and held_id == "":
		if tamed:
			return {"mount": true}
		temper += randi_range(10, 25)
		if randi_range(0, 100) < temper:
			tamed = true
			owner_name = pname
			manager.burst(center() + Vector3(0, 0.8, 0), Color(1.0, 0.3, 0.4), 12, 2.0)
			return {"mount": true, "msg": "Cavalo domado! Toque novamente para montar."}
		Audio.play_mob("horse", "hurt", position)
		panic_time = 2.0
		panic_from = player.position
		return {"msg": "O cavalo resistiu. Continue tentando!"}
	return {}


# ------------------------------------------------------------------ animation
func _animate(dt: float) -> void:
	if model == null:
		return
	var moved := position - _last_pos
	_last_pos = position
	var hs := Vector2(moved.x, moved.z).length() / maxf(dt, 0.0001)
	walk_amount = lerpf(walk_amount, clampf(hs / maxf(speed, 0.1), 0.0, 1.0), minf(1.0, dt * 8.0))
	walk_phase += hs * dt * (5.0 if not baby else 8.0)
	var sw := sin(walk_phase) * walk_amount
	var t := age
	# quadrupeds
	if parts.has("leg_fl"):
		var a := 0.9 * sw
		parts["leg_fl"].rotation.x = a
		parts["leg_br"].rotation.x = a
		parts["leg_fr"].rotation.x = -a
		parts["leg_bl"].rotation.x = -a
		if sitting:
			parts["leg_bl"].rotation.x = 1.4
			parts["leg_br"].rotation.x = 1.4
	if sitting:
		model.rotation.x = lerpf(model.rotation.x, 0.35, minf(1.0, dt * 6.0))
		model.position.y = lerpf(model.position.y, -height * 0.22, minf(1.0, dt * 6.0))
	else:
		model.rotation.x = lerpf(model.rotation.x, 0.0, minf(1.0, dt * 6.0))
		model.position.y = lerpf(model.position.y, 0.0, minf(1.0, dt * 6.0))
	# bipeds
	if parts.has("leg_l"):
		parts["leg_l"].rotation.x = 0.8 * sw
		parts["leg_r"].rotation.x = -0.8 * sw
	if parts.has("arm_l"):
		var swing := sin(swing_t * PI) * 1.3 if swing_t < 1.0 else 0.0
		if type_name == "zombie" or type_name == "ash_walker":
			parts["arm_l"].rotation.x = 1.45 + sin(t * 2.0) * 0.06 + swing * 0.4
			parts["arm_r"].rotation.x = 1.45 - sin(t * 2.0) * 0.06 + swing * 0.4
		elif type_name == "skeleton":
			parts["arm_l"].rotation.x = -0.6 * sw
			parts["arm_r"].rotation.x = 1.4 if target != null or (_net_flags & 32) != 0 else 0.6 * sw
		elif ai == "boss" and type_name == "void_warden":
			parts["arm_l"].rotation.x = 0.3 + sin(t * 1.5) * 0.2 + swing
			parts["arm_r"].rotation.x = 0.3 - sin(t * 1.5) * 0.2 + swing
			parts["arm_l"].rotation.z = 0.25
			parts["arm_r"].rotation.z = -0.25
		else:
			parts["arm_l"].rotation.x = -0.7 * sw + swing
			parts["arm_r"].rotation.x = 0.7 * sw + swing * 0.5
	if parts.has("arms"):
		parts["arms"].rotation.x = 0.25
	# wings
	if parts.has("wing_l"):
		var flap := 0.0
		if flies:
			flap = sin(t * (14.0 if type_name == "night_wraith" else 18.0)) * 0.7
		elif not on_ground:
			flap = sin(t * 30.0) * 0.8
		parts["wing_l"].rotation.z = flap
		parts["wing_r"].rotation.z = -flap
	# spider-like legs
	for i in 8:
		var nm := "leg_s%d" % i
		if not parts.has(nm):
			break
		var side := 1.0 if i % 2 == 0 else -1.0
		parts[nm].rotation.z = side * (0.45 + 0.15 * sin(walk_phase * 2.0 + i)) * (1.0 if def.get("model") == "spider" else 0.6)
		parts[nm].rotation.y = sin(walk_phase * 2.0 + float(i) * 1.57) * 0.45 * walk_amount
	# orbiting orbs
	for i in 3:
		var nm := "orb%d" % i
		if parts.has(nm):
			parts[nm].rotation.y = t * 2.0 + float(i) * 2.094
			parts[nm].rotation.z = sin(t * 1.3 + i) * 0.4
	if flies and parts.has("body"):
		model.position.y = sin(t * 2.0) * 0.08
	# tail
	if parts.has("tail"):
		if type_name == "wolf":
			parts["tail"].rotation.x = 0.9 if tamed else 0.5
			parts["tail"].rotation.z = sin(t * (10.0 if tamed else 2.0)) * 0.3
		else:
			parts["tail"].rotation.z = sin(t * 1.7) * 0.15
			parts["tail"].rotation.x = 0.3 if type_name == "horse" else 0.1
	# head
	if parts.has("head"):
		var head: Node3D = parts["head"]
		var hy := 0.0
		var hp := 0.0
		if look_at_pos != Vector3.INF and position.distance_to(look_at_pos) < 16.0:
			var to := look_at_pos - (position + Vector3(0, height * 0.85, 0))
			var ang := atan2(-to.x, -to.z) - rotation.y
			hy = clampf(wrapf(ang, -PI, PI), -1.0, 1.0)
			hp = clampf(atan2(to.y, Vector2(to.x, to.z).length()), -0.7, 0.7)
		if eat_anim > 0.0:
			hp = -0.9
		head.rotation.y = lerp_angle(head.rotation.y, hy, minf(1.0, dt * 6.0))
		head.rotation.x = lerpf(head.rotation.x, hp, minf(1.0, dt * 6.0))
	if randf() < dt * 0.2:
		look_at_pos = Vector3.INF
