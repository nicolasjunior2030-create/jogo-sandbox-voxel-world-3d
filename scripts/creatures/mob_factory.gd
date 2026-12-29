class_name MobFactory
## Mob type definitions (stats, behaviour flags, drops) and procedural
## box-model construction. Models are authored in "pixels" (1/16 block),
## facing -Z, with the origin at the feet.

const TYPES := {
	# ---------------------------------------------------------------- animals
	"cow": {"display": "Vaca", "hp": 10, "speed": 1.7, "w": 0.45, "h": 1.35, "ai": "passive", "model": "cow",
		"drops": [["raw_beef", 1, 3], ["leather", 0, 2]], "xp": [1, 3], "tempt": ["wheat"], "sound": "cow", "milk": true},
	"pig": {"display": "Porco", "hp": 10, "speed": 1.8, "w": 0.45, "h": 0.9, "ai": "passive", "model": "pig",
		"drops": [["raw_porkchop", 1, 3]], "xp": [1, 3], "tempt": ["wheat", "apple"], "sound": "pig"},
	"sheep": {"display": "Ovelha", "hp": 8, "speed": 1.7, "w": 0.45, "h": 1.3, "ai": "passive", "model": "sheep",
		"drops": [["raw_mutton", 1, 2]], "xp": [1, 3], "tempt": ["wheat"], "sound": "sheep", "shear": true},
	"chicken": {"display": "Galinha", "hp": 4, "speed": 1.6, "w": 0.2, "h": 0.7, "ai": "passive", "model": "chicken",
		"drops": [["raw_chicken", 1, 1], ["feather", 0, 2]], "xp": [1, 2], "tempt": ["wheat_seeds"], "sound": "chicken",
		"slow_fall": true, "eggs": true},
	"horse": {"display": "Cavalo", "hp": 22, "speed": 2.4, "w": 0.65, "h": 1.6, "ai": "passive", "model": "horse",
		"drops": [["leather", 0, 2]], "xp": [1, 3], "tempt": ["apple", "golden_apple", "wheat"], "sound": "horse", "rideable": true},
	"wolf": {"display": "Lobo", "hp": 8, "speed": 2.6, "w": 0.3, "h": 0.85, "ai": "neutral", "model": "wolf", "damage": 3.0,
		"drops": [], "xp": [1, 3], "tame": "bone", "tame_chance": 0.34, "breed": ["raw_beef", "cooked_beef", "raw_porkchop", "cooked_porkchop", "rotten_flesh"],
		"sound": "wolf", "pet": true},
	"cat": {"display": "Gato", "hp": 10, "speed": 2.4, "w": 0.3, "h": 0.7, "ai": "passive", "model": "cat", "skittish": true,
		"drops": [["string", 0, 1]], "xp": [1, 3], "tame": "raw_fish", "tame_chance": 0.34, "breed": ["raw_fish", "cooked_fish"],
		"sound": "cat", "pet": true},
	"rabbit": {"display": "Coelho", "hp": 3, "speed": 2.8, "w": 0.2, "h": 0.5, "ai": "passive", "model": "rabbit", "skittish": true,
		"drops": [["raw_rabbit", 0, 1]], "xp": [1, 2], "tempt": ["sweet_berries"], "sound": "rabbit", "hop": true},
	# ---------------------------------------------------------------- npc
	"villager": {"display": "Aldeão", "hp": 20, "speed": 1.5, "w": 0.3, "h": 1.9, "ai": "villager", "model": "villager",
		"drops": [], "xp": [0, 0], "sound": "villager"},
	# ---------------------------------------------------------------- hostile (overworld)
	"zombie": {"display": "Morto-Errante", "hp": 20, "speed": 2.2, "w": 0.3, "h": 1.9, "ai": "hostile", "model": "zombie",
		"damage": 3.0, "drops": [["rotten_flesh", 0, 2], ["iron_ingot", 0, 1, 0.03]], "xp": [5, 5], "burns": true, "sound": "zombie"},
	"skeleton": {"display": "Esqueleto Arqueiro", "hp": 20, "speed": 2.2, "w": 0.3, "h": 1.95, "ai": "hostile", "model": "skeleton",
		"damage": 3.0, "ranged": "arrow", "drops": [["bone", 0, 2], ["arrow", 0, 2]], "xp": [5, 5], "burns": true, "sound": "skeleton"},
	"spider": {"display": "Aranha Tecelã", "hp": 16, "speed": 2.9, "w": 0.65, "h": 0.9, "ai": "hostile", "model": "spider",
		"damage": 2.0, "climbs": true, "day_neutral": true, "drops": [["string", 0, 2], ["spider_eye", 0, 1, 0.33]], "xp": [5, 5],
		"sound": "spider", "leap": true},
	"cave_crawler": {"display": "Rastejante das Profundezas", "hp": 14, "speed": 2.6, "w": 0.4, "h": 0.8, "ai": "hostile",
		"model": "crawler", "damage": 3.0, "poison": 5.0, "drops": [["gunpowder", 0, 2], ["coal", 0, 1], ["lumen_crystal", 0, 1, 0.06]],
		"xp": [6, 6], "sound": "crawler"},
	"night_wraith": {"display": "Espectro Noturno", "hp": 14, "speed": 4.5, "w": 0.45, "h": 0.6, "ai": "hostile", "model": "wraith",
		"damage": 3.0, "flies": true, "swoop": true, "burns": true, "drops": [["feather", 0, 2], ["void_essence", 0, 1, 0.08]],
		"xp": [6, 6], "sound": "wraith"},
	# ---------------------------------------------------------------- volcanic
	"ember_imp": {"display": "Diabrete de Brasa", "hp": 12, "speed": 2.6, "w": 0.3, "h": 1.1, "ai": "hostile", "model": "imp",
		"damage": 2.0, "flies": true, "ranged": "fireball", "fire_immune": true,
		"drops": [["ember_shard", 0, 1], ["magma_crystal", 0, 1, 0.15]], "xp": [8, 8], "sound": "imp", "glow": 0.9},
	"ash_walker": {"display": "Andarilho de Cinzas", "hp": 24, "speed": 2.3, "w": 0.35, "h": 2.1, "ai": "hostile", "model": "ash_walker",
		"damage": 5.0, "fire_immune": true, "ignites": true, "drops": [["ember_shard", 0, 2], ["coal", 0, 2]], "xp": [8, 8], "sound": "ash"},
	# ---------------------------------------------------------------- mystic
	"wisp": {"display": "Fogo-Fátuo", "hp": 10, "speed": 1.8, "w": 0.25, "h": 0.5, "ai": "neutral", "model": "wisp", "damage": 2.0,
		"flies": true, "drops": [["void_essence", 0, 1], ["starlight_gem", 0, 1, 0.1]], "xp": [4, 4], "sound": "wisp", "glow": 1.0},
	"void_stalker": {"display": "Espreitador do Vazio", "hp": 30, "speed": 3.0, "w": 0.35, "h": 2.6, "ai": "hostile", "model": "stalker",
		"damage": 5.0, "teleports": true, "drops": [["void_essence", 0, 2]], "xp": [10, 10], "sound": "stalker"},
	# ---------------------------------------------------------------- bosses
	"magma_golem": {"display": "Golem de Magma", "hp": 220, "speed": 1.7, "w": 0.9, "h": 3.4, "ai": "boss", "model": "golem",
		"damage": 9.0, "fire_immune": true, "drops": [["magma_crystal", 4, 8], ["ember_shard", 8, 16], ["diamond", 2, 4]],
		"xp": [200, 200], "sound": "golem", "boss": true},
	"void_warden": {"display": "Guardião do Vazio", "hp": 260, "speed": 3.0, "w": 0.7, "h": 3.0, "ai": "boss", "model": "warden",
		"damage": 7.0, "flies": true, "teleports": true, "drops": [["starlight_gem", 3, 6], ["void_essence", 6, 12], ["emerald", 4, 8]],
		"xp": [300, 300], "sound": "warden", "boss": true, "glow": 0.8},
}

const HORSE_COLORS := [Color(0.55, 0.35, 0.2), Color(0.25, 0.18, 0.12), Color(0.85, 0.82, 0.76), Color(0.5, 0.5, 0.52), Color(0.7, 0.5, 0.3)]
const CAT_COLORS := [Color(0.92, 0.6, 0.25), Color(0.25, 0.25, 0.28), Color(0.9, 0.88, 0.85), Color(0.55, 0.5, 0.45)]
const WOOL_COLORS := {"white": Color(0.93, 0.93, 0.9), "black": Color(0.15, 0.15, 0.17), "red": Color(0.75, 0.2, 0.2),
	"blue": Color(0.25, 0.35, 0.75), "yellow": Color(0.9, 0.8, 0.25), "green": Color(0.3, 0.6, 0.25)}
const PROFESSION_COLORS := {"farmer": Color(0.55, 0.42, 0.25), "blacksmith": Color(0.25, 0.25, 0.28), "librarian": Color(0.85, 0.85, 0.8),
	"fisherman": Color(0.3, 0.45, 0.7), "cleric": Color(0.5, 0.3, 0.6), "butcher": Color(0.8, 0.75, 0.7)}

static var _mesh_cache: Dictionary = {}


static func create(type: String) -> Mob:
	if not TYPES.has(type):
		Log.warn("unknown mob type " + type)
		return null
	var m: Mob
	match TYPES[type]["ai"]:
		"villager":
			m = Villager.new()
		"boss":
			m = Boss.new()
		_:
			m = Mob.new()
	m.configure(type, TYPES[type])
	return m


## The creature's name in the current language.
static func display_name(type: String) -> String:
	return Lang.t(source_name(type))


## The name as written in the game (Portuguese): what goes into messages
## that other players translate for themselves.
static func source_name(type: String) -> String:
	return TYPES.get(type, {}).get("display", type)


# ------------------------------------------------------------------ model building
## Returns an Array of part dictionaries:
## {name, size, pivot, off, col, details: [[size, off, col], ...], rot}
static func model_parts(model: String, variant: Dictionary) -> Array:
	var P: Array = []
	match model:
		"cow":
			var brown := Color(0.36, 0.23, 0.15)
			var white := Color(0.92, 0.9, 0.86)
			_p(P, "body", Vector3(12, 10, 18), Vector3(0, 17, 0), Vector3.ZERO, brown,
				[[Vector3(6, 6, 0.5), Vector3(2, 1, -9.1), white], [Vector3(12.2, 5, 6), Vector3(0, 2, 3), white], [Vector3(4, 2, 3), Vector3(0, -5.5, 4), Color(0.95, 0.7, 0.7)]])
			_quad_legs(P, Vector3(4, 12, 4), 4.0, 7.0, 12.0, brown.darkened(0.15))
			_p(P, "head", Vector3(8, 8, 6), Vector3(0, 20, -9), Vector3(0, 0, -3), brown,
				[[Vector3(6, 3, 1), Vector3(0, -2.5, -6.5), Color(0.9, 0.75, 0.7)], [Vector3(1, 3, 1), Vector3(4.5, 4, -2), Color(0.85, 0.82, 0.7)],
				[Vector3(1, 3, 1), Vector3(-4.5, 4, -2), Color(0.85, 0.82, 0.7)], [Vector3(1.2, 1.2, 0.4), Vector3(2.2, 1, -6.1), Color(0.05, 0.05, 0.05)],
				[Vector3(1.2, 1.2, 0.4), Vector3(-2.2, 1, -6.1), Color(0.05, 0.05, 0.05)]])
			_p(P, "tail", Vector3(1, 8, 1), Vector3(0, 21, 9), Vector3(0, -4, 0.5), brown)
		"pig":
			var pink := Color(0.95, 0.66, 0.64)
			_p(P, "body", Vector3(10, 8, 16), Vector3(0, 10, 0), Vector3.ZERO, pink)
			_quad_legs(P, Vector3(4, 6, 4), 3.0, 5.0, 6.0, pink.darkened(0.08))
			_p(P, "head", Vector3(8, 8, 8), Vector3(0, 12, -8), Vector3(0, 0, -4), pink,
				[[Vector3(4, 3, 1), Vector3(0, -1, -8.5), Color(0.88, 0.5, 0.5)], [Vector3(1.2, 1.2, 0.4), Vector3(2.2, 1.5, -8.1), Color(0.05, 0.05, 0.05)],
				[Vector3(1.2, 1.2, 0.4), Vector3(-2.2, 1.5, -8.1), Color(0.05, 0.05, 0.05)]])
		"sheep":
			var skin := Color(0.85, 0.78, 0.7)
			var wool: Color = WOOL_COLORS.get(variant.get("wool", "white"), WOOL_COLORS["white"])
			_p(P, "body", Vector3(8, 8, 14), Vector3(0, 16, 0), Vector3.ZERO, skin)
			_p(P, "wool", Vector3(12, 10, 16), Vector3(0, 16, 0), Vector3(0, 0.5, 0), wool)
			_quad_legs(P, Vector3(4, 12, 4), 3.0, 5.0, 12.0, skin)
			_p(P, "head", Vector3(6, 6, 8), Vector3(0, 19, -7), Vector3(0, 0, -3), Color(0.3, 0.26, 0.22),
				[[Vector3(7, 3, 6), Vector3(0, 3, -2), wool], [Vector3(1.2, 1.2, 0.4), Vector3(1.8, 0.5, -7.1), Color(0.95, 0.95, 0.9)],
				[Vector3(1.2, 1.2, 0.4), Vector3(-1.8, 0.5, -7.1), Color(0.95, 0.95, 0.9)]])
		"chicken":
			var white := Color(0.95, 0.95, 0.92)
			var yellow := Color(0.95, 0.7, 0.2)
			_p(P, "body", Vector3(6, 6, 8), Vector3(0, 8, 0), Vector3.ZERO, white)
			_p(P, "leg_l", Vector3(1, 5, 1), Vector3(1.5, 5, 0.5), Vector3(0, -2.5, 0), yellow, [[Vector3(3, 0.6, 3), Vector3(0, -4.7, -0.8), yellow]])
			_p(P, "leg_r", Vector3(1, 5, 1), Vector3(-1.5, 5, 0.5), Vector3(0, -2.5, 0), yellow, [[Vector3(3, 0.6, 3), Vector3(0, -4.7, -0.8), yellow]])
			_p(P, "wing_l", Vector3(1, 4, 6), Vector3(3.5, 10, 0), Vector3(0, -2, 0), white.darkened(0.05))
			_p(P, "wing_r", Vector3(1, 4, 6), Vector3(-3.5, 10, 0), Vector3(0, -2, 0), white.darkened(0.05))
			_p(P, "head", Vector3(4, 6, 3), Vector3(0, 10, -3.5), Vector3(0, 2, -1.5), white,
				[[Vector3(4, 2, 2), Vector3(0, 2, -4), Color(0.95, 0.6, 0.15)], [Vector3(2, 2, 1), Vector3(0, 0.3, -3.5), Color(0.85, 0.15, 0.15)],
				[Vector3(0.8, 0.8, 0.3), Vector3(1.3, 3.5, -3.1), Color(0.05, 0.05, 0.05)], [Vector3(0.8, 0.8, 0.3), Vector3(-1.3, 3.5, -3.1), Color(0.05, 0.05, 0.05)]])
		"horse":
			var c: Color = variant.get("color", HORSE_COLORS[0])
			var mane := c.darkened(0.55)
			_p(P, "body", Vector3(10, 10, 22), Vector3(0, 19, 0), Vector3.ZERO, c)
			_quad_legs(P, Vector3(4, 14, 4), 3.5, 8.0, 14.0, c.darkened(0.1), [[Vector3(4.4, 2, 4.4), Vector3(0, -13, 0), mane]])
			_p(P, "head", Vector3(6, 6, 11), Vector3(0, 22, -10), Vector3(0, 9, -5), c,
				[[Vector3(5, 10, 6), Vector3(0, 3, -1), c], [Vector3(2, 12, 3), Vector3(0, 5, 1.5), mane], [Vector3(1.5, 3, 1), Vector3(2, 13, -1), c],
				[Vector3(1.5, 3, 1), Vector3(-2, 13, -1), c], [Vector3(1, 1, 0.4), Vector3(3.1, 10, -7), Color(0.05, 0.05, 0.05)],
				[Vector3(1, 1, 0.4), Vector3(-3.1, 10, -7), Color(0.05, 0.05, 0.05)]])
			_p(P, "tail", Vector3(3, 12, 3), Vector3(0, 23, 11), Vector3(0, -6, 1), mane)
			if variant.get("saddle", false):
				_p(P, "saddle", Vector3(10.5, 2, 9), Vector3(0, 24.2, -1), Vector3.ZERO, Color(0.4, 0.22, 0.1))
		"wolf":
			var g := Color(0.78, 0.76, 0.74)
			_p(P, "body", Vector3(6, 6, 14), Vector3(0, 10, 0), Vector3.ZERO, g, [[Vector3(8, 7, 6), Vector3(0, 0.5, -4), g.lightened(0.1)]])
			_quad_legs(P, Vector3(2, 8, 2), 2.0, 5.5, 8.0, g)
			_p(P, "head", Vector3(6, 6, 5), Vector3(0, 12, -7), Vector3(0, 0, -2.5), g,
				[[Vector3(3, 3, 4), Vector3(0, -1.5, -6.5), g.lightened(0.15)], [Vector3(1, 1, 0.6), Vector3(0, -0.5, -8.6), Color(0.1, 0.1, 0.1)],
				[Vector3(2, 2, 1), Vector3(2, 4, -1), g], [Vector3(2, 2, 1), Vector3(-2, 4, -1), g],
				[Vector3(1, 1, 0.4), Vector3(1.6, 1, -5.1), Color(0.1, 0.1, 0.1)], [Vector3(1, 1, 0.4), Vector3(-1.6, 1, -5.1), Color(0.1, 0.1, 0.1)]])
			_p(P, "tail", Vector3(2, 8, 2), Vector3(0, 12, 7), Vector3(0, -4, 0), g)
			_p(P, "collar", Vector3(6.6, 1.5, 6.6), Vector3(0, 12, -6.5), Vector3(0, -2.5, 0), Color(0.85, 0.12, 0.12))
		"cat":
			var c: Color = variant.get("color", CAT_COLORS[0])
			_p(P, "body", Vector3(4, 5, 14), Vector3(0, 7.5, 0), Vector3.ZERO, c,
				[[Vector3(4.2, 1, 1.5), Vector3(0, 2.2, -3), c.darkened(0.25)], [Vector3(4.2, 1, 1.5), Vector3(0, 2.2, 1), c.darkened(0.25)],
				[Vector3(4.2, 1, 1.5), Vector3(0, 2.2, 5), c.darkened(0.25)]])
			_quad_legs(P, Vector3(2, 6, 2), 1.0, 5.0, 6.0, c)
			_p(P, "head", Vector3(5, 4, 5), Vector3(0, 9, -7), Vector3(0, 0.5, -2.5), c,
				[[Vector3(1, 1.5, 2), Vector3(1.5, 3.2, -1.5), c], [Vector3(1, 1.5, 2), Vector3(-1.5, 3.2, -1.5), c],
				[Vector3(3, 2, 1), Vector3(0, -0.5, -5.2), c.lightened(0.3)], [Vector3(1, 1, 0.4), Vector3(1.3, 1.2, -5.1), Color(0.2, 0.7, 0.2)],
				[Vector3(1, 1, 0.4), Vector3(-1.3, 1.2, -5.1), Color(0.2, 0.7, 0.2)]])
			_p(P, "tail", Vector3(1, 9, 1), Vector3(0, 9, 7), Vector3(0, -4.5, 0), c)
		"rabbit":
			var c := Color(0.62, 0.47, 0.32) if not variant.get("snow", false) else Color(0.92, 0.92, 0.9)
			_p(P, "body", Vector3(5, 5, 7), Vector3(0, 4.5, 0), Vector3.ZERO, c, [[Vector3(2, 2, 2), Vector3(0, 1, 4), Color(0.95, 0.95, 0.95)]])
			_quad_legs(P, Vector3(2, 2.5, 3), 1.5, 2.5, 2.5, c.darkened(0.1))
			_p(P, "head", Vector3(4, 4, 4), Vector3(0, 6, -3.5), Vector3(0, 1, -2), c,
				[[Vector3(1, 5, 1.5), Vector3(1, 5.5, -1), c], [Vector3(1, 5, 1.5), Vector3(-1, 5.5, -1), c], [Vector3(1, 1, 0.4), Vector3(0, 0.3, -4.1), Color(0.9, 0.6, 0.6)],
				[Vector3(0.8, 0.8, 0.4), Vector3(1.3, 1.6, -4.1), Color(0.05, 0.05, 0.05)], [Vector3(0.8, 0.8, 0.4), Vector3(-1.3, 1.6, -4.1), Color(0.05, 0.05, 0.05)]])
		"villager":
			var robe: Color = PROFESSION_COLORS.get(variant.get("profession", "farmer"), PROFESSION_COLORS["farmer"])
			var skin := Color(0.78, 0.6, 0.47)
			_p(P, "leg_l", Vector3(4, 12, 4), Vector3(2, 12, 0), Vector3(0, -6, 0), Color(0.3, 0.25, 0.2))
			_p(P, "leg_r", Vector3(4, 12, 4), Vector3(-2, 12, 0), Vector3(0, -6, 0), Color(0.3, 0.25, 0.2))
			_p(P, "body", Vector3(8, 12, 6), Vector3(0, 18, 0), Vector3.ZERO, robe, [[Vector3(8.4, 8, 6.4), Vector3(0, -8, 0), robe.darkened(0.1)]])
			_p(P, "arms", Vector3(12, 4, 4), Vector3(0, 21, -3), Vector3(0, 0, -1), robe.darkened(0.08),
				[[Vector3(4, 4, 4.2), Vector3(0, 0, -1.1), skin]])
			var hd := [[Vector3(2, 4, 2), Vector3(0, 1, -5), skin.darkened(0.08)], [Vector3(1.5, 1.2, 0.4), Vector3(2, 5, -4.1), Color(0.15, 0.4, 0.15)],
				[Vector3(1.5, 1.2, 0.4), Vector3(-2, 5, -4.1), Color(0.15, 0.4, 0.15)], [Vector3(6, 1, 0.4), Vector3(0, 6.5, -4.1), Color(0.3, 0.2, 0.15)]]
			match variant.get("profession", "farmer"):
				"farmer":
					hd.append([Vector3(12, 1, 12), Vector3(0, 9.5, 0), Color(0.85, 0.75, 0.4)])
					hd.append([Vector3(8.4, 2, 8.4), Vector3(0, 10.5, 0), Color(0.85, 0.75, 0.4)])
				"librarian":
					hd.append([Vector3(8.6, 3, 8.6), Vector3(0, 9, 0), Color(0.75, 0.15, 0.15)])
				"cleric":
					hd.append([Vector3(8.6, 2, 8.6), Vector3(0, 9.5, 0), Color(0.85, 0.75, 0.25)])
				"fisherman":
					hd.append([Vector3(9, 2, 9), Vector3(0, 9.5, 0), Color(0.75, 0.65, 0.35)])
				"blacksmith":
					hd.append([Vector3(9, 1.5, 3), Vector3(0, 6, -4), Color(0.2, 0.2, 0.22)])
			_p(P, "head", Vector3(8, 10, 8), Vector3(0, 24, 0), Vector3(0, 5, 0), skin, hd)
		"player":
			var shirt: Color = variant.get("shirt", Color(0.25, 0.5, 0.8))
			var skin := Color(0.86, 0.66, 0.52)
			var hair: Color = variant.get("hair", Color(0.3, 0.2, 0.12))
			_biped(P, skin, shirt, Color(0.2, 0.25, 0.45), [[Vector3(1.6, 1.2, 0.4), Vector3(1.8, 4, -4.1), Color(0.2, 0.3, 0.7)],
				[Vector3(1.6, 1.2, 0.4), Vector3(-1.8, 4, -4.1), Color(0.2, 0.3, 0.7)], [Vector3(8.4, 2.5, 8.4), Vector3(0, 7.3, 0), hair],
				[Vector3(8.4, 5, 2), Vector3(0, 5, 3.3), hair], [Vector3(3, 0.8, 0.4), Vector3(0, 1.8, -4.1), Color(0.6, 0.35, 0.3)]], 4.0)
			for part in P:
				if part["name"] == "arm_l" or part["name"] == "arm_r":
					part["details"].append([Vector3(4.4, 4, 4.4), Vector3(0, -0.5, 0), shirt])
		"zombie":
			var skin := Color(0.38, 0.55, 0.36)
			var cloth := Color(0.33, 0.3, 0.26)
			_biped(P, skin, cloth, Color(0.25, 0.25, 0.32), [[Vector3(1.8, 1.2, 0.4), Vector3(1.8, 4.5, -4.1), Color(0.95, 0.85, 0.2)],
				[Vector3(1.8, 1.2, 0.4), Vector3(-1.8, 4.5, -4.1), Color(0.95, 0.85, 0.2)], [Vector3(4, 1, 0.4), Vector3(0, 1.5, -4.1), Color(0.15, 0.2, 0.12)],
				[Vector3(8.4, 2, 8.4), Vector3(0, 7.5, 0), Color(0.2, 0.25, 0.15)]], 4.0)
		"skeleton":
			var bone := Color(0.86, 0.85, 0.8)
			_biped(P, bone, Color(0.75, 0.74, 0.7), bone, [[Vector3(2, 2, 0.4), Vector3(1.8, 4, -4.1), Color(0.08, 0.08, 0.08)],
				[Vector3(2, 2, 0.4), Vector3(-1.8, 4, -4.1), Color(0.08, 0.08, 0.08)], [Vector3(5, 1, 0.4), Vector3(0, 1.3, -4.1), Color(0.2, 0.2, 0.2)],
				[Vector3(9, 3, 9), Vector3(0, 7.5, 0.5), Color(0.25, 0.22, 0.28)]], 2.0)
			# quiver + bow
			for part in P:
				if part["name"] == "body":
					part["details"].append([Vector3(3, 10, 2), Vector3(1.5, 1, 3), Color(0.45, 0.3, 0.15)])
				if part["name"] == "arm_r":
					part["details"].append([Vector3(1, 14, 1), Vector3(0, -10, -1.5), Color(0.5, 0.35, 0.2)])
		"ash_walker":
			var ash := Color(0.2, 0.18, 0.18)
			var glow := Color(1.0, 0.45, 0.1)
			_biped(P, ash, ash.lightened(0.05), ash, [[Vector3(2, 1.2, 0.4), Vector3(1.8, 4.5, -4.1), glow], [Vector3(2, 1.2, 0.4), Vector3(-1.8, 4.5, -4.1), glow],
				[Vector3(1, 4, 0.4), Vector3(-2.5, 1, -4.1), glow.darkened(0.2)]], 4.0, 1.12)
			for part in P:
				if part["name"] == "body":
					part["details"].append([Vector3(1, 8, 4.4), Vector3(1.5, 0, 0), glow.darkened(0.15)])
					part["details"].append([Vector3(5, 1, 4.4), Vector3(-1, 3, 0), glow.darkened(0.25)])
		"stalker":
			var dark := Color(0.09, 0.05, 0.14)
			var eye := Color(0.8, 0.4, 1.0)
			_p(P, "leg_l", Vector3(2, 20, 2), Vector3(1.5, 20, 0), Vector3(0, -10, 0), dark)
			_p(P, "leg_r", Vector3(2, 20, 2), Vector3(-1.5, 20, 0), Vector3(0, -10, 0), dark)
			_p(P, "body", Vector3(6, 14, 3), Vector3(0, 27, 0), Vector3.ZERO, dark)
			_p(P, "arm_l", Vector3(2, 20, 2), Vector3(4, 33, 0), Vector3(0, -9, 0), dark)
			_p(P, "arm_r", Vector3(2, 20, 2), Vector3(-4, 33, 0), Vector3(0, -9, 0), dark)
			_p(P, "head", Vector3(8, 8, 8), Vector3(0, 34, 0), Vector3(0, 4, 0), dark,
				[[Vector3(3, 1, 0.4), Vector3(2, 4, -4.1), eye], [Vector3(3, 1, 0.4), Vector3(-2, 4, -4.1), eye]])
		"spider":
			var c := Color(0.25, 0.2, 0.18)
			_p(P, "body", Vector3(10, 8, 12), Vector3(0, 7, 3), Vector3(0, 1, 3), c, [[Vector3(6, 2, 6), Vector3(0, 5, 3), c.darkened(0.3)]])
			_p(P, "head", Vector3(8, 6, 6), Vector3(0, 7, -3), Vector3(0, 0, -3), c.darkened(0.1),
				[[Vector3(1.2, 1.2, 0.4), Vector3(2.5, 1, -6.1), Color(0.95, 0.15, 0.1)], [Vector3(1.2, 1.2, 0.4), Vector3(-2.5, 1, -6.1), Color(0.95, 0.15, 0.1)],
				[Vector3(1, 1, 0.4), Vector3(1, 2.3, -6.1), Color(0.95, 0.15, 0.1)], [Vector3(1, 1, 0.4), Vector3(-1, 2.3, -6.1), Color(0.95, 0.15, 0.1)]])
			for i in 8:
				var side := 1.0 if i % 2 == 0 else -1.0
				var zz := -2.5 + float(i / 2) * 1.8
				_p(P, "leg_s%d" % i, Vector3(14, 1.6, 1.6), Vector3(side * 3.5, 7, zz), Vector3(side * 7, 0, 0), c.darkened(0.15))
		"crawler":
			var c := Color(0.55, 0.6, 0.66)
			var lum := Color(0.3, 0.95, 0.9)
			_p(P, "body", Vector3(8, 6, 16), Vector3(0, 5, 0), Vector3.ZERO, c,
				[[Vector3(8.4, 1, 1), Vector3(0, 1.5, -4), c.darkened(0.3)], [Vector3(8.4, 1, 1), Vector3(0, 1.5, 0), c.darkened(0.3)],
				[Vector3(8.4, 1, 1), Vector3(0, 1.5, 4), c.darkened(0.3)], [Vector3(1.5, 1.5, 1.5), Vector3(2.5, 3.2, -2), lum],
				[Vector3(1.5, 1.5, 1.5), Vector3(-2.5, 3.2, 2), lum], [Vector3(1.5, 1.5, 1.5), Vector3(1, 3.2, 5), lum]])
			_p(P, "head", Vector3(7, 5, 5), Vector3(0, 5, -8), Vector3(0, 0, -2.5), c.darkened(0.1),
				[[Vector3(1, 1, 4), Vector3(2.5, -2, -6), Color(0.3, 0.3, 0.3)], [Vector3(1, 1, 4), Vector3(-2.5, -2, -6), Color(0.3, 0.3, 0.3)],
				[Vector3(1.5, 1, 0.4), Vector3(2, 1, -5.1), lum], [Vector3(1.5, 1, 0.4), Vector3(-2, 1, -5.1), lum]])
			for i in 6:
				var side := 1.0 if i % 2 == 0 else -1.0
				_p(P, "leg_s%d" % i, Vector3(6, 1.5, 1.5), Vector3(side * 4, 4, -5 + float(i / 2) * 5), Vector3(side * 3, -1.5, 0), c.darkened(0.2))
		"wraith":
			var c := Color(0.17, 0.2, 0.36)
			_p(P, "body", Vector3(8, 4, 14), Vector3(0, 5, 0), Vector3.ZERO, c,
				[[Vector3(4, 2, 6), Vector3(0, 0, 9), c.darkened(0.2)], [Vector3(2, 1, 4), Vector3(0, 0, 13), c.darkened(0.3)]])
			_p(P, "head", Vector3(7, 4, 6), Vector3(0, 5, -7), Vector3(0, 0, -3), c.lightened(0.05),
				[[Vector3(2, 1, 0.4), Vector3(2, 0.5, -6.1), Color(0.7, 1.0, 0.85)], [Vector3(2, 1, 0.4), Vector3(-2, 0.5, -6.1), Color(0.7, 1.0, 0.85)]])
			_p(P, "wing_l", Vector3(16, 1, 10), Vector3(4, 6, -1), Vector3(8, 0, 0), c.lightened(0.1))
			_p(P, "wing_r", Vector3(16, 1, 10), Vector3(-4, 6, -1), Vector3(-8, 0, 0), c.lightened(0.1))
		"imp":
			var red := Color(0.78, 0.2, 0.1)
			var eye := Color(1.0, 0.9, 0.2)
			_p(P, "leg_l", Vector3(3, 6, 3), Vector3(1.5, 6, 0), Vector3(0, -3, 0), red.darkened(0.3))
			_p(P, "leg_r", Vector3(3, 6, 3), Vector3(-1.5, 6, 0), Vector3(0, -3, 0), red.darkened(0.3))
			_p(P, "body", Vector3(6, 7, 4), Vector3(0, 9.5, 0), Vector3.ZERO, red)
			_p(P, "arm_l", Vector3(2, 7, 2), Vector3(4, 12.5, 0), Vector3(0, -3, 0), red)
			_p(P, "arm_r", Vector3(2, 7, 2), Vector3(-4, 12.5, 0), Vector3(0, -3, 0), red)
			_p(P, "head", Vector3(6, 6, 6), Vector3(0, 13, 0), Vector3(0, 3, 0), red.lightened(0.05),
				[[Vector3(1.5, 1, 0.4), Vector3(1.5, 3.5, -3.1), eye], [Vector3(1.5, 1, 0.4), Vector3(-1.5, 3.5, -3.1), eye],
				[Vector3(1, 3, 1), Vector3(2.5, 7, 0), Color(0.2, 0.15, 0.12)], [Vector3(1, 3, 1), Vector3(-2.5, 7, 0), Color(0.2, 0.15, 0.12)]])
			_p(P, "wing_l", Vector3(8, 6, 1), Vector3(2, 12, 2), Vector3(4, 0, 0), red.darkened(0.45))
			_p(P, "wing_r", Vector3(8, 6, 1), Vector3(-2, 12, 2), Vector3(-4, 0, 0), red.darkened(0.45))
		"wisp":
			var core := Color(0.75, 0.95, 1.0)
			_p(P, "body", Vector3(4, 4, 4), Vector3(0, 4, 0), Vector3.ZERO, core, [[Vector3(2, 2, 6), Vector3(0, 0, 0), core.lightened(0.3)]])
			for i in 3:
				_p(P, "orb%d" % i, Vector3(2, 2, 2), Vector3(0, 4, 0), Vector3(5, 0, 0), Color(0.6, 0.5, 1.0).lerp(core, float(i) / 3.0))
		"golem":
			var rock := Color(0.2, 0.17, 0.16)
			var lava := Color(1.0, 0.4, 0.05)
			_p(P, "leg_l", Vector3(10, 16, 10), Vector3(6, 16, 0), Vector3(0, -8, 0), rock, [[Vector3(10.4, 2, 2), Vector3(0, -6, -4.3), lava]])
			_p(P, "leg_r", Vector3(10, 16, 10), Vector3(-6, 16, 0), Vector3(0, -8, 0), rock, [[Vector3(10.4, 2, 2), Vector3(0, -10, -4.3), lava]])
			_p(P, "body", Vector3(26, 20, 14), Vector3(0, 26, 0), Vector3.ZERO, rock,
				[[Vector3(2, 14, 14.4), Vector3(4, 0, 0), lava], [Vector3(14, 2, 14.4), Vector3(-2, 4, 0), lava], [Vector3(6, 6, 1), Vector3(0, 2, -7.2), lava.lightened(0.2)]])
			_p(P, "arm_l", Vector3(8, 26, 8), Vector3(17, 34, 0), Vector3(0, -12, 0), rock, [[Vector3(8.4, 3, 8.4), Vector3(0, -22, 0), lava]])
			_p(P, "arm_r", Vector3(8, 26, 8), Vector3(-17, 34, 0), Vector3(0, -12, 0), rock, [[Vector3(8.4, 3, 8.4), Vector3(0, -22, 0), lava]])
			_p(P, "head", Vector3(12, 12, 12), Vector3(0, 36, -2), Vector3(0, 5, 0), rock,
				[[Vector3(3, 2, 0.5), Vector3(3, 6, -6.2), lava.lightened(0.3)], [Vector3(3, 2, 0.5), Vector3(-3, 6, -6.2), lava.lightened(0.3)],
				[Vector3(8, 1.5, 0.5), Vector3(0, 1.5, -6.2), lava]])
		"warden":
			var robe := Color(0.12, 0.06, 0.2)
			var crystal := Color(0.4, 0.95, 1.0)
			_p(P, "body", Vector3(14, 24, 10), Vector3(0, 26, 0), Vector3.ZERO, robe,
				[[Vector3(10, 10, 8), Vector3(0, -16, 0), robe.darkened(0.2)], [Vector3(6, 6, 6), Vector3(0, -23, 0), robe.darkened(0.35)],
				[Vector3(4, 4, 1), Vector3(0, 4, -5.3), crystal]])
			_p(P, "arm_l", Vector3(5, 20, 5), Vector3(10, 36, 0), Vector3(0, -9, 0), robe.lightened(0.05), [[Vector3(5.4, 4, 5.4), Vector3(0, -18, 0), crystal.darkened(0.2)]])
			_p(P, "arm_r", Vector3(5, 20, 5), Vector3(-10, 36, 0), Vector3(0, -9, 0), robe.lightened(0.05), [[Vector3(5.4, 4, 5.4), Vector3(0, -18, 0), crystal.darkened(0.2)]])
			_p(P, "head", Vector3(10, 10, 10), Vector3(0, 38, 0), Vector3(0, 5, 0), Color(0.06, 0.03, 0.1),
				[[Vector3(3, 1.5, 0.5), Vector3(2.5, 5, -5.2), crystal], [Vector3(3, 1.5, 0.5), Vector3(-2.5, 5, -5.2), crystal],
				[Vector3(2, 6, 2), Vector3(0, 12, 0), crystal], [Vector3(2, 4, 2), Vector3(4, 11, 0), crystal], [Vector3(2, 4, 2), Vector3(-4, 11, 0), crystal]])
			for i in 3:
				_p(P, "orb%d" % i, Vector3(3, 3, 3), Vector3(0, 30, 0), Vector3(14, 0, 0), crystal)
	return P


static func _p(P: Array, name: String, size: Vector3, pivot: Vector3, off: Vector3, col: Color, details: Array = []) -> void:
	P.append({"name": name, "size": size, "pivot": pivot, "off": off, "col": col, "details": details.duplicate()})


static func _quad_legs(P: Array, size: Vector3, x: float, z: float, top: float, col: Color, details: Array = []) -> void:
	_p(P, "leg_fl", size, Vector3(x, top, -z), Vector3(0, -size.y / 2, 0), col, details)
	_p(P, "leg_fr", size, Vector3(-x, top, -z), Vector3(0, -size.y / 2, 0), col, details)
	_p(P, "leg_bl", size, Vector3(x, top, z), Vector3(0, -size.y / 2, 0), col, details)
	_p(P, "leg_br", size, Vector3(-x, top, z), Vector3(0, -size.y / 2, 0), col, details)


static func _biped(P: Array, skin: Color, cloth: Color, legs: Color, head_details: Array, arm_w: float, s: float = 1.0) -> void:
	var lw := 4.0 if arm_w >= 4.0 else 2.0
	_p(P, "leg_l", Vector3(lw, 12, lw) * s, Vector3(2, 12, 0) * s, Vector3(0, -6, 0) * s, legs)
	_p(P, "leg_r", Vector3(lw, 12, lw) * s, Vector3(-2, 12, 0) * s, Vector3(0, -6, 0) * s, legs)
	_p(P, "body", Vector3(8, 12, 4) * s, Vector3(0, 18, 0) * s, Vector3.ZERO, cloth)
	_p(P, "arm_l", Vector3(arm_w, 12, arm_w) * s, Vector3(4 + arm_w / 2, 22, 0) * s, Vector3(0, -4, 0) * s, skin)
	_p(P, "arm_r", Vector3(arm_w, 12, arm_w) * s, Vector3(-4 - arm_w / 2, 22, 0) * s, Vector3(0, -4, 0) * s, skin)
	var hd: Array = []
	for d in head_details:
		hd.append([d[0] * s, d[1] * s, d[2]])
	_p(P, "head", Vector3(8, 8, 8) * s, Vector3(0, 24, 0) * s, Vector3(0, 4, 0) * s, skin, hd)


## Builds the node hierarchy. Returns {"root": Node3D, "parts": {name: Node3D}}
static func build(model: String, variant: Dictionary, mat: Material) -> Dictionary:
	var root := Node3D.new()
	root.name = "Model"
	var parts := {}
	var key_base := model + str(variant.hash())
	for p in model_parts(model, variant):
		var pivot := Node3D.new()
		pivot.name = p["name"]
		pivot.position = p["pivot"] / 16.0
		var mi := MeshInstance3D.new()
		var key: String = key_base + p["name"]
		if not _mesh_cache.has(key):
			_mesh_cache[key] = _part_mesh(p)
		mi.mesh = _mesh_cache[key]
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pivot.add_child(mi)
		root.add_child(pivot)
		parts[p["name"]] = pivot
	return {"root": root, "parts": parts}


static func _part_mesh(p: Dictionary) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	_box(st, p["size"] / 16.0, p["off"] / 16.0, p["col"])
	for d in p["details"]:
		_box(st, (d[0] as Vector3) / 16.0, (d[1] as Vector3) / 16.0, d[2])
	return st.commit()


static func _box(st: SurfaceTool, size: Vector3, center: Vector3, col: Color) -> void:
	var h := size / 2.0
	var c := center
	var faces := [
		[Vector3(1, 0, 0), [Vector3(h.x, h.y, h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z)], 0.8],
		[Vector3(-1, 0, 0), [Vector3(-h.x, h.y, -h.z), Vector3(-h.x, h.y, h.z), Vector3(-h.x, -h.y, h.z), Vector3(-h.x, -h.y, -h.z)], 0.8],
		[Vector3(0, 1, 0), [Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z)], 1.0],
		[Vector3(0, -1, 0), [Vector3(-h.x, -h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(h.x, -h.y, -h.z), Vector3(-h.x, -h.y, -h.z)], 0.55],
		[Vector3(0, 0, 1), [Vector3(-h.x, h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, -h.y, h.z), Vector3(-h.x, -h.y, h.z)], 0.7],
		[Vector3(0, 0, -1), [Vector3(h.x, h.y, -h.z), Vector3(-h.x, h.y, -h.z), Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z)], 0.9],
	]
	for f in faces:
		var vs: Array = f[1]
		var shade := float(f[2])
		for i in [0, 1, 2, 0, 2, 3]:
			st.set_color(Color(col.r * shade, col.g * shade, col.b * shade))
			st.set_normal(f[0])
			st.add_vertex(c + (vs[i] as Vector3))
