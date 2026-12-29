extends Node
## Weather: rain, snow, thunderstorms, their effects on light, fire, crops and
## sound, the settings toggle, the /clima command, the cycle and save/load.
##   godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_weather.gd

var tree: SceneTree
var fails := 0
var finished := false
var s   # GameSession
var p: Player
var base: Vector3i


func check(cond: bool, what: String) -> void:
	print(("  PASS " if cond else "  FAIL ") + what)
	if not cond:
		fails += 1


func wait(sec: float) -> void:
	await tree.create_timer(sec).timeout


func wait_until(cond: Callable, timeout: float) -> bool:
	var t := 0.0
	while not cond.call() and t < timeout:
		await wait(0.1)
		t += 0.1
	return cond.call()


func B(n: String) -> int:
	return Registry.id_of(n)


## Sets the biome of the columns around the arena (what decides rain or snow).
func set_biome(biome: int, r: int = 20) -> void:
	for x in range(base.x - r, base.x + r + 1):
		for z in range(base.z - r, base.z + r + 1):
			var ch: Chunk = s.world.chunks.get(Vector2i(x >> 4, z >> 4))
			if ch:
				ch.biome[((z & 15) << 4) | (x & 15)] = biome


## Open grass floor high in the sky, nothing above it.
func arena(r: int) -> void:
	for x in range(base.x - r, base.x + r + 1):
		for z in range(base.z - r, base.z + r + 1):
			s.world.set_block(x, base.y - 1, z, B("grass"))
			for y in range(base.y, Voxel.HEIGHT):
				if s.world.get_block(x, y, z) != 0:
					s.world.set_block(x, y, z, 0)


func start_session(id: String) -> void:
	Game.world_meta = SaveManager.load_world_meta(id)
	SaveManager.set_current(id)
	Game.session_kind = "single"
	s = load("res://scenes/world/game.tscn").instantiate()
	tree.root.add_child(s)
	check(await wait_until(func(): return not s.loading, 60.0), "world loaded")
	p = s.player
	s.rules["mob_spawning"] = false
	s.rules["daylight_cycle"] = false


func run(t: SceneTree) -> int:
	tree = t
	RenderingServer.render_loop_enabled = false  # no GPU here; logic still runs
	Settings.data["render_distance"] = 4
	Settings.data["particles"] = 1.0
	Settings.data["weather_effects"] = true
	var id := Game.create_world({"name": "Teste Clima", "seed": "777", "mode": "survival", "difficulty": "normal"})
	await start_session(id)
	var w: Weather = s.weather
	check(w != null, "weather system created with the world")
	check(w.kind == Weather.CLEAR and w.intensity == 0.0, "a new world starts with clear skies")
	var msgs: Array = []
	s.message.connect(func(m): msgs.append(m))

	print("-- what falls where")
	var g = s.world.generator
	check(g.precipitation(OverworldGenerator.PLAINS, 60) == GeneratorBase.PRECIP_RAIN, "rain over plains")
	check(g.precipitation(OverworldGenerator.FOREST, 60) == GeneratorBase.PRECIP_RAIN, "rain over forests")
	check(g.precipitation(OverworldGenerator.SNOWY, 60) == GeneratorBase.PRECIP_SNOW, "snow over snowy plains")
	check(g.precipitation(OverworldGenerator.FROZEN_OCEAN, 48) == GeneratorBase.PRECIP_SNOW, "snow over frozen oceans")
	check(g.precipitation(OverworldGenerator.DESERT, 60) == GeneratorBase.PRECIP_NONE, "nothing falls over deserts")
	check(g.precipitation(OverworldGenerator.MOUNTAINS, Voxel.SEA_LEVEL + 60) == GeneratorBase.PRECIP_SNOW, "snow high up on mountains")

	# arena in the open, plains biome, noon
	base = Vector3i(floori(p.position.x), floori(p.position.y) + 8, floori(p.position.z))
	arena(16)
	set_biome(OverworldGenerator.PLAINS)
	p.position = Vector3(base) + Vector3(0.5, 0.05, 0.5)
	p.velocity = Vector3.ZERO
	s.sky.time_of_day = 0.25
	await wait(0.8)
	check(p.on_ground, "player on the open arena")
	var clear_daylight: float = s.sky.daylight
	var clear_sun: float = s.sky.sun.light_energy
	check(w.drawn_columns() == 0, "no precipitation drawn with clear skies")

	print("-- rain")
	check(Lang.unpack(s.run_command("/clima chuva")) == "Clima: chuva", "/clima chuva accepted")
	check(w.kind == Weather.RAIN, "command started the rain")
	check(msgs.has("Começou a chover."), "players are told it started raining")
	await wait(1.0)
	check(w.intensity > 0.05 and w.intensity < 0.5, "rain fades in instead of popping (%.2f after 1 s)" % w.intensity)
	w.intensity = 1.0
	await wait(0.6)
	check(s.sky.daylight < clear_daylight * 0.8, "rain darkens the day (%.2f -> %.2f)" % [clear_daylight, s.sky.daylight])
	check(s.sky.sun.light_energy < clear_sun * 0.3, "the sun is hidden behind the clouds (%.2f -> %.2f)" % [clear_sun, s.sky.sun.light_energy])
	var cols := w.drawn_columns()
	check(cols > 400, "rain drawn over the columns around the player (%d)" % cols)
	check(w.precip == GeneratorBase.PRECIP_RAIN and not w.covered, "the player is out in the rain")
	check(w.is_raining_on(p.position + Vector3(0, 1.6, 0)), "is_raining_on is true in the open")
	check(s.world.growth_boost > 1.0, "crops grow faster in the rain (x%.1f)" % s.world.growth_boost)
	check(await wait_until(func(): return Audio._weather_name == "amb_rain" and Audio._weather_level > 0.5, 2.0), "rain sound playing (%s %.2f)" % [Audio._weather_name, Audio._weather_level])
	p._fire_time = 6.0
	await wait(0.3)
	check(p._fire_time == 0.0, "rain puts out a burning player")

	print("-- under a roof")
	var roof_y := base.y + 3
	for x in range(base.x - 2, base.x + 3):
		for z in range(base.z - 2, base.z + 3):
			s.world.set_block(x, roof_y, z, B("oak_planks"))
	await wait(0.7)
	check(w.covered, "the roof is detected")
	check(not w.is_raining_on(p.position + Vector3(0, 1.6, 0)), "no rain under the roof")
	check(w.column_start(base.x + 1, base.z) == roof_y + 1, "rain over the roof stops on it (starts at y %d)" % w.column_start(base.x + 1, base.z))
	check(w.column_start(base.x + 4, base.z) == base.y, "rain next to the roof reaches the ground (y %d)" % w.column_start(base.x + 4, base.z))
	check(w.column_start(base.x, base.z) == -1, "nothing drawn in the camera's own column")
	check(Audio._weather_level < 0.6, "rain sounds muffled under the roof (%.2f)" % Audio._weather_level)
	p._fire_time = 6.0
	await wait(0.3)
	check(p._fire_time > 0.0, "a roof keeps the rain from putting out the fire")
	p._fire_time = 0.0
	for x in range(base.x - 2, base.x + 3):
		for z in range(base.z - 2, base.z + 3):
			s.world.set_block(x, roof_y, z, 0)

	print("-- creatures and rain")
	p.mode = "creative"   # the zombie wanders instead of attacking
	var zombie: Mob = s.entities.spawn_mob("zombie", Vector3(base) + Vector3(4.5, 0.1, 0.5))
	zombie.fire_time = 3.0
	await wait(1.0)
	check(zombie.fire_time == 0.0, "rain puts out a burning zombie")
	await wait(1.5)
	check(zombie.fire_time == 0.0 and not zombie.dead, "zombies do not burn in daylight while it rains")
	s.run_command("/clima limpo")
	w.intensity = 0.0
	check(await wait_until(func(): return zombie.fire_time > 0.0, 3.0), "but they do burn in the sun once it stops")
	s.entities.remove_entity(zombie)
	p.mode = "survival"
	s.run_command("/clima chuva")
	w.intensity = 1.0

	print("-- settings")
	Settings.set_v("weather_effects", false, false)
	await wait(0.2)
	check(w.drawn_columns() == 0, "'Chuva e neve' off hides the precipitation")
	Settings.set_v("weather_effects", true, false)
	await wait(0.7)
	check(w.drawn_columns() > 400, "and on again shows it")
	Settings.set_v("particles", 0.0, false)
	await wait(0.7)
	var low_cols := w.drawn_columns()
	check(low_cols > 50 and low_cols < cols / 2, "fewer columns with fewer particles (%d < %d)" % [low_cols, cols])
	Settings.set_v("particles", 1.0, false)

	print("-- snow and desert")
	set_biome(OverworldGenerator.SNOWY)
	await wait(0.7)
	check(w.precip == GeneratorBase.PRECIP_SNOW, "snow over a snowy biome")
	check(float(w._mat.get_shader_parameter("snow")) == 1.0, "the snow look is used")
	check(not w.is_raining_on(p.position + Vector3(0, 1.6, 0)), "snow does not count as rain for fire")
	check(await wait_until(func(): return Audio._weather_name == "amb_snow", 2.0), "snow wind sound")
	set_biome(OverworldGenerator.DESERT)
	await wait(0.7)
	check(w.precip == GeneratorBase.PRECIP_NONE and w.drawn_columns() == 0, "nothing falls over the desert")
	check(Audio._weather_level == 0.0, "no rain sound over the desert")
	check(s.sky.daylight < clear_daylight * 0.8, "the sky is still overcast over the desert")
	set_biome(OverworldGenerator.PLAINS)

	print("-- thunderstorm")
	check(Lang.unpack(s.run_command("/clima tempestade")) == "Clima: tempestade", "/clima tempestade accepted")
	w.intensity = 1.0
	w.storm = 1.0
	await wait(0.6)
	var storm_daylight: float = s.sky.daylight
	check(storm_daylight < clear_daylight * 0.6, "storms are darker than rain (%.2f)" % storm_daylight)
	var tries := 0
	while w.strikes == 0 and tries < 30:
		w._bolt_t = 0.0
		w.tick_server(0.01)
		tries += 1
	check(w.strikes > 0, "lightning strikes during storms (%d tries)" % tries)
	check(w.flash > 0.9 and w._bolt.visible, "the bolt and the flash show")
	await wait(0.1)
	check(s.sky.daylight > storm_daylight + 0.2, "the flash lights the sky up (%.2f)" % s.sky.daylight)
	await wait(1.0)
	check(w.flash == 0.0 and not w._bolt.visible, "the flash fades out")

	print("-- cycle")
	s.run_command("/clima limpo")
	check(w.kind == Weather.CLEAR and msgs.has("O tempo abriu."), "/clima limpo clears the sky")
	s.rules["weather_cycle"] = false
	w.time_left = 0.01
	w.tick_server(0.5)
	check(w.kind == Weather.CLEAR, "the weather does not change when the cycle rule is off")
	s.rules["weather_cycle"] = true
	w.tick_server(0.5)
	check(w.kind != Weather.CLEAR and w.time_left >= 180.0, "rain or storm comes when the clear spell ends (%s, %.0f s)" % [w.name_of(), w.time_left])
	w.time_left = 0.01
	w.tick_server(0.5)
	check(w.kind == Weather.CLEAR and w.time_left >= 420.0, "and clears up again later (%.0f s)" % w.time_left)
	w.set_kind(Weather.THUNDER, 100.0)
	w.set_kind(Weather.RAIN, 100.0)
	check(msgs.back() == "A tempestade passou.", "a storm turning into rain is announced as such")
	w.set_kind(Weather.CLEAR, 600.0)
	check(Lang.unpack(s.run_command("/clima")).begins_with("Clima atual: limpo"), "/clima alone tells the current weather")
	check(Lang.unpack(s.run_command("/clima chuva", "Visitante")).begins_with("Apenas o anfitrião"), "only the host can change the weather")

	print("-- save and load")
	s.run_command("/clima tempestade 250")
	s.save_game()
	var meta := SaveManager.load_world_meta(id)
	check(int(meta.get("weather", {}).get("kind", -1)) == Weather.THUNDER, "weather saved with the world")
	s.queue_free()
	await wait(0.5)
	await start_session(id)
	w = s.weather
	check(w.kind == Weather.THUNDER and w.time_left > 200.0 and w.time_left <= 250.0, "storm restored after loading (%.0f s left)" % w.time_left)
	check(w.intensity == 1.0, "a saved storm comes back at full strength")
	s.queue_free()
	await wait(0.3)
	SaveManager.delete_world(id)
	finished = true
	return fails
