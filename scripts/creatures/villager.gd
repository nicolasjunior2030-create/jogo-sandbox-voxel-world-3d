class_name Villager
extends Mob
## Village NPC: profession, home, daily routine (work/wander by day, go home
## at dusk and stay inside at night), flees monsters, opens doors on its
## path, talks and trades (trades unlock with villager level and restock
## every morning).

const LINES := {
	"farmer": ["O trigo está lindo este ano!", "Traga-me trigo e eu pago bem.", "Cuidado com os mortos-errantes à noite."],
	"blacksmith": ["Minha forja nunca se apaga.", "Ferro bom faz ferramenta boa.", "Precisa de uma picareta nova?"],
	"librarian": ["Os livros guardam segredos de outras dimensões.", "Dizem que há um altar de brasa no mundo vulcânico...", "Silêncio, por favor. Estou lendo."],
	"fisherman": ["O rio está cheio de peixes hoje.", "Já viu o mar à noite? É lindo.", "Troco peixe por esmeraldas!"],
	"cleric": ["Que a luz te proteja, viajante.", "Os cristais místicos curam o espírito.", "Traga-me ossos e carne podre, eu sei usá-los."],
	"butcher": ["Carne fresca, só aqui!", "Você parece com fome.", "Traga-me carvão para o defumador."],
}
const NIGHT_LINES := ["Já é tarde, devia estar em casa!", "Não gosto de sair à noite...", "Feche a porta, por favor."]

var profession := "farmer"
var home := Vector3.INF
var trades: Array = []
var trade_uses: Array = []
var level := 0
var trade_xp := 0
var _opened_door := Vector3i(0, -999, 0)
var _door_timer := 0.0
var _last_day := -1
var _talk_cd := 0.0


func configure(t: String, d: Dictionary) -> void:
	super(t, d)
	profession = (Registry.trades.keys() as Array).pick_random() if Registry.trades.size() > 0 else "farmer"
	_init_trades()


func _init_trades() -> void:
	trades = Registry.trades.get(profession, {}).get("trades", []).duplicate(true)
	trade_uses.resize(trades.size())
	trade_uses.fill(0)


func apply_data(d: Dictionary) -> void:
	super(d)
	if d.has("profession") and Registry.trades.has(str(d["profession"])):
		profession = str(d["profession"])
		_init_trades()
	variant["profession"] = profession
	if d.has("home"):
		var h: Array = d["home"]
		home = Vector3(float(h[0]) + 0.5, float(h[1]), float(h[2]) + 0.5)
	level = int(d.get("level", 0))
	trade_xp = int(d.get("txp", 0))
	var u: Array = d.get("uses", [])
	for i in mini(u.size(), trade_uses.size()):
		trade_uses[i] = int(u[i])
	persistent = true


func _ready() -> void:
	variant["profession"] = profession
	if home == Vector3.INF:
		home = position
	super()


func serialize() -> Dictionary:
	var d := super()
	d["profession"] = profession
	d["home"] = [floori(home.x), floori(home.y), floori(home.z)]
	d["level"] = level
	d["txp"] = trade_xp
	d["uses"] = trade_uses.duplicate()
	return d


func should_save() -> bool:
	return dying <= 0.0


func _think() -> void:
	var s := _session()
	if s == null:
		return
	_talk_cd -= 0.2
	# morning restock
	if s.sky.day_count != _last_day and s.sky.time_of_day < 0.3:
		_last_day = s.sky.day_count
		trade_uses.fill(0)
	# flee from monsters
	for e in manager.entities:
		if e is Mob and e.hostile and not e.dead and e.position.distance_squared_to(position) < 64.0:
			panic_time = 3.0
			panic_from = e.position
			break
	if panic_time > 0.0:
		var away := position - panic_from
		away.y = 0
		_set_goal(position + away.normalized() * 6.0, 1.6, 0.3)
		return
	var night: bool = s.sky.time_of_day > 0.47 and s.sky.time_of_day < 0.98
	if night and home != Vector3.INF:
		if position.distance_to(home) > 1.2:
			if move_goal == Vector3.INF or move_goal.distance_to(home) > 0.5:
				_go_to(home, 0.9)
		else:
			_clear_goal()
		return
	# daytime: wander around home, look at nearby players
	var p := _find_player(6.0, false)
	if p:
		look_at_pos = p.position + Vector3(0, 1.5, 0)
		if randf() < 0.4:
			_clear_goal()
			idle_time = 1.5
			return
	if home != Vector3.INF and position.distance_to(home) > 14.0:
		_go_to(home + Vector3(randf_range(-4, 4), 0, randf_range(-4, 4)), 0.7)
		return
	_wander()


func _go_to(p: Vector3, spd: float) -> void:
	_set_goal(p, spd, 0.6)
	path = Pathfinder.find(world, position, p, 2, 500, 3, true, true)
	Pathfinder._doors = false


func _steer(dt: float) -> void:
	# open closed doors that are on the path
	if not path.is_empty():
		var wp: Vector3 = path[0]
		var c := Vector3i(floori(wp.x), floori(wp.y + 0.05), floori(wp.z))
		var b := world.get_block_v(c)
		var dd: Dictionary = Registry.block(b).get("door", {})
		if not dd.is_empty() and not dd["open"] and position.distance_to(wp) < 2.0:
			world.toggle_door(c)
			Audio.play("door_open", Vector3(c) + Vector3(0.5, 0.5, 0.5), -6.0)
			_opened_door = c
			_door_timer = 2.5
	if _door_timer > 0.0:
		_door_timer -= dt
		if _door_timer <= 0.0:
			var b := world.get_block_v(_opened_door)
			var dd: Dictionary = Registry.block(b).get("door", {})
			var inside := Vector3(_opened_door) + Vector3(0.5, 0, 0.5)
			if not dd.is_empty() and dd["open"]:
				if position.distance_to(inside) > 1.2:
					world.toggle_door(_opened_door)
					Audio.play("door_close", inside, -6.0)
				else:
					_door_timer = 1.0
	super(dt)


func available_trades() -> Array:
	var out: Array = []
	for i in trades.size():
		var t: Dictionary = trades[i]
		if int(t.get("level", 0)) <= level:
			out.append({"index": i, "trade": t, "uses": trade_uses[i], "max": 8})
	return out


func do_trade(index: int) -> bool:
	if index < 0 or index >= trades.size():
		return false
	if trade_uses[index] >= 8 or int(trades[index].get("level", 0)) > level:
		return false
	trade_uses[index] += 1
	trade_xp += 1
	if trade_xp >= (level + 1) * 6 and level < 2:
		level += 1
		trade_xp = 0
		if manager:
			manager.burst(center() + Vector3(0, 0.8, 0), Color(0.3, 1.0, 0.4), 14, 2.0)
	return true


func dialogue_line() -> String:
	var s := _session()
	if s and s.sky.is_night():
		return NIGHT_LINES.pick_random()
	return (LINES.get(profession, ["Olá!"]) as Array).pick_random()


func profession_name() -> String:
	return Registry.trades.get(profession, {}).get("display", profession)


func interact(player: Node, _held_id: String) -> Dictionary:
	look_at_pos = player.position + Vector3(0, 1.5, 0)
	_clear_goal()
	idle_time = 6.0
	if baby:
		return {"msg": "O pequeno aldeão sorri para você."}
	Audio.play_mob("villager", "idle", center())
	return {"trade": true}
