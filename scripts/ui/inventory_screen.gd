class_name InventoryScreen
extends Control
## Inventory window with a context area on the left:
##   inventory / crafting -> recipe book (station-aware)
##   creative             -> item palette with search
##   chest / furnace      -> container slots
##   trade                -> villager offers
## and the player's armour, storage and hotbar on the right.
## Tap = pick up / drop the whole stack, long press or right click = split /
## place one, double tap or shift-click = quick move. Dragging a stack onto
## another slot moves it there (swapping with a different item); released
## anywhere else it goes back, and on "Descartar" it is thrown away. In the
## creative palette, dragging up/down scrolls and sideways takes the item.

var session: Node
var mode := "inventory"
var container_pos := Vector3i.ZERO
var container: Dictionary = {}
var trade_info: Dictionary = {}
var cursor = null

var _panel: PanelContainer
var _left: VBoxContainer
var _right: VBoxContainer
var _title: Label
var _inv_slots: Array[ItemSlot] = []
var _armor_slots: Array[ItemSlot] = []
var _ctx_slots: Array[ItemSlot] = []
var _cursor_icon: ItemSlot
var _cursor_pos := Vector2.ZERO
var _recipe_grid: GridContainer
var _recipe_detail: VBoxContainer
var _selected_recipe: Dictionary = {}
var _category := "Todos"
var _only_available := false
var _search := ""
var _furnace_bars: Array = []
var _status: Label
var _discard_btn: Button
var _trash: ItemSlot
var _drag_active := false
var _cursor_from: Array = []   # where the carried item came from: [container id, index] or ["palette", 0]
var _hover_slot: ItemSlot

const CATEGORIES := ["Todos", "Blocos", "Ferramentas", "Combate", "Comida", "Diversos"]


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(UITheme.dim_background())
	_panel = UITheme.center_panel(self, Vector2(1180, 660))
	var root := VBoxContainer.new()
	_panel.add_child(root)
	var top := HBoxContainer.new()
	root.add_child(top)
	_title = UITheme.label("Inventário", 26, UITheme.C_GOLD)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_title)
	_status = UITheme.label("", 16, UITheme.C_TEXT_DIM)
	top.add_child(_status)
	top.add_child(UITheme.button("Organizar", _sort_inventory, 120, 44))
	top.add_child(UITheme.button("Fechar ✕", close, 120, 44))
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 18)
	root.add_child(body)
	_left = VBoxContainer.new()
	_left.custom_minimum_size = Vector2(600, 560)
	_left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(_left)
	_right = VBoxContainer.new()
	body.add_child(_right)
	_build_player_area()
	_cursor_icon = ItemSlot.new(54)
	_cursor_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cursor_icon.visible = false
	_cursor_icon.z_index = 10
	add_child(_cursor_icon)
	visible = false


func _build_player_area() -> void:
	var row := HBoxContainer.new()
	_right.add_child(row)
	var armor_col := VBoxContainer.new()
	armor_col.add_theme_constant_override("separation", 4)
	row.add_child(armor_col)
	var ph := ["iron_helmet", "iron_chestplate", "iron_leggings", "iron_boots"]
	for i in 4:
		var s := _make_slot("armor", i, 52)
		s.placeholder = ph[i]
		armor_col.add_child(s)
		_armor_slots.append(s)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	info.add_child(UITheme.label("Armadura", 18, UITheme.C_TEXT_DIM))
	var drop := UITheme.button("Descartar item do cursor", _drop_cursor, 0, 44)
	info.add_child(drop)
	_discard_btn = drop
	var hint := UITheme.label("Arrastar: mover/trocar • Toque: pegar/colocar\nSegurar: dividir/um • Toque duplo: mover rápido", 14, UITheme.C_TEXT_DIM)
	info.add_child(hint)
	_right.add_child(UITheme.label("Mochila", 18, UITheme.C_TEXT_DIM))
	var grid := GridContainer.new()
	grid.columns = 9
	grid.add_theme_constant_override("h_separation", 3)
	grid.add_theme_constant_override("v_separation", 3)
	_right.add_child(grid)
	_inv_slots.resize(36)
	for i in range(9, 36):
		var s := _make_slot("inv", i, 52)
		grid.add_child(s)
		_inv_slots[i] = s
	_right.add_child(UITheme.label("Barra rápida", 18, UITheme.C_TEXT_DIM))
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 3)
	_right.add_child(hb)
	for i in 9:
		var s := _make_slot("inv", i, 52)
		hb.add_child(s)
		_inv_slots[i] = s


func _make_slot(cid: String, idx: int, sz: float) -> ItemSlot:
	var s := ItemSlot.new(sz)
	s.container_id = cid
	s.index = idx
	s.activated.connect(_on_slot)
	s.quick.connect(_on_quick)
	s.drag_started.connect(_on_drag_start)
	s.drag_ended.connect(_on_drag_end)
	return s


# ------------------------------------------------------------------ open / close
func open(m: String, data: Dictionary = {}) -> void:
	mode = m
	container = data.get("data", {})
	container_pos = data.get("pos", Vector3i.ZERO)
	trade_info = data.get("trade", {})
	cursor = null
	_cursor_from = []
	_drag_active = false
	_selected_recipe = {}
	visible = true
	_build_left()
	refresh()


func close() -> void:
	if cursor != null:
		var inv: Inventory = session.player.inventory
		var left := inv.add_stack(cursor)
		if left > 0:
			var d: Dictionary = cursor.duplicate()
			d["n"] = left
			session.player_drop_stack(d)
		cursor = null
	_drag_active = false
	_set_hover(null)
	if mode == "chest":
		Audio.play("chest_close", Vector3(container_pos) + Vector3(0.5, 0.5, 0.5))
	visible = false
	session.ui.on_screen_closed(self)


func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseMotion or event is InputEventScreenDrag:
		_cursor_pos = event.position
		_cursor_icon.position = _cursor_pos - Vector2(27, 27)
		if _drag_active:
			_set_hover(_slot_at(_cursor_pos))
	elif event is InputEventScreenTouch and event.pressed:
		_cursor_pos = event.position
		_cursor_icon.position = _cursor_pos - Vector2(27, 27)


func on_container_tick(p: Vector3i, be: Dictionary) -> void:
	if not visible or p != container_pos or (mode != "furnace" and mode != "chest"):
		return
	container = be.duplicate(true)
	_refresh_ctx()


# ------------------------------------------------------------------ left area
func _clear_left() -> void:
	for c in _left.get_children():
		c.queue_free()
	_ctx_slots.clear()
	_furnace_bars.clear()


func _build_left() -> void:
	_clear_left()
	var creative: bool = session.player.mode == "creative"
	match mode:
		"inventory":
			_title.text = "Inventário"
			if creative:
				_build_creative()
			else:
				_build_recipes("none")
		"crafting":
			_title.text = "Bancada de Trabalho"
			_build_recipes("crafting_table")
		"chest":
			_title.text = "Baú"
			_build_chest()
		"furnace":
			_title.text = "Fornalha"
			_build_furnace()
		"trade":
			_title.text = "Comércio"
			_build_trade()


func _build_recipes(station: String) -> void:
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 4)
	_left.add_child(tabs)
	for c in CATEGORIES:
		var b := UITheme.button(c, func():
			_category = c
			_build_left(), 0, 40)
		b.add_theme_font_size_override("font_size", 16)
		if c == _category:
			b.add_theme_stylebox_override("normal", UITheme.sb(UITheme.C_ACCENT_DARK, UITheme.C_ACCENT, 2, 8, 10))
		tabs.add_child(b)
	var opts := HBoxContainer.new()
	_left.add_child(opts)
	var chk := CheckBox.new()
	chk.text = "Só disponíveis"
	chk.button_pressed = _only_available
	chk.focus_mode = Control.FOCUS_NONE
	chk.toggled.connect(func(v):
		_only_available = v
		_build_left())
	opts.add_child(chk)
	if station == "none":
		opts.add_child(UITheme.label("  Use uma bancada para ver todas as receitas.", 14, UITheme.C_TEXT_DIM))
	var split := HBoxContainer.new()
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left.add_child(split)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(350, 470)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	split.add_child(scroll)
	_recipe_grid = GridContainer.new()
	_recipe_grid.columns = 6
	_recipe_grid.add_theme_constant_override("h_separation", 3)
	_recipe_grid.add_theme_constant_override("v_separation", 3)
	scroll.add_child(_recipe_grid)
	_recipe_detail = VBoxContainer.new()
	_recipe_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(_recipe_detail)
	var inv: Inventory = session.player.inventory
	var list: Array = Crafting.recipes_for(station)
	var avail: Array = []
	var other: Array = []
	for r in list:
		if _category != "Todos" and _recipe_category(r["result"]) != _category:
			continue
		if Crafting.can_craft(r, inv):
			avail.append(r)
		elif not _only_available:
			other.append(r)
	for r in avail + other:
		var s := ItemSlot.new(54)
		s.set_stack({"id": r["result"], "n": int(r["count"])})
		s.drag_kind = "scroll"
		s.highlight = Crafting.can_craft(r, inv)
		s.modulate = Color(1, 1, 1, 1) if s.highlight else Color(0.55, 0.55, 0.6, 1)
		s.activated.connect(func(_sl, _alt): _select_recipe(r))
		s.quick.connect(func(_sl): _craft(r, 1))
		_recipe_grid.add_child(s)
	if _selected_recipe.is_empty() and (avail + other).size() > 0:
		_selected_recipe = (avail + other)[0]
	_show_recipe_detail()


func _recipe_category(item_id: String) -> String:
	var it := Registry.item(item_id)
	if it.has("food"):
		return "Comida"
	if it.has("armor") or it.get("tool", "") == "sword" or item_id == "bow" or item_id == "arrow":
		return "Combate"
	if it.has("tool") or it.has("use"):
		return "Ferramentas"
	if Registry.item_block(item_id) > 0 or it.has("places"):
		return "Blocos"
	return "Diversos"


func _select_recipe(r: Dictionary) -> void:
	_selected_recipe = r
	Audio.play_ui("click")
	_show_recipe_detail()


func _show_recipe_detail() -> void:
	if _recipe_detail == null:
		return
	for c in _recipe_detail.get_children():
		c.queue_free()
	var r := _selected_recipe
	if r.is_empty():
		_recipe_detail.add_child(UITheme.label("Nenhuma receita.", 18, UITheme.C_TEXT_DIM))
		return
	var inv: Inventory = session.player.inventory
	var head := HBoxContainer.new()
	_recipe_detail.add_child(head)
	var big := ItemSlot.new(76)
	big.set_stack({"id": r["result"], "n": int(r["count"])})
	head.add_child(big)
	var nm := UITheme.label(Registry.item_display(r["result"]), 22, UITheme.C_GOLD)
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nm.custom_minimum_size = Vector2(160, 0)
	head.add_child(nm)
	_recipe_detail.add_child(UITheme.label("Ingredientes:", 17, UITheme.C_TEXT_DIM))
	for ing in r["ingredients"]:
		var row := HBoxContainer.new()
		var s := ItemSlot.new(40)
		s.set_stack({"id": Crafting.ingredient_icon_id(ing), "n": 1})
		s.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(s)
		var need := int(r["ingredients"][ing])
		var have := inv.count(ing)
		var name: String = Registry.item_display(ing) if not ing.begins_with("#") else Lang.t({"#planks": "Tábuas (qualquer)", "#logs": "Troncos (qualquer)", "#coal": "Carvão", "#wool": "Lã (qualquer)"}.get(ing, ing))
		row.add_child(UITheme.label("%s  %d/%d" % [name, mini(have, need), need], 17, UITheme.C_ACCENT if have >= need else UITheme.C_DANGER))
		_recipe_detail.add_child(row)
	var it := Registry.item(r["result"])
	var desc := ""
	if it.has("damage") and float(it["damage"]) > 0:
		desc += Lang.fmt("Dano: %.0f  ", [1.0 + float(it["damage"])])
	if it.has("durability"):
		desc += Lang.fmt("Durabilidade: %d  ", [int(it["durability"])])
	if it.has("armor"):
		desc += Lang.fmt("Armadura: +%d  ", [int(it["armor"])])
	if it.has("food"):
		desc += Lang.fmt("Alimento: +%d", [int(it["food"])])
	if desc != "":
		_recipe_detail.add_child(UITheme.label(desc, 15, UITheme.C_TEXT_DIM))
	var can := Crafting.can_craft(r, inv)
	var b1 := UITheme.button("Fabricar", func(): _craft(r, 1), 0, 50)
	b1.disabled = not can
	_recipe_detail.add_child(b1)
	var mx := Crafting.max_crafts(r, inv)
	var b2 := UITheme.button(Lang.fmt("Fabricar tudo (%d)", [mx]), func(): _craft(r, mx), 0, 50)
	b2.disabled = mx <= 1
	_recipe_detail.add_child(b2)


func _craft(r: Dictionary, times: int) -> void:
	var inv: Inventory = session.player.inventory
	times = mini(times, Crafting.max_crafts(r, inv))
	if times <= 0:
		Audio.play_ui("error")
		return
	var left := Crafting.craft(r, inv, times)
	if left < 0:
		Audio.play_ui("error")
		return
	if left > 0:
		session.player_drop_stack({"id": r["result"], "n": left})
	Audio.play_ui("craft")
	session.progress.on_event("craft", r["result"])
	_build_left()
	refresh()


func _build_creative() -> void:
	var top := HBoxContainer.new()
	_left.add_child(top)
	var le := LineEdit.new()
	le.placeholder_text = "Buscar item..."
	le.text = _search
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.text_changed.connect(func(t):
		_search = t
		_fill_creative())
	top.add_child(le)
	var trash := _make_slot("trash", 0, 52)
	trash.placeholder = "lava_bucket"
	trash.drag_kind = ""
	_trash = trash
	top.add_child(trash)
	top.add_child(UITheme.label("Lixeira", 16, UITheme.C_TEXT_DIM))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(600, 500)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_left.add_child(scroll)
	_recipe_grid = GridContainer.new()
	_recipe_grid.columns = 10
	_recipe_grid.add_theme_constant_override("h_separation", 3)
	_recipe_grid.add_theme_constant_override("v_separation", 3)
	scroll.add_child(_recipe_grid)
	_fill_creative()


func _fill_creative() -> void:
	for c in _recipe_grid.get_children():
		c.queue_free()
	var q := _search.to_lower()
	for id in Registry.item_order:
		if q != "" and not Registry.item_display(id).to_lower().contains(q) and not str(id).contains(q):
			continue
		var s := ItemSlot.new(54)
		s.set_stack({"id": id, "n": 1})
		s.drag_kind = "both"
		s.activated.connect(func(_sl, alt):
			cursor = {"id": id, "n": 1 if alt else Registry.max_stack(id)}
			_cursor_from = ["palette", 0]
			Audio.play_ui("click")
			refresh())
		s.drag_started.connect(func(_sl):
			if cursor == null:
				cursor = {"id": id, "n": Registry.max_stack(id)}
				_cursor_from = ["palette", 0]
				Audio.play_ui("click")
			_begin_drag())
		s.drag_ended.connect(_on_drag_end)
		s.quick.connect(func(_sl):
			session.player.inventory.add_item(id, Registry.max_stack(id))
			refresh())
		_recipe_grid.add_child(s)


func _build_chest() -> void:
	_left.add_child(UITheme.label("Conteúdo do baú", 18, UITheme.C_TEXT_DIM))
	var grid := GridContainer.new()
	grid.columns = 9
	grid.add_theme_constant_override("h_separation", 3)
	grid.add_theme_constant_override("v_separation", 3)
	_left.add_child(grid)
	var items: Array = container.get("items", [])
	for i in 27:
		var s := _make_slot("chest", i, 60)
		grid.add_child(s)
		_ctx_slots.append(s)


func _build_furnace() -> void:
	_left.add_child(UITheme.label("Coloque o item a cozinhar/fundir em cima e o combustível embaixo.", 16, UITheme.C_TEXT_DIM))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 30)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	_left.add_child(row)
	var col := VBoxContainer.new()
	row.add_child(col)
	col.add_child(UITheme.label("Entrada", 16, UITheme.C_TEXT_DIM))
	var s_in := _make_slot("fin", 0, 72)
	col.add_child(s_in)
	var flame := ProgressBar.new()
	flame.custom_minimum_size = Vector2(72, 12)
	flame.max_value = 1.0
	flame.show_percentage = false
	flame.add_theme_stylebox_override("fill", UITheme.sb(Color(1.0, 0.55, 0.1), Color(0, 0, 0, 0), 0, 3, 0))
	col.add_child(flame)
	var s_fuel := _make_slot("ffuel", 0, 72)
	col.add_child(UITheme.label("Combustível", 16, UITheme.C_TEXT_DIM))
	col.add_child(s_fuel)
	var mid := VBoxContainer.new()
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(mid)
	var arrow := ProgressBar.new()
	arrow.custom_minimum_size = Vector2(140, 22)
	arrow.max_value = 1.0
	arrow.show_percentage = false
	arrow.add_theme_stylebox_override("fill", UITheme.sb(UITheme.C_ACCENT, Color(0, 0, 0, 0), 0, 3, 0))
	mid.add_child(UITheme.label("→ Progresso", 16, UITheme.C_TEXT_DIM))
	mid.add_child(arrow)
	var col2 := VBoxContainer.new()
	col2.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_child(col2)
	col2.add_child(UITheme.label("Resultado", 16, UITheme.C_TEXT_DIM))
	var s_out := _make_slot("fout", 0, 84)
	col2.add_child(s_out)
	_ctx_slots = [s_in, s_fuel, s_out]
	_furnace_bars = [flame, arrow]


func _build_trade() -> void:
	var t := trade_info
	_title.text = Lang.fmt("Comércio — %s", [[t.get("profession", "Aldeão")]])
	var line := UITheme.label("“%s”" % Lang.t(t.get("line", "")), 19, UITheme.C_TEXT)
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_left.add_child(line)
	_left.add_child(UITheme.label(Lang.fmt("Nível do aldeão: %d", [int(t.get("level", 0)) + 1]), 16, UITheme.C_TEXT_DIM))
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(600, 440)
	_left.add_child(scroll)
	var list := VBoxContainer.new()
	scroll.add_child(list)
	var inv: Inventory = session.player.inventory
	for off in t.get("trades", []):
		var tr: Dictionary = off["trade"]
		var row := HBoxContainer.new()
		var a := ItemSlot.new(50)
		a.set_stack({"id": tr["give"], "n": int(tr["give_count"])})
		a.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(a)
		row.add_child(UITheme.label("→", 26))
		var b := ItemSlot.new(50)
		b.set_stack({"id": tr["get"], "n": int(tr["get_count"])})
		b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(b)
		var nm := UITheme.label("%s ×%d" % [Registry.item_display(tr["get"]), int(tr["get_count"])], 17)
		nm.custom_minimum_size = Vector2(210, 0)
		row.add_child(nm)
		var uses := int(off["uses"])
		var mx := int(off["max"])
		var ok := inv.count(tr["give"]) >= int(tr["give_count"]) and uses < mx
		var btn := UITheme.button("Trocar" if uses < mx else "Esgotado", func(): _do_trade(int(off["index"])), 130, 48)
		btn.disabled = not ok
		row.add_child(btn)
		row.add_child(UITheme.label("%d/%d" % [uses, mx], 14, UITheme.C_TEXT_DIM))
		list.add_child(row)


func _do_trade(index: int) -> void:
	var uid := int(trade_info.get("uid", -1))
	if session.is_server():
		if not session.trade(session.player, uid, index):
			Audio.play_ui("error")
			return
		var v = session.entities.by_uid.get(uid)
		if v:
			trade_info["trades"] = v.available_trades()
			trade_info["level"] = v.level
	else:
		# client: validate and apply locally, then inform the server
		var off: Dictionary = {}
		for o in trade_info.get("trades", []):
			if int(o["index"]) == index:
				off = o
		if off.is_empty():
			return
		var tr: Dictionary = off["trade"]
		var inv: Inventory = session.player.inventory
		if inv.count(tr["give"]) < int(tr["give_count"]) or int(off["uses"]) >= int(off["max"]):
			Audio.play_ui("error")
			return
		inv.remove(tr["give"], int(tr["give_count"]))
		var left := inv.add_item(tr["get"], int(tr["get_count"]))
		if left > 0:
			session.player_drop_stack({"id": tr["get"], "n": left})
		off["uses"] = int(off["uses"]) + 1
		Net.send_trade(uid, index)
		session.progress.on_event("trade", "")
	Audio.play_ui("craft")
	_build_left()
	refresh()


# ------------------------------------------------------------------ slot logic
func _get_slot(cid: String, i: int):
	var inv: Inventory = session.player.inventory
	match cid:
		"inv":
			return inv.slots[i]
		"armor":
			return inv.armor[i]
		"chest":
			var items: Array = container.get("items", [])
			return items[i] if i < items.size() else null
		"fin":
			return container.get("input")
		"ffuel":
			return container.get("fuel")
		"fout":
			return container.get("output")
	return null


func _set_slot(cid: String, i: int, s) -> void:
	if s != null and int(s["n"]) <= 0:
		s = null
	var inv: Inventory = session.player.inventory
	match cid:
		"inv":
			inv.slots[i] = s
		"armor":
			inv.armor[i] = s
		"chest":
			var items: Array = container.get("items", [])
			if items.size() < 27:
				items.resize(27)
			items[i] = s
			container["items"] = items
		"fin":
			container["input"] = s
		"ffuel":
			container["fuel"] = s
		"fout":
			container["output"] = s


func _accepts(cid: String, i: int, s: Dictionary) -> bool:
	match cid:
		"armor":
			return int(Registry.item(s["id"]).get("armor_slot", -1)) == i
		"fout":
			return false
		"ffuel":
			return Registry.fuel_value(s["id"]) > 0.0
		"fin":
			return not Registry.smelt_result(s["id"]).is_empty()
	return true


func _on_slot(slot: ItemSlot, alt: bool) -> void:
	var cid := slot.container_id
	var i := slot.index
	if cid == "trash":
		cursor = null
		refresh()
		return
	var s = _get_slot(cid, i)
	if s != null:
		s = s.duplicate()
	if cid == "fout":
		if s == null:
			return
		if cursor == null:
			cursor = s
			_cursor_from = [cid, i]
			_set_slot(cid, i, null)
		elif Inventory.can_stack(cursor, s) and int(cursor["n"]) + int(s["n"]) <= Registry.max_stack(s["id"]):
			cursor["n"] = int(cursor["n"]) + int(s["n"])
			_set_slot(cid, i, null)
		else:
			return
		_take_furnace_xp()
		_commit(cid)
		return
	if cursor == null:
		if s == null:
			return
		_cursor_from = [cid, i]
		if alt:
			var n := ceili(int(s["n"]) / 2.0)
			cursor = s.duplicate()
			cursor["n"] = n
			s["n"] = int(s["n"]) - n
			_set_slot(cid, i, s)
		else:
			cursor = s
			_set_slot(cid, i, null)
	else:
		if not _accepts(cid, i, cursor):
			Audio.play_ui("error")
			return
		var maxs := Registry.max_stack(cursor["id"])
		if s == null:
			if alt:
				var one: Dictionary = cursor.duplicate()
				one["n"] = 1
				_set_slot(cid, i, one)
				cursor["n"] = int(cursor["n"]) - 1
			else:
				_set_slot(cid, i, cursor)
				cursor = null
		elif Inventory.can_stack(s, cursor):
			var room := maxs - int(s["n"])
			var mv := mini(room, 1 if alt else int(cursor["n"]))
			s["n"] = int(s["n"]) + mv
			cursor["n"] = int(cursor["n"]) - mv
			_set_slot(cid, i, s)
		elif not alt:
			_set_slot(cid, i, cursor)
			cursor = s
		if cursor != null and int(cursor["n"]) <= 0:
			cursor = null
	Audio.play_ui("click")
	_commit(cid)


func _on_quick(slot: ItemSlot) -> void:
	var cid := slot.container_id
	var i := slot.index
	var s = _get_slot(cid, i)
	if s == null:
		return
	s = s.duplicate()
	var inv: Inventory = session.player.inventory
	if cid == "inv" or cid == "armor":
		# move into the open container, or between hotbar and storage
		if mode == "chest":
			var left := _insert_into_chest(s)
			if cid == "armor":
				inv.armor[i] = null if left <= 0 else _with_n(s, left)
			else:
				inv.slots[i] = null if left <= 0 else _with_n(s, left)
			_commit("chest")
		elif mode == "furnace":
			var key := "input" if not Registry.smelt_result(s["id"]).is_empty() else ("fuel" if Registry.fuel_value(s["id"]) > 0.0 else "")
			if key == "":
				return
			var cur = container.get(key)
			if cur == null:
				container[key] = s
				inv.slots[i] = null
			elif Inventory.can_stack(cur, s):
				var room := Registry.max_stack(s["id"]) - int(cur["n"])
				var mv := mini(room, int(s["n"]))
				cur["n"] = int(cur["n"]) + mv
				inv.slots[i] = null if int(s["n"]) - mv <= 0 else _with_n(s, int(s["n"]) - mv)
			_commit("fin")
		elif cid == "inv" and int(Registry.item(s["id"]).get("armor_slot", -1)) >= 0 and inv.armor[int(Registry.item(s["id"])["armor_slot"])] == null:
			inv.armor[int(Registry.item(s["id"])["armor_slot"])] = s
			inv.slots[i] = null
		elif cid == "armor":
			var left := inv.add_stack(s)
			inv.armor[i] = null if left <= 0 else _with_n(s, left)
		else:
			var rng: Array = range(9, 36) if i < 9 else range(0, 9)
			inv.slots[i] = null
			var left := _insert_range(inv, s, rng)
			if left > 0:
				inv.slots[i] = _with_n(s, left)
		inv.changed.emit()
	else:
		var left := inv.add_stack(s)
		_set_slot(cid, i, null if left <= 0 else _with_n(s, left))
		if cid == "fout":
			_take_furnace_xp()
		_commit(cid)
	Audio.play_ui("click")
	refresh()


# ------------------------------------------------------------------ drag and drop
func _on_drag_start(slot: ItemSlot) -> void:
	if cursor == null:
		_on_slot(slot, false)   # take the whole stack, as a tap would
	if cursor != null:
		_begin_drag()


func _begin_drag() -> void:
	_drag_active = true
	refresh()


func _on_drag_end(_from: ItemSlot, at: Vector2) -> void:
	if not _drag_active:
		return
	_drag_active = false
	_set_hover(null)
	_cursor_pos = at
	if cursor != null:
		var target := _slot_at(at)
		if target != null and not _is_origin(target):
			_on_slot(target, false)
			_return_cursor()   # what was in the target (a swap) or did not fit
		elif target == null and _discard_btn.is_visible_in_tree() and _hit(_discard_btn, at):
			_drop_cursor()
		else:
			_return_cursor()
	refresh()


func _is_origin(slot: ItemSlot) -> bool:
	return _cursor_from.size() == 2 and _cursor_from[0] == slot.container_id and int(_cursor_from[1]) == slot.index


## Puts the carried item back where it came from, or anywhere in the
## inventory; whatever does not fit stays on the cursor.
func _return_cursor() -> void:
	if cursor == null:
		_cursor_from = []
		return
	if _cursor_from.size() == 2:
		var cid: String = _cursor_from[0]
		var i: int = _cursor_from[1]
		if cid == "palette":
			cursor = null
		elif _accepts(cid, i, cursor):
			var s = _get_slot(cid, i)
			if s == null:
				_set_slot(cid, i, cursor)
				cursor = null
			elif Inventory.can_stack(s, cursor):
				s = s.duplicate()
				var mv := mini(Registry.max_stack(s["id"]) - int(s["n"]), int(cursor["n"]))
				s["n"] = int(s["n"]) + mv
				cursor["n"] = int(cursor["n"]) - mv
				_set_slot(cid, i, s)
				if int(cursor["n"]) <= 0:
					cursor = null
			_commit(cid)
	if cursor != null:
		var inv: Inventory = session.player.inventory
		var left := inv.add_stack(cursor)
		cursor = null if left <= 0 else _with_n(cursor, left)
		inv.changed.emit()
	if cursor == null:
		_cursor_from = []


## The container slot under a point of the screen, if any.
func _slot_at(at: Vector2) -> ItemSlot:
	var all: Array = []
	all.append_array(_inv_slots)
	all.append_array(_armor_slots)
	all.append_array(_ctx_slots)
	if is_instance_valid(_trash):
		all.append(_trash)
	for s in all:
		if s != null and is_instance_valid(s) and s.is_visible_in_tree() and _hit(s, at):
			return s
	return null


func _hit(c: Control, at: Vector2) -> bool:
	var local := c.get_global_transform_with_canvas().affine_inverse() * at
	return Rect2(Vector2.ZERO, c.size).has_point(local)


func _set_hover(s: ItemSlot) -> void:
	if s == _hover_slot:
		return
	if is_instance_valid(_hover_slot):
		_hover_slot.hover = false
		_hover_slot.queue_redraw()
	_hover_slot = s
	if s != null:
		s.hover = true
		s.queue_redraw()


func _with_n(s: Dictionary, n: int) -> Dictionary:
	var d := s.duplicate()
	d["n"] = n
	return d


func _insert_range(inv: Inventory, s: Dictionary, rng: Array) -> int:
	var n := int(s["n"])
	var maxs := Registry.max_stack(s["id"])
	for j in rng:
		var t = inv.slots[j]
		if t != null and Inventory.can_stack(t, s) and int(t["n"]) < maxs:
			var mv := mini(n, maxs - int(t["n"]))
			t["n"] = int(t["n"]) + mv
			n -= mv
			if n <= 0:
				return 0
	for j in rng:
		if inv.slots[j] == null:
			inv.slots[j] = _with_n(s, n)
			return 0
	return n


func _insert_into_chest(s: Dictionary) -> int:
	var items: Array = container.get("items", [])
	if items.size() < 27:
		items.resize(27)
	var n := int(s["n"])
	var maxs := Registry.max_stack(s["id"])
	for j in 27:
		var t = items[j]
		if t != null and Inventory.can_stack(t, s) and int(t["n"]) < maxs:
			var mv := mini(n, maxs - int(t["n"]))
			t["n"] = int(t["n"]) + mv
			n -= mv
			if n <= 0:
				break
	if n > 0:
		for j in 27:
			if items[j] == null:
				items[j] = _with_n(s, n)
				n = 0
				break
	container["items"] = items
	return n


func _take_furnace_xp() -> void:
	if session.is_server():
		session.take_furnace_xp(container_pos, session.player)
	else:
		Net.send_take_xp(container_pos)
		session.progress.on_event("smelt", "iron_ingot")


func _commit(cid: String) -> void:
	var inv: Inventory = session.player.inventory
	if cid in ["chest", "fin", "ffuel", "fout"]:
		if session.is_server():
			session.set_container(container_pos, container)
		else:
			Net.send_container(container_pos, container)
	inv.changed.emit()
	refresh()


func _drop_cursor() -> void:
	if cursor == null:
		return
	session.player_drop_stack(cursor)
	cursor = null
	_cursor_from = []
	refresh()


func _sort_inventory() -> void:
	var inv: Inventory = session.player.inventory
	var stacks: Array = []
	for i in range(9, 36):
		if inv.slots[i] != null:
			stacks.append(inv.slots[i])
		inv.slots[i] = null
	stacks.sort_custom(func(a, b): return str(a["id"]) < str(b["id"]))
	for s in stacks:
		_insert_range(inv, s, range(9, 36))
	inv.changed.emit()
	Audio.play_ui("click")
	refresh()


# ------------------------------------------------------------------ refresh
func refresh() -> void:
	if not visible:
		return
	var inv: Inventory = session.player.inventory
	for i in 36:
		_inv_slots[i].set_stack(inv.slots[i])
		_inv_slots[i].selected = i == inv.selected
	for i in 4:
		_armor_slots[i].set_stack(inv.armor[i])
	_refresh_ctx()
	_cursor_icon.visible = cursor != null
	_cursor_icon.set_stack(cursor)
	if cursor != null and _cursor_pos == Vector2.ZERO:
		_cursor_pos = get_viewport_rect().size / 2.0
	_cursor_icon.position = _cursor_pos - Vector2(27, 27)
	_status.text = Lang.fmt("Armadura: %d  ", [inv.armor_points()])


func _refresh_ctx() -> void:
	match mode:
		"chest":
			var items: Array = container.get("items", [])
			for i in _ctx_slots.size():
				_ctx_slots[i].set_stack(items[i] if i < items.size() else null)
		"furnace":
			if _ctx_slots.size() == 3:
				_ctx_slots[0].set_stack(container.get("input"))
				_ctx_slots[1].set_stack(container.get("fuel"))
				_ctx_slots[2].set_stack(container.get("output"))
				var bm := float(container.get("burn_max", 0.0))
				_furnace_bars[0].value = float(container.get("burn", 0.0)) / bm if bm > 0.0 else 0.0
				var inp = container.get("input")
				var t := 10.0
				if inp != null:
					t = float(Registry.smelt_result(inp["id"]).get("time", 10.0))
				_furnace_bars[1].value = float(container.get("cook", 0.0)) / t
