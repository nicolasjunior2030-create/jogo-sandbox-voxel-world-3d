#!/usr/bin/env python3
"""Lists what an exported Godot 4 pack (.pck) holds and checks it against the project.

For every script the export compiled (.gdc) it checks that its source (.gd) is
in the project, and for every imported resource it checks that the source asset
exists. It reads the plain pack format (versions 2 and 3, without encryption).

Usage: python3 tools/pck_audit.py [build/web/index.pck] [project folder]
"""
import collections
import pathlib
import struct
import sys

pck_path = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "build/web/index.pck")
root = pathlib.Path(sys.argv[2] if len(sys.argv) > 2 else ".")


def read_pck(path: pathlib.Path) -> tuple[dict, list[tuple[str, int]]]:
    data = path.read_bytes()
    if data[:4] != b"GDPC":
        sys.exit(f"{path} is not a Godot pack")
    version, major, minor, patch, flags = struct.unpack_from("<5I", data, 4)
    pos = 24
    file_base = struct.unpack_from("<Q", data, pos)[0]
    pos += 8
    if version >= 3:
        dir_offset = struct.unpack_from("<Q", data, pos)[0]
        pos = dir_offset
    else:
        pos += 16 * 4  # reserved
    if flags & 1:
        sys.exit("the pack directory is encrypted")
    (count,) = struct.unpack_from("<I", data, pos)
    pos += 4
    files = []
    for _ in range(count):
        (name_len,) = struct.unpack_from("<I", data, pos)
        pos += 4
        name = data[pos:pos + name_len].rstrip(b"\0").decode("utf-8")
        pos += name_len
        _offset, size = struct.unpack_from("<QQ", data, pos)
        pos += 16 + 16 + 4  # offset, size, md5, flags
        files.append((name, size))
    info = {"pack_version": version, "godot": f"{major}.{minor}.{patch}", "file_base": file_base}
    return info, files


info, files = read_pck(pck_path)
print(f"{pck_path}: pack format {info['pack_version']}, Godot {info['godot']}, {len(files)} files")

by_kind = collections.Counter()
for name, _size in files:
    by_kind[pathlib.PurePosixPath(name).suffix or "(none)"] += 1
print("by extension:", ", ".join(f"{ext} {n}" for ext, n in by_kind.most_common()))

problems = []
scripts = [n for n, _ in files if n.endswith(".gdc")]
for name in scripts:
    source = root / name.removeprefix("res://").removesuffix(".gdc")
    source = source.with_suffix(".gd")
    if not source.exists():
        problems.append(f"compiled script without source: {name}")
print(f"compiled scripts: {len(scripts)}, all with source: {not any('script' in p for p in problems)}")

imports = [n for n, _ in files if n.endswith(".import")]
for name in imports:
    source = root / name.removeprefix("res://").removesuffix(".import")
    if not source.exists():
        problems.append(f"imported resource without source asset: {name}")
print(f"imported resources: {len(imports)}")

project_scripts = sorted(p.relative_to(root).as_posix() for p in root.rglob("*.gd")
                         if not any(part in {"tests", "tools", "build", ".godot"} for part in p.relative_to(root).parts))
packed = {n.removeprefix("res://").removesuffix("c") for n in scripts}
left_out = [s for s in project_scripts if s not in packed]
print(f"project scripts: {len(project_scripts)}, not in the pack: {len(left_out)}")
problems += [f"script left out of the pack: {s}" for s in left_out]

for p in problems:
    print("PROBLEM:", p)
sys.exit(1 if problems else 0)
