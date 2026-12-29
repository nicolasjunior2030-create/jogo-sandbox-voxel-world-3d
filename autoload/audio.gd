extends Node
## Audio manager: positional SFX pool, 2D UI sounds, material-based step /
## dig / break / place sounds, creature voices, ambient loops with
## cross-fading and a context-aware music player (menu, day, night,
## dimensions, boss) with silence gaps between tracks.

const MANIFEST := "res://assets/audio/manifest.json"
const POOL_3D := 24
const POOL_2D := 8

const MUSIC_SETS := {
	"menu": ["menu_theme"],
	"day": ["day_meadow", "day_horizon"],
	"night": ["night_stars"],
	"volcanic": ["volcanic_depths"],
	"mystic": ["mystic_dream"],
	"boss": ["boss_battle"],
}

var streams: Dictionary = {}
var _pool3d: Array[AudioStreamPlayer3D] = []
var _pool2d: Array[AudioStreamPlayer] = []
var _i3 := 0
var _i2 := 0
var _ui: Array[AudioStreamPlayer] = []
var _iu := 0
var _music: AudioStreamPlayer
var _music_ctx := ""
var _music_gap := 3.0
var _music_fade := 0.0
var _amb: Array[AudioStreamPlayer] = []
var _amb_name: Array[String] = ["", ""]
var _amb_target := ""
var _amb_cur := 0
var _amb_level := 1.0
var _weather: AudioStreamPlayer        # rain / snow wind, layered over the ambience
var _weather_name := ""
var _weather_level := 0.0
var enabled := true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_load_manifest()
	for i in POOL_3D:
		var p := AudioStreamPlayer3D.new()
		p.bus = "SFX"
		p.unit_size = 6.0
		p.max_distance = 40.0
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		p.panning_strength = 0.8
		add_child(p)
		_pool3d.append(p)
	for i in POOL_2D:
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		add_child(p)
		_pool2d.append(p)
	for i in 3:
		var p := AudioStreamPlayer.new()
		p.bus = "UI"
		add_child(p)
		_ui.append(p)
	_music = AudioStreamPlayer.new()
	_music.bus = "Music"
	add_child(_music)
	_music.finished.connect(func(): _music_gap = randf_range(25.0, 70.0))
	for i in 2:
		var a := AudioStreamPlayer.new()
		a.bus = "Ambient"
		a.volume_db = -80.0
		add_child(a)
		_amb.append(a)
	_weather = AudioStreamPlayer.new()
	_weather.bus = "Ambient"
	_weather.volume_db = -80.0
	add_child(_weather)


func _load_manifest() -> void:
	if not FileAccess.file_exists(MANIFEST):
		Log.warn("audio manifest missing")
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
	if typeof(data) != TYPE_DICTIONARY:
		return
	var n := 0
	for kind in data:
		for name in data[kind]:
			var path: String = data[kind][name]["path"]
			var s = load(path)
			if s is AudioStream:
				if s is AudioStreamOggVorbis:
					(s as AudioStreamOggVorbis).loop = bool(data[kind][name].get("loop", false))
				streams[name] = s
				n += 1
	Log.info("audio: %d streams" % n)


func has(name: String) -> bool:
	return streams.has(name)


## Plays a sound. pos = Vector3 for positional audio, null for 2D.
func play(name: String, pos = null, vol_db := 0.0, pitch := 1.0, broadcast := true) -> void:
	if broadcast and pos != null and Net.active and Net.is_host:
		Net.broadcast_sound(name, pos, vol_db, pitch)
	if not enabled or not streams.has(name):
		return
	var st: AudioStream = streams[name]
	if pos == null:
		var p := _pool2d[_i2]
		_i2 = (_i2 + 1) % _pool2d.size()
		p.stream = st
		p.volume_db = vol_db
		p.pitch_scale = pitch * randf_range(0.96, 1.04)
		p.play()
		return
	var p3 := _free_3d()
	p3.stream = st
	p3.global_position = pos
	p3.volume_db = vol_db
	p3.pitch_scale = pitch * randf_range(0.92, 1.08)
	p3.play()


func _free_3d() -> AudioStreamPlayer3D:
	for k in _pool3d.size():
		var p := _pool3d[(_i3 + k) % _pool3d.size()]
		if not p.playing:
			_i3 = (_i3 + k + 1) % _pool3d.size()
			return p
	var p := _pool3d[_i3]
	_i3 = (_i3 + 1) % _pool3d.size()
	return p


func play_ui(name: String = "click") -> void:
	if not streams.has(name):
		return
	var p := _ui[_iu]
	_iu = (_iu + 1) % _ui.size()
	p.stream = streams[name]
	p.volume_db = -4.0
	p.play()


func _mat(material: String) -> String:
	return material if streams.has("step_" + material) else "stone"


func play_step(material: String, pos: Vector3, vol_db := -10.0) -> void:
	play("step_" + _mat(material), pos, vol_db)


func play_dig(material: String, pos: Vector3) -> void:
	play("dig_" + _mat(material), pos, -8.0)


func play_break(material: String, pos: Vector3) -> void:
	play("break_" + _mat(material), pos, -2.0)


func play_place(material: String, pos: Vector3) -> void:
	play("place_" + _mat(material), pos, -4.0)


func play_mob(sound: String, kind: String, pos: Vector3, pitch := 1.0) -> void:
	var name := "%s_%s" % [sound, kind]
	if not streams.has(name):
		if kind == "death":
			name = sound + "_hurt" if streams.has(sound + "_hurt") else "mob_death"
			pitch *= 0.8
		elif kind == "hurt":
			name = "mob_hurt"
		else:
			return
	play(name, pos, -3.0 if kind != "idle" else -7.0, pitch)


# ------------------------------------------------------------------ music & ambience
func set_music_context(ctx: String) -> void:
	if ctx == _music_ctx:
		return
	var prev := _music_ctx
	_music_ctx = ctx
	if ctx == "boss" or prev == "boss" or prev == "" or ctx == "menu" or prev == "menu":
		_music_fade = 1.0     # switch quickly
		_music_gap = 1.5
	else:
		_music_gap = maxf(_music_gap, 4.0) if not _music.playing else _music_gap


func set_ambient(name: String) -> void:
	_amb_target = name


func set_ambient_level(v: float) -> void:
	_amb_level = clampf(v, 0.0, 1.0)


## Weather loop ("amb_rain", "amb_snow" or "" for none) at a 0..1 level.
func set_weather_loop(name: String, level: float) -> void:
	_weather_level = clampf(level, 0.0, 1.0) if name != "" else 0.0
	if name != "" and name != _weather_name and streams.has(name):
		_weather_name = name
		_weather.stream = streams[name]
		_weather.volume_db = -60.0
		_weather.play()


func weather_loop() -> String:
	return _weather_name if _weather.playing else ""


func stop_all() -> void:
	_music.stop()
	for a in _amb:
		a.stop()
	_amb_name = ["", ""]
	_amb_target = ""
	_weather.stop()
	_weather_name = ""
	_weather_level = 0.0
	for p in _pool3d:
		p.stop()


func _process(delta: float) -> void:
	# music
	if _music_fade > 0.0:
		_music_fade -= delta
		_music.volume_db = linear_to_db(maxf(0.001, _music_fade))
		if _music_fade <= 0.0:
			_music.stop()
			_music.volume_db = 0.0
	elif not _music.playing and _music_ctx != "" and _music_ctx != "none":
		_music_gap -= delta
		if _music_gap <= 0.0:
			var set: Array = MUSIC_SETS.get(_music_ctx, [])
			if set.size() > 0:
				var name: String = set.pick_random()
				if streams.has(name):
					_music.stream = streams[name]
					_music.volume_db = 0.0
					_music.play()
			_music_gap = randf_range(25.0, 70.0)
	# weather layer: follows its level, stops once silent
	if _weather_name != "":
		var wv := (linear_to_db(_weather_level) - 9.0) if _weather_level > 0.002 else -60.0
		_weather.volume_db = move_toward(_weather.volume_db, wv, delta * 15.0)
		if _weather_level <= 0.002 and _weather.volume_db <= -59.0:
			_weather.stop()
			_weather_name = ""
	# ambience cross-fade between two players
	if _amb_target != _amb_name[_amb_cur]:
		var other := 1 - _amb_cur
		if _amb_target != "" and streams.has(_amb_target):
			_amb[other].stream = streams[_amb_target]
			_amb[other].volume_db = -40.0
			_amb[other].play()
			_amb_name[other] = _amb_target
		else:
			_amb_name[other] = ""
		_amb_cur = other
	for i in 2:
		var want := (linear_to_db(maxf(0.001, _amb_level)) - 6.0) if i == _amb_cur and _amb_name[i] != "" else -60.0
		_amb[i].volume_db = move_toward(_amb[i].volume_db, want, delta * 20.0)
		if i != _amb_cur and _amb[i].volume_db <= -59.0 and _amb[i].playing:
			_amb[i].stop()
