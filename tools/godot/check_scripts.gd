extends Node
## Compiles every GDScript in the project with the autoloads present and
## reports parse errors (run: godot --headless res://tools/godot/check_scripts.tscn).

func _ready() -> void:
	var files: Array[String] = []
	_collect("res://scripts", files)
	_collect("res://tools/godot", files)
	_collect("res://addons", files)
	var bad := 0
	for f in files:
		if f == get_script().resource_path or f.begins_with("res://scripts/autoload/"):
			continue  # already compiled (autoloads at startup, this runner)
		var s := ResourceLoader.load(f, "GDScript", ResourceLoader.CACHE_MODE_IGNORE) as GDScript
		var err := ERR_PARSE_ERROR if s == null else s.reload()
		if err != OK and err != ERR_ALREADY_IN_USE:
			bad += 1
			print("FAIL ", f, " (", error_string(err), ")")
	print("checked %d scripts, %d failed" % [files.size(), bad])
	get_tree().quit(1 if bad > 0 else 0)


func _collect(dir: String, out: Array[String]) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for sub in d.get_directories():
		_collect(dir.path_join(sub), out)
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
