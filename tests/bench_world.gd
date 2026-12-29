extends RefCounted
## Headless benchmark: generate and mesh chunks, print timings and stats.
func run(tree: SceneTree) -> int:
	var gen := OverworldGenerator.new(12345)
	var t0 := Time.get_ticks_msec()
	var chunks := {}
	for z in range(-2, 3):
		for x in range(-2, 3):
			var c := Chunk.new(Vector2i(x, z))
			gen.generate(c)
			c.finalize_generation()
			chunks[Vector2i(x, z)] = c
	var t1 := Time.get_ticks_msec()
	print("gen 25 chunks: %d ms (%.1f ms/chunk)" % [t1 - t0, (t1 - t0) / 25.0])
	Mesher._static_init_tables()
	var faces := 0
	var t2 := Time.get_ticks_msec()
	var n := 0
	for z in range(-1, 2):
		for x in range(-1, 2):
			var bl := []; var li := []; var hs := []
			for dz in range(-1, 2):
				for dx in range(-1, 2):
					var ch: Chunk = chunks[Vector2i(x + dx, z + dz)]
					bl.append(ch.blocks.duplicate()); li.append(ch.light.duplicate()); hs.append(ch.heightmap.duplicate())
			var c: Chunk = chunks[Vector2i(x, z)]
			var snap := {"blocks": bl, "light": li, "height": hs, "tint": c.tint, "meta": c.meta, "mask": 255, "counts": c.section_count}
			var res := Mesher.build(snap)
			n += 1
			for sy in res:
				for s in res[sy]:
					if s != null:
						faces += (s[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 4
	var t3 := Time.get_ticks_msec()
	print("mesh 9 chunks: %d ms (%.1f ms/chunk), quads=%d" % [t3 - t2, (t3 - t2) / 9.0, faces])
	var c0: Chunk = chunks[Vector2i(0, 0)]
	print("heights sample: ", c0.heightmap.slice(0, 16))
	print("biomes sample: ", c0.biome.slice(0, 16))
	var hist := {}
	for z in range(-40, 40):
		for x in range(-40, 40):
			var col := gen.column(x * 64, z * 64)
			hist[gen.biome_name(col[1])] = hist.get(gen.biome_name(col[1]), 0) + 1
	print("biome histogram (5km area): ", hist)
	print("spawn: ", gen.find_spawn())
	for g in [VolcanicGenerator.new(12345), MysticGenerator.new(12345)]:
		var t4 := Time.get_ticks_msec()
		for i in 4:
			var c := Chunk.new(Vector2i(i, 0))
			g.generate(c)
			c.finalize_generation()
		print("%s gen: %.1f ms/chunk" % [g.dimension, (Time.get_ticks_msec() - t4) / 4.0])
	return 0
