class_name GameUI
extends CanvasLayer
## Owns every in-game screen: HUD, touch controls, inventory/containers,
## pause menu, settings, chat, death screen, loading screen and overlays.
## Also routes keyboard shortcuts.

var session: Node
var hud: HUD
var touch: TouchControls
var inventory: InventoryScreen
var chat_open := false

var _root: Control
var _pause: Control
var _settings_wrap: Control
var _settings: SettingsPanel
var _death: Control
var _death_label: Label
var _loading: Control
var _loading_bar: ProgressBar
var _loading_tip: Label
var _chat: Control
var _chat_edit: LineEdit
var _fade: ColorRect
var _layout_bar: Control
var _player_list: Label
var _open_lan_btn: Button
var _invite_btn: Button
var _sign: Control
var _sign_edits: Array = []
var _sign_pos := Vector3i.ZERO
var sign_open := false
var _hidden_hud := false

const TIPS := [
	"Dica: soque árvores para conseguir troncos e fabrique tábuas no inventário.",
	"Dica: uma bancada de trabalho libera ferramentas, baús e fornalhas.",
	"Dica: tochas evitam que monstros apareçam perto da sua casa.",
	"Dica: durma em uma cama para pular a noite e definir seu ponto de renascimento.",
	"Dica: minérios raros como diamante ficam nas profundezas.",
	"Dica: misture água e lava para criar obsidiana.",
	"Dica: o Portal de Brasa leva à Dimensão Vulcânica.",
	"Dica: aldeões trocam itens por esmeraldas.",
	"Dica: domestique lobos com ossos e gatos com peixe cru.",
	"Dica: segure o dedo na tela para minerar; toque rápido para colocar blocos.",
]


func _ready() -> void:
	layer = 10
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = UITheme.get_theme()
	add_child(_root)
	hud = HUD.new()
	hud.session = session
	_root.add_child(hud)
	touch = TouchControls.new()
	touch.session = session
	_root.add_child(touch)
	inventory = InventoryScreen.new()
	inventory.session = session
	_root.add_child(inventory)
	_build_pause()
	_build_death()
	_build_chat()
	_build_sign()
	_build_loading()
	_build_layout_bar()
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_fade)
	_player_list = UITheme.label("", 18)
	UITheme.anchor(_player_list, Control.PRESET_CENTER_TOP, Vector2(-200, 60), Vector2(400, 300))
	_player_list.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_player_list.visible = false
	_root.add_child(_player_list)
	Settings.changed.connect(_update_touch_visibility)
	_update_touch_visibility()


func _update_touch_visibility() -> void:
	touch.visible = Settings.use_touch_controls() and not _hidden_hud
	if touch.visible and not is_blocking():
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func is_blocking() -> bool:
	return inventory.visible or _pause.visible or _settings_wrap.visible or _death.visible or chat_open or sign_open \
		or _loading.visible or touch.editing


func _any_screen() -> bool:
	return inventory.visible or _pause.visible or _settings_wrap.visible or chat_open or sign_open


# ------------------------------------------------------------------ building
func _full() -> Control:
	var c := Control.new()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.visible = false
	_root.add_child(c)
	return c


func _build_pause() -> void:
	_pause = _full()
	_pause.add_child(UITheme.dim_background())
	var p := UITheme.center_panel(_pause, Vector2(460, 560))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	p.add_child(v)
	v.add_child(UITheme.label("Jogo pausado", 30, UITheme.C_GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	v.add_child(UITheme.button("Voltar ao jogo", close_all))
	v.add_child(UITheme.button("Configurações", open_settings))
	v.add_child(UITheme.button("Conquistas e objetivos", _show_progress))
	if session.kind != "client":
		v.add_child(UITheme.button("Salvar agora", func():
			if session.save_game():
				hud.toast("Mundo salvo!")))
	_open_lan_btn = UITheme.button("Abrir para multiplayer (LAN/Internet)", func():
		var err := Net.open_to_lan()
		if err != OK:
			hud.toast(Lang.fmt("Não foi possível abrir o servidor (a porta %d pode estar em uso).", [Net.DEFAULT_PORT]))
		elif Net.room_code() != "":
			hud.toast(Lang.fmt("Servidor aberto! Código da sala: %s", [Net.room_code()]))
		else:
			hud.toast(Lang.fmt("Servidor aberto na porta %d.", [Net.port]))
		close_all())
	v.add_child(_open_lan_btn)
	_invite_btn = UITheme.button("Copiar convite", func():
		DisplayServer.clipboard_set(Net.invite_text())
		hud.toast("Convite copiado. Cole numa mensagem para seus amigos."))
	v.add_child(_invite_btn)
	v.add_child(UITheme.button("Salvar e sair para o menu", func(): session.quit_to_menu()))
	var info := UITheme.label("", 15, UITheme.C_TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	info.name = "Info"
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(info)
	_settings_wrap = _full()
	_settings_wrap.add_child(UITheme.dim_background())
	_settings = SettingsPanel.new()
	UITheme.anchor(_settings, Control.PRESET_CENTER, Vector2(-460, -310), Vector2(920, 620))
	_settings_wrap.add_child(_settings)
	_settings.closed.connect(func():
		_settings_wrap.visible = false
		_pause.visible = true)
	_settings.edit_layout_requested.connect(_start_layout_edit)


func _build_layout_bar() -> void:
	_layout_bar = HBoxContainer.new()
	UITheme.anchor(_layout_bar, Control.PRESET_CENTER_TOP, Vector2(-260, 20), Vector2(520, 56))
	_layout_bar.visible = false
	_layout_bar.add_child(UITheme.button("Salvar layout", func():
		touch.save_layout()
		_end_layout_edit(), 160))
	_layout_bar.add_child(UITheme.button("Padrão", func(): touch.reset_layout(), 120))
	_layout_bar.add_child(UITheme.button("Cancelar", func():
		touch._load_layout()
		_end_layout_edit(), 140))
	_root.add_child(_layout_bar)


func _start_layout_edit() -> void:
	_settings_wrap.visible = false
	_pause.visible = false
	touch.visible = true
	touch.editing = true
	_layout_bar.visible = true
	hud.visible = false


func _end_layout_edit() -> void:
	touch.editing = false
	_layout_bar.visible = false
	hud.visible = true
	_update_touch_visibility()
	_pause.visible = true


func _build_death() -> void:
	_death = _full()
	var bg := ColorRect.new()
	bg.color = Color(0.45, 0.0, 0.0, 0.5)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_death.add_child(bg)
	var v := VBoxContainer.new()
	UITheme.anchor(v, Control.PRESET_CENTER, Vector2(-260, -150), Vector2(520, 300))
	v.add_theme_constant_override("separation", 16)
	_death.add_child(v)
	v.add_child(UITheme.label("Você morreu!", 48, Color(1, 0.85, 0.85), HORIZONTAL_ALIGNMENT_CENTER))
	_death_label = UITheme.label("", 20, Color.WHITE, HORIZONTAL_ALIGNMENT_CENTER)
	_death_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_death_label)
	v.add_child(UITheme.button("Renascer", func():
		_death.visible = false
		session.respawn_player()
		_capture()))
	v.add_child(UITheme.button("Sair para o menu", func(): session.quit_to_menu()))


func _build_chat() -> void:
	_chat = _full()
	var bar := HBoxContainer.new()
	UITheme.anchor(bar, Control.PRESET_BOTTOM_WIDE, Vector2(12, -150), Vector2(-24, 56))
	bar.offset_right = -12
	_chat.add_child(bar)
	_chat_edit = LineEdit.new()
	_chat_edit.placeholder_text = "Digite uma mensagem ou /ajuda"
	_chat_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_chat_edit.max_length = 200
	_chat_edit.text_submitted.connect(_send_chat)
	# the LineEdit has focus, so Esc never reaches _unhandled_input
	_chat_edit.gui_input.connect(func(e: InputEvent):
		if e is InputEventKey and e.pressed and e.keycode == KEY_ESCAPE:
			_chat_edit.accept_event()
			close_all())
	bar.add_child(_chat_edit)
	bar.add_child(UITheme.button("Enviar", func(): _send_chat(_chat_edit.text), 120))
	bar.add_child(UITheme.button("Fechar", close_all, 110))
	bar.add_child(UITheme.button("✕", close_all, 56))


## Sign editor: four lines, kept at the top of the screen so the phone's
## keyboard does not cover them. Enter moves to the next line; on the last
## one, or with "Pronto", the text is saved.
func _build_sign() -> void:
	_sign = _full()
	_sign.add_child(UITheme.dim_background())
	var p := UITheme.panel()
	UITheme.anchor(p, Control.PRESET_CENTER_TOP, Vector2(-270, 12), Vector2(540, 0))
	_sign.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	v.add_child(UITheme.label("Escreva na placa", 26, UITheme.C_GOLD, HORIZONTAL_ALIGNMENT_CENTER))
	for i in SignTexts.LINES:
		var e := LineEdit.new()
		e.max_length = SignTexts.LINE_MAX
		e.alignment = HORIZONTAL_ALIGNMENT_CENTER
		e.placeholder_text = Lang.fmt("Linha %d", [i + 1])
		e.custom_minimum_size = Vector2(0, 50)
		e.select_all_on_focus = false
		var idx := i
		e.text_submitted.connect(func(_t: String): _sign_next(idx))
		# the LineEdit has focus, so Esc never reaches _unhandled_input
		e.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventKey and ev.pressed and ev.keycode == KEY_ESCAPE:
				e.accept_event()
				close_all())
		v.add_child(e)
		_sign_edits.append(e)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 12)
	row.add_child(UITheme.button("Pronto", _sign_done, 190))
	row.add_child(UITheme.button("Cancelar", close_all, 190))
	v.add_child(row)


func _open_sign(d: Dictionary) -> void:
	_sign_pos = d.get("pos", Vector3i.ZERO)
	var lines := SignTexts.clean_lines(d.get("data", {}).get("lines", []))
	for i in _sign_edits.size():
		_sign_edits[i].text = lines[i]
	sign_open = true
	_sign.visible = true
	var first: LineEdit = _sign_edits[0]
	first.grab_focus()
	first.caret_column = first.text.length()


func _sign_next(i: int) -> void:
	if i + 1 < _sign_edits.size():
		var e: LineEdit = _sign_edits[i + 1]
		e.grab_focus()
		e.caret_column = e.text.length()
	else:
		_sign_done()


func _sign_done() -> void:
	if not sign_open:
		return
	var lines: Array = []
	for e in _sign_edits:
		lines.append(e.text)
	session.set_sign_text(_sign_pos, lines)
	close_all()


func _build_loading() -> void:
	_loading = _full()
	var bg := TextureRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var grad := GradientTexture2D.new()
	var g := Gradient.new()
	g.set_color(0, Color(0.06, 0.08, 0.14))
	g.set_color(1, Color(0.12, 0.18, 0.14))
	grad.gradient = g
	grad.fill_from = Vector2(0, 0)
	grad.fill_to = Vector2(0, 1)
	bg.texture = grad
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	_loading.add_child(bg)
	var v := VBoxContainer.new()
	UITheme.anchor(v, Control.PRESET_CENTER, Vector2(-320, -120), Vector2(640, 240))
	v.add_theme_constant_override("separation", 18)
	_loading.add_child(v)
	var logo := TextureRect.new()
	logo.texture = load("res://assets/textures/logo.png")
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.custom_minimum_size = Vector2(640, 120)
	v.add_child(logo)
	v.add_child(UITheme.label("Gerando terreno...", 24, UITheme.C_TEXT, HORIZONTAL_ALIGNMENT_CENTER))
	_loading_bar = ProgressBar.new()
	_loading_bar.custom_minimum_size = Vector2(640, 22)
	_loading_bar.max_value = 1.0
	_loading_bar.show_percentage = false
	_loading_bar.add_theme_stylebox_override("background", UITheme.sb(Color(0.05, 0.05, 0.07), UITheme.C_BORDER, 2, 6, 0))
	_loading_bar.add_theme_stylebox_override("fill", UITheme.sb(UITheme.C_ACCENT, Color(0, 0, 0, 0), 0, 6, 0))
	v.add_child(_loading_bar)
	_loading_tip = UITheme.label(TIPS.pick_random(), 17, UITheme.C_TEXT_DIM, HORIZONTAL_ALIGNMENT_CENTER)
	_loading_tip.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_loading_tip)


# ------------------------------------------------------------------ open / close
func _release() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	touch.release_all()
	var inp: PlayerInput = session.player.input
	inp.move = Vector2.ZERO
	inp.attack = false
	inp.use = false
	inp.jump = false


func _capture() -> void:
	if not Settings.use_touch_controls():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func close_all() -> void:
	if inventory.visible:
		inventory.close()
	_pause.visible = false
	_settings_wrap.visible = false
	chat_open = false
	_chat.visible = false
	if sign_open:
		sign_open = false
		_sign.visible = false
		for e in _sign_edits:
			e.release_focus()
	_capture()


func on_screen_closed(_s: Node) -> void:
	if not _any_screen():
		_capture()


func open_inventory() -> void:
	if is_blocking():
		return
	_release()
	inventory.open("inventory")


func open_block_ui(d: Dictionary) -> void:
	_release()
	match d.get("ui", ""):
		"crafting":
			inventory.open("crafting", d)
		"chest":
			inventory.open("chest", d)
		"furnace":
			inventory.open("furnace", d)
		"sign":
			_open_sign(d)


func try_open_block_ui(_p: Vector3i, _b: int) -> bool:
	return false


func open_trade(info: Dictionary) -> void:
	_release()
	inventory.open("trade", {"trade": info})


func on_container_removed(p: Vector3i) -> void:
	if sign_open and _sign_pos == p:
		close_all()
	if inventory.visible and inventory.container_pos == p and (inventory.mode == "chest" or inventory.mode == "furnace"):
		inventory.cursor = null
		inventory.close()


func on_container_tick(p: Vector3i, be: Dictionary) -> void:
	inventory.on_container_tick(p, be)


func open_pause() -> void:
	if _death.visible or _loading.visible:
		return
	if inventory.visible:
		inventory.close()
	_release()
	chat_open = false
	_chat.visible = false
	_pause.visible = true
	var info: Label = _pause.find_child("Info", true, false)
	if info:
		var w: Dictionary = session.meta
		info.text = Lang.fmt("%s • %s • %s\n%s • Dia %d • %s", [w.get("name", ""), UITheme.mode_name(session.player.mode), UITheme.difficulty_name(session.difficulty),
			UITheme.dimension_name(session.world.dimension), session.sky.day_count + 1, session.sky.clock_string()])
		if Net.active:
			var names: Array = [session.player.player_name]
			for rp in session.remote_players.values():
				names.append(rp.player_name)
			info.text += Lang.fmt("\nJogadores online (%d): %s", [names.size(), ", ".join(PackedStringArray(names))])
			if Net.is_host and Net.room_code() != "":
				info.text += Lang.fmt("\nCódigo da sala: %s", [Net.room_code()])
	_open_lan_btn.visible = session.kind == "single" and not Net.active and not OS.has_feature("web")
	_invite_btn.visible = Net.active and Net.is_host
	if session.is_server() and not session.net_active():
		session.save_game()


func open_settings() -> void:
	_pause.visible = false
	_settings_wrap.visible = true


func open_chat(prefill: String) -> void:
	if is_blocking():
		return
	_release()
	chat_open = true
	_chat.visible = true
	_chat_edit.text = prefill
	_chat_edit.grab_focus()
	_chat_edit.caret_column = prefill.length()


func _send_chat(text: String) -> void:
	text = text.strip_edges()
	_chat_edit.text = ""
	chat_open = false
	_chat.visible = false
	_capture()
	if text == "":
		return
	if text.begins_with("/"):
		if session.kind == "client":
			Net.send_chat(text)
		else:
			hud.chat_line("> " + text)
			hud.chat_line(Lang.unpack(session.run_command(text)))
		return
	if session.net_active():
		Net.send_chat(text)
	else:
		hud.chat_line("<%s> %s" % [session.player.player_name, text])


func _show_progress() -> void:
	var p := Control.new()
	p.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	p.add_child(UITheme.dim_background())
	var panel := UITheme.center_panel(p, Vector2(760, 600))
	var v := VBoxContainer.new()
	panel.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	var t := UITheme.label(Lang.fmt("Conquistas (%d/%d)", [session.progress.count_done(), Progress.GOALS.size()]), 26, UITheme.C_GOLD)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(t)
	top.add_child(UITheme.button("Fechar", func(): p.queue_free(), 120, 44))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(720, 500)
	v.add_child(sc)
	var list := VBoxContainer.new()
	sc.add_child(list)
	for g in Progress.GOALS:
		var done: bool = session.progress.is_done(g[0])
		var l := UITheme.label(("✔ " if done else "• ") + Lang.t(g[1]) + " — " + Lang.t(g[2]), 17, UITheme.C_ACCENT if done else UITheme.C_TEXT_DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(700, 0)
		list.add_child(l)
	var st: Dictionary = session.progress.stats
	list.add_child(UITheme.label(Lang.fmt("Blocos minerados: %d • Colocados: %d • Itens fabricados: %d • Criaturas derrotadas: %d", [
		int(st.get("mined", 0)), int(st.get("placed", 0)), int(st.get("crafted", 0)), int(st.get("kills", 0))]), 16, UITheme.C_TEXT))
	_root.add_child(p)


func show_death(msg: String) -> void:
	if inventory.visible:
		inventory.close()
	_release()
	_pause.visible = false
	_death_label.text = "%s %s" % [session.player.player_name, msg]
	_death.visible = true


func show_loading(v: bool) -> void:
	_loading.visible = v
	if v:
		_loading_tip.text = TIPS.pick_random()
		_release()


func set_loading_progress(f: float) -> void:
	_loading_bar.value = f


func set_portal_overlay(v: float) -> void:
	hud.set_portal(v)


func fade_sleep() -> void:
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 0.8)
	tw.tween_interval(0.6)
	tw.tween_property(_fade, "color:a", 0.0, 1.0)


# ------------------------------------------------------------------ keyboard
## Android "Back" arrives as a notification (quit_on_go_back is off, see Game).
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		back_pressed()


## Same as Esc: leave the layout editor, close the open screen or open pause.
func back_pressed() -> void:
	if touch.editing:
		touch._load_layout()
		_end_layout_edit()
	elif _settings_wrap.visible:
		_settings_wrap.visible = false
		_pause.visible = true
	elif _any_screen():
		close_all()
	elif not _death.visible and not _loading.visible:
		open_pause()


func _unhandled_input(event: InputEvent) -> void:
	var back: bool = event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_BACK
	if back or event.is_action_pressed("pause") or (event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE):
		back_pressed()
		get_viewport().set_input_as_handled()
		return
	if chat_open or sign_open:
		return
	if event.is_action_pressed("inventory"):
		if inventory.visible:
			inventory.close()
		elif not is_blocking():
			open_inventory()
		get_viewport().set_input_as_handled()
	elif is_blocking():
		return
	elif event.is_action_pressed("chat"):
		open_chat("")
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("command"):
		open_chat("/")
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("debug"):
		hud.toggle_debug()
	elif event.is_action_pressed("quicksave"):
		if session.is_server() and session.save_game():
			hud.toast("Mundo salvo!")
	elif event.is_action_pressed("screenshot"):
		_screenshot()
	elif event is InputEventKey and event.pressed and event.keycode == KEY_F1:
		_hidden_hud = not _hidden_hud
		hud.visible = not _hidden_hud
		_update_touch_visibility()
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED and not Settings.use_touch_controls():
		_capture()


func _process(_dt: float) -> void:
	_player_list.visible = Input.is_action_pressed("player_list") and Net.active and not is_blocking()
	if _player_list.visible:
		var names: Array = [Lang.fmt("%s (você)", [session.player.player_name])]
		for rp in session.remote_players.values():
			names.append(rp.player_name)
		_player_list.text = Lang.t("Jogadores online:") + "\n" + "\n".join(PackedStringArray(names))


func _screenshot() -> void:
	var img := get_viewport().get_texture().get_image()
	DirAccess.make_dir_recursive_absolute("user://screenshots")
	var path := "user://screenshots/%s.png" % Time.get_datetime_string_from_system().replace(":", "-")
	img.save_png(path)
	hud.toast(Lang.fmt("Captura salva: %s", [path.get_file()]))
