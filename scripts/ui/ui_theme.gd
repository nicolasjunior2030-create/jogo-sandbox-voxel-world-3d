class_name UITheme
## Visual identity of the interface: dark slate panels with mossy green
## accents, rounded "stone tablet" buttons and helpers to build widgets in
## code. Sizes are expressed in the 1280x720 base canvas.

const C_BG := Color(0.06, 0.07, 0.1, 0.9)
const C_PANEL := Color(0.12, 0.14, 0.19, 0.97)
const C_PANEL_LIGHT := Color(0.18, 0.21, 0.28, 1.0)
const C_BORDER := Color(0.32, 0.37, 0.47)
const C_ACCENT := Color(0.42, 0.78, 0.4)
const C_ACCENT_DARK := Color(0.22, 0.48, 0.22)
const C_GOLD := Color(0.98, 0.8, 0.35)
const C_TEXT := Color(0.93, 0.94, 0.96)
const C_TEXT_DIM := Color(0.62, 0.66, 0.72)
const C_DANGER := Color(0.85, 0.3, 0.28)
const C_SLOT := Color(0.09, 0.1, 0.13, 0.95)

static var _theme: Theme


static func sb(color: Color, border_color := Color(0, 0, 0, 0), border := 0, radius := 6, margin := 8) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.border_color = border_color
	s.set_border_width_all(border)
	s.set_corner_radius_all(radius)
	s.content_margin_left = margin
	s.content_margin_right = margin
	s.content_margin_top = margin * 0.6
	s.content_margin_bottom = margin * 0.6
	s.anti_aliasing = true
	return s


static func get_theme() -> Theme:
	if _theme:
		return _theme
	var t := Theme.new()
	t.default_font_size = 20
	# buttons
	var normal := sb(Color(0.2, 0.23, 0.3), C_BORDER, 2, 8, 14)
	normal.shadow_color = Color(0, 0, 0, 0.35)
	normal.shadow_size = 3
	normal.shadow_offset = Vector2(0, 3)
	var hover := sb(Color(0.26, 0.31, 0.4), C_ACCENT, 2, 8, 14)
	var pressed := sb(Color(0.16, 0.36, 0.18), C_ACCENT, 2, 8, 14)
	var disabled := sb(Color(0.15, 0.16, 0.19, 0.8), Color(0.25, 0.26, 0.3), 2, 8, 14)
	var focus := sb(Color(0, 0, 0, 0), C_GOLD, 2, 8, 14)
	for cls in ["Button", "OptionButton", "CheckButton"]:
		t.set_stylebox("normal", cls, normal)
		t.set_stylebox("hover", cls, hover)
		t.set_stylebox("pressed", cls, pressed)
		t.set_stylebox("disabled", cls, disabled)
		t.set_stylebox("focus", cls, focus)
		t.set_color("font_color", cls, C_TEXT)
		t.set_color("font_hover_color", cls, Color.WHITE)
		t.set_color("font_pressed_color", cls, Color.WHITE)
		t.set_color("font_disabled_color", cls, C_TEXT_DIM)
	t.set_stylebox("panel", "Panel", sb(C_PANEL, C_BORDER, 2, 10, 12))
	t.set_stylebox("panel", "PanelContainer", sb(C_PANEL, C_BORDER, 2, 10, 14))
	t.set_color("font_color", "Label", C_TEXT)
	t.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.6))
	t.set_constant("shadow_offset_x", "Label", 1)
	t.set_constant("shadow_offset_y", "Label", 2)
	var le := sb(Color(0.05, 0.06, 0.08), C_BORDER, 2, 6, 10)
	t.set_stylebox("normal", "LineEdit", le)
	t.set_stylebox("focus", "LineEdit", sb(Color(0.05, 0.06, 0.08), C_ACCENT, 2, 6, 10))
	t.set_color("font_color", "LineEdit", C_TEXT)
	t.set_color("caret_color", "LineEdit", C_ACCENT)
	t.set_stylebox("slider", "HSlider", sb(Color(0.05, 0.06, 0.08), C_BORDER, 1, 4, 3))
	t.set_stylebox("grabber_area", "HSlider", sb(C_ACCENT_DARK, Color(0, 0, 0, 0), 0, 4, 3))
	t.set_stylebox("grabber_area_highlight", "HSlider", sb(C_ACCENT, Color(0, 0, 0, 0), 0, 4, 3))
	t.set_stylebox("panel", "TabContainer", sb(C_PANEL, C_BORDER, 2, 8, 10))
	t.set_stylebox("tab_selected", "TabContainer", sb(C_PANEL_LIGHT, C_ACCENT, 2, 6, 12))
	t.set_stylebox("tab_unselected", "TabContainer", sb(Color(0.1, 0.11, 0.15), C_BORDER, 1, 6, 12))
	t.set_stylebox("tab_hovered", "TabContainer", sb(Color(0.16, 0.18, 0.24), C_BORDER, 1, 6, 12))
	t.set_stylebox("panel", "PopupMenu", sb(C_PANEL, C_BORDER, 2, 6, 8))
	t.set_stylebox("hover", "PopupMenu", sb(C_ACCENT_DARK, Color(0, 0, 0, 0), 0, 4, 6))
	t.set_constant("separation", "VBoxContainer", 8)
	t.set_constant("separation", "HBoxContainer", 8)
	t.set_stylebox("panel", "ItemList", sb(Color(0.06, 0.07, 0.1), C_BORDER, 2, 6, 6))
	t.set_stylebox("selected", "ItemList", sb(C_ACCENT_DARK, Color(0, 0, 0, 0), 0, 4, 4))
	t.set_stylebox("selected_focus", "ItemList", sb(C_ACCENT_DARK, C_ACCENT, 1, 4, 4))
	var vs := sb(Color(0.05, 0.06, 0.08, 0.6), Color(0, 0, 0, 0), 0, 4, 0)
	t.set_stylebox("scroll", "VScrollBar", vs)
	t.set_stylebox("grabber", "VScrollBar", sb(Color(0.35, 0.4, 0.5), Color(0, 0, 0, 0), 0, 4, 0))
	t.set_stylebox("grabber_highlight", "VScrollBar", sb(C_ACCENT, Color(0, 0, 0, 0), 0, 4, 0))
	t.set_stylebox("grabber_pressed", "VScrollBar", sb(C_ACCENT, Color(0, 0, 0, 0), 0, 4, 0))
	_theme = t
	return t


static func label(text: String, size := 20, color := C_TEXT, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = align
	return l


static func button(text: String, cb: Callable, min_w := 0.0, min_h := 52.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_w, min_h)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(func():
		Audio.play_ui("click")
		cb.call())
	return b


static func panel(min_size := Vector2.ZERO) -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = min_size
	return p


static func center_panel(parent: Control, size: Vector2) -> PanelContainer:
	var p := panel(size)
	anchor(p, Control.PRESET_CENTER, -size / 2.0, size)
	parent.add_child(p)
	return p


## Anchors a control to a preset point and places it with an offset from
## that anchor (works for any screen aspect ratio).
static func anchor(c: Control, preset: int, offset: Vector2, size: Vector2) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = offset.x
	c.offset_top = offset.y
	c.offset_right = offset.x + size.x
	c.offset_bottom = offset.y + size.y


static func dim_background() -> ColorRect:
	var c := ColorRect.new()
	c.color = Color(0, 0, 0, 0.55)
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_STOP
	return c


const MODE_NAMES := {"survival": "Sobrevivência", "creative": "Criativo", "adventure": "Aventura", "spectator": "Espectador"}
const DIFFICULTY_NAMES := {"peaceful": "Pacífico", "easy": "Fácil", "normal": "Normal", "hard": "Difícil"}
const DIMENSION_NAMES := {"overworld": "Mundo Principal", "volcanic": "Dimensão Vulcânica", "mystic": "Dimensão Mística"}


static func mode_name(m: String) -> String:
	return Lang.t(MODE_NAMES.get(m, m))


static func difficulty_name(d: String) -> String:
	return Lang.t(DIFFICULTY_NAMES.get(d, d))


static func dimension_name(d: String) -> String:
	return Lang.t(DIMENSION_NAMES.get(d, d))
