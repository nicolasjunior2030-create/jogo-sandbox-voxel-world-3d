class_name Progress
extends RefCounted
## Achievements / adventure objectives. The goals form a progression path
## (wood -> tools -> iron -> diamond -> dimensions -> bosses). In Adventure
## mode the next unfinished goal is shown on the HUD as the current objective.

signal completed(id: String, title: String)

const GOALS := [
	["mine_log", "Hora da Madeira", "Colete um tronco de árvore."],
	["craft_planks", "Carpintaria", "Fabrique tábuas."],
	["craft_table", "Oficina", "Fabrique uma bancada de trabalho."],
	["craft_pickaxe", "Primeira Picareta", "Fabrique uma picareta."],
	["mine_stone", "Idade da Pedra", "Minere pedra."],
	["craft_furnace", "Calor", "Fabrique uma fornalha."],
	["place_torch", "Luz na Escuridão", "Coloque uma tocha."],
	["eat", "Hora do Lanche", "Coma algum alimento."],
	["mine_iron", "Metalurgia", "Minere minério de ferro."],
	["smelt_iron", "Fundição", "Funda um lingote de ferro."],
	["craft_iron_pickaxe", "Ferramenta Melhor", "Fabrique uma picareta de ferro."],
	["kill_hostile", "Caçador de Monstros", "Derrote uma criatura hostil."],
	["sleep", "Bons Sonhos", "Durma em uma cama."],
	["find_village", "Civilização", "Encontre uma vila."],
	["trade", "Negociante", "Faça uma troca com um aldeão."],
	["tame", "Melhor Amigo", "Domestique um animal."],
	["breed", "Fazendeiro", "Faça dois animais se reproduzirem."],
	["mine_diamond", "Diamantes!", "Encontre um diamante."],
	["craft_ember_portal", "Portal de Brasa", "Fabrique um Portal de Brasa."],
	["enter_volcanic", "Terra do Fogo", "Entre na Dimensão Vulcânica."],
	["kill_magma_golem", "Coração de Magma", "Derrote o Golem de Magma (invoque-o no Altar de Brasa com 8 Fragmentos de Brasa)."],
	["craft_mystic_portal", "Além do Véu", "Fabrique um Portal Místico."],
	["enter_mystic", "Reino Místico", "Entre na Dimensão Mística."],
	["kill_void_warden", "Guardião Derrotado", "Derrote o Guardião do Vazio (Altar Místico + 3 Gemas Estelares)."],
]

var done: Dictionary = {}
var stats: Dictionary = {}


func complete(id: String) -> void:
	if done.has(id):
		return
	for g in GOALS:
		if g[0] == id:
			done[id] = Time.get_unix_time_from_system()
			completed.emit(id, g[1])
			return


func is_done(id: String) -> bool:
	return done.has(id)


func add_stat(key: String, v: int = 1) -> void:
	stats[key] = int(stats.get(key, 0)) + v


func current_objective() -> Array:
	for g in GOALS:
		if not done.has(g[0]):
			return g
	return []


func count_done() -> int:
	return done.size()


## Maps game events to goal ids.
func on_event(kind: String, what: String) -> void:
	match kind:
		"mine":
			add_stat("mined")
			if what.ends_with("_log"):
				complete("mine_log")
			elif what == "stone":
				complete("mine_stone")
			elif what == "iron_ore":
				complete("mine_iron")
			elif what == "diamond_ore":
				complete("mine_diamond")
		"craft":
			add_stat("crafted")
			if what.ends_with("_planks"):
				complete("craft_planks")
			elif what == "crafting_table":
				complete("craft_table")
			elif what.ends_with("_pickaxe"):
				complete("craft_pickaxe")
				if what == "iron_pickaxe":
					complete("craft_iron_pickaxe")
			elif what == "furnace":
				complete("craft_furnace")
			elif what == "ember_portal":
				complete("craft_ember_portal")
			elif what == "mystic_portal":
				complete("craft_mystic_portal")
		"smelt":
			if what == "iron_ingot":
				complete("smelt_iron")
		"place":
			add_stat("placed")
			if what == "torch":
				complete("place_torch")
		"kill":
			add_stat("kills")
			if what == "magma_golem":
				complete("kill_magma_golem")
			elif what == "void_warden":
				complete("kill_void_warden")
			complete("kill_hostile")
		"dimension":
			if what == Voxel.DIM_VOLCANIC:
				complete("enter_volcanic")
			elif what == Voxel.DIM_MYSTIC:
				complete("enter_mystic")
		_:
			complete(kind)


func serialize() -> Dictionary:
	return {"done": done.duplicate(), "stats": stats.duplicate()}


func deserialize(d: Dictionary) -> void:
	done = d.get("done", {}).duplicate()
	stats = d.get("stats", {}).duplicate()
