class_name Loot
## Loot tables for generated chests. Entries: [item, min, max, weight]

const TABLES := {
	"village_house": [["bread", 1, 4, 10], ["apple", 1, 3, 10], ["wheat", 2, 8, 8], ["wheat_seeds", 2, 6, 8], ["stick", 2, 6, 6],
		["coal", 1, 4, 6], ["torch", 2, 6, 6], ["emerald", 1, 2, 3], ["oak_sapling", 1, 3, 4], ["raw_fish", 1, 3, 4]],
	"smithy": [["iron_ingot", 1, 5, 10], ["bread", 1, 3, 8], ["apple", 1, 3, 6], ["iron_pickaxe", 1, 1, 4], ["iron_sword", 1, 1, 4],
		["iron_helmet", 1, 1, 3], ["iron_chestplate", 1, 1, 2], ["obsidian", 1, 4, 5], ["gold_ingot", 1, 3, 4], ["emerald", 1, 3, 3],
		["diamond", 1, 2, 1]],
	"ruins": [["coal", 2, 6, 10], ["iron_ingot", 1, 3, 8], ["gold_ingot", 1, 3, 5], ["bone", 2, 5, 8], ["string", 1, 4, 6],
		["rotten_flesh", 2, 5, 8], ["emerald", 1, 2, 4], ["golden_apple", 1, 1, 1], ["wheat_seeds", 2, 5, 5], ["xp_bottle", 1, 2, 2]],
	"tower": [["arrow", 4, 12, 10], ["bow", 1, 1, 5], ["bread", 1, 3, 8], ["iron_ingot", 1, 4, 7], ["gold_ingot", 1, 3, 5],
		["emerald", 1, 3, 4], ["xp_bottle", 1, 3, 3], ["diamond", 1, 1, 1], ["flint_and_steel", 1, 1, 2]],
	"temple": [["gold_ingot", 2, 7, 10], ["diamond", 1, 3, 4], ["emerald", 1, 4, 6], ["bone", 2, 6, 8], ["rotten_flesh", 2, 6, 8],
		["iron_ingot", 1, 5, 8], ["golden_apple", 1, 1, 2], ["xp_bottle", 1, 2, 3]],
	"jungle_temple": [["gold_ingot", 2, 7, 10], ["emerald", 1, 4, 8], ["diamond", 1, 3, 3], ["bone", 2, 6, 8],
		["melon_slice", 3, 8, 8], ["jungle_sapling", 1, 3, 6], ["vine", 2, 6, 5], ["iron_ingot", 1, 5, 6], ["arrow", 4, 12, 6],
		["bow", 1, 1, 2], ["golden_apple", 1, 1, 2], ["xp_bottle", 1, 3, 3]],
	"mineshaft": [["coal", 3, 8, 10], ["iron_ingot", 1, 5, 8], ["torch", 4, 12, 8], ["bread", 1, 3, 8], ["gold_ingot", 1, 3, 5],
		["oak_planks", 4, 12, 5], ["lumen_crystal", 1, 3, 3], ["iron_pickaxe", 1, 1, 2], ["diamond", 1, 2, 2], ["xp_bottle", 1, 2, 2],
		["melon_slice", 2, 6, 4]],
	"dungeon": [["bone", 2, 6, 10], ["string", 1, 4, 8], ["gunpowder", 1, 4, 8], ["iron_ingot", 1, 4, 8], ["gold_ingot", 1, 3, 5],
		["golden_apple", 1, 1, 2], ["diamond", 1, 2, 2], ["bucket", 1, 1, 4], ["xp_bottle", 1, 2, 3], ["wheat", 2, 6, 6], ["bread", 1, 3, 6]],
	"fortress": [["ember_shard", 1, 4, 10], ["magma_crystal", 1, 3, 8], ["gold_ingot", 2, 6, 8], ["obsidian", 2, 6, 6],
		["diamond", 1, 3, 4], ["golden_apple", 1, 1, 3], ["ember_sword", 1, 1, 1], ["xp_bottle", 1, 3, 4]],
	"spire": [["starlight_gem", 1, 3, 10], ["crystal_block", 2, 6, 8], ["golden_apple", 1, 2, 4], ["diamond", 1, 3, 6],
		["ember_pickaxe", 1, 1, 2], ["xp_bottle", 2, 4, 6], ["lumen_crystal", 2, 6, 6]],
}


static func roll(table: String, rng: RandomNumberGenerator, slots: int = 27) -> Array:
	var entries: Array = TABLES.get(table, [])
	var out: Array = []
	out.resize(slots)
	if entries.is_empty():
		return out
	var total := 0
	for e in entries:
		total += int(e[3])
	var n := rng.randi_range(3, 7)
	for k in n:
		var r := rng.randi_range(1, total)
		for e in entries:
			r -= int(e[3])
			if r <= 0:
				var item: String = e[0]
				if not Registry.has_item(item):
					break
				var cnt := mini(rng.randi_range(int(e[1]), int(e[2])), Registry.max_stack(item))
				var slot := rng.randi_range(0, slots - 1)
				var tries := 0
				while out[slot] != null and tries < slots:
					slot = (slot + 1) % slots
					tries += 1
				if out[slot] == null:
					out[slot] = {"id": item, "n": cnt}
				break
	return out
