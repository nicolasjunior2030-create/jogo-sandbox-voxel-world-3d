class_name Inventory
extends RefCounted
## Slot container. A stack is {"id": String, "n": int, "d": int (damage)} or null.
## Player inventories use slots 0..8 as the hotbar and 9..35 as storage,
## plus 4 armour slots (helmet, chestplate, leggings, boots).

signal changed

const HOTBAR := 9
var slots: Array = []
var armor: Array = [null, null, null, null]
var selected := 0
var size := 36


func _init(n: int = 36) -> void:
	size = n
	slots.resize(n)


static func make(id: String, n: int = 1, dmg: int = 0) -> Dictionary:
	var s := {"id": id, "n": n}
	if dmg > 0:
		s["d"] = dmg
	return s


static func can_stack(a, b) -> bool:
	if a == null or b == null:
		return false
	if a["id"] != b["id"]:
		return false
	if int(a.get("d", 0)) != 0 or int(b.get("d", 0)) != 0:
		return false
	return Registry.max_stack(a["id"]) > 1


func get_slot(i: int):
	return slots[i] if i >= 0 and i < slots.size() else null


func set_slot(i: int, s) -> void:
	if s != null and int(s["n"]) <= 0:
		s = null
	slots[i] = s
	changed.emit()


func held():
	return slots[selected]


func held_id() -> String:
	var s = slots[selected]
	return s["id"] if s != null else ""


## Adds items, filling existing stacks first (hotbar first). Returns leftover count.
func add_item(id: String, n: int, dmg: int = 0) -> int:
	if n <= 0 or not Registry.has_item(id):
		return n
	var maxs := Registry.max_stack(id)
	if dmg == 0 and maxs > 1:
		for i in slots.size():
			var s = slots[i]
			if s != null and s["id"] == id and int(s.get("d", 0)) == 0 and int(s["n"]) < maxs:
				var take := mini(n, maxs - int(s["n"]))
				s["n"] = int(s["n"]) + take
				n -= take
				if n <= 0:
					changed.emit()
					return 0
	for i in slots.size():
		if slots[i] == null:
			var take := mini(n, maxs)
			slots[i] = make(id, take, dmg)
			n -= take
			if n <= 0:
				break
	changed.emit()
	return n


func add_stack(s: Dictionary) -> int:
	return add_item(s["id"], int(s["n"]), int(s.get("d", 0)))


func count(id_or_tag: String) -> int:
	var c := 0
	for s in slots:
		if s != null and Registry.tag_matches(id_or_tag, s["id"]):
			c += int(s["n"])
	return c


func has(id_or_tag: String, n: int = 1) -> bool:
	return count(id_or_tag) >= n


## Removes n items matching the id or #tag. Returns how many were removed.
func remove(id_or_tag: String, n: int) -> int:
	var removed := 0
	# prefer storage before the hotbar so the held item survives
	var order: Array = range(slots.size())
	order.reverse()
	for i in order:
		if removed >= n:
			break
		var s = slots[i]
		if s == null or not Registry.tag_matches(id_or_tag, s["id"]):
			continue
		var take := mini(n - removed, int(s["n"]))
		s["n"] = int(s["n"]) - take
		removed += take
		if int(s["n"]) <= 0:
			slots[i] = null
	changed.emit()
	return removed


func consume_held(n: int = 1) -> void:
	var s = slots[selected]
	if s == null:
		return
	s["n"] = int(s["n"]) - n
	if int(s["n"]) <= 0:
		slots[selected] = null
	changed.emit()


## Adds wear to the held tool; returns true when it broke.
func damage_held(amount: int = 1) -> bool:
	var s = slots[selected]
	if s == null:
		return false
	var it := Registry.item(s["id"])
	var maxd := int(it.get("durability", 0))
	if maxd <= 0:
		return false
	s["d"] = int(s.get("d", 0)) + amount
	if int(s["d"]) >= maxd:
		slots[selected] = null
		changed.emit()
		return true
	changed.emit()
	return false


func armor_points() -> int:
	var p := 0
	for a in armor:
		if a != null:
			p += int(Registry.item(a["id"]).get("armor", 0))
	return p


func damage_armor(amount: int) -> void:
	for i in 4:
		var a = armor[i]
		if a == null:
			continue
		var maxd := int(Registry.item(a["id"]).get("durability", 0))
		a["d"] = int(a.get("d", 0)) + amount
		if maxd > 0 and int(a["d"]) >= maxd:
			armor[i] = null
	changed.emit()


func is_empty() -> bool:
	for s in slots:
		if s != null:
			return false
	for a in armor:
		if a != null:
			return false
	return true


func clear() -> void:
	for i in slots.size():
		slots[i] = null
	armor = [null, null, null, null]
	changed.emit()


func all_stacks() -> Array:
	var out: Array = []
	for s in slots:
		if s != null:
			out.append(s)
	for a in armor:
		if a != null:
			out.append(a)
	return out


func serialize() -> Dictionary:
	return {"slots": slots.duplicate(true), "armor": armor.duplicate(true), "sel": selected}


func deserialize(d: Dictionary) -> void:
	var s: Array = d.get("slots", [])
	for i in slots.size():
		slots[i] = _clean(s[i]) if i < s.size() else null
	var a: Array = d.get("armor", [])
	for i in 4:
		armor[i] = _clean(a[i]) if i < a.size() else null
	selected = clampi(int(d.get("sel", 0)), 0, HOTBAR - 1)
	changed.emit()


static func _clean(s):
	if s == null or typeof(s) != TYPE_DICTIONARY or not s.has("id"):
		return null
	if not Registry.has_item(str(s["id"])):
		return null
	var out := {"id": str(s["id"]), "n": int(s.get("n", 1))}
	if int(s.get("d", 0)) > 0:
		out["d"] = int(s["d"])
	return out if out["n"] > 0 else null
