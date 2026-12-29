#!/usr/bin/env python3
"""Wraps the Web export's game data (index.pck) in a JSON file, base64-encoded.

Some hosts, such as Claude artifacts, serve unknown binary types like .pck only
as downloads, which not every visitor can fetch; JSON is served to everyone.
web/shell.html loads index.pck.json and hands the bytes to the engine.

Usage: python3 tools/web_pack.py [build/web]
"""
import base64
import json
import pathlib
import sys

out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "build/web")
pck = out / "index.pck"
data = pck.read_bytes()
if data[:4] != b"GDPC":
    sys.exit(f"{pck} is not a Godot pack")
doc = {"format": "godot-pck-base64", "size": len(data), "data": base64.b64encode(data).decode("ascii")}
dest = out / "index.pck.json"
dest.write_text(json.dumps(doc), encoding="ascii")
print(f"{dest}: {dest.stat().st_size} bytes for a {len(data)}-byte pack")
