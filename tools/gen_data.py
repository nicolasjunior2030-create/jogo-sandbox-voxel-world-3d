#!/usr/bin/env python3
"""
Generates the data-driven definition files of Voxel World 3D:
  resources/blocks/blocks.json
  resources/items/items.json
  resources/recipes/recipes.json   (crafting, smelting, fuels, trades)
Block IDs are STABLE (saved worlds store block ids). Never renumber an
existing block: only append new ids.
"""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

blocks = []


def B(id_, name, display, tex, **kw):
    d = {"id": id_, "name": name, "display": display}
    if isinstance(tex, str):
        d["tex"] = {"all": tex}
    else:
        d["tex"] = tex
    d.update(kw)
    blocks.append(d)


def cube(top, side=None, bottom=None, front=None):
    t = {"top": top, "side": side or top, "bottom": bottom or top}
    if front:
        t["front"] = front
    return t


STONE_SND = "stone"
B(0, "air", "Ar", "stone", render="none", solid=False, opaque=False, hardness=0, item=False)
B(1, "grass", "Grama", cube("grass_top", "grass_side", "dirt"), hardness=0.6, tool="shovel", drops="dirt", sound="grass",
  tint="grass_top")
B(2, "dirt", "Terra", "dirt", hardness=0.5, tool="shovel", sound="dirt")
B(3, "stone", "Pedra", "stone", hardness=1.5, tool="pickaxe", tool_level=0, drops="cobblestone", sound=STONE_SND)
B(4, "cobblestone", "Pedregulho", "cobblestone", hardness=2.0, tool="pickaxe", tool_level=0, sound=STONE_SND)
B(5, "sand", "Areia", "sand", hardness=0.5, tool="shovel", falling=True, sound="sand")
B(6, "gravel", "Cascalho", "gravel", hardness=0.6, tool="shovel", falling=True, sound="gravel",
  drops=[{"item": "gravel", "chance": 0.9}, {"item": "flint", "chance": 0.1}])
B(7, "oak_log", "Tronco de Carvalho", cube("oak_log_top", "oak_log_side"), hardness=2.0, tool="axe", sound="wood", fuel=15)
B(8, "oak_leaves", "Folhas de Carvalho", "oak_leaves", render="cutout", opaque=False, hardness=0.2, tool="shears",
  sound="grass", tint="all", sky_block=False,
  drops=[{"item": "oak_sapling", "chance": 0.06}, {"item": "apple", "chance": 0.02}, {"item": "stick", "chance": 0.03}])
B(9, "oak_planks", "Tábuas de Carvalho", "oak_planks", hardness=2.0, tool="axe", sound="wood", fuel=15)
B(10, "water", "Água", "water", render="liquid", solid=False, opaque=False, hardness=-1, liquid="water", level=8,
  item=False, replaceable=True, sky_block=False)
for i in range(7):
    lvl = 7 - i
    B(11 + i, f"water_flow_{lvl}", "Água corrente", "water", render="liquid", solid=False, opaque=False, hardness=-1,
      liquid="water", level=lvl, item=False, replaceable=True, sky_block=False)
B(18, "lava", "Lava", "lava", render="liquid", solid=False, opaque=False, hardness=-1, liquid="lava", level=4, light=15,
  item=False, replaceable=True, damage=4, sky_block=False)
for i in range(3):
    lvl = 3 - i
    B(19 + i, f"lava_flow_{lvl}", "Lava corrente", "lava", render="liquid", solid=False, opaque=False, hardness=-1,
      liquid="lava", level=lvl, light=13, item=False, replaceable=True, damage=4, sky_block=False)
B(22, "coal_ore", "Minério de Carvão", "coal_ore", hardness=3.0, tool="pickaxe", tool_level=0, drops="coal", xp=1, sound=STONE_SND)
B(23, "iron_ore", "Minério de Ferro", "iron_ore", hardness=3.0, tool="pickaxe", tool_level=1, sound=STONE_SND)
B(24, "gold_ore", "Minério de Ouro", "gold_ore", hardness=3.0, tool="pickaxe", tool_level=2, sound=STONE_SND)
B(25, "diamond_ore", "Minério de Diamante", "diamond_ore", hardness=3.0, tool="pickaxe", tool_level=2, drops="diamond", xp=5,
  sound=STONE_SND)
B(26, "emerald_ore", "Minério de Esmeralda", "emerald_ore", hardness=3.0, tool="pickaxe", tool_level=2, drops="emerald",
  xp=5, sound=STONE_SND)
B(27, "ice", "Gelo", "ice", render="translucent", opaque=False, hardness=0.5, tool="pickaxe", drops="", slippery=True,
  sound="glass", sky_block=False)
B(28, "snow", "Bloco de Neve", "snow", hardness=0.2, tool="shovel", sound="snow")
B(29, "snowy_grass", "Grama com Neve", cube("snow", "grass_snow_side", "dirt"), hardness=0.6, tool="shovel", drops="dirt",
  sound="snow")
B(30, "glass", "Vidro", "glass", render="cutout", opaque=False, hardness=0.3, drops="", sound="glass", cull_same=True,
  sky_block=False)
B(31, "bricks", "Tijolos", "bricks", hardness=2.0, tool="pickaxe", tool_level=0, sound=STONE_SND)
B(32, "stone_bricks", "Tijolos de Pedra", "stone_bricks", hardness=1.5, tool="pickaxe", tool_level=0, sound=STONE_SND)
B(33, "mossy_cobblestone", "Pedregulho Musgoso", "mossy_cobblestone", hardness=2.0, tool="pickaxe", tool_level=0,
  sound=STONE_SND)
B(34, "sandstone", "Arenito", cube("sandstone_top", "sandstone_side"), hardness=0.8, tool="pickaxe", tool_level=0,
  sound=STONE_SND)
B(35, "clay", "Argila", "clay", hardness=0.6, tool="shovel", drops=[{"item": "clay_ball", "count": 4}], sound="dirt")
B(36, "bedrock", "Rocha Matriz", "bedrock", hardness=-1, sound=STONE_SND)
B(37, "birch_log", "Tronco de Bétula", cube("birch_log_top", "birch_log_side"), hardness=2.0, tool="axe", sound="wood", fuel=15)
B(38, "birch_leaves", "Folhas de Bétula", "birch_leaves", render="cutout", opaque=False, hardness=0.2, tool="shears",
  sound="grass", tint="all", sky_block=False,
  drops=[{"item": "oak_sapling", "chance": 0.05}, {"item": "stick", "chance": 0.03}])
B(39, "birch_planks", "Tábuas de Bétula", "birch_planks", hardness=2.0, tool="axe", sound="wood", fuel=15)
B(40, "spruce_log", "Tronco de Pinheiro", cube("spruce_log_top", "spruce_log_side"), hardness=2.0, tool="axe", sound="wood",
  fuel=15)
B(41, "spruce_leaves", "Folhas de Pinheiro", "spruce_leaves", render="cutout", opaque=False, hardness=0.2, tool="shears",
  sound="grass", tint="all", sky_block=False,
  drops=[{"item": "oak_sapling", "chance": 0.05}, {"item": "stick", "chance": 0.03}])
B(42, "spruce_planks", "Tábuas de Pinheiro", "spruce_planks", hardness=2.0, tool="axe", sound="wood", fuel=15)
B(43, "cactus", "Cacto", cube("cactus_top", "cactus_side"), render="box", boxes=[[1, 0, 1, 15, 16, 15]], opaque=False,
  hardness=0.4, damage=1, sound="cloth", sky_block=True)
B(44, "tall_grass", "Grama Alta", "tall_grass", render="cross", solid=False, opaque=False, hardness=0, replaceable=True,
  tint="all", drops=[{"item": "wheat_seeds", "chance": 0.15}], sound="grass", sky_block=False)
B(45, "flower_red", "Papoula", "flower_red", render="cross", solid=False, opaque=False, hardness=0, sound="grass",
  sky_block=False)
B(46, "flower_yellow", "Dente-de-leão", "flower_yellow", render="cross", solid=False, opaque=False, hardness=0, sound="grass",
  sky_block=False)
B(47, "flower_blue", "Flor Azul", "flower_blue", render="cross", solid=False, opaque=False, hardness=0, sound="grass",
  sky_block=False)
B(48, "dead_bush", "Arbusto Seco", "dead_bush", render="cross", solid=False, opaque=False, hardness=0, replaceable=True,
  drops=[{"item": "stick", "count": [0, 2]}], sound="grass", sky_block=False)
B(49, "oak_sapling", "Muda", "oak_sapling", render="cross", solid=False, opaque=False, hardness=0, sound="grass",
  sky_block=False, sapling=True)
B(50, "crafting_table", "Bancada de Trabalho", cube("crafting_table_top", "crafting_table_side", "oak_planks",
                                                    "crafting_table_front"),
  hardness=2.5, tool="axe", interact="crafting_table", sound="wood", fuel=15)
B(51, "furnace", "Fornalha", cube("furnace_top", "furnace_side", "furnace_top", "furnace_front"), hardness=3.5,
  tool="pickaxe", tool_level=0, interact="furnace", sound=STONE_SND)
B(52, "furnace_lit", "Fornalha Acesa", cube("furnace_top", "furnace_side", "furnace_top", "furnace_front_lit"),
  hardness=3.5, tool="pickaxe", tool_level=0, interact="furnace", light=13, drops="furnace", item=False, sound=STONE_SND)
B(53, "chest", "Baú", cube("chest_top", "chest_side", "chest_top", "chest_front"), render="box",
  boxes=[[1, 0, 1, 15, 14, 15]], opaque=False, hardness=2.5, tool="axe", interact="chest", sound="wood", sky_block=True)
B(54, "torch", "Tocha", "torch", render="torch", solid=False, opaque=False, hardness=0, light=14, sound="wood",
  sky_block=False, needs_support=True)
B(55, "bookshelf", "Estante", cube("oak_planks", "bookshelf"), hardness=1.5, tool="axe", sound="wood",
  drops=[{"item": "leather", "count": 1}])
for i, c in enumerate(["white", "red", "blue", "yellow", "green", "black"]):
    pt = {"white": "Branca", "red": "Vermelha", "blue": "Azul", "yellow": "Amarela", "green": "Verde", "black": "Preta"}[c]
    B(56 + i, f"wool_{c}", f"Lã {pt}", f"wool_{c}", hardness=0.8, tool="shears", sound="cloth", wool=True)
B(62, "farmland", "Terra Arada", cube("farmland", "dirt", "dirt"), render="box", boxes=[[0, 0, 0, 16, 15, 16]], opaque=False,
  hardness=0.6, tool="shovel", drops="dirt", sound="dirt", sky_block=True)
for i in range(4):
    drops = [{"item": "wheat_seeds", "count": 1}] if i < 3 else [{"item": "wheat", "count": 1},
                                                                  {"item": "wheat_seeds", "count": [1, 3]}]
    B(63 + i, f"wheat_{i}", "Trigo", f"wheat_{i}", render="cross", solid=False, opaque=False, hardness=0, item=False,
      drops=drops, crop=i, sound="grass", sky_block=False, needs_support=True)
B(67, "pumpkin", "Abóbora", cube("pumpkin_top", "pumpkin_side", "pumpkin_top", "pumpkin_face"), hardness=1.0, tool="axe",
  sound="wood")
B(68, "lumen_crystal", "Cristal de Lúmen", "lumen_crystal", hardness=0.3, light=15, sound="glass",
  drops=[{"item": "lumen_crystal", "count": 1}])
B(69, "obsidian", "Obsidiana", "obsidian", hardness=50, tool="pickaxe", tool_level=3, sound=STONE_SND)
# doors: 70..77  (axis x/z, closed/open, lower/upper)
door_boxes = {
    ("x", "closed"): [[0, 0, 13, 16, 16, 16]],
    ("x", "open"): [[0, 0, 0, 3, 16, 16]],
    ("z", "closed"): [[0, 0, 0, 3, 16, 16]],
    ("z", "open"): [[0, 0, 0, 16, 16, 3]],
}
did = 70
for axis in ("x", "z"):
    for st in ("closed", "open"):
        for half in ("lower", "upper"):
            tx = {"all": "oak_planks", "door": "door_oak_bottom" if half == "lower" else "door_oak_top"}
            B(did, f"door_{axis}_{st}_{half}", "Porta", tx, render="box", boxes=door_boxes[(axis, st)], opaque=False,
              hardness=3.0, tool="axe", interact="door", door={"axis": axis, "open": st == "open", "half": half},
              drops="oak_door" if half == "lower" else "", item=False, sound="wood", sky_block=False)
            did += 1
B(78, "fence", "Cerca", "oak_planks", render="fence", boxes=[[6, 0, 6, 10, 16, 10]], opaque=False, hardness=2.0, tool="axe",
  sound="wood", fence=True, collision_height=24, sky_block=False, fuel=15)
lad = {"n": [[0, 0, 0, 16, 16, 2]], "e": [[14, 0, 0, 16, 16, 16]], "s": [[0, 0, 14, 16, 16, 16]], "w": [[0, 0, 0, 2, 16, 16]]}
# where the wall that holds a ladder or a vine is (the block breaks when it goes)
WALL = {"n": [0, 0, -1], "e": [1, 0, 0], "s": [0, 0, 1], "w": [-1, 0, 0]}
for i, f_ in enumerate("nesw"):
    B(79 + i, f"ladder_{f_}", "Escada de Mão", "ladder", render="box", boxes=lad[f_], opaque=False, hardness=0.4, tool="axe",
      climbable=True, drops="ladder", item=False, sound="wood", sky_block=False, two_sided=True, attach=WALL[f_])
# stairs: facing = direction of the tall back half
st_boxes = {
    "n": [[0, 0, 0, 16, 8, 16], [0, 8, 0, 16, 16, 8]],
    "e": [[0, 0, 0, 16, 8, 16], [8, 8, 0, 16, 16, 16]],
    "s": [[0, 0, 0, 16, 8, 16], [0, 8, 8, 16, 16, 16]],
    "w": [[0, 0, 0, 16, 8, 16], [0, 8, 0, 8, 16, 16]],
}
for i, f_ in enumerate("nesw"):
    B(83 + i, f"oak_stairs_{f_}", "Escada de Carvalho", "oak_planks", render="box", boxes=st_boxes[f_], opaque=False,
      hardness=2.0, tool="axe", drops="oak_stairs", item=False, sound="wood", sky_block=True)
for i, f_ in enumerate("nesw"):
    B(87 + i, f"cobblestone_stairs_{f_}", "Escada de Pedregulho", "cobblestone", render="box", boxes=st_boxes[f_],
      opaque=False, hardness=2.0, tool="pickaxe", tool_level=0, drops="cobblestone_stairs", item=False, sound=STONE_SND,
      sky_block=True)
B(91, "stone_slab", "Laje de Pedra", "stone_bricks", render="box", boxes=[[0, 0, 0, 16, 8, 16]], opaque=False, hardness=2.0,
  tool="pickaxe", tool_level=0, sound=STONE_SND, sky_block=True)
B(92, "oak_slab", "Laje de Carvalho", "oak_planks", render="box", boxes=[[0, 0, 0, 16, 8, 16]], opaque=False, hardness=2.0,
  tool="axe", sound="wood", sky_block=True, fuel=7)
B(93, "bed", "Cama", cube("bed_top", "bed_side", "oak_planks"), render="box", boxes=[[0, 0, 0, 16, 9, 16]], opaque=False,
  hardness=0.2, interact="bed", sound="cloth", sky_block=False)
B(94, "mushroom_red", "Cogumelo Vermelho", "mushroom_red", render="cross", solid=False, opaque=False, hardness=0,
  sound="grass", light=1, sky_block=False)
B(95, "mushroom_brown", "Cogumelo Marrom", "mushroom_brown", render="cross", solid=False, opaque=False, hardness=0,
  sound="grass", light=1, sky_block=False)
B(96, "cobweb", "Teia", "cobweb", render="cross", solid=False, opaque=False, hardness=4.0, tool="sword",
  drops=[{"item": "string", "count": 1}], slow=0.25, sound="cloth", sky_block=False)
for i, (n, d) in enumerate([("iron_block", "Bloco de Ferro"), ("gold_block", "Bloco de Ouro"),
                            ("diamond_block", "Bloco de Diamante"), ("emerald_block", "Bloco de Esmeralda"),
                            ("coal_block", "Bloco de Carvão")]):
    B(97 + i, n, d, n, hardness=5.0, tool="pickaxe", tool_level=1, sound="metal" if n != "coal_block" else STONE_SND,
      fuel=800 if n == "coal_block" else 0)
B(102, "mud", "Lama", "mud", hardness=0.5, tool="shovel", sound="dirt", slow=0.7)
B(103, "path", "Caminho", cube("path_top", "dirt", "dirt"), render="box", boxes=[[0, 0, 0, 16, 15, 16]], opaque=False,
  hardness=0.6, tool="shovel", drops="dirt", sound="grass", sky_block=True)
B(104, "hay_bale", "Fardo de Feno", cube("hay_top", "hay_side"), hardness=0.5, sound="grass", fuel=40)
B(105, "ashstone", "Pedra de Cinzas", "ashstone", hardness=0.6, tool="pickaxe", tool_level=0, sound=STONE_SND)
B(106, "basalt", "Basalto", cube("basalt_top", "basalt_side"), hardness=1.5, tool="pickaxe", tool_level=0, sound=STONE_SND)
B(107, "magma", "Bloco de Magma", "magma", hardness=0.8, tool="pickaxe", tool_level=0, light=6, damage=1, sound=STONE_SND)
B(108, "ember_ore", "Minério de Brasa", "ember_ore", hardness=3.0, tool="pickaxe", tool_level=2, drops="ember_shard", xp=4,
  sound=STONE_SND, light=5)
B(109, "scorched_sand", "Areia Queimada", "scorched_sand", hardness=0.5, tool="shovel", sound="sand", slow=0.6)
B(110, "void_stone", "Pedra do Vazio", "void_stone", hardness=2.0, tool="pickaxe", tool_level=0, sound=STONE_SND)
B(111, "mystic_grass", "Grama Mística", cube("mystic_grass_top", "mystic_grass_side", "void_stone"), hardness=0.6,
  tool="shovel", drops="void_stone", sound="grass")
B(112, "mystic_log", "Tronco Místico", cube("mystic_log_top", "mystic_log_side"), hardness=2.0, tool="axe", sound="wood",
  fuel=15)
B(113, "mystic_leaves", "Folhas Místicas", "mystic_leaves", render="cutout", opaque=False, hardness=0.2, tool="shears",
  sound="grass", light=4, sky_block=False, drops=[{"item": "sweet_berries", "chance": 0.08}])
B(114, "crystal_block", "Bloco de Cristal", "crystal_block", render="translucent", opaque=False, hardness=1.0,
  tool="pickaxe", tool_level=0, light=10, sound="glass", sky_block=False)
B(115, "starlight_ore", "Minério Estelar", "starlight_ore", hardness=4.0, tool="pickaxe", tool_level=3,
  drops="starlight_gem", xp=8, sound=STONE_SND, light=7)
B(116, "mystic_planks", "Tábuas Místicas", "mystic_planks", hardness=2.0, tool="axe", sound="wood", fuel=15)
B(117, "ember_portal", "Portal de Brasa", "ember_portal", render="translucent", solid=False, opaque=False, hardness=5.0,
  tool="pickaxe", light=11, portal="volcanic", sound="glass", sky_block=False)
B(118, "mystic_portal", "Portal Místico", "mystic_portal", render="translucent", solid=False, opaque=False, hardness=5.0,
  tool="pickaxe", light=11, portal="mystic", sound="glass", sky_block=False)
B(119, "portal_frame", "Moldura de Portal", "portal_frame", hardness=-1, sound=STONE_SND, item=False, light=3)
B(120, "ember_altar", "Altar de Brasa", cube("magma", "portal_frame"), hardness=-1, interact="altar", altar="magma_golem",
  light=9, sound=STONE_SND, item=False)
B(121, "mystic_altar", "Altar Místico", cube("crystal_block", "portal_frame"), hardness=-1, interact="altar",
  altar="void_warden", light=9, sound=STONE_SND, item=False)

B(122, "spawner", "Gerador de Monstros", "spawner", render="cutout", opaque=False, hardness=5.0, tool="pickaxe",
  tool_level=0, drops="", sound="metal", item=False, sky_block=False)
# jungle
B(123, "jungle_log", "Tronco da Selva", cube("jungle_log_top", "jungle_log_side"), hardness=2.0, tool="axe", sound="wood",
  fuel=15)
B(124, "jungle_leaves", "Folhas da Selva", "jungle_leaves", render="cutout", opaque=False, hardness=0.2, tool="shears",
  sound="grass", tint="all", sky_block=False,
  drops=[{"item": "jungle_sapling", "chance": 0.04}, {"item": "stick", "chance": 0.03}])
B(125, "jungle_planks", "Tábuas da Selva", "jungle_planks", hardness=2.0, tool="axe", sound="wood", fuel=15)
B(126, "jungle_sapling", "Muda da Selva", "jungle_sapling", render="cross", solid=False, opaque=False, hardness=0,
  sound="grass", sky_block=False, sapling=True, tree="jungle")
vine_boxes = {"n": [[0, 0, 0, 16, 16, 1]], "e": [[15, 0, 0, 16, 16, 16]], "s": [[0, 0, 15, 16, 16, 16]],
              "w": [[0, 0, 0, 1, 16, 16]]}
for i, f_ in enumerate("nesw"):
    B(127 + i, f"vine_{f_}", "Cipó", "vine", render="box", boxes=vine_boxes[f_], solid=False, opaque=False, hardness=0.2,
      tool="shears", climbable=True, replaceable=True, tint="all", drops="", shear_drop="vine", item=False,
      sound="grass", sky_block=False, two_sided=True, attach=WALL[f_], hangs=True)
B(131, "melon", "Melancia", cube("melon_top", "melon_side"), hardness=1.0, tool="axe", sound="wood",
  drops=[{"item": "melon_slice", "count": [3, 7]}])
B(132, "mossy_stone_bricks", "Tijolos de Pedra Musgosos", "mossy_stone_bricks", hardness=1.5, tool="pickaxe",
  tool_level=0, sound=STONE_SND)
B(133, "cracked_stone_bricks", "Tijolos de Pedra Rachados", "cracked_stone_bricks", hardness=1.5, tool="pickaxe",
  tool_level=0, sound=STONE_SND)
# signs, named after the side their text faces (s = +z, n = -z, e = +x, w = -x).
# "sign" tells the text renderer where the text goes: face normal and centre in block units.
SIGN_KW = dict(render="box", solid=False, opaque=False, hardness=1.0, tool="axe", drops="sign", item=False, sound="wood",
               sky_block=False, interact="sign", fuel=10)
POST = [7, 0, 7, 9, 8, 9]
for i, (f_, n_, board, at) in enumerate([
        ("s", [0, 1], [1, 8, 7, 15, 16, 9], [0.5, 0.75, 9 / 16 + 0.004]),
        ("n", [0, -1], [1, 8, 7, 15, 16, 9], [0.5, 0.75, 7 / 16 - 0.004]),
        ("e", [1, 0], [7, 8, 1, 9, 16, 15], [9 / 16 + 0.004, 0.75, 0.5]),
        ("w", [-1, 0], [7, 8, 1, 9, 16, 15], [7 / 16 - 0.004, 0.75, 0.5])]):
    B(134 + i, f"sign_{f_}", "Placa", "sign", boxes=[POST, board], needs_support=True,
      sign={"face": n_, "at": at}, **SIGN_KW)
for i, (f_, n_, board, at, wall) in enumerate([
        ("s", [0, 1], [1, 4, 0, 15, 12, 2], [0.5, 0.5, 2 / 16 + 0.004], [0, 0, -1]),
        ("n", [0, -1], [1, 4, 14, 15, 12, 16], [0.5, 0.5, 14 / 16 - 0.004], [0, 0, 1]),
        ("e", [1, 0], [0, 4, 1, 2, 12, 15], [2 / 16 + 0.004, 0.5, 0.5], [-1, 0, 0]),
        ("w", [-1, 0], [14, 4, 1, 16, 12, 15], [14 / 16 - 0.004, 0.5, 0.5], [1, 0, 0])]):
    B(138 + i, f"wall_sign_{f_}", "Placa", "sign", boxes=[board], attach=wall,
      sign={"face": n_, "at": at}, **SIGN_KW)

# icon specs for the texture tool
icon_specs = {}
for b in blocks:
    if b.get("item", True) is False and b["name"] not in ("water", "lava"):
        continue
    if b["name"] == "air":
        continue
    tex = b["tex"]
    r = b.get("render", "cube")
    if r in ("cross", "torch"):
        icon_specs[b["name"]] = {"kind": "sprite", "tex": tex["all"], "tint": "grass" if b.get("tint") == "all" else ""}
        continue
    if r == "liquid":
        continue
    top = tex.get("top", tex.get("all"))
    side = tex.get("side", tex.get("all"))
    front = tex.get("front", side)
    spec = {"kind": "slab" if b["name"].endswith("_slab") else "cube", "top": top, "side": side, "front": front}
    if b.get("tint") == "grass_top":
        spec["tint_top"] = "grass"
    if b.get("tint") == "all":
        spec["tint_all"] = "leaf"
    icon_specs[b["name"]] = spec
# placeable items whose icon reuses textures
icon_specs["ladder"] = {"kind": "sprite", "tex": "ladder"}
icon_specs["oak_door"] = {"kind": "sprite", "tex": "door_oak_top"}
icon_specs["oak_stairs"] = {"kind": "cube", "top": "oak_planks", "side": "oak_planks"}
icon_specs["cobblestone_stairs"] = {"kind": "cube", "top": "cobblestone", "side": "cobblestone"}
icon_specs["lumen_crystal"] = {"kind": "cube", "top": "lumen_crystal", "side": "lumen_crystal"}
icon_specs["vine"] = {"kind": "sprite", "tex": "vine", "tint": "grass"}

# ------------------------------------------------------------------ items
items = []


def I(name, display, **kw):
    d = {"name": name, "display": display}
    d.update(kw)
    items.append(d)


TIERS = [("wooden", "Madeira", 0, 2.0, 59, "#planks"), ("stone", "Pedra", 1, 4.0, 131, "cobblestone"),
         ("iron", "Ferro", 2, 6.0, 250, "iron_ingot"), ("golden", "Ouro", 0, 12.0, 32, "gold_ingot"),
         ("diamond", "Diamante", 3, 8.0, 1561, "diamond"), ("ember", "Brasa", 4, 10.0, 2031, "ember_shard")]
TOOL_PT = {"pickaxe": "Picareta", "axe": "Machado", "shovel": "Pá", "sword": "Espada", "hoe": "Enxada"}
TOOL_DMG = {"pickaxe": 2, "axe": 3, "shovel": 1.5, "sword": 4, "hoe": 1}
for t, pt, lvl, spd, dur, mat in TIERS:
    for tt in ("pickaxe", "axe", "shovel", "sword", "hoe"):
        I(f"{t}_{tt}", f"{TOOL_PT[tt]} de {pt}", stack=1, tool=tt, tool_level=lvl, speed=spd, durability=dur,
          damage=TOOL_DMG[tt] + lvl * (1.0 if tt == "sword" else 0.5) + (1 if t == "ember" else 0),
          fuel=10 if t == "wooden" else 0)
ARMOR = [("leather", "Couro", 1, 80), ("iron", "Ferro", 2, 240), ("golden", "Ouro", 2, 110), ("diamond", "Diamante", 3, 530)]
ARM_PT = {"helmet": "Capacete", "chestplate": "Peitoral", "leggings": "Calças", "boots": "Botas"}
ARM_PTS = {"helmet": 1, "chestplate": 3, "leggings": 2, "boots": 1}
ARM_SLOT = {"helmet": 0, "chestplate": 1, "leggings": 2, "boots": 3}
for t, pt, mult, dur in ARMOR:
    for a in ("helmet", "chestplate", "leggings", "boots"):
        I(f"{t}_{a}", f"{ARM_PT[a]} de {pt}", stack=1, armor=ARM_PTS[a] * mult, armor_slot=ARM_SLOT[a], durability=dur)

FOOD = [("apple", "Maçã", 4, 2.4), ("golden_apple", "Maçã Dourada", 4, 9.6), ("bread", "Pão", 5, 6.0),
        ("raw_beef", "Carne Crua", 3, 1.8), ("cooked_beef", "Bife", 8, 12.8), ("raw_porkchop", "Costeleta Crua", 3, 1.8),
        ("cooked_porkchop", "Costeleta Assada", 8, 12.8), ("raw_chicken", "Frango Cru", 2, 1.2),
        ("cooked_chicken", "Frango Assado", 6, 7.2), ("raw_mutton", "Carneiro Cru", 2, 1.2),
        ("cooked_mutton", "Carneiro Assado", 6, 9.6), ("raw_rabbit", "Coelho Cru", 3, 1.8),
        ("cooked_rabbit", "Coelho Assado", 5, 6.0), ("raw_fish", "Peixe Cru", 2, 0.4), ("cooked_fish", "Peixe Assado", 5, 6.0),
        ("sweet_berries", "Frutas Silvestres", 2, 0.4), ("melon_slice", "Fatia de Melancia", 2, 1.2),
        ("mushroom_stew", "Ensopado de Cogumelos", 6, 7.2),
        ("rotten_flesh", "Carne Podre", 4, 0.8)]
FOOD_FX = {"golden_apple": [{"effect": "regeneration", "time": 10, "level": 2}, {"effect": "absorption", "time": 60}],
           "raw_chicken": [{"effect": "hunger", "time": 15, "chance": 0.3}],
           "rotten_flesh": [{"effect": "hunger", "time": 20, "chance": 0.8}]}
for n, d, h, s in FOOD:
    kw = {"food": h, "saturation": s}
    if n in FOOD_FX:
        kw["effects"] = FOOD_FX[n]
    if n == "mushroom_stew":
        kw["stack"] = 1
        kw["returns"] = "bowl"
    I(n, d, **kw)

for n, d, extra in [
    ("stick", "Graveto", {"fuel": 5}), ("coal", "Carvão", {"fuel": 80, "tags": ["coal"]}),
    ("charcoal", "Carvão Vegetal", {"fuel": 80, "tags": ["coal"]}),
    ("iron_ingot", "Barra de Ferro", {}), ("gold_ingot", "Barra de Ouro", {}), ("diamond", "Diamante", {}),
    ("emerald", "Esmeralda", {}), ("flint", "Sílex", {}), ("ember_shard", "Fragmento de Brasa", {}),
    ("magma_crystal", "Cristal de Magma", {}), ("starlight_gem", "Gema Estelar", {}),
    ("void_essence", "Essência do Vazio", {}), ("clay_ball", "Bola de Argila", {}), ("brick", "Tijolo", {}),
    ("gunpowder", "Pólvora", {}), ("wheat", "Trigo", {}), ("wheat_seeds", "Sementes", {"places": "wheat_0"}),
    ("leather", "Couro", {}), ("feather", "Pena", {}), ("string", "Linha", {}), ("bone", "Osso", {}),
    ("bone_meal", "Farinha de Osso", {"use": "bone_meal"}), ("spider_eye", "Olho de Aranha", {"food": 2, "saturation": 3.2,
                                                                                         "effects": [{"effect": "poison",
                                                                                                      "time": 5}]}),
    ("egg", "Ovo", {"stack": 16, "use": "throw_egg"}), ("arrow", "Flecha", {}),
    ("bow", "Arco", {"stack": 1, "use": "bow", "durability": 384}),
    ("bucket", "Balde", {"stack": 16, "use": "bucket"}),
    ("water_bucket", "Balde de Água", {"stack": 1, "use": "place_liquid", "places": "water", "returns": "bucket"}),
    ("lava_bucket", "Balde de Lava", {"stack": 1, "use": "place_liquid", "places": "lava", "returns": "bucket",
                                       "fuel": 1000}),
    ("milk_bucket", "Balde de Leite", {"stack": 1, "use": "drink_milk", "returns": "bucket"}),
    ("shears", "Tesoura", {"stack": 1, "tool": "shears", "tool_level": 2, "speed": 5.0, "durability": 238}),
    ("flint_and_steel", "Isqueiro", {"stack": 1, "use": "ignite", "durability": 64}),
    ("bowl", "Tigela", {"fuel": 5}), ("xp_bottle", "Frasco de Experiência", {"use": "xp_bottle"}),
    ("ladder", "Escada de Mão", {"places": "ladder", "fuel": 15}), ("oak_door", "Porta de Carvalho", {"places": "door"}),
    ("oak_stairs", "Escada de Carvalho", {"places": "oak_stairs"}),
    ("cobblestone_stairs", "Escada de Pedregulho", {"places": "cobblestone_stairs"}),
    ("vine", "Cipó", {"places": "vine"}),
    ("sign", "Placa", {"places": "sign", "fuel": 10, "stack": 16}),
]:
    I(n, d, **extra)

# ------------------------------------------------------------------ recipes
recipes = []


def R(result, count, ingredients, station="crafting_table", pattern=None):
    r = {"result": result, "count": count, "ingredients": ingredients, "station": station}
    if pattern:
        r["pattern"] = pattern
    recipes.append(r)


for wood in ("oak", "birch", "spruce", "mystic", "jungle"):
    R(f"{wood}_planks", 4, {f"{wood}_log": 1}, "none")
R("stick", 4, {"#planks": 2}, "none")
R("crafting_table", 1, {"#planks": 4}, "none")
R("torch", 4, {"#coal": 1, "stick": 1}, "none")
R("chest", 1, {"#planks": 8})
R("furnace", 1, {"cobblestone": 8})
TOOL_REC = {"pickaxe": (3, 2), "axe": (3, 2), "shovel": (1, 2), "sword": (2, 1), "hoe": (2, 2)}
for t, pt, lvl, spd, dur, mat in TIERS:
    for tt, (m, s) in TOOL_REC.items():
        R(f"{t}_{tt}", 1, {mat: m, "stick": s})
ARM_REC = {"helmet": 5, "chestplate": 8, "leggings": 7, "boots": 4}
for t, mat in [("leather", "leather"), ("iron", "iron_ingot"), ("golden", "gold_ingot"), ("diamond", "diamond")]:
    for a, n in ARM_REC.items():
        R(f"{t}_{a}", 1, {mat: n})
R("oak_door", 3, {"#planks": 6})
R("oak_stairs", 4, {"oak_planks": 6})
R("cobblestone_stairs", 4, {"cobblestone": 6})
R("fence", 3, {"#planks": 4, "stick": 2})
R("ladder", 3, {"stick": 7})
R("stone_slab", 6, {"stone_bricks": 3})
R("oak_slab", 6, {"oak_planks": 3})
R("bed", 1, {"#wool": 3, "#planks": 3})
R("bookshelf", 1, {"#planks": 6, "leather": 3})
R("bricks", 1, {"brick": 4}, "none")
R("stone_bricks", 4, {"stone": 4}, "none")
R("sandstone", 1, {"sand": 4}, "none")
R("wool_white", 1, {"string": 4}, "none")
R("wool_red", 1, {"wool_white": 1, "flower_red": 1}, "none")
R("wool_yellow", 1, {"wool_white": 1, "flower_yellow": 1}, "none")
R("wool_blue", 1, {"wool_white": 1, "flower_blue": 1}, "none")
R("wool_green", 1, {"wool_white": 1, "cactus": 1}, "none")
R("wool_black", 1, {"wool_white": 1, "coal": 1}, "none")
R("bread", 1, {"wheat": 3})
R("mushroom_stew", 1, {"bowl": 1, "mushroom_red": 1, "mushroom_brown": 1}, "none")
R("bowl", 4, {"#planks": 3})
R("golden_apple", 1, {"apple": 1, "gold_ingot": 8})
R("bucket", 1, {"iron_ingot": 3})
R("shears", 1, {"iron_ingot": 2})
R("flint_and_steel", 1, {"iron_ingot": 1, "flint": 1}, "none")
R("bow", 1, {"stick": 3, "string": 3})
R("arrow", 4, {"flint": 1, "stick": 1, "feather": 1})
R("glass", 1, {"sand": 1}, "furnace")  # informational: smelting below is authoritative
recipes.pop()
for blk, itm in [("iron_block", "iron_ingot"), ("gold_block", "gold_ingot"), ("diamond_block", "diamond"),
                 ("emerald_block", "emerald"), ("coal_block", "coal")]:
    R(blk, 1, {itm: 9})
    R(itm, 9, {blk: 1}, "none")
R("hay_bale", 1, {"wheat": 9})
R("wheat", 9, {"hay_bale": 1}, "none")
R("bone_meal", 3, {"bone": 1}, "none")
R("pumpkin", 1, {"wheat_seeds": 4, "bone_meal": 2}, "none")
R("ember_portal", 1, {"obsidian": 4, "diamond": 1, "gold_ingot": 4})
R("mystic_portal", 1, {"obsidian": 4, "magma_crystal": 2, "ember_shard": 4})
R("lumen_crystal", 2, {"starlight_gem": 1, "glass": 2})
R("crystal_block", 4, {"starlight_gem": 1, "magma_crystal": 1})
R("xp_bottle", 1, {"glass": 1, "lumen_crystal": 1, "emerald": 1})
R("melon", 1, {"melon_slice": 9})
R("sign", 3, {"#planks": 6, "stick": 1})
R("mossy_stone_bricks", 1, {"stone_bricks": 1, "vine": 1}, "none")
R("mossy_cobblestone", 1, {"cobblestone": 1, "vine": 1}, "none")

smelting = [
    ("iron_ore", "iron_ingot", 0.7), ("gold_ore", "gold_ingot", 1.0), ("sand", "glass", 0.1),
    ("cobblestone", "stone", 0.1), ("clay_ball", "brick", 0.3), ("#logs", "charcoal", 0.15),
    ("raw_beef", "cooked_beef", 0.35), ("raw_porkchop", "cooked_porkchop", 0.35), ("raw_chicken", "cooked_chicken", 0.35),
    ("raw_mutton", "cooked_mutton", 0.35), ("raw_rabbit", "cooked_rabbit", 0.35), ("raw_fish", "cooked_fish", 0.35),
    ("ember_ore", "ember_shard", 1.0), ("scorched_sand", "glass", 0.1), ("stone", "stone_bricks", 0.1),
    ("clay", "bricks", 0.3), ("wheat", "bread", 0.2), ("stone_bricks", "cracked_stone_bricks", 0.1)]
smelt = [{"input": a, "output": b, "xp": x, "time": 8.0} for a, b, x in smelting]

tags = {
    "planks": ["oak_planks", "birch_planks", "spruce_planks", "mystic_planks", "jungle_planks"],
    "logs": ["oak_log", "birch_log", "spruce_log", "mystic_log", "jungle_log"],
    "coal": ["coal", "charcoal"],
    "wool": ["wool_white", "wool_red", "wool_blue", "wool_yellow", "wool_green", "wool_black"],
}


def T(give, give_n, get, get_n, lvl=0):
    return {"give": give, "give_count": give_n, "get": get, "get_count": get_n, "level": lvl}


trades = {
    "farmer": {"display": "Fazendeiro", "trades": [T("wheat", 20, "emerald", 1), T("emerald", 1, "bread", 6),
                                                    T("emerald", 1, "apple", 4), T("pumpkin", 6, "emerald", 1),
                                                    T("emerald", 2, "wheat_seeds", 16), T("melon", 4, "emerald", 1)]},
    "blacksmith": {"display": "Ferreiro", "trades": [T("coal", 15, "emerald", 1), T("emerald", 1, "iron_ingot", 2),
                                                      T("emerald", 4, "iron_pickaxe", 1), T("emerald", 6, "iron_sword", 1),
                                                      T("emerald", 9, "iron_chestplate", 1), T("emerald", 12, "diamond", 1),
                                                      T("iron_ingot", 6, "emerald", 1)]},
    "librarian": {"display": "Bibliotecário", "trades": [T("leather", 6, "emerald", 1), T("emerald", 2, "bookshelf", 1),
                                                          T("emerald", 3, "xp_bottle", 1), T("emerald", 1, "glass", 6),
                                                          T("emerald", 2, "lumen_crystal", 2)]},
    "fisherman": {"display": "Pescador", "trades": [T("raw_fish", 6, "emerald", 1), T("emerald", 1, "cooked_fish", 6),
                                                     T("string", 15, "emerald", 1), T("emerald", 2, "bucket", 1)]},
    "cleric": {"display": "Clérigo", "trades": [T("rotten_flesh", 20, "emerald", 1), T("emerald", 1, "bone_meal", 6),
                                                 T("emerald", 6, "golden_apple", 1), T("spider_eye", 4, "emerald", 1),
                                                 T("emerald", 10, "ember_portal", 1)]},
    "butcher": {"display": "Açougueiro", "trades": [T("raw_beef", 10, "emerald", 1), T("raw_porkchop", 10, "emerald", 1),
                                                     T("emerald", 1, "cooked_porkchop", 5),
                                                     T("emerald", 1, "cooked_beef", 5)]},
}

with open(os.path.join(ROOT, "resources", "blocks", "blocks.json"), "w") as f:
    json.dump({"version": 1, "blocks": blocks}, f, indent=1, ensure_ascii=False)
with open(os.path.join(ROOT, "resources", "items", "items.json"), "w") as f:
    json.dump({"version": 1, "items": items}, f, indent=1, ensure_ascii=False)
with open(os.path.join(ROOT, "resources", "recipes", "recipes.json"), "w") as f:
    json.dump({"version": 1, "crafting": recipes, "smelting": smelt, "tags": tags, "trades": trades}, f, indent=1,
              ensure_ascii=False)
with open(os.path.join(ROOT, "tools", "block_icon_specs.json"), "w") as f:
    json.dump(icon_specs, f, indent=1)
print(f"{len(blocks)} blocks, {len(items)} items, {len(recipes)} recipes, {len(smelt)} smelting")
