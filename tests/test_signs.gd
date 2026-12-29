extends Node
## Signs: placing them on walls and on the ground (facing the player), the
## text editor that opens, the text drawn in the world, the host's checks
## (reach, game mode, length), signs falling with their support, crafting,
## and the text surviving a save and reload.
##   godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_signs.gd

var tree: SceneTree
var fails := 0
var finished := false
var s   # GameSession
var p: Player
var base: Vector3i
var world_id := ""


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


func start() -> void:
	Game.world_meta = SaveManager.load_world_meta(world_id)
	SaveManager.set_current(world_id)
	Game.session_kind = "single"
	s = load("res://scenes/world/game.tscn").instantiate()
	tree.root.add_child(s)
	check(await wait_until(func(): return not s.loading, 60.0), "world loaded")
	p = s.player
	s.rules["mob_spawning"] = false
	s.rules["weather_cycle"] = false


func arena(r: int) -> void:
	for x in range(base.x - r, base.x + r + 1):
		for z in range(base.z - r, base.z + r + 1):
			s.world.set_block(x, base.y - 2, z, B("dirt"))
			s.world.set_block(x, base.y - 1, z, B("grass"))
			for y in range(base.y, base.y + 8):
				s.world.set_block(x, y, z, 0)


func hold(id: String, n: int = 1) -> void:
	p.inventory.set_slot(0, Inventory.make(id, n) if id != "" else null)
	p.select_slot(0)


func side_target(q: Vector3i, n: Vector3i) -> Dictionary:
	return {"pos": q, "normal": n, "block": s.world.get_block_v(q), "point": Vector3(q) + Vector3(0.5, 0.5, 0.5), "dist": 2.0}


func top_target(q: Vector3i) -> Dictionary:
	return {"pos": q, "normal": Vector3i(0, 1, 0), "block": s.world.get_block_v(q), "point": Vector3(q) + Vector3(0.5, 1.0, 0.5), "dist": 2.0}


func use(target: Dictionary, id: String) -> Dictionary:
	if id != "":
		hold(id, 16)
	var fx: Dictionary = s.use_item(p, target, id)
	s.apply_effects(p, fx)
	return fx


func look_toward(dir: Vector3) -> void:
	p.yaw = atan2(-dir.x, -dir.z)
	p.pitch = 0.0
	await wait(0.1)


func drops_of(id: String) -> int:
	var n := 0
	for e in s.entities.entities:
		if e is ItemDrop and e.stack.get("id", "") == id:
			n += int(e.stack["n"])
	return n


func lines_at(q: Vector3i) -> Array:
	return s.world.get_block_entity(q).get("lines", [])


func run(t: SceneTree) -> int:
	tree = t
	RenderingServer.render_loop_enabled = false  # no GPU here; logic still runs
	Settings.data["render_distance"] = 3
	Settings.data["touch_controls"] = "on"
	world_id = Game.create_world({"name": "Teste Placas", "seed": "5150", "mode": "survival", "difficulty": "normal"})
	await start()
	await wait(0.5)
	base = Vector3i(floori(p.position.x), floori(p.position.y) + 6, floori(p.position.z))
	arena(8)
	p.position = Vector3(base) + Vector3(0.5, 0.05, 0.5)
	p.velocity = Vector3.ZERO
	await wait(0.6)
	var W = s.world

	print("-- wall sign and its editor")
	var wall := base + Vector3i(0, 1, 3)
	W.set_block(wall.x, wall.y, wall.z, B("stone"))
	await look_toward(Vector3(0, 0, 1))
	var fx := use(side_target(wall, Vector3i(0, 0, -1)), "sign")
	var q := wall + Vector3i(0, 0, -1)
	check(W.get_block_v(q) == B("wall_sign_n"), "a sign goes on the side of a block, text facing out")
	var be: Dictionary = W.get_block_entity(q)
	check(be.get("type", "") == "sign" and be.get("lines", []) == ["", "", "", ""], "it starts blank")
	check(p.inventory.count("sign") == 15, "one sign used")
	check(fx.get("open", {}).get("ui", "") == "sign" and s.ui.sign_open, "placing it opens the text editor")
	check(s.ui_blocking(), "the player does not move while typing")
	var edits: Array = s.ui._sign_edits
	check(edits.size() == 4 and edits[0].has_focus(), "four lines, the first one ready for typing")
	edits[0].text = "Bem-vindo"
	edits[1].text = "à vila"
	edits[3].text = "Saída →"
	s.ui._sign_next(0)
	check(edits[1].has_focus(), "Enter moves to the next line")
	s.ui._sign_done()
	check(not s.ui.sign_open and not s.ui_blocking(), "\"Pronto\" closes the editor")
	check(lines_at(q) == ["Bem-vindo", "à vila", "", "Saída →"], "the text is saved on the sign")
	await wait(0.2)
	check(s.sign_texts.text_at(q) == "Bem-vindo\nà vila\n\nSaída →", "the text is drawn on the sign")
	var l: Label3D = s.sign_texts.label_at(q)
	check(l != null and l.global_position.distance_to(Vector3(q) + Vector3(0.5, 0.5, 14.0 / 16.0)) < 0.02
		and absf(absf(l.rotation.y) - PI) < 0.01, "drawn on the board's front, facing out")

	print("-- editing an existing sign")
	fx = use(side_target(q, Vector3i(0, 0, -1)), "")
	check(s.ui.sign_open and edits[0].text == "Bem-vindo" and edits[3].text == "Saída →", "tapping a sign opens it with its text")
	edits[1].text = "ao castelo"
	s.ui.back_pressed()
	check(not s.ui.sign_open and lines_at(q)[1] == "à vila", "Back (or Cancelar) closes it without saving")
	use(side_target(q, Vector3i(0, 0, -1)), "")
	edits[1].text = "ao castelo"
	s.ui._sign_done()
	check(lines_at(q)[1] == "ao castelo", "a new text replaces the old one")
	await wait(0.6)
	check(s.sign_texts.text_at(q).contains("ao castelo"), "and is drawn")

	print("-- the host's checks")
	check(s.apply_sign_text(p, q, ["x".repeat(40), "a\tb\nc", "  meio  ", "d", "sobra"]), "a text is accepted")
	var ls := lines_at(q)
	check(ls.size() == 4 and ls[0].length() == 15 and ls[1] == "a b c" and ls[2] == "meio", "four lines of up to 15 characters, no control characters (%s)" % str(ls))
	p.position = Vector3(base) + Vector3(0.5, 0.05, -12.5)
	await wait(0.2)
	check(not s.apply_sign_text(p, q, ["longe"]) and lines_at(q)[0] != "longe", "refused from too far away")
	p.position = Vector3(base) + Vector3(0.5, 0.05, 0.5)
	await wait(0.2)
	p.mode = "adventure"
	fx = s.use_item(p, side_target(q, Vector3i(0, 0, -1)), "")
	check(str(fx.get("msg", "")).contains("aventura") and not s.apply_sign_text(p, q, ["aventura"]), "not editable in adventure mode")
	p.mode = "survival"
	check(not s.apply_sign_text(p, wall, ["pedra"]), "only signs take text")

	print("-- standing signs")
	var ground := base + Vector3i(2, -1, 2)
	await look_toward(Vector3(0, 0, 1))
	use(top_target(ground), "sign")
	s.ui.close_all()
	check(W.get_block_v(ground + Vector3i(0, 1, 0)) == B("sign_n"), "on the ground, the text faces the player (looking south)")
	var g2 := base + Vector3i(-2, -1, 2)
	await look_toward(Vector3(1, 0, 0))
	use(top_target(g2), "sign")
	s.ui.close_all()
	check(W.get_block_v(g2 + Vector3i(0, 1, 0)) == B("sign_w"), "and looking east, it faces west")
	var torch := base + Vector3i(3, 0, -3)
	W.set_block(torch.x, torch.y, torch.z, B("torch"))
	var plan: Dictionary = s.plan_place(p, top_target(torch), "sign")
	check(not plan.is_empty() and not plan["ok"], "not on top of a torch")
	plan = s.plan_place(p, side_target(torch, Vector3i(1, 0, 0)), "sign")
	check(not plan.is_empty() and not plan["ok"] and str(plan["why"]).contains("parede"), "not on the side of a torch")
	plan = s.plan_place(p, {"pos": wall, "normal": Vector3i(0, -1, 0), "block": B("stone"), "point": Vector3(wall), "dist": 2.0}, "sign")
	check(plan.is_empty(), "not under a block")

	print("-- signs fall with their support")
	s.break_block(p, ground, "")
	await wait(0.3)
	check(W.get_block_v(ground + Vector3i(0, 1, 0)) == 0 and drops_of("sign") == 1, "the ground under a sign goes: the sign drops")
	s.break_block(p, wall, "")
	await wait(0.3)
	check(W.get_block_v(q) == 0 and drops_of("sign") == 2, "its wall goes: the wall sign drops")
	check(W.get_block_entity(q).is_empty(), "and its text is gone")
	await wait(0.6)
	check(s.sign_texts.text_at(q) == "", "nothing is drawn there any more")
	s.break_block(p, g2 + Vector3i(0, 1, 0), "wooden_axe")
	await wait(0.3)
	check(drops_of("sign") == 3, "a sign broken by hand drops itself")

	print("-- crafting")
	p.inventory.clear()
	p.inventory.add_item("birch_planks", 6)
	p.inventory.add_item("stick", 1)
	var r: Dictionary = {}
	for rr in Crafting.recipes_for("crafting_table"):
		if rr["result"] == "sign":
			r = rr
	check(not r.is_empty() and Crafting.craft(r, p.inventory, 1) >= 0 and p.inventory.count("sign") == 3, "6 planks of any wood and a stick make 3 signs")
	check(int(Registry.item("sign").get("fuel", 0)) > 0, "signs burn in a furnace")

	print("-- save and reload")
	var keep := base + Vector3i(-3, 1, -3)
	W.set_block(keep.x, keep.y - 1, keep.z, B("stone"))
	await look_toward(Vector3(0, 0, -1))
	use(top_target(keep + Vector3i(0, -1, 0)), "sign")
	s.ui._sign_edits[0].text = "Mina de"
	s.ui._sign_edits[1].text = "ferro"
	s.ui._sign_done()
	check(s.save_game(), "saved")
	s.world.shutdown()
	s.queue_free()
	await wait(0.3)
	await start()
	await wait(0.8)
	check(lines_at(keep) == ["Mina de", "ferro", "", ""], "the text is still there after reloading")
	check(s.sign_texts.text_at(keep) == "Mina de\nferro\n\n", "and drawn again")
	s.world.shutdown()
	s.queue_free()
	await wait(0.3)
	SaveManager.delete_world(world_id)
	finished = true
	return fails
