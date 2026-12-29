extends Node
## Global game flow: creating / starting worlds, hosting, joining and
## returning to the main menu. Holds the data handed from the menu to the
## game scene.

const GAME_SCENE := "res://scenes/world/game.tscn"
const MENU_SCENE := "res://scenes/ui/main_menu.tscn"

const MODES := ["survival", "creative", "adventure", "peaceful"]
const DIFFICULTIES := ["peaceful", "easy", "normal", "hard"]

var world_meta: Dictionary = {}
var session_kind := "single"           # single | host | client
var client_player_data: Dictionary = {}
var menu_message := ""                 # shown by the main menu after returning
## Set when the connection to a server dropped: the main menu keeps trying to
## join it again. {"address", "port", "tries", "max"}
var reconnect: Dictionary = {}


func _ready() -> void:
	get_tree().auto_accept_quit = false
	# Android Back opens the pause menu / goes back instead of closing the app
	get_tree().quit_on_go_back = false
	get_tree().root.close_requested.connect(_on_close)


func _on_close() -> void:
	# the game scene saves itself on NOTIFICATION_WM_CLOSE_REQUEST
	Net.leave()
	await get_tree().process_frame
	get_tree().quit()


## Creates a world from the creation form and returns its id.
## params: name, seed (String or int), mode, difficulty, world_type,
## structures, caves, biome_scale, keep_inventory, cheats
func create_world(params: Dictionary) -> String:
	var seed_text := str(params.get("seed", "")).strip_edges()
	var seed_value := parse_seed(seed_text)
	var mode := str(params.get("mode", "survival"))
	var difficulty := str(params.get("difficulty", "normal"))
	if mode == "peaceful":
		# "Pacífico" game mode = survival rules with the peaceful difficulty
		mode = "survival"
		difficulty = "peaceful"
	var meta := {
		"name": str(params.get("name", Lang.t("Novo Mundo"))).strip_edges().left(32),
		"seed": seed_value,
		"seed_text": seed_text,
		"mode": mode,
		"difficulty": difficulty,
		"gen": {
			"world_type": str(params.get("world_type", "default")),
			"structures": bool(params.get("structures", true)),
			"caves": bool(params.get("caves", true)),
			"biome_scale": float(params.get("biome_scale", 1.0)),
		},
		"rules": {
			"keep_inventory": bool(params.get("keep_inventory", false)),
			"daylight_cycle": true,
			"mob_spawning": true,
			"pvp": bool(params.get("pvp", true)),
		},
		"time": 0.05,
		"day": 0,
		"dimension": Voxel.DIM_OVERWORLD,
		"show_objectives": mode == "adventure",
	}
	if meta["name"] == "":
		meta["name"] = Lang.t("Novo Mundo")
	return SaveManager.create_world(meta)


## Converts the seed field to a 31-bit integer (numbers are used as-is,
## text is hashed, empty = random). Kept within 31 bits so it survives JSON.
static func parse_seed(t: String) -> int:
	if t == "":
		var r := RandomNumberGenerator.new()
		r.randomize()
		return r.randi() & 0x7fffffff
	if t.is_valid_int():
		return absi(t.to_int()) & 0x7fffffff
	return absi(t.hash()) & 0x7fffffff


func start_world(id: String, kind := "single") -> bool:
	var meta := SaveManager.load_world_meta(id)
	if meta.is_empty():
		Log.warn("start_world: cannot load " + id)
		return false
	SaveManager.set_current(id)
	world_meta = meta
	world_meta["id"] = id
	session_kind = kind
	client_player_data = {}
	_change_scene(GAME_SCENE)
	return true


func host_world(id: String, port: int) -> Error:
	var err := Net.host(port)
	if err != OK:
		return err
	if not start_world(id, "host"):
		Net.leave()
		return ERR_CANT_OPEN
	return OK


func join(address: String, port: int) -> Error:
	return Net.join(address, port, str(Settings.get_v("player_name", "Jogador")))


## Called by Net when the host accepted us.
func start_client(info: Dictionary) -> void:
	reconnect = {}
	world_meta = info.get("meta", {})
	world_meta["id"] = ""
	client_player_data = info.get("player", {})
	session_kind = "client"
	SaveManager.set_current("")
	_change_scene(GAME_SCENE)


## Back to the menu after the connection dropped; the menu reconnects.
func goto_menu_reconnect(address: String, port: int) -> void:
	reconnect = {"address": address, "port": port, "tries": 0, "max": 10}
	goto_menu("")


func goto_menu(message := "") -> void:
	menu_message = message
	Net.session = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if Net.active:
		Net.leave()
	_change_scene(MENU_SCENE)


func _change_scene(path: String) -> void:
	# deferred so the caller (often inside the old scene) can finish first
	get_tree().call_deferred("change_scene_to_file", path)


static func mode_display(m: String) -> String:
	return Lang.t({"survival": "Sobrevivência", "creative": "Criativo", "adventure": "Aventura", "peaceful": "Pacífico", "spectator": "Espectador"}.get(m, m))


static func difficulty_display(d: String) -> String:
	return Lang.t({"peaceful": "Pacífico", "easy": "Fácil", "normal": "Normal", "hard": "Difícil"}.get(d, d))
