extends Node
## Multiplayer integration test — CLIENT side (see mp_host.gd).

const PORT := 24690
var tree: SceneTree
var fails := 0
var finished := false


func check(cond: bool, what: String) -> void:
	print(("  PASS " if cond else "  FAIL ") + "[client] " + what)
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


func sync_file(n: String) -> String:
	return OS.get_user_data_dir() + "/mp_sync/" + n


func session():
	var cs = tree.current_scene
	return cs if cs is GameSession else null


func run(t: SceneTree) -> int:
	tree = t
	# the game scene replaces the runner scene: keep this node alive at root
	reparent.call_deferred(tree.root)
	await wait(0.2)
	var res := await _run()
	print("RUNNER: client finished with %d failure(s)" % res)
	tree.quit(1 if res > 0 else 0)
	return res


func _run() -> int:
	Settings.data["player_name"] = "Cliente"
	Settings.data["render_distance"] = 3
	Settings.data["touch_controls"] = "on"
	# this player reads the game in English; the host plays in Portuguese
	Settings.set_v("language", "en", false)
	check(Lang.t("Jogar") == "Play", "client playing in English")
	check(await wait_until(func(): return FileAccess.file_exists(sync_file("host_ready")), 120.0), "host ready")
	var hf := FileAccess.open(sync_file("host_ready"), FileAccess.READ)
	var pos_info: Array = hf.get_var()
	# find the host on the network, then join through its room code
	var browser := LanDiscovery.Browser.new()
	browser.start()
	var found := {}
	var waited := 0.0
	while found.is_empty() and waited < 15.0:
		browser.poll(0.1)
		for g in browser.list():
			if int(g["port"]) == PORT:
				found = g
		await wait(0.1)
		waited += 0.1
	browser.stop()
	check(found.get("host", "") == "Anfitriao" and found.get("version", 0) == Net.PROTOCOL,
		"host found on the network in %.1f s (%s:%d, \"%s\")" % [waited, found.get("ip", "-"), found.get("port", 0), found.get("world", "")])
	var code := LanDiscovery.room_code(str(found.get("ip", "127.0.0.1")), PORT)
	var target := LanDiscovery.parse_room_code(code)
	check(target.get("port", 0) == PORT, "room code %s" % code)
	check(Game.join(str(target.get("ip", "127.0.0.1")), int(target.get("port", PORT))) == OK, "connect started with the room code")
	check(await wait_until(func(): return session() != null and not session().loading, 60.0), "joined and world loaded")
	var s = session()
	if s == null:
		finished = true
		return fails
	await wait(3.5)   # spawn invulnerability
	FileAccess.open(sync_file("client_loaded"), FileAccess.WRITE).store_string("ok")
	var chat: Array = []
	s.message.connect(func(m): chat.append(m))
	check(s.kind == "client" and s.world.remote, "running as remote client")
	check(await wait_until(func(): return s.remote_players.has(1), 10.0), "host player visible")
	var p: Player = s.player
	var sp: Array = s.meta["spawn"]
	var spawn := Vector3(sp[0], sp[1], sp[2])
	# walk a little
	p.input.move = Vector2(0, 1)
	await wait(1.0)
	p.input.move = Vector2.ZERO
	# break a block (request -> host validates)
	var x2: int = pos_info[0]
	var y2: int = pos_info[1]
	var z2: int = pos_info[2]
	p.position = Vector3(x2 + 0.5, y2 + 1.05, z2 + 2.5)
	await wait(0.3)
	s.player_break_block(Vector3i(x2, y2, z2))
	await wait(0.5)
	check(s.world.get_block(x2, y2, z2) == 0, "local prediction of break")
	# place a block
	var x3: int = pos_info[3]
	var y3: int = pos_info[4]
	p.inventory.set_slot(0, Inventory.make("cobblestone", 5))
	p.select_slot(0)
	var tgt := {"pos": Vector3i(x3, y3 - 1, z2), "normal": Vector3i(0, 1, 0), "block": s.world.get_block(x3, y3 - 1, z2), "point": Vector3(x3 + 0.5, y3, z2 + 0.5), "dist": 3.0}
	s.player_use(tgt, "cobblestone")
	check(await wait_until(func(): return s.world.get_block(x3, y3, z2) == Registry.id_of("cobblestone"), 10.0), "placement confirmed by host")
	check(await wait_until(func(): return p.inventory.count("cobblestone") == 4, 5.0), "host told client to consume the item")
	# a sign on the side of that block: the host places it and opens our editor
	p.inventory.set_slot(0, Inventory.make("sign", 3))
	var stgt := {"pos": Vector3i(x3, y3, z2), "normal": Vector3i(0, 0, -1), "block": Registry.id_of("cobblestone"), "point": Vector3(x3 + 0.5, y3 + 0.5, z2), "dist": 3.0}
	s.player_use(stgt, "sign")
	var sq2 := Vector3i(x3, y3, z2 - 1)
	check(await wait_until(func(): return s.world.get_block(sq2.x, sq2.y, sq2.z) == Registry.id_of("wall_sign_n"), 10.0), "sign placed by the host")
	check(await wait_until(func(): return s.ui.sign_open, 5.0), "the host opened the sign editor here")
	s.ui._sign_edits[0].text = "Placa"
	s.ui._sign_edits[1].text = "do cliente"
	s.ui._sign_done()
	check(await wait_until(func(): return s.sign_texts.text_at(sq2) == "Placa\ndo cliente\n\n", 10.0), "our sign text came back from the host")
	await wait(0.3)
	var gold := Vector3i(floori(spawn.x) + 3, floori(spawn.y) + 5, floori(spawn.z))
	Net.send_sign(gold, ["nao", "e", "placa"])   # not a sign: the host must ignore it
	Net.send_chat("ola do cliente")
	p.inventory.add_item("diamond", 5)
	s.player_drop_stack({"id": "dirt", "n": 1})
	FileAccess.open(sync_file("client_acted"), FileAccess.WRITE).store_string("ok")
	# changes made by the host
	check(await wait_until(func(): return FileAccess.file_exists(sync_file("host_acted")), 60.0), "host acted")
	var p1 := Vector3i(floori(spawn.x) + 3, floori(spawn.y) + 5, floori(spawn.z))
	check(await wait_until(func(): return s.world.get_block(p1.x, p1.y, p1.z) == Registry.id_of("gold_block"), 10.0), "host block change received")
	check(await wait_until(func(): return s.entities.entities.any(func(e): return e is Mob and e.type_name == "cow" and e.puppet), 10.0), "host entity replicated (cow puppet)")
	check(await wait_until(func(): return chat.has("<Anfitriao> ola do host"), 10.0), "host chat received")
	check(await wait_until(func(): return p.health < 20.0, 10.0), "damage from host applied (hp %.1f)" % p.health)
	check(await wait_until(func(): return s.weather.kind == Weather.THUNDER, 5.0), "host's thunderstorm received")
	check(await wait_until(func(): return s.weather.strikes > 0, 5.0), "host's lightning strike seen by the client")
	var hsq := p1 + Vector3i(0, 0, -1)
	check(await wait_until(func(): return s.sign_texts.text_at(hsq) == "Ola\ncliente\n\n", 10.0), "host's sign text shown on the client")
	# illegal far break request
	check(await wait_until(func(): return FileAccess.file_exists(sync_file("host_far")), 30.0), "host asked for the reach test")
	var f := FileAccess.open(sync_file("host_far"), FileAccess.READ)
	var far: Array = f.get_var()
	var fp := Vector3i(far[0], far[1], far[2])
	var before: int = s.world.get_block(fp.x, fp.y, fp.z)
	# simulate a (cheating or desynced) local prediction, the host must correct it
	s.world.set_block(fp.x, fp.y, fp.z, 0, true, false)
	Net.send_break(fp, "")
	check(await wait_until(func(): return s.world.get_block(fp.x, fp.y, fp.z) == before, 5.0), "host corrected the out-of-reach prediction")
	FileAccess.open(sync_file("client_far_done"), FileAccess.WRITE).store_string("ok")
	# the connection drops: back to the menu, which reconnects by itself
	check(await wait_until(func(): return FileAccess.file_exists(sync_file("host_tokens_checked")), 30.0), "host checked the reconnection rules")
	p.inventory.add_item("emerald", 3)
	var before_pos := p.position
	# on one machine the menu may only be up for a frame or two: watch for it
	var seen := {"menu": false, "connecting": false}
	var on_added := func(n: Node):
		if n.scene_file_path == Game.MENU_SCENE:
			seen["menu"] = true
	var on_status := func(t: String):
		if t.begins_with("Conectando") or t.begins_with("Connecting"):   # this client plays in English
			seen["connecting"] = true
	tree.node_added.connect(on_added)
	Net.status_changed.connect(on_status)
	var old_s = s
	Net.debug_drop_connection()
	check(await wait_until(func(): return seen["menu"], 10.0), "connection lost: back to the menu")
	check(await wait_until(func(): return seen["connecting"], 10.0), "the menu is reconnecting")
	check(await wait_until(func(): return session() != null and session() != old_s and not session().loading, 60.0), "reconnected and back in the world")
	tree.node_added.disconnect(on_added)
	Net.status_changed.disconnect(on_status)
	s = session()
	if s != null:
		p = s.player
		check(p.inventory.count("emerald") == 3 and p.inventory.count("diamond") == 5, "inventory kept across the reconnection")
		check(p.position.distance_to(before_pos) < 3.0, "back where it was (%s vs %s)" % [str(p.position), str(before_pos)])
		check(Game.reconnect.is_empty() and Net.active, "connected again")
		# dying: the host tells everyone, each player reads it in their own language
		var news: Array = []
		s.message.connect(func(m): news.append(m))
		var tries := 0.0
		while p.alive and tries < 10.0:
			p.damage(1000.0, "lava")
			await wait(0.2)
			tries += 0.2
		check(not p.alive, "the client's player died in lava")
		check(await wait_until(func(): return news.has("Cliente tried to swim in lava"), 10.0),
			"the host's message about it reads in English here (%s)" % str(news))
		s.respawn_player()
		await wait(0.5)
	FileAccess.open(sync_file("client_reconnected"), FileAccess.WRITE).store_string("ok")
	await wait_until(func(): return FileAccess.file_exists(sync_file("host_done")), 60.0)
	Net.leave()
	await wait(1.0)
	finished = true
	return fails
