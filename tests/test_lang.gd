extends Node
## Languages: the game switches to English and back. Opens every menu screen
## and game screen in English and looks for text left in Portuguese; checks
## the messages that travel between players.
##   godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_lang.gd

var tree: SceneTree
var fails := 0
var finished := false
var en := {}       # Portuguese -> English, as the game loads it
var s = null
var world_id := ""
var looked := 0    # texts looked at
var skipped := 0   # texts the game keeps as they are (names, the language list)
const PT_CHARS := "ãõçáéíóúâêôàÃÕÇÁÉÍÓÚÂÊÔÀ"
const PT_WORDS := ["não", "você", "para", "uma", "com", "mundo", "jogo", "jogar", "criar", "salvar", "sair", "voltar",
	"fechar", "configurações", "dica", "ferramenta", "porta", "conectar", "jogadores", "objetivo", "semente", "pedra"]


func check(cond: bool, what: String) -> void:
	print(("  PASS " if cond else "  FAIL ") + what)
	if not cond:
		fails += 1


func wait(sec: float) -> void:
	await tree.create_timer(sec).timeout


func wait_until(cond: Callable, timeout: float) -> bool:
	var t := 0.0
	while t < timeout:
		if cond.call():
			return true
		await wait(0.1)
		t += 0.1
	return cond.call()


## The texts under a node as the player sees them: [node path, text].
func shown_texts(root: Node) -> Array:
	var out := []
	var nodes: Array = [root]
	nodes.append_array(root.find_children("*", "", true, false))
	for n in nodes:
		if not (n is Control or n is Label3D) or not n.is_visible_in_tree():
			continue
		var texts := []
		if n is Label or n is Label3D:
			texts.append(n.text)
		elif n is OptionButton:
			for i in n.item_count:
				texts.append(n.get_item_text(i))
		elif n is Button:
			texts.append(n.text)
		elif n is LineEdit:
			texts.append(n.placeholder_text)
		elif n is RichTextLabel:
			texts.append(n.get_parsed_text())
		elif n is TabContainer:
			for i in n.get_tab_count():
				texts.append(n.get_tab_title(i))
		if n is Control and n.tooltip_text != "":
			texts.append(n.tooltip_text)
		for t in texts:
			if str(t).strip_edges() == "":
				continue
			if not n.can_auto_translate():
				skipped += 1
				continue
			out.append([str(n.get_path()).get_file(), n.atr(str(t))])
	return out


## Whether a text the player sees is still in Portuguese.
func portuguese(text: String) -> bool:
	if en.has(text) and en[text] != text:
		return true
	for c in PT_CHARS:
		if text.contains(c):
			return true
	var words := text.to_lower().replace("\n", " ").split(" ", false)
	for w in PT_WORDS:
		if w in words:
			return true
	return false


## Looks at everything visible under `root`; reports the Portuguese texts.
func look(root: Node, where: String) -> void:
	var bad := []
	var all := shown_texts(root)
	looked += all.size()
	for e in all:
		if portuguese(e[1]):
			bad.append("%s: %s" % [e[0], e[1].replace("\n", " / ").left(90)])
	for b in bad:
		print("    left in Portuguese - " + b)
	check(bad.is_empty() and not all.is_empty(), "%s: %d texts, all in English" % [where, all.size()])


func run(t: SceneTree) -> int:
	tree = t
	RenderingServer.render_loop_enabled = false
	var saved_cfg := FileAccess.get_file_as_bytes(Settings.PATH) if FileAccess.file_exists(Settings.PATH) else PackedByteArray()
	en = JSON.parse_string(FileAccess.get_file_as_string(Lang.EN_PATH))

	print("-- switching")
	check(Lang.t("Jogar") == "Jogar", "Portuguese by default")
	Settings.set_v("language", "en", false)
	check(TranslationServer.get_locale().begins_with("en") and Lang.t("Jogar") == "Play", "English chosen: \"Jogar\" is \"Play\"")
	check(Registry.item_display("wooden_pickaxe") == "Wooden Pickaxe" and MobFactory.display_name("zombie") == "Wandering Dead",
		"item and creature names in English")
	check(UITheme.mode_name("survival") == "Survival" and UITheme.dimension_name("volcanic") == "Volcanic Dimension", "modes and dimensions in English")
	check(Lang.fmt("O altar pede %d× %s.", [8, ["Fragmento de Brasa"]]) == "The altar asks for 8× Ember Shard.", "a message with values")

	print("-- messages between players in different languages")
	var packed := Lang.pack("%s %s", ["Ana", GameSession.death_reason("mob:zombie")])
	check(Lang.unpack(packed) == "Ana was defeated by Wandering Dead", "a death sent by a Portuguese host reads in English")
	check(Lang.unpack(Lang.pack("Amanheceu! Dia %d.", [3])) == "Morning has come! Day 3.", "numbers keep their form after the trip")
	check(Lang.unpack("O anfitrião fechou o servidor.") == "The host closed the server.", "a plain message is translated too")
	check(Lang.unpack(Lang.PACK_MARK + "{bad json") == "" and Lang.unpack(Lang.PACK_MARK + "[1,2,3]") == "", "broken messages show nothing")
	check(Lang.fmt("Recebeu %d× %s", [2]) != "", "a template with too few values does not break")
	Lang.apply("pt_BR")
	check(Lang.unpack(packed) == "Ana foi derrotado por Morto-Errante", "and the same message reads in Portuguese")
	Lang.apply("en")

	print("-- main menu in English")
	var menu = load("res://scenes/ui/main_menu.tscn").instantiate()
	tree.root.add_child(menu)
	await wait(1.5)
	for scr in ["main", "create", "worlds", "multiplayer", "credits"]:
		menu._show(scr)
		await wait(0.4)
		look(menu._screens[scr], "menu screen '%s'" % scr)
	menu._show("settings")
	await wait(0.3)
	var tabs: TabContainer = menu._screens["settings"].find_children("*", "TabContainer", true, false)[0]
	for i in tabs.get_tab_count():
		tabs.current_tab = i
		await wait(0.2)
		look(tabs, "settings tab %d (%s)" % [i, tabs.atr(tabs.get_tab_title(i))])
	menu._show("multiplayer")
	menu._m_addr.text = "ZZZZ-ZZZZ"
	menu._on_join()
	await wait(0.3)
	check(menu._dialog != null, "a wrong room code opens a message")
	if menu._dialog:
		look(menu._dialog, "wrong room code message")
	menu.back_pressed()
	Game.reconnect = {"address": "127.0.0.1", "port": 24697, "tries": 1, "max": 10}
	menu._reconnect_try()
	await wait(0.3)
	if menu._dialog:
		look(menu._dialog, "reconnecting message")
	menu._cancel_connecting()
	await wait(0.2)

	print("-- changing the language in the menu")
	menu._show("settings")
	Settings.set_v("language", "pt_BR", false)
	await wait(0.5)
	check(menu._current == "settings", "the menu stays on the settings screen")
	var pt_texts := shown_texts(menu._screens["settings"])
	var pt_ok := false
	for e in pt_texts:
		if e[1] == "Gráficos":
			pt_ok = true
	check(pt_ok, "and shows it in Portuguese right away")
	Settings.set_v("language", "en", false)
	await wait(0.5)
	look(menu._screens["settings"], "settings again in English")
	menu.queue_free()
	await wait(0.5)

	print("-- the game in English")
	Settings.data["render_distance"] = 3
	Settings.data["touch_controls"] = "on"
	world_id = Game.create_world({"name": "Lang Test", "seed": "4242", "mode": "survival", "difficulty": "normal"})
	Game.world_meta = SaveManager.load_world_meta(world_id)
	SaveManager.set_current(world_id)
	Game.session_kind = "single"
	s = load("res://scenes/world/game.tscn").instantiate()
	tree.root.add_child(s)
	check(await wait_until(func(): return not s.loading, 60.0), "world loaded")
	s.rules["mob_spawning"] = false
	var p: Player = s.player
	p.inventory.add_item("wooden_pickaxe", 1)
	p.inventory.add_item("oak_log", 8)
	p.inventory.add_item("bread", 3)
	p.inventory.add_item("iron_chestplate", 1)
	await wait(0.5)
	look(s.ui.hud, "HUD")
	var words := []
	for n in ["jump", "sneak", "sprint", "attack", "use"]:
		words.append(s.ui.touch.button_label(n))
	check(words == ["Jump", "Crouch", "Sprint", "Break", "Use"], "words under the touch buttons: %s" % ", ".join(words))
	p.flying = true
	check(s.ui.touch.button_label("jump") == "Up" and s.ui.touch.button_label("sneak") == "Down", "and while flying")
	p.flying = false
	s.message.emit(Lang.fmt("Bem-vindo a %s!", ["Lang Test"]))
	s.weather._announce(Weather.CLEAR)
	s.hud.toast(Lang.fmt("O altar pede %d× %s.", [8, Registry.item_display("ember_shard")]))
	s.hud.chat_line(Lang.unpack(s.run_command("/ajuda")))
	s.hud.chat_line(Lang.unpack(s.run_command("/clima chuva")))
	s.hud.chat_line(Lang.unpack(s.run_command("/dar bread 2")))
	s.hud.notify_pickup("oak_log", 2)
	await wait(0.2)
	look(s.ui.hud, "HUD messages, chat and commands")
	s.hud.toggle_debug()
	await wait(0.6)
	look(s.ui.hud, "debug overlay (F3)")
	s.hud.toggle_debug()
	s.ui.open_inventory()
	await wait(0.3)
	look(s.ui.inventory, "inventory")
	s.ui.close_all()
	s.ui.open_block_ui({"ui": "crafting"})
	await wait(0.3)
	var scr = s.ui.inventory
	var pick: Array = Registry.crafting.filter(func(r): return r.get("result", "") == "wooden_pickaxe")
	if not pick.is_empty():
		scr._select_recipe(pick[0])   # shows the ingredients, damage and durability
	await wait(0.2)
	look(s.ui.inventory, "crafting table with a recipe")
	s.ui.close_all()
	var base := Vector3i(floori(p.position.x) + 2, floori(p.position.y), floori(p.position.z))
	s.world.set_block(base.x, base.y, base.z, Registry.id_of("chest"))
	s.world.set_block_entity(base, {"type": "chest", "items": []})
	s.ui.open_block_ui({"ui": "chest", "pos": base, "data": s.world.get_block_entity(base).duplicate(true)})
	await wait(0.3)
	look(s.ui.inventory, "chest")
	s.ui.close_all()
	var fp := base + Vector3i(0, 0, 2)
	s.world.set_block(fp.x, fp.y, fp.z, Registry.id_of("furnace"))
	var fdata := {"type": "furnace", "input": null, "fuel": null, "output": null, "burn": 0.0, "burn_max": 0.0, "cook": 0.0}
	s.world.set_block_entity(fp, fdata)
	s.ui.open_block_ui({"ui": "furnace", "pos": fp, "data": fdata.duplicate(true)})
	await wait(0.3)
	look(s.ui.inventory, "furnace")
	s.ui.close_all()
	var v: Mob = s.entities.spawn_mob("villager", p.position + Vector3(2, 0.2, 0))
	await wait(0.3)
	if v is Villager:
		s.ui.open_trade({"uid": v.uid, "line": v.dialogue_line(), "profession": v.profession_name(), "trades": v.available_trades(), "level": v.level})
		await wait(0.3)
		look(s.ui.inventory, "trading with a villager")
		s.ui.close_all()
	var sp := base + Vector3i(0, 0, -2)
	s.world.set_block(sp.x, sp.y, sp.z, Registry.id_of("sign_s"))
	s.world.set_block_entity(sp, {"type": "sign", "block": "sign_s", "lines": ["", "", "", ""]})
	s.ui.open_block_ui({"ui": "sign", "pos": sp})
	await wait(0.3)
	look(s.ui, "sign editor")
	s.ui.close_all()
	s.ui.open_pause()
	await wait(0.3)
	look(s.ui._pause, "pause menu")
	s.ui._show_progress()
	await wait(0.3)
	look(s.ui, "achievements")
	s.ui.close_all()
	s.ui.open_settings()
	await wait(0.3)
	var gtabs: TabContainer = s.ui.find_children("*", "TabContainer", true, false)[0]
	for i in gtabs.get_tab_count():
		gtabs.current_tab = i
		await wait(0.2)
		look(gtabs, "in-game settings tab %d" % i)
	s.ui.close_all()
	s.ui.open_chat("")
	await wait(0.2)
	look(s.ui, "chat")
	s.ui.close_all()
	s.ui.show_death(Lang.fmt("%s %s", [p.player_name, GameSession.death_reason("lava")]))
	await wait(0.3)
	look(s.ui, "death screen")

	print("-- back to Portuguese")
	Settings.set_v("language", "pt_BR", false)
	await wait(0.3)
	check(Lang.t("Jogar") == "Jogar" and Registry.item_display("wooden_pickaxe") == "Picareta de Madeira", "Portuguese again")
	check(s.ui._pause.find_children("*", "Button", true, false).any(func(b): return b.atr(b.text) == "Voltar ao jogo"),
		"screens already built follow the change")
	print("  (%d texts looked at, %d kept as they are: names and the language list)" % [looked, skipped])

	s.world.shutdown()
	s.queue_free()
	await wait(0.5)
	SaveManager.delete_world(world_id)
	if saved_cfg.size() > 0:
		var f := FileAccess.open(Settings.PATH, FileAccess.WRITE)
		f.store_buffer(saved_cfg)
		f.close()
	finished = true
	return fails
