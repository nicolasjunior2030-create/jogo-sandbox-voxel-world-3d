class_name Crafting
## Recipe-book crafting (mobile friendly): recipes are matched by ingredient
## counts (tags like "#planks" accepted) and gated by the crafting station.

const STATIONS := {"none": 0, "crafting_table": 1}


static func station_allows(recipe_station: String, station: String) -> bool:
	if recipe_station == "none":
		return true
	return recipe_station == station


static func recipes_for(station: String) -> Array:
	var out: Array = []
	for r in Registry.crafting:
		if station_allows(r["station"], station):
			out.append(r)
	return out


static func can_craft(r: Dictionary, inv: Inventory, times: int = 1) -> bool:
	for ing in r["ingredients"]:
		if inv.count(ing) < int(r["ingredients"][ing]) * times:
			return false
	return true


static func max_crafts(r: Dictionary, inv: Inventory) -> int:
	var m := 9999
	for ing in r["ingredients"]:
		m = mini(m, inv.count(ing) / int(r["ingredients"][ing]))
	return m


## Consumes ingredients and adds the result. Returns the number of items that
## did not fit (caller should drop them) or -1 when crafting is impossible.
static func craft(r: Dictionary, inv: Inventory, times: int = 1) -> int:
	if times <= 0 or not can_craft(r, inv, times):
		return -1
	for ing in r["ingredients"]:
		inv.remove(ing, int(r["ingredients"][ing]) * times)
	return inv.add_item(r["result"], int(r["count"]) * times)


static func missing_text(r: Dictionary, inv: Inventory) -> String:
	var parts: PackedStringArray = []
	for ing in r["ingredients"]:
		var need := int(r["ingredients"][ing])
		var have := inv.count(ing)
		var nm: String = ing
		if ing.begins_with("#"):
			nm = {"#planks": "Tábuas", "#logs": "Troncos", "#coal": "Carvão", "#wool": "Lã"}.get(ing, ing)
		else:
			nm = Registry.item_display(ing)
		parts.append("%s %d/%d" % [nm, mini(have, need), need])
	return ", ".join(parts)


static func ingredient_icon_id(ing: String) -> String:
	if ing.begins_with("#"):
		var t: Array = Registry.tags.get(ing.substr(1), [])
		return t[0] if t.size() > 0 else "stone"
	return ing
