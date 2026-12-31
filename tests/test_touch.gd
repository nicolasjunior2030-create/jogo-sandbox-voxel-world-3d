extends Node
## Android controls driven with real InputEventScreenTouch / ScreenDrag
## events pushed into the root viewport in its own coordinates (the headless
## window is tiny and Input.parse_input_event would rescale positions and
## emulate a mouse for finger 0).
##   godot --headless --path . res://tests/runner.tscn -- --test=res://tests/test_touch.gd

var tree: SceneTree
var fails := 0
var finished := false
var s   # GameSession
var p: Player
var tc: TouchControls


func check(cond: bool, what: String) -> void:
	print(("  PASS " if cond else "  FAIL ") + what)
	if not cond:
		fails += 1


func wait(sec: float) -> void:
	await tree.create_timer(sec).timeout


func frames(n := 2) -> void:
	for i in n:
		await tree.process_frame


func down(i: int, pos: Vector2) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i
	e.position = pos
	e.pressed = true
	tree.root.push_input(e, true)
	await frames()


func up(i: int, pos: Vector2) -> void:
	var e := InputEventScreenTouch.new()
	e.index = i
	e.position = pos
	e.pressed = false
	tree.root.push_input(e, true)
	await frames()


func drag(i: int, from: Vector2, to: Vector2, steps := 6) -> void:
	var last := from
	for k in range(1, steps + 1):
		var q := from.lerp(to, float(k) / steps)
		var e := InputEventScreenDrag.new()
		e.index = i
		e.position = q
		e.relative = q - last
		last = q
		tree.root.push_input(e, true)
		await frames(1)
	await frames()


func tap(i: int, pos: Vector2) -> void:
	await down(i, pos)
	await up(i, pos)


func run(t: SceneTree) -> int:
	tree = t
	RenderingServer.render_loop_enabled = false  # no GPU here; logic still runs
	var saved_cfg := FileAccess.get_file_as_bytes(Settings.PATH) if FileAccess.file_exists(Settings.PATH) else PackedByteArray()
	Settings.data["touch_controls"] = "on"
	Settings.data["render_distance"] = 3
	Settings.data["touch_layout"] = {}
	var id := Game.create_world({"name": "Teste Toque", "seed": "31337", "mode": "survival"})
	Game.world_meta = SaveManager.load_world_meta(id)
	SaveManager.set_current(id)
	Game.session_kind = "single"
	s = load("res://scenes/world/game.tscn").instantiate()
	tree.root.add_child(s)
	var tt := 0.0
	while s.loading and tt < 60.0:
		await wait(0.1)
		tt += 0.1
	check(not s.loading, "world loaded")
	p = s.player
	tc = s.ui.touch
	check(tc.visible, "touch controls visible")
	await wait(0.5)
	# open, flat floor with headroom
	var b := Vector3i(floori(p.position.x), floori(p.position.y) + 4, floori(p.position.z))
	for x in range(b.x - 8, b.x + 9):
		for z in range(b.z - 8, b.z + 9):
			s.world.set_block(x, b.y - 1, z, Registry.id_of("grass"))
			for y in range(b.y, b.y + 8):
				s.world.set_block(x, y, z, 0)
	p.position = Vector3(b) + Vector3(0.5, 0.05, 0.5)
	p.yaw = 0.0
	p.pitch = 0.0
	await wait(0.8)
	var sz: Vector2 = tc.size
	print("  screen ", sz)

	print("-- joystick")
	var j0 := Vector2(sz.x * 0.2, sz.y * 0.72)
	var start := p.position
	await down(1, j0)
	var jd: float = tc.joy_radius() * 0.875   # most of the way to the rim
	await drag(1, j0, j0 + Vector2(0, -jd))
	check(p.input.move.y > 0.6, "dragging the joystick up pushes forward (move %s)" % str(p.input.move))
	await wait(1.0)
	var moved := Vector2(p.position.x - start.x, p.position.z - start.z).length()
	check(moved > 2.0, "player walked %.2f blocks with the joystick" % moved)
	await up(1, j0 + Vector2(0, -jd))
	check(p.input.move == Vector2.ZERO, "releasing the joystick stops")

	print("-- camera drag")
	var l0 := Vector2(sz.x * 0.62, sz.y * 0.35)
	var yaw0 := p.yaw
	await down(2, l0)
	var cam := minf(sz.x, sz.y) / 6.0   # 1/6 of the shorter side of the screen
	await drag(2, l0, l0 + Vector2(cam, 0))
	await up(2, l0 + Vector2(cam, 0))
	await frames(3)
	check(absf(angle_difference(yaw0, p.yaw)) > deg_to_rad(10.0), "dragging on the right turns the camera (%.1f°)" % rad_to_deg(angle_difference(yaw0, p.yaw)))
	var want := 120.0 * Settings.TOUCH_SENSITIVITY
	check(absf(absf(rad_to_deg(angle_difference(yaw0, p.yaw))) - want) < 1.5,
		"a drag of 1/6 of the shorter side of the screen turns about %.0f° (was 42° before)" % want)

	print("-- the same finger movement in any orientation")
	var land := tc.size
	var short_l := minf(land.x, land.y)
	var land_turn: Vector2 = tc.look_degrees(Vector2(0, short_l / 6.0))
	var land_joy: float = tc.joy_radius() / short_l
	tc.size = Vector2(short_l * 16.0 / 9.0, short_l) if land.x < land.y else Vector2(land.y, land.y * 16.0 / 9.0)
	var short_p := minf(tc.size.x, tc.size.y)
	var port_turn: Vector2 = tc.look_degrees(Vector2(0, short_p / 6.0))
	check(absf(port_turn.y - land_turn.y) < 0.01 and absf(tc.joy_radius() / short_p - land_joy) < 0.0001,
		"phone standing up: same turn (%.1f° vs %.1f°) and same joystick size for the same finger distance" % [port_turn.y, land_turn.y])
	tc.size = land

	print("-- joystick dead zone")
	await down(1, j0)
	await drag(1, j0, j0 + Vector2(9, 0), 2)
	check(p.input.move == Vector2.ZERO, "a thumb resting with a small wobble does not move the player")
	await drag(1, j0 + Vector2(9, 0), j0 + Vector2(tc.joy_radius(), 0), 3)
	check(absf(p.input.move.length() - 1.0) < 0.01 and p.input.move.x > 0.99, "the rim of the joystick is full speed to the side (%s)" % str(p.input.move))
	await up(1, j0 + Vector2(tc.joy_radius(), 0))
	check(p.input.move == Vector2.ZERO, "releasing the joystick stops")
	check(TouchControls.joystick_move(Vector2(0.5, 0)).x < 0.5, "half way is a little slower than half speed (%.2f)" % TouchControls.joystick_move(Vector2(0.5, 0)).x)

	print("-- tap to place, hold to mine")
	p.yaw = 0.0
	p.pitch = deg_to_rad(-55.0)
	p.inventory.set_slot(0, Inventory.make("cobblestone", 10))
	p.select_slot(0)
	await frames(4)
	var tgt0: Dictionary = p.target.duplicate()
	check(not tgt0.is_empty(), "looking at the ground")
	await tap(2, l0)
	await frames(4)
	check(p.inventory.count("cobblestone") == 9, "quick tap places a block")
	await frames(4)
	var tgt: Dictionary = p.target.duplicate()
	var mined_pos: Vector3i = tgt.get("pos", Vector3i.ZERO)
	var before: int = s.world.get_block_v(mined_pos)
	p.inventory.set_slot(4, Inventory.make("stone_pickaxe", 1))
	p.select_slot(4)
	await down(2, l0)
	await wait(3.0)
	await up(2, l0)
	check(s.world.get_block_v(mined_pos) != before, "holding a finger mines the block (%s)" % Registry.block_name(before))

	print("-- buttons")
	p.pitch = 0.0
	var y0 := p.position.y
	var jb: Vector2 = tc.button_center("jump")
	await down(3, jb)
	var peak := y0
	for k in 20:
		await frames(1)
		peak = maxf(peak, p.position.y)
	await up(3, jb)
	check(peak > y0 + 0.5, "jump button jumps (+%.2f)" % (peak - y0))
	await wait(0.6)
	var sn: Vector2 = tc.button_center("sneak")
	await tap(3, sn)
	check(p.input.sneak, "sneak button toggles sneaking on")
	await tap(3, sn)
	check(not p.input.sneak, "and off")
	var sp: Vector2 = tc.button_center("sprint")
	await tap(3, sp)
	check(tc.sprint_mode, "sprint button turns running on while standing still")
	var j1 := Vector2(sz.x * 0.2, sz.y * 0.72)
	await down(1, j1)
	await drag(1, j1, j1 + Vector2(0, -70))
	await wait(0.3)
	check(p.sprinting, "the player runs once the joystick pushes forward")
	await up(1, j1 + Vector2(0, -70))
	await tap(3, sp)
	check(not tc.sprint_mode, "tapping again turns running off")
	p.inventory.set_slot(0, Inventory.make("dirt", 5))
	p.select_slot(0)
	var db: Vector2 = tc.button_center("drop")
	await tap(3, db)
	check(p.inventory.count("dirt") == 4, "drop button drops one item")
	await down(3, db)
	await wait(0.7)
	await up(3, db)
	check(p.inventory.count("dirt") == 0, "holding drop throws the whole stack")
	await tap(3, tc.button_center("inventory"))
	check(s.ui.inventory.visible, "inventory button opens the inventory")
	s.ui.close_all()
	await frames()
	await tap(3, tc.button_center("pause"))
	check(s.ui._pause.visible, "pause button opens the pause menu")
	s.ui.close_all()
	await frames()
	await tap(3, tc.button_center("chat"))
	check(s.ui.chat_open, "chat button opens the chat")
	s.ui.close_all()
	await frames()
	var slot: Control = s.ui.hud.hotbar[6]
	await tap(3, slot.get_global_rect().get_center())
	check(p.inventory.selected == 6, "tapping a hotbar slot selects it")
	await tap(3, tc.button_center("attack"))
	check(not p.input.attack, "attack button releases on finger up")

	print("-- layout editor")
	s.ui._start_layout_edit()
	check(tc.editing, "layout editor active")
	var from: Vector2 = tc.button_center("jump")
	var to := Vector2(sz.x * 0.6, sz.y * 0.6)
	await down(4, from)
	await drag(4, from, to)
	await up(4, to)
	check(tc.button_center("jump").distance_to(to) < 4.0, "jump button dragged to a new place")
	tc.save_layout()
	s.ui._end_layout_edit()
	var lay: Dictionary = Settings.get_v("touch_layout", {})
	check(lay.has("jump") and absf(float(lay["jump"][0]) - 0.6) < 0.01, "layout saved in the settings")
	tc.reset_layout()
	check(tc.button_center("jump").distance_to(Vector2(sz.x * 0.925, sz.y * 0.80)) < 1.0, "layout reset to default")
	Settings.set_v("left_handed", true, false)
	check(tc.button_center("jump").x < sz.x * 0.2 and tc._joy_area(Vector2(sz.x * 0.8, sz.y * 0.7)), "left-handed mode mirrors buttons and joystick")
	Settings.set_v("left_handed", false, false)

	if saved_cfg.is_empty():
		DirAccess.remove_absolute(ProjectSettings.globalize_path(Settings.PATH))
	else:
		FileAccess.open(Settings.PATH, FileAccess.WRITE).store_buffer(saved_cfg)
	Settings.load_settings()
	s.world.shutdown()
	s.queue_free()
	await wait(0.3)
	SaveManager.delete_world(id)
	finished = true
	return fails
