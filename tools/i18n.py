#!/usr/bin/env python3
"""Translation helper for Voxel World 3D.

The game is written in Portuguese; resources/i18n/en.json maps each
Portuguese text shown to the player to its English version.

  python3 tools/i18n.py missing    texts that need an English version
  python3 tools/i18n.py check      fails (exit 1) if any text has none, or a
                                   formatted text is not passed through tr()
  python3 tools/i18n.py unused     English entries no longer used

What counts as a text: a string literal in scripts/ or autoload/ with an
upper-case letter, a space, an accent or punctuation (identifiers and keys in
this project are lower_snake_case), outside comments and log calls; and the
"display" names in the block and item data.
"""
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
EN = ROOT / "resources" / "i18n" / "en.json"
LIT = re.compile(r'"((?:[^"\\]|\\.)*)"')
# lines that never hold player-facing text
SKIP_LINE = re.compile(r'^\s*(#|##)|\b(Log\.(info|warn|error|debug)|print|printerr|push_error|push_warning|assert|preload|load)\s*\(|\.name = "')
# literals that are not player-facing even though they have capitals/spaces
IGNORE = {
    "Master", "Music", "SFX", "Ambient", "UI", "Shadow", "Camera3D", "VW3D?", "VW3D!",
    "Voxel World", "Voxel World 3D", "VoxelWorld3D", "Godot", "ENet", "GDScript", "WebGL", "WebAssembly",
    "ERROR", "DEBUG", "pt_BR", "Model", "PlacePreview", "Remote_%d", "Precipitation", "Lightning", "Sections",
    "0123456789ABCDEFGHJKMNPQRSTVWXYZ", "Voxel World 3D %s - log started (%s)", "Jogador%d",
    "%d FPS", "Voxel World 3D v%s • Godot %s", "%s|%s|%d|%d|%s|%s;",
    # theme type names
    "Button", "OptionButton", "CheckButton", "Panel", "PanelContainer", "Label", "LineEdit", "HSlider",
    "TabContainer", "PopupMenu", "VBoxContainer", "HBoxContainer", "ItemList", "VScrollBar",
}
FORMAT_ONLY = re.compile(r'^[\s%\d.sdfxi:/,()+\-–—•|\[\]#=<>*x]*$')


def unescape(s: str) -> str:
    return s.encode("utf-8").decode("unicode_escape").encode("latin-1").decode("utf-8") if "\\" in s else s


def is_text(s: str) -> bool:
    if s in IGNORE or FORMAT_ONLY.match(s):
        return False
    if not re.search(r"[A-Za-zÀ-ÖØ-öø-ÿ]", re.sub(r"%[-+0-9.]*[sdfxi%]", "", s)):   # only placeholders and symbols
        return False
    if s.startswith(("res://", "user://", "http", "uid://", "/root", "%s/", "[color", "[/")) or s.endswith((".gd", ".tscn", ".png", ".json", ".ogg", ".wav")):
        return False
    if re.fullmatch(r"[a-z0-9_./:%\-]*", s):
        return False
    if re.fullmatch(r"[A-Z0-9_]+", s) and len(s) <= 4:   # key names like "E", "F3", "UI"
        return False
    if re.fullmatch(r"#[a-z0-9_]+", s):   # recipe tags
        return False
    return bool(re.search(r"[A-Za-zÀ-ÖØ-öø-ÿ]", s))


TRIPLE = re.compile(r'"""(.*?)"""', re.S)


def code_texts():
    """{text: [where, ...]} and a list of formatted texts not wrapped in tr()."""
    found, unwrapped = {}, []
    for p in sorted(list((ROOT / "scripts").rglob("*.gd")) + list((ROOT / "autoload").rglob("*.gd"))):
        rel = p.relative_to(ROOT)
        src = p.read_text(encoding="utf-8")
        for m in TRIPLE.finditer(src):   # long texts written over several lines
            if is_text(m.group(1)):
                found.setdefault(m.group(1), []).append(f"{rel}:{src.count(chr(10), 0, m.start()) + 1}")
        src = TRIPLE.sub('""', src)
        for n, line in enumerate(src.splitlines(), 1):
            if SKIP_LINE.search(line):
                continue
            for m in LIT.finditer(line):
                raw = m.group(1)
                s = unescape(raw)
                if not is_text(s):
                    continue
                found.setdefault(s, []).append(f"{rel}:{n}")
                before = line[:m.start()].rstrip()
                after = line[m.end():].lstrip()
                wrapped = before.endswith(("tr(", "Lang.t(", "translate("))
                formatted = after.startswith("%") or after.startswith("+") or before.endswith("+")
                if formatted and not wrapped:
                    unwrapped.append((f"{rel}:{n}", s))
    return found, unwrapped


# lower-case words shown to the player that the scan takes for identifiers
EXTRA = {"limpo": "scripts/world/weather.gd (NAMES)", "chuva": "scripts/world/weather.gd (NAMES)",
         "tempestade": "scripts/world/weather.gd (NAMES)", "morreu": "scripts/world/game_session.gd (death_reason)"}


def data_texts():
    found = {k: [v] for k, v in EXTRA.items()}
    for f, key in ((ROOT / "resources/blocks/blocks.json", "blocks"), (ROOT / "resources/items/items.json", "items")):
        for e in json.loads(f.read_text(encoding="utf-8"))[key]:
            d = e.get("display", "")
            if d and is_text(d):
                found.setdefault(d, []).append(f"{f.relative_to(ROOT)}:{e.get('name')}")
    recipes = ROOT / "resources/recipes/recipes.json"
    for prof, t in json.loads(recipes.read_text(encoding="utf-8")).get("trades", {}).items():
        d = t.get("display", "")
        if d and is_text(d):
            found.setdefault(d, []).append(f"{recipes.relative_to(ROOT)}:trades.{prof}")
    return found


def load_en() -> dict:
    return json.loads(EN.read_text(encoding="utf-8")) if EN.exists() else {}


def main() -> int:
    cmd = sys.argv[1] if len(sys.argv) > 1 else "missing"
    code, unwrapped = code_texts()
    data = data_texts()
    texts = {**code}
    for k, v in data.items():
        texts.setdefault(k, []).extend(v)
    en = load_en()
    missing = {k: v for k, v in texts.items() if k not in en}
    if cmd == "missing":
        for k, v in sorted(missing.items(), key=lambda kv: kv[1][0]):
            print(json.dumps(k, ensure_ascii=False), "   #", v[0], f"(+{len(v) - 1})" if len(v) > 1 else "")
        print(f"-- {len(missing)} of {len(texts)} texts have no English version", file=sys.stderr)
        return 0
    if cmd == "unused":
        for k in sorted(set(en) - set(texts)):
            print(json.dumps(k, ensure_ascii=False))
        return 0
    if cmd == "check":
        bad = 0
        for k, v in sorted(missing.items(), key=lambda kv: kv[1][0]):
            print(f"no English version: {json.dumps(k, ensure_ascii=False)} ({v[0]})")
            bad += 1
        for where, s in unwrapped:
            print(f"formatted text not passed through tr(): {json.dumps(s, ensure_ascii=False)} ({where})")
            bad += 1
        empty = [k for k, v in en.items() if not str(v).strip()]
        for k in empty:
            print(f"empty English version: {json.dumps(k, ensure_ascii=False)}")
            bad += 1
        for k, v in en.items():
            a = sorted(re.findall(r"%[-+0-9.]*[sdfxi%]", k))
            b = sorted(re.findall(r"%[-+0-9.]*[sdfxi%]", str(v)))
            if a != b:
                print(f"placeholders differ: {json.dumps(k, ensure_ascii=False)} -> {json.dumps(v, ensure_ascii=False)}")
                bad += 1
        print(f"i18n check: {len(texts)} texts, {len(en)} English entries, {bad} problem(s)")
        return 1 if bad else 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main())
