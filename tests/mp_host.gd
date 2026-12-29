extends Node
## Multiplayer integration test — HOST side. Run together with mp_client.gd
## (two processes on the same machine, see tests/run_mp_test.sh).
## Note: localhost only; this does not replace a test between two devices.

const PORT := 24690
var tree: SceneTree
var fails := 0
var finished := false
var s
var chat_log: Array = []


func check(cond: bool, what: String) -> void:
	print(("  PASS " if cond else "  FAIL ") + "[host] " + what)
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


static func sync_dir() -> String:
	return OS.get_user_data_dir() + "/mp_sync"


func run(t: SceneTree) -> int:
	tree = t
	DirAccess.make_dir_recursive_absolute(sync_dir())
	for f in DirAccess.get_files_at(sync_dir()):
		DirAccess.remove_absolute(sync_dir() + "/" + f)
	Settings.data["player_name"] = "Anfitriao"
	Settings.data["render_distance"] = 3
	var id := Game.create_world({"name": "MP Teste", "seed": "4242", "mode": "survival"})
	check(Net.host(PORT) == OK, "server listening on UDP %d" % PORT)
	Game.world_meta = SaveManager.load_world_meta(id)
	Game.session_kind = "host"
	s = load("res://scenes/world/game.tscn").instantiate()
	tree.root.add_child(s)
	await wait_until(func(): return not s.loading, 60.0)
	s.message.connect(func(m): chat_log.append(m))
	var sp: Array = s.meta["spawn"]
	var spawn := Vector3(sp[0], sp[1], sp[2])
	# positions the client will act on, decided before anything changes
	var x2 := floori(spawn.x) - 3
	var z2 := floori(spawn.z)
	var y2: int = s.world.surface_y(x2, z2) - 1
	var b2: int = s.world.get_block(x2, y2, z2)
	var x3 := floori(spawn.x) - 5
	var y3: int = s.world.surface_y(x3, z2)
	FileAccess.open(sync_dir() + "/host_ready", FileAccess.WRITE).store_var([x2, y2, z2, x3, y3])
	print("[host] ready, spawn ", spawn)
	check(await wait_until(func(): return s.remote_players.size() > 0, 90.0), "client joined")
	if s.remote_players.is_empty():
		return _finish(id)
	var rp: RemotePlayer = s.remote_players.values()[0]
	check(rp.player_name == "Cliente", "client identified as '%s'" % rp.player_name)
	check(await wait_until(func(): return FileAccess.file_exists(sync_dir() + "/client_loaded"), 60.0), "client reports world loaded")
	await wait(3.5)   # spawn invulnerability on the client
	# world changes made by the host must reach the client
	var p1 := Vector3i(floori(spawn.x) + 3, floori(spawn.y) + 5, floori(spawn.z))
	s.world.set_block(p1.x, p1.y, p1.z, Registry.id_of("gold_block"))
	var cow: Mob = s.entities.spawn_mob("cow", spawn + Vector3(0, 0.5, 4))
	cow.frozen_ai = true
	Net.send_chat("ola do host")
	rp.damage(3.0, "test")
	s.weather.set_kind(Weather.THUNDER, 300.0)
	var bolt := spawn + Vector3(10, 0, 0)
	s.weather.strike(bolt)
	Net.broadcast_lightning(bolt)
	# a sign written by the host, on the side of the gold block
	var hs := {"pos": p1, "normal": Vector3i(0, 0, -1), "block": Registry.id_of("gold_block"), "point": Vector3(p1), "dist": 3.0}
	s.use_item(s.player, hs, "sign")
	check(s.apply_sign_text(s.player, p1 + Vector3i(0, 0, -1), ["Ola", "cliente"]), "host wrote on a sign")
	FileAccess.open(sync_dir() + "/host_acted", FileAccess.WRITE).store_string("ok")
	# actions requested by the client must be validated and applied here
	check(await wait_until(func(): return FileAccess.file_exists(sync_dir() + "/client_acted"), 60.0), "client acted")
	check(await wait_until(func(): return s.world.get_block(x2, y2, z2) == 0, 40.0), "client break applied on server (%s at %d,%d,%d)" % [Registry.block_name(b2), x2, y2, z2])
	check(await wait_until(func(): return s.world.get_block(x3, y3, z2) == Registry.id_of("cobblestone"), 20.0), "client placement applied on server")
	var sq2 := Vector3i(x3, y3, z2 - 1)
	check(await wait_until(func(): return s.world.get_block_entity(sq2).get("lines", []) == ["Placa", "do cliente", "", ""], 20.0),
		"client's sign text applied on the server")
	check(s.world.get_block_entity(p1).is_empty(), "client's text for a block that is not a sign ignored")
	check(await wait_until(func(): return chat_log.has("<Cliente> ola do cliente"), 20.0), "client chat received")
	check(await wait_until(func(): return is_instance_valid(rp) and rp.position.distance_to(spawn) > 1.0, 20.0), "client movement synced")
	check(await wait_until(func(): return is_instance_valid(rp) and str(rp.player_data.get("inv", {})).contains("diamond"), 20.0), "client inventory snapshot received")
	check(await wait_until(func(): return s.entities.entities.any(func(e): return e is ItemDrop), 20.0), "client drop spawned on server")
	# illegal request: far away block must be refused
	var far := Vector3i(floori(spawn.x) + 40, s.world.surface_y(floori(spawn.x) + 40, z2) - 1, z2)
	var far_b: int = s.world.get_block(far.x, far.y, far.z)
	FileAccess.open(sync_dir() + "/host_far", FileAccess.WRITE).store_var([far.x, far.y, far.z])
	check(await wait_until(func(): return FileAccess.file_exists(sync_dir() + "/client_far_done"), 30.0), "client sent the far request")
	await wait(1.0)
	check(s.world.get_block(far.x, far.y, far.z) == far_b, "out-of-reach break rejected")
	# reconnection rules: a second connection under the same name needs the token
	var cid: int = s.remote_players.keys()[0]
	var tok: String = Net._tokens.get("Cliente", "")
	check(tok.length() >= 16, "the client got a reconnection token")
	check(not Net.hello_verdict(4242, "Cliente", Net.PROTOCOL, {})["ok"], "someone else using the same name is refused")
	check(not Net.hello_verdict(4242, "Cliente", Net.PROTOCOL, {"token": "abc"})["ok"], "a wrong token is refused")
	var v: Dictionary = Net.hello_verdict(4242, "Cliente", Net.PROTOCOL, {"token": tok})
	check(v["ok"] and v["replaces"] == cid and v["resumes"], "the right token takes over the old connection")
	check(not Net.hello_verdict(4242, "Novo", Net.PROTOCOL - 1, {})["ok"], "an older game version is refused")
	check(Net.hello_verdict(4242, "Novo", Net.PROTOCOL, {})["ok"], "a new name is let in")
	FileAccess.open(sync_dir() + "/host_tokens_checked", FileAccess.WRITE).store_string("ok")
	# the client's connection drops without a word; it comes back by itself
	check(await wait_until(func(): return FileAccess.file_exists(sync_dir() + "/client_reconnected"), 90.0), "client says it reconnected")
	check(Net.reconnects == 1, "let back in before the old connection timed out")
	check(s.remote_players.size() == 1 and not s.remote_players.has(cid), "only the new connection is in the game")
	var rp2: RemotePlayer = s.remote_players.values()[0] if s.remote_players.size() > 0 else null
	check(rp2 != null and rp2.player_name == "Cliente", "as the same player")
	check(str(s.meta.get("players", {}).get("Cliente", {})).contains("emerald"), "with the state it had when the connection dropped")
	check(chat_log.has("Cliente tentou nadar na lava"), "the client's death reads in Portuguese here")
	FileAccess.open(sync_dir() + "/host_done", FileAccess.WRITE).store_string("ok")
	check(await wait_until(func(): return s.remote_players.is_empty(), 60.0), "client disconnect detected")
	check(s.meta.get("players", {}).has("Cliente"), "client data stored for next session")
	return _finish(id)


func _finish(id: String) -> int:
	s.save_game()
	Net.leave()
	s.world.shutdown()
	s.queue_free()
	SaveManager.delete_world(id)
	finished = true
	print("[host] done with %d failure(s)" % fails)
	return fails
