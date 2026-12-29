class_name SettingsPanel
extends PanelContainer
## Settings window shared by the main menu and the pause menu: graphics
## (presets Baixa/Média/Alta/Personalizada), controls (mouse/touch
## sensitivity, inversion, button size/opacity/position, handedness), audio
## volumes per bus, and game options.

signal closed
signal edit_layout_requested

var _tabs: TabContainer
var _preset_btn: OptionButton
var _building := false
var allow_layout_edit := true


func _ready() -> void:
	custom_minimum_size = Vector2(900, 600)
	var root := VBoxContainer.new()
	add_child(root)
	var top := HBoxContainer.new()
	root.add_child(top)
	var t := UITheme.label("Configurações", 28, UITheme.C_GOLD)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(t)
	top.add_child(UITheme.button("Voltar", func(): closed.emit(), 140, 46))
	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_tabs)
	_build()
	Settings.changed.connect(_sync_preset)


func _build() -> void:
	if is_queued_for_deletion():   # the menu around it is being rebuilt
		return
	_building = true
	for c in _tabs.get_children():
		c.queue_free()
	# ---------------- graphics
	var g := _page("Gráficos")
	var row := HBoxContainer.new()
	row.add_child(_name_label("Qualidade gráfica"))
	_preset_btn = OptionButton.new()
	for p in ["Baixa", "Média", "Alta", "Personalizada"]:
		_preset_btn.add_item(p)
	_preset_btn.custom_minimum_size = Vector2(260, 46)
	_preset_btn.focus_mode = Control.FOCUS_NONE
	_preset_btn.item_selected.connect(func(i):
		if _building:
			return
		if i < 3:
			Settings.apply_preset(["low", "medium", "high"][i])
			_build())
	row.add_child(_preset_btn)
	g.add_child(row)
	_check(g, "Economia de bateria", "battery_saver")
	var cap: Dictionary = Settings.SAVER
	var saver_info := UITheme.label(Lang.fmt("Limita a %d FPS (%d com o jogo em segundo plano), a distância a %d chunks e a resolução a %d%%, e reduz partículas e criaturas. As escolhas abaixo voltam quando você desligar.", [
		cap["max_fps"], Settings.BACKGROUND_FPS, cap["render_distance"], roundi(float(cap["resolution_scale"]) * 100.0)]), 15, UITheme.C_TEXT_DIM)
	saver_info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	saver_info.custom_minimum_size = Vector2(760, 0)
	g.add_child(saver_info)
	_sync_preset()
	_slider(g, "Distância de renderização (chunks)", "render_distance", 2, 12, 1)
	_slider(g, "Escala de resolução 3D", "resolution_scale", 0.4, 1.0, 0.05)
	_slider(g, "Campo de visão (FOV)", "fov", 55, 110, 1)
	_slider(g, "Partículas", "particles", 0.0, 1.0, 0.1)
	_slider(g, "Máximo de criaturas", "max_entities", 10, 80, 2)
	_slider(g, "Brilho", "brightness", 0.0, 1.0, 0.05)
	_slider(g, "Limite de FPS (0 = sem limite)", "max_fps", 0, 144, 5)
	_check(g, "Nuvens", "clouds")
	_check(g, "Chuva e neve", "weather_effects")
	_check(g, "Sombras", "shadows")
	_check(g, "Névoa", "fog")
	_check(g, "Folhas detalhadas", "fancy_leaves")
	_check(g, "Sincronização vertical (VSync)", "vsync")
	_check(g, "Balanço da câmera ao andar", "view_bobbing")
	_check(g, "Mostrar FPS", "show_fps")
	# ---------------- controls
	var c := _page("Controles")
	_slider(c, "Sensibilidade do mouse", "sensitivity", 0.05, 1.0, 0.01)
	_slider(c, "Sensibilidade do toque", "touch_sensitivity", 0.05, 1.2, 0.01)
	_check(c, "Inverter eixo vertical da câmera", "invert_y")
	var trow := HBoxContainer.new()
	trow.add_child(_name_label("Controles de toque"))
	var ob := OptionButton.new()
	for o in ["Automático", "Sempre ligados", "Desligados"]:
		ob.add_item(o)
	ob.selected = ["auto", "on", "off"].find(str(Settings.get_v("touch_controls", "auto")))
	ob.custom_minimum_size = Vector2(260, 46)
	ob.focus_mode = Control.FOCUS_NONE
	ob.item_selected.connect(func(i): Settings.set_v("touch_controls", ["auto", "on", "off"][i]))
	trow.add_child(ob)
	c.add_child(trow)
	_slider(c, "Tamanho dos botões", "button_scale", 0.6, 1.6, 0.05)
	_slider(c, "Opacidade dos botões", "button_opacity", 0.15, 1.0, 0.05)
	_check(c, "Modo canhoto (inverte os lados)", "left_handed")
	_check(c, "Pulo automático (toque)", "auto_jump")
	_check(c, "Prévia do bloco ao construir", "placement_preview")
	if allow_layout_edit:
		var eb := UITheme.button("Editar posição dos botões", func(): edit_layout_requested.emit(), 0, 50)
		c.add_child(eb)
	else:
		c.add_child(UITheme.label("A posição dos botões pode ser editada durante o jogo (Pausa → Configurações).", 15, UITheme.C_TEXT_DIM))
	var rb := UITheme.button("Restaurar posição padrão dos botões", func(): Settings.set_v("touch_layout", {}), 0, 50)
	c.add_child(rb)
	c.add_child(UITheme.label("Teclado: WASD mover • Espaço pular • Shift agachar • Ctrl correr • E inventário\nQ soltar • T chat • F2 captura de tela • F3 depuração • F5 salvar • Tab jogadores • 1-9 barra rápida • Esc pausa", 15, UITheme.C_TEXT_DIM))
	# ---------------- audio
	var a := _page("Áudio")
	_slider(a, "Volume geral", "vol_master", 0.0, 1.0, 0.05)
	_slider(a, "Música", "vol_music", 0.0, 1.0, 0.05)
	_slider(a, "Efeitos sonoros", "vol_sfx", 0.0, 1.0, 0.05)
	_slider(a, "Ambiente", "vol_ambient", 0.0, 1.0, 0.05)
	_slider(a, "Interface", "vol_ui", 0.0, 1.0, 0.05)
	# ---------------- game
	var j := _page("Jogo")
	var lr := HBoxContainer.new()
	var ll := _name_label("Idioma / Language")
	ll.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	lr.add_child(ll)
	var lob := OptionButton.new()
	lob.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # each language in its own words
	var codes: Array = Lang.LANGUAGES.keys()
	for code in codes:
		lob.add_item(Lang.LANGUAGES[code])
	lob.selected = codes.find(str(Settings.get_v("language", "pt_BR")))
	lob.custom_minimum_size = Vector2(300, 46)
	lob.focus_mode = Control.FOCUS_NONE
	lob.item_selected.connect(func(i):
		if not _building:
			Settings.set_v("language", codes[i])
			_build.call_deferred())
	lr.add_child(lob)
	j.add_child(lr)
	var nr := HBoxContainer.new()
	nr.add_child(_name_label("Nome do jogador"))
	var le := LineEdit.new()
	le.text = str(Settings.get_v("player_name", ""))
	le.max_length = 16
	le.custom_minimum_size = Vector2(300, 46)
	le.text_changed.connect(func(tx):
		var clean: String = tx.strip_edges()
		if clean.length() >= 2:
			Settings.set_v("player_name", clean))
	nr.add_child(le)
	j.add_child(nr)
	_slider(j, "Duração do dia (segundos)", "day_length", 300, 2400, 60)
	_slider(j, "Salvamento automático (minutos)", "autosave_minutes", 0.5, 10, 0.5)
	_check(j, "Mostrar objetivos na tela", "show_objectives")
	_building = false


func _sync_preset() -> void:
	if _preset_btn == null:
		return
	_building = true
	_preset_btn.selected = ["low", "medium", "high", "custom"].find(str(Settings.get_v("graphics_preset", "medium")))
	_building = false


func _page(title: String) -> VBoxContainer:
	var sc := ScrollContainer.new()
	sc.name = title
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tabs.add_child(sc)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	sc.add_child(v)
	return v


func _name_label(t: String) -> Label:
	var l := UITheme.label(t, 18)
	l.custom_minimum_size = Vector2(380, 0)
	return l


func _slider(parent: Control, title: String, key: String, mn: float, mx: float, step: float) -> void:
	var row := HBoxContainer.new()
	row.add_child(_name_label(title))
	var s := HSlider.new()
	s.min_value = mn
	s.max_value = mx
	s.step = step
	s.value = float(Settings.get_v(key, mn))
	s.custom_minimum_size = Vector2(300, 40)
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.focus_mode = Control.FOCUS_NONE
	var val := UITheme.label(_fmt(s.value, step), 18, UITheme.C_ACCENT)
	val.custom_minimum_size = Vector2(70, 0)
	s.value_changed.connect(func(v):
		val.text = _fmt(v, step)
		if _building:
			return
		var is_int := typeof(Settings.data.get(key)) == TYPE_INT
		Settings.set_v(key, int(v) if is_int else v))
	row.add_child(s)
	row.add_child(val)
	parent.add_child(row)


func _fmt(v: float, step: float) -> String:
	return str(int(v)) if step >= 1.0 else "%.2f" % v


func _check(parent: Control, title: String, key: String) -> void:
	var cb := CheckButton.new()
	cb.text = title
	cb.button_pressed = bool(Settings.get_v(key, false))
	cb.focus_mode = Control.FOCUS_NONE
	cb.custom_minimum_size = Vector2(0, 40)
	cb.toggled.connect(func(v):
		if not _building:
			Settings.set_v(key, v))
	parent.add_child(cb)
