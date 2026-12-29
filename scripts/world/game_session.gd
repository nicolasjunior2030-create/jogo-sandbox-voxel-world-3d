class_name GameSession
extends Node3D
## A running game: owns the World, SkyManager, EntityManager, local Player,
## remote players and the in-game UI. Implements the gameplay rules shared by
## singleplayer, host and client sessions (breaking, placing, using items,
## block entities, combat, dimension travel, death/respawn, saving).
##
## Authority: in singleplayer/host sessions every rule runs here. Clients send
## requests through Net and the host executes the same functions for the
## client's RemotePlayer proxy, replying with inventory effects.

signal message(text: String)

var meta: Dictionary = {}
var kind := "single"            # single | host | client
var world: World
var sky: SkyManager
var weather: Weather
var sign_texts: SignTexts
var entities: EntityManager
var player: Player
var ui: Node
var hud: Node
var difficulty := "normal"
var progress := Progress.new()
var remote_players: Dictionary = {}       # peer_id -> RemotePlayer
var stored_mobs: Dictionary = {}          # dim -> {"x_z": [entity data]}
var rules := {"keep_inventory": false, "daylight_cycle": true, "weather_cycle": true, "mob_spawning": true, "pvp": true}
var loading := true
var traveling := false
var active_boss: Node = null
var rng := RandomNumberGenerator.new()

var _tickers: Dictionary = {}             # Vector3i -> "furnace" | "spawner"
var _ticker_t := 0.0
var _autosave_t := 0.0
var _portal_t := 0.0
var _portal_cd := 0.0
var _env_t := 0.0
var _place_on_ground := false
var _sleep_req: Dictionary = {}
var _loading_time := 0.0
var _last_dim_for_player := ""
var _pending_spawn := Vector3.ZERO


func _ready() -> void:
	rng.randomize()
	meta = Game.world_meta
	kind = Game.session_kind
	difficulty = str(meta.get("difficulty", "normal"))
	var r: Dictionary = meta.get("rules", {})
	for k in r:
		rules[k] = r[k]
	progress.deserialize(meta.get("progress", {}))
	progress.completed.connect(_on_goal_completed)

	sky = SkyManager.new()
	sky.name = "Sky"
	add_child(sky)
	sky.day_length = float(Settings.get_v("day_length", 1200.0))
	sky.time_of_day = float(meta.get("time", 0.05))
	sky.day_count = int(meta.get("day", 0))
	sky.day_phase_changed.connect(_on_day_phase)
	weather = Weather.new()
	weather.name = "Weather"
	weather.session = self
	add_child(weather)
	weather.load_state(meta.get("weather", {}))

	world = World.new()
	world.name = "World"
	world.remote = kind == "client"
	world.is_server = kind != "client"
	world.save_enabled = kind != "client"
	world.render_distance = int(Settings.eff("render_distance", 6))
	add_child(world)
	world.block_changed.connect(_on_block_changed)
	sign_texts = SignTexts.new()
	sign_texts.name = "SignTexts"
	sign_texts.session = self
	sign_texts.world = world
	add_child(sign_texts)

	entities = EntityManager.new()
	entities.name = "Entities"
	entities.session = self
	add_child(entities)

	player = Player.new()
	player.name = "Player"
	player.session = self
	player.player_name = str(Settings.get_v("player_name", "Jogador"))
	player.mode = str(meta.get("mode", "survival"))
	add_child(player)
	player.died.connect(_on_player_died)
	sky.camera = player.camera

	ui = GameUI.new()
	ui.name = "UI"
	ui.session = self
	add_child(ui)
	hud = ui.hud

	if kind != "client":
		_load_stored_mobs()
	var pdata: Dictionary = meta.get("player", {}) if kind != "client" else Game.client_player_data
	var dim := str(pdata.get("dim", meta.get("dimension", Voxel.DIM_OVERWORLD)))
	if not pdata.is_empty():
		player.deserialize(pdata)
		if not bool(pdata.get("alive", true)):
			player.health = player.max_health
	if not meta.has("spawn"):
		meta["spawn"] = []
	_enter_dimension(dim, null if pdata.is_empty() else player.position)
	if pdata.is_empty():
		player.spawn_point = Vector3.ZERO
	Net.session = self
	Settings.changed.connect(_apply_settings)
	_apply_settings()
	if kind == "host":
		Net.on_session_started()
	message.emit(Lang.fmt("Bem-vindo a %s!", [meta.get("name", "Voxel World")]))
	if kind == "host" and Net.room_code() != "":
		message.emit(Lang.fmt("Servidor aberto. Código da sala: %s", [Net.room_code()]))


func _apply_settings() -> void:
	world.render_distance = int(Settings.eff("render_distance", 6))
	sky.day_length = float(Settings.get_v("day_length", 1200.0))
	Entity.shadows_enabled = bool(Settings.get_v("shadows", true))
	var fast := not bool(Settings.get_v("fancy_leaves", true))
	if fast != Mesher.fast_leaves:
		Mesher.fast_leaves = fast
		world.remesh_all()


func is_server() -> bool:
	return kind != "client"


func net_active() -> bool:
	return kind != "single" and Net.active


func pvp_enabled() -> bool:
	return bool(rules.get("pvp", true)) and kind != "single"


func ui_blocking() -> bool:
	return ui == null or ui.is_blocking() or loading


# ------------------------------------------------------------------ dimension / loading
func _enter_dimension(dim: String, pos) -> void:
	loading = true
	_loading_time = 0.0
	world.setup(dim, int(meta.get("seed", 0)), meta.get("gen", {}))
	world.spawned_uids = meta.get("spawned_uids", {}).get(dim, {}).duplicate()
	entities.world = world
	player.world = world
	sky.set_dimension(dim, world.generator.environment_profile())
	if pos == null:
		var sp: Vector3 = world.generator.find_spawn()
		if dim == Voxel.DIM_OVERWORLD:
			var ms: Array = meta.get("spawn", [])
			if ms.size() == 3:
				sp = Vector3(ms[0], ms[1], ms[2])
			else:
				meta["spawn"] = [sp.x, sp.y, sp.z]
		player.position = sp
		_place_on_ground = true
	else:
		player.position = pos
		_place_on_ground = false
	player.velocity = Vector3.ZERO
	player.frozen = true
	ui.show_loading(true)
	progress.on_event("dimension", dim)
	_update_music()


func world_spawn() -> Vector3:
	var ms: Array = meta.get("spawn", [])
	if ms.size() == 3:
		return Vector3(ms[0], ms[1], ms[2])
	return world.generator.find_spawn()


func _update_loading(dt: float) -> void:
	_loading_time += dt
	var p := player.position
	var ready_ok := world.is_area_ready(p, 1) and world.is_chunk_meshed(p)
	ui.set_loading_progress(world.loading_progress(p))
	if not ready_ok:
		return
	if _place_on_ground:
		var x := floori(p.x)
		var z := floori(p.z)
		var y := world.surface_y(x, z)
		if world.dimension != Voxel.DIM_OVERWORLD:
			# volcanic/mystic: find a free spot at or above the spawn height
			y = floori(p.y)
			while y < Voxel.HEIGHT - 3 and VoxelPhysics.intersects_solid(world, Vector3(x + 0.5, y, z + 0.5), 0.3, 1.8):
				y += 1
		player.position = Vector3(x + 0.5, y + 0.05, z + 0.5)
		_place_on_ground = false
	elif VoxelPhysics.intersects_solid(world, player.position, 0.3, 1.8):
		var y := floori(player.position.y)
		while y < Voxel.HEIGHT - 3 and VoxelPhysics.intersects_solid(world, Vector3(player.position.x, y, player.position.z), 0.3, 1.8):
			y += 1
		player.position.y = y + 0.05
	if player.spawn_point == Vector3.ZERO and world.dimension == Voxel.DIM_OVERWORLD:
		player.spawn_point = player.position
	loading = false
	traveling = false
	player.frozen = false
	player.invuln = 3.0
	ui.show_loading(false)
	if kind == "single" or kind == "host":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if not Settings.use_touch_controls() else Input.MOUSE_MODE_VISIBLE
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if not Settings.use_touch_controls() else Input.MOUSE_MODE_VISIBLE


func travel_to(dim: String, arrival = null) -> void:
	if traveling:
		return
	traveling = true
	if kind == "host":
		Net.broadcast_travel(dim)
	var from := world.dimension
	# remember where we left this dimension (portal return point)
	var rp: Dictionary = meta.get("return_pos", {})
	rp[from] = [player.position.x, player.position.y, player.position.z]
	meta["return_pos"] = rp
	if is_server():
		_stash_all_entities()
		world.save_all()
		_save_spawned_uids()
	entities.clear_all()
	_tickers.clear()
	active_boss = null
	world.clear_all()
	Audio.play("portal", null, -2.0)
	var pos = arrival
	if pos == null and dim == Voxel.DIM_OVERWORLD and rp.has(dim):
		var a: Array = rp[dim]
		pos = Vector3(a[0] + 1.5, a[1], a[2] + 1.5)
	_enter_dimension(dim, pos)
	if pos != null:
		_place_on_ground = false


# ------------------------------------------------------------------ main loop
func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	var focus: Array = [[player.position, true]]
	if is_server():
		for rp in remote_players.values():
			focus.append([rp.position, false])
	world.set_focus(focus)
	if loading:
		_update_loading(dt)
		return
	sky.paused = not bool(rules.get("daylight_cycle", true)) or kind == "client"
	if is_server():
		weather.tick_server(dt)
	_ticker_t += dt
	if _ticker_t >= 0.25 and is_server():
		_tick_block_entities(_ticker_t)
		_ticker_t = 0.0
	_check_portal(dt)
	_update_boss_bar()
	_env_t -= dt
	if _env_t <= 0.0:
		_env_t = 1.0
		_update_environment_audio()
		_update_music()
		_check_village()
	if is_server():
		_autosave_t += dt
		if _autosave_t >= float(Settings.get_v("autosave_minutes", 2.0)) * 60.0:
			_autosave_t = 0.0
			save_game()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if is_server() and not loading:
			save_game()
		if what == NOTIFICATION_APPLICATION_FOCUS_OUT and ui and not ui.is_blocking() and Settings.use_touch_controls():
			ui.open_pause()


func _update_environment_audio() -> void:
	var amb := "amb_day"
	match world.dimension:
		Voxel.DIM_VOLCANIC:
			amb = "amb_volcanic"
		Voxel.DIM_MYSTIC:
			amb = "amb_mystic"
		_:
			var p := player.position
			var sky_l := world.get_sky_light(floori(p.x), floori(p.y + 1), floori(p.z))
			if sky_l < 6.0 and p.y < world.surface_y(floori(p.x), floori(p.z)) - 6:
				amb = "amb_cave"
			elif sky.is_night():
				amb = "amb_night"
	if player.head_in_water:
		amb = "amb_underwater"
	Audio.set_ambient(amb)


func _boss_near() -> bool:
	return active_boss != null and is_instance_valid(active_boss) and not active_boss.dead and active_boss.position.distance_to(player.position) < 48.0


## Every frame, so the bar shows as soon as the boss appears and follows its
## health during the fight.
func _update_boss_bar() -> void:
	if hud == null:
		return
	if _boss_near():
		hud.show_boss(active_boss.display, active_boss.health / active_boss.max_health)
	elif hud._boss_box.visible:
		hud.show_boss("", 0.0)


func _update_music() -> void:
	if _boss_near():
		Audio.set_music_context("boss")
		return
	match world.dimension:
		Voxel.DIM_VOLCANIC:
			Audio.set_music_context("volcanic")
		Voxel.DIM_MYSTIC:
			Audio.set_music_context("mystic")
		_:
			Audio.set_music_context("night" if sky.is_night() else "day")


func _on_day_phase(phase: String) -> void:
	if phase == "night" and world.dimension == Voxel.DIM_OVERWORLD:
		message.emit("A noite caiu... criaturas estão à espreita.")
	elif phase == "dawn" and world.dimension == Voxel.DIM_OVERWORLD:
		message.emit(Lang.fmt("Amanheceu! Dia %d.", [sky.day_count + 1]))


func _check_village() -> void:
	if progress.is_done("find_village") or world.dimension != Voxel.DIM_OVERWORLD:
		return
	for e in entities.entities:
		if e is Villager and e.position.distance_to(player.position) < 24.0:
			progress.on_event("find_village", "")
			return


func _on_goal_completed(_id: String, title: String) -> void:
	if hud:
		hud.toast(Lang.fmt("Conquista: %s", [[title]]))
	Audio.play_ui("toast")


## A message for every player, each in their own language: a template and
## its values (see Lang.fmt; names to translate go in an Array).
func announce(template: String, args: Array = []) -> void:
	message.emit(Lang.fmt(template, args))
	if kind == "host":
		Net.broadcast_chat("", Lang.pack(template, args))


# ------------------------------------------------------------------ players
func all_players() -> Array:
	var out: Array = [player]
	for rp in remote_players.values():
		out.append(rp)
	return out


func remote_player_nodes() -> Array:
	return remote_players.values()


func player_by_name(n: String) -> Node3D:
	if player.player_name == n:
		return player
	for rp in remote_players.values():
		if rp.player_name == n:
			return rp
	return null


func player_held_id(p: Node) -> String:
	if p is Player:
		return (p as Player).inventory.held_id()
	return str(p.get("held_id"))


func give_item_to(p: Node, stack: Dictionary) -> int:
	if p is Player:
		var left := (p as Player).inventory.add_stack(stack)
		if left < int(stack["n"]):
			hud.notify_pickup(stack["id"], int(stack["n"]) - left)
		return left
	# remote player: the client owns its inventory; trust its last reported free space
	Net.send_give(p.peer_id, stack)
	return 0


func give_xp_to(p: Node, v: int) -> void:
	if p is Player:
		(p as Player).add_xp(v)
	else:
		Net.send_xp(p.peer_id, v)


func add_remote_player(id: int, pname: String) -> RemotePlayer:
	var rp := RemotePlayer.new()
	rp.setup(id, pname)
	rp.session = self
	add_child(rp)
	remote_players[id] = rp
	return rp


func remove_remote_player(id: int) -> void:
	var rp: RemotePlayer = remote_players.get(id)
	if rp:
		remote_players.erase(id)
		rp.queue_free()


func scale_damage(d: float) -> float:
	match difficulty:
		"peaceful":
			return 0.0
		"easy":
			return minf(d, d * 0.5 + 1.0)
		"hard":
			return d * 1.5
	return d


func mob_attack(mob: Node, target: Node, dmg: float, knock: Vector3) -> void:
	if target is Player or target is RemotePlayer:
		var d := scale_damage(dmg)
		if d > 0.0:
			target.damage(d, "mob:" + str(mob.get("type_name")), mob, knock)
	elif target.has_method("hurt"):
		target.hurt(dmg, mob, knock, "mob")


func on_mob_died(mob: Node, source: Node, _cause: String) -> void:
	var killer: Node = source
	if source is Projectile:
		killer = (source as Projectile).owner_entity
	if killer is Player and mob is Mob:
		if (mob as Mob).hostile:
			progress.on_event("kill", mob.type_name)
	if mob is Boss:
		announce("%s foi derrotado!", [[mob.display]])
		Audio.play("levelup", null)
		if active_boss == mob:
			active_boss = null
	if mob is Villager and kind != "client":
		announce("Um aldeão morreu.")


# ------------------------------------------------------------------ combat
func player_attack(e: Node) -> void:
	if not is_server():
		Net.send_attack(e.get("uid") if e is Entity else -int(e.get("peer_id")), player.inventory.held_id(), _crit())
		player.last_attacked = e
		if player.mode == "survival" or player.mode == "adventure":
			var cit := Registry.item(player.inventory.held_id())
			if cit.has("tool"):
				_damage_tool(player, 1 if cit["tool"] == "sword" else 2)
			player.add_exhaustion(0.1)
		return
	_attack(player, e, player.inventory.held_id(), _crit())
	if player.mode == "survival" or player.mode == "adventure":
		var it := Registry.item(player.inventory.held_id())
		if it.has("tool"):
			_damage_tool(player, 1 if it["tool"] == "sword" else 2)
		player.add_exhaustion(0.1)


func _crit() -> bool:
	return player.velocity.y < -0.5 and not player.on_ground and not player.in_water


## Server-side melee resolution (attacker may be the local or a remote player).
func _attack(attacker: Node, e: Node, held_id: String, crit: bool) -> void:
	if e == null or not is_instance_valid(e):
		return
	if (e is Player or e is RemotePlayer) and not pvp_enabled():
		return
	var it := Registry.item(held_id)
	var dmg := 1.0 + float(it.get("damage", 0.0))
	if crit:
		dmg *= 1.5
		entities.burst(e.center() + Vector3(0, 0.4, 0), Color(1, 1, 0.6), 8, 2.5)
	var knock: Vector3 = (e.position - attacker.position)
	knock.y = 0
	var sprint_bonus := 1.6 if attacker is Player and (attacker as Player).sprinting else 1.0
	knock = knock.normalized() * 4.5 * sprint_bonus + Vector3(0, 3.5, 0)
	attacker.set("last_attacked", e)
	if e.has_method("hurt"):
		if e.hurt(dmg, attacker, knock, "player"):
			Audio.play("hit", e.center(), -2.0)


func player_shoot_bow(charge: float) -> void:
	var survival := player.mode != "creative"
	if survival and not player.inventory.has("arrow"):
		return
	if survival:
		player.inventory.remove("arrow", 1)
		_damage_tool(player, 1)
	var dir := player.look_dir()
	var spd := 8.0 + 22.0 * charge
	var dmg := 2.0 + 7.0 * charge
	var pos := player.eye_position() + dir * 0.6
	if is_server():
		entities.spawn_projectile("arrow", pos, dir * spd, dmg, player)
	else:
		Net.send_shoot("arrow", pos, dir * spd, dmg)
	Audio.play("bow", player.position, -2.0)


# ------------------------------------------------------------------ eating / dropping
func player_eat(id: String) -> void:
	var it := Registry.item(id)
	if not it.has("food"):
		return
	player.eat(id)
	progress.on_event("eat", id)
	Audio.play("burp", player.position, -6.0)
	if player.mode != "creative":
		player.inventory.consume_held(1)
		if it.has("returns"):
			var left := player.inventory.add_item(it["returns"], 1)
			if left > 0:
				player_drop_stack({"id": it["returns"], "n": left})


func player_drop_stack(stack: Dictionary) -> void:
	var dir := player.look_dir()
	var pos := player.eye_position() - Vector3(0, 0.3, 0) + dir * 0.4
	var vel := dir * 4.0 + Vector3(0, 1.5, 0)
	if is_server():
		entities.spawn_drop(pos, stack, vel, 1.5)
	else:
		Net.send_drop(stack, pos, vel)


# ------------------------------------------------------------------ breaking
func can_break(p: Vector3i, b: int) -> bool:
	if b == 0:
		return false
	if Registry.hardness[b] < 0.0 and player.mode != "creative":
		return false
	if player.mode == "spectator":
		return false
	if player.mode == "adventure":
		# adventure rule: blocks only yield to the proper tool
		return Registry.can_harvest(b, player.inventory.held_id()) and Registry.block(b).get("tool", "") != ""  or Registry.hardness[b] == 0.0
	return true


func spawn_block_particles(p: Vector3i, b: int, n: int) -> void:
	entities.block_particles(p, b, n)


func player_break_block(p: Vector3i) -> void:
	var b := world.get_block_v(p)
	if not can_break(p, b):
		return
	if not is_server():
		Net.send_break(p, player.inventory.held_id())
		# optimistic local prediction (server confirms or corrects with a block update)
		world.set_block(p.x, p.y, p.z, 0, true, false)
		spawn_block_particles(p, b, 14)
		Audio.play_break(Registry.block(b).get("sound", "stone"), Vector3(p) + Vector3(0.5, 0.5, 0.5))
		_after_break_local(b)
		return
	var fx := break_block(player, p, player.inventory.held_id())
	apply_effects(player, fx)
	_after_break_local(b)


func _after_break_local(b: int) -> void:
	progress.on_event("mine", Registry.block_name(b))
	if player.mode == "survival" or player.mode == "adventure":
		var it := Registry.item(player.inventory.held_id())
		if it.has("tool"):
			_damage_tool(player, 2 if it["tool"] == "sword" else 1)


## Server-side block breaking. Returns effects for the acting player.
func break_block(actor: Node, p: Vector3i, held_id: String) -> Dictionary:
	var b := world.get_block_v(p)
	if b == 0:
		return {}
	var mode: String = actor.get("mode")
	if Registry.hardness[b] < 0.0 and mode != "creative":
		return {}
	if actor is RemotePlayer and actor.eye_position().distance_to(Vector3(p) + Vector3(0.5, 0.5, 0.5)) > 9.0:
		return {"resync": p}
	var info := Registry.block(b)
	var snd: String = info.get("sound", "stone")
	var center := Vector3(p) + Vector3(0.5, 0.5, 0.5)
	# doors: remove both halves
	var door: Dictionary = info.get("door", {})
	var new_id := 0
	if Registry.block_name(b) == "ice" and mode != "creative":
		new_id = Registry.id_of("water")
	world.set_block(p.x, p.y, p.z, new_id)
	if not door.is_empty():
		var other := p + (Vector3i(0, 1, 0) if door["half"] == "lower" else Vector3i(0, -1, 0))
		if Registry.block(world.get_block_v(other)).has("door"):
			world.set_block(other.x, other.y, other.z, 0)
	entities.block_particles(p, b, 14)
	Audio.play_break(snd, center)
	if mode != "creative":
		if Registry.can_harvest(b, held_id):
			for st in Registry.block_drops(b, held_id, rng):
				entities.spawn_drop(center, st)
			var xp = info.get("xp", 0)
			if typeof(xp) == TYPE_ARRAY:
				entities.spawn_xp(center, rng.randi_range(int(xp[0]), int(xp[1])))
			elif int(xp) > 0:
				entities.spawn_xp(center, int(xp))
	if actor is Player:
		(actor as Player).add_exhaustion(0.005)
	return {}


func drop_block_items(pos: Vector3i, block: int, tool: String) -> void:
	if not is_server():
		return
	for st in Registry.block_drops(block, tool, rng):
		entities.spawn_drop(Vector3(pos) + Vector3(0.5, 0.5, 0.5), st)


func on_block_entity_removed(p: Vector3i, be: Dictionary) -> void:
	_tickers.erase(p)
	if not is_server():
		# a client only closes the screen it had open on that block
		if ui:
			ui.on_container_removed(p)
		return
	var c := Vector3(p) + Vector3(0.5, 0.5, 0.5)
	match be.get("type", ""):
		"chest":
			for s in be.get("items", []):
				if s != null:
					entities.spawn_drop(c, s)
		"furnace":
			for k in ["input", "fuel", "output"]:
				if be.get(k) != null:
					entities.spawn_drop(c, be[k])
			var xp := int(float(be.get("xp", 0.0)))
			if xp > 0:
				entities.spawn_xp(c, xp)
	if ui:
		ui.on_container_removed(p)


# ------------------------------------------------------------------ using / placing
func player_use(target: Dictionary, held_id: String) -> bool:
	if not is_server():
		if target.is_empty() and held_id == "":
			return false
		# the host validates and answers with effects (UI to open, items to consume...)
		var b: int = int(target.get("block", 0)) if not target.is_empty() else 0
		var interactive := b != 0 and Registry.block(b).has("interact") and not player.sneaking
		if interactive and Registry.block(b).get("interact", "") == "altar":
			var need := altar_need(b)
			if held_id != need[0] or player.inventory.count(need[0]) < int(need[1]):
				hud.toast(Lang.fmt("O altar pede %d× %s.", [need[1], Registry.item_display(need[0])]))
				return true
		Net.send_use(target, held_id, player.sneaking)
		return Registry.item_block(held_id) > 0 or Registry.item(held_id).has("places") or interactive or Registry.item(held_id).has("use")
	var fx := use_item(player, target, held_id)
	apply_effects(player, fx)
	return fx.get("ok", false)


## Server-side item/block use for any actor. Returns an effects dictionary.
func use_item(actor: Node, target: Dictionary, held_id: String) -> Dictionary:
	var mode: String = actor.get("mode")
	var sneaking: bool = actor.get("sneaking")
	var creative := mode == "creative"
	var it := Registry.item(held_id)
	if mode == "spectator":
		return {}
	if actor is RemotePlayer and not target.is_empty():
		if actor.eye_position().distance_to(Vector3(target["pos"]) + Vector3(0.5, 0.5, 0.5)) > 9.0:
			return {"resync": target["pos"]}
	# 1) interactive blocks
	if not target.is_empty():
		var p: Vector3i = target["pos"]
		var b: int = target["block"]
		var info := Registry.block(b)
		if info.has("interact") and (not sneaking or held_id == ""):
			var r := _interact_block(actor, p, b, held_id)
			if not r.is_empty():
				r["ok"] = true
				return r
	# 2) item behaviours
	var use: String = it.get("use", "")
	match use:
		"bone_meal":
			if not target.is_empty() and world.bone_meal(target["pos"]):
				entities.burst(Vector3(target["pos"]) + Vector3(0.5, 1, 0.5), Color(0.5, 1.0, 0.5), 10, 1.5)
				return {"ok": true, "consume": 0 if creative else 1}
			return {}
		"bucket":
			var hit := world.raycast(actor.eye_position(), actor.look_dir(), 5.0, true)
			if not hit.is_empty():
				var lb: int = hit["block"]
				if Registry.liquid[lb] != 0 and Registry.liquid_level[lb] == 0:
					var hp: Vector3i = hit["pos"]
					world.set_block(hp.x, hp.y, hp.z, 0)
					Audio.play("splash", Vector3(hp), -4.0)
					var full := "water_bucket" if Registry.liquid[lb] == 1 else "lava_bucket"
					return {"ok": true, "consume": 0 if creative else 1, "give": [] if creative else [{"id": full, "n": 1}]}
			return {}
		"place_liquid":
			if target.is_empty():
				return {}
			var q: Vector3i = target["pos"] + target["normal"]
			var cur := world.get_block_v(q)
			if cur == 0 or Registry.replaceable[cur] != 0 or Registry.liquid[cur] != 0:
				var lid := Registry.id_of(it.get("places", "water"))
				if world.dimension == Voxel.DIM_VOLCANIC and lid == Registry.id_of("water"):
					Audio.play("fizz", Vector3(q))
					entities.burst(Vector3(q) + Vector3(0.5, 0.5, 0.5), Color(0.9, 0.9, 0.9), 12, 2.0)
				else:
					world.set_block(q.x, q.y, q.z, lid)
					world.schedule_liquid(q)
					Audio.play("splash", Vector3(q), -4.0)
				return {"ok": true, "replace": null if creative else {"id": it.get("returns", "bucket"), "n": 1}, "keep": creative}
			return {}
		"drink_milk":
			if actor is Player:
				(actor as Player).effects.clear()
				(actor as Player).absorption = 0.0
			else:
				Net.send_effect(actor.peer_id, "clear", 0.0, 0)
			Audio.play("drink", actor.position)
			return {"ok": true, "replace": null if creative else {"id": "bucket", "n": 1}, "keep": creative}
		"throw_egg":
			var d: Vector3 = actor.look_dir()
			entities.spawn_projectile("egg", actor.eye_position() + d * 0.5, d * 16.0, 0.0, actor)
			return {"ok": true, "consume": 0 if creative else 1}
		"xp_bottle":
			var d: Vector3 = actor.look_dir()
			entities.spawn_xp(actor.eye_position() + d * 1.5, rng.randi_range(3, 11))
			Audio.play("fizz", actor.position, -4.0)
			return {"ok": true, "consume": 0 if creative else 1}
		"ignite":
			if not target.is_empty():
				var q: Vector3i = target["pos"]
				var fb := world.get_block_v(q)
				if Registry.block_name(fb) == "furnace":
					var be := world.get_block_entity(q)
					if not be.is_empty():
						be["burn"] = maxf(float(be.get("burn", 0.0)), 20.0)
						be["burn_max"] = 20.0
				entities.burst(Vector3(q) + Vector3(0.5, 1.0, 0.5), Color(1.0, 0.6, 0.2), 10, 1.5)
				Audio.play("ignite", Vector3(q))
				return {"ok": true, "damage_tool": 0 if creative else 1}
			return {}
	# armour: equip
	if it.has("armor_slot"):
		return {"ok": true, "equip": int(it["armor_slot"])}
	# tools on blocks: hoe tills, shovel makes paths
	if not target.is_empty() and it.has("tool") and mode != "adventure":
		var p: Vector3i = target["pos"]
		var bn := Registry.block_name(world.get_block_v(p))
		var above := world.get_block(p.x, p.y + 1, p.z)
		if it["tool"] == "hoe" and (bn == "grass" or bn == "dirt" or bn == "path") and above == 0:
			world.set_block(p.x, p.y, p.z, Registry.id_of("farmland"))
			Audio.play_place("dirt", Vector3(p))
			return {"ok": true, "damage_tool": 0 if creative else 1}
		if it["tool"] == "shovel" and bn == "grass" and above == 0:
			world.set_block(p.x, p.y, p.z, Registry.id_of("path"))
			Audio.play_place("grass", Vector3(p))
			return {"ok": true, "damage_tool": 0 if creative else 1}
	# placing blocks
	if not target.is_empty():
		var r := _place(actor, target, held_id)
		if not r.is_empty():
			return r
	return {}


func _interact_block(actor: Node, p: Vector3i, b: int, held_id: String) -> Dictionary:
	var info := Registry.block(b)
	match info.get("interact", ""):
		"door":
			world.toggle_door(p)
			var nb := world.get_block_v(p)
			var opened: bool = Registry.block(nb).get("door", {}).get("open", false)
			Audio.play("door_open" if opened else "door_close", Vector3(p) + Vector3(0.5, 0.5, 0.5))
			return {"swing": true}
		"crafting_table":
			return {"open": {"ui": "crafting", "pos": p}}
		"chest":
			var be := world.get_block_entity(p)
			if be.is_empty() or be.get("type") != "chest":
				be = {"type": "chest", "items": _empty_slots(27)}
				world.set_block_entity(p, be)
			Audio.play("chest_open", Vector3(p) + Vector3(0.5, 0.5, 0.5))
			return {"open": {"ui": "chest", "pos": p, "data": be.duplicate(true)}}
		"furnace":
			var be := _ensure_furnace(p)
			return {"open": {"ui": "furnace", "pos": p, "data": be.duplicate(true)}}
		"sign":
			if actor.get("mode") == "adventure":
				return {"msg": "No modo aventura as placas não podem ser editadas."}
			var be := world.get_block_entity(p)
			if be.get("type", "") != "sign":
				be = {"type": "sign", "block": Registry.block_name(b), "lines": SignTexts.clean_lines([])}
				world.set_block_entity(p, be)
			return {"open": {"ui": "sign", "pos": p, "data": be.duplicate(true)}}
		"bed":
			return _use_bed(actor, p)
		"altar":
			return _use_altar(actor, p, b, held_id)
	return {}


func _empty_slots(n: int) -> Array:
	var a: Array = []
	a.resize(n)
	return a


func _ensure_furnace(p: Vector3i) -> Dictionary:
	var be := world.get_block_entity(p)
	if be.is_empty() or be.get("type") != "furnace":
		be = {"type": "furnace", "input": null, "fuel": null, "output": null, "burn": 0.0, "burn_max": 0.0, "cook": 0.0, "xp": 0.0,
			"block": Registry.block_name(world.get_block_v(p))}
		world.set_block_entity(p, be)
	_tickers[p] = "furnace"
	return be


func _use_bed(actor: Node, p: Vector3i) -> Dictionary:
	var sp := Vector3(p) + Vector3(0.5, 1.1, 0.5)
	if world.dimension != Voxel.DIM_OVERWORLD:
		return {"msg": "As camas não funcionam nesta dimensão!", "ok": true}
	if actor is Player:
		(actor as Player).spawn_point = sp
	else:
		actor.player_data["spawn"] = [sp.x, sp.y, sp.z]
	if not sky.is_night():
		return {"msg": "Ponto de renascimento definido. Você só pode dormir à noite.", "ok": true}
	for e in entities.entities:
		if e is Mob and e.hostile and not e.dead and e.position.distance_to(sp) < 8.0:
			return {"msg": "Você não pode dormir agora: há monstros por perto!", "ok": true}
	_sleep_req[str(actor.get("player_name"))] = Time.get_ticks_msec()
	var all_asleep := true
	for pl in all_players():
		var t: int = _sleep_req.get(str(pl.get("player_name")), -100000)
		if Time.get_ticks_msec() - t > 8000:
			all_asleep = false
	if all_asleep:
		sky.time_of_day = 0.0
		sky.day_count += 1
		_sleep_req.clear()
		progress.on_event("sleep", "")
		announce("Todos dormiram. Bom dia!")
		if ui:
			ui.fade_sleep()
		return {"ok": true}
	return {"msg": "Aguardando os outros jogadores dormirem...", "ok": true}


## [item, count] an altar block asks for.
static func altar_need(b: int) -> Array:
	var boss: String = Registry.block(b).get("altar", "")
	return {"magma_golem": ["ember_shard", 8], "void_warden": ["starlight_gem", 3]}.get(boss, ["", 0]) as Array


## How many of `id` the actor carries. Remote players: the last inventory
## snapshot their client reported (see the trust model in DEVELOPMENT.md).
func _actor_count(actor: Node, id: String) -> int:
	if actor is Player:
		return (actor as Player).inventory.count(id)
	var inv = actor.get("player_data").get("inv", {}) if actor.get("player_data") is Dictionary else {}
	var n := 0
	if inv is Dictionary:
		for k in ["slots", "armor"]:
			for st in inv.get(k, []):
				if st is Dictionary and st.get("id", "") == id:
					n += int(st.get("n", 0))
	return n


func _use_altar(actor: Node, p: Vector3i, b: int, held_id: String) -> Dictionary:
	var boss: String = Registry.block(b).get("altar", "")
	var need := altar_need(b)
	if active_boss != null and is_instance_valid(active_boss) and not active_boss.dead:
		return {"msg": "O guardião deste lugar já despertou!"}
	if difficulty == "peaceful":
		return {"msg": "Os chefes não despertam no modo Pacífico."}
	if held_id != need[0] or _actor_count(actor, need[0]) < int(need[1]):
		return {"msg": Lang.fmt("O altar pede %d× %s.", [need[1], Registry.item_display(need[0])])}
	var pos := Vector3(p) + Vector3(0.5, 1.2, 4.5)
	var m: Mob = entities.spawn_mob(boss, pos, {"arena": [pos.x, pos.y, pos.z]})
	active_boss = m
	Audio.play("boss_spawn", pos)
	entities.burst(pos + Vector3(0, 1.5, 0), Color(1.0, 0.5, 0.2) if boss == "magma_golem" else Color(0.5, 0.9, 1.0), 30, 6.0)
	announce("%s despertou!", [[MobFactory.source_name(boss)]])
	return {"consume": int(need[1]), "need": need[0]}


## What placing the held item on the target would do, without changing anything.
## {} when the item places nothing there. Otherwise "pos", "block" (id), "name",
## "facing", "upper" ([pos, id] of a door's top half, or null), "ok" and, when
## the spot is not allowed, "why". Used to place, for the preview while
## building, and by the host to validate other players.
func plan_place(actor: Node, target: Dictionary, held_id: String) -> Dictionary:
	if held_id == "" or target.is_empty():
		return {}
	var it := Registry.item(held_id)
	var places: String = it.get("places", "")
	var bid := Registry.item_block(held_id)
	if bid <= 0 and places == "":
		return {}
	var tp: Vector3i = target["pos"]
	var tb: int = target["block"]
	var normal: Vector3i = target["normal"]
	var q := tp + normal
	if Registry.replaceable[tb] != 0 and Registry.liquid[tb] == 0:
		q = tp      # replace tall grass etc.
	if q.y < 1 or q.y >= Voxel.HEIGHT - 1:
		return {}
	var cur := world.get_block_v(q)
	if cur != 0 and Registry.replaceable[cur] == 0 and Registry.liquid[cur] == 0:
		return {}
	var look: Vector3 = actor.look_dir()
	var plan := {"pos": q, "facing": _facing_from_look(look), "upper": null, "ok": true, "why": ""}
	var nm := ""
	match places:
		"door":
			var axis := "x" if absf(look.z) > absf(look.x) else "z"
			var up := q + Vector3i(0, 1, 0)
			var ub := world.get_block_v(up)
			plan["upper"] = [up, Registry.id_of("door_%s_closed_upper" % axis)]
			plan["name"] = "door_%s_closed_lower" % axis
			plan["block"] = Registry.id_of(plan["name"])
			if ub != 0 and Registry.replaceable[ub] == 0:
				plan["why"] = "Não há espaço para a porta."
			elif Registry.solid[world.get_block(q.x, q.y - 1, q.z)] == 0:
				plan["why"] = "A porta precisa de chão firme."
			elif _blocked_by_entity(q) or _blocked_by_entity(up):
				plan["why"] = "Há alguém no caminho."
			plan["ok"] = plan["why"] == ""
			return plan
		"ladder", "vine":
			if places == "vine" and Registry.block(tb).get("hangs", false):
				# tapping a vine makes it one block longer
				q = tp + Vector3i(0, -1, 0)
				plan["pos"] = q
				nm = Registry.block_name(tb)
				var under := world.get_block_v(q)
				if q.y < 1 or (under != 0 and Registry.replaceable[under] == 0):
					return {}
			else:
				var dirs := {Vector3i(0, 0, 1): "n", Vector3i(-1, 0, 0): "e", Vector3i(0, 0, -1): "s", Vector3i(1, 0, 0): "w"}
				if not dirs.has(normal):
					return {}
				nm = places + "_" + dirs[normal]
				var wall := world.get_block_v(q - normal)
				if Registry.solid[wall] == 0 or Registry.liquid[wall] != 0:
					plan["why"] = "A escada precisa de uma parede firme." if places == "ladder" else "O cipó precisa de uma parede firme."
		"sign":
			if normal.y == 0:
				# on the side of a block, its text facing out
				var face := {Vector3i(0, 0, 1): "s", Vector3i(0, 0, -1): "n", Vector3i(1, 0, 0): "e", Vector3i(-1, 0, 0): "w"}
				if not face.has(normal):
					return {}
				nm = "wall_sign_" + face[normal]
				var wall := world.get_block_v(q - normal)
				if Registry.solid[wall] == 0 or Registry.liquid[wall] != 0:
					plan["why"] = "A placa precisa de uma parede firme."
			elif normal.y > 0:
				# standing on a block, its text towards the player
				if absf(look.x) > absf(look.z):
					nm = "sign_w" if look.x > 0 else "sign_e"
				else:
					nm = "sign_n" if look.z > 0 else "sign_s"
			else:
				return {}
		"oak_stairs", "cobblestone_stairs":
			var d := "n"
			if absf(look.x) > absf(look.z):
				d = "e" if look.x > 0 else "w"
			else:
				d = "s" if look.z > 0 else "n"
			nm = places + "_" + d
		"":
			nm = Registry.block_name(bid)
		_:
			nm = places
	var nid := Registry.id_of(nm)
	if nid <= 0:
		return {}
	plan["block"] = nid
	plan["name"] = nm
	if plan["why"] == "":
		var info := Registry.block(nid)
		# support rules
		var below := world.get_block(q.x, q.y - 1, q.z)
		var bname := Registry.block_name(below)
		if info.has("crop") and bname != "farmland":
			plan["why"] = "Sementes só crescem em terra arada."
		elif info.get("sapling", false) and not (bname in ["grass", "dirt", "snowy_grass", "mystic_grass", "farmland", "mud"]):
			plan["why"] = "Mudas precisam de terra ou grama embaixo."
		elif info.get("render", "") == "cross" and not info.has("crop") and not info.get("sapling", false) \
				and (Registry.solid[below] == 0 or Registry.opaque[below] == 0):
			plan["why"] = "Precisa de um bloco firme embaixo."
		elif info.get("needs_support", false) and Registry.solid[below] == 0 and not (nm == "torch" and Registry.solid[tb] != 0):
			plan["why"] = "Precisa de um bloco firme embaixo."
		elif Registry.solid[nid] != 0 and _blocked_by_entity(q):
			plan["why"] = "Há alguém no caminho."
	plan["ok"] = plan["why"] == ""
	return plan


func _place(actor: Node, target: Dictionary, held_id: String) -> Dictionary:
	var plan := plan_place(actor, target, held_id)
	if plan.is_empty() or not plan["ok"]:
		return {}
	var mode: String = actor.get("mode")
	var q: Vector3i = plan["pos"]
	var nid: int = plan["block"]
	var nm: String = plan["name"]
	var info := Registry.block(nid)
	if plan["upper"] != null:     # door: both halves
		var up: Vector3i = plan["upper"][0]
		world.set_block(q.x, q.y, q.z, nid)
		world.set_block(up.x, up.y, up.z, int(plan["upper"][1]))
		Audio.play_place("wood", Vector3(q))
		if actor is Player:
			progress.on_event("place", nm)
		return {"ok": true, "consume": 0 if mode == "creative" else 1}
	var meta_v := -1
	world.set_block(q.x, q.y, q.z, nid)
	if Registry.front_tex[nid] >= 0:
		world.set_block_meta(q, int(plan["facing"]))
		meta_v = int(plan["facing"])
	var fx := {"ok": true, "consume": 0 if mode == "creative" else 1, "meta": meta_v}
	if nm == "chest":
		world.set_block_entity(q, {"type": "chest", "items": _empty_slots(27)})
	elif nm == "furnace":
		_ensure_furnace(q)
	elif info.has("sign"):
		# a new sign opens its text editor for whoever placed it
		var be := {"type": "sign", "block": nm, "lines": SignTexts.clean_lines([])}
		world.set_block_entity(q, be)
		fx["open"] = {"ui": "sign", "pos": q, "data": be.duplicate(true)}
	Audio.play_place(info.get("sound", "stone"), Vector3(q) + Vector3(0.5, 0.5, 0.5))
	if actor is Player:
		progress.on_event("place", nm)
	return fx


static func _facing_from_look(look: Vector3) -> int:
	# front faces the player: opposite of the look direction
	var f := -look
	if absf(f.x) > absf(f.z):
		return 1 if f.x > 0 else 3
	return 0 if f.z > 0 else 2


func _blocked_by_entity(q: Vector3i) -> bool:
	var box := AABB(Vector3(q), Vector3.ONE)
	for p in all_players():
		if p.alive and p.aabb().intersects(box.grow(-0.01)):
			return true
	for e in entities.entities:
		if e is Mob and not e.dead and e.aabb().intersects(box.grow(-0.01)):
			return true
	return false


## Applies an effects dictionary to the local player's inventory and UI.
func apply_effects(p: Player, fx: Dictionary) -> void:
	if fx.is_empty():
		return
	var inv := p.inventory
	if fx.has("need"):
		inv.remove(fx["need"], int(fx.get("consume", 1)))
	elif int(fx.get("consume", 0)) > 0:
		inv.consume_held(int(fx["consume"]))
	if fx.has("replace") and not fx.get("keep", false):
		inv.set_slot(inv.selected, fx["replace"])
	for st in fx.get("give", []):
		var left := inv.add_stack(st)
		if left > 0:
			var d: Dictionary = st.duplicate()
			d["n"] = left
			player_drop_stack(d)
	if int(fx.get("damage_tool", 0)) > 0:
		_damage_tool(p, int(fx["damage_tool"]))
	if fx.has("equip"):
		var slot := int(fx["equip"])
		var held = inv.held()
		var old = inv.armor[slot]
		inv.armor[slot] = held
		inv.set_slot(inv.selected, old)
		Audio.play("place_metal", p.position, -6.0)
	if fx.has("msg"):
		hud.toast(str(fx["msg"]))
	if fx.has("open"):
		ui.open_block_ui(fx["open"])
	if fx.has("mount") and fx.has("uid"):
		var e = entities.by_uid.get(int(fx["uid"]))
		if e != null:
			mount(e)
	if fx.has("trade_open"):
		ui.open_trade(fx["trade_open"])
	if fx.get("tamed", false):
		progress.on_event("tame", "")
	if fx.has("resync"):
		pass


func _damage_tool(p: Player, n: int) -> void:
	if p.mode == "creative" or n <= 0:
		return
	if p.inventory.damage_held(n):
		Audio.play("break_metal", p.position, -4.0)
		hud.toast("Sua ferramenta quebrou!")


func mount(e: Node) -> void:
	if e is Mob and (e as Mob).def.get("rideable", false):
		player.riding = e
		(e as Mob).rider = player


# ------------------------------------------------------------------ entity interaction
func player_interact_entity(e: Node) -> void:
	if not (e is Mob):
		return
	if not is_server():
		Net.send_interact(e.uid, player.inventory.held_id())
		return
	var fx := interact_entity(player, e, player.inventory.held_id())
	apply_effects(player, fx)


func interact_entity(actor: Node, e: Mob, held_id: String) -> Dictionary:
	if e.dead or e.dying > 0.0:
		return {}
	if held_id == "flint_and_steel":
		e.ignite(5.0)
		Audio.play("ignite", e.position)
		return {"damage_tool": 1}
	var fx := e.interact(actor, held_id)
	var creative: bool = actor.get("mode") == "creative"
	if creative and fx.has("consume"):
		fx.erase("consume")
	if fx.has("mount"):
		fx["uid"] = e.uid
		if actor is RemotePlayer:
			fx.erase("mount")
			fx["msg"] = fx.get("msg", "Montaria disponível apenas para o anfitrião nesta versão.")
	if fx.get("trade", false):
		fx.erase("trade")
		var v := e as Villager
		fx["trade_open"] = {"uid": v.uid, "line": v.dialogue_line(), "profession": v.profession_name(), "trades": v.available_trades(), "level": v.level}
	if e.tamed and e.owner_name == str(actor.get("player_name")) and fx.has("msg") and str(fx["msg"]).ends_with("domesticado!"):
		fx["tamed"] = true
	return fx


## Trade with a villager: validates the inventory of the local player (or
## trusts the remote client, which validated on its side).
func trade(actor: Node, uid: int, index: int) -> bool:
	var v = entities.by_uid.get(uid)
	if v == null or not (v is Villager):
		return false
	var trades: Array = v.trades
	if index < 0 or index >= trades.size():
		return false
	var t: Dictionary = trades[index]
	if actor is Player:
		var inv := (actor as Player).inventory
		if inv.count(t["give"]) < int(t["give_count"]):
			return false
		if not v.do_trade(index):
			return false
		inv.remove(t["give"], int(t["give_count"]))
		var left := inv.add_item(t["get"], int(t["get_count"]))
		if left > 0:
			player_drop_stack({"id": t["get"], "n": left})
		progress.on_event("trade", "")
		entities.spawn_xp(v.position + Vector3(0, 1, 0), rng.randi_range(1, 3))
		return true
	return v.do_trade(index)


# ------------------------------------------------------------------ block entities
func on_chunk_loaded(ch: Chunk) -> void:
	for p in ch.block_entities:
		var t: String = ch.block_entities[p].get("type", "")
		if t == "furnace" or t == "spawner":
			_tickers[p] = t
	if is_server():
		_restore_chunk_entities(ch.key)


func on_chunk_unloaded(ch: Chunk) -> void:
	for p in ch.block_entities:
		_tickers.erase(p)
	if is_server():
		_stash_chunk_entities(ch.key)


func spawn_structure_mobs(pending: Array, w: World) -> void:
	for d in pending:
		var uid := str(d.get("uid", ""))
		if uid != "" and w.spawned_uids.has(uid):
			continue
		if uid != "":
			w.spawned_uids[uid] = true
		var t := str(d.get("type", ""))
		if MobFactory.TYPES.get(t, {}).get("ai", "") == "hostile" and difficulty == "peaceful":
			continue
		var p: Array = d["pos"]
		entities.spawn_mob(t, Vector3(p[0], p[1], p[2]), d)


func _tick_block_entities(dt: float) -> void:
	for p in _tickers.keys():
		var be := world.get_block_entity(p)
		if be.is_empty():
			_tickers.erase(p)
			continue
		match _tickers[p]:
			"furnace":
				_tick_furnace(p, be, dt)
			"spawner":
				_tick_spawner(p, be, dt)


func _tick_furnace(p: Vector3i, be: Dictionary, dt: float) -> void:
	var input = be.get("input")
	var recipe: Dictionary = Registry.smelt_result(input["id"]) if input != null else {}
	var out = be.get("output")
	var can_cook: bool = not recipe.is_empty() and (out == null or (out["id"] == recipe["output"] and int(out["n"]) < Registry.max_stack(out["id"])))
	var changed := false
	if float(be.get("burn", 0.0)) <= 0.0 and can_cook:
		var fuel = be.get("fuel")
		if fuel != null and Registry.fuel_value(fuel["id"]) > 0.0:
			var fv := Registry.fuel_value(fuel["id"])
			be["burn"] = fv
			be["burn_max"] = fv
			var ret: String = Registry.item(fuel["id"]).get("returns", "")
			fuel["n"] = int(fuel["n"]) - 1
			be["fuel"] = fuel if int(fuel["n"]) > 0 else ({"id": ret, "n": 1} if ret != "" else null)
			changed = true
	var burning := float(be.get("burn", 0.0)) > 0.0
	if burning:
		be["burn"] = float(be["burn"]) - dt
		if can_cook:
			be["cook"] = float(be.get("cook", 0.0)) + dt
			if float(be["cook"]) >= float(recipe.get("time", 10.0)):
				be["cook"] = 0.0
				input["n"] = int(input["n"]) - 1
				be["input"] = input if int(input["n"]) > 0 else null
				if out == null:
					be["output"] = {"id": recipe["output"], "n": 1}
				else:
					out["n"] = int(out["n"]) + 1
				be["xp"] = float(be.get("xp", 0.0)) + float(recipe.get("xp", 0.1))
				changed = true
		else:
			be["cook"] = 0.0
	else:
		be["cook"] = maxf(0.0, float(be.get("cook", 0.0)) - dt * 2.0)
	# lit / unlit block swap (keeps orientation and the block entity)
	var b := world.get_block_v(p)
	var lit := float(be.get("burn", 0.0)) > 0.0
	var want := "furnace_lit" if lit else "furnace"
	if Registry.block_name(b) != want and (Registry.block_name(b) == "furnace" or Registry.block_name(b) == "furnace_lit"):
		var m := world.get_block_meta(p)
		be["block"] = want
		world.set_block(p.x, p.y, p.z, Registry.id_of(want))
		world.set_block_meta(p, m)
		world.set_block_entity(p, be)
	if changed:
		world.set_block_entity(p, be)
	if ui:
		ui.on_container_tick(p, be)
	if kind == "host":
		Net.push_container(p, be)


func _tick_spawner(p: Vector3i, be: Dictionary, dt: float) -> void:
	if difficulty == "peaceful":
		return
	var c := Vector3(p) + Vector3(0.5, 0.5, 0.5)
	var near := false
	for pl in all_players():
		if pl.alive and pl.position.distance_to(c) < 16.0:
			near = true
	if not near:
		return
	be["cooldown"] = float(be.get("cooldown", 0.0)) - dt
	if float(be["cooldown"]) > 0.0:
		return
	be["cooldown"] = rng.randf_range(10.0, 20.0)
	var type := str(be.get("mob", "zombie"))
	var count := 0
	for e in entities.entities:
		if e is Mob and e.type_name == type and e.position.distance_to(c) < 10.0:
			count += 1
	if count >= 5:
		return
	for i in rng.randi_range(1, 3):
		var q := _spawner_spot(p)
		if q.y > -1000:
			var m: Mob = entities.spawn_mob(type, Vector3(q) + Vector3(0.5, 0, 0.5), {"natural": true})
			if m:
				entities.burst(m.center(), Color(0.8, 0.3, 0.2), 10, 2.0)


## A free spot for a spawner's creature: a random column within 3 blocks,
## searched from just above the spawner down to two blocks below it, so a
## spawner standing on a floor finds that floor (the old single random
## height missed it two times out of three).
func _spawner_spot(p: Vector3i) -> Vector3i:
	for tries in 8:
		var x := p.x + rng.randi_range(-3, 3)
		var z := p.z + rng.randi_range(-3, 3)
		for y in range(p.y + 1, p.y - 3, -1):
			if Vector3i(x, y, z) != p and Pathfinder.standable(world, x, y, z, 2, true):
				return Vector3i(x, y, z)
	return Vector3i(0, -10000, 0)


## The sign editor's "Pronto": sends the text to the host, or applies it here.
func set_sign_text(p: Vector3i, lines: Array) -> void:
	if kind == "client":
		Net.send_sign(p, SignTexts.clean_lines(lines))
	else:
		apply_sign_text(player, p, lines)


## Host side: new text for the sign at p, written by actor. Refused (false)
## when there is no sign there, the actor is too far away, or the game mode
## does not allow changing the world.
func apply_sign_text(actor: Node, p: Vector3i, lines: Array) -> bool:
	var be := world.get_block_entity(p)
	if be.get("type", "") != "sign":
		return false
	var mode: String = actor.get("mode")
	if mode == "spectator" or mode == "adventure":
		return false
	if actor.eye_position().distance_to(Vector3(p) + Vector3(0.5, 0.5, 0.5)) > 9.0:
		return false
	be["lines"] = SignTexts.clean_lines(lines)
	world.set_block_entity(p, be)
	if kind == "host":
		Net.push_container(p, be)
	return true


## Container contents changed by a UI (local) or a remote client.
func set_container(p: Vector3i, data: Dictionary) -> void:
	var be := world.get_block_entity(p)
	if be.is_empty():
		return
	for k in data:
		be[k] = data[k]
	world.set_block_entity(p, be)
	if be.get("type") == "furnace":
		_tickers[p] = "furnace"
	if kind == "host":
		Net.push_container(p, be)


func take_furnace_xp(p: Vector3i, who: Node) -> void:
	var be := world.get_block_entity(p)
	var xp := int(float(be.get("xp", 0.0)))
	if xp > 0:
		be["xp"] = float(be["xp"]) - xp
		give_xp_to(who, xp)
	progress.on_event("smelt", str(be.get("output", {}).get("id", "")) if be.get("output") != null else "iron_ingot")


# ------------------------------------------------------------------ portals
func _check_portal(dt: float) -> void:
	_portal_cd -= dt
	if traveling or _portal_cd > 0.0 or not player.alive:
		_portal_t = 0.0
		return
	var b := world.block_at_pos(player.position + Vector3(0, 0.5, 0))
	var portal: String = Registry.block(b).get("portal", "")
	if portal == "":
		b = world.block_at_pos(player.position + Vector3(0, 1.5, 0))
		portal = Registry.block(b).get("portal", "")
	if portal == "":
		_portal_t = 0.0
		ui.set_portal_overlay(0.0)
		return
	_portal_t += dt
	ui.set_portal_overlay(clampf(_portal_t / 2.0, 0.0, 1.0))
	if _portal_t >= 2.0:
		_portal_t = 0.0
		_portal_cd = 5.0
		ui.set_portal_overlay(0.0)
		var dest := portal if world.dimension != portal else Voxel.DIM_OVERWORLD
		if kind == "client":
			Net.send_portal(dest)
			hud.toast("Pedindo ao anfitrião para viajar...")
		else:
			travel_to(dest)


# ------------------------------------------------------------------ death
func _on_player_died(cause: String) -> void:
	var reason := death_reason(cause)
	ui.show_death(Lang.fmt("%s %s", [player.player_name, reason]))
	Audio.play("death", null)
	if player.mode != "creative" and not bool(rules.get("keep_inventory", false)):
		for st in player.inventory.all_stacks():
			var vel := Vector3(rng.randf_range(-3, 3), rng.randf_range(2, 5), rng.randf_range(-3, 3))
			if is_server():
				entities.spawn_drop(player.position + Vector3(0, 1, 0), st, vel, 1.0)
			else:
				Net.send_drop(st, player.position + Vector3(0, 1, 0), vel)
		player.inventory.clear()
		var xp_drop := mini(player.xp_total, player.xp_level * 7)
		if is_server():
			entities.spawn_xp(player.position + Vector3(0, 1, 0), xp_drop)
		player.xp_total = 0
		player.add_xp(0)
	if net_active():
		if kind == "host":
			announce_death(player.player_name, cause)
		else:
			Net.send_death(cause)


## Tells everyone how a player died (the host, for itself and its clients).
func announce_death(who: String, cause: String) -> void:
	var reason := death_reason(cause)
	message.emit(Lang.fmt("%s %s", [who, reason]))
	Net.broadcast_chat("", Lang.pack("%s %s", [who, reason]))


## How a player died, as a translatable piece for Lang.fmt.
static func death_reason(cause: String) -> Array:
	if cause.begins_with("mob:"):
		return ["foi derrotado por %s", [MobFactory.source_name(cause.substr(4))]]
	return [str({"fall": "caiu de um lugar alto", "lava": "tentou nadar na lava", "fire": "virou cinzas", "drown": "se afogou",
		"starve": "morreu de fome", "void": "caiu no vazio", "cactus": "foi espetado até a morte",
		"projectile": "foi atingido por um projétil", "player": "foi derrotado por outro jogador"}.get(cause, "morreu"))]


func respawn_player() -> void:
	var sp := player.spawn_point
	var valid := sp != Vector3.ZERO
	if world.dimension != Voxel.DIM_OVERWORLD:
		if kind == "client":
			player.respawn(player.position + Vector3(0, 2, 0))
			return
		player.respawn(world_spawn())
		travel_to(Voxel.DIM_OVERWORLD, sp if valid else null)
		return
	if not valid:
		sp = world_spawn()
	player.respawn(sp)
	if VoxelPhysics.intersects_solid(world, sp, 0.3, 1.8) or not valid:
		player.position = sp
		_place_on_ground = true
		loading = true
		player.frozen = true


# ------------------------------------------------------------------ net helpers (host side)
func _on_block_changed(p: Vector3i, _old: int, new_id: int) -> void:
	if kind == "host":
		Net.queue_block(p, new_id, world.get_block_meta(p))


# ------------------------------------------------------------------ entity persistence
func _key_str(k: Vector2i) -> String:
	return "%d_%d" % [k.x, k.y]


func _entity_data(e: Entity) -> Dictionary:
	var d := e.serialize()
	if e is ItemDrop:
		d["type"] = "item"
	return d


func _stash_chunk_entities(k: Vector2i) -> void:
	var dimd: Dictionary = stored_mobs.get(world.dimension, {})
	var list: Array = dimd.get(_key_str(k), [])
	for e in entities.entities.duplicate():
		if e.dead:
			continue
		if Vector2i(floori(e.position.x) >> 4, floori(e.position.z) >> 4) != k:
			continue
		if (e is Mob and (e as Mob).should_save()) or e is ItemDrop:
			list.append(_entity_data(e))
		if e is Mob or e is ItemDrop or e is XPOrb or e is Projectile:
			entities.remove_entity(e)
	if list.size() > 0:
		dimd[_key_str(k)] = list
		stored_mobs[world.dimension] = dimd


func _stash_all_entities() -> void:
	var keys: Dictionary = {}
	for e in entities.entities:
		keys[Vector2i(floori(e.position.x) >> 4, floori(e.position.z) >> 4)] = true
	for k in keys:
		_stash_chunk_entities(k)


func _restore_chunk_entities(k: Vector2i) -> void:
	var dimd: Dictionary = stored_mobs.get(world.dimension, {})
	var ks := _key_str(k)
	if not dimd.has(ks):
		return
	var list: Array = dimd[ks]
	dimd.erase(ks)
	for d in list:
		if typeof(d) != TYPE_DICTIONARY:
			continue
		var p: Array = d.get("pos", [0, 80, 0])
		var pos := Vector3(p[0], p[1] + 0.05, p[2])
		if str(d.get("type", "")) == "item":
			var dr := entities.spawn_drop(pos, d.get("stack", {"id": "stone", "n": 1}), Vector3.ZERO, 0.0)
			if dr:
				dr.lifetime = float(d.get("life", 300.0))
		else:
			if MobFactory.TYPES.get(str(d.get("type", "")), {}).get("ai", "") == "hostile" and difficulty == "peaceful":
				continue
			var m: Mob = entities.spawn_mob(str(d.get("type", "")), pos, d)
			if m is Boss:
				active_boss = m


func _mobs_path() -> String:
	return SaveManager.world_dir(meta.get("id", "")) + "/entities.json"


func _load_stored_mobs() -> void:
	var data = SaveManager.read_json_safe(_mobs_path())
	if typeof(data) == TYPE_DICTIONARY:
		stored_mobs = data


func _save_spawned_uids() -> void:
	var su: Dictionary = meta.get("spawned_uids", {})
	su[world.dimension] = world.spawned_uids.duplicate()
	meta["spawned_uids"] = su


# ------------------------------------------------------------------ saving
func save_game() -> bool:
	if not is_server() or meta.get("id", "") == "":
		return false
	var t0 := Time.get_ticks_msec()
	var n := world.save_all()
	# entities: stored (unloaded chunks) + live ones, grouped by chunk
	var out: Dictionary = stored_mobs.duplicate(true)
	var dimd: Dictionary = out.get(world.dimension, {})
	for e in entities.entities:
		if e.dead:
			continue
		if (e is Mob and (e as Mob).should_save()) or e is ItemDrop:
			var ks := _key_str(Vector2i(floori(e.position.x) >> 4, floori(e.position.z) >> 4))
			if not dimd.has(ks):
				dimd[ks] = []
			dimd[ks].append(_entity_data(e))
	out[world.dimension] = dimd
	SaveManager.write_json_safe(_mobs_path(), out)
	_save_spawned_uids()
	meta["time"] = sky.time_of_day
	meta["day"] = sky.day_count
	meta["weather"] = weather.save_state()
	meta["dimension"] = world.dimension
	meta["difficulty"] = difficulty
	meta["rules"] = rules
	meta["progress"] = progress.serialize()
	var pd := player.serialize()
	pd["dim"] = world.dimension
	pd["mode"] = player.mode
	meta["player"] = pd
	if kind == "host":
		var players: Dictionary = meta.get("players", {})
		for rp in remote_players.values():
			if not rp.player_data.is_empty():
				players[rp.player_name] = rp.player_data
		meta["players"] = players
	var ok := SaveManager.save_world_meta(meta)
	Log.info("saved world (%d chunks) in %d ms" % [n, Time.get_ticks_msec() - t0])
	if hud and ok:
		hud.show_saving()
	return ok


func quit_to_menu() -> void:
	if is_server():
		save_game()
	Net.leave()
	world.shutdown()
	Audio.stop_all()
	Game.goto_menu()


# ------------------------------------------------------------------ chat commands
func run_command(text: String, sender: String = "") -> String:
	var parts := text.strip_edges().split(" ", false)
	if parts.is_empty():
		return ""
	var cmd := parts[0].to_lower()
	var is_admin := sender == "" or sender == player.player_name
	match cmd:
		"/help", "/ajuda":
			return "Comandos: /tempo dia|noite, /clima limpo|chuva|tempestade, /modo sobrevivencia|criativo|aventura, /tp x y z, /dar item [n], /semente, /dificuldade d, /regra nome on|off, /salvar, /spawn tipo"
		"/semente", "/seed":
			return Lang.pack("Semente do mundo: %d", [int(meta.get("seed", 0))])
	if not is_admin:
		return "Apenas o anfitrião pode usar este comando."
	match cmd:
		"/tempo", "/time":
			var v := parts[1] if parts.size() > 1 else "dia"
			sky.time_of_day = {"dia": 0.05, "day": 0.05, "meiodia": 0.25, "tarde": 0.42, "noite": 0.55, "night": 0.55, "meianoite": 0.75}.get(v, 0.05)
			return "Hora alterada."
		"/clima", "/weather":
			var wk: int = {"limpo": Weather.CLEAR, "clear": Weather.CLEAR, "sol": Weather.CLEAR, "chuva": Weather.RAIN, "rain": Weather.RAIN,
				"neve": Weather.RAIN, "tempestade": Weather.THUNDER, "thunder": Weather.THUNDER}.get(parts[1] if parts.size() > 1 else "", -1)
			if wk < 0:
				return Lang.pack("Clima atual: %s. Use /clima limpo|chuva|tempestade [segundos]", [[weather.name_of()]])
			weather.set_kind(wk, float(parts[2]) if parts.size() > 2 else (900.0 if wk == Weather.CLEAR else 300.0))
			return Lang.pack("Clima: %s", [[weather.name_of()]])
		"/modo", "/gamemode":
			var m := parts[1] if parts.size() > 1 else "survival"
			var mm: String = {"sobrevivencia": "survival", "survival": "survival", "criativo": "creative", "creative": "creative",
				"aventura": "adventure", "adventure": "adventure", "espectador": "spectator", "spectator": "spectator"}.get(m, "")
			if mm == "":
				return "Modo inválido."
			player.mode = mm
			player.flying = player.flying and mm == "creative"
			hud.refresh()
			return Lang.pack("Modo de jogo: %s", [[UITheme.MODE_NAMES.get(mm, mm)]])
		"/tp":
			if parts.size() >= 4:
				player.position = Vector3(float(parts[1]), float(parts[2]), float(parts[3]))
				player.velocity = Vector3.ZERO
				return "Teletransportado."
		"/dar", "/give":
			if parts.size() >= 2 and Registry.has_item(parts[1]):
				var n := int(parts[2]) if parts.size() > 2 else 1
				player.inventory.add_item(parts[1], maxi(1, n))
				return Lang.pack("Recebeu %d× %s", [n, [Registry.item_source_name(parts[1])]])
			return "Item desconhecido."
		"/dificuldade", "/difficulty":
			if parts.size() > 1 and parts[1] in ["peaceful", "easy", "normal", "hard"]:
				difficulty = parts[1]
				if difficulty == "peaceful":
					for e in entities.entities:
						if e is Mob and (e as Mob).hostile:
							e.dead = true
				return Lang.pack("Dificuldade: %s", [[UITheme.DIFFICULTY_NAMES.get(difficulty, difficulty)]])
			return "Use: peaceful, easy, normal, hard"
		"/regra", "/gamerule":
			if parts.size() > 2 and rules.has(parts[1]):
				rules[parts[1]] = parts[2] in ["on", "true", "1", "sim"]
				return "%s = %s" % [parts[1], str(rules[parts[1]])]
			return Lang.pack("Regras: %s", [", ".join(PackedStringArray(rules.keys()))])
		"/salvar", "/save":
			return "Mundo salvo." if save_game() else "Falha ao salvar."
		"/spawn", "/invocar":
			if parts.size() > 1 and MobFactory.TYPES.has(parts[1]):
				entities.spawn_mob(parts[1], player.position + player.look_dir() * 3.0 + Vector3(0, 0.5, 0))
				return Lang.pack("Invocado: %s", [[MobFactory.source_name(parts[1])]])
			return Lang.pack("Tipos: %s", [", ".join(PackedStringArray(MobFactory.TYPES.keys()))])
		"/dimensao", "/dimension":
			if parts.size() > 1 and parts[1] in [Voxel.DIM_OVERWORLD, Voxel.DIM_VOLCANIC, Voxel.DIM_MYSTIC]:
				travel_to(parts[1])
				return "Viajando..."
	return "Comando desconhecido. Use /ajuda"
