#!/usr/bin/env python3
"""Builds the Web export as one HTML file that opens without a server.

The engine script, its two audio worklets, the WebAssembly binary and the game
data (index.pck) all go inside the page. The two binaries are gzip-compressed
and base64-encoded; web/shell.html unpacks them in the browser with
DecompressionStream and hands them to the engine, so nothing is fetched and the
file works when opened straight from the disk.

Run it after exporting the "Web" preset:
    godot --headless --path . --export-release "Web" build/web/index.html
    python3 tools/web_single.py [build/web] [build/VoxelWorld3D.html]
"""
import base64
import gzip
import pathlib
import re
import sys

src = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "build/web")
dest = pathlib.Path(sys.argv[2] if len(sys.argv) > 2 else "build/VoxelWorld3D.html")
html = (src / "index.html").read_text(encoding="utf-8")


def script_text(name: str) -> str:
    text = (src / name).read_text(encoding="utf-8")
    # Inside <script> the HTML parser stops at "</script" and treats "<!--" specially.
    if re.search(r"</script|<!--", text, re.I):
        sys.exit(f"{name} holds text that cannot be put inside a <script> element")
    return text


def packed(name: str) -> tuple[int, str]:
    data = (src / name).read_bytes()
    return len(data), base64.b64encode(gzip.compress(data, compresslevel=9, mtime=0)).decode("ascii")


blocks = []
for name, block_id in (("index.wasm", "vw-wasm"), ("index.pck", "vw-pck")):
    size, b64 = packed(name)
    blocks.append(f'<script type="application/octet-stream" id="{block_id}" data-size="{size}">{b64}</script>')
for name in ("index.audio.worklet.js", "index.audio.position.worklet.js"):
    blocks.append(f'<script type="text/plain" data-file="{name}">{script_text(name)}</script>')
blocks.append(f"<script>{script_text('index.js')}</script>")

engine_tag = '<script src="index.js"></script>'
if html.count(engine_tag) != 1:
    sys.exit(f"{src / 'index.html'} does not load index.js the expected way")
html = html.replace(engine_tag, "\n".join(blocks))
for name in ("index.icon.png", "index.apple-touch-icon.png"):
    icon = src / name
    if icon.exists():
        uri = "data:image/png;base64," + base64.b64encode(icon.read_bytes()).decode("ascii")
        html = html.replace(f'href="{name}"', f'href="{uri}"')

dest.parent.mkdir(parents=True, exist_ok=True)
dest.write_text(html, encoding="utf-8")
print(f"{dest}: {dest.stat().st_size / 1048576:.1f} MiB")
