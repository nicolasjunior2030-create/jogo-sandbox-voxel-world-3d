extends Node
## Persistent storage of worlds.
## Layout: user://saves/<world_id>/world.json   (meta, players, time, objectives)
##                                 /<dimension>/c_<x>_<z>.bin  (modified chunks)
## Safe writes: data is written to *.tmp, verified, previous file kept as *.bak,
## then atomically renamed. Chunk files carry an MD5 checksum header.

const ROOT := "user://saves"
const MAGIC := "VWC1"
const FORMAT_VERSION := 1

var current_id := ""
var _dir_cache := ""


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ROOT)


func sanitize(name: String) -> String:
	var s := ""
	for c in name.strip_edges().to_lower():
		if (c >= "a" and c <= "z") or (c >= "0" and c <= "9"):
			s += c
		elif c == " " or c == "-" or c == "_":
			s += "_"
	if s.is_empty():
		s = "mundo"
	return s


func world_dir(id: String = "") -> String:
	return "%s/%s" % [ROOT, id if id != "" else current_id]


func set_current(id: String) -> void:
	current_id = id
	if id == "":
		_dir_cache = ""
		return
	_dir_cache = world_dir(id)
	DirAccess.make_dir_recursive_absolute(_dir_cache)


func unique_id(name: String) -> String:
	var base := sanitize(name)
	var id := base
	var n := 2
	while DirAccess.dir_exists_absolute(world_dir(id)):
		id = "%s_%d" % [base, n]
		n += 1
	return id


# ------------------------------------------------------------------ safe json
func write_json_safe(path: String, data: Variant) -> bool:
	var txt := JSON.stringify(data, "\t")
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		Log.error("save: cannot open %s (%s)" % [tmp, error_string(FileAccess.get_open_error())])
		return false
	f.store_string(txt)
	f.close()
	# verify
	var check = JSON.parse_string(FileAccess.get_file_as_string(tmp))
	if check == null:
		Log.error("save: verification failed for " + tmp)
		return false
	if FileAccess.file_exists(path):
		if FileAccess.file_exists(path + ".bak"):
			DirAccess.remove_absolute(path + ".bak")
		DirAccess.rename_absolute(path, path + ".bak")
	var err := DirAccess.rename_absolute(tmp, path)
	if err != OK:
		Log.error("save: rename failed %s" % error_string(err))
		return false
	return true


func read_json_safe(path: String) -> Variant:
	for p in [path, path + ".bak", path + ".tmp"]:
		if FileAccess.file_exists(p):
			var d = JSON.parse_string(FileAccess.get_file_as_string(p))
			if d != null:
				if p != path:
					Log.warn("save: recovered %s from %s" % [path, p])
				return d
	return null


# ------------------------------------------------------------------ worlds
func list_worlds() -> Array:
	var out: Array = []
	var d := DirAccess.open(ROOT)
	if d == null:
		return out
	for id in d.get_directories():
		var meta = read_json_safe("%s/%s/world.json" % [ROOT, id])
		if typeof(meta) == TYPE_DICTIONARY:
			meta["id"] = id
			out.append(meta)
	out.sort_custom(func(a, b): return float(a.get("last_played", 0)) > float(b.get("last_played", 0)))
	return out


func create_world(meta: Dictionary) -> String:
	var id := unique_id(meta.get("name", "Mundo"))
	set_current(id)
	meta["id"] = id
	meta["version"] = FORMAT_VERSION
	meta["created"] = Time.get_unix_time_from_system()
	meta["last_played"] = Time.get_unix_time_from_system()
	write_json_safe(world_dir(id) + "/world.json", meta)
	return id


func load_world_meta(id: String) -> Dictionary:
	var meta = read_json_safe(world_dir(id) + "/world.json")
	if typeof(meta) != TYPE_DICTIONARY:
		return {}
	meta["id"] = id
	return meta


func save_world_meta(meta: Dictionary) -> bool:
	meta["last_played"] = Time.get_unix_time_from_system()
	meta["version"] = FORMAT_VERSION
	return write_json_safe(world_dir(meta.get("id", current_id)) + "/world.json", meta)


func delete_world(id: String) -> void:
	_remove_recursive(world_dir(id))


func _remove_recursive(path: String) -> void:
	var d := DirAccess.open(path)
	if d == null:
		return
	for f in d.get_files():
		DirAccess.remove_absolute(path + "/" + f)
	for sub in d.get_directories():
		_remove_recursive(path + "/" + sub)
	DirAccess.remove_absolute(path)


# ------------------------------------------------------------------ chunks
func chunk_path(dim: String, key: Vector2i) -> String:
	return "%s/%s/c_%d_%d.bin" % [_dir_cache, dim, key.x, key.y]


func save_chunk(dim: String, ch: Chunk) -> bool:
	if current_id == "":
		return false
	DirAccess.make_dir_recursive_absolute("%s/%s" % [_dir_cache, dim])
	var data := ch.serialize()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(data)
	var digest := ctx.finish()
	var path := chunk_path(dim, ch.key)
	var tmp := path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		Log.error("save_chunk: cannot write " + tmp)
		return false
	f.store_buffer(MAGIC.to_ascii_buffer())
	f.store_buffer(digest)
	f.store_32(data.size())
	f.store_buffer(data)
	f.close()
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	return DirAccess.rename_absolute(tmp, path) == OK


## Thread-safe read. Returns empty array when missing or corrupted.
func load_chunk_bytes(dim: String, key: Vector2i) -> PackedByteArray:
	if current_id == "":
		return PackedByteArray()
	var path := chunk_path(dim, key)
	if not FileAccess.file_exists(path):
		return PackedByteArray()
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return PackedByteArray()
	var magic := f.get_buffer(4).get_string_from_ascii()
	if magic != MAGIC:
		return PackedByteArray()
	var digest := f.get_buffer(16)
	var size := f.get_32()
	var data := f.get_buffer(size)
	f.close()
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(data)
	if ctx.finish() != digest:
		Log.warn("Chunk checksum mismatch: " + path)
		return PackedByteArray()
	return data


func chunk_file_exists(dim: String, key: Vector2i) -> bool:
	return FileAccess.file_exists(chunk_path(dim, key))


func world_size_bytes(id: String) -> int:
	var total := 0
	var base := world_dir(id)
	var d := DirAccess.open(base)
	if d == null:
		return 0
	for f in d.get_files():
		var fa := FileAccess.open(base + "/" + f, FileAccess.READ)
		if fa:
			total += fa.get_length()
	for sub in d.get_directories():
		var sd := DirAccess.open(base + "/" + sub)
		if sd:
			total += sd.get_files().size() * 4096
	return total
