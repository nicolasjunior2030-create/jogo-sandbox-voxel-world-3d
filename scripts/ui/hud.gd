class_name HUD
extends Control
## In-game heads-up display: crosshair, hotbar (tappable), hearts, hunger,
## armour, air bubbles, XP bar, boss bar, chat log, toasts, pickup notices,
## adventure objective, debug overlay, damage / underwater / portal tints.

var session: Node
var hotbar: Array[ItemSlot] = []
var _hotbar_box: HBoxContainer
var _stats: Control
var _xp_label: Label
var _held_label: Label
var _held_t := 0.0
var _boss_box: VBoxContainer
var _boss_label: Label
var _boss_bar: ProgressBar
var _chat_box: VBoxContainer
var _toast_box: VBoxContainer
var _pickup_box: VBoxContainer
var _objective: Label
var _debug: Label
var _fps: Label
var _saving: Label
var _saving_t := 0.0
var _flash: ColorRect
var _water: ColorRect
var _portal: ColorRect
var _crosshair: TextureRect
var _crack: TextureProgressBar
var debug_visible := false
var _tex: Dictionary = {}
var _last_held := ""
var _hp_shake := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for n in ["heart_full", "heart_empty", "food_full", "food_empty", "armor_full", "armor_empty", "bubble", "crosshair"]:
		_tex[n] = load("res://assets/textures/ui/%s.png" % n)
	_water = _overlay(Color(0.1, 0.25, 0.6, 0.0))
	_portal = _overlay(Color(0.6, 0.2, 0.9, 0.0))
	_flash = _overlay(Color(0.8, 0.05, 0.05, 0.0))
	_crosshair = TextureRect.new()
	_crosshair.texture = _tex["crosshair"]
	UITheme.anchor(_crosshair, Control.PRESET_CENTER, Vector2(-16, -16), Vector2(32, 32))
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	add_child(_crosshair)
	# hotbar
	_hotbar_box = HBoxContainer.new()
	_hotbar_box.add_theme_constant_override("separation", 2)
	UITheme.anchor(_hotbar_box, Control.PRESET_CENTER_BOTTOM, Vector2(-9 * 60 / 2.0, -70), Vector2(9 * 60, 58))
	add_child(_hotbar_box)
	for i in 9:
		var s := ItemSlot.new(58.0)
		s.index = i
		s.activated.connect(func(slot, _alt): session.player.select_slot(slot.index))
		_hotbar_box.add_child(s)
		hotbar.append(s)
	# stats bars (custom draw)
	_stats = Control.new()
	_stats.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITheme.anchor(_stats, Control.PRESET_CENTER_BOTTOM, Vector2(-270, -132), Vector2(540, 60))
	_stats.draw.connect(_draw_stats)
	add_child(_stats)
	_xp_label = UITheme.label("", 18, Color(0.6, 1.0, 0.4), HORIZONTAL_ALIGNMENT_CENTER)
	UITheme.anchor(_xp_label, Control.PRESET_CENTER_BOTTOM, Vector2(-40, -106), Vector2(80, 24))
	add_child(_xp_label)
	_held_label = UITheme.label("", 20, UITheme.C_TEXT, HORIZONTAL_ALIGNMENT_CENTER)
	UITheme.anchor(_held_label, Control.PRESET_CENTER_BOTTOM, Vector2(-200, -168), Vector2(400, 28))
	add_child(_held_label)
	# boss bar
	_boss_box = VBoxContainer.new()
	UITheme.anchor(_boss_box, Control.PRESET_CENTER_TOP, Vector2(-260, 16), Vector2(520, 50))
	_boss_box.visible = false
	_boss_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_boss_box)
	_boss_label = UITheme.label("", 20, UITheme.C_GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	_boss_box.add_child(_boss_label)
	_boss_bar = ProgressBar.new()
	_boss_bar.custom_minimum_size = Vector2(520, 14)
	_boss_bar.show_percentage = false
	_boss_bar.max_value = 1.0
	_boss_bar.add_theme_stylebox_override("background", UITheme.sb(Color(0.1, 0.05, 0.05, 0.85), Color(0.4, 0.2, 0.2), 1, 3, 0))
	_boss_bar.add_theme_stylebox_override("fill", UITheme.sb(Color(0.85, 0.2, 0.5), Color(0, 0, 0, 0), 0, 3, 0))
	_boss_box.add_child(_boss_bar)
	# chat log
	_chat_box = VBoxContainer.new()
	UITheme.anchor(_chat_box, Control.PRESET_BOTTOM_LEFT, Vector2(12, -330), Vector2(560, 180))
	_chat_box.alignment = BoxContainer.ALIGNMENT_END
	_chat_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_chat_box)
	# toasts
	_toast_box = VBoxContainer.new()
	UITheme.anchor(_toast_box, Control.PRESET_CENTER_TOP, Vector2(-300, 86), Vector2(600, 100))
	_toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toast_box)
	_pickup_box = VBoxContainer.new()
	UITheme.anchor(_pickup_box, Control.PRESET_BOTTOM_RIGHT, Vector2(-300, -330), Vector2(280, 150))
	_pickup_box.alignment = BoxContainer.ALIGNMENT_END
	_pickup_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_pickup_box)
	_objective = UITheme.label("", 18, UITheme.C_GOLD)
	# right of the touch chat button (top-left corner)
	_objective.position = Vector2(110, 14)
	_objective.size = Vector2(520, 60)
	_objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_objective)
	_debug = UITheme.label("", 16, Color.WHITE)
	_debug.position = Vector2(14, 70)
	_debug.visible = false
	add_child(_debug)
	_fps = UITheme.label("", 16, Color(0.8, 1, 0.8))
	UITheme.anchor(_fps, Control.PRESET_TOP_RIGHT, Vector2(-170, 10), Vector2(170, 24))
	add_child(_fps)
	_saving = UITheme.label("Salvando...", 16, UITheme.C_TEXT_DIM)
	UITheme.anchor(_saving, Control.PRESET_BOTTOM_RIGHT, Vector2(-130, -34), Vector2(170, 24))
	_saving.visible = false
	add_child(_saving)
	session.player.stats_changed.connect(refresh)
	session.message.connect(chat_line)
	refresh()


func _overlay(c: Color) -> ColorRect:
	var r := ColorRect.new()
	r.color = c
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(r)
	return r


func refresh() -> void:
	var p: Player = session.player
	var inv := p.inventory
	for i in 9:
		hotbar[i].set_stack(inv.slots[i])
		hotbar[i].selected = i == inv.selected
		hotbar[i].queue_redraw()
	var survival := p.mode == "survival" or p.mode == "adventure"
	_stats.visible = survival
	_xp_label.visible = survival and p.xp_level > 0
	_xp_label.text = str(p.xp_level)
	_stats.queue_redraw()
	var held := inv.held_id()
	if held != _last_held:
		_last_held = held
		if held != "":
			_held_label.text = Registry.item_display(held)
			_held_t = 2.0


func _draw_stats() -> void:
	var p: Player = session.player
	var shake := Vector2(0, randf_range(-2, 2)) if p.health <= 4.0 else Vector2.ZERO
	var sz := 22.0
	# hearts (left), food (right)
	for i in 10:
		var pos := Vector2(i * (sz + 1), 28) + (shake if i % 2 == 0 else -shake)
		_stats.draw_texture_rect(_tex["heart_empty"], Rect2(pos, Vector2(sz, sz)), false)
		var v := p.health - i * 2.0
		if v >= 2.0:
			_stats.draw_texture_rect(_tex["heart_full"], Rect2(pos, Vector2(sz, sz)), false)
		elif v >= 1.0:
			var tw: float = (_tex["heart_full"] as Texture2D).get_width()
			var th: float = (_tex["heart_full"] as Texture2D).get_height()
			_stats.draw_texture_rect_region(_tex["heart_full"], Rect2(pos, Vector2(sz * 0.5, sz)), Rect2(0, 0, tw * 0.5, th))
		if p.absorption > 0.0 and i < ceili(p.absorption / 2.0):
			_stats.draw_rect(Rect2(pos + Vector2(4, 4), Vector2(sz - 8, sz - 8)), Color(1.0, 0.85, 0.2, 0.7))
	var poisoned := p.effects.has("poison")
	if poisoned:
		_stats.draw_rect(Rect2(0, 28, 10 * (sz + 1), sz), Color(0.3, 0.8, 0.2, 0.3))
	for i in 10:
		var pos := Vector2(540 - (i + 1) * (sz + 1), 28)
		_stats.draw_texture_rect(_tex["food_empty"], Rect2(pos, Vector2(sz, sz)), false)
		var v := p.hunger - i * 2.0
		if v >= 2.0:
			_stats.draw_texture_rect(_tex["food_full"], Rect2(pos, Vector2(sz, sz)), false)
		elif v >= 1.0:
			var tw: float = (_tex["food_full"] as Texture2D).get_width()
			var th: float = (_tex["food_full"] as Texture2D).get_height()
			_stats.draw_texture_rect_region(_tex["food_full"], Rect2(pos + Vector2(sz * 0.5, 0), Vector2(sz * 0.5, sz)), Rect2(tw * 0.5, 0, tw * 0.5, th))
	if p.effects.has("hunger"):
		_stats.draw_rect(Rect2(540 - 10 * (sz + 1), 28, 10 * (sz + 1), sz), Color(0.5, 0.7, 0.2, 0.3))
	# armour above hearts
	var ap := p.inventory.armor_points()
	if ap > 0:
		for i in 10:
			var pos := Vector2(i * (sz + 1), 2)
			_stats.draw_texture_rect(_tex["armor_full"] if ap >= (i + 1) * 2 else _tex["armor_empty"], Rect2(pos, Vector2(sz, sz)), false)
	# air bubbles above food
	if p.head_in_water or p.air < 300.0:
		var bubbles := ceili(p.air / 30.0)
		for i in bubbles:
			_stats.draw_texture_rect(_tex["bubble"], Rect2(Vector2(540 - (i + 1) * (sz + 1), 2), Vector2(sz, sz)), false)
	# xp bar
	var w := 540.0
	_stats.draw_rect(Rect2(0, 54, w, 6), Color(0, 0, 0, 0.7))
	_stats.draw_rect(Rect2(0, 54, w * p.xp_progress, 6), Color(0.5, 0.95, 0.3))


func _process(delta: float) -> void:
	var p: Player = session.player
	_stats.queue_redraw()
	if _held_t > 0.0:
		_held_t -= delta
		_held_label.modulate.a = clampf(_held_t, 0.0, 1.0)
	else:
		_held_label.modulate.a = 0.0
	_flash.color.a = maxf(0.0, _flash.color.a - delta * 1.5)
	_water.color = Color(0.1, 0.25, 0.6, 0.35) if p.head_in_water else (Color(0.9, 0.3, 0.05, 0.6) if session.sky.underwater == 2 else Color(0, 0, 0, 0))
	_crosshair.visible = not Settings.use_touch_controls() or not p.target.is_empty() or p.target_entity != null
	for c in _chat_box.get_children():
		c.set_meta("t", float(c.get_meta("t")) - delta)
		var t: float = c.get_meta("t")
		c.modulate.a = clampf(t, 0.0, 1.0) if not session.ui.chat_open else 1.0
		if t < -60.0:
			c.queue_free()
	for c in _toast_box.get_children() + _pickup_box.get_children():
		c.set_meta("t", float(c.get_meta("t")) - delta)
		c.modulate.a = clampf(float(c.get_meta("t")), 0.0, 1.0)
		if float(c.get_meta("t")) <= 0.0:
			c.queue_free()
	if _saving_t > 0.0:
		_saving_t -= delta
		_saving.visible = _saving_t > 0.0
	_fps.visible = bool(Settings.get_v("show_fps", false)) or debug_visible
	_fps.text = "%d FPS" % Engine.get_frames_per_second()
	# Settings "show_objectives"; the world flag (adventure) forces it on
	var objectives: bool = bool(Settings.get_v("show_objectives", true)) and p.mode != "creative" and p.mode != "spectator"
	if objectives or (p.mode == "adventure" and bool(session.meta.get("show_objectives", false))):
		var g: Array = session.progress.current_objective()
		_objective.text = Lang.fmt("Objetivo: %s — %s", [[g[1]], [g[2]]]) if g.size() > 0 else Lang.t("Todos os objetivos concluídos!")
	else:
		_objective.text = ""
	if debug_visible:
		_debug.visible = true
		_debug.text = _debug_text()
	else:
		_debug.visible = false


func _debug_text() -> String:
	var p: Player = session.player
	var w: World = session.world
	var pos := p.position
	var ch := Voxel.chunk_of_pos(pos)
	var biome := ""
	var c: Chunk = w.chunks.get(ch)
	if c:
		biome = w.generator.biome_name(c.biome[((floori(pos.z) & 15) << 4) | (floori(pos.x) & 15)])
	var dir: String = ["Norte (-Z)", "Oeste (-X)", "Sul (+Z)", "Leste (+X)"][posmod(roundi(p.yaw / (PI / 2.0)), 4)]
	return Lang.fmt("Voxel World 3D %s\nXYZ: %.1f / %.1f / %.1f\nChunk: %d, %d  Bioma: %s\nDireção: %s\nDimensão: %s  Hora: %s (dia %d)  Clima: %s\nChunks: %d  Malhas: %d  Ger.: %.1f ms  Malha: %.1f ms\nEntidades: %d  Luz: %d / céu %.0f\nAlvo: %s", [
		ProjectSettings.get_setting("application/config/version"), pos.x, pos.y, pos.z, ch.x, ch.y, [biome], [dir],
		UITheme.dimension_name(w.dimension), session.sky.clock_string(), session.sky.day_count + 1, [session.weather.name_of()],
		w.chunks.size(), w.stats.get("meshes", 0), w.stats["gen_ms"], w.stats["mesh_ms"], session.entities.entities.size(),
		w.get_light(floori(pos.x), floori(pos.y + 1), floori(pos.z)), w.get_sky_light(floori(pos.x), floori(pos.y + 1), floori(pos.z)),
		Registry.block_name(int(p.target["block"])) if not p.target.is_empty() else "-"])


func flash_damage() -> void:
	_flash.color.a = 0.35


func set_portal(v: float) -> void:
	_portal.color.a = v * 0.6


func show_boss(name: String, frac: float) -> void:
	_boss_box.visible = name != ""
	_boss_label.text = name
	_boss_bar.value = frac


func toast(text: String) -> void:
	var l := UITheme.label(text, 20, UITheme.C_GOLD, HORIZONTAL_ALIGNMENT_CENTER)
	l.set_meta("t", 3.5)
	var bg := PanelContainer.new()
	bg.add_theme_stylebox_override("panel", UITheme.sb(Color(0, 0, 0, 0.55), Color(0, 0, 0, 0), 0, 6, 10))
	bg.add_child(l)
	bg.set_meta("t", 3.5)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_box.add_child(bg)
	if _toast_box.get_child_count() > 3:
		_toast_box.get_child(0).queue_free()


func notify_pickup(id: String, n: int) -> void:
	var l := UITheme.label("+%d %s" % [n, Registry.item_display(id)], 17, Color(0.85, 1.0, 0.85), HORIZONTAL_ALIGNMENT_RIGHT)
	l.set_meta("t", 2.5)
	_pickup_box.add_child(l)
	if _pickup_box.get_child_count() > 5:
		_pickup_box.get_child(0).queue_free()


func chat_line(text: String) -> void:
	var l := UITheme.label(text, 18)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(560, 0)
	l.set_meta("t", 8.0)
	var bg := PanelContainer.new()
	bg.add_theme_stylebox_override("panel", UITheme.sb(Color(0, 0, 0, 0.4), Color(0, 0, 0, 0), 0, 3, 6))
	bg.add_child(l)
	bg.set_meta("t", 8.0)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chat_box.add_child(bg)
	if _chat_box.get_child_count() > 8:
		_chat_box.get_child(0).queue_free()


func show_saving() -> void:
	_saving_t = 1.5
	_saving.visible = true


func toggle_debug() -> void:
	debug_visible = not debug_visible
