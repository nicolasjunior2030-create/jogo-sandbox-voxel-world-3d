extends Node
## User settings (graphics, controls, audio) persisted in user://settings.cfg,
## plus runtime input-map setup for keyboard, mouse and gamepad.

signal changed
signal language_changed

const PATH := "user://settings.cfg"

## Battery saver ("Economia de bateria"): limits laid over the chosen
## settings. The chosen values stay as they are and come back when it is off.
const SAVER := {"max_fps": 30, "render_distance": 4, "resolution_scale": 0.75, "particles": 0.4, "max_entities": 24}
## Frame cap with the battery saver on while the game window is in the
## background (desktop and browser; Android stops drawing by itself).
## 20 FPS keeps the world running at full speed: the game steps in at most
## 0.05 s at a time.
const BACKGROUND_FPS := 20

const PRESETS := {
	"low": {"render_distance": 4, "resolution_scale": 0.7, "clouds": false, "particles": 0.4, "fancy_leaves": false, "fog": true, "max_entities": 20, "shadows": false},
	"medium": {"render_distance": 6, "resolution_scale": 0.85, "clouds": true, "particles": 0.7, "fancy_leaves": true, "fog": true, "max_entities": 32, "shadows": true},
	"high": {"render_distance": 9, "resolution_scale": 1.0, "clouds": true, "particles": 1.0, "fancy_leaves": true, "fog": true, "max_entities": 48, "shadows": true},
}

## Degrees the camera turns per base unit of finger travel (landscape). Was
## 0.35 in settings version 1, which turned about 37° per centimetre.
const TOUCH_SENSITIVITY := 0.16
const SETTINGS_VERSION := 2

var data := {
	"graphics_preset": "medium",
	"render_distance": 6,
	"resolution_scale": 0.85,
	"clouds": true,
	"weather_effects": true,
	"placement_preview": true,
	"particles": 0.7,
	"fancy_leaves": true,
	"fog": true,
	"shadows": true,
	"max_entities": 32,
	"fov": 75.0,
	"max_fps": 60,
	"vsync": true,
	"brightness": 0.5,
	"view_bobbing": true,
	"show_fps": false,
	"sensitivity": 0.25,
	"touch_sensitivity": TOUCH_SENSITIVITY,
	"invert_y": false,
	"button_scale": 1.0,
	"button_opacity": 0.6,
	"left_handed": false,
	"touch_controls": "auto",
	"vol_master": 0.9,
	"vol_music": 0.5,
	"vol_sfx": 0.9,
	"vol_ambient": 0.6,
	"vol_ui": 0.8,
	"player_name": "",
	"last_server": "127.0.0.1",
	"day_length": 1200.0,
	"autosave_minutes": 2.0,
	"touch_layout": {},
	"show_objectives": true,
	"auto_jump": true,
	"language": "pt_BR",
	"battery_saver": false,
	"settings_version": SETTINGS_VERSION,
}

var _focused := true


func _ready() -> void:
	load_settings()
	if str(data["player_name"]) == "":
		data["player_name"] = "Jogador%d" % (randi() % 9000 + 1000)
	var web_mobile := OS.has_feature("web_android") or OS.has_feature("web_ios")
	if (OS.has_feature("mobile") or web_mobile) and not FileAccess.file_exists(PATH):
		apply_preset("low")
	_setup_input()
	_setup_audio_buses()
	apply()


func get_v(key: String, default: Variant = null) -> Variant:
	return data.get(key, default)


## The value the game should use: the chosen one, limited by the battery
## saver when it is on. Settings screens show get_v (what the player chose).
func eff(key: String, default: Variant = null) -> Variant:
	var v: Variant = data.get(key, default)
	if not bool(data.get("battery_saver", false)) or not SAVER.has(key):
		return v
	var cap: Variant = SAVER[key]
	if key == "max_fps":
		return cap if int(v) <= 0 else mini(int(v), int(cap))
	if typeof(cap) == TYPE_INT:
		return mini(int(v), int(cap))
	return minf(float(v), float(cap))


## The frame cap in use right now (0 = none).
func frame_cap() -> int:
	var fps := int(eff("max_fps", 0))
	if not _focused and bool(data.get("battery_saver", false)):
		fps = BACKGROUND_FPS if fps <= 0 else mini(fps, BACKGROUND_FPS)
	return fps


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		var focused := what == NOTIFICATION_APPLICATION_FOCUS_IN
		if focused != _focused:
			_focused = focused
			Engine.max_fps = frame_cap()


func set_v(key: String, value: Variant, save := true) -> void:
	var old_language: String = data["language"]
	data[key] = value
	if PRESETS["medium"].has(key) and key != "graphics_preset":
		data["graphics_preset"] = _matching_preset()
	if save:
		save_settings()
	apply()
	changed.emit()
	if data["language"] != old_language:
		language_changed.emit()


func apply_preset(name: String) -> void:
	if not PRESETS.has(name):
		return
	for k in PRESETS[name]:
		data[k] = PRESETS[name][k]
	data["graphics_preset"] = name
	save_settings()
	apply()
	changed.emit()


func _matching_preset() -> String:
	for name in PRESETS:
		var ok := true
		for k in PRESETS[name]:
			if data.get(k) != PRESETS[name][k]:
				ok = false
				break
		if ok:
			return name
	return "custom"


func load_settings() -> void:
	var cf := ConfigFile.new()
	if cf.load(PATH) != OK:
		return
	for k in data.keys():
		if cf.has_section_key("settings", k):
			var v = cf.get_value("settings", k)
			if typeof(v) == typeof(data[k]) or (typeof(data[k]) == TYPE_FLOAT and typeof(v) == TYPE_INT):
				data[k] = v
	if int(cf.get_value("settings", "settings_version", 1)) < 2:
		# version 1 turned the camera far too fast on touch screens: a player
		# who never moved that slider gets the new default
		if is_equal_approx(float(data["touch_sensitivity"]), 0.35):
			data["touch_sensitivity"] = TOUCH_SENSITIVITY
		data["settings_version"] = SETTINGS_VERSION


func save_settings() -> void:
	var cf := ConfigFile.new()
	for k in data:
		cf.set_value("settings", k, data[k])
	var err := cf.save(PATH + ".tmp")
	if err == OK:
		if FileAccess.file_exists(PATH):
			DirAccess.remove_absolute(PATH)
		DirAccess.rename_absolute(PATH + ".tmp", PATH)


func use_touch_controls() -> bool:
	var m: String = data["touch_controls"]
	if m == "on":
		return true
	if m == "off":
		return false
	return OS.has_feature("mobile") or DisplayServer.is_touchscreen_available()


func apply() -> void:
	if Lang.current != str(data["language"]) or TranslationServer.get_locale() != Lang.current:
		Lang.apply(str(data["language"]))
	Engine.max_fps = frame_cap()
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if data["vsync"] else DisplayServer.VSYNC_DISABLED)
	var vp := get_tree().root if get_tree() else null
	if vp:
		vp.scaling_3d_scale = clampf(float(eff("resolution_scale")), 0.4, 1.0)
		vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	RenderingServer.global_shader_parameter_set("brightness", float(data["brightness"]))
	for bus in ["Music", "SFX", "Ambient", "UI"]:
		var idx := AudioServer.get_bus_index(bus)
		if idx >= 0:
			AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(0.0001, float(data["vol_" + bus.to_lower()]))))
	var mi := AudioServer.get_bus_index("Master")
	AudioServer.set_bus_volume_db(mi, linear_to_db(maxf(0.0001, float(data["vol_master"]))))


func _setup_audio_buses() -> void:
	for bus in ["Music", "SFX", "Ambient", "UI"]:
		if AudioServer.get_bus_index(bus) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, bus)
			AudioServer.set_bus_send(i, "Master")


# ------------------------------------------------------------------ input map
func _key(action: String, keys: Array) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
	for k in keys:
		var ev := InputEventKey.new()
		ev.physical_keycode = k
		InputMap.action_add_event(action, ev)


func _mouse(action: String, button: int) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)


func _joy_button(action: String, button: int) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
	var ev := InputEventJoypadButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)


func _joy_axis(action: String, axis: int, value: float) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action, 0.2)
	var ev := InputEventJoypadMotion.new()
	ev.axis = axis
	ev.axis_value = value
	InputMap.action_add_event(action, ev)


func _setup_input() -> void:
	_key("move_forward", [KEY_W, KEY_UP])
	_key("move_back", [KEY_S, KEY_DOWN])
	_key("move_left", [KEY_A, KEY_LEFT])
	_key("move_right", [KEY_D, KEY_RIGHT])
	_key("jump", [KEY_SPACE])
	_key("sneak", [KEY_SHIFT])
	_key("sprint", [KEY_CTRL])
	_key("inventory", [KEY_E, KEY_I])
	_key("drop", [KEY_Q])
	_key("chat", [KEY_T, KEY_ENTER])
	_key("command", [KEY_SLASH])
	_key("pause", [KEY_ESCAPE, KEY_P])
	_key("debug", [KEY_F3])
	_key("player_list", [KEY_TAB])
	_key("screenshot", [KEY_F2])
	_key("quicksave", [KEY_F5])
	_mouse("attack", MOUSE_BUTTON_LEFT)
	_mouse("use", MOUSE_BUTTON_RIGHT)
	_mouse("pick_block", MOUSE_BUTTON_MIDDLE)
	for i in 9:
		_key("hotbar_%d" % (i + 1), [KEY_1 + i])
	# gamepad
	_joy_axis("move_forward", JOY_AXIS_LEFT_Y, -1.0)
	_joy_axis("move_back", JOY_AXIS_LEFT_Y, 1.0)
	_joy_axis("move_left", JOY_AXIS_LEFT_X, -1.0)
	_joy_axis("move_right", JOY_AXIS_LEFT_X, 1.0)
	_joy_axis("look_left", JOY_AXIS_RIGHT_X, -1.0)
	_joy_axis("look_right", JOY_AXIS_RIGHT_X, 1.0)
	_joy_axis("look_up", JOY_AXIS_RIGHT_Y, -1.0)
	_joy_axis("look_down", JOY_AXIS_RIGHT_Y, 1.0)
	_joy_axis("attack", JOY_AXIS_TRIGGER_RIGHT, 1.0)
	_joy_axis("use", JOY_AXIS_TRIGGER_LEFT, 1.0)
	_joy_button("jump", JOY_BUTTON_A)
	_joy_button("sneak", JOY_BUTTON_B)
	_joy_button("inventory", JOY_BUTTON_Y)
	_joy_button("drop", JOY_BUTTON_X)
	_joy_button("sprint", JOY_BUTTON_LEFT_STICK)
	_joy_button("pause", JOY_BUTTON_START)
	_joy_button("hotbar_next", JOY_BUTTON_RIGHT_SHOULDER)
	_joy_button("hotbar_prev", JOY_BUTTON_LEFT_SHOULDER)
	if not InputMap.has_action("hotbar_next"):
		InputMap.add_action("hotbar_next")
	if not InputMap.has_action("hotbar_prev"):
		InputMap.add_action("hotbar_prev")
