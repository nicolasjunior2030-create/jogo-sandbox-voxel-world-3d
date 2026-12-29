class_name EntityManager
extends Node3D
## Owns all entities of the current dimension: update loop, item pickup,
## merging, entity raycasts, block particles, mob spawning/despawning and
## network snapshots.

var session: Node
var world: World
var entities: Array = []
var _next_uid := 1
var _particles: Array = []
var _particle_idx := 0
var _spawn_timer := 0.0
var _net_timer := 0.0
var by_uid: Dictionary = {}


func _ready() -> void:
	for i in 10:
		var p := CPUParticles3D.new()
		p.one_shot = true
		p.emitting = false
		p.amount = 12
		p.lifetime = 0.8
		p.explosiveness = 0.95
		p.direction = Vector3(0, 1, 0)
		p.spread = 70.0
		p.initial_velocity_min = 1.5
		p.initial_velocity_max = 3.5
		p.gravity = Vector3(0, -14, 0)
		p.scale_amount_min = 0.6
		p.scale_amount_max = 1.2
		var bm := BoxMesh.new()
		bm.size = Vector3.ONE * 0.09
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.vertex_color_use_as_albedo = true
		bm.material = m
		p.mesh = bm
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		p.emission_box_extents = Vector3(0.35, 0.35, 0.35)
		add_child(p)
		_particles.append(p)


func new_uid() -> int:
	_next_uid += 1
	return _next_uid


func add_entity(e: Entity, uid: int = 0) -> Entity:
	e.world = world
	e.manager = self
	e.uid = uid if uid > 0 else new_uid()
	if uid > _next_uid:
		_next_uid = uid
	entities.append(e)
	by_uid[e.uid] = e
	add_child(e)
	if session and session.is_server() and session.net_active():
		Net.broadcast_entity_spawn(e)
	return e


func remove_entity(e: Entity) -> void:
	entities.erase(e)
	by_uid.erase(e.uid)
	if session and session.is_server() and session.net_active():
		Net.broadcast_entity_remove(e.uid)
	e.queue_free()


func clear_all() -> void:
	for e in entities:
		e.queue_free()
	entities.clear()
	by_uid.clear()


# ------------------------------------------------------------------ spawning helpers
func spawn_drop(pos: Vector3, stack: Dictionary, vel = null, delay := 0.5) -> ItemDrop:
	if session and not session.is_server():
		return null
	var d := ItemDrop.new()
	d.setup(stack)
	d.position = pos
	d.pickup_delay = delay
	if vel == null:
		d.velocity = Vector3(randf_range(-1.5, 1.5), randf_range(2.5, 4.0), randf_range(-1.5, 1.5))
	else:
		d.velocity = vel
	add_entity(d)
	return d


func spawn_xp(pos: Vector3, value: int) -> void:
	if value <= 0 or (session and not session.is_server()):
		return
	while value > 0:
		var o := XPOrb.new()
		var v := mini(value, 5)
		o.value = v
		value -= v
		o.position = pos + Vector3(randf_range(-0.3, 0.3), 0.2, randf_range(-0.3, 0.3))
		o.velocity = Vector3(randf_range(-1, 1), 3.0, randf_range(-1, 1))
		add_entity(o)


func spawn_projectile(kind: String, pos: Vector3, vel: Vector3, dmg: float, owner_node: Node) -> Projectile:
	var p := Projectile.new()
	p.setup(kind, vel, dmg, owner_node)
	p.position = pos
	add_entity(p)
	return p


func spawn_mob(type: String, pos: Vector3, data: Dictionary = {}, uid: int = 0) -> Mob:
	var m := MobFactory.create(type)
	if m == null:
		return null
	m.position = pos
	if not data.is_empty():
		m.apply_data(data)
	add_entity(m, uid)
	return m


func burst(pos: Vector3, color: Color, amount: int = 12, speed: float = 3.0) -> void:
	var pf := float(Settings.get_v("particles", 0.7))
	if pf <= 0.05:
		return
	var p: CPUParticles3D = _particles[_particle_idx]
	_particle_idx = (_particle_idx + 1) % _particles.size()
	p.global_position = pos
	p.amount = maxi(2, int(amount * pf))
	p.color = color
	p.initial_velocity_max = speed
	p.restart()
	p.emitting = true


func block_particles(p: Vector3i, block: int, amount: int = 14) -> void:
	var c: Color = Registry.avg_color[block] if block >= 0 else Color.GRAY
	burst(Vector3(p) + Vector3(0.5, 0.5, 0.5), c, amount, 3.0 if amount > 6 else 1.6)


# ------------------------------------------------------------------ update
func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	var dead_list: Array = []
	for e: Entity in entities:
		if not is_instance_valid(e):
			dead_list.append(e)
			continue
		e.tick(dt)
		if e.dead:
			dead_list.append(e)
	for e in dead_list:
		if is_instance_valid(e):
			remove_entity(e)
		else:
			entities.erase(e)
	if session == null or not session.is_server():
		return
	_pickups()
	_spawn_timer -= dt
	if _spawn_timer <= 0.0:
		_spawn_timer = 1.0
		if bool(session.rules.get("mob_spawning", true)):
			MobSpawner.tick(self)
	if session.net_active():
		_net_timer -= dt
		if _net_timer <= 0.0:
			_net_timer = 0.1
			Net.broadcast_entity_states(self)


func _pickups() -> void:
	var players: Array = session.all_players()
	for e: Entity in entities:
		if e.dead:
			continue
		if e is ItemDrop:
			var d := e as ItemDrop
			if d.pickup_delay > 0.0:
				continue
			for p in players:
				if not p.alive:
					continue
				if (p.position + Vector3(0, 0.6, 0)).distance_squared_to(d.position) < 2.2:
					var left: int = session.give_item_to(p, d.stack)
					if left < int(d.stack["n"]):
						Audio.play("pop", d.position, -6.0, randf_range(0.9, 1.4))
					if left <= 0:
						d.dead = true
					else:
						d.stack["n"] = left
					break
		elif e is XPOrb:
			for p in players:
				if p.alive and (p.position + Vector3(0, 0.8, 0)).distance_squared_to(e.position) < 1.3:
					session.give_xp_to(p, (e as XPOrb).value)
					Audio.play("xp", e.position, -8.0, randf_range(0.8, 1.3))
					e.dead = true
					break


func try_merge_drop(d: ItemDrop) -> void:
	for e: Entity in entities:
		if e == d or not (e is ItemDrop) or e.dead:
			continue
		var o := e as ItemDrop
		if o.position.distance_squared_to(d.position) < 1.5 and Inventory.can_stack(o.stack, d.stack):
			var total := int(o.stack["n"]) + int(d.stack["n"])
			if total <= Registry.max_stack(d.stack["id"]):
				d.stack["n"] = total
				d.lifetime = maxf(d.lifetime, o.lifetime)
				o.dead = true
				return


func nearest_player(pos: Vector3, maxd: float) -> Node3D:
	if session == null:
		return null
	var best: Node3D = null
	var bd := maxd * maxd
	for p in session.all_players():
		if not p.alive:
			continue
		var d2: float = p.position.distance_squared_to(pos)
		if d2 < bd:
			bd = d2
			best = p
	return best


func raycast_entity(origin: Vector3, dir: Vector3, maxd: float, exclude: Node) -> Variant:
	var best = null
	var bd := maxd
	for e: Entity in entities:
		if e == exclude or e.dead or not (e is Mob):
			continue
		var hit = e.aabb().grow(0.1).intersects_ray(origin, dir)
		if hit != null:
			var d := origin.distance_to(hit)
			if d < bd:
				bd = d
				best = e
	if session:
		for rp in session.all_players():
			if rp == exclude or not rp.alive:
				continue
			# players never hit themselves; mob projectiles may hit any player
			if exclude is Player or exclude is RemotePlayer:
				if not session.pvp_enabled():
					continue
			var hit = rp.aabb().intersects_ray(origin, dir)
			if hit != null and origin.distance_to(hit) < bd:
				bd = origin.distance_to(hit)
				best = rp
	return best


func entities_in(area: AABB, cls = null) -> Array:
	var out: Array = []
	for e: Entity in entities:
		if e.dead:
			continue
		if cls != null and not is_instance_of(e, cls):
			continue
		if e.aabb().intersects(area):
			out.append(e)
	return out


func count_mobs(hostile: bool, center: Vector3, radius: float) -> int:
	var n := 0
	var r2 := radius * radius
	for e: Entity in entities:
		if e is Mob and not e.dead and (e as Mob).hostile == hostile and e.position.distance_squared_to(center) < r2:
			n += 1
	return n


func on_projectile_hit(p: Projectile, pos: Vector3) -> void:
	match p.kind:
		"fireball":
			burst(pos, Color(1.0, 0.5, 0.1), 16, 4.0)
			Audio.play("fire_hit", pos)
		"void_orb":
			burst(pos, Color(0.6, 0.2, 1.0), 16, 4.0)
			Audio.play("portal", pos, -6.0, 1.6)
		"egg":
			burst(pos, Color(0.95, 0.9, 0.8), 6, 2.0)
			if randf() < 0.125 and session.is_server():
				spawn_mob("chicken", pos, {"baby": true})
		_:
			Audio.play("arrow_hit", pos, -4.0)


# ------------------------------------------------------------------ persistence
func serialize_mobs() -> Array:
	var out: Array = []
	for e: Entity in entities:
		if e is Mob and not e.dead and (e as Mob).should_save():
			out.append((e as Mob).serialize())
	return out


func restore_mobs(list: Array) -> void:
	for d in list:
		if typeof(d) != TYPE_DICTIONARY:
			continue
		var p: Array = d.get("pos", [0, 80, 0])
		spawn_mob(str(d.get("type", "")), Vector3(p[0], p[1], p[2]), d)
