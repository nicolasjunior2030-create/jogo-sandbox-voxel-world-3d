class_name ItemSlot
extends Control
## One inventory slot: draws the item icon, stack count and durability bar.
## Emits `activated(slot, alt)` on click/tap (alt = right click or long
## press), `quick(slot)` on double tap / shift-click, and `drag_started` /
## `drag_ended(slot, at)` when the press moves away before it is released.
## Works the same with a mouse and with a finger (touch arrives as an
## emulated left mouse button).

signal activated(slot: ItemSlot, alt: bool)
signal quick(slot: ItemSlot)
signal drag_started(slot: ItemSlot)
signal drag_ended(slot: ItemSlot, at: Vector2)

const DRAG_START := 12.0      # pixels the press moves before it becomes a drag

## What dragging from this slot does: "item" carries the item, "scroll"
## scrolls the list the slot is in, "both" scrolls when the finger goes up or
## down and carries the item when it goes sideways, "" only cancels the tap.
var drag_kind := "item"
var hover := false            # a dragged item is over this slot

var stack = null
var index := 0
var container_id := ""
var highlight := false
var selected := false
var placeholder := ""         # icon id shown faded when empty (armour slots)
var slot_size := 56.0
var _press_t := -1.0
var _long_fired := false
var _last_tap := -10.0
var _font: Font
var _pressed := false
var _press_pos := Vector2.ZERO
var _gesture := ""            # once the press moves: "drag", "scroll" or "none"
var _scroll: ScrollContainer
var _scroll_base := 0


func _init(sz := 56.0) -> void:
	slot_size = sz
	custom_minimum_size = Vector2(sz, sz)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _ready() -> void:
	_font = get_theme_default_font()


func set_stack(s) -> void:
	stack = s
	queue_redraw()


func _process(delta: float) -> void:
	if _pressed and not is_visible_in_tree():
		_reset_press()   # the screen closed under the finger
		return
	if _press_t >= 0.0:
		_press_t += delta
		if _press_t > 0.45 and not _long_fired:
			_long_fired = true
			activated.emit(self, true)
			Input.vibrate_handheld(20)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_reset_press()
				if mb.shift_pressed:
					quick.emit(self)
					accept_event()
					return
				var now := Time.get_ticks_msec() / 1000.0
				if now - _last_tap < 0.3 and DisplayServer.is_touchscreen_available():
					_last_tap = -10.0
					quick.emit(self)
					accept_event()
					return
				_last_tap = now
				_pressed = true
				_press_t = 0.0
				_press_pos = mb.global_position
			elif _pressed:
				if _gesture == "drag":
					drag_ended.emit(self, mb.global_position)
				elif _gesture == "" and not _long_fired:
					activated.emit(self, false)
				_reset_press()
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			activated.emit(self, true)
			accept_event()
	elif event is InputEventMouseMotion and _pressed:
		var at := (event as InputEventMouseMotion).global_position
		if _gesture == "":
			var d := at - _press_pos
			if d.length() < DRAG_START:
				return
			_gesture = _pick_gesture(d)
			_press_t = -1.0   # moving cancels the long press
			if _gesture == "drag":
				drag_started.emit(self)
			elif _gesture == "scroll":
				_scroll = _find_scroll()
				if _scroll == null:
					_gesture = "none"
				else:
					_scroll_base = _scroll.scroll_vertical
		if _gesture == "scroll" and is_instance_valid(_scroll):
			_scroll.scroll_vertical = _scroll_base - int(at.y - _press_pos.y)
		accept_event()


func _pick_gesture(d: Vector2) -> String:
	match drag_kind:
		"item":
			return "drag"
		"scroll":
			return "none" if _long_fired else "scroll"
		"both":
			# after a long press the finger is carrying what it picked up
			return "drag" if _long_fired or absf(d.x) > absf(d.y) else "scroll"
	return "none"


func _find_scroll() -> ScrollContainer:
	var n := get_parent()
	while n != null:
		if n is ScrollContainer:
			return n
		n = n.get_parent()
	return null


func _reset_press() -> void:
	_pressed = false
	_press_t = -1.0
	_long_fired = false
	_gesture = ""
	_scroll = null


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var bg := UITheme.C_SLOT
	draw_rect(r, bg)
	var border := Color(0.3, 0.34, 0.42) if not selected else UITheme.C_GOLD
	if highlight:
		draw_rect(r, Color(1, 1, 1, 0.08))
	if hover:
		draw_rect(r, Color(1.0, 0.85, 0.3, 0.18))
		border = UITheme.C_GOLD
	draw_rect(r, border, false, 3.0 if selected or hover else 2.0)
	draw_line(Vector2(2, size.y - 2), Vector2(size.x - 2, size.y - 2), Color(1, 1, 1, 0.06), 2.0)
	var pad := size.x * 0.12
	var ir := Rect2(Vector2(pad, pad), size - Vector2(pad, pad) * 2.0)
	if stack == null:
		if placeholder != "":
			draw_texture_rect(Registry.item_icon(placeholder), ir, false, Color(1, 1, 1, 0.18))
		return
	draw_texture_rect(Registry.item_icon(stack["id"]), ir, false)
	var n := int(stack["n"])
	if n > 1:
		var txt := str(n)
		var fs := int(size.x * 0.32)
		var w := _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var pos := Vector2(size.x - w - 4, size.y - 6)
		draw_string(_font, pos + Vector2(2, 2), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0, 0, 0, 0.8))
		draw_string(_font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.WHITE)
	var maxd := int(Registry.item(stack["id"]).get("durability", 0))
	var d := int(stack.get("d", 0))
	if maxd > 0 and d > 0:
		var f := clampf(1.0 - float(d) / float(maxd), 0.0, 1.0)
		var br := Rect2(pad, size.y - pad - 3, (size.x - pad * 2), 4)
		draw_rect(br, Color(0, 0, 0, 0.9))
		draw_rect(Rect2(br.position, Vector2(br.size.x * f, br.size.y)), Color.from_hsv(f * 0.33, 0.9, 0.9))
