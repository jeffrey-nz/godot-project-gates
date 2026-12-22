class_name GateScriptCheck
extends RefCounted
## GateScriptCheck: every script compiles. A test loads only what it tests, so a type error in a
## screen no test opens shows up as a blank window on a player's machine, not as a failed test.
## Run by check_scripts.gd.
##
## Each script is loaded with CACHE_MODE_IGNORE and asked can_instantiate(). The walk is
## recursive and starts deferred (autoloads are global names only once the tree is up, so a
## script naming one would not compile from _init). Folders that do not exist are skipped. A
## script that is executing is never reloaded: loading a running script again with
## CACHE_MODE_IGNORE breaks the VM ("Bad address index"), so the checker's own scripts are
## skipped too. They compiled: they are running. With no folders configured it walks the whole
## project, so a new folder is never left out.

var checked := 0
var bad: Array[String] = []
var skip: Array[String] = []
## Scripts executing now (the runner, this class, the config reader): never reloaded.
var running: Array[String] = []


func _init() -> void:
	running.append((get_script() as Script).resource_path)
	running.append((GatesConfig as Script).resource_path)


## Check every .gd under each of `dirs` (recursively), skipping `skip` prefixes, folders holding a
## .gdignore or another project.godot, and dot folders. Returns the failures.
func run(dirs: Array[String]) -> Array[String]:
	for d in dirs:
		_walk(d)
	return bad


func _walk(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir) or _skipped(dir):
		return
	if FileAccess.file_exists(dir.path_join(".gdignore")):
		return
	if dir != "res://" and FileAccess.file_exists(dir.path_join("project.godot")):
		return
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			check_one(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		if d.begins_with("."):
			continue
		_walk(dir.path_join(d))


func _skipped(path: String) -> bool:
	for s in skip:
		if path.begins_with(s):
			return true
	return false


func check_one(path: String) -> bool:
	if running.has(path) or _skipped(path):
		return true
	checked += 1
	var s: GDScript = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
	if s == null or not s.can_instantiate():
		bad.append(path)
		print("  FAIL  %s does not compile" % path)
		return false
	return true
