extends Node3D
## Visual test: streams a world, waits until it's meshed and captures
## screenshots from several viewpoints into user://test_shots/.

func run(tree: SceneTree) -> int:
	var dim := "overworld"
	var times := [0.12]
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--dim="):
			dim = a.substr(6)
		if a.begins_with("--times="):
			times = []
			for t in a.substr(8).split(","):
				times.append(float(t))
	var world := World.new()
	add_child(world)
	world.save_enabled = false
	world.render_distance = 6
	world.setup(dim, 12345)
	var sky := SkyManager.new()
	add_child(sky)
	sky.set_dimension(dim, world.generator.environment_profile())
	var cam := Camera3D.new()
	cam.fov = 75
	cam.far = 400
	add_child(cam)
	sky.camera = cam
	var spawn := world.generator.find_spawn()
	print("spawn ", spawn)
	world.set_focus([[spawn, true]])
	# CPU-only sandbox: skip drawing while waiting (needs --fixed-fps 60; remove if GPU particles are added)
	RenderingServer.render_loop_enabled = false
	var t0 := Time.get_ticks_msec()
	while world.loading_progress(spawn) < 1.0 and Time.get_ticks_msec() - t0 < 60000:
		await tree.process_frame
	print("loaded in %d ms, chunks=%d, meshes=%d, gen %.1fms mesh %.1fms" % [Time.get_ticks_msec() - t0, world.chunks.size(), world.stats["meshes"], world.stats["gen_ms"], world.stats["mesh_ms"]])
	# wait a bit more for outer ring
	for i in 120:
		await tree.process_frame
	DirAccess.make_dir_recursive_absolute("user://test_shots")
	var views := [
		[spawn + Vector3(0, 18, 0), Vector3(-20, 0, 0)],
		[spawn + Vector3(0, 30, 0), Vector3(-35, 120, 0)],
		[spawn + Vector3(0, 2, 0), Vector3(-5, 220, 0)],
	]
	var n := 0
	for t in times:
		sky.time_of_day = t
		for v in views:
			cam.global_position = v[0]
			cam.rotation_degrees = v[1]
			RenderingServer.render_loop_enabled = true
			for i in 6:
				await tree.process_frame
			var img := get_viewport().get_texture().get_image()
			var path := "user://test_shots/%s_%d.png" % [dim, n]
			img.save_png(path)
			print("saved ", ProjectSettings.globalize_path(path))
			RenderingServer.render_loop_enabled = false
			n += 1
	world.shutdown()
	return 0
