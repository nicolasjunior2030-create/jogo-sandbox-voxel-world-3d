extends Node
## Simple logger: prints to stdout and keeps a rotating log file in user://logs.

var _file: FileAccess
var verbose := true


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute("user://logs")
	var path := "user://logs/latest.log"
	if FileAccess.file_exists(path):
		DirAccess.rename_absolute(path, "user://logs/previous.log")
	_file = FileAccess.open(path, FileAccess.WRITE)
	info("Voxel World 3D %s - log started (%s)" % [ProjectSettings.get_setting("application/config/version", "?"), Time.get_datetime_string_from_system()])


func info(msg: String) -> void:
	_write("INFO", msg)


func warn(msg: String) -> void:
	_write("WARN", msg)
	push_warning(msg)


func error(msg: String) -> void:
	_write("ERROR", msg)
	push_error(msg)


func debug(msg: String) -> void:
	if verbose:
		_write("DEBUG", msg)


func _write(level: String, msg: String) -> void:
	var line := "[%s] %s: %s" % [Time.get_time_string_from_system(), level, msg]
	print(line)
	if _file:
		_file.store_line(line)
		_file.flush()
