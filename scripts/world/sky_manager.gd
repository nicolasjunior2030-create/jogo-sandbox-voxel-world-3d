class_name SkyManager
extends Node3D
## Day/night cycle: sun & moon, sky gradient, stars, clouds, fog and the
## global light parameters read by the block shaders. Also applies the
## per-dimension atmosphere and the underwater/lava camera effects.

signal day_phase_changed(phase: String)

var time_of_day := 0.05        # 0 sunrise, 0.25 noon, 0.5 sunset, 0.75 midnight
var day_length := 1200.0       # seconds per full day
var day_count := 0
var paused := false
var dimension := Voxel.DIM_OVERWORLD
var profile: Dictionary = {}
var daylight := 1.0
var underwater := 0            # 0 none, 1 water, 2 lava
var weather := 0.0             # 0..1 overcast amount (set by Weather)
var storm := 0.0               # 0..1 extra thunderstorm darkness
var flash := 0.0               # 0..1 lightning flash

var env: Environment
var world_env: WorldEnvironment
var sky_mat: ShaderMaterial
var sun: DirectionalLight3D
var clouds: MeshInstance3D
var cloud_mat: ShaderMaterial
var camera: Camera3D
var _phase := ""
var _fog_base := 0.012

# keyframes: [time, zenith, horizon, daylight]
const KEYS := [
	[0.00, Color(0.38, 0.52, 0.85), Color(0.98, 0.62, 0.38), 0.75],
	[0.06, Color(0.32, 0.55, 0.95), Color(0.72, 0.82, 1.0), 1.0],
	[0.25, Color(0.28, 0.52, 0.98), Color(0.68, 0.82, 1.0), 1.0],
	[0.44, Color(0.32, 0.52, 0.92), Color(0.75, 0.80, 0.95), 1.0],
	[0.50, Color(0.30, 0.35, 0.65), Color(0.98, 0.55, 0.30), 0.7],
	[0.56, Color(0.05, 0.06, 0.16), Color(0.15, 0.13, 0.25), 0.44],
	[0.75, Color(0.01, 0.015, 0.05), Color(0.04, 0.05, 0.10), 0.42],
	[0.94, Color(0.05, 0.06, 0.16), Color(0.18, 0.15, 0.28), 0.44],
	[1.00, Color(0.38, 0.52, 0.85), Color(0.98, 0.62, 0.38), 0.75],
]


func _ready() -> void:
	env = Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky_mat = ShaderMaterial.new()
	sky_mat.shader = load("res://shaders/sky.gdshader")
	sky.sky_material = sky_mat
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.6, 0.6)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_curve = 1.6
	env.fog_density = 1.0
	env.fog_sky_affect = 0.0
	env.fog_aerial_perspective = 0.0
	world_env = WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)
	sun = DirectionalLight3D.new()
	sun.shadow_enabled = false
	sun.light_energy = 1.0
	add_child(sun)
	# cloud layer
	clouds = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(720, 720)
	clouds.mesh = pm
	cloud_mat = ShaderMaterial.new()
	cloud_mat.shader = load("res://shaders/clouds.gdshader")
	clouds.material_override = cloud_mat
	clouds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(clouds)
	day_length = float(Settings.get_v("day_length", 1200.0))
	Settings.changed.connect(_apply_settings)
	_apply_settings()
	_update(0.0)


func _apply_settings() -> void:
	clouds.visible = bool(Settings.get_v("clouds", true)) and dimension == Voxel.DIM_OVERWORLD
	env.fog_enabled = bool(Settings.get_v("fog", true)) or dimension != Voxel.DIM_OVERWORLD
	var rd := float(Settings.get_v("render_distance", 6))
	_fog_base = rd * 16.0


func set_dimension(dim: String, prof: Dictionary) -> void:
	dimension = dim
	profile = prof
	sky_mat.set_shader_parameter("dimension_mode", float(prof.get("dimension_mode", 0.0)))
	_apply_settings()
	_update(0.0)


func is_night() -> bool:
	return dimension == Voxel.DIM_OVERWORLD and time_of_day > 0.53 and time_of_day < 0.97


func clock_string() -> String:
	var hours := fmod(time_of_day * 24.0 + 6.0, 24.0)
	return "%02d:%02d" % [int(hours), int(fmod(hours, 1.0) * 60.0)]


func _process(delta: float) -> void:
	if not paused and dimension == Voxel.DIM_OVERWORLD:
		time_of_day += delta / day_length
		if time_of_day >= 1.0:
			time_of_day -= 1.0
			day_count += 1
	_update(delta)


func _sample_keys(t: float) -> Array:
	for i in range(KEYS.size() - 1):
		var a: Array = KEYS[i]
		var b: Array = KEYS[i + 1]
		if t >= a[0] and t <= b[0]:
			var k := (t - float(a[0])) / maxf(0.0001, float(b[0]) - float(a[0]))
			k = k * k * (3.0 - 2.0 * k)
			return [(a[1] as Color).lerp(b[1], k), (a[2] as Color).lerp(b[2], k), lerpf(a[3], b[3], k)]
	return [KEYS[0][1], KEYS[0][2], KEYS[0][3]]


func _update(_delta: float) -> void:
	var zen: Color
	var hor: Color
	var sky_light := Color(1, 1, 1)
	if dimension == Voxel.DIM_OVERWORLD:
		var s := _sample_keys(time_of_day)
		zen = s[0]
		hor = s[1]
		daylight = s[2]
		var ang := time_of_day * TAU
		var sun_dir := Vector3(cos(ang), sin(ang), 0.25).normalized()
		sky_mat.set_shader_parameter("sun_dir", sun_dir)
		sun.look_at_from_position(Vector3.ZERO, -sun_dir, Vector3(0, 0, 1) if absf(sun_dir.y) > 0.99 else Vector3.UP)
		sun.light_energy = clampf(sun_dir.y * 2.0, 0.0, 1.0)
		var night := clampf((0.62 - daylight) / 0.18, 0.0, 1.0)
		sky_mat.set_shader_parameter("star_amount", night * (1.0 - weather))
		var sunset := clampf(1.0 - absf(sun_dir.y) * 5.0, 0.0, 1.0) * (1.0 - weather * 0.8)
		sky_mat.set_shader_parameter("sunset_amount", sunset)
		sky_light = Color(1.0, 1.0, 1.0).lerp(Color(1.0, 0.75, 0.6), sunset * 0.6).lerp(Color(0.55, 0.6, 0.9), night * 0.8)
		var cc := Color(1, 1, 1).lerp(Color(1.0, 0.7, 0.55), sunset * 0.7).lerp(Color(0.12, 0.13, 0.2), night)
		if weather > 0.0 or flash > 0.0:
			# overcast: grey sky and clouds, less light and stars hidden; lightning lights it all up
			var grey := Color(0.46, 0.49, 0.54) * clampf(daylight, 0.1, 1.0) * (1.0 - 0.35 * storm)
			zen = zen.lerp(grey, weather * 0.85)
			hor = hor.lerp(grey * 1.12, weather * 0.8)
			cc = cc.lerp(cc * Color(0.5, 0.52, 0.56), weather)
			daylight *= 1.0 - weather * (0.3 + 0.25 * storm)
			sun.light_energy *= 1.0 - weather * 0.85
			sky_light = sky_light.lerp(Color(0.8, 0.84, 0.9), weather * 0.6)
			if flash > 0.0:
				daylight = lerpf(daylight, 1.0, flash * 0.8)
				zen = zen.lerp(Color(0.78, 0.82, 0.95), flash * 0.6)
				hor = hor.lerp(Color(0.85, 0.88, 1.0), flash * 0.6)
		cloud_mat.set_shader_parameter("coverage", lerpf(0.55, 0.85, weather))
		sky_mat.set_shader_parameter("cloud_amount", lerpf(0.5, 0.95, weather))
		cloud_mat.set_shader_parameter("cloud_color", cc)
		sky_mat.set_shader_parameter("cloud_color", cc)
		var phase := "night" if night > 0.5 else ("dusk" if sunset > 0.5 and time_of_day > 0.3 else ("dawn" if sunset > 0.5 else "day"))
		if phase != _phase:
			_phase = phase
			day_phase_changed.emit(phase)
	else:
		zen = profile.get("sky_top", Color(0.1, 0.05, 0.05))
		hor = profile.get("sky_horizon", Color(0.4, 0.15, 0.08))
		daylight = float(profile.get("ambient", 0.55))
		sky_mat.set_shader_parameter("star_amount", 0.0)
		sky_mat.set_shader_parameter("sunset_amount", 0.0)
		sky_light = hor.lerp(Color(1, 1, 1), 0.6)
		sun.light_energy = 0.3
	sky_mat.set_shader_parameter("zenith_color", zen)
	sky_mat.set_shader_parameter("horizon_color", hor)
	var fog_col: Color = profile.get("fog_color", hor) if dimension != Voxel.DIM_OVERWORLD else hor
	# depth fog: ends just before the render distance edge
	var fog_end := _fog_base * 0.92 / float(profile.get("fog_density", 1.0))
	if dimension == Voxel.DIM_OVERWORLD:
		fog_end *= 1.0 - weather * 0.35
	var fog_begin := fog_end * 0.45
	if underwater == 1:
		fog_col = Color(0.08, 0.2, 0.45)
		fog_begin = 0.0
		fog_end = 22.0
	elif underwater == 2:
		fog_col = Color(0.8, 0.3, 0.05)
		fog_begin = 0.0
		fog_end = 3.0
	env.fog_light_color = fog_col
	env.fog_depth_begin = fog_begin
	env.fog_depth_end = fog_end
	RenderingServer.global_shader_parameter_set("daylight", daylight)
	var af: Color = profile.get("ambient_floor", Color(0, 0, 0))
	RenderingServer.global_shader_parameter_set("ambient_floor", Vector3(af.r, af.g, af.b))
	RenderingServer.global_shader_parameter_set("sky_light_color", Vector3(sky_light.r, sky_light.g, sky_light.b))
	if camera and is_instance_valid(camera):
		var cp := camera.global_position
		clouds.global_position = Vector3(snappedf(cp.x, 12.0), 118.0, snappedf(cp.z, 12.0))
		cloud_mat.set_shader_parameter("offset", Vector2(time_of_day * day_length * 0.6, 0.0))
