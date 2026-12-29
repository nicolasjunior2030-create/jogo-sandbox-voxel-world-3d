class_name Boss
extends Mob
## Dimension bosses, summoned at altars:
##  * Golem de Magma (volcanic): ground slam, fireball volleys, summons ember
##    imps and gets faster below half health.
##  * Guardião do Vazio (mystic): flies, teleports, void-orb volleys,
##    slowing shock-wave and void stalker summons.

var phase := 1
var _slam_cd := 6.0
var _volley_cd := 4.0
var _summon_cd := 12.0
var _pulse_cd := 8.0
var arena := Vector3.INF


func configure(t: String, d: Dictionary) -> void:
	super(t, d)
	persistent = true
	natural = false
	detect_range = 32.0


func apply_data(d: Dictionary) -> void:
	super(d)
	persistent = true
	natural = false
	if d.has("arena"):
		var a: Array = d["arena"]
		arena = Vector3(a[0], a[1], a[2])


func _ready() -> void:
	super()
	if arena == Vector3.INF:
		arena = position


func serialize() -> Dictionary:
	var d := super()
	d["arena"] = [arena.x, arena.y, arena.z]
	return d


func _think() -> void:
	if target != null and (not _valid_target(target) or target.position.distance_to(position) > 48.0):
		target = null
	if target == null:
		target = _find_player(detect_range, false)
	if target == null:
		# drift back to the arena
		if position.distance_to(arena) > 6.0:
			_set_goal(arena, 0.8, 2.0)
		return
	if phase == 1 and health < max_health * 0.5:
		phase = 2
		speed *= 1.3
		Audio.play("boss_roar", position)
		_session().announce("%s está furioso!", [[display]])
	_slam_cd -= 0.2
	_volley_cd -= 0.2
	_summon_cd -= 0.2
	_pulse_cd -= 0.2
	var tp := target.position
	var dist := tp.distance_to(position)
	match type_name:
		"magma_golem":
			if _slam_cd <= 0.0 and dist < 6.0 and on_ground:
				_slam_cd = 5.0 if phase == 1 else 3.5
				_ground_slam()
			elif _volley_cd <= 0.0 and dist > 4.0:
				_volley_cd = 4.0 if phase == 1 else 2.5
				_volley("fireball", 3 if phase == 1 else 5, 5.0)
			if phase == 2 and _summon_cd <= 0.0:
				_summon_cd = 18.0
				_summon("ember_imp", 2)
			_combat()
		"void_warden":
			if special_cd <= 0.0 and (dist > 12.0 or randf() < 0.25):
				special_cd = randf_range(4.0, 7.0)
				_teleport_near(tp, 7)
			if _volley_cd <= 0.0:
				_volley_cd = 3.0 if phase == 1 else 2.0
				_volley("void_orb", 3 if phase == 1 else 6, 6.0)
			if _pulse_cd <= 0.0 and dist < 7.0:
				_pulse_cd = 8.0
				_pulse()
			if phase == 2 and _summon_cd <= 0.0:
				_summon_cd = 20.0
				_summon("void_stalker", 2)
			# hover around the target
			var ang := age * 0.5
			_set_goal(tp + Vector3(cos(ang) * 6.0, 4.0, sin(ang) * 6.0), 1.0, 0.5)
			look_at_pos = tp + Vector3(0, 1.5, 0)
			if dist < 3.0 and attack_cd <= 0.0:
				attack_cd = 1.4
				melee(target)


func _ground_slam() -> void:
	swing_t = 0.0
	Audio.play("slam", position)
	var s := _session()
	if manager:
		manager.burst(position + Vector3(0, 0.3, 0), Color(1.0, 0.45, 0.1), 24, 6.0)
		manager.burst(position + Vector3(0, 0.3, 0), Color(0.3, 0.25, 0.25), 24, 5.0)
	for p in s.all_players():
		var d: float = p.position.distance_to(position)
		if d < 6.0 and p.alive:
			var k: Vector3 = (p.position - position)
			k.y = 0
			s.mob_attack(self, p, attack_damage * (1.0 - d / 8.0), k.normalized() * 8.0 + Vector3(0, 9.0, 0))


func _pulse() -> void:
	Audio.play("portal", position, 0.0, 0.6)
	var s := _session()
	if manager:
		manager.burst(center(), Color(0.4, 0.95, 1.0), 30, 7.0)
	for p in s.all_players():
		var d: float = p.position.distance_to(position)
		if d < 8.0 and p.alive:
			var k: Vector3 = (p.position - position).normalized()
			s.mob_attack(self, p, 3.0, k * 10.0 + Vector3(0, 6.0, 0))
			if p.has_method("add_effect"):
				p.add_effect("slowness", 6.0, 2)


func _volley(kind: String, n: int, spread_deg: float) -> void:
	if target == null:
		return
	var eye := position + Vector3(0, height * 0.8, 0)
	var tp := target.position + Vector3(0, 1.2, 0)
	var dir := (tp - eye).normalized()
	var s := _session()
	for i in n:
		var a := deg_to_rad((float(i) - float(n - 1) / 2.0) * spread_deg)
		var d := dir.rotated(Vector3.UP, a)
		manager.spawn_projectile(kind, eye + d * 1.2, d * (13.0 if kind == "fireball" else 11.0), s.scale_damage(5.0), self)
	Audio.play("fireball", eye)
	swing_t = 0.0


func _summon(kind: String, n: int) -> void:
	var count := 0
	for e in manager.entities:
		if e is Mob and e.type_name == kind and e.position.distance_to(position) < 24.0:
			count += 1
	if count >= 4:
		return
	for i in n:
		var off := Vector3(randf_range(-4, 4), 1.0, randf_range(-4, 4))
		var m: Mob = manager.spawn_mob(kind, position + off, {"natural": false})
		if m:
			m.target = target
			manager.burst(m.center(), Color(0.8, 0.3, 0.9), 12, 3.0)
	Audio.play("teleport", position)


func _despawn_check(_dt: float) -> void:
	pass


func die(source: Node, cause: String) -> void:
	super(source, cause)
	if manager:
		for i in 6:
			manager.burst(center() + Vector3(randf_range(-1, 1), randf_range(0, 2), randf_range(-1, 1)), Color(1.0, 0.8, 0.3), 20, 5.0)
