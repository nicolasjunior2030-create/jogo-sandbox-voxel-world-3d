class_name SignTexts
extends Node3D
## Draws the text of the signs near the player. The text lives in each
## sign's block entity ({"type": "sign", "lines": [4 strings]}), which is
## saved with its chunk and sent to multiplayer clients like a chest's
## contents. One Label3D per sign, only for signs within RANGE blocks;
## rebuilt from the block entities twice a second, and right away when a
## block entity changes.

const RANGE := 40.0
const LINES := 4
const LINE_MAX := 15
const TEXT_COLOR := Color(0.09, 0.06, 0.03)

var session: Node
var world: World
var _labels := {}      # Vector3i -> Label3D
var _t := 0.0


func _ready() -> void:
	world.block_entity_changed.connect(func(_p: Vector3i): _t = 0.0)


## Text lines as stored: exactly LINES lines, each at most LINE_MAX characters,
## without control characters or surrounding spaces.
static func clean_lines(lines) -> Array:
	var out: Array = []
	for i in LINES:
		var s := ""
		if lines is Array and i < lines.size():
			s = str(lines[i]).replace("\n", " ").replace("\t", " ").strip_escapes().strip_edges().left(LINE_MAX)
		out.append(s)
	return out


func _process(dt: float) -> void:
	_t -= dt
	if _t > 0.0:
		return
	_t = 0.5
	sync()


func sync() -> void:
	var center: Vector3 = session.player.position if session and session.player else Vector3.ZERO
	var seen := {}
	for e in world.all_block_entities(["sign"]):
		var p: Vector3i = e[0]
		if Vector2(p.x + 0.5 - center.x, p.z + 0.5 - center.z).length() > RANGE:
			continue
		var info := Registry.block(world.get_block_v(p))
		if not info.has("sign"):
			continue
		seen[p] = true
		var text := "\n".join(PackedStringArray(clean_lines(e[1].get("lines", []))))
		var l: Label3D = _labels.get(p)
		if l == null:
			l = _make_label()
			_labels[p] = l
		if l.text != text:
			l.text = text
		var sg: Dictionary = info["sign"]
		var at: Array = sg["at"]
		var face: Array = sg["face"]
		l.position = Vector3(p) + Vector3(float(at[0]), float(at[1]), float(at[2]))
		l.rotation = Vector3(0.0, atan2(float(face[0]), float(face[1])), 0.0)
	for p in _labels.keys():
		if not seen.has(p):
			_labels[p].queue_free()
			_labels.erase(p)


func _make_label() -> Label3D:
	var l := Label3D.new()
	l.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # the player's own words
	l.font_size = 32
	l.pixel_size = 0.003
	l.outline_size = 0
	l.modulate = TEXT_COLOR
	l.double_sided = false
	l.shaded = false
	l.alpha_cut = Label3D.ALPHA_CUT_DISCARD
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.line_spacing = -6.0
	l.visibility_range_end = 28.0
	l.visibility_range_end_margin = 2.0
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(l)
	return l


## Text drawn for the sign at p ("" when there is none), for tests.
func text_at(p: Vector3i) -> String:
	var l: Label3D = _labels.get(p)
	return l.text if l else ""


func label_at(p: Vector3i) -> Label3D:
	return _labels.get(p)


func count() -> int:
	return _labels.size()
