extends Node
## Screenshots of the weather: rain, thunderstorm with lightning, snow and night
## rain. Output: user://test_shots/weather_*.png
##   xvfb-run -a godot --path . --rendering-driver opengl3 --fixed-fps 60 res://tests/runner.tscn -- --test=res://tests/visual_weather.gd

var tree: SceneTree
var s
var finished := false


func wait(sec: float) -> void:
	await tree.create_timer(sec).timeout


func shot(name: String) -> void:
	RenderingServer.render_loop_enabled = true
	for i in 6:
		await tree.process_frame
	var img := tree.root.get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("user://test_shots")
	img.save_png("user://test_shots/weather_%s.png" % name)
	print("shot ", name)
	RenderingServer.render_loop_enabled = false


func set_biome(c: Vector3, biome: int) -> void:
	for x in range(floori(c.x) - 40, floori(c.x) + 41):
		for z in range(floori(c.z) - 40, floori(c.z) + 41):
			var ch: Chunk = s.world.chunks.get(Vector2i(x >> 4, z >> 4))
			if ch:
				ch.biome[((z & 15) << 4) | (x & 15)] = biome


func run(t: SceneTree) -> int:
	tree = t
	RenderingServer.render_loop_enabled = false
	Settings.data["render_distance"] = 5
	Settings.data["particles"] = 1.0
	var id := Game.create_world({"name": "Visual Clima", "seed": "12345", "mode": "creative"})
	Game.world_meta = SaveManager.load_world_meta(id)
	Game.session_kind = "single"
	s = load("res://scenes/world/game.tscn").instantiate()
	tree.root.add_child(s)
	while s.loading:
		await wait(0.1)
	s.rules["daylight_cycle"] = false
	s.rules["mob_spawning"] = false
	var p: Player = s.player
	# small platform above the ground, open view of the landscape
	var px := floori(p.position.x)
	var pz := floori(p.position.z)
	var py: int = s.world.surface_y(px, pz) + 9
	for x in range(px - 1, px + 2):
		for z in range(pz - 1, pz + 2):
			s.world.set_block(x, py - 1, z, Registry.id_of("glass"))
	p.position = Vector3(px + 0.5, py, pz + 0.5)
	p.velocity = Vector3.ZERO
	p.pitch = deg_to_rad(-14)
	var w: Weather = s.weather
	s.sky.time_of_day = 0.22
	set_biome(p.position, OverworldGenerator.PLAINS)
	await wait(1.0)
	await shot("clear")
	s.run_command("/clima chuva")
	w.intensity = 1.0
	await wait(1.0)
	await shot("rain")
	s.run_command("/clima tempestade")
	w.storm = 1.0
	await wait(0.6)
	await shot("storm")
	var fwd := -p.camera.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized()
	var bolt := p.position + fwd * 34.0 + fwd.cross(Vector3.UP) * 8.0
	bolt.y = s.world.surface_y(floori(bolt.x), floori(bolt.z))
	w.strike(bolt)
	await wait(0.05)
	await shot("lightning")
	s.run_command("/clima chuva")
	set_biome(p.position, OverworldGenerator.SNOWY)
	await wait(1.5)
	await shot("snow")
	set_biome(p.position, OverworldGenerator.PLAINS)
	s.sky.time_of_day = 0.62
	await wait(1.0)
	await shot("night_rain")
	SaveManager.delete_world(id)
	finished = true
	return 0
