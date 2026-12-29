class_name Weather
extends Node3D
## Weather of the main world: clear skies, rain (snow over cold biomes and high
## peaks, nothing falls over deserts) and thunderstorms with lightning.
##
## The host, or the single player, owns the state and runs its cycle; clients get
## it with the time of day (Net._rpc_time) and lightning strikes by RPC. Every peer
## draws precipitation around its own camera, darkens the sky through SkyManager
## and plays the weather sounds. Rain also puts out a burning player, stops
## creatures from burning in daylight and makes crops grow faster.

enum { CLEAR, RAIN, THUNDER }
const NAMES := ["limpo", "chuva", "tempestade"]
const FADE_TIME := 8.0          # seconds for rain to start or stop
const COLUMN_TOP := 18          # columns end this far above the camera...
const COLUMN_LOW := 14          # ...and never start further below it

var session: Node               # GameSession
var kind := CLEAR
var time_left := 600.0          # server: seconds until the weather changes
var intensity := 0.0            # 0..1 visual amount, eases towards the current kind
var storm := 0.0                # 0..1 extra thunderstorm darkness
var precip := GeneratorBase.PRECIP_RAIN   # what falls where the camera is
var flash := 0.0                # lightning flash, decays quickly
var strikes := 0                # lightning strikes seen by this peer
var covered := false            # a block above the camera keeps the rain off
var rng := RandomNumberGenerator.new()

var _bolt_t := 6.0              # server: seconds to the next lightning strike
var _mm: MultiMesh
var _mmi: MultiMeshInstance3D
var _mat: ShaderMaterial
var _radius := 12
var _starts := PackedInt32Array()   # y where each drawn column starts, -1 if none
var _cell := Vector3i(1 << 30, 0, 0)
var _refresh_t := 0.0
var _bolt: MeshInstance3D
var _bolt_life := 0.0


func _ready() -> void:
	rng.randomize()
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/precipitation.gdshader")
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_custom_data = true
	_mm.mesh = _column_mesh()
	_mmi = MultiMeshInstance3D.new()
	_mmi.name = "Precipitation"
	_mmi.multimesh = _mm
	_mmi.material_override = _mat
	_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mmi)
	_bolt = MeshInstance3D.new()
	_bolt.name = "Lightning"
	_bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.albedo_color = Color(0.88, 0.92, 1.0)
	bm.cull_mode = BaseMaterial3D.CULL_DISABLED
	_bolt.material_override = bm
	_bolt.visible = false
	add_child(_bolt)
	Settings.changed.connect(_apply_settings)
	_apply_settings()


func _apply_settings() -> void:
	_radius = roundi(lerpf(7.0, 14.0, clampf(float(Settings.get_v("particles", 0.7)), 0.0, 1.0)))
	var n := 0
	for dz in range(-_radius, _radius + 1):
		for dx in range(-_radius, _radius + 1):
			if dx * dx + dz * dz <= _radius * _radius:
				n += 1
	if _mm.instance_count != n:
		_mm.instance_count = n
	_starts.resize((2 * _radius + 1) * (2 * _radius + 1))
	_starts.fill(-1)
	_mm.visible_instance_count = 0
	_mmi.visible = bool(Settings.get_v("weather_effects", true))
	_mat.set_shader_parameter("radius", float(_radius))
	_cell = Vector3i(1 << 30, 0, 0)


# ---------------------------------------------------------------- state
func save_state() -> Dictionary:
	return {"kind": kind, "time_left": time_left}


func load_state(d: Dictionary) -> void:
	kind = clampi(int(d.get("kind", CLEAR)), CLEAR, THUNDER)
	time_left = float(d.get("time_left", rng.randf_range(300.0, 900.0)))
	intensity = 0.0 if kind == CLEAR else 1.0
	storm = 1.0 if kind == THUNDER else 0.0


## Server side: changes the weather for everyone; duration in seconds.
func set_kind(k: int, duration: float) -> void:
	time_left = duration
	if k == kind:
		return
	var old := kind
	kind = k
	_bolt_t = rng.randf_range(3.0, 10.0)
	_announce(old)


## Client side: the host's weather, received with the time of day.
func apply_remote(k: int) -> void:
	if k != kind and k >= CLEAR and k <= THUNDER:
		var old := kind
		kind = k
		_announce(old)


func name_of(k: int = kind) -> String:
	return NAMES[k]


func _overworld() -> bool:
	return session != null and session.world != null and session.world.dimension == Voxel.DIM_OVERWORLD


func _announce(old: int) -> void:
	if not _overworld():
		return
	var text := "O tempo abriu."
	if kind == THUNDER:
		text = "Uma tempestade se aproxima!"
	elif kind == RAIN and old == THUNDER:
		text = "A tempestade passou."
	elif kind == RAIN:
		text = {GeneratorBase.PRECIP_SNOW: "Começou a nevar.", GeneratorBase.PRECIP_NONE: "O céu fechou."}.get(precip, "Começou a chover.")
	session.message.emit(text)


## True when rain (not snow) is falling on this spot right now.
func is_raining_on(pos: Vector3) -> bool:
	if kind == CLEAR or intensity < 0.3 or not _overworld():
		return false
	var w: World = session.world
	var x := floori(pos.x)
	var z := floori(pos.z)
	var ch: Chunk = w.chunks.get(Vector2i(x >> 4, z >> 4))
	if ch == null:
		return false
	var i := ((z & 15) << 4) | (x & 15)
	if w.generator.precipitation(ch.biome[i], floori(pos.y)) != GeneratorBase.PRECIP_RAIN:
		return false
	return int(ch.heightmap[i]) <= floori(pos.y + 0.5)


# ---------------------------------------------------------------- server cycle
func tick_server(dt: float) -> void:
	if bool(session.rules.get("weather_cycle", true)):
		time_left -= dt
		if time_left <= 0.0:
			if kind == CLEAR:
				set_kind(THUNDER if rng.randf() < 0.3 else RAIN, rng.randf_range(180.0, 420.0))
			else:
				set_kind(CLEAR, rng.randf_range(420.0, 1200.0))
	if kind == THUNDER and _overworld():
		_bolt_t -= dt
		if _bolt_t <= 0.0:
			_bolt_t = rng.randf_range(7.0, 22.0)
			var players: Array = session.all_players()
			if players.is_empty():
				return
			var around: Vector3 = players[rng.randi() % players.size()].position
			var ang := rng.randf() * TAU
			var d := rng.randf_range(20.0, 70.0)
			var x := floori(around.x + cos(ang) * d)
			var z := floori(around.z + sin(ang) * d)
			if not session.world.is_loaded(x, z):
				return
			var pos := Vector3(x + 0.5, session.world.surface_y(x, z), z + 0.5)
			strike(pos)
			Net.broadcast_lightning(pos)


# ---------------------------------------------------------------- effects
## Lightning seen and heard by this peer: bolt, flash and thunder after a delay.
func strike(pos: Vector3) -> void:
	flash = 1.0
	strikes += 1
	_build_bolt(pos)
	var cam: Camera3D = session.player.camera if session and session.player else null
	var dist := cam.global_position.distance_to(pos) if cam else 60.0
	var sound := "thunder_near" if dist < 45.0 else "thunder_far"
	var vol := clampf(-2.0 - dist * 0.08, -12.0, -2.0)
	get_tree().create_timer(minf(dist / 120.0, 0.8)).timeout.connect(func(): Audio.play(sound, null, vol, rng.randf_range(0.9, 1.1)))


func _process(delta: float) -> void:
	if session == null or session.world == null or session.player == null:
		return
	var ow := _overworld()
	intensity = move_toward(intensity, 1.0 if kind != CLEAR and ow else 0.0, delta / FADE_TIME)
	storm = move_toward(storm, 1.0 if kind == THUNDER and ow else 0.0, delta / FADE_TIME)
	flash = maxf(0.0, flash - delta * 2.5)
	var cam: Camera3D = session.player.camera
	var cp: Vector3 = cam.global_position if cam else session.player.position
	var w: World = session.world
	var ch: Chunk = w.chunks.get(Vector2i(floori(cp.x) >> 4, floori(cp.z) >> 4))
	if ch != null:
		var i := ((floori(cp.z) & 15) << 4) | (floori(cp.x) & 15)
		precip = w.generator.precipitation(ch.biome[i], floori(cp.y))
		covered = int(ch.heightmap[i]) > floori(cp.y) + 1
	var sky: SkyManager = session.sky
	sky.weather = intensity if ow else 0.0
	sky.storm = storm if ow else 0.0
	sky.flash = flash if ow else 0.0
	w.growth_boost = 1.6 if intensity > 0.5 and precip == GeneratorBase.PRECIP_RAIN else 1.0
	var falling := intensity if precip != GeneratorBase.PRECIP_NONE else 0.0
	_mat.set_shader_parameter("intensity", falling)
	_mat.set_shader_parameter("snow", 1.0 if precip == GeneratorBase.PRECIP_SNOW else 0.0)
	_update_columns(delta, cp, falling)
	_update_audio(falling)
	if _bolt_life > 0.0:
		_bolt_life -= delta
		_bolt.visible = _bolt_life > 0.0 and fmod(_bolt_life, 0.12) > 0.04


func _update_audio(falling: float) -> void:
	var name := ""
	var level := 0.0
	if falling > 0.0 and not session.player.head_in_water:
		var depth := 0.0
		if covered:
			var cp: Vector3 = session.player.position
			var ch: Chunk = session.world.chunks.get(Vector2i(floori(cp.x) >> 4, floori(cp.z) >> 4))
			if ch:
				depth = float(ch.heightmap[((floori(cp.z) & 15) << 4) | (floori(cp.x) & 15)]) - cp.y
		var muffle := clampf(0.55 - depth * 0.05, 0.0, 0.55) if covered else 1.0
		if precip == GeneratorBase.PRECIP_RAIN:
			name = "amb_rain"
			level = falling * muffle
		else:
			name = "amb_snow"
			level = falling * 0.7 * muffle
	Audio.set_weather_loop(name, level)


## One quad per block column around the camera (not the camera's own column,
## which would be seen from inside), cut at the column's highest sky-blocking block.
func _update_columns(delta: float, cp: Vector3, falling: float) -> void:
	_refresh_t -= delta
	if not _mmi.visible or falling <= 0.001:
		if _mm.visible_instance_count > 0:
			_mm.visible_instance_count = 0
			_starts.fill(-1)
		_cell = Vector3i(1 << 30, 0, 0)
		return
	var cell := Vector3i(floori(cp.x), floori(cp.y), floori(cp.z))
	if cell == _cell and _refresh_t > 0.0:
		return
	_cell = cell
	_refresh_t = 0.5
	var w: World = session.world
	var top := cell.y + COLUMN_TOP
	var low := cell.y - COLUMN_LOW
	var r2 := _radius * _radius
	var side := 2 * _radius + 1
	var n := 0
	_starts.fill(-1)
	for dz in range(-_radius, _radius + 1):
		var z := cell.z + dz
		for dx in range(-_radius, _radius + 1):
			if dx * dx + dz * dz > r2 or (dx == 0 and dz == 0):
				continue
			var x := cell.x + dx
			var ch: Chunk = w.chunks.get(Vector2i(x >> 4, z >> 4))
			if ch == null:
				continue
			var y0 := maxi(int(ch.heightmap[((z & 15) << 4) | (x & 15)]), low)
			if y0 >= top:
				continue
			_mm.set_instance_transform(n, Transform3D(Basis.from_scale(Vector3(1.0, float(top - y0), 1.0)), Vector3(x + 0.5, y0, z + 0.5)))
			_mm.set_instance_custom_data(n, Color(fposmod(sin(x * 12.9898 + z * 78.233) * 43758.5453, 1.0), 0.0, 0.0, 0.0))
			_starts[(dz + _radius) * side + dx + _radius] = y0
			n += 1
	_mm.visible_instance_count = n


## Number of precipitation columns drawn right now (used by the tests).
func drawn_columns() -> int:
	return _mm.visible_instance_count if _mmi.visible else 0


## Height where the precipitation drawn in column x, z starts, or -1 if none.
func column_start(x: int, z: int) -> int:
	var dx := x - _cell.x
	var dz := z - _cell.z
	if absi(dx) > _radius or absi(dz) > _radius or _starts.is_empty():
		return -1
	return _starts[(dz + _radius) * (2 * _radius + 1) + dx + _radius]


func _column_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# one quad; the shader turns it to face the camera
	var a := Vector3(-0.5, 0, 0)
	var b := Vector3(0.5, 0, 0)
	var up := Vector3(0, 1, 0)
	for v in [[a, Vector2(0, 1)], [b, Vector2(1, 1)], [b + up, Vector2(1, 0)], [a, Vector2(0, 1)], [b + up, Vector2(1, 0)], [a + up, Vector2(0, 0)]]:
		st.set_uv(v[1])
		st.add_vertex(v[0])
	var mesh := st.commit()
	# the quad turns in the shader, so its bounds must cover every direction
	mesh.custom_aabb = AABB(Vector3(-0.5, 0, -0.5), Vector3(1, 1, 1))
	return mesh


func _build_bolt(pos: Vector3) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var p := pos
	var r := RandomNumberGenerator.new()
	r.seed = hash(pos)
	for i in 14:
		var q := p + Vector3(r.randf_range(-1.6, 1.6), r.randf_range(4.0, 7.5), r.randf_range(-1.6, 1.6))
		var width := lerpf(0.45, 0.2, float(i) / 14.0)
		for side in [Vector3(width, 0, 0), Vector3(0, 0, width)]:
			for v in [p - side, p + side, q + side, p - side, q + side, q - side]:
				st.add_vertex(v)
		p = q
	_bolt.mesh = st.commit()
	_bolt_life = 0.35
	_bolt.visible = true
