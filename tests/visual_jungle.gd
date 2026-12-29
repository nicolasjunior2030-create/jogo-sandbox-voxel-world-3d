extends Node
## Screenshots of the jungle (canopy and floor), the jungle temple (outside,
## inside, cellar) and an abandoned mineshaft corridor, all from seed 12345.
## Output: user://test_shots/jungle_*.png
##   xvfb-run -a godot --path . --rendering-driver opengl3 --fixed-fps 60 res://tests/runner.tscn -- --test=res://tests/visual_jungle.gd

var tree: SceneTree
var s
var p: Player
var finished := false


func wait(sec: float) -> void:
	await tree.create_timer(sec).timeout


func shot(name: String) -> void:
	RenderingServer.render_loop_enabled = true
	for i in 6:
		await tree.process_frame
	var img := tree.root.get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("user://test_shots")
	img.save_png("user://test_shots/jungle_%s.png" % name)
	print("shot ", name)
	RenderingServer.render_loop_enabled = false


## Puts the player at pos looking at target, once the chunks there are ready.
## With above_ground, a camera that would sit inside the terrain is lifted out.
func view(pos: Vector3, target: Vector3, above_ground := false) -> void:
	p.flying = true
	p.position = pos
	p.velocity = Vector3.ZERO
	var d := (target - (pos + Vector3(0, 1.6, 0))).normalized()
	p.yaw = atan2(-d.x, -d.z)
	p.pitch = asin(clampf(d.y, -1.0, 1.0))
	var t := 0.0
	while t < 30.0:
		var ready := true
		for dz in range(-3, 4):
			for dx in range(-3, 4):
				var ch: Chunk = s.world.chunks.get(Vector2i((floori(pos.x) >> 4) + dx, (floori(pos.z) >> 4) + dz))
				if ch == null or ch.mesh_dirty != 0:
					ready = false
		if ready:
			break
		await wait(0.2)
		t += 0.2
	# landing while the area was loading switches flying off: set it all again
	p.position = pos
	if above_ground:
		var g: int = s.world.surface_y(floori(pos.x), floori(pos.z))
		if p.position.y < g:
			p.position.y = g + 0.2
	var d2 := (target - (p.position + Vector3(0, 1.6, 0))).normalized()
	p.pitch = asin(clampf(d2.y, -1.0, 1.0))
	p.velocity = Vector3.ZERO
	p.flying = true
	await wait(1.0)


## Torches for a screenshot of a dark place (placed once the chunks are loaded).
func light_up(cells: Array) -> void:
	for q: Vector3i in cells:
		if s.world.get_block_v(q) == 0:
			s.world.set_block(q.x, q.y, q.z, Registry.id_of("torch"))
	await wait(1.0)


func run(t: SceneTree) -> int:
	tree = t
	RenderingServer.render_loop_enabled = false
	Settings.data["render_distance"] = 5
	var id := Game.create_world({"name": "Visual Selva", "seed": "12345", "mode": "creative"})
	Game.world_meta = SaveManager.load_world_meta(id)
	Game.session_kind = "single"
	s = load("res://scenes/world/game.tscn").instantiate()
	tree.root.add_child(s)
	while s.loading:
		await wait(0.1)
	s.rules["daylight_cycle"] = false
	s.rules["mob_spawning"] = false
	s.rules["weather_cycle"] = false
	s.sky.time_of_day = 0.3
	p = s.player
	var gen: OverworldGenerator = s.world.generator
	var t0: Dictionary = gen.structures.jungle_temples_near(Vector2i(7, -5), 9)[0]
	var tc := Vector3(t0["x"] + 0.5, t0["y"], t0["z"] + 0.5)
	# canopy from above, the temple in view
	await view(tc + Vector3(-30, 40, -34), tc + Vector3(0, 2, 0))
	await shot("canopy")
	# outside the temple's entrance
	await view(tc + Vector3(2.5, 5, -15), tc + Vector3(0, 4, 0), true)
	await shot("temple")
	# inside: ground floor, towards the back
	await view(tc + Vector3(-1.5, 1, -4.5), tc + Vector3(1, 1.5, 6))
	await shot("temple_inside")
	# the cellar
	await view(tc + Vector3(-2.5, -3, 3.5), tc + Vector3(1, -3, -2))
	var c0 := Vector3i(floori(tc.x), floori(tc.y), floori(tc.z))
	await light_up([c0 + Vector3i(-3, -3, 1), c0 + Vector3i(3, -3, -3)])
	await shot("temple_cellar")
	# jungle floor: among the trunks, away from the temple
	var fx := floori(tc.x) + 30
	var fz := floori(tc.z) + 18
	await view(Vector3(fx + 0.5, s.world.surface_y(fx, fz) + 1, fz + 0.5), Vector3(fx - 10, s.world.surface_y(fx, fz) + 5, fz - 12))
	await view(Vector3(fx + 0.5, s.world.surface_y(fx, fz) + 1, fz + 0.5), Vector3(fx - 10, s.world.surface_y(fx, fz) + 5, fz - 12))
	await shot("floor")
	# abandoned mineshaft: along a corridor that leaves the central room
	var m: Dictionary = gen.structures.mineshaft_at_cell(Vector2i(0, -3))
	var plan: Array = gen.structures.mineshaft_plan(m)
	var corr: Dictionary = {}
	for sg in plan:
		if sg["t"] == "corr" and int(sg["n"]) >= 13:
			corr = sg
			break
	var sv: Vector3i = corr["s"]
	var d: Vector2i = corr["d"]
	var start := Vector3(sv.x + 0.5, sv.y, sv.z + 0.5)
	await view(start, start + Vector3(d.x * 12, 1.4, d.y * 12))
	# a few torches so the screenshot is not black (mineshafts are dark)
	var cells: Array = []
	for k in [1, 5, 9]:
		cells.append(Vector3i(sv.x + d.x * k + absi(d.y), sv.y, sv.z + d.y * k + absi(d.x)))
	await light_up(cells)
	await shot("mineshaft")
	SaveManager.delete_world(id)
	finished = true
	return 0
