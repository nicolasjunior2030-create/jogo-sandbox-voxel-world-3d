class_name ItemSlot
extends Control
## One inventory slot: draws the item icon, stack count and durability bar.
## Emits `activated(slot, alt)` on click/tap (alt = right click or long
## press) and `quick(slot)` on double tap / shift-click.

signal activated(slot: ItemSlot, alt: bool)
signal quick(slot: ItemSlot)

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
				_press_t = 0.0
				_long_fired = false
				if mb.shift_pressed:
					_press_t = -1.0
					quick.emit(self)
					accept_event()
					return
				var now := Time.get_ticks_msec() / 1000.0
				if now - _last_tap < 0.3 and DisplayServer.is_touchscreen_available():
					_press_t = -1.0
					_last_tap = -10.0
					quick.emit(self)
					accept_event()
					return
				_last_tap = now
			else:
				if _press_t >= 0.0 and not _long_fired:
					activated.emit(self, false)
				_press_t = -1.0
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			activated.emit(self, true)
			accept_event()


func _draw() -> void:
	var r := Rect2(Vector2.ZERO, size)
	var bg := UITheme.C_SLOT
	draw_rect(r, bg)
	var border := Color(0.3, 0.34, 0.42) if not selected else UITheme.C_GOLD
	if highlight:
		draw_rect(r, Color(1, 1, 1, 0.08))
	draw_rect(r, border, false, 3.0 if selected else 2.0)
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
