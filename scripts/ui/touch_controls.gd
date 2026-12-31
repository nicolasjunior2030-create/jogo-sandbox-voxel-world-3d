class_name TouchControls
extends Control
## Multi-touch mobile controls:
##  * left side: floating virtual joystick (push to the edge to sprint)
##  * right side: drag to look; short tap = use/place (or hit a creature),
##    hold = mine/attack
##  * buttons: jump (double tap = fly in creative), sneak (toggle), sprint
##    (toggle), attack, use, inventory, drop, chat, pause, fly up/down
## Button size, opacity, handedness and positions come from Settings; the
## layout editor lets the player drag every button to a new place.

signal layout_saved

const DEFAULT_LAYOUT := {
	"jump": [0.925, 0.80], "sneak": [0.835, 0.90], "sprint": [0.2, 0.56], "attack": [0.79, 0.6],
	"use": [0.9, 0.56], "inventory": [0.75, 0.945], "drop": [0.25, 0.945], "chat": [0.05, 0.09], "pause": [0.95, 0.09],
}
const RADIUS := {"jump": 54.0, "sneak": 42.0, "sprint": 38.0, "attack": 44.0, "use": 44.0, "inventory": 30.0, "drop": 28.0, "chat": 28.0, "pause": 28.0}
## Joystick radius in base units for a 720-unit short side (about 1.1 cm on a
## phone), and the share of it a resting thumb may wobble without moving.
const JOY_RADIUS := 120.0
const JOY_DEAD := 0.12
## The shorter side of the screen in base units when lying down (landscape).
const SHORT_SIDE := 720.0
const LABELS := {"jump": "Pular", "sneak": "Agachar", "sprint": "Correr", "attack": "Quebrar", "use": "Usar", "inventory": "", "drop": "", "chat": "", "pause": ""}

var session: Node
var editing := false
var _layout: Dictionary = {}
var _btn_touch: Dictionary = {}        # button name -> touch index
var _joy_touch := -1
var _joy_center := Vector2.ZERO
var _joy_pos := Vector2.ZERO
var _look_touch := -1
var _look_last := Vector2.ZERO
var _look_start := Vector2.ZERO
var _look_t := 0.0
var _look_moved := 0.0
var _look_mining := false
var _last_jump_tap := -10.0
var _drag_btn := ""
var _font: Font
var _touches: Dictionary = {}          # index -> position (debug / edit)
var _drop_t := -1.0
## "Correr" is a mode: it stays on while the player walks and is applied
## every frame (the player cancels input.sprint whenever it stops).
var sprint_mode := false


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = get_theme_default_font()
	_load_layout()
	Settings.changed.connect(func():
		_load_layout()
		queue_redraw())


func _load_layout() -> void:
	_layout = DEFAULT_LAYOUT.duplicate(true)
	var saved = Settings.get_v("touch_layout", {})
	if typeof(saved) == TYPE_DICTIONARY:
		for k in saved:
			if _layout.has(k) and typeof(saved[k]) == TYPE_ARRAY and saved[k].size() == 2:
				_layout[k] = [float(saved[k][0]), float(saved[k][1])]


func reset_layout() -> void:
	_layout = DEFAULT_LAYOUT.duplicate(true)
	Settings.set_v("touch_layout", {})
	queue_redraw()


func save_layout() -> void:
	Settings.set_v("touch_layout", _layout.duplicate(true))
	layout_saved.emit()


func _scale() -> float:
	return float(Settings.get_v("button_scale", 1.0))


## How many base units the finger covers per landscape unit. Distances are
## measured against the shorter side of the screen, so the same finger
## movement turns the camera and pushes the joystick the same amount whether
## the phone is lying down or standing up, at any resolution.
func _finger_units() -> float:
	return maxf(1.0, minf(size.x, size.y)) / SHORT_SIDE


func joy_radius() -> float:
	return JOY_RADIUS * _scale() * _finger_units()


## Degrees the camera turns for a finger movement of `rel` base units.
func look_degrees(rel: Vector2) -> Vector2:
	return rel / _finger_units() * float(Settings.get_v("touch_sensitivity", Settings.TOUCH_SENSITIVITY))


func _visible_buttons() -> Array:
	var out: Array = ["jump", "sneak", "sprint", "attack", "use", "inventory", "drop", "chat", "pause"]
	return out


func button_center(n: String) -> Vector2:
	var f: Array = _layout[n]
	var x := float(f[0])
	if Settings.get_v("left_handed", false) and not editing:
		x = 1.0 - x
	return Vector2(x * size.x, float(f[1]) * size.y)


func button_radius(n: String) -> float:
	return RADIUS[n] * _scale()


func _button_at(p: Vector2) -> String:
	for n in _visible_buttons():
		if p.distance_to(button_center(n)) <= button_radius(n) * 1.15:
			return n
	return ""


func _hotbar_slot_at(p: Vector2) -> int:
	var hud = session.hud
	for i in hud.hotbar.size():
		var s: Control = hud.hotbar[i]
		if s.get_global_rect().has_point(p):
			return i
	return -1


func _joy_area(p: Vector2) -> bool:
	var left := not bool(Settings.get_v("left_handed", false))
	var in_x := p.x < size.x * 0.42 if left else p.x > size.x * 0.58
	return in_x and p.y > size.y * 0.25


# ------------------------------------------------------------------ input
func _input(event: InputEvent) -> void:
	if not visible or session == null:
		return
	if not DisplayServer.is_touchscreen_available():
		# desktop fallback: mouse acts as a single finger
		if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			var t := InputEventScreenTouch.new()
			t.index = 0
			t.position = event.position
			t.pressed = event.pressed
			event = t
		elif event is InputEventMouseMotion and ((event as InputEventMouseMotion).button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
			var d := InputEventScreenDrag.new()
			d.index = 0
			d.position = event.position
			d.relative = event.relative
			event = d
	if editing:
		_edit_input(event)
		return
	if session.ui_blocking():
		release_all()
		return
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			_touch_down(t.index, t.position)
		else:
			_touch_up(t.index, t.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		_touch_move(d.index, d.position, d.relative)
		get_viewport().set_input_as_handled()


func _touch_down(i: int, p: Vector2) -> void:
	_touches[i] = p
	var inp: PlayerInput = session.player.input
	var slot := _hotbar_slot_at(p)
	if slot >= 0:
		session.player.select_slot(slot)
		Audio.play_ui("click")
		return
	var b := _button_at(p)
	if b != "":
		_btn_touch[b] = i
		_press_button(b, inp)
		queue_redraw()
		return
	if _joy_touch < 0 and _joy_area(p):
		_joy_touch = i
		_joy_center = p
		_joy_pos = p
		queue_redraw()
		return
	if _look_touch < 0:
		_look_touch = i
		_look_last = p
		_look_start = p
		_look_t = 0.0
		_look_moved = 0.0
		_look_mining = false


func _touch_move(i: int, p: Vector2, rel: Vector2) -> void:
	_touches[i] = p
	var inp: PlayerInput = session.player.input
	if i == _joy_touch:
		_joy_pos = p
		var r := joy_radius()
		var v := (p - _joy_center) / r
		if v.length() > 1.0:
			# drag the joystick base along when the finger goes past the rim
			_joy_center = p - v.normalized() * r
			v = v.normalized()
		inp.move = joystick_move(v)
		if v.length() > 0.95 and v.y < -0.6:
			inp.sprint = true
		queue_redraw()
	elif i == _look_touch:
		inp.look += look_degrees(rel)
		_look_moved += rel.length() / _finger_units()
		_look_last = p


## Joystick deflection (screen directions, length up to 1) to walking input:
## nothing inside the dead zone, then from 0 at its edge to 1 at the rim.
static func joystick_move(v: Vector2) -> Vector2:
	var mag := v.length()
	if mag <= JOY_DEAD:
		return Vector2.ZERO
	var out := v / mag * minf(1.0, (mag - JOY_DEAD) / (1.0 - JOY_DEAD))
	return Vector2(out.x, -out.y)


func _touch_up(i: int, p: Vector2) -> void:
	_touches.erase(i)
	var inp: PlayerInput = session.player.input
	for b in _btn_touch.keys():
		if _btn_touch[b] == i:
			_btn_touch.erase(b)
			_release_button(b, inp)
			queue_redraw()
			return
	if i == _joy_touch:
		_joy_touch = -1
		inp.move = Vector2.ZERO
		queue_redraw()
		return
	if i == _look_touch:
		_look_touch = -1
		if _look_mining:
			inp.attack = false
		elif _look_t < 0.3 and _look_moved < 14.0:
			# quick tap: hit a creature under the crosshair, otherwise use/place
			if session.player.target_entity != null:
				inp.attack_pressed = true
			else:
				inp.use_pressed = true
		_look_mining = false


func _press_button(b: String, inp: PlayerInput) -> void:
	match b:
		"jump":
			inp.jump = true
			inp.fly_up = true
			var now := Time.get_ticks_msec() / 1000.0
			if session.player.mode == "creative" and now - _last_jump_tap < 0.32:
				inp.fly_toggle_request = true
			_last_jump_tap = now
		"sneak":
			if session.player.flying:
				inp.fly_down = true
			else:
				inp.sneak = not inp.sneak
		"sprint":
			sprint_mode = not sprint_mode
			inp.sprint = sprint_mode
		"attack":
			inp.attack = true
			inp.attack_pressed = true
		"use":
			inp.use = true
			inp.use_pressed = true
		"inventory":
			session.ui.open_inventory()
		"drop":
			_drop_t = 0.0
		"chat":
			session.ui.open_chat("")
		"pause":
			session.ui.open_pause()
	Input.vibrate_handheld(12)


func _release_button(b: String, inp: PlayerInput) -> void:
	match b:
		"jump":
			inp.jump = false
			inp.fly_up = false
		"sneak":
			inp.fly_down = false
		"attack":
			inp.attack = false
		"use":
			inp.use = false
		"drop":
			if _drop_t >= 0.0:
				session.player.drop_held(_drop_t > 0.5)
			_drop_t = -1.0


func release_all() -> void:
	if session == null:
		return
	var inp: PlayerInput = session.player.input
	inp.move = Vector2.ZERO
	inp.jump = false
	inp.attack = false
	inp.use = false
	inp.fly_up = false
	inp.fly_down = false
	_btn_touch.clear()
	sprint_mode = false
	_joy_touch = -1
	_look_touch = -1
	_look_mining = false
	_touches.clear()
	queue_redraw()


func _process(delta: float) -> void:
	if not visible or session == null:
		return
	if _drop_t >= 0.0:
		_drop_t += delta
	if sprint_mode:
		var inp0: PlayerInput = session.player.input
		if inp0.sneak:
			sprint_mode = false
		elif inp0.move.y > 0.1:
			inp0.sprint = true
	if _look_touch >= 0 and not editing:
		_look_t += delta
		if _look_t > 0.3 and not _look_mining and _look_moved < 40.0:
			_look_mining = true
			var inp: PlayerInput = session.player.input
			inp.attack = true
			inp.attack_pressed = true
	queue_redraw()


# ------------------------------------------------------------------ layout editor
func _edit_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed:
			_drag_btn = _button_at_edit(t.position)
		else:
			_drag_btn = ""
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and _drag_btn != "":
		var p := (event as InputEventScreenDrag).position
		_layout[_drag_btn] = [clampf(p.x / size.x, 0.03, 0.97), clampf(p.y / size.y, 0.05, 0.97)]
		queue_redraw()
		get_viewport().set_input_as_handled()


func _button_at_edit(p: Vector2) -> String:
	for n in _layout:
		var f: Array = _layout[n]
		if p.distance_to(Vector2(float(f[0]) * size.x, float(f[1]) * size.y)) <= button_radius(n) * 1.2:
			return n
	return ""


# ------------------------------------------------------------------ drawing

## The word under a button, in the current language (drawn text is not
## translated by the engine).
func button_label(n: String) -> String:
	var lbl: String = LABELS.get(n, "")
	if session and session.player and session.player.flying and n == "jump":
		lbl = "Subir"
	elif session and session.player and session.player.flying and n == "sneak":
		lbl = "Descer"
	return Lang.t(lbl) if lbl != "" else ""


func _draw() -> void:
	if session == null:
		return
	var op := float(Settings.get_v("button_opacity", 0.6))
	# joystick
	var jr := joy_radius()
	if _joy_touch >= 0:
		draw_circle(_joy_center, jr, Color(1, 1, 1, 0.12 * op * 1.6))
		draw_arc(_joy_center, jr, 0, TAU, 48, Color(1, 1, 1, 0.45 * op), 3.0, true)
		var k := _joy_center + (_joy_pos - _joy_center).limit_length(jr)
		draw_circle(k, jr * 0.42, Color(1, 1, 1, 0.5 * op))
	elif not editing:
		var hint := Vector2(size.x * (0.16 if not Settings.get_v("left_handed", false) else 0.84), size.y * 0.74)
		draw_arc(hint, jr, 0, TAU, 48, Color(1, 1, 1, 0.18 * op), 2.0, true)
		draw_circle(hint, jr * 0.38, Color(1, 1, 1, 0.12 * op))
	for n in _visible_buttons():
		var c := button_center(n) if not editing else Vector2(float(_layout[n][0]) * size.x, float(_layout[n][1]) * size.y)
		var r := button_radius(n)
		var active := _btn_touch.has(n) or _toggle_state(n)
		var bg := Color(0.1, 0.12, 0.16, 0.55 * op * 1.4) if not active else Color(0.3, 0.7, 0.35, 0.7 * op * 1.3)
		draw_circle(c, r, bg)
		draw_arc(c, r, 0, TAU, 40, Color(1, 1, 1, 0.55 * op), 2.5, true)
		_draw_icon(n, c, r, Color(1, 1, 1, 0.9 * minf(1.0, op * 1.5)))
		var lbl := button_label(n)
		if lbl != "" and r > 36.0:
			var fs := int(13 * _scale())
			var w := _font.get_string_size(lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			draw_string(_font, c + Vector2(-w / 2, r + fs + 2), lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(1, 1, 1, 0.7 * op * 1.4))
	if editing:
		var msg := Lang.t("Arraste os botões para reposicioná-los")
		var w := _font.get_string_size(msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 24).x
		draw_string(_font, Vector2(size.x / 2 - w / 2, size.y * 0.35), msg, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, UITheme.C_GOLD)


func _toggle_state(n: String) -> bool:
	var inp: PlayerInput = session.player.input
	match n:
		"sneak":
			return inp.sneak and not session.player.flying
		"sprint":
			return sprint_mode or inp.sprint
	return false


func _draw_icon(n: String, c: Vector2, r: float, col: Color) -> void:
	var s := r * 0.45
	match n:
		"jump":
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s), c + Vector2(s, s * 0.4), c + Vector2(-s, s * 0.4)]), col)
		"sneak":
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, s), c + Vector2(s, -s * 0.4), c + Vector2(-s, -s * 0.4)]), col)
		"sprint":
			for k in 2:
				var o := Vector2(-s * 0.5 + k * s * 0.7, 0)
				draw_polyline(PackedVector2Array([c + o + Vector2(-s * 0.4, -s * 0.7), c + o + Vector2(s * 0.3, 0), c + o + Vector2(-s * 0.4, s * 0.7)]), col, 4.0, true)
		"attack":
			# pickaxe
			draw_line(c + Vector2(-s * 0.7, s * 0.8), c + Vector2(s * 0.5, -s * 0.4), col, 5.0, true)
			draw_polyline(PackedVector2Array([c + Vector2(-s * 0.2, -s * 0.9), c + Vector2(s * 0.5, -s * 0.4), c + Vector2(s * 0.95, s * 0.25)]), col, 5.0, true)
		"use":
			draw_rect(Rect2(c - Vector2(s * 0.6, s * 0.6), Vector2(s * 1.2, s * 1.2)), col, false, 4.0)
			draw_line(c + Vector2(0, -s * 0.35), c + Vector2(0, s * 0.35), col, 4.0)
			draw_line(c + Vector2(-s * 0.35, 0), c + Vector2(s * 0.35, 0), col, 4.0)
		"inventory":
			for k in 3:
				draw_circle(c + Vector2(-s * 0.7 + k * s * 0.7, 0), s * 0.18, col)
		"drop":
			draw_line(c + Vector2(0, -s * 0.8), c + Vector2(0, s * 0.5), col, 4.0)
			draw_polyline(PackedVector2Array([c + Vector2(-s * 0.5, 0), c + Vector2(0, s * 0.6), c + Vector2(s * 0.5, 0)]), col, 4.0, true)
		"chat":
			draw_rect(Rect2(c - Vector2(s * 0.8, s * 0.6), Vector2(s * 1.6, s * 1.0)), col, false, 3.0)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.4, s * 0.4), c + Vector2(-s * 0.6, s * 0.9), c + Vector2(0, s * 0.4)]), col)
		"pause":
			draw_rect(Rect2(c + Vector2(-s * 0.55, -s * 0.7), Vector2(s * 0.35, s * 1.4)), col)
			draw_rect(Rect2(c + Vector2(s * 0.2, -s * 0.7), Vector2(s * 0.35, s * 1.4)), col)
