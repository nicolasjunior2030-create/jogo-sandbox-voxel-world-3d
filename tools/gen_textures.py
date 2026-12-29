#!/usr/bin/env python3
"""
Voxel World 3D - procedural texture generator.

Generates ALL block textures, item icons and UI art from code (original art,
no third-party assets). Output:
  assets/textures/blocks_atlas.png   16x16 tiles, 16 columns
  assets/textures/blocks_atlas.json  name -> tile index
  assets/textures/items_atlas.png    16x16 item sprites, 16 columns
  assets/textures/items_atlas.json   name -> tile index
  assets/textures/icons_atlas.png    32x32 inventory icons (blocks iso + items)
  assets/textures/icons_atlas.json   name -> tile index
  assets/textures/logo.png, icon.png, ui/*.png
Run:  python3 tools/gen_textures.py
"""
import json
import math
import os
import random

import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "textures")
os.makedirs(OUT, exist_ok=True)
os.makedirs(os.path.join(OUT, "ui"), exist_ok=True)

T = 16  # tile size


# ---------------------------------------------------------------- helpers
def rng(name):
    return np.random.default_rng(abs(hash_str(name)) % (2 ** 32))


def hash_str(s):
    h = 2166136261
    for c in s.encode():
        h = ((h ^ c) * 16777619) & 0xFFFFFFFF
    return h


def value_noise(seed, w=T, h=T, cell=4, octaves=2):
    r = np.random.default_rng(seed)
    out = np.zeros((h, w))
    amp = 1.0
    tot = 0.0
    for o in range(octaves):
        c = max(1, cell // (2 ** o))
        gw, gh = w // c + 2, h // c + 2
        g = r.random((gh, gw))
        ys = np.arange(h) / c
        xs = np.arange(w) / c
        y0 = ys.astype(int)
        x0 = xs.astype(int)
        fy = (ys - y0)[:, None]
        fx = (xs - x0)[None, :]
        fy = fy * fy * (3 - 2 * fy)
        fx = fx * fx * (3 - 2 * fx)
        a = g[y0][:, x0]
        b = g[y0][:, x0 + 1]
        cc = g[y0 + 1][:, x0]
        d = g[y0 + 1][:, x0 + 1]
        v = a * (1 - fx) * (1 - fy) + b * fx * (1 - fy) + cc * (1 - fx) * fy + d * fx * fy
        out += v * amp
        tot += amp
        amp *= 0.5
    return out / tot


def tile(color, var=0.12, seed="x", cell=4, pixel_var=0.06):
    """Base noisy tile in a color."""
    s = hash_str(seed)
    n = value_noise(s, cell=cell)
    r = np.random.default_rng(s + 1).random((T, T))
    k = 1.0 + (n - 0.5) * 2 * var + (r - 0.5) * 2 * pixel_var
    c = np.array(color, dtype=float)[None, None, :] * k[:, :, None]
    a = np.full((T, T, 1), 255.0)
    return np.clip(np.concatenate([c, a], axis=2), 0, 255)


def to_img(arr):
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")


def shade(c, k):
    return tuple(max(0, min(255, int(v * k))) for v in c[:3])


def speckle(arr, color, count, seed, size=1, cluster=True):
    r = random.Random(hash_str(seed))
    arr = arr.copy()
    for i in range(count):
        cx, cy = r.randrange(1, T - 1), r.randrange(1, T - 1)
        pts = [(cx, cy)]
        if cluster:
            for _ in range(r.randint(2, 4)):
                pts.append((cx + r.randint(-1, 1), cy + r.randint(-1, 1)))
        for (x, y) in pts:
            if 0 <= x < T and 0 <= y < T:
                k = 0.85 + r.random() * 0.3
                arr[y, x, :3] = [min(255, v * k) for v in color]
                if size > 1 and x + 1 < T:
                    arr[y, x + 1, :3] = [min(255, v * k * 0.85) for v in color]
    return arr


def border(arr, color, width=1):
    arr = arr.copy()
    arr[:width, :, :3] = color
    arr[-width:, :, :3] = color
    arr[:, :width, :3] = color
    arr[:, -width:, :3] = color
    return arr


def from_ascii(rows, palette):
    arr = np.zeros((T, T, 4))
    for y, row in enumerate(rows):
        for x, ch in enumerate(row[:T]):
            if ch in palette and palette[ch] is not None:
                c = palette[ch]
                arr[y, x] = [c[0], c[1], c[2], c[3] if len(c) > 3 else 255]
    return arr


# ---------------------------------------------------------------- block textures
blocks = {}


def add(name, arr):
    blocks[name] = arr


DIRT = (134, 96, 67)
STONE = (125, 125, 125)
GRASS = (110, 170, 70)

add("dirt", speckle(tile(DIRT, 0.15, "dirt", 4, 0.08), (100, 70, 48), 10, "dirtsp", cluster=False))
add("stone", tile(STONE, 0.12, "stone", 4, 0.05))
# grass top is a light neutral green; biome tint is applied in the shader.
g = tile((175, 210, 150), 0.10, "grasstop", 2, 0.10)
add("grass_top", g)
gs = blocks["dirt"].copy()
gt = tile(GRASS, 0.1, "grassside", 2, 0.08)
r_ = random.Random(5)
for x in range(T):
    depth = 3 + r_.randint(0, 2)
    gs[:depth, x] = gt[:depth, x]
add("grass_side", gs)
snow = tile((240, 245, 250), 0.04, "snow", 4, 0.03)
add("snow", snow)
ss = blocks["dirt"].copy()
for x in range(T):
    depth = 3 + r_.randint(0, 2)
    ss[:depth, x] = snow[:depth, x]
add("grass_snow_side", ss)


def cobble(base, seed, mortar_k=0.55):
    arr = tile(base, 0.08, seed, 4, 0.05)
    r = random.Random(hash_str(seed))
    # voronoi-like stones
    pts = [(r.uniform(0, T), r.uniform(0, T)) for _ in range(9)]
    for y in range(T):
        for x in range(T):
            ds = sorted(min(abs(x - px), T - abs(x - px)) ** 2 + min(abs(y - py), T - abs(y - py)) ** 2 for px, py in pts)
            edge = math.sqrt(ds[1]) - math.sqrt(ds[0])
            if edge < 0.9:
                arr[y, x, :3] *= mortar_k
            else:
                idx = 0
                arr[y, x, :3] *= 0.9 + (hash_str(f"{seed}{int(x/5)}{int(y/5)}") % 100) / 500
    return arr


add("cobblestone", cobble(STONE, "cobble"))
mc = cobble(STONE, "mossycobble")
mc = speckle(mc, (80, 130, 60), 12, "moss")
add("mossy_cobblestone", mc)
add("sand", tile((219, 207, 160), 0.06, "sand", 2, 0.05))
gr = tile((130, 124, 120), 0.1, "gravel", 2, 0.05)
gr = speckle(gr, (90, 85, 82), 14, "gravsp")
gr = speckle(gr, (170, 160, 150), 10, "gravsp2")
add("gravel", gr)
add("clay", tile((160, 166, 179), 0.05, "clay", 4, 0.03))
add("mud", speckle(tile((80, 62, 50), 0.12, "mud", 4, 0.05), (60, 46, 38), 12, "mudsp"))
bed = tile((60, 60, 60), 0.3, "bedrock", 2, 0.2)
add("bedrock", bed)
add("obsidian", speckle(tile((22, 16, 34), 0.25, "obsid", 4, 0.1), (60, 40, 90), 8, "obsp"))
path = tile((150, 122, 70), 0.08, "path", 2, 0.06)
add("path_top", path)


def log_side(base, dark, seed):
    arr = tile(base, 0.05, seed, 2, 0.04)
    r = random.Random(hash_str(seed))
    for x in range(T):
        if x % 4 == r.randint(0, 3) % 4 or r.random() < 0.15:
            arr[:, x, :3] = [v * 0.78 for v in base]
    for _ in range(4):
        x = r.randrange(T)
        y = r.randrange(T - 3)
        arr[y:y + 3, x, :3] = dark
    return arr


def log_top(base, ring, seed):
    arr = np.zeros((T, T, 4))
    for y in range(T):
        for x in range(T):
            d = max(abs(x - 7.5), abs(y - 7.5))
            if d > 6.6:
                c = ring
            else:
                c = base if int(d) % 2 == 0 else shade(base, 0.82)
            arr[y, x] = [*c, 255]
    return np.clip(arr * np.concatenate([np.ones((T, T, 3)) * (0.95 + 0.1 * value_noise(hash_str(seed)))[:, :, None], np.ones((T, T, 1))], axis=2), 0, 255)


def planks(base, seed):
    arr = tile(base, 0.06, seed, 2, 0.04)
    for y in range(T):
        if y % 4 == 3:
            arr[y, :, :3] = [v * 0.6 for v in base]
    r = random.Random(hash_str(seed))
    for row in range(4):
        x = r.randrange(T)
        arr[row * 4:row * 4 + 3, x, :3] = [v * 0.7 for v in base]
        x2 = (x + 8) % T
        arr[row * 4:row * 4 + 3, x2, :3] = [v * 0.75 for v in base]
    return arr


def leaves(base, seed, holes=0.18):
    arr = tile(base, 0.25, seed, 2, 0.15)
    r = np.random.default_rng(hash_str(seed))
    m = r.random((T, T)) < holes
    arr[m, 3] = 0
    return arr


OAK = (162, 130, 78)
add("oak_log_side", log_side((104, 82, 50), (70, 54, 32), "oaklog"))
add("oak_log_top", log_top(OAK, (104, 82, 50), "oaktop"))
add("oak_planks", planks(OAK, "oakpl"))
add("oak_leaves", leaves((150, 190, 140), "oakleaf"))
BIRCH = (196, 180, 125)
bs = tile((216, 215, 210), 0.04, "birch", 2, 0.03)
rb = random.Random(7)
for _ in range(10):
    y = rb.randrange(T)
    x = rb.randrange(T - 3)
    bs[y, x:x + rb.randint(2, 4), :3] = (50, 50, 50)
add("birch_log_side", bs)
add("birch_log_top", log_top(BIRCH, (216, 215, 210), "birchtop"))
add("birch_planks", planks(BIRCH, "birchpl"))
add("birch_leaves", leaves((170, 200, 130), "birchleaf"))
SPR = (114, 84, 48)
add("spruce_log_side", log_side((70, 50, 30), (45, 32, 20), "sprlog"))
add("spruce_log_top", log_top(SPR, (70, 50, 30), "sprtop"))
add("spruce_planks", planks(SPR, "sprpl"))
add("spruce_leaves", leaves((110, 150, 120), "sprleaf", 0.12))

# liquids (animated in shader by scrolling)
w = tile((60, 110, 220), 0.12, "water", 4, 0.04)
w[:, :, 3] = 255
add("water", w)
lava = tile((230, 100, 20), 0.35, "lava", 4, 0.08)
lava = speckle(lava, (255, 200, 60), 10, "lavasp")
add("lava", lava)


def ore(name, color, count=7):
    a = blocks["stone"].copy()
    a = speckle(a, color, count, name, size=2)
    add(name, a)


ore("coal_ore", (40, 40, 40))
ore("iron_ore", (216, 175, 147))
ore("gold_ore", (250, 220, 70))
ore("diamond_ore", (90, 230, 225), 5)
ore("emerald_ore", (60, 210, 100), 4)
ice = tile((150, 190, 250), 0.08, "ice", 4, 0.04)
ice[:, :, 3] = 200
for i in range(4, 12):
    ice[i, i + 2 if i + 2 < T else i, :3] = (220, 235, 255)
add("ice", ice)
glass = np.zeros((T, T, 4))
glass = border(glass, (200, 225, 235), 1)
glass[:1, :, 3] = 255
glass[-1:, :, 3] = 255
glass[:, :1, 3] = 255
glass[:, -1:, 3] = 255
for i in range(3, 7):
    glass[i, i + 4, :] = (230, 245, 255, 220)
add("glass", glass)


def bricks(base, mortar, seed, bh=4, bw=8):
    arr = tile(base, 0.08, seed, 2, 0.06)
    for y in range(T):
        for x in range(T):
            row = y // bh
            off = (bw // 2) if row % 2 else 0
            if y % bh == bh - 1 or (x + off) % bw == bw - 1:
                arr[y, x, :3] = mortar
    return arr


add("bricks", bricks((150, 72, 58), (190, 180, 170), "bricks"))
add("stone_bricks", bricks((122, 122, 122), (80, 80, 80), "stonebricks", 8, 16))
add("sandstone_side", bricks((216, 202, 150), (190, 172, 120), "sandstone", 4, 16))
add("sandstone_top", tile((222, 210, 160), 0.05, "sandtop", 4, 0.03))
cs = tile((80, 150, 60), 0.08, "cactus", 2, 0.05)
for x in (2, 6, 10, 14):
    cs[:, x, :3] = (50, 110, 40)
for y in range(1, T, 4):
    for x in (3, 11):
        cs[y, x, :3] = (230, 230, 180)
add("cactus_side", cs)
add("cactus_top", border(tile((100, 170, 70), 0.06, "cactustop", 2, 0.04), (50, 110, 40)))


def plant(rows, palette):
    return from_ascii(rows, palette)


GP = {"g": (100, 170, 60), "G": (70, 130, 40), "l": (140, 200, 90)}
add("tall_grass", plant([
    "................",
    "................",
    "......g.........",
    "..g...g....g....",
    "..g...G...g.....",
    "...g..g...g..g..",
    "...G..g..g...g..",
    "...g..G..G..g...",
    "....g.g..g..G...",
    ".g..g.g.g..g....",
    "..g.G.G.g..g....",
    "..g.g.g.G.g..g..",
    "...gGgGgg.g.g...",
    "...ggGggGgGg....",
    "....gGgggGg.....",
    "....ggGgGgg.....",
], GP))
FP = {"g": (70, 140, 50), "r": (220, 40, 40), "R": (160, 20, 20), "y": (250, 220, 40), "Y": (200, 160, 20),
      "b": (80, 120, 240), "B": (50, 70, 180), "c": (250, 240, 120)}
add("flower_red", plant([
    "................",
    "................",
    "................",
    "......rr........",
    ".....rRRr.......",
    "....rRcRr.......",
    ".....rRRr.......",
    "......rr........",
    ".......g........",
    ".......g..g.....",
    "....g..g.gg.....",
    ".....gggg.......",
    ".......g........",
    ".......g........",
    ".......g........",
    ".......g........",
], FP))
add("flower_yellow", plant([
    "................",
    "................",
    "................",
    "................",
    "......y.y.......",
    ".....yYcYy......",
    "......yYy.......",
    ".....y.g.y......",
    ".......g........",
    ".......g.g......",
    "...g...ggg......",
    "....g..g........",
    ".....ggg........",
    ".......g........",
    ".......g........",
    ".......g........",
], FP))
add("flower_blue", plant([
    "................",
    "................",
    "................",
    ".......b........",
    "......bBb.......",
    ".....bBcBb......",
    "......bBb.......",
    ".......b........",
    ".......g........",
    "......gg........",
    ".....g.g..g.....",
    ".......g.g......",
    ".......gg.......",
    ".......g........",
    ".......g........",
    ".......g........",
], FP))
DB = {"d": (130, 95, 50), "D": (100, 70, 35)}
add("dead_bush", plant([
    "................",
    "................",
    "..d.........d...",
    "...d.......d....",
    "...d..d...D.....",
    "....d.d..d...d..",
    "..d..dD.d...d...",
    "...d..dd...d....",
    "....d.dD..d.....",
    ".....ddd.d......",
    "......dDd.......",
    ".......dd.......",
    ".......D........",
    ".......d........",
    ".......d........",
    "......dDd.......",
], DB))
SP = {"g": (60, 140, 40), "G": (40, 100, 30), "w": (110, 80, 45)}
add("oak_sapling", plant([
    "................",
    "................",
    "......gg........",
    ".....gGgg.......",
    "....gGggGg......",
    "...ggGgGgg......",
    "....gGGgg.......",
    ".....ggwgg......",
    "......gwG.......",
    ".......w........",
    ".......w........",
    ".......w........",
    "......ww........",
    ".......w........",
    ".......w........",
    ".......w........",
], SP))
MR = {"r": (200, 40, 40), "w": (240, 230, 220), "s": (220, 210, 190), "b": (150, 110, 80), "B": (120, 85, 60)}
add("mushroom_red", plant([
    "................",
    "................",
    "................",
    "................",
    "................",
    "................",
    ".....rrrrr......",
    "....rrwrrwr.....",
    "...rrrrrrrrr....",
    "...rwrrrwrrr....",
    "......ss........",
    "......ss........",
    "......ss........",
    ".....ssss.......",
    "................",
    "................",
], MR))
add("mushroom_brown", plant([
    "................",
    "................",
    "................",
    "................",
    "................",
    "................",
    "................",
    ".....bbbbb......",
    "....bBbbbBb.....",
    "...bbbbbbbbb....",
    "......ss........",
    "......ss........",
    "......ss........",
    ".....ssss.......",
    "................",
    "................",
], MR))
CW = {"w": (230, 230, 230, 200)}
add("cobweb", plant([
    "w......w.......w",
    ".w.....w......w.",
    "..w....w.....w..",
    "...wwwwwwwwww...",
    "...w...w....w...",
    "...w.wwwwww.w...",
    "...w.w..w.w.w...",
    "wwwwwwwwwwwwwwww",
    "...w.w..w.w.w...",
    "...w.wwwwww.w...",
    "...w...w....w...",
    "...wwwwwwwwww...",
    "..w....w.....w..",
    ".w.....w......w.",
    "w......w.......w",
    ".......w........",
], CW))

# crafting table
ctop = planks(OAK, "cttop")
ctop = border(ctop, (90, 60, 35))
for i in range(3, 13):
    ctop[i, 8, :3] = (90, 60, 35)
    ctop[8, i, :3] = (90, 60, 35)
add("crafting_table_top", ctop)
cside = planks(OAK, "ctside")
cside[:3, :, :3] = (100, 70, 40)
for y in range(5, 13):
    cside[y, 3, :3] = (150, 150, 155)
    cside[y, 12, :3] = (120, 90, 50)
cside[5, 2:5, :3] = (180, 180, 185)
cside[6:9, 11:14, :3] = (130, 95, 55)
add("crafting_table_side", cside)
cf = cside.copy()
for y in range(6, 12):
    cf[y, 6:10, :3] = (80, 55, 30)
add("crafting_table_front", cf)
# furnace
fs = cobble(STONE, "furn", 0.7)
add("furnace_side", fs)
add("furnace_top", blocks["stone_bricks"].copy())
ff = fs.copy()
ff[8:14, 4:12, :3] = (30, 30, 30)
ff[8, 4:12, :3] = (60, 60, 60)
add("furnace_front", ff)
ffl = ff.copy()
for y in range(10, 14):
    for x in range(5, 11):
        ffl[y, x, :3] = (255, 140 + (x * 13 + y * 7) % 90, 30)
add("furnace_front_lit", ffl)
# chest
CH = (160, 110, 50)
chs = planks(CH, "chest")
chs = border(chs, (90, 60, 30))
chs[6, :, :3] = (90, 60, 30)
add("chest_side", chs)
cht = border(planks(CH, "chesttop"), (90, 60, 30))
add("chest_top", cht)
chf = chs.copy()
chf[5:9, 7:9, :3] = (200, 200, 210)
chf[7, 7:9, :3] = (60, 60, 60)
add("chest_front", chf)
add("torch", plant([
    "................",
    "................",
    "................",
    "................",
    "................",
    ".......yy.......",
    "......yOOy......",
    ".......Ow.......",
    ".......ww.......",
    ".......wW.......",
    ".......wW.......",
    ".......wW.......",
    ".......wW.......",
    ".......wW.......",
    ".......wW.......",
    ".......wW.......",
], {"y": (255, 230, 120), "O": (255, 150, 40), "w": (130, 95, 55), "W": (100, 70, 40)}))
bk = planks(OAK, "bookshelf")
cols = [(160, 40, 40), (40, 80, 160), (50, 130, 60), (190, 160, 60), (120, 60, 140)]
rbk = random.Random(11)
for shelf in (1, 9):
    for x in range(1, 15):
        c = cols[rbk.randrange(len(cols))]
        hgt = rbk.randint(4, 6)
        bk[shelf + 6 - hgt:shelf + 6, x, :3] = c
add("bookshelf", bk)
for nm, col in [("white", (235, 235, 235)), ("red", (180, 40, 40)), ("blue", (50, 70, 170)), ("yellow", (230, 200, 50)),
                ("green", (80, 140, 50)), ("black", (35, 35, 40))]:
    wl = tile(col, 0.05, "wool" + nm, 2, 0.06)
    for y in range(0, T, 2):
        for x in range((y // 2) % 2, T, 3):
            wl[y, x, :3] = [v * 0.9 for v in col]
    add("wool_" + nm, wl)
fl = tile((110, 75, 50), 0.08, "farmland", 2, 0.05)
for y in range(0, T, 4):
    fl[y, :, :3] = (80, 55, 35)
add("farmland", fl)
WH = {"g": (80, 160, 50), "G": (60, 120, 40), "y": (200, 170, 60), "Y": (160, 130, 40)}
add("wheat_0", plant([
    "................"] * 11 + [
    "..g...g...g..g..",
    "..g...g...g..g..",
    "..g...g...g..g..",
    "..g...g...g..g..",
    "..g...g...g..g..",
], WH))
add("wheat_1", plant([
    "................"] * 7 + [
    "..g.......g.....",
    "..g...g...g..g..",
    ".gg...g..gg..g..",
    "..g..gg...g..g..",
    "..g...g...g.gg..",
    "..G...G...G..G..",
    "..g...g...g..g..",
    "..g...g...g..g..",
    "..g...g...g..g..",
], WH))
add("wheat_2", plant([
    "................"] * 3 + [
    "..y.......y.....",
    "..g...y...g..y..",
    ".gg...g..gg..g..",
    "..g..gg...g..g..",
    "..g...g...g.gg..",
    "..G...G...G..G..",
    "..g...g...g..g..",
    "..g...g...g..g..",
    "..g...g...g..g..",
    "..g...g...g..g..",
    "..G...G...G..G..",
    "..g...g...g..g..",
    "..g...g...g..g..",
], WH))
add("wheat_3", plant([
    "................",
    "..y...y...y..y..",
    ".yYy.yYy.yYy.yy.",
    ".yYy.yYy.yYyyYy.",
    "..y...y...y..y..",
    "..Y...Y...Y..Y..",
    "..y..yy...y..y..",
    "..y...y...y.yy..",
    "..Y...Y...Y..Y..",
    "..y...y...y..y..",
    "..y...y...y..y..",
    "..Y...Y...Y..Y..",
    "..y...y...y..y..",
    "..y...y...y..y..",
    "..Y...Y...Y..Y..",
    "..y...y...y..y..",
], WH))
pk = tile((220, 130, 30), 0.06, "pumpkin", 2, 0.05)
for x in (0, 5, 10, 15):
    pk[:, x, :3] = (180, 100, 20)
add("pumpkin_side", pk)
pkt = pk.copy()
pkt[6:10, 6:10, :3] = (90, 120, 40)
add("pumpkin_top", pkt)
pkf = pk.copy()
for (x, y) in [(4, 5), (5, 5), (10, 5), (11, 5), (4, 6), (11, 6)]:
    pkf[y, x, :3] = (255, 220, 60)
pkf[10, 4:12, :3] = (255, 220, 60)
pkf[11, 5:11, :3] = (255, 220, 60)
add("pumpkin_face", pkf)
lc = tile((240, 200, 110), 0.2, "lumen", 2, 0.15)
lc = speckle(lc, (255, 245, 200), 14, "lumsp")
add("lumen_crystal", lc)
# door
door_b = planks(OAK, "doorb")
door_b = border(door_b, (100, 70, 40))
door_b[2:14, 7:9, :3] = (110, 80, 45)
door_b[6, 12:14, :3] = (60, 60, 60)
add("door_oak_bottom", door_b)
door_t = planks(OAK, "doort")
door_t = border(door_t, (100, 70, 40))
door_t[3:11, 3:7, :] = (180, 210, 230, 255)
door_t[3:11, 9:13, :] = (180, 210, 230, 255)
add("door_oak_top", door_t)
lad = np.zeros((T, T, 4))
for y in range(T):
    lad[y, 2:4] = (120, 85, 45, 255)
    lad[y, 12:14] = (120, 85, 45, 255)
for y in (2, 6, 10, 14):
    lad[y, 2:14] = (140, 100, 55, 255)
add("ladder", lad)
bedt = tile((180, 40, 40), 0.05, "bedtop", 2, 0.04)
bedt[:5, :, :3] = (235, 235, 235)
add("bed_top", bedt)
beds = planks(OAK, "bedside")
beds[:6, :, :3] = (180, 40, 40)
beds[:6, :4, :3] = (235, 235, 235)
add("bed_side", beds)
for nm, col in [("iron_block", (220, 220, 225)), ("gold_block", (250, 210, 60)), ("diamond_block", (110, 230, 225)),
                ("emerald_block", (70, 210, 110)), ("coal_block", (30, 30, 32))]:
    b = tile(col, 0.05, nm, 4, 0.03)
    b = border(b, shade(col, 0.75))
    b[2, 2:14, :3] = shade(col, 1.12)
    add(nm, b)

# volcanic dimension
add("ashstone", speckle(tile((110, 45, 45), 0.2, "ash", 2, 0.12), (70, 25, 25), 15, "ashsp"))
bas = tile((96, 92, 102), 0.08, "basalt", 2, 0.05)
for x in (1, 5, 9, 13):
    bas[:, x, :3] = (66, 62, 72)
add("basalt_side", bas)
bt = tile((108, 104, 114), 0.06, "basalttop", 4, 0.04)
add("basalt_top", border(bt, (72, 68, 80)))
mg = tile((150, 50, 20), 0.25, "magma", 2, 0.1)
for i in range(12):
    rx = (i * 37) % T
    ry = (i * 53) % T
    mg[ry, rx, :3] = (255, 160, 40)
    mg[(ry + 1) % T, rx, :3] = (255, 120, 30)
add("magma", mg)
ore("ember_ore", (255, 120, 30), 7)
blocks["ember_ore"] = speckle(blocks["ashstone"].copy(), (255, 150, 40), 7, "emberore", size=2)
add("scorched_sand", tile((90, 70, 60), 0.12, "scorched", 2, 0.08))

# mystic dimension
add("void_stone", speckle(tile((84, 72, 120), 0.12, "void", 4, 0.06), (110, 90, 160), 8, "voidsp"))
mgt = tile((150, 120, 210), 0.1, "mgt", 2, 0.08)
add("mystic_grass_top", mgt)
mgs = blocks["void_stone"].copy()
for x in range(T):
    d = 3 + r_.randint(0, 2)
    mgs[:d, x] = mgt[:d, x]
add("mystic_grass_side", mgs)
add("mystic_log_side", log_side((70, 60, 110), (40, 30, 70), "mlog"))
add("mystic_log_top", log_top((150, 130, 200), (70, 60, 110), "mlogtop"))
add("mystic_leaves", leaves((200, 120, 220), "mleaf", 0.2))
cr = tile((120, 230, 240), 0.2, "crystal", 4, 0.1)
for i in range(0, T, 3):
    cr[i, :, :3] = [v * 1.1 for v in (150, 245, 255)]
cr[:, :, 3] = 230
add("crystal_block", cr)
ore("starlight_ore", (255, 255, 200), 6)
blocks["starlight_ore"] = speckle(blocks["void_stone"].copy(), (255, 250, 190), 7, "starore", size=2)
add("mystic_planks", planks((140, 120, 190), "mplanks"))

# portals
ep = tile((255, 90, 30), 0.4, "emberportal", 2, 0.2)
ep[:, :, 3] = 220
add("ember_portal", ep)
mp = tile((150, 80, 255), 0.4, "mysticportal", 2, 0.2)
mp[:, :, 3] = 220
add("mystic_portal", mp)
pf = blocks["obsidian"].copy()
pf = border(pf, (120, 60, 160))
add("portal_frame", pf)
hay = tile((210, 180, 60), 0.06, "hay", 2, 0.06)
for y in (3, 12):
    hay[y, :, :3] = (150, 100, 40)
add("hay_side", hay)
add("hay_top", border(tile((200, 170, 60), 0.08, "haytop", 2, 0.08), (170, 140, 50)))
sp_ = np.zeros((T, T, 4))
sp_ = border(sp_, (40, 40, 50), 1)
sp_[:1, :, 3] = 255
sp_[-1:, :, 3] = 255
sp_[:, :1, 3] = 255
sp_[:, -1:, 3] = 255
for i in range(3, 16, 4):
    sp_[:, i] = (50, 50, 60, 255)
    sp_[i, :] = (50, 50, 60, 255)
sp_[6:10, 6:10] = (120, 30, 30, 255)
add("spawner", sp_)
# break overlay stages (crack textures), used by the selection/break shader
for st in range(5):
    cr2 = np.zeros((T, T, 4))
    r2 = random.Random(100 + st)
    n = 6 + st * 8
    x, y = 8, 8
    for i in range(n):
        x = max(0, min(T - 1, x + r2.choice([-1, 0, 1])))
        y = max(0, min(T - 1, y + r2.choice([-1, 0, 1])))
        cr2[y, x] = (0, 0, 0, 200)
        if i % 7 == 0:
            x, y = r2.randrange(T), r2.randrange(T)
    add(f"crack_{st}", cr2)

# jungle (added after the others so the existing tiles keep their place)
JUN = (172, 118, 84)
jls = log_side((96, 74, 42), (62, 50, 28), "junglelog")
jls = speckle(jls, (92, 120, 58), 5, "junglemoss")
add("jungle_log_side", jls)
add("jungle_log_top", log_top(JUN, (96, 74, 42), "jungletop"))
add("jungle_planks", planks(JUN, "junglepl"))
add("jungle_leaves", leaves((140, 205, 120), "jungleleaf", 0.09))
JS = {"g": (70, 150, 45), "G": (45, 110, 30), "l": (110, 190, 70), "w": (105, 78, 44)}
add("jungle_sapling", plant([
    "................",
    "................",
    "....ll....ll....",
    "...lggl..lggl...",
    "...gGgg..ggGg...",
    "....gGgllgGg....",
    ".....gGggGg.....",
    "...llgggggggll..",
    "..lgGGgwwgGGgl..",
    "...ggg.ww.ggg...",
    ".......ww.......",
    ".......w........",
    "......ww........",
    ".......w........",
    ".......w........",
    ".......w........",
], JS))
vine = np.zeros((T, T, 4))
rv = random.Random(hash_str("vine"))
VC = (150, 196, 138)
for x in range(T):
    if rv.random() < 0.6:
        length = rv.randint(5, 16)
        for y in range(length):
            k = 0.78 + 0.32 * rv.random()
            vine[y, x] = (*[min(255, v * k) for v in VC], 255)
for _ in range(14):      # small leaves along the strands
    x, y = rv.randrange(T), rv.randrange(T)
    for dx, dy in ((0, 0), (1, 0), (0, 1)):
        if 0 <= x + dx < T and 0 <= y + dy < T:
            vine[y + dy, x + dx] = (*[min(255, v * 1.08) for v in VC], 255)
add("vine", vine)
ms = tile((96, 150, 52), 0.06, "melon", 2, 0.05)
rm = random.Random(hash_str("melonstripes"))
for x0 in (1, 5, 9, 13):
    for y in range(T):
        x = x0 + (1 if (y // 3 + x0) % 2 else 0)
        ms[y, x % T, :3] = (58, 104, 32)
        if rm.random() < 0.4:
            ms[y, (x + 1) % T, :3] = (70, 120, 40)
add("melon_side", ms)
mt = tile((112, 160, 60), 0.06, "melontop", 2, 0.05)
for a in range(8):
    ang = a * math.pi / 4
    for d in range(2, 8):
        mt[int(7.5 + math.sin(ang) * d), int(7.5 + math.cos(ang) * d), :3] = (70, 118, 38)
mt[6:10, 6:10, :3] = (96, 80, 40)
mt[7:9, 7:9, :3] = (70, 58, 30)
add("melon_top", mt)
add("mossy_stone_bricks", speckle(speckle(blocks["stone_bricks"].copy(), (78, 118, 48), 12, "mossybricks"),
                                  (98, 140, 60), 6, "mossybricks2"))
cb = blocks["stone_bricks"].copy()
rc = random.Random(hash_str("crackedbricks"))
for start in ((3, 2), (11, 9), (6, 12)):
    x, y = start
    for i in range(9):
        cb[y, x, :3] = (52, 52, 52)
        x = max(0, min(T - 1, x + rc.choice([-1, 0, 1])))
        y = max(0, min(T - 1, y + rc.choice([0, 1])))
add("cracked_stone_bricks", cb)

# sign board: light planks with a dark rim
sg = planks((222, 190, 128), "signboard")
sg = border(sg, (104, 72, 38), 1)
add("sign", sg)

# --------------------------------------------------------- pack blocks atlas
names = list(blocks.keys())
COLS = 16
rows = (len(names) + COLS - 1) // COLS
atlas = Image.new("RGBA", (COLS * T, rows * T), (0, 0, 0, 0))
mapping = {}
for i, n in enumerate(names):
    atlas.paste(to_img(blocks[n]), ((i % COLS) * T, (i // COLS) * T))
    mapping[n] = i
atlas.save(os.path.join(OUT, "blocks_atlas.png"))
with open(os.path.join(OUT, "blocks_atlas.json"), "w") as f:
    json.dump({"tile": T, "columns": COLS, "count": len(names), "tiles": mapping}, f, indent=1)
print(f"blocks atlas: {len(names)} tiles")

# ---------------------------------------------------------------- items
items = {}

MAT = {
    "wood": [(150, 115, 65), (110, 80, 45), (180, 145, 90)],
    "stone": [(130, 130, 130), (90, 90, 90), (170, 170, 170)],
    "iron": [(215, 215, 220), (150, 150, 160), (250, 250, 255)],
    "gold": [(245, 205, 60), (190, 140, 30), (255, 240, 140)],
    "diamond": [(90, 225, 220), (40, 160, 160), (190, 255, 250)],
    "leather": [(150, 90, 50), (110, 60, 30), (180, 120, 75)],
    "ember": [(255, 120, 40), (190, 60, 20), (255, 200, 90)],
}
HANDLE = {"h": (120, 85, 45), "H": (85, 58, 30)}


def tool(rows, mat):
    m, M, l = MAT[mat]
    pal = dict(HANDLE)
    pal.update({"m": m, "M": M, "l": l, "o": (40, 30, 25)})
    return from_ascii(rows, pal)


PICK = [
    "................",
    "....oooooo......",
    "...olllmmmoo....",
    "....ooMMmMmlo...",
    "........oohMmo..",
    ".......ohHoMmo..",
    "......ohHo.oMmo.",
    ".....ohHo..oMlo.",
    "....ohHo....omo.",
    "...ohHo.....oo..",
    "..ohHo..........",
    ".ohHo...........",
    "ohHo............",
    "oHo.............",
    ".o..............",
    "................",
]
AXE = [
    "................",
    "......ooo.......",
    ".....ommlo......",
    "....omMmllo.....",
    "....oMMmmlo.....",
    ".....oMoHmo.....",
    "......ohHMo.....",
    ".....ohHo.......",
    "....ohHo........",
    "...ohHo.........",
    "..ohHo..........",
    ".ohHo...........",
    "ohHo............",
    "oHo.............",
    ".o..............",
    "................",
]
SHOVEL = [
    "................",
    "..........ooo...",
    ".........ollmo..",
    "........olmmMo..",
    "........ommMMo..",
    ".........oMMo...",
    "........ohoo....",
    ".......ohHo.....",
    "......ohHo......",
    ".....ohHo.......",
    "....ohHo........",
    "...ohHo.........",
    "..ohHo..........",
    ".ohHo...........",
    ".oo.............",
    "................",
]
SWORD = [
    "............ooo.",
    "...........ollo.",
    "..........olmlo.",
    ".........olmMo..",
    "........olmMo...",
    ".......olmMo....",
    "......olmMo.....",
    ".oo..olmMo......",
    ".oMoolmMo.......",
    "..oMlmMo........",
    "...oMMo.........",
    "...ohMMo........",
    "..ohHooMo.......",
    ".ohHo..oo.......",
    ".ooo............",
    "................",
]
HOE = [
    "................",
    "........ooooo...",
    ".......ollmmMo..",
    "........oooMMo..",
    "..........ohoo..",
    ".........ohHo...",
    "........ohHo....",
    ".......ohHo.....",
    "......ohHo......",
    ".....ohHo.......",
    "....ohHo........",
    "...ohHo.........",
    "..ohHo..........",
    ".ohHo...........",
    ".oo.............",
    "................",
]
for mat in ["wood", "stone", "iron", "gold", "diamond", "ember"]:
    nm = {"wood": "wooden", "stone": "stone", "iron": "iron", "gold": "golden", "diamond": "diamond", "ember": "ember"}[mat]
    items[f"{nm}_pickaxe"] = tool(PICK, mat)
    items[f"{nm}_axe"] = tool(AXE, mat)
    items[f"{nm}_shovel"] = tool(SHOVEL, mat)
    items[f"{nm}_sword"] = tool(SWORD, mat)
    items[f"{nm}_hoe"] = tool(HOE, mat)

HELM = [
    "................",
    "................",
    "................",
    "....oooooooo....",
    "...olllmmmmMo...",
    "..olmmmmmmmMMo..",
    "..olmMMMMMMMMo..",
    "..omMo....oMMo..",
    "..omMo....oMMo..",
    "..oMMo....oMMo..",
    "...oo......oo...",
    "................",
    "................",
    "................",
    "................",
    "................",
]
CHEST = [
    "................",
    "..ooo......ooo..",
    ".olmmo....ommMo.",
    ".olmmmooooommMo.",
    ".olmmmmmmmmmmMo.",
    "..oommmmmmmmoo..",
    "...olmmmmmmMo...",
    "...olmmmmmmMo...",
    "...olmmmmmmMo...",
    "...olmmmmmmMo...",
    "...olmmmmmmMo...",
    "...olmmmmmmMo...",
    "...oMMMMMMMMo...",
    "....oooooooo....",
    "................",
    "................",
]
LEGS = [
    "................",
    "...oooooooooo...",
    "...olmmmmmmMo...",
    "...olmmmmmmMo...",
    "...olmMooMmMo...",
    "...olmo..omMo...",
    "...olmo..omMo...",
    "...olmo..omMo...",
    "...olmo..omMo...",
    "...olmo..omMo...",
    "...olmo..omMo...",
    "...olmo..omMo...",
    "...oMMo..oMMo...",
    "...oooo..oooo...",
    "................",
    "................",
]
BOOTS = [
    "................",
    "................",
    "................",
    "................",
    "................",
    "...oooo..oooo...",
    "...olmo..olmo...",
    "...olmo..olmo...",
    "...olmo..olmo...",
    "..oolmo..olmoo..",
    ".olmmmo..olmmMo.",
    ".oMMMMo..oMMMMo.",
    "..oooo....oooo..",
    "................",
    "................",
    "................",
]
for mat, nm in [("leather", "leather"), ("iron", "iron"), ("gold", "golden"), ("diamond", "diamond")]:
    items[f"{nm}_helmet"] = tool(HELM, mat)
    items[f"{nm}_chestplate"] = tool(CHEST, mat)
    items[f"{nm}_leggings"] = tool(LEGS, mat)
    items[f"{nm}_boots"] = tool(BOOTS, mat)


def icon(rows, pal):
    p = {"o": (40, 30, 25)}
    p.update(pal)
    return from_ascii(rows, p)


items["stick"] = icon([
    "................",
    "................",
    "............oo..",
    "...........ohHo.",
    "..........ohHo..",
    ".........ohHo...",
    "........ohHo....",
    ".......ohHo.....",
    "......ohHo......",
    ".....ohHo.......",
    "....ohHo........",
    "...ohHo.........",
    "..ohHo..........",
    "..oHo...........",
    "...o............",
    "................",
], HANDLE)
LUMP = [
    "................",
    "................",
    "................",
    "......oooo......",
    "....oollmmo.....",
    "...olllmmmmo....",
    "...olmmmmmMMo...",
    "..olmmmmmmMMo...",
    "..olmmmmMmMMo...",
    "..ommmmMMMMMo...",
    "...oMmMMMMMo....",
    "....oMMMMMo.....",
    ".....ooooo......",
    "................",
    "................",
    "................",
]
INGOT = [
    "................",
    "................",
    "................",
    "................",
    "................",
    ".....oooooooo...",
    "....olllllllmo..",
    "...ollmmmmmmMo..",
    "..ollmmmmmmMMo..",
    ".ommmmmmmmMMo...",
    ".oMMMMMMMMMo....",
    "..oooooooooo....",
    "................",
    "................",
    "................",
    "................",
]
GEM = [
    "................",
    "................",
    "................",
    ".....oooooo.....",
    "....ollllmmo....",
    "...ollmmmmMMo...",
    "..olmmmmmmmMMo..",
    "..oommmmmmmMoo..",
    "...ommmmmmmMo...",
    "....ommmmmMo....",
    ".....ommmMo.....",
    "......omMo......",
    ".......oo.......",
    "................",
    "................",
    "................",
]
SHARD = [
    "................",
    "................",
    ".........oo.....",
    "........olmo....",
    ".......olmMo....",
    "......olmMo.....",
    ".....olmmMo.....",
    "....olmmMo......",
    "...olmmMMo......",
    "...ommMMo.......",
    "....oMMo........",
    ".....oo.........",
    "................",
    "................",
    "................",
    "................",
]


def mat_icon(rows, m, M, l):
    return icon(rows, {"m": m, "M": M, "l": l})


items["coal"] = mat_icon(LUMP, (45, 45, 48), (25, 25, 28), (80, 80, 85))
items["charcoal"] = mat_icon(LUMP, (70, 55, 45), (45, 35, 30), (100, 85, 70))
items["iron_ingot"] = mat_icon(INGOT, *MAT["iron"])
items["gold_ingot"] = mat_icon(INGOT, *MAT["gold"])
items["diamond"] = mat_icon(GEM, *MAT["diamond"])
items["emerald"] = mat_icon(GEM, (60, 200, 100), (30, 140, 60), (150, 255, 180))
items["flint"] = mat_icon(SHARD, (70, 70, 75), (40, 40, 45), (120, 120, 125))
items["ember_shard"] = mat_icon(SHARD, *MAT["ember"])
items["magma_crystal"] = mat_icon(GEM, (240, 90, 30), (170, 40, 10), (255, 190, 90))
items["starlight_gem"] = mat_icon(GEM, (250, 245, 190), (200, 180, 100), (255, 255, 240))
items["void_essence"] = mat_icon(LUMP, (120, 60, 200), (70, 30, 130), (200, 150, 255))
items["clay_ball"] = mat_icon(LUMP, (160, 166, 179), (120, 125, 140), (200, 205, 215))
items["brick"] = mat_icon(INGOT, (160, 80, 60), (110, 50, 40), (200, 120, 90))
items["gunpowder"] = mat_icon(LUMP, (90, 90, 90), (60, 60, 60), (130, 130, 130))

items["apple"] = icon([
    "................",
    "........h.......",
    ".......hgg......",
    ".......hggg.....",
    "....rrrhrrr.....",
    "...rlllrrrRr....",
    "..rllrrrrrrRr...",
    "..rlrrrrrrrRr...",
    "..rrrrrrrrrRr...",
    "..rrrrrrrrRRr...",
    "..rrrrrrrRRRr...",
    "...rrrrrRRRr....",
    "....rRRRRRr.....",
    ".....rr.rr......",
    "................",
    "................",
], {"r": (210, 35, 35), "R": (150, 20, 20), "l": (255, 140, 140), "h": (90, 60, 30), "g": (60, 150, 40)})
items["golden_apple"] = icon([
    "................",
    "........h.......",
    ".......hgg......",
    ".......hggg.....",
    "....rrrhrrr.....",
    "...rlllrrrRr....",
    "..rllrrrrrrRr...",
    "..rlrrrrrrrRr...",
    "..rrrrrrrrrRr...",
    "..rrrrrrrrRRr...",
    "..rrrrrrrRRRr...",
    "...rrrrrRRRr....",
    "....rRRRRRr.....",
    ".....rr.rr......",
    "................",
    "................",
], {"r": (250, 210, 60), "R": (200, 150, 30), "l": (255, 250, 180), "h": (90, 60, 30), "g": (60, 150, 40)})
items["bread"] = icon([
    "................",
    "................",
    "................",
    "................",
    "......ooooo.....",
    "....oollllbo....",
    "...olbllbllbo...",
    "..olllblllblbo..",
    ".obllllbllllbo..",
    ".obbbbbbbbbbbo..",
    ".oBBBBBBBBBBo...",
    "..oooooooooo....",
    "................",
    "................",
    "................",
    "................",
], {"l": (220, 170, 90), "b": (180, 120, 50), "B": (130, 80, 30)})
MEAT = [
    "................",
    "................",
    "................",
    ".....oooo.......",
    "...oommmmoo.....",
    "..ommmlmmmmo....",
    "..ommlllmmmMo...",
    ".ommmllmmmmMo...",
    ".ommmmmmmmMMo...",
    ".oMmmmmmmMMwwo..",
    "..oMMmmmMMwwwo..",
    "...ooMMMMowwo...",
    ".....oooo.oo....",
    "................",
    "................",
    "................",
]


def meat(m, M, l):
    return icon(MEAT, {"m": m, "M": M, "l": l, "w": (235, 225, 210)})


items["raw_beef"] = meat((200, 60, 60), (150, 30, 30), (240, 130, 130))
items["cooked_beef"] = meat((140, 80, 40), (100, 55, 25), (180, 120, 70))
items["raw_porkchop"] = meat((240, 150, 150), (200, 100, 100), (255, 200, 200))
items["cooked_porkchop"] = meat((200, 150, 100), (150, 100, 60), (230, 190, 140))
items["raw_mutton"] = meat((190, 70, 70), (140, 40, 40), (230, 140, 140))
items["cooked_mutton"] = meat((150, 90, 50), (110, 60, 30), (190, 130, 80))
LEG = [
    "................",
    "................",
    "........oooo....",
    ".......ommmmo...",
    "......omlmmmMo..",
    "......omllmmMo..",
    "......ommmmmMo..",
    ".......oMmmMMo..",
    "......ow.oMMo...",
    ".....owwo.oo....",
    "....owwo........",
    "..oowwo.........",
    ".owwwwo.........",
    "..owwo..........",
    "...oo...........",
    "................",
]
items["raw_chicken"] = icon(LEG, {"m": (240, 190, 170), "M": (200, 150, 130), "l": (255, 220, 210), "w": (240, 235, 220)})
items["cooked_chicken"] = icon(LEG, {"m": (200, 140, 70), "M": (150, 100, 45), "l": (230, 180, 110), "w": (240, 235, 220)})
items["raw_rabbit"] = icon(LEG, {"m": (230, 160, 150), "M": (190, 120, 110), "l": (250, 200, 190), "w": (240, 235, 220)})
items["cooked_rabbit"] = icon(LEG, {"m": (180, 120, 60), "M": (140, 90, 40), "l": (210, 160, 100), "w": (240, 235, 220)})
FISH = [
    "................",
    "................",
    "................",
    "................",
    "......ooooo.....",
    "....oommmmmo..oo",
    "...ommlmmmmmooMo",
    "..omkmmmmmmmmMMo",
    "..ommmmmmmmmMMo.",
    "...oMMMmmmMMoMMo",
    "....ooMMMMMo.ooo",
    "......ooooo.....",
    "................",
    "................",
    "................",
    "................",
]
items["raw_fish"] = icon(FISH, {"m": (110, 150, 190), "M": (70, 100, 140), "l": (170, 200, 230), "k": (20, 20, 20)})
items["cooked_fish"] = icon(FISH, {"m": (200, 160, 110), "M": (150, 110, 70), "l": (230, 200, 160), "k": (20, 20, 20)})
items["sweet_berries"] = icon([
    "................",
    "................",
    ".......g........",
    "......ggg.......",
    ".....g.g.g......",
    "....rr.g..rr....",
    "...rlrr..rlrr...",
    "...rrRr..rrRr...",
    "....rr.rr.rr....",
    "......rlrr......",
    "......rrRr......",
    ".......rr.......",
    "................",
    "................",
    "................",
    "................",
], {"r": (190, 30, 60), "R": (130, 15, 40), "l": (255, 120, 140), "g": (60, 120, 40)})
items["mushroom_stew"] = icon([
    "................",
    "................",
    "................",
    "................",
    "................",
    "...oooooooooo...",
    "..osbsbbsbsbso..",
    "..owsbbsbbsbwo..",
    "...owwwwwwwwo...",
    "....owwwwwwo....",
    ".....oWWWWo.....",
    "......oooo......",
    "................",
    "................",
    "................",
    "................",
], {"w": (150, 110, 70), "W": (110, 80, 50), "s": (200, 170, 120), "b": (160, 120, 80)})
items["bowl"] = icon([
    "................",
    "................",
    "................",
    "................",
    "................",
    "...oooooooooo...",
    "..oWWWWWWWWWWo..",
    "..owwwwwwwwwwo..",
    "...owwwwwwwwo...",
    "....owwwwwwo....",
    ".....oWWWWo.....",
    "......oooo......",
    "................",
    "................",
    "................",
    "................",
], {"w": (150, 110, 70), "W": (110, 80, 50)})
items["wheat"] = icon([
    "................",
    "........y.......",
    ".......yYy..y...",
    "...y...yYy.yYy..",
    "..yYy..yYy.yYy..",
    "..yYy...g..yYy..",
    "..yYy...g...g...",
    "....g...g..g....",
    ".....g..g.g.....",
    "......gggg......",
    "......bbbb......",
    "......gggg......",
    ".....g.gg.g.....",
    "....g..g...g....",
    "...g...g....g...",
    "................",
], {"y": (220, 190, 70), "Y": (180, 140, 40), "g": (160, 150, 60), "b": (130, 90, 40)})
items["wheat_seeds"] = icon([
    "................",
    "................",
    "................",
    "................",
    "......g...g.....",
    ".....gG..gG.....",
    "...g.....g......",
    "..gG..g......g..",
    "......gG....gG..",
    "...g.......g....",
    "..gG..g...gG....",
    "......gG........",
    "................",
    "................",
    "................",
    "................",
], {"g": (90, 160, 60), "G": (60, 110, 40)})
items["leather"] = icon([
    "................",
    "................",
    "...oooo..ooo....",
    "..ollmmoommmo...",
    "..olmmmmmmmMo...",
    "...ommmmmmmMo...",
    "...olmmmmmmMMo..",
    "..olmmmmmmmmMo..",
    "..ommmmmmmmMMo..",
    "...ommmmmmmMo...",
    "...oMMmmmmMMo...",
    "..oMMMooMMMMo...",
    "..ooo...oooo....",
    "................",
    "................",
    "................",
], {"m": MAT["leather"][0], "M": MAT["leather"][1], "l": MAT["leather"][2]})
items["feather"] = icon([
    "................",
    "..........oo....",
    ".........owwo...",
    "........owwwo...",
    ".......owwwgo...",
    "......owwwgo....",
    ".....owwwgo.....",
    "....owwwgo......",
    "...owwwgo.......",
    "...owwgo........",
    "..owwgo.........",
    "..owgo..........",
    ".ogo............",
    ".go.............",
    "g...............",
    "................",
], {"w": (245, 245, 245), "g": (170, 170, 170)})
items["string"] = icon([
    "................",
    "................",
    "...........ww...",
    "..........w..w..",
    ".........w...w..",
    "........w...w...",
    ".......w...w....",
    "......w...w.....",
    ".....w...w......",
    "....w...w.......",
    "...w...w........",
    "..w...w.........",
    "..w..w..........",
    "...ww...........",
    "................",
    "................",
], {"w": (230, 230, 230)})
items["bone"] = icon([
    "................",
    "............oo..",
    "...........owwo.",
    "..........owwwo.",
    ".........owwwo..",
    "........owwgo...",
    ".......owwgo....",
    "......owwgo.....",
    ".....owwgo......",
    "....owwgo.......",
    "..oowwgo........",
    ".owwwgo.........",
    ".owwwo..........",
    "..owo...........",
    "...o............",
    "................",
], {"w": (240, 235, 220), "g": (190, 185, 170)})
items["bone_meal"] = mat_icon(LUMP, (240, 240, 240), (200, 200, 205), (255, 255, 255))
items["rotten_flesh"] = meat((120, 140, 60), (80, 100, 40), (160, 170, 90))
items["spider_eye"] = icon([
    "................",
    "................",
    "................",
    "................",
    ".....oooooo.....",
    "....orrrrrro....",
    "...orrlrrrRro...",
    "...orrkkrrRro...",
    "...orrkkrrRro...",
    "...orrrrrRRro...",
    "....orrRRRro....",
    ".....oooooo.....",
    "................",
    "................",
    "................",
    "................",
], {"r": (150, 40, 60), "R": (100, 20, 40), "l": (230, 120, 140), "k": (20, 10, 10)})
items["egg"] = icon([
    "................",
    "................",
    "................",
    "......oooo......",
    ".....owwwwo.....",
    "....owlwwwwo....",
    "....owlwwwwo....",
    "...owwwwwwwgo...",
    "...owwwwwwwgo...",
    "...owwwwwwggo...",
    "....owwwwggo....",
    ".....oggggo.....",
    "......oooo......",
    "................",
    "................",
    "................",
], {"w": (240, 225, 195), "g": (200, 180, 150), "l": (255, 250, 240)})
items["arrow"] = icon([
    "................",
    "...........ooo..",
    "..........ollo..",
    ".........ollMo..",
    "..........oMo...",
    ".........ohoo...",
    "........oho.....",
    ".......oho......",
    "......oho.......",
    ".....oho........",
    "..o.oho.........",
    "..owho..........",
    "..owwo..........",
    ".owwwwo.........",
    ".oooo...........",
    "................",
], {"h": (130, 95, 55), "l": (200, 200, 200), "M": (120, 120, 120), "w": (240, 240, 240)})
items["bow"] = icon([
    "................",
    "........oooo....",
    "......oohhhho...",
    ".....ohHoo.ohs..",
    "....ohHo...osh..",
    "....ohoo..os.o..",
    "...ohHo..os.....",
    "...oho..os......",
    "...oho.os.......",
    "...ohooso.......",
    "...ohhos........",
    "....ohos........",
    ".....ooo........",
    "................",
    "................",
    "................",
], {"h": (130, 95, 55), "H": (95, 65, 35), "s": (230, 230, 230)})
BUCKET = [
    "................",
    "................",
    "......oooo......",
    ".....o....o.....",
    "....o......o....",
    "...oooooooooo...",
    "...olllllllMo...",
    "...ollqqqqlMo...",
    "....olqqqqMo....",
    "....olmmmmMo....",
    "....olmmmmMo....",
    ".....omMMMo.....",
    ".....oooooo.....",
    "................",
    "................",
    "................",
]
items["bucket"] = icon(BUCKET, {"l": (220, 220, 225), "m": (190, 190, 195), "M": (130, 130, 140), "q": (80, 80, 85)})
items["water_bucket"] = icon(BUCKET, {"l": (220, 220, 225), "m": (190, 190, 195), "M": (130, 130, 140), "q": (60, 110, 230)})
items["lava_bucket"] = icon(BUCKET, {"l": (220, 220, 225), "m": (190, 190, 195), "M": (130, 130, 140), "q": (250, 120, 20)})
items["milk_bucket"] = icon(BUCKET, {"l": (220, 220, 225), "m": (190, 190, 195), "M": (130, 130, 140), "q": (250, 250, 250)})
items["shears"] = icon([
    "................",
    "................",
    "..........oo....",
    ".........ollo...",
    "........ollo....",
    ".......ollo.....",
    "..oo..ollo......",
    ".ollooll........",
    "..olllo.........",
    "...olo.oo.......",
    "..ohho.ohho.....",
    ".ohooho.ohoo....",
    ".oho.ho..oho....",
    "..ohho...oho....",
    "...oo.....o.....",
    "................",
], {"l": (220, 220, 225), "h": (190, 40, 40)})
items["flint_and_steel"] = icon([
    "................",
    "................",
    "...oooo.........",
    "..olllMo........",
    "..oloooMo.......",
    "..olo..oMo......",
    "...o....oo......",
    "........ooo.....",
    ".......okkko....",
    "......okKkko....",
    "......okkkko....",
    ".......okko.....",
    "........oo......",
    "................",
    "................",
    "................",
], {"l": (220, 220, 225), "M": (140, 140, 150), "k": (70, 70, 75), "K": (120, 120, 125)})
items["xp_bottle"] = icon([
    "................",
    "......oooo......",
    "......owwo......",
    ".......oo.......",
    "......ogGo......",
    ".....ogGGGo.....",
    "....oglGGGGo....",
    "....ogGGGGGo....",
    "....ogGGGGGo....",
    ".....oGGGGo.....",
    "......oooo......",
    "................",
    "................",
    "................",
    "................",
    "................",
], {"w": (150, 110, 70), "g": (190, 250, 190), "G": (90, 220, 80), "l": (240, 255, 240)})

items["melon_slice"] = icon([
    "................",
    "................",
    "................",
    "................",
    "..oooooooooooo..",
    "..orrrkrrrrkro..",
    "..orrrrrrkrrro..",
    "..owrrkrrrrrwo..",
    "...owrrrrkrwo...",
    "...ogwrrrrwgo...",
    "....ogwwwwgo....",
    ".....oggggo.....",
    "......oooo......",
    "................",
    "................",
    "................",
], {"r": (222, 62, 58), "k": (30, 22, 22), "w": (232, 238, 200), "g": (64, 140, 52)})

items["sign"] = icon([
    "................",
    "................",
    ".oooooooooooooo.",
    ".obbbbbbbbbbbbo.",
    ".obkkkkkkkkkkbo.",
    ".obbbbbbbbbbbbo.",
    ".obkkkkkkkbbbbo.",
    ".obbbbbbbbbbbbo.",
    ".obkkkkkkkkkbbo.",
    ".oddddddddddddo.",
    ".ooooooHHoooooo.",
    ".......Hh.......",
    ".......Hh.......",
    ".......Hh.......",
    ".......Hh.......",
    ".......oo.......",
], {"b": (204, 168, 110), "d": (160, 124, 76), "k": (110, 82, 48), "h": (150, 112, 62), "H": (112, 80, 42)})

# ---------------------------------------------------------------- pack items atlas
inames = list(items.keys())
irows = (len(inames) + COLS - 1) // COLS
iatlas = Image.new("RGBA", (COLS * T, irows * T), (0, 0, 0, 0))
imap = {}
for i, n in enumerate(inames):
    iatlas.paste(to_img(items[n]), ((i % COLS) * T, (i // COLS) * T))
    imap[n] = i
iatlas.save(os.path.join(OUT, "items_atlas.png"))
with open(os.path.join(OUT, "items_atlas.json"), "w") as f:
    json.dump({"tile": T, "columns": COLS, "count": len(inames), "tiles": imap}, f, indent=1)
print(f"items atlas: {len(inames)} sprites")


# ---------------------------------------------------------------- isometric block icons (32x32)
def iso_cube(top, left, right, size=32):
    """Render an isometric cube from three 16x16 RGBA arrays."""
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    px = img.load()
    t = to_img(top)
    l = to_img(left)
    r = to_img(right)
    tp, lp, rp = t.load(), l.load(), r.load()
    # geometry: top rhombus centered; each face 16 px wide on screen
    cx = size / 2
    h = size / 4  # half height of the top rhombus
    for y in range(size):
        for x in range(size):
            X = x + 0.5
            Y = y + 0.5
            # top face param (u,v) in [0,1]
            dx = (X - cx) / (size / 2)
            dy = (Y - h) / h
            u = (dy + dx) / 2 + 0.5
            v = (dy - dx) / 2 + 0.5
            if 0 <= u < 1 and 0 <= v < 1 and Y < 2 * h + 0.01:
                c = tp[int(u * 16), int(v * 16)]
                if c[3] > 0:
                    px[x, y] = c
                continue
            # left face: x in [0,cx], y from h+... parallelogram
            if X < cx:
                u = X / cx
                vtop = h + u * h  # top edge y of left face at this x
                v = (Y - vtop) / (size / 2)
                if 0 <= v < 1:
                    c = lp[min(15, int(u * 16)), min(15, int(v * 16))]
                    if c[3] > 0:
                        px[x, y] = (int(c[0] * 0.78), int(c[1] * 0.78), int(c[2] * 0.78), c[3])
            else:
                u = (X - cx) / cx
                vtop = 2 * h - u * h
                v = (Y - vtop) / (size / 2)
                if 0 <= v < 1:
                    c = rp[min(15, int(u * 16)), min(15, int(v * 16))]
                    if c[3] > 0:
                        px[x, y] = (int(c[0] * 0.6), int(c[1] * 0.6), int(c[2] * 0.6), c[3])
    return img


def tint(arr, col):
    a = arr.copy()
    a[:, :, :3] = a[:, :, :3] * (np.array(col)[None, None, :] / 255.0)
    return a


GRASS_TINT = (120, 200, 90)
LEAF_TINT = (90, 170, 60)
# block icons: (top, side, front) tile names; flat sprites for plants
icon_specs = {}
with open(os.path.join(ROOT, "tools", "block_icon_specs.json")) as f:
    icon_specs = json.load(f)

icons = {}
for name, spec in icon_specs.items():
    kind = spec.get("kind", "cube")
    if kind == "sprite":
        arr = blocks[spec["tex"]]
        if spec.get("tint") == "grass":
            arr = tint(arr, GRASS_TINT)
        im = to_img(arr).resize((32, 32), Image.NEAREST)
        icons[name] = im
    else:
        top = blocks[spec["top"]]
        side = blocks[spec.get("side", spec["top"])]
        front = blocks[spec.get("front", spec.get("side", spec["top"]))]
        if spec.get("tint_top") == "grass":
            top = tint(top, GRASS_TINT)
        if spec.get("tint_all") == "leaf":
            top = tint(top, LEAF_TINT)
            side = tint(side, LEAF_TINT)
            front = tint(front, LEAF_TINT)
        if kind == "slab":
            side = side.copy()
            front = front.copy()
            side[:8, :, 3] = 0
            front[:8, :, 3] = 0
            im = iso_cube(top, front, side)
            # shift down slab top: simple approach, re-render with offset
            im2 = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
            im2.paste(im, (0, 0), im)
            icons[name] = im2
        else:
            icons[name] = iso_cube(top, front, side)

for n, arr in items.items():
    icons[n] = to_img(arr).resize((32, 32), Image.NEAREST)

cnames = list(icons.keys())
crows = (len(cnames) + COLS - 1) // COLS
catlas = Image.new("RGBA", (COLS * 32, crows * 32), (0, 0, 0, 0))
cmap = {}
for i, n in enumerate(cnames):
    catlas.paste(icons[n], ((i % COLS) * 32, (i // COLS) * 32))
    cmap[n] = i
catlas.save(os.path.join(OUT, "icons_atlas.png"))
with open(os.path.join(OUT, "icons_atlas.json"), "w") as f:
    json.dump({"tile": 32, "columns": COLS, "count": len(cnames), "tiles": cmap}, f, indent=1)
print(f"icons atlas: {len(cnames)} icons")

# ---------------------------------------------------------------- app icon & logo
gtop = tint(blocks["grass_top"], GRASS_TINT)
app = iso_cube(gtop, blocks["grass_side"], blocks["grass_side"], 32).resize((256, 256), Image.NEAREST)
bg = Image.new("RGBA", (256, 256), (30, 40, 60, 255))
d = ImageDraw.Draw(bg)
d.rounded_rectangle((0, 0, 255, 255), 40, fill=(40, 70, 110, 255))
bg.paste(app, (0, 10), app)
bg.save(os.path.join(ROOT, "icon.png"))
bg.resize((192, 192), Image.LANCZOS).save(os.path.join(OUT, "ui", "icon_192.png"))

# blocky pixel font for the logo (5x7 glyphs)
GLYPHS = {
    "V": ["10001", "10001", "10001", "10001", "01010", "01010", "00100"],
    "O": ["01110", "10001", "10001", "10001", "10001", "10001", "01110"],
    "X": ["10001", "10001", "01010", "00100", "01010", "10001", "10001"],
    "E": ["11111", "10000", "10000", "11110", "10000", "10000", "11111"],
    "L": ["10000", "10000", "10000", "10000", "10000", "10000", "11111"],
    "W": ["10001", "10001", "10001", "10101", "10101", "11011", "10001"],
    "R": ["11110", "10001", "10001", "11110", "10100", "10010", "10001"],
    "D": ["11110", "10001", "10001", "10001", "10001", "10001", "11110"],
    "3": ["11110", "00001", "00001", "01110", "00001", "00001", "11110"],
    " ": ["00000"] * 7,
}


def draw_text_blocks(text, cell, tex, shadow=True):
    w = sum(6 for _ in text) * cell
    h = 9 * cell
    img = Image.new("RGBA", (w + cell, h + cell), (0, 0, 0, 0))
    timg = to_img(tex).resize((cell, cell), Image.NEAREST)
    dk = to_img(np.concatenate([tex[:, :, :3] * 0.35, tex[:, :, 3:]], axis=2)).resize((cell, cell), Image.NEAREST)
    x0 = 0
    for ch in text:
        g = GLYPHS.get(ch, GLYPHS[" "])
        for gy, row in enumerate(g):
            for gx, bit in enumerate(row):
                if bit == "1":
                    px = x0 + gx * cell
                    py = gy * cell
                    if shadow:
                        img.paste(dk, (px + cell // 3, py + cell // 3))
        for gy, row in enumerate(g):
            for gx, bit in enumerate(row):
                if bit == "1":
                    img.paste(timg, (x0 + gx * cell, gy * cell))
        x0 += 6 * cell
    return img


logo1 = draw_text_blocks("VOXEL", 14, blocks["stone"])
logo2 = draw_text_blocks("WORLD 3D", 9, tint(blocks["grass_top"], GRASS_TINT))
logo = Image.new("RGBA", (max(logo1.width, logo2.width) + 10, logo1.height + logo2.height + 10), (0, 0, 0, 0))
logo.paste(logo1, ((logo.width - logo1.width) // 2, 0), logo1)
logo.paste(logo2, ((logo.width - logo2.width) // 2, logo1.height + 4), logo2)
logo.save(os.path.join(OUT, "logo.png"))

# UI textures: crosshair, joystick, buttons
ch = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
d = ImageDraw.Draw(ch)
d.rectangle((15, 6, 16, 25), fill=(255, 255, 255, 230))
d.rectangle((6, 15, 25, 16), fill=(255, 255, 255, 230))
ch.save(os.path.join(OUT, "ui", "crosshair.png"))
js = Image.new("RGBA", (256, 256), (0, 0, 0, 0))
d = ImageDraw.Draw(js)
d.ellipse((4, 4, 251, 251), fill=(20, 20, 30, 90), outline=(255, 255, 255, 140), width=6)
js.save(os.path.join(OUT, "ui", "joystick_base.png"))
jk = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
d = ImageDraw.Draw(jk)
d.ellipse((4, 4, 123, 123), fill=(230, 230, 240, 170), outline=(255, 255, 255, 220), width=4)
jk.save(os.path.join(OUT, "ui", "joystick_knob.png"))
# heart/hunger/armor/bubble icons (9x9 upscaled to 18)
HEART = ["0110110", "1221221", "1222221", "1222221", "0122210", "0012100", "0001000"]
FOOD = ["0001100", "0012210", "0122221", "0122221", "0012210", "0011100", "0110000"]
ARM = ["1111111", "1222221", "1222221", "0122210", "0122210", "0012100", "0001000"]
BUB = ["0011100", "0122210", "1233221", "1232221", "1222221", "0122210", "0011100"]


def hud_icon(pat, c1, c2, c3=None, empty=False):
    im = Image.new("RGBA", (9, 9), (0, 0, 0, 0))
    p = im.load()
    for y, row in enumerate(pat):
        for x, ch_ in enumerate(row):
            if ch_ == "1":
                p[x + 1, y + 1] = (20, 20, 20, 255)
            elif ch_ == "2":
                p[x + 1, y + 1] = (60, 60, 60, 200) if empty else c1
            elif ch_ == "3":
                p[x + 1, y + 1] = (60, 60, 60, 200) if empty else (c3 or c1)
    return im.resize((18, 18), Image.NEAREST)


hud = {
    "heart_full": hud_icon(HEART, (220, 30, 30, 255), None),
    "heart_empty": hud_icon(HEART, (220, 30, 30, 255), None, empty=True),
    "food_full": hud_icon(FOOD, (180, 110, 50, 255), None),
    "food_empty": hud_icon(FOOD, (180, 110, 50, 255), None, empty=True),
    "armor_full": hud_icon(ARM, (200, 200, 210, 255), None),
    "armor_empty": hud_icon(ARM, (200, 200, 210, 255), None, empty=True),
    "bubble": hud_icon(BUB, (90, 160, 255, 255), None, (220, 240, 255, 255)),
}
for k, im in hud.items():
    im.save(os.path.join(OUT, "ui", k + ".png"))
print("ui textures done")
