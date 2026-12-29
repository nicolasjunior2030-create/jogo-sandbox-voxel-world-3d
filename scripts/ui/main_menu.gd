extends Node3D
## Main menu: live 3D panorama of a generated world behind an animated
## interface with play / create world / select world / multiplayer /
## settings / credits / quit.

const PANORAMA_SEED := 73519

var world: World
var sky: SkyManager
var camera: Camera3D
var _cam_angle := 0.0
var _cam_center := Vector3.ZERO
var _ui: CanvasLayer
var _root: Control
var _screens: Dictionary = {}
var _current := ""
var _logo: TextureRect
var _splash: Label
var _t := 0.0
var _status: Label
var _world_list: VBoxContainer
var _selected_world := ""
var _host_list: VBoxContainer
var _host_selected := ""
var _dialog: Control

const SPLASHES := ["Agora com dimensões!", "100% blocos!", "Feito em Godot!", "Cuidado com o Espectro Noturno!",
	"Construa o impossível!", "Minere fundo!", "Aldeões adoram esmeraldas!", "Infinito e além!", "Jogue com amigos!"]


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	Engine.time_scale = 1.0
	_build_panorama()
	_build_ui()
	Audio.set_ambient("amb_day")
	Audio.set_music_context("menu")
	if Game.menu_message != "":
		_message("Aviso", Game.menu_message)
		Game.menu_message = ""
	Net.connection_failed.connect(_on_join_failed)
	Net.status_changed.connect(_on_net_status)
	Settings.language_changed.connect(_on_language_changed)
	if not Game.reconnect.is_empty():
		_reconnect_try.call_deferred()


func _exit_tree() -> void:
	_stop_lan_browser()
	if world:
		world.shutdown()
	if Net.connection_failed.is_connected(_on_join_failed):
		Net.connection_failed.disconnect(_on_join_failed)
	if Net.status_changed.is_connected(_on_net_status):
		Net.status_changed.disconnect(_on_net_status)
	if Settings.language_changed.is_connected(_on_language_changed):
		Settings.language_changed.disconnect(_on_language_changed)


## Builds the menu again in the new language and stays on the same screen.
func _on_language_changed() -> void:
	var cur := _current
	_stop_lan_browser()
	_screens.clear()
	_dialog = null
	_ui.queue_free()
	_build_ui(false)
	_show(cur)


# ------------------------------------------------------------------ 3D panorama
func _build_panorama() -> void:
	sky = SkyManager.new()
	add_child(sky)
	sky.day_length = 600.0
	sky.time_of_day = 0.08
	world = World.new()
	world.save_enabled = false
	world.render_distance = 3 if OS.has_feature("web") else (4 if OS.has_feature("mobile") else 5)
	add_child(world)
	world.setup(Voxel.DIM_OVERWORLD, PANORAMA_SEED, {})
	sky.set_dimension(Voxel.DIM_OVERWORLD, world.generator.environment_profile())
	var sp: Vector3 = world.generator.find_spawn()
	_cam_center = Vector3(sp.x, 0, sp.z)
	camera = Camera3D.new()
	camera.fov = 70
	camera.far = 400
	add_child(camera)
	camera.current = true
	sky.camera = camera
	camera.position = _cam_center + Vector3(0, 90, 0)


func _process(delta: float) -> void:
	_t += delta
	if _lan_browser:
		_lan_browser.poll(delta)
		_lan_t -= delta
		if _lan_t <= 0.0:
			_lan_t = 0.5
			_refresh_lan_list()
	world.set_focus([[_cam_center, true]])
	_cam_angle += delta * 0.035
	var r := 26.0
	var h := float(world.surface_y(floori(_cam_center.x), floori(_cam_center.z)))
	if h < 40.0:
		h = 64.0
	var target := _cam_center + Vector3(cos(_cam_angle) * r, h + 18.0, sin(_cam_angle) * r)
	camera.position = camera.position.lerp(target, minf(1.0, delta * 2.0))
	camera.look_at(_cam_center + Vector3(0, h + 4.0, 0))
	if _logo:
		_logo.position.y = 30.0 + sin(_t * 1.6) * 6.0
		_logo.rotation = sin(_t * 0.9) * 0.012
	if _splash:
		_splash.scale = Vector2.ONE * (1.0 + 0.06 * sin(_t * 6.0))


# ------------------------------------------------------------------ UI scaffolding
func _build_ui(fade_in := true) -> void:
	_ui = CanvasLayer.new()
	add_child(_ui)
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.theme = UITheme.get_theme()
	_ui.add_child(_root)
	var vignette := ColorRect.new()
	vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vignette.color = Color(0.02, 0.03, 0.06, 0.35)
	vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(vignette)
	_logo = TextureRect.new()
	_logo.texture = load("res://assets/textures/logo.png")
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	UITheme.anchor(_logo, Control.PRESET_CENTER_TOP, Vector2(-360, 30), Vector2(720, 150))
	_logo.pivot_offset = Vector2(360, 75)
	_logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_logo)
	_splash = UITheme.label(SPLASHES.pick_random(), 22, Color(1.0, 0.95, 0.3), HORIZONTAL_ALIGNMENT_CENTER)
	UITheme.anchor(_splash, Control.PRESET_CENTER_TOP, Vector2(150, 150), Vector2(300, 30))
	_splash.pivot_offset = Vector2(150, 15)
	_splash.rotation = -0.25
	_root.add_child(_splash)
	var ver := UITheme.label("Voxel World 3D v%s • Godot %s" % [ProjectSettings.get_setting("application/config/version"), Engine.get_version_info()["string"]], 14, UITheme.C_TEXT_DIM)
	UITheme.anchor(ver, Control.PRESET_BOTTOM_LEFT, Vector2(12, -30), Vector2(600, 24))
	_root.add_child(ver)
	_status = UITheme.label("", 16, UITheme.C_GOLD, HORIZONTAL_ALIGNMENT_RIGHT)
	UITheme.anchor(_status, Control.PRESET_BOTTOM_RIGHT, Vector2(-620, -30), Vector2(600, 24))
	_root.add_child(_status)
	_build_main()
	_build_create()
	_build_worlds()
	_build_multiplayer()
	_build_settings()
	_build_credits()
	_show("main")
	if not fade_in:
		return
	var fade := ColorRect.new()
	fade.color = Color.BLACK
	fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(fade)
	create_tween().tween_property(fade, "color:a", 0.0, 1.2)
	get_tree().create_timer(1.3).timeout.connect(fade.queue_free)


func _screen(name: String) -> Control:
	var c := Control.new()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.visible = false
	_root.add_child(c)
	_screens[name] = c
	return c


func _show(name: String) -> void:
	for k in _screens:
		_screens[k].visible = k == name
	_current = name
	_logo.visible = name == "main"
	_splash.visible = name == "main"
	var s: Control = _screens[name]
	s.modulate.a = 0.0
	s.position = Vector2(0, 24)
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(s, "modulate:a", 1.0, 0.3)
	tw.tween_property(s, "position", Vector2.ZERO, 0.35)
	if name == "multiplayer":
		_start_lan_browser()
	else:
		_stop_lan_browser()
	match name:
		"worlds":
			_refresh_worlds()
		"multiplayer":
			_refresh_host_list()


func _back_button(parent: Control, to := "main") -> Button:
	var b := UITheme.button("Voltar", func():
		Audio.play_ui("click_back")
		_show(to), 160, 50)
	parent.add_child(b)
	return b


func _unhandled_input(event: InputEvent) -> void:
	var back: bool = (event is InputEventKey and event.pressed and (event.keycode == KEY_ESCAPE or event.keycode == KEY_BACK))
	if back:
		back_pressed()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		back_pressed()


## Closes the dialog or returns to the main screen; on the main screen the
## Android Back button asks before leaving the game.
func back_pressed() -> void:
	if _dialog and _dialog_cancels:
		_cancel_connecting()
	elif _dialog:
		_dialog.queue_free()
		_dialog = null
	elif _current != "main":
		_show("main")
	elif OS.has_feature("mobile"):
		_confirm("Sair", "Deseja fechar o Voxel World 3D?", func(): get_tree().quit())


# ------------------------------------------------------------------ main screen
func _build_main() -> void:
	var s := _screen("main")
	var v := VBoxContainer.new()
	UITheme.anchor(v, Control.PRESET_CENTER, Vector2(-220, -110), Vector2(440, 420))
	v.add_theme_constant_override("separation", 10)
	s.add_child(v)
	var worlds := SaveManager.list_worlds()
	var play_txt := Lang.t("Jogar") if worlds.is_empty() else Lang.fmt("Continuar: %s", [str(worlds[0].get("name", ""))])
	var web := OS.has_feature("web")
	var mp_action: Callable = func(): _show("multiplayer")
	if web:
		mp_action = _web_multiplayer_notice
	var entries := [
		[play_txt, _on_play],
		["Criar mundo", func(): _show("create")],
		["Selecionar mundo", func(): _show("worlds")],
		["Multiplayer", mp_action],
		["Configurações", func(): _show("settings")],
		["Créditos", func(): _show("credits")],
	]
	# A page cannot close the browser tab, so "Sair" exists only outside the web build.
	if not web:
		entries.append(["Sair", _on_quit])
	var i := 0
	for e in entries:
		var b := UITheme.button(e[0], e[1], 440, 52)
		b.add_theme_font_size_override("font_size", 22)
		b.clip_text = true
		v.add_child(b)
		b.modulate.a = 0.0
		var tw := create_tween()
		tw.tween_interval(0.25 + i * 0.06)
		tw.tween_property(b, "modulate:a", 1.0, 0.25)
		i += 1


func _on_play() -> void:
	var worlds := SaveManager.list_worlds()
	if worlds.is_empty():
		_show("create")
		return
	_launch(str(worlds[0]["id"]))


func _launch(id: String) -> void:
	_status.text = "Carregando mundo..."
	Audio.play_ui("click")
	if not Game.start_world(id):
		_message("Erro", "Não foi possível abrir este mundo (arquivo corrompido ou ausente).")


func _on_quit() -> void:
	Net.leave()
	get_tree().quit()


func _web_multiplayer_notice() -> void:
	_message("Multiplayer", "O navegador não permite as conexões de rede (UDP) que o multiplayer usa.\nPara jogar com amigos, instale a versão Android ou a versão para computador.")


# ------------------------------------------------------------------ create world
var _f_name: LineEdit
var _f_seed: LineEdit
var _f_mode: OptionButton
var _f_diff: OptionButton
var _f_type: OptionButton
var _f_struct: CheckButton
var _f_caves: CheckButton
var _f_biome: OptionButton
var _f_keep: CheckButton
var _f_mode_hint: Label


func _build_create() -> void:
	var s := _screen("create")
	var p := UITheme.center_panel(s, Vector2(820, 620))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	p.add_child(v)
	v.add_child(UITheme.label("Criar novo mundo", 30, UITheme.C_GOLD))
	_f_name = _field(v, "Nome do mundo", Lang.t("Novo Mundo"))
	_f_seed = _field(v, "Semente (vazio = aleatória)", "")
	_f_seed.placeholder_text = "ex.: 12345 ou 'montanhas'"
	_f_mode = _option(v, "Modo de jogo", ["Sobrevivência", "Criativo", "Aventura", "Pacífico"])
	_f_mode_hint = UITheme.label("", 15, UITheme.C_TEXT_DIM)
	_f_mode_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_f_mode_hint)
	_f_mode.item_selected.connect(func(_i): _update_mode_hint())
	_f_diff = _option(v, "Dificuldade", ["Pacífico", "Fácil", "Normal", "Difícil"])
	_f_diff.selected = 2
	_f_type = _option(v, "Tipo de mundo", ["Padrão (biomas)", "Plano (construção)"])
	_f_biome = _option(v, "Tamanho dos biomas", ["Pequeno", "Normal", "Grande", "Enorme"])
	_f_biome.selected = 1
	var row := HBoxContainer.new()
	v.add_child(row)
	_f_struct = CheckButton.new()
	_f_struct.text = "Estruturas (vilas, ruínas, masmorras)"
	_f_struct.button_pressed = true
	_f_struct.focus_mode = Control.FOCUS_NONE
	row.add_child(_f_struct)
	_f_caves = CheckButton.new()
	_f_caves.text = "Cavernas"
	_f_caves.button_pressed = true
	_f_caves.focus_mode = Control.FOCUS_NONE
	row.add_child(_f_caves)
	_f_keep = CheckButton.new()
	_f_keep.text = "Manter inventário ao morrer"
	_f_keep.focus_mode = Control.FOCUS_NONE
	v.add_child(_f_keep)
	var bar := HBoxContainer.new()
	bar.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(bar)
	_back_button(bar)
	bar.add_child(UITheme.button("Criar e jogar", _on_create, 220, 50))
	_update_mode_hint()


func _update_mode_hint() -> void:
	_f_mode_hint.text = [
		"Colete recursos, fabrique ferramentas, administre vida e fome e sobreviva às criaturas.",
		"Recursos ilimitados, voo (toque duplo no pulo) e construção livre. Sem dano.",
		"Siga os objetivos de exploração. Blocos só podem ser quebrados com a ferramenta correta.",
		"Sobrevivência sem criaturas hostis e com fome simplificada.",
	][_f_mode.selected]
	if _f_mode.selected == 3:
		_f_diff.selected = 0
	_f_diff.disabled = _f_mode.selected == 3


func _field(parent: Control, title: String, default: String) -> LineEdit:
	var row := HBoxContainer.new()
	var l := UITheme.label(title, 18)
	l.custom_minimum_size = Vector2(300, 0)
	row.add_child(l)
	var le := LineEdit.new()
	le.text = default
	le.custom_minimum_size = Vector2(420, 46)
	le.max_length = 32
	row.add_child(le)
	parent.add_child(row)
	return le


func _option(parent: Control, title: String, items: Array) -> OptionButton:
	var row := HBoxContainer.new()
	var l := UITheme.label(title, 18)
	l.custom_minimum_size = Vector2(300, 0)
	row.add_child(l)
	var ob := OptionButton.new()
	for it in items:
		ob.add_item(it)
	ob.custom_minimum_size = Vector2(420, 46)
	ob.focus_mode = Control.FOCUS_NONE
	row.add_child(ob)
	parent.add_child(row)
	return ob


func _on_create() -> void:
	var params := {
		"name": _f_name.text,
		"seed": _f_seed.text,
		"mode": ["survival", "creative", "adventure", "peaceful"][_f_mode.selected],
		"difficulty": ["peaceful", "easy", "normal", "hard"][_f_diff.selected],
		"world_type": ["default", "flat"][_f_type.selected],
		"structures": _f_struct.button_pressed,
		"caves": _f_caves.button_pressed,
		"biome_scale": [0.65, 1.0, 1.6, 2.4][_f_biome.selected],
		"keep_inventory": _f_keep.button_pressed,
	}
	var id := Game.create_world(params)
	if id == "":
		_message("Erro", "Não foi possível criar o mundo.")
		return
	_launch(id)


# ------------------------------------------------------------------ world list
func _build_worlds() -> void:
	var s := _screen("worlds")
	var p := UITheme.center_panel(s, Vector2(900, 620))
	var v := VBoxContainer.new()
	p.add_child(v)
	v.add_child(UITheme.label("Selecionar mundo", 30, UITheme.C_GOLD))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(860, 440)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(sc)
	_world_list = VBoxContainer.new()
	_world_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(_world_list)
	var bar := HBoxContainer.new()
	bar.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(bar)
	_back_button(bar)
	bar.add_child(UITheme.button("Excluir", func():
		if _selected_world == "":
			return
		var meta := SaveManager.load_world_meta(_selected_world)
		_confirm("Excluir mundo", Lang.fmt("Excluir \"%s\" permanentemente? Esta ação não pode ser desfeita.", [meta.get("name", _selected_world)]), func():
			SaveManager.delete_world(_selected_world)
			_selected_world = ""
			_refresh_worlds()), 140, 50))
	bar.add_child(UITheme.button("Criar novo", func(): _show("create"), 160, 50))
	bar.add_child(UITheme.button("Jogar", func():
		if _selected_world != "":
			_launch(_selected_world), 160, 50))


func _refresh_worlds() -> void:
	for c in _world_list.get_children():
		c.queue_free()
	var worlds := SaveManager.list_worlds()
	if worlds.is_empty():
		_world_list.add_child(UITheme.label("Nenhum mundo salvo ainda. Crie um novo!", 20, UITheme.C_TEXT_DIM))
		return
	if _selected_world == "" or not worlds.any(func(w): return w["id"] == _selected_world):
		_selected_world = str(worlds[0]["id"])
	for w in worlds:
		_world_list.add_child(_world_entry(w, _select_world, _selected_world, _launch))


func _select_world(id: String) -> void:
	_selected_world = id
	_refresh_worlds()


func _world_entry(w: Dictionary, on_select: Callable, selected: String, on_double: Callable) -> Control:
	var id := str(w["id"])
	var b := Button.new()
	b.custom_minimum_size = Vector2(840, 78)
	b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var when := Time.get_datetime_string_from_unix_time(int(w.get("last_played", 0)), true)
	var mode_txt := Game.mode_display(str(w.get("mode", "survival")))
	var diff := Game.difficulty_display(str(w.get("difficulty", "normal")))
	var size_mb := SaveManager.world_size_bytes(id) / 1048576.0
	b.text = Lang.fmt("%s\n   %s • %s • Semente %s • %s • %.1f MB", [w.get("name", id), mode_txt, diff, str(w.get("seed_text", "")) if str(w.get("seed_text", "")) != "" else str(int(w.get("seed", 0))), when, size_mb])
	b.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # holds the world's own name
	if id == selected:
		b.add_theme_stylebox_override("normal", UITheme.sb(UITheme.C_ACCENT_DARK, UITheme.C_ACCENT, 2, 8, 14))
	var last := [-10.0]
	b.pressed.connect(func():
		var now := Time.get_ticks_msec() / 1000.0
		Audio.play_ui("click")
		if now - last[0] < 0.4 and id == selected:
			on_double.call(id)
			return
		last[0] = now
		on_select.call(id))
	return b


# ------------------------------------------------------------------ multiplayer
var _m_name: LineEdit
var _m_addr: LineEdit
var _m_port: SpinBox
var _m_host_port: SpinBox
var _m_info: Label
var _lan_list: VBoxContainer
var _lan_browser: LanDiscovery.Browser
var _lan_sig := "-"
var _lan_t := 0.0
var _dialog_cancels := false   # the open dialog is a connection in progress


func _build_multiplayer() -> void:
	var s := _screen("multiplayer")
	var p := UITheme.center_panel(s, Vector2(1100, 640))
	var v := VBoxContainer.new()
	p.add_child(v)
	v.add_child(UITheme.label("Multiplayer", 30, UITheme.C_GOLD))
	var nrow := HBoxContainer.new()
	nrow.add_child(UITheme.label("Seu nome:", 18))
	_m_name = LineEdit.new()
	_m_name.text = str(Settings.get_v("player_name", "Jogador"))
	_m_name.max_length = 16
	_m_name.custom_minimum_size = Vector2(280, 46)
	_m_name.text_changed.connect(func(t):
		if t.strip_edges().length() >= 2:
			Settings.set_v("player_name", t.strip_edges()))
	nrow.add_child(_m_name)
	v.add_child(nrow)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 24)
	v.add_child(cols)
	# join column
	var j := VBoxContainer.new()
	j.custom_minimum_size = Vector2(500, 0)
	j.add_theme_constant_override("separation", 6)
	cols.add_child(j)
	j.add_child(UITheme.label("Entrar em um jogo", 22, UITheme.C_ACCENT))
	j.add_child(UITheme.label("Jogos na sua rede (Wi-Fi):", 16, UITheme.C_TEXT_DIM))
	var lsc := ScrollContainer.new()
	lsc.custom_minimum_size = Vector2(500, 150)
	lsc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	j.add_child(lsc)
	_lan_list = VBoxContainer.new()
	_lan_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lsc.add_child(_lan_list)
	j.add_child(UITheme.label("Ou digite o código da sala ou o endereço:", 16, UITheme.C_TEXT_DIM))
	var arow := HBoxContainer.new()
	_m_addr = LineEdit.new()
	_m_addr.text = str(Settings.get_v("last_server", ""))
	_m_addr.placeholder_text = "Ex.: 5G0R-1KCF ou 192.168.0.10"
	_m_addr.custom_minimum_size = Vector2(300, 46)
	_m_addr.text_submitted.connect(func(_t: String): _on_join())
	arow.add_child(_m_addr)
	arow.add_child(UITheme.label(" Porta:", 16))
	_m_port = SpinBox.new()
	_m_port.min_value = 1024
	_m_port.max_value = 65535
	_m_port.value = Net.DEFAULT_PORT
	_m_port.custom_minimum_size = Vector2(130, 46)
	arow.add_child(_m_port)
	j.add_child(arow)
	j.add_child(UITheme.button("Conectar", _on_join, 0, 52))
	var hint := UITheme.label("Com o código, os aparelhos precisam estar na mesma rede. Pela Internet, o anfitrião precisa liberar a porta UDP no roteador e passar o IP público.", 14, UITheme.C_TEXT_DIM)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size = Vector2(480, 0)
	j.add_child(hint)
	# host column
	var h := VBoxContainer.new()
	h.custom_minimum_size = Vector2(520, 0)
	cols.add_child(h)
	h.add_child(UITheme.label("Hospedar um mundo", 22, UITheme.C_ACCENT))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(520, 250)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	h.add_child(sc)
	_host_list = VBoxContainer.new()
	sc.add_child(_host_list)
	var hrow := HBoxContainer.new()
	hrow.add_child(UITheme.label("Porta:", 18))
	_m_host_port = SpinBox.new()
	_m_host_port.min_value = 1024
	_m_host_port.max_value = 65535
	_m_host_port.value = Net.DEFAULT_PORT
	_m_host_port.custom_minimum_size = Vector2(180, 46)
	_m_host_port.value_changed.connect(func(_v: float): _update_host_info())
	hrow.add_child(_m_host_port)
	hrow.add_child(UITheme.button("Hospedar", _on_host, 200, 50))
	h.add_child(hrow)
	_m_info = UITheme.label("", 15, UITheme.C_TEXT_DIM)
	_m_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_m_info.custom_minimum_size = Vector2(500, 0)
	h.add_child(_m_info)
	var bar := HBoxContainer.new()
	bar.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(bar)
	_back_button(bar)


func _refresh_host_list() -> void:
	for c in _host_list.get_children():
		c.queue_free()
	var worlds := SaveManager.list_worlds()
	if worlds.is_empty():
		_host_list.add_child(UITheme.label("Crie um mundo primeiro.", 18, UITheme.C_TEXT_DIM))
	elif _host_selected == "" or not worlds.any(func(w): return w["id"] == _host_selected):
		_host_selected = str(worlds[0]["id"])
	for w in worlds:
		var id := str(w["id"])
		var b := UITheme.button("%s (%s)" % [w.get("name", id), Game.mode_display(str(w.get("mode", "")))], func():
			_host_selected = id
			_refresh_host_list(), 500, 46)
		if id == _host_selected:
			b.add_theme_stylebox_override("normal", UITheme.sb(UITheme.C_ACCENT_DARK, UITheme.C_ACCENT, 2, 8, 14))
		_host_list.add_child(b)
	_update_host_info()


func _update_host_info() -> void:
	var ips := Net.local_addresses()
	if ips.is_empty():
		_m_info.text = "Nenhuma rede local (Wi-Fi) encontrada. Conecte-se a uma rede para jogar com amigos."
		return
	_m_info.text = Lang.fmt("Seu IP na rede local: %s\nCódigo da sala: %s\nNa mesma rede, seus amigos veem o jogo na lista ou entram com o código.", [
		", ".join(ips), LanDiscovery.room_code(ips[0], int(_m_host_port.value))])


func _start_lan_browser() -> void:
	if _lan_browser or OS.has_feature("web"):
		return
	_lan_browser = LanDiscovery.Browser.new()
	_lan_browser.start()
	_lan_sig = "-"
	_lan_t = 0.0


func _stop_lan_browser() -> void:
	if _lan_browser:
		_lan_browser.stop()
		_lan_browser = null


func _refresh_lan_list() -> void:
	var games: Array = _lan_browser.list() if _lan_browser else []
	var sig := ""
	for g in games:
		sig += "%s|%s|%d|%d|%s|%s;" % [g["id"], g["ip"], g["port"], g["players"], g["world"], g["host"]]
	if sig == _lan_sig:
		return
	_lan_sig = sig
	for c in _lan_list.get_children():
		c.queue_free()
	if games.is_empty():
		_lan_list.add_child(UITheme.label("Procurando jogos na rede...", 16, UITheme.C_TEXT_DIM))
		return
	for g in games:
		var same: bool = int(g["version"]) == Net.PROTOCOL
		var text := "%s — %s  •  %d/%d  •  %s" % [g["world"], g["host"], g["players"], g["max"], Game.mode_display(g["mode"])]
		if not same:
			text += "  (versão diferente)"
		var ip: String = g["ip"]
		var port: int = g["port"]
		var label := "%s (%s)" % [g["world"], g["host"]]
		var b := UITheme.button(text, func(): _join_address(ip, port, label), 490, 46)
		b.disabled = not same
		_lan_list.add_child(b)


## The join field takes a room code or an address (IP or name).
func _on_join() -> void:
	var text := _m_addr.text.strip_edges()
	if text == "":
		_message("Multiplayer", "Digite o código da sala ou o endereço do anfitrião.")
		return
	var addr := text
	var port := int(_m_port.value)
	var code := LanDiscovery.parse_room_code(text)
	if not code.is_empty():
		addr = code["ip"]
		port = int(code["port"])
	elif not text.contains(".") and not text.contains(":") and text.replace("-", "").length() in [8, 11]:
		_message("Multiplayer", "Código da sala inválido. Confira as letras e os números (ex.: 5G0R-1KCF).")
		return
	Settings.set_v("last_server", text)
	_join_address(addr, port, text)


func _join_address(addr: String, port: int, label: String) -> void:
	Game.reconnect = {}
	var err := Game.join(addr, port)
	if err != OK:
		_message("Multiplayer", Lang.fmt("Não foi possível iniciar a conexão (erro %d).", [err]))
		return
	_dialog_wait(Lang.fmt("Conectando a %s...", [label]))


# the connection to a server dropped during the game: keep trying to get back
func _reconnect_try() -> void:
	var r: Dictionary = Game.reconnect
	if r.is_empty() or not is_inside_tree():
		return
	r["tries"] = int(r.get("tries", 0)) + 1
	var most := int(r.get("max", 10))
	_close_dialog()
	if int(r["tries"]) > most:
		Game.reconnect = {}
		_message("Multiplayer", "A conexão com o servidor caiu e não foi possível voltar.\nVerifique a rede e entre de novo.")
		return
	_dialog_wait(Lang.fmt("A conexão com o servidor caiu.\nReconectando... (tentativa %d de %d)", [r["tries"], most]))
	if Net.join(str(r["address"]), int(r["port"]), str(Settings.get_v("player_name", "Jogador")), true) != OK:
		_reconnect_later()


func _reconnect_later() -> void:
	get_tree().create_timer(2.0).timeout.connect(_reconnect_try)


func _cancel_connecting() -> void:
	Game.reconnect = {}
	Net.leave()
	_close_dialog()


func _on_host() -> void:
	if _host_selected == "":
		_message("Multiplayer", "Selecione um mundo para hospedar.")
		return
	var err := Game.host_world(_host_selected, int(_m_host_port.value))
	if err != OK:
		_message("Multiplayer", Lang.fmt("Não foi possível abrir o servidor na porta %d. Ela pode estar em uso.", [int(_m_host_port.value)]))


func _on_join_failed(reason: String) -> void:
	if not Game.reconnect.is_empty():
		_reconnect_later()
		return
	if _dialog:
		_dialog.queue_free()
		_dialog = null
	_message("Multiplayer", reason)


func _on_net_status(t: String) -> void:
	_status.text = t


# ------------------------------------------------------------------ settings / credits
func _build_settings() -> void:
	var s := _screen("settings")
	var sp := SettingsPanel.new()
	sp.allow_layout_edit = false
	UITheme.anchor(sp, Control.PRESET_CENTER, Vector2(-460, -310), Vector2(920, 620))
	s.add_child(sp)
	sp.closed.connect(func(): _show("main"))


func _build_credits() -> void:
	var s := _screen("credits")
	var p := UITheme.center_panel(s, Vector2(760, 600))
	var v := VBoxContainer.new()
	p.add_child(v)
	v.add_child(UITheme.label("Créditos", 30, UITheme.C_GOLD))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(720, 460)
	v.add_child(sc)
	var t := UITheme.label("""VOXEL WORLD 3D

Um jogo sandbox original de sobrevivência, exploração e construção em blocos.

Programação, design de jogo, arte procedural e áudio procedural
— desenvolvido com auxílio de IA (Claude Code) para o projeto Voxel World 3D.

Tecnologia
• Godot Engine 4 (licença MIT) — godotengine.org
• GDScript, shaders GLSL do Godot
• Texturas, ícones, logotipo, efeitos sonoros e músicas gerados
  proceduralmente por scripts próprios (tools/gen_textures.py,
  tools/gen_audio.py). Nenhum asset de terceiros foi utilizado.

Inspiração
Jogos sandbox de blocos em geral. Todo o conteúdo — criaturas,
blocos, receitas, dimensões e chefes — é original.

Obrigado por jogar!""", 18)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.custom_minimum_size = Vector2(700, 0)
	sc.add_child(t)
	var tw := create_tween().set_loops()
	tw.tween_property(sc, "scroll_vertical", 400, 18.0)
	tw.tween_interval(2.0)
	tw.tween_property(sc, "scroll_vertical", 0, 0.5)
	var bar := HBoxContainer.new()
	bar.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(bar)
	_back_button(bar)


# ------------------------------------------------------------------ dialogs
func _make_dialog(title: String, text: String) -> VBoxContainer:
	_dialog_cancels = false
	if _dialog:
		_dialog.queue_free()
	_dialog = Control.new()
	_dialog.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dialog.add_child(UITheme.dim_background())
	var p := UITheme.center_panel(_dialog, Vector2(600, 280))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 14)
	p.add_child(v)
	v.add_child(UITheme.label(title, 26, UITheme.C_GOLD))
	var l := UITheme.label(text, 19)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(560, 0)
	v.add_child(l)
	_root.add_child(_dialog)
	return v


func _close_dialog() -> void:
	_dialog_cancels = false
	if _dialog:
		_dialog.queue_free()
		_dialog = null


func _message(title: String, text: String) -> void:
	var v := _make_dialog(title, text)
	var bar := HBoxContainer.new()
	bar.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(bar)
	bar.add_child(UITheme.button("OK", _close_dialog, 140, 48))


func _confirm(title: String, text: String, on_yes: Callable) -> void:
	var v := _make_dialog(title, text)
	var bar := HBoxContainer.new()
	bar.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(bar)
	bar.add_child(UITheme.button("Cancelar", _close_dialog, 160, 48))
	var yes := UITheme.button("Confirmar", func():
		_close_dialog()
		on_yes.call(), 160, 48)
	yes.add_theme_stylebox_override("normal", UITheme.sb(UITheme.C_DANGER.darkened(0.3), UITheme.C_DANGER, 2, 8, 14))
	bar.add_child(yes)


func _dialog_wait(text: String) -> void:
	var v := _make_dialog("Multiplayer", text)
	_dialog_cancels = true
	var bar := HBoxContainer.new()
	bar.alignment = BoxContainer.ALIGNMENT_END
	v.add_child(bar)
	bar.add_child(UITheme.button("Cancelar", _cancel_connecting, 160, 48))
