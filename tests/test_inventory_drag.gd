extends Node
## Inventory drag and drop, driven by real input events pushed into the root
## viewport: a finger (the touch events plus the left mouse button a phone
## emulates for the first finger) and a plain mouse. Covers moving, merging,
## swapping, putting back, discarding, armour, chests, the furnace, long
## press + drag, the creative palette and recipe list (drag to scroll, drag
## sideways to take), and taps that wobble a little still being taps.
##   godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_inventory_drag.gd

var tree: SceneTree
var fails := 0
var finished := false
var s   # GameSession
var p: Player
var inv: Inventory
var scr: InventoryScreen
var world_id := ""


func check(cond: bool, what: String) -> void:
	print(("  PASS " if cond else "  FAIL ") + what)
	if not cond:
		fails += 1


func wait(sec: float) -> void:
	await tree.create_timer(sec).timeout


func frames(n := 2) -> void:
	for i in n:
		await tree.process_frame


func center(c: Control) -> Vector2:
	return c.get_global_transform_with_canvas() * (c.size / 2.0)


func _mouse_button(at: Vector2, pressed: bool) -> void:
	var m := InputEventMouseButton.new()
	m.button_index = MOUSE_BUTTON_LEFT
	m.pressed = pressed
	m.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	m.position = at
	m.global_position = at
	tree.root.push_input(m, true)


## finger = true: what a phone sends (emulated mouse first, then the touch);
## false: a mouse alone.
func press(at: Vector2, finger := true) -> void:
	_mouse_button(at, true)
	if finger:
		var t := InputEventScreenTouch.new()
		t.index = 0
		t.position = at
		t.pressed = true
		tree.root.push_input(t, true)
	await frames()


func move(from: Vector2, to: Vector2, finger := true, steps := 8) -> void:
	var last := from
	for k in range(1, steps + 1):
		var q := from.lerp(to, float(k) / steps)
		var m := InputEventMouseMotion.new()
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		m.position = q
		m.global_position = q
		m.relative = q - last
		tree.root.push_input(m, true)
		if finger:
			var d := InputEventScreenDrag.new()
			d.index = 0
			d.position = q
			d.relative = q - last
			tree.root.push_input(d, true)
		last = q
		await frames(1)
	await frames()


func release(at: Vector2, finger := true) -> void:
	_mouse_button(at, false)
	if finger:
		var t := InputEventScreenTouch.new()
		t.index = 0
		t.position = at
		t.pressed = false
		tree.root.push_input(t, true)
	await frames()


func drag(a: Control, b, finger := true, hold := 0.0) -> void:
	var from := center(a)
	var to: Vector2 = center(b) if b is Control else b
	await press(from, finger)
	if hold > 0.0:
		await wait(hold)
	await move(from, to, finger)
	await release(to, finger)


func tap(c: Control, wobble := Vector2.ZERO) -> void:
	var at := center(c)
	await press(at)
	if wobble != Vector2.ZERO:
		await move(at, at + wobble, true, 2)
	await release(at + wobble)


func slot_n(i: int) -> int:
	return int(inv.slots[i]["n"]) if inv.slots[i] != null else 0


func slot_id(i: int) -> String:
	return str(inv.slots[i]["id"]) if inv.slots[i] != null else ""


func put(i: int, id: String, n: int) -> void:
	inv.slots[i] = Inventory.make(id, n) if id != "" else null
	inv.changed.emit()
	scr.refresh()


func open(mode: String, data := {}) -> void:
	s.ui.close_all()
	await frames()
	if mode == "inventory":
		s.ui.open_inventory()
	else:
		s.ui.open_block_ui(data.merged({"ui": mode}))
	await frames(4)


func run(t: SceneTree) -> int:
	tree = t
	RenderingServer.render_loop_enabled = false  # no GPU here; logic still runs
	Settings.data["render_distance"] = 3
	Settings.data["touch_controls"] = "on"
	world_id = Game.create_world({"name": "Teste Arrastar", "seed": "777", "mode": "survival", "difficulty": "peaceful"})
	Game.world_meta = SaveManager.load_world_meta(world_id)
	SaveManager.set_current(world_id)
	Game.session_kind = "single"
	s = load("res://scenes/world/game.tscn").instantiate()
	tree.root.add_child(s)
	var t0 := 0.0
	while s.loading and t0 < 60.0:
		await wait(0.1)
		t0 += 0.1
	check(not s.loading, "world loaded")
	p = s.player
	inv = p.inventory
	scr = s.ui.inventory
	s.rules["mob_spawning"] = false
	inv.clear()
	await open("inventory")
	check(scr.visible and scr.mode == "inventory", "inventory open")
	var S: Array = scr._inv_slots

	print("-- moving with a finger")
	put(9, "cobblestone", 20)
	await drag(S[9], S[0])
	check(slot_id(0) == "cobblestone" and slot_n(0) == 20 and inv.slots[9] == null, "a stack dragged onto an empty slot moves there")
	check(scr.cursor == null, "nothing left on the finger")
	put(10, "cobblestone", 50)
	await drag(S[10], S[0])
	check(slot_n(0) == 64 and slot_n(10) == 6 and scr.cursor == null, "onto the same item: they join, what does not fit goes back (64 + 6)")
	put(11, "oak_log", 5)
	await drag(S[11], S[0])
	check(slot_id(0) == "oak_log" and slot_n(0) == 5 and slot_id(11) == "cobblestone" and slot_n(11) == 64, "onto a different item: the two swap places")
	put(12, "diamond", 3)
	await drag(S[12], scr.get_viewport_rect().size * Vector2(0.03, 0.5))
	check(slot_id(12) == "diamond" and slot_n(12) == 3 and scr.cursor == null, "released outside the slots: it goes back")
	var c12 := center(S[12])
	await press(c12)
	await move(c12, c12 + Vector2(0, 90))
	await move(c12 + Vector2(0, 90), c12 + Vector2(4, 4))
	await release(c12 + Vector2(4, 4))
	check(slot_id(12) == "diamond" and slot_n(12) == 3 and scr.cursor == null, "dragged away and back to its own slot: it stays")

	print("-- highlight while dragging")
	var from := center(S[11])
	await press(from)
	await move(from, center(S[20]))
	check(S[20].hover and scr._drag_active, "the slot under the finger lights up")
	check(scr._cursor_icon.visible and scr._cursor_icon.position.distance_to(center(S[20]) - Vector2(27, 27)) < 1.0, "the item follows the finger")
	await move(center(S[20]), center(S[21]))
	check(not S[20].hover and S[21].hover, "the light follows the finger")
	await release(center(S[21]))
	check(not S[21].hover and slot_id(21) == "cobblestone" and inv.slots[11] == null, "dropped where the finger lifted")

	print("-- discarding")
	put(13, "dirt", 7)
	var drops_before := 0
	for e in s.entities.entities:
		if e is ItemDrop:
			drops_before += 1
	await drag(S[13], scr._discard_btn)
	var thrown := false
	for e in s.entities.entities:
		if e is ItemDrop and e.stack.get("id", "") == "dirt" and int(e.stack["n"]) == 7:
			thrown = true
	check(inv.slots[13] == null and scr.cursor == null and thrown, "dropped on \"Descartar\": thrown on the ground")

	print("-- with a mouse")
	put(14, "torch", 16)
	await drag(S[14], S[30], false)
	check(slot_id(30) == "torch" and inv.slots[14] == null, "a mouse drag moves the stack too")

	print("-- long press, then drag")
	put(15, "oak_planks", 40)
	await drag(S[15], S[31], true, 0.6)
	check(slot_n(15) == 20 and slot_id(31) == "oak_planks" and slot_n(31) == 20 and scr.cursor == null, "hold, then drag: half the stack goes along")

	print("-- taps still work")
	put(16, "stick", 8)
	await tap(S[16], Vector2(5, 4))
	check(scr.cursor != null and scr.cursor["id"] == "stick" and inv.slots[16] == null, "a tap that wobbles a few pixels still picks up")
	await tap(S[32])
	check(scr.cursor == null and slot_id(32) == "stick" and slot_n(32) == 8, "a tap puts it down")
	await press(center(S[32]))
	await wait(0.6)
	await release(center(S[32]))
	check(scr.cursor != null and int(scr.cursor["n"]) == 4 and slot_n(32) == 4, "holding still splits the stack")
	await tap(S[32])
	check(scr.cursor == null and slot_n(32) == 8, "and a tap puts it back")
	await tap(S[17])
	check(scr.cursor == null, "tapping an empty slot with nothing carried does nothing")
	await tap(S[32])
	var carried: Dictionary = scr.cursor.duplicate() if scr.cursor != null else {}
	await drag(S[17], S[33])
	check(not carried.is_empty() and slot_id(33) == "stick" and scr.cursor == null, "carrying from a tap, a drag from anywhere drops it where it ends")

	print("-- armour")
	put(18, "iron_helmet", 1)
	await drag(S[18], scr._armor_slots[2])
	check(inv.armor[2] == null and slot_id(18) == "iron_helmet", "a helmet dragged to the leggings slot is refused and goes back")
	await drag(S[18], scr._armor_slots[0])
	check(inv.armor[0] != null and inv.armor[0]["id"] == "iron_helmet" and inv.slots[18] == null, "dragged to the helmet slot it is worn")
	await drag(scr._armor_slots[0], S[18])
	check(inv.armor[0] == null and slot_id(18) == "iron_helmet", "and dragged back off")

	print("-- chest")
	var cp := Vector3i(floori(p.position.x) + 2, floori(p.position.y), floori(p.position.z))
	s.world.set_block(cp.x, cp.y, cp.z, Registry.id_of("chest"))
	s.world.set_block_entity(cp, {"type": "chest", "items": []})
	await open("chest", {"pos": cp, "data": s.world.get_block_entity(cp).duplicate(true)})
	check(scr.mode == "chest" and scr._ctx_slots.size() == 27, "chest open")
	put(19, "iron_ingot", 12)
	await drag(S[19], scr._ctx_slots[4])
	var items: Array = s.world.get_block_entity(cp).get("items", [])
	check(items.size() > 4 and items[4] != null and items[4]["id"] == "iron_ingot" and int(items[4]["n"]) == 12 and inv.slots[19] == null,
		"dragged into the chest: the chest keeps it")
	await drag(scr._ctx_slots[4], S[22])
	items = s.world.get_block_entity(cp).get("items", [])
	check(items[4] == null and slot_id(22) == "iron_ingot", "and dragged back out")

	print("-- furnace")
	var fp := cp + Vector3i(0, 0, 2)
	s.world.set_block(fp.x, fp.y, fp.z, Registry.id_of("furnace"))
	var fdata: Dictionary = s._ensure_furnace(fp)
	await open("furnace", {"pos": fp, "data": fdata.duplicate(true)})
	put(23, "coal", 4)
	put(24, "dirt", 3)
	await drag(S[24], scr._ctx_slots[1])
	check(s.world.get_block_entity(fp).get("fuel") == null and slot_n(24) == 3, "dirt is not fuel: it goes back")
	await drag(S[23], scr._ctx_slots[1])
	var fuel = s.world.get_block_entity(fp).get("fuel")
	check(fuel != null and fuel["id"] == "coal" and inv.slots[23] == null, "coal dragged into the fuel slot")
	s.ui.close_all()
	await frames()
	check(not scr.visible, "inventory closes")

	print("-- creative palette")
	p.mode = "creative"
	await open("inventory")
	check(scr._recipe_grid != null and scr._recipe_grid.get_child_count() > 100, "palette shown")
	var scroll: ScrollContainer = scr._recipe_grid.get_parent()
	var first: ItemSlot = scr._recipe_grid.get_child(12)
	var before := scroll.scroll_vertical
	var a := center(first)
	await press(a)
	await move(a, a + Vector2(3, -220))
	await release(a + Vector2(3, -220))
	check(scroll.scroll_vertical > before + 150 and scr.cursor == null, "dragging up the palette scrolls it (%d -> %d) and takes nothing" % [before, scroll.scroll_vertical])
	var pick: ItemSlot = null
	for c in scr._recipe_grid.get_children():
		if c is ItemSlot and scr._hit(scroll, center(c)) and c.stack["id"] != "":
			pick = c
			break
	var pid: String = pick.stack["id"]
	put(25, "", 0)
	await drag(pick, S[25])
	check(slot_id(25) == pid and slot_n(25) == Registry.max_stack(pid) and scr.cursor == null, "dragging sideways takes a full stack (%s)" % pid)
	await drag(pick, scroll.get_global_transform_with_canvas() * Vector2(scroll.size.x - 20, 40))
	check(scr.cursor == null, "a palette item dropped back on the palette disappears")
	await drag(S[25], scr._trash)
	check(inv.slots[25] == null and scr.cursor == null, "dragged to the bin: gone")
	s.ui.close_all()
	await frames()
	p.mode = "survival"

	print("-- recipe list")
	await open("crafting", {"pos": cp})
	scroll = scr._recipe_grid.get_parent()
	var sel: Dictionary = scr._selected_recipe
	var rs: ItemSlot = scr._recipe_grid.get_child(8)
	before = scroll.scroll_vertical
	a = center(rs)
	await press(a)
	await move(a, a + Vector2(0, -200))
	await release(a + Vector2(0, -200))
	check(scroll.scroll_vertical > before + 120 and scr._selected_recipe == sel, "dragging the recipe list scrolls it without picking a recipe")
	var vis: ItemSlot = null
	for c in scr._recipe_grid.get_children():
		if c is ItemSlot and scr._hit(scroll, center(c)):
			vis = c
			break
	await tap(vis)
	check(scr._selected_recipe != sel and not scr._selected_recipe.is_empty(), "a tap still picks a recipe")
	s.ui.close_all()
	await frames()

	s.world.shutdown()
	s.queue_free()
	await wait(0.3)
	SaveManager.delete_world(world_id)
	finished = true
	return fails
