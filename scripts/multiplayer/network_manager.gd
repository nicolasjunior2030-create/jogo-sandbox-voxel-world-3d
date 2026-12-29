extends Node
## Multiplayer over ENet (Godot high-level multiplayer API).
##
## Authority model
##  * The host (peer 1) is authoritative for the world (blocks, block
##    entities), mobs/AI, item drops, furnaces, time and dimension travel.
##  * Clients generate unmodified terrain locally from the seed and ask the
##    host for chunks the host has modified. Block edits from clients are
##    requests: the host validates reach, block hardness, placement rules and
##    entity overlap, applies them and broadcasts the result in batches.
##  * Each client owns its inventory / health / hunger (trust model, as in
##    many sandbox games); it reports a snapshot every few seconds so the host
##    can persist it in the world save under the player's name.
##
## All RPCs live on this autoload (/root/Net) so the node path is identical
## on every peer.
##
## Finding games: while the server is open it answers LAN queries and
## announces itself (LanDiscovery.Host); room codes stand for its address.
##
## Reconnecting: the host gives each player a random token in the welcome.
## When a client's connection drops unexpectedly it goes back to the menu,
## which keeps trying to join the same address; the hello then carries the
## token and the client's latest state. With the right token the host lets
## the player back in even if it has not noticed the old connection dying
## yet (it closes that one), and keeps the state the client brought back.
## Without it, a name that is in use is refused as before.

signal connection_failed(reason: String)
signal joined_ok
signal status_changed(text: String)

const PROTOCOL := 2
const DEFAULT_PORT := 24680
const MAX_CLIENTS := 8
const STATE_RATE := 1.0 / 15.0
const INV_RATE := 5.0
const BLOCK_FLUSH := 0.05

var session: Node = null:
	set(v):
		session = v
		if v != null and active and not is_host:
			_rpc_client_ready.rpc_id(1)

var active := false
var is_host := false
var peer: ENetMultiplayerPeer
var port := DEFAULT_PORT
var server_name := ""
var status := ""
var last_address := ""                 # the server this client joined last
var last_port := 0
var reconnects := 0                    # host: players let back in on a new connection

# server state
var _names: Dictionary = {}            # peer id -> player name
var _ready_peers: Dictionary = {}      # peer id -> true once in the world
var _pending_hello: Array = []         # [id, name, version, extra] waiting for the host session
var _tokens: Dictionary = {}           # player name -> token given in its welcome
var _lan: LanDiscovery.Host
var _lan_id := ""
var _lan_t := 0.0
var _block_queue: PackedInt32Array = PackedInt32Array()
var _block_t := 0.0
var _state_t := 0.0
var _time_t := 0.0
var _last_entity_state: Dictionary = {} # uid -> Array
var _rate: Dictionary = {}             # peer id -> {action: time}
var _suppress_sound_peer := 0
var _sound_budget := 0
var _sound_t := 0.0

# client state
var _join_name := ""
var _inv_t := 0.0
var _connecting := false
var _token := ""                       # given by the host; lets us back in after a drop
var _resume_snapshot: Dictionary = {}  # our state when the connection dropped
var _held_peer: ENetMultiplayerPeer    # debug_drop_connection keeps the cut peer alive here


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _set_status(t: String) -> void:
	status = t
	status_changed.emit(t)
	Log.info("net: " + t)


# ================================================================== lifecycle
func host(p: int = DEFAULT_PORT) -> Error:
	if OS.has_feature("web"):
		return ERR_UNAVAILABLE  # browsers have no UDP sockets for ENet
	leave()
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_server(p, MAX_CLIENTS)
	if err != OK:
		peer = null
		_set_status(Lang.fmt("Não foi possível abrir a porta %d (erro %d).", [p, err]))
		return err
	peer.get_host().compress(ENetConnection.COMPRESS_RANGE_CODER)
	multiplayer.multiplayer_peer = peer
	port = p
	active = true
	is_host = true
	_names.clear()
	_ready_peers.clear()
	_tokens.clear()
	_start_lan()
	_set_status(Lang.fmt("Servidor aberto na porta %d.", [p]))
	return OK


func _start_lan() -> void:
	if _lan:
		_lan.stop()
	_lan = LanDiscovery.Host.new()
	_lan_id = "%08x%08x" % [randi(), randi()]
	_update_lan_info()
	_lan.start()


func _update_lan_info() -> void:
	if _lan == null:
		return
	var m: Dictionary = session.meta if session and is_instance_valid(session) else Game.world_meta
	var host_name := str(Settings.get_v("player_name", "Jogador"))
	if session and is_instance_valid(session) and session.player:
		host_name = session.player.player_name
	_lan.info = {"v": PROTOCOL, "i": _lan_id, "w": str(m.get("name", "Mundo")), "h": host_name, "p": port,
		"n": _ready_peers.size() + 1, "m": MAX_CLIENTS + 1, "g": str(m.get("mode", "survival"))}


## The room code for this server (first local network address), or "".
func room_code() -> String:
	var ips := local_addresses()
	if not is_host or ips.is_empty():
		return ""
	return LanDiscovery.room_code(ips[0], port)


## Text to send to a friend so they can join this server.
func invite_text() -> String:
	var world := str(session.meta.get("name", "Mundo")) if session else "Mundo"
	var code := room_code()
	var ips := local_addresses()
	if code == "":
		return Lang.fmt("Vamos jogar Voxel World 3D! Entre no mundo \"%s\" pelo menu Multiplayer, na porta %d.", [world, port])
	return Lang.fmt("Vamos jogar Voxel World 3D! Entre no meu mundo \"%s\": abra Multiplayer, toque em \"Conectar\" e use o código da sala %s (precisamos estar na mesma rede Wi-Fi). Endereço: %s, porta %d.",
		[world, code, ips[0], port])

## Turns a running single-player session into a hosted one.
func open_to_lan() -> Error:
	if session == null or active:
		return ERR_ALREADY_IN_USE if active else ERR_UNCONFIGURED
	var err := host(DEFAULT_PORT)
	if err == OK:
		session.kind = "host"
		Game.session_kind = "host"
		on_session_started()
	return err


## resume: this is a reconnection after a drop (send the token and the
## state we had).
func join(address: String, p: int, player_name: String, resume := false) -> Error:
	if OS.has_feature("web"):
		return ERR_UNAVAILABLE  # browsers have no UDP sockets for ENet
	leave()
	if not resume:
		_token = ""
		_resume_snapshot = {}
	peer = ENetMultiplayerPeer.new()
	var err := peer.create_client(address, p)
	if err != OK:
		peer = null
		_set_status("Endereço inválido.")
		return err
	peer.get_host().compress(ENetConnection.COMPRESS_RANGE_CODER)
	var sp := peer.get_peer(1)
	if sp:
		sp.set_timeout(0, 4000, 8000)   # give up on an unreachable server within 8 s
	multiplayer.multiplayer_peer = peer
	last_address = address
	last_port = p
	_join_name = player_name
	active = true
	is_host = false
	_connecting = true
	_set_status(Lang.fmt("Conectando a %s:%d...", [address, p]))
	return OK


func leave() -> void:
	if not active:
		return
	if is_host:
		for id in _names.keys():
			_rpc_kick.rpc_id(id, "O anfitrião fechou o servidor.")
	elif session != null and session.player != null and _ready_peers.has(-1):
		_rpc_inventory.rpc_id(1, _player_snapshot())
	if peer and peer.get_host():
		peer.get_host().flush()
	active = false
	is_host = false
	_connecting = false
	_names.clear()
	_ready_peers.clear()
	_pending_hello.clear()
	_tokens.clear()
	_last_entity_state.clear()
	_block_queue.clear()
	if _lan:
		_lan.stop()
		_lan = null
	if peer:
		peer.close()
	peer = null
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()


func on_session_started() -> void:
	# host: process players that connected while the world was loading
	_set_status(Lang.fmt("Servidor ativo na porta %d.", [port]))


func player_count() -> int:
	return _ready_peers.size() + 1 if is_host else (session.remote_players.size() + 1 if session else 1)


func local_addresses() -> PackedStringArray:
	var out := PackedStringArray()
	for a in IP.get_local_addresses():
		if a.begins_with("192.168.") or a.begins_with("10.") or (a.begins_with("172.") and not a.begins_with("172.17.")):
			out.append(a)
	return out


# ================================================================== connection events
func _on_peer_connected(id: int) -> void:
	if is_host:
		Log.info("net: peer %d connected" % id)


func _on_peer_disconnected(id: int) -> void:
	if not is_host:
		return
	var n: String = _names.get(id, "")
	_names.erase(id)
	_ready_peers.erase(id)
	_rate.erase(id)
	if session and session.remote_players.has(id):
		var rp: RemotePlayer = session.remote_players[id]
		if not rp.player_data.is_empty():
			var players: Dictionary = session.meta.get("players", {})
			players[rp.player_name] = rp.player_data
			session.meta["players"] = players
		session.remove_remote_player(id)
	if n != "":
		for other in _ready_peers:
			_rpc_player_left.rpc_id(other, id, n)
		if session:
			session.message.emit(Lang.fmt("%s saiu do jogo.", [n]))
	Log.info("net: peer %d (%s) disconnected" % [id, n])


func _on_connected() -> void:
	_set_status("Conectado. Entrando no mundo...")
	var p := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if p:
		var sp := p.get_peer(1)
		if sp:
			sp.set_timeout(0, 6000, 15000)
	var extra := {}
	if _token != "":
		extra = {"token": _token, "snap": _resume_snapshot}
	_rpc_hello.rpc_id(1, _join_name, PROTOCOL, extra)


func _on_connection_failed() -> void:
	_connecting = false
	active = false
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	peer = null
	_set_status("Falha na conexão com o servidor.")
	connection_failed.emit("Não foi possível conectar ao servidor.")


func _on_server_disconnected() -> void:
	var in_game := session != null and is_instance_valid(session)
	if in_game and session.player and _ready_peers.has(-1):
		_resume_snapshot = _player_snapshot()
	active = false
	_connecting = false
	_ready_peers.clear()
	peer = null
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_set_status("Conexão com o servidor perdida.")
	if in_game:
		session.world.shutdown()
		if _token != "" and last_address != "":
			Game.goto_menu_reconnect(last_address, last_port)
		else:
			Game.goto_menu("A conexão com o servidor foi perdida.")
	else:
		connection_failed.emit("O servidor encerrou a conexão.")


## Tests: cut the connection the way a network failure would. The host is
## not told (the old connection is kept, unpolled, until the next one), and
## this side reacts as it does when the connection times out.
func debug_drop_connection() -> void:
	if not active or is_host:
		return
	_held_peer = peer
	_on_server_disconnected()


# ================================================================== main loop
func _process(delta: float) -> void:
	if _lan:
		_lan_t -= delta
		if _lan_t <= 0.0:
			_lan_t = 1.0
			_update_lan_info()
		_lan.poll(delta)
	if not active or session == null or not is_instance_valid(session):
		return
	if is_host:
		_server_process(delta)
	elif _ready_peers.has(-1):
		_client_process(delta)


func _server_process(delta: float) -> void:
	if session.loading:
		return
	while not _pending_hello.is_empty():
		var h: Array = _pending_hello.pop_front()
		_handle_hello(h[0], h[1], h[2], h[3])
	_block_t += delta
	if _block_t >= BLOCK_FLUSH and _block_queue.size() > 0:
		_block_t = 0.0
		var data := _block_queue
		_block_queue = PackedInt32Array()
		for id in _ready_peers:
			_rpc_blocks.rpc_id(id, session.world.dimension, data)
	_state_t += delta
	if _state_t >= STATE_RATE:
		_state_t = 0.0
		_broadcast_player_states()
	_time_t += delta
	if _time_t >= 1.0:
		_time_t = 0.0
		for id in _ready_peers:
			_rpc_time.rpc_id(id, session.sky.time_of_day, session.sky.day_count, session.weather.kind)
	_sound_t += delta
	if _sound_t >= 0.1:
		_sound_t = 0.0
		_sound_budget = 8


func _client_process(delta: float) -> void:
	_state_t += delta
	if _state_t >= STATE_RATE:
		_state_t = 0.0
		var p: Player = session.player
		if p:
			_rpc_state.rpc_id(1, p.position, p.yaw, p.pitch, p.inventory.held_id(), _player_flags(p), p.health)
	_inv_t += delta
	if _inv_t >= INV_RATE:
		_inv_t = 0.0
		_rpc_inventory.rpc_id(1, _player_snapshot())


func _player_flags(p: Player) -> int:
	var f := 0
	if p.sneaking:
		f |= 1
	if p.alive:
		f |= 2
	if p.on_ground:
		f |= 4
	if p.net_swing:
		f |= 8
		p.net_swing = false
	f |= maxi(0, ["survival", "creative", "adventure", "spectator"].find(p.mode)) << 4
	return f


func _player_snapshot() -> Dictionary:
	var d: Dictionary = session.player.serialize()
	d["mode"] = session.player.mode
	return d


func _broadcast_player_states() -> void:
	if _ready_peers.is_empty():
		return
	var states: Array = []
	var hp: Player = session.player
	states.append([1, hp.position, hp.yaw, hp.pitch, hp.inventory.held_id(), _player_flags(hp), hp.health, hp.player_name])
	for rp: RemotePlayer in session.remote_players.values():
		var f := 0
		if rp.sneaking:
			f |= 1
		if rp.alive:
			f |= 2
		if rp.on_ground:
			f |= 4
		if rp.swing_t < 0.15:
			f |= 8
		f |= maxi(0, ["survival", "creative", "adventure", "spectator"].find(rp.mode)) << 4
		states.append([rp.peer_id, rp.target_pos, rp.yaw, rp.pitch, rp.held_id, f, rp.health, rp.player_name])
	for id in _ready_peers:
		var mine: Array = []
		for s in states:
			if s[0] != id:
				mine.append(s)
		_rpc_player_states.rpc_id(id, mine)


# ================================================================== server -> clients (public API)
func broadcast_travel(dim: String) -> void:
	if not is_host:
		return
	for id in _ready_peers:
		_rpc_travel.rpc_id(id, dim)
	_last_entity_state.clear()
	_block_queue.clear()


func broadcast_chat(sender: String, text: String) -> void:
	if not active:
		return
	if is_host:
		for id in _ready_peers:
			_rpc_chat.rpc_id(id, sender, text)


## A client tells the host how its player died; the host tells everyone.
func send_death(cause: String) -> void:
	if active and not is_host:
		_rpc_death.rpc_id(1, cause)


func broadcast_entity_spawn(e: Entity) -> void:
	if not is_host or _ready_peers.is_empty():
		return
	var d := _entity_desc(e)
	if d.is_empty():
		return
	for id in _ready_peers:
		_rpc_entity_spawn.rpc_id(id, d)


func broadcast_entity_remove(uid: int) -> void:
	_last_entity_state.erase(uid)
	if not is_host:
		return
	for id in _ready_peers:
		_rpc_entity_remove.rpc_id(id, uid)


func broadcast_entity_states(em: EntityManager) -> void:
	if not is_host or _ready_peers.is_empty():
		return
	var out: Array = []
	for e: Entity in em.entities:
		if e.dead:
			continue
		var s: Array = e.net_state()
		for i in range(1, mini(5, s.size())):
			s[i] = snappedf(float(s[i]), 0.01)
		var last = _last_entity_state.get(e.uid)
		if last == null or last != s:
			_last_entity_state[e.uid] = s
			out.append(s)
	if out.is_empty():
		return
	for id in _ready_peers:
		_rpc_entity_states.rpc_id(id, out)


func broadcast_sound(sound: String, pos: Vector3, vol_db: float, pitch: float) -> void:
	if not is_host or _ready_peers.is_empty() or _sound_budget <= 0:
		return
	_sound_budget -= 1
	for id in _ready_peers:
		if id == _suppress_sound_peer:
			continue
		var rp: RemotePlayer = session.remote_players.get(id)
		if rp and rp.position.distance_to(pos) > 40.0:
			continue
		_rpc_sound.rpc_id(id, sound, pos, vol_db, pitch)


func queue_block(p: Vector3i, id: int, meta_v: int) -> void:
	if not is_host or _ready_peers.is_empty():
		return
	_block_queue.append_array(PackedInt32Array([p.x, p.y, p.z, id, meta_v]))


func push_container(p: Vector3i, be: Dictionary) -> void:
	if not is_host:
		return
	for id in _ready_peers:
		_rpc_container.rpc_id(id, p, be)


func send_give(peer_id: int, stack: Dictionary) -> void:
	if is_host and _ready_peers.has(peer_id):
		_rpc_give.rpc_id(peer_id, stack)


func send_xp(peer_id: int, v: int) -> void:
	if is_host and _ready_peers.has(peer_id):
		_rpc_xp.rpc_id(peer_id, v)


func send_damage(peer_id: int, amount: float, cause: String, knock: Vector3) -> void:
	if is_host and _ready_peers.has(peer_id):
		_rpc_damage.rpc_id(peer_id, amount, cause, knock)


func send_effect(peer_id: int, effect: String, seconds: float, level: int) -> void:
	if is_host and _ready_peers.has(peer_id):
		_rpc_effect.rpc_id(peer_id, effect, seconds, level)


# ================================================================== client -> server (public API)
func request_chunk(dim: String, k: Vector2i) -> void:
	if active and not is_host:
		_rpc_request_chunk.rpc_id(1, dim, k)


func send_attack(target: int, held: String, crit: bool) -> void:
	_rpc_attack.rpc_id(1, target, held, crit)


func send_shoot(kind: String, pos: Vector3, vel: Vector3, dmg: float) -> void:
	_rpc_shoot.rpc_id(1, kind, pos, vel, dmg)


func send_drop(stack: Dictionary, pos: Vector3, vel: Vector3) -> void:
	_rpc_drop.rpc_id(1, stack, pos, vel)


func send_break(p: Vector3i, held: String) -> void:
	_rpc_break.rpc_id(1, p, held)


func send_use(target: Dictionary, held: String, sneaking: bool) -> void:
	var t := {}
	if not target.is_empty():
		t = {"pos": target["pos"], "normal": target["normal"], "block": int(target["block"]), "point": target.get("point", Vector3.ZERO)}
	_rpc_use.rpc_id(1, t, held, sneaking)


func send_interact(uid: int, held: String) -> void:
	_rpc_interact.rpc_id(1, uid, held)


func send_portal(dest: String) -> void:
	_rpc_portal.rpc_id(1, dest)


func send_trade(uid: int, index: int) -> void:
	_rpc_trade.rpc_id(1, uid, index)


func send_container(p: Vector3i, data: Dictionary) -> void:
	_rpc_container_update.rpc_id(1, p, data)


func send_sign(p: Vector3i, lines: Array) -> void:
	_rpc_sign_text.rpc_id(1, p, lines)


func send_take_xp(p: Vector3i) -> void:
	_rpc_take_xp.rpc_id(1, p)


func send_chat(text: String) -> void:
	if is_host:
		var line := _format_chat(session.player.player_name, text)
		session.message.emit(line)
		broadcast_chat(session.player.player_name, text)
	elif active:
		_rpc_chat_in.rpc_id(1, text)


# ================================================================== helpers
func _format_chat(sender: String, text: String) -> String:
	return text if sender == "" else "<%s> %s" % [sender, text]


func _entity_desc(e: Entity) -> Dictionary:
	if e is Mob:
		var d: Dictionary = (e as Mob).serialize()
		d["kind"] = "mob"
		d["uid_n"] = e.uid
		if e is Villager:
			d["profession"] = (e as Villager).profession
		return d
	if e is ItemDrop:
		return {"kind": "item", "uid_n": e.uid, "stack": (e as ItemDrop).stack, "pos": e.position, "vel": e.velocity}
	if e is XPOrb:
		return {"kind": "xp", "uid_n": e.uid, "value": (e as XPOrb).value, "pos": e.position}
	if e is Projectile:
		return {"kind": "projectile", "uid_n": e.uid, "pk": (e as Projectile).kind, "pos": e.position, "vel": e.velocity}
	return {}


func _sender_rp(action: String = "", min_interval := 0.0) -> RemotePlayer:
	if not is_host or session == null:
		return null
	var id := multiplayer.get_remote_sender_id()
	if not _ready_peers.has(id):
		return null
	if action != "" and min_interval > 0.0:
		var now := Time.get_ticks_msec() / 1000.0
		var r: Dictionary = _rate.get(id, {})
		if now - float(r.get(action, -10.0)) < min_interval:
			return null
		r[action] = now
		_rate[id] = r
	return session.remote_players.get(id)


func _valid_stack(s) -> bool:
	if typeof(s) != TYPE_DICTIONARY or not s.has("id") or not s.has("n"):
		return false
	if typeof(s["id"]) != TYPE_STRING or not Registry.has_item(s["id"]):
		return false
	var n := int(s["n"])
	return n >= 1 and n <= Registry.max_stack(s["id"])


func _send_block_to(id: int, p: Vector3i) -> void:
	var w: World = session.world
	_rpc_blocks.rpc_id(id, w.dimension, PackedInt32Array([p.x, p.y, p.z, w.get_block_v(p), w.get_block_meta(p)]))


# ================================================================== RPC: handshake
@rpc("any_peer", "call_remote", "reliable")
func _rpc_hello(pname: String, version: int, extra: Dictionary) -> void:
	if not is_host:
		return
	var id := multiplayer.get_remote_sender_id()
	if session == null or session.loading:
		_pending_hello.append([id, pname, version, extra])
		return
	_handle_hello(id, pname, version, extra)


## Whether a player may come in: {"ok": true, "name", "replaces": the peer
## id of this player's old connection (0 if none), "resumes": the token
## matched} or {"ok": false, "reason"}.
func hello_verdict(id: int, pname: String, version: int, extra: Dictionary) -> Dictionary:
	pname = pname.strip_edges().left(16)
	if version != PROTOCOL:
		return {"ok": false, "reason": Lang.pack("Versão incompatível (servidor %d, cliente %d).", [PROTOCOL, version])}
	if pname.length() < 2:
		return {"ok": false, "reason": "Nome de jogador inválido."}
	if pname == session.player.player_name:
		return {"ok": false, "reason": Lang.pack("Já existe um jogador chamado %s neste servidor.", [pname])}
	var tok := str(extra.get("token", ""))
	var resumes := tok != "" and tok == str(_tokens.get(pname, ""))
	var old := 0
	for pid in _names:
		if pid != id and _names[pid] == pname:
			old = pid
	if old != 0 and not resumes:
		return {"ok": false, "reason": Lang.pack("Já existe um jogador chamado %s neste servidor.", [pname])}
	if old == 0 and _names.size() >= MAX_CLIENTS:
		return {"ok": false, "reason": "Servidor cheio."}
	return {"ok": true, "name": pname, "replaces": old, "resumes": resumes}


func _handle_hello(id: int, pname: String, version: int, extra: Dictionary) -> void:
	var v := hello_verdict(id, pname, version, extra)
	if not v["ok"]:
		_rpc_reject.rpc_id(id, v["reason"])
		return
	pname = v["name"]
	var old: int = v["replaces"]
	if old != 0:
		# the same player on a new connection before the old one timed out
		Log.info("net: %s reconnected (peer %d replaces %d)" % [pname, id, old])
		reconnects += 1
		_on_peer_disconnected(old)
		if peer:
			peer.disconnect_peer(old)   # its own disconnect event later finds nothing left to do
	var snap = extra.get("snap")
	if v["resumes"] and snap is Dictionary and not snap.is_empty() and var_to_bytes(snap).size() < 200000:
		# the state the player had when the connection dropped is newer than ours
		var players: Dictionary = session.meta.get("players", {})
		snap["dim"] = session.world.dimension
		players[pname] = snap
		session.meta["players"] = players
	_names[id] = pname
	var token := "%08x%08x%08x" % [randi(), randi(), randi()]
	_tokens[pname] = token
	var m: Dictionary = session.meta
	var info := {
		"meta": {"name": m.get("name", "Mundo"), "seed": m.get("seed", 0), "gen": m.get("gen", {}), "mode": m.get("mode", "survival"),
			"difficulty": session.difficulty, "rules": session.rules, "spawn": m.get("spawn", []), "time": session.sky.time_of_day,
			"day": session.sky.day_count, "weather": session.weather.save_state(), "dimension": session.world.dimension, "id": ""},
		"player": _player_record(pname),
		"host": session.player.player_name,
		"token": token,
	}
	_rpc_welcome.rpc_id(id, info)


func _player_record(pname: String) -> Dictionary:
	var players: Dictionary = session.meta.get("players", {})
	var d: Dictionary = players.get(pname, {}).duplicate(true)
	var dim: String = session.world.dimension
	if d.is_empty():
		if dim != Voxel.DIM_OVERWORLD:
			var hp: Vector3 = session.player.position
			d = {"pos": [hp.x + 1.0, hp.y + 0.5, hp.z]}
	elif str(d.get("dim", dim)) != dim:
		var hp: Vector3 = session.player.position
		d["pos"] = [hp.x + 1.0, hp.y + 0.5, hp.z]
	d["dim"] = dim
	if not d.has("mode"):
		d["mode"] = session.meta.get("mode", "survival")
	return d


@rpc("authority", "call_remote", "reliable")
func _rpc_welcome(info: Dictionary) -> void:
	_connecting = false
	_token = str(info.get("token", ""))
	_resume_snapshot = {}
	_held_peer = null
	_ready_peers[-1] = true
	server_name = str(info.get("host", ""))
	_set_status(Lang.fmt("Entrando em %s...", [info["meta"].get("name", "")]))
	joined_ok.emit()
	Game.start_client(info)


@rpc("authority", "call_remote", "reliable")
func _rpc_reject(reason: String) -> void:
	reason = Lang.unpack(reason)
	_connecting = false
	var was_in_game := session != null
	leave()
	_set_status(reason)
	if was_in_game:
		Game.goto_menu(reason)
	else:
		connection_failed.emit(reason)


@rpc("authority", "call_remote", "reliable")
func _rpc_kick(reason: String) -> void:
	reason = Lang.unpack(reason)
	_token = ""   # sent away on purpose: no reconnecting
	active = false
	if peer:
		peer.close()
	peer = null
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if session:
		session.world.shutdown()
	Game.goto_menu(reason)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_ready() -> void:
	if not is_host or session == null:
		return
	var id := multiplayer.get_remote_sender_id()
	if not _names.has(id) or _ready_peers.has(id):
		return
	var pname: String = _names[id]
	var rp: RemotePlayer = session.add_remote_player(id, pname)
	var rec := _player_record(pname)
	var pos: Array = rec.get("pos", [])
	if pos.size() == 3:
		rp.position = Vector3(pos[0], pos[1], pos[2])
	else:
		rp.position = session.world_spawn()
	rp.target_pos = rp.position
	rp.player_data = rec
	rp.mode = str(rec.get("mode", "survival"))
	# existing players
	_rpc_player_joined.rpc_id(id, 1, session.player.player_name)
	for other in _ready_peers:
		_rpc_player_joined.rpc_id(id, other, _names.get(other, "?"))
		_rpc_player_joined.rpc_id(other, id, pname)
	_ready_peers[id] = true
	# existing entities
	for e: Entity in session.entities.entities:
		if not e.dead:
			var d := _entity_desc(e)
			if not d.is_empty():
				_rpc_entity_spawn.rpc_id(id, d)
	session.announce("%s entrou no jogo.", [pname])


# ================================================================== RPC: world data
@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_chunk(dim: String, k: Vector2i) -> void:
	if not is_host or session == null:
		return
	var id := multiplayer.get_remote_sender_id()
	if not _ready_peers.has(id) and not _names.has(id):
		return
	var w: World = session.world
	var data := PackedByteArray()
	if dim == w.dimension and w.chunks.has(k):
		var ch: Chunk = w.chunks[k]
		if ch.modified:
			data = ch.serialize()
	elif SaveManager.chunk_file_exists(dim, k):
		data = SaveManager.load_chunk_bytes(dim, k)
	_rpc_chunk.rpc_id(id, dim, k, data)


@rpc("authority", "call_remote", "reliable")
func _rpc_chunk(dim: String, k: Vector2i, data: PackedByteArray) -> void:
	if session == null or session.world.dimension != dim:
		return
	session.world.apply_remote_chunk(k, data)


@rpc("authority", "call_remote", "reliable")
func _rpc_blocks(dim: String, data: PackedInt32Array) -> void:
	if session == null or session.world.dimension != dim:
		return
	var w: World = session.world
	var i := 0
	while i + 4 < data.size():
		var p := Vector3i(data[i], data[i + 1], data[i + 2])
		var old := w.get_block_v(p)
		w.apply_remote_block(p, data[i + 3], data[i + 4])
		if old != data[i + 3] and old != 0 and data[i + 3] == 0 and session.player.position.distance_to(Vector3(p)) < 24.0:
			session.entities.block_particles(p, old, 6)
		i += 5


@rpc("authority", "call_remote", "reliable")
func _rpc_container(p: Vector3i, be: Dictionary) -> void:
	if session == null:
		return
	session.world.set_block_entity(p, be)
	session.ui.on_container_tick(p, be)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_time(t: float, day: int, weather_kind: int) -> void:
	if session:
		session.sky.time_of_day = t
		session.sky.day_count = day
		session.weather.apply_remote(weather_kind)


## Host: a lightning strike everyone should see and hear.
func broadcast_lightning(pos: Vector3) -> void:
	if active and is_host:
		for id in _ready_peers:
			_rpc_lightning.rpc_id(id, pos)


@rpc("authority", "call_remote", "unreliable")
func _rpc_lightning(pos: Vector3) -> void:
	if session and session.weather:
		session.weather.strike(pos)


@rpc("authority", "call_remote", "unreliable")
func _rpc_sound(sound: String, pos: Vector3, vol_db: float, pitch: float) -> void:
	if session:
		Audio.play(sound, pos, vol_db, pitch, false)


@rpc("authority", "call_remote", "reliable")
func _rpc_travel(dim: String) -> void:
	if session:
		session.travel_to(dim)


# ================================================================== RPC: players
@rpc("authority", "call_remote", "reliable")
func _rpc_player_joined(id: int, pname: String) -> void:
	if session and not session.remote_players.has(id):
		session.add_remote_player(id, pname)


@rpc("authority", "call_remote", "reliable")
func _rpc_player_left(id: int, pname: String) -> void:
	if session:
		session.remove_remote_player(id)
		session.message.emit(Lang.fmt("%s saiu do jogo.", [pname]))


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_state(pos: Vector3, yaw: float, pitch: float, held: String, flags: int, hp: float) -> void:
	var rp := _sender_rp()
	if rp == null:
		return
	# light sanity check against teleport hacks: clamp huge jumps unless creative
	if rp.mode != "creative" and rp.mode != "spectator" and rp.alive and rp.target_pos.distance_to(pos) > 40.0 and rp.target_pos != Vector3.ZERO:
		pos = rp.target_pos
	rp.apply_state(pos, yaw, pitch, held if Registry.has_item(held) or held == "" else "", flags, clampf(hp, 0.0, 40.0))
	rp.mode = ["survival", "creative", "adventure", "spectator"][clampi((flags >> 4) & 3, 0, 3)]


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_player_states(states: Array) -> void:
	if session == null:
		return
	for s in states:
		var id := int(s[0])
		var rp: RemotePlayer = session.remote_players.get(id)
		if rp == null:
			rp = session.add_remote_player(id, str(s[7]))
		rp.apply_state(s[1], float(s[2]), float(s[3]), str(s[4]), int(s[5]), float(s[6]))


@rpc("any_peer", "call_remote", "reliable")
func _rpc_inventory(data: Dictionary) -> void:
	var rp := _sender_rp()
	if rp == null:
		return
	data["dim"] = session.world.dimension
	rp.player_data = data
	rp.mode = str(data.get("mode", rp.mode))


@rpc("authority", "call_remote", "reliable")
func _rpc_give(stack: Dictionary) -> void:
	if session == null or not _valid_stack(stack):
		return
	var p: Player = session.player
	var left := p.inventory.add_stack(stack)
	if left < int(stack["n"]):
		session.hud.notify_pickup(stack["id"], int(stack["n"]) - left)
	if left > 0:
		var d := stack.duplicate()
		d["n"] = left
		session.player_drop_stack(d)


@rpc("authority", "call_remote", "reliable")
func _rpc_xp(v: int) -> void:
	if session:
		session.player.add_xp(v)
		Audio.play("xp", null, -8.0, randf_range(0.9, 1.3))


@rpc("authority", "call_remote", "reliable")
func _rpc_damage(amount: float, cause: String, knock: Vector3) -> void:
	if session:
		session.player.damage(amount, cause, null, knock)


@rpc("authority", "call_remote", "reliable")
func _rpc_effect(effect: String, seconds: float, level: int) -> void:
	if session == null:
		return
	var p: Player = session.player
	match effect:
		"clear":
			p.effects.clear()
			p.stats_changed.emit()
		"fire":
			p.ignite(seconds)
		_:
			p.add_effect(effect, seconds, level)


@rpc("authority", "call_remote", "reliable")
func _rpc_effects(fx: Dictionary) -> void:
	if session == null:
		return
	if fx.has("open"):
		var o: Dictionary = fx["open"]
		if o.has("pos") and o.has("data"):
			session.world.set_block_entity(o["pos"], o["data"])
	session.apply_effects(session.player, fx)
	if fx.get("ok", false):
		session.player.swing = 0.0


# ================================================================== RPC: actions (client -> server)
@rpc("any_peer", "call_remote", "reliable")
func _rpc_break(p: Vector3i, held: String) -> void:
	var rp := _sender_rp("break", 0.04)
	if rp == null:
		return
	var id := rp.peer_id
	if not rp.alive or rp.mode == "spectator":
		_send_block_to(id, p)
		return
	_suppress_sound_peer = id
	var fx: Dictionary = session.break_block(rp, p, held)
	_suppress_sound_peer = 0
	if session.world.get_block_v(p) != 0 or fx.has("resync"):
		_send_block_to(id, p)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_use(target: Dictionary, held: String, sneaking: bool) -> void:
	var rp := _sender_rp("use", 0.08)
	if rp == null or not rp.alive:
		return
	if not target.is_empty():
		if typeof(target.get("pos")) != TYPE_VECTOR3I or typeof(target.get("normal")) != TYPE_VECTOR3I:
			return
		target["block"] = session.world.get_block_v(target["pos"])
		if typeof(target.get("point")) != TYPE_VECTOR3:
			target["point"] = Vector3(target["pos"]) + Vector3(0.5, 0.5, 0.5)
		target["dist"] = rp.eye_position().distance_to(target["point"])
	rp.sneaking = sneaking
	rp.held_id = held
	var fx: Dictionary = session.use_item(rp, target, held)
	if not fx.is_empty():
		_rpc_effects.rpc_id(rp.peer_id, fx)
	if fx.has("resync"):
		_send_block_to(rp.peer_id, fx["resync"])


@rpc("any_peer", "call_remote", "reliable")
func _rpc_attack(target: int, held: String, crit: bool) -> void:
	var rp := _sender_rp("attack", 0.2)
	if rp == null or not rp.alive:
		return
	var e: Node = null
	if target < 0:
		var pid := -target
		e = session.player if pid == 1 else session.remote_players.get(pid)
	else:
		e = session.entities.by_uid.get(target)
	if e == null or not is_instance_valid(e) or e == rp:
		return
	if (e as Node3D).position.distance_to(rp.target_pos) > 7.0:
		return
	rp.swing_t = 0.0
	session._attack(rp, e, held, crit)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_interact(uid: int, held: String) -> void:
	var rp := _sender_rp("interact", 0.15)
	if rp == null or not rp.alive:
		return
	var e = session.entities.by_uid.get(uid)
	if e == null or not (e is Mob) or e.position.distance_to(rp.target_pos) > 7.0:
		return
	var fx: Dictionary = session.interact_entity(rp, e, held)
	if not fx.is_empty():
		_rpc_effects.rpc_id(rp.peer_id, fx)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_drop(stack: Dictionary, pos: Vector3, vel: Vector3) -> void:
	var rp := _sender_rp()
	if rp == null or not _valid_stack(stack):
		return
	if pos.distance_to(rp.target_pos) > 4.0:
		pos = rp.target_pos + Vector3(0, 1.2, 0)
	session.entities.spawn_drop(pos, {"id": stack["id"], "n": int(stack["n"]), "d": int(stack.get("d", 0))} if stack.has("d") else {"id": stack["id"], "n": int(stack["n"])}, vel.limit_length(12.0), 1.5)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_shoot(kind: String, pos: Vector3, vel: Vector3, dmg: float) -> void:
	var rp := _sender_rp("shoot", 0.3)
	if rp == null or not rp.alive or kind != "arrow":
		return
	if pos.distance_to(rp.eye_position()) > 3.0:
		pos = rp.eye_position()
	session.entities.spawn_projectile("arrow", pos, vel.limit_length(31.0), clampf(dmg, 0.0, 9.0), rp)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_portal(dest: String) -> void:
	var rp := _sender_rp("portal", 3.0)
	if rp == null or session.traveling:
		return
	if not dest in [Voxel.DIM_OVERWORLD, Voxel.DIM_VOLCANIC, Voxel.DIM_MYSTIC]:
		return
	var w: World = session.world
	var near := false
	for off in [Vector3(0, 0.5, 0), Vector3(0, 1.5, 0)]:
		if Registry.block(w.block_at_pos(rp.target_pos + off)).get("portal", "") != "":
			near = true
	if not near:
		return
	session.announce("%s abriu caminho para %s.", [rp.player_name, [UITheme.DIMENSION_NAMES.get(dest, dest)]])
	session.travel_to(dest)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_trade(uid: int, index: int) -> void:
	var rp := _sender_rp("trade", 0.1)
	if rp == null:
		return
	session.trade(rp, uid, index)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_container_update(p: Vector3i, data: Dictionary) -> void:
	var rp := _sender_rp()
	if rp == null:
		return
	if rp.eye_position().distance_to(Vector3(p) + Vector3(0.5, 0.5, 0.5)) > 10.0:
		return
	var be: Dictionary = session.world.get_block_entity(p)
	if be.is_empty():
		return
	# only accept the item fields of the container
	var clean := {}
	match be.get("type", ""):
		"chest":
			var items: Array = data.get("items", [])
			var out: Array = []
			out.resize(27)
			for i in mini(27, items.size()):
				out[i] = items[i] if _valid_stack(items[i]) else null
			clean["items"] = out
		"furnace":
			for k in ["input", "fuel", "output"]:
				var s = data.get(k)
				clean[k] = s if _valid_stack(s) else null
	if not clean.is_empty():
		session.set_container(p, clean)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_sign_text(p: Vector3i, lines: Array) -> void:
	var rp := _sender_rp("sign", 0.2)
	if rp == null:
		return
	session.apply_sign_text(rp, p, lines)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_take_xp(p: Vector3i) -> void:
	var rp := _sender_rp()
	if rp:
		session.take_furnace_xp(p, rp)


# ================================================================== RPC: chat
@rpc("any_peer", "call_remote", "reliable")
func _rpc_chat_in(text: String) -> void:
	var rp := _sender_rp("chat", 0.3)
	if rp == null:
		return
	text = text.strip_edges().left(200)
	if text == "":
		return
	if text.begins_with("/"):
		_rpc_chat.rpc_id(rp.peer_id, "", session.run_command(text, rp.player_name))
		return
	session.message.emit(_format_chat(rp.player_name, text))
	broadcast_chat(rp.player_name, text)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_death(cause: String) -> void:
	var rp := _sender_rp("death", 1.0)
	if rp == null:
		return
	if cause.begins_with("mob:") and not MobFactory.TYPES.has(cause.substr(4)):
		cause = ""
	session.announce_death(rp.player_name, cause.left(40))


@rpc("authority", "call_remote", "reliable")
func _rpc_chat(sender: String, text: String) -> void:
	if session:
		# the host's own messages come packed, to be read in this player's language
		session.message.emit(_format_chat(sender, Lang.unpack(text) if sender == "" else text))
		Audio.play_ui("click")


# ================================================================== RPC: entities (server -> client)
@rpc("authority", "call_remote", "reliable")
func _rpc_entity_spawn(d: Dictionary) -> void:
	if session == null:
		return
	var em: EntityManager = session.entities
	var uid := int(d.get("uid_n", 0))
	if uid <= 0 or em.by_uid.has(uid):
		return
	var e: Entity = null
	match str(d.get("kind", "")):
		"mob":
			var m := MobFactory.create(str(d.get("type", "")))
			if m == null:
				return
			var p: Array = d.get("pos", [0, 0, 0])
			m.position = Vector3(p[0], p[1], p[2])
			m.apply_data(d)
			if m is Villager and d.has("profession"):
				(m as Villager).profession = str(d["profession"])
			e = m
		"item":
			if not _valid_stack(d.get("stack")):
				return
			var it := ItemDrop.new()
			it.setup(d["stack"])
			it.position = d["pos"]
			e = it
		"xp":
			var o := XPOrb.new()
			o.value = int(d.get("value", 1))
			o.position = d["pos"]
			e = o
		"projectile":
			var pr := Projectile.new()
			pr.setup(str(d.get("pk", "arrow")), d.get("vel", Vector3.ZERO), 0.0, null)
			pr.position = d["pos"]
			e = pr
	if e == null:
		return
	e.puppet = true
	e.net_target_pos = e.position
	e.net_target_yaw = e.rotation.y
	em.add_entity(e, uid)


@rpc("authority", "call_remote", "reliable")
func _rpc_entity_remove(uid: int) -> void:
	if session == null:
		return
	var em: EntityManager = session.entities
	var e = em.by_uid.get(uid)
	if e and is_instance_valid(e):
		if e is ItemDrop and session.player.position.distance_to(e.position) < 3.0:
			Audio.play("pop", e.position, -6.0, randf_range(0.9, 1.4), false)
		em.remove_entity(e)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_entity_states(states: Array) -> void:
	if session == null:
		return
	var em: EntityManager = session.entities
	for s in states:
		var e = em.by_uid.get(int(s[0]))
		if e == null or not is_instance_valid(e):
			continue
		e.net_target_pos = Vector3(s[1], s[2], s[3])
		e.net_target_yaw = float(s[4])
		var hp := float(s[5])
		if e is Mob:
			if hp < e.health - 0.01:
				e.hurt_timer = 0.3
			if s.size() > 6:
				(e as Mob).apply_net_flags(int(s[6]))
		e.health = hp
