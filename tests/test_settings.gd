extends Node
## Every option of the settings screen must change something real: this test
## flips each one inside a running game and checks the effect. It also sends
## the keyboard shortcuts and the Android Back notification.
##   godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_settings.gd

var tree: SceneTree
var fails := 0
var finished := false
var s   # GameSession


func check(cond: bool, what: String) -> void:
	print(("  PASS " if cond else "  FAIL ") + what)
	if not cond:
		fails += 1


func wait(sec: float) -> void:
	await tree.create_timer(sec).timeout


func key(code: Key, pressed := true) -> void:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = pressed
	Input.parse_input_event(e)
	await tree.process_frame
	await tree.process_frame


func tap(code: Key) -> void:
	await key(code, true)
	await key(code, false)


## [opaque vertices, cutout vertices] of all loaded block meshes
func mesh_counts() -> Array:
	var c := [0, 0]
	for ch: Chunk in s.world.chunks.values():
		for mi in ch.sections:
			if mi == null:
				continue
			var m: ArrayMesh = mi.mesh
			for i in m.get_surface_count():
				var mat := m.surface_get_material(i)
				var n: int = m.surface_get_arrays(i)[Mesh.ARRAY_VERTEX].size()
				if mat == Registry.mat_opaque:
					c[0] += n
				elif mat == Registry.mat_cutout:
					c[1] += n
	return c


## mean luminance of a rendered frame (render loop is on only for the capture)
func frame_luma() -> float:
	RenderingServer.render_loop_enabled = true
	for i in 6:
		await tree.process_frame
	var img := tree.root.get_viewport().get_texture().get_image()
	RenderingServer.render_loop_enabled = false
	img.resize(64, 36)
	var sum := 0.0
	for y in 36:
		for x in 64:
			sum += img.get_pixel(x, y).get_luminance()
	return sum / (64.0 * 36.0)


func wait_meshed() -> void:
	var t := 0.0
	while t < 30.0:
		await wait(0.2)
		t += 0.2
		var busy := false
		for ch: Chunk in s.world.chunks.values():
			if ch.generated and ch.mesh_dirty != 0 and s.world._in_mesh_range(ch.key):
				busy = true
				break
		if not busy and s.world._pending_mesh.is_empty():
			return


func measure_fps(sec: float) -> float:
	var f0 := Engine.get_process_frames()
	var t0 := Time.get_ticks_usec()
	await wait(sec)
	return (Engine.get_process_frames() - f0) / ((Time.get_ticks_usec() - t0) / 1000000.0)


func run(t: SceneTree) -> int:
	tree = t
	# presets save to disk: keep the player's settings file intact
	var saved_cfg := FileAccess.get_file_as_bytes(Settings.PATH) if FileAccess.file_exists(Settings.PATH) else PackedByteArray()
	RenderingServer.render_loop_enabled = false  # no GPU here; logic still runs
	Settings.data["touch_controls"] = "on"
	Settings.data["render_distance"] = 3
	Settings.data["fancy_leaves"] = true
	Settings.data["shadows"] = true
	var id := Game.create_world({"name": "Teste Config", "seed": "777", "mode": "survival"})
	Game.world_meta = SaveManager.load_world_meta(id)
	SaveManager.set_current(id)
	Game.session_kind = "single"
	s = load("res://scenes/world/game.tscn").instantiate()
	tree.root.add_child(s)
	var tt := 0.0
	while s.loading and tt < 60.0:
		await wait(0.1)
		tt += 0.1
	check(not s.loading, "world loaded")
	var p: Player = s.player
	await wait_meshed()

	print("-- graphics")
	var before := mesh_counts()
	Settings.set_v("fancy_leaves", false, false)
	await wait_meshed()
	var after := mesh_counts()
	check(Mesher.fast_leaves and after[1] < before[1], "fancy_leaves off: cutout vertices %d -> %d, opaque %d -> %d" % [before[1], after[1], before[0], after[0]])
	check(after[0] + after[1] < before[0] + before[1], "fast leaves draw fewer vertices in total (%d -> %d)" % [before[0] + before[1], after[0] + after[1]])
	Settings.set_v("fancy_leaves", true, false)
	await wait_meshed()
	check(not Mesher.fast_leaves and mesh_counts()[1] == before[1], "fancy_leaves back on restores the meshes")

	var cow: Mob = s.entities.spawn_mob("cow", p.position + Vector3(2, 0.2, 0))
	cow.frozen_ai = true
	await wait(0.5)
	var sh: MeshInstance3D = cow.get_node_or_null("Shadow")
	check(sh != null and sh.visible, "shadows on: blob shadow under a mob")
	Settings.set_v("shadows", false, false)
	await wait(0.3)
	check(sh != null and not sh.visible, "shadows off: no blob shadow")
	Settings.set_v("shadows", true, false)

	Settings.set_v("fov", 90.0, false)
	check(is_equal_approx(p.camera.fov, 90.0), "fov applied to the camera")
	Settings.set_v("render_distance", 5, false)
	check(s.world.render_distance == 5, "render_distance applied to the world")
	Settings.set_v("render_distance", 3, false)
	Settings.set_v("resolution_scale", 0.6, false)
	check(is_equal_approx(tree.root.scaling_3d_scale, 0.6), "resolution_scale applied to the viewport")
	if DisplayServer.get_name() == "headless":
		print("  (skip) brightness: needs a real renderer (run under xvfb)")
	else:
		# brightness lifts dark areas: look at the ground at night
		s.run_command("/tempo noite")
		p.pitch = deg_to_rad(-50.0)
		await wait(0.5)
		Settings.set_v("brightness", 0.0, false)
		var l0 := await frame_luma()
		Settings.set_v("brightness", 1.0, false)
		var l1 := await frame_luma()
		check(l1 > l0 + 0.01, "brightness raises the picture luminance (%.3f -> %.3f)" % [l0, l1])
	Settings.set_v("brightness", 0.5, false)
	Settings.set_v("max_fps", 30, false)
	check(Engine.max_fps == 30, "max_fps applied")
	Settings.set_v("max_fps", 0, false)
	Settings.set_v("clouds", false, false)
	check(not s.sky.clouds.visible, "clouds off hides the cloud layer")
	Settings.set_v("clouds", true, false)
	check(s.sky.clouds.visible, "clouds on shows it again")
	Settings.set_v("fog", false, false)
	check(not s.sky.env.fog_enabled, "fog off in the overworld")
	Settings.set_v("fog", true, false)
	Settings.set_v("show_fps", true, false)
	await wait(0.1)
	check(s.ui.hud._fps.visible, "show_fps shows the counter")
	Settings.set_v("show_fps", false, false)
	Settings.set_v("show_objectives", true, false)
	await wait(0.1)
	check(s.ui.hud._objective.text != "", "objectives shown in survival")
	Settings.set_v("show_objectives", false, false)
	await wait(0.1)
	check(s.ui.hud._objective.text == "", "show_objectives off hides them")
	Settings.set_v("graphics_preset", "low", false)
	Settings.apply_preset("low")
	check(int(Settings.get_v("render_distance", 0)) == 4 and not bool(Settings.get_v("clouds", true)), "low preset sets its values")
	Settings.set_v("fov", 80.0, false)
	check(Settings.get_v("graphics_preset", "") == "low", "fov is not part of the preset")
	Settings.set_v("render_distance", 7, false)
	check(Settings.get_v("graphics_preset", "") == "custom", "changing a preset value turns it into 'custom'")
	Settings.set_v("render_distance", 3, false)

	print("-- battery saver")
	Settings.set_v("max_fps", 60, false)
	Settings.set_v("resolution_scale", 1.0, false)
	await wait(0.5)
	var fps_off := await measure_fps(1.5)
	check(fps_off > 50.0, "saver off: the game runs at the chosen 60 FPS (%.1f)" % fps_off)
	Settings.set_v("render_distance", 5, false)
	var preset_before: String = Settings.get_v("graphics_preset", "")
	Settings.set_v("battery_saver", true, false)
	check(Engine.max_fps == 30, "saver on: frame cap 30")
	var fps_on := await measure_fps(1.5)
	check(fps_on > 25.0 and fps_on < 32.0, "and the game really runs at about 30 FPS (%.1f)" % fps_on)
	check(is_equal_approx(tree.root.scaling_3d_scale, 0.75), "3D resolution limited to 75%")
	check(s.world.render_distance == 4, "render distance limited to 4 chunks")
	check(float(Settings.eff("particles")) <= 0.4 and int(Settings.eff("max_entities")) <= 24, "fewer particles and creatures")
	check(int(Settings.get_v("render_distance")) == 5 and is_equal_approx(float(Settings.get_v("resolution_scale")), 1.0)
		and Settings.get_v("graphics_preset", "") == preset_before, "the player's own choices are kept")
	Settings._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	var fps_bg := await measure_fps(1.5)
	check(Engine.max_fps == Settings.BACKGROUND_FPS and fps_bg < 22.0, "in the background: %d FPS (%.1f)" % [Settings.BACKGROUND_FPS, fps_bg])
	Settings._notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	check(Engine.max_fps == 30, "back in front: 30 FPS again")
	Settings.set_v("max_fps", 24, false)
	check(Engine.max_fps == 24, "a lower chosen cap is kept")
	Settings.set_v("max_fps", 60, false)
	Settings.set_v("battery_saver", false, false)
	check(Engine.max_fps == 60 and is_equal_approx(tree.root.scaling_3d_scale, 1.0) and s.world.render_distance == 5,
		"saver off: everything back to the player's choices")
	Settings._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(Engine.max_fps == 60, "with the saver off, the background does not slow the game")
	Settings._notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	Settings.set_v("render_distance", 3, false)
	Settings.set_v("max_fps", 0, false)

	print("-- audio")
	Settings.set_v("vol_music", 0.25, false)
	var mi := AudioServer.get_bus_index("Music")
	check(mi >= 0 and absf(AudioServer.get_bus_volume_db(mi) - linear_to_db(0.25)) < 0.01, "music volume applied to its bus")

	print("-- controls")
	Settings.set_v("button_scale", 1.4, false)
	await wait(0.1)
	check(is_equal_approx(s.ui.touch._scale(), 1.4), "button_scale used by touch controls")
	Settings.set_v("touch_controls", "off", false)
	await wait(0.1)
	check(not s.ui.touch.visible, "touch controls hidden when 'off'")
	Settings.set_v("touch_controls", "on", false)
	await wait(0.1)
	check(s.ui.touch.visible, "touch controls visible when 'on'")
	Settings.set_v("day_length", 600.0, false)
	check(is_equal_approx(s.sky.day_length, 600.0), "day_length applied to the sky")

	print("-- keyboard and back button")
	Settings.data["touch_controls"] = "off"
	await tap(KEY_F3)
	check(s.ui.hud.debug_visible, "F3 shows the debug overlay")
	await wait(0.3)
	check(s.ui.hud._debug.text.contains("XYZ") or s.ui.hud._debug.text.length() > 20, "debug overlay has text")
	await tap(KEY_F3)
	check(not s.ui.hud.debug_visible, "F3 hides it again")
	var meta_path: String = SaveManager.world_dir(id) + "/world.json"
	var mt := FileAccess.get_modified_time(meta_path)
	await wait(1.1)
	await tap(KEY_F5)
	check(FileAccess.get_modified_time(meta_path) > mt, "F5 saves the world")
	await tap(KEY_E)
	check(s.ui.inventory.visible, "E opens the inventory")
	await tap(KEY_ESCAPE)
	check(not s.ui.inventory.visible, "Esc closes it")
	s.ui.propagate_notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	check(s.ui._pause.visible, "Android Back opens the pause menu")
	s.ui.propagate_notification(NOTIFICATION_WM_GO_BACK_REQUEST)
	check(not s.ui._pause.visible, "Back again resumes the game")
	check(not tree.quit_on_go_back, "the app does not quit on Back")
	await tap(KEY_T)
	check(s.ui.chat_open, "T opens the chat")
	await tap(KEY_ESCAPE)
	check(not s.ui.chat_open, "Esc closes the chat")

	print("-- touch sensitivity of older settings files")
	var data_before: Dictionary = Settings.data.duplicate(true)
	for case in [[1, 0.35, Settings.TOUCH_SENSITIVITY, "an old file with the old default gets the new one"],
			[1, 0.5, 0.5, "an old file with a value the player chose keeps it"],
			[2, 0.35, 0.35, "a current file keeps 0.35 if the player chose it"]]:
		var cf := ConfigFile.new()
		cf.set_value("settings", "touch_sensitivity", case[1])
		if case[0] >= 2:
			cf.set_value("settings", "settings_version", case[0])
		cf.save(Settings.PATH)
		Settings.load_settings()
		check(is_equal_approx(float(Settings.data["touch_sensitivity"]), case[2]) and int(Settings.data["settings_version"]) == Settings.SETTINGS_VERSION,
			"%s (%.2f)" % [case[3], float(Settings.data["touch_sensitivity"])])
		Settings.data = data_before.duplicate(true)

	if saved_cfg.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	else:
		FileAccess.open(Settings.PATH, FileAccess.WRITE).store_buffer(saved_cfg)
	Settings.load_settings()
	s.world.shutdown()
	s.queue_free()
	await wait(0.3)
	SaveManager.delete_world(id)
	finished = true
	return fails
