class_name GateAssetCheck
extends RefCounted
## GateAssetCheck: the project's files are where its code looks for them, under the names it uses.
## Run by check_assets.gd.
##
## WHY THIS EXISTS. The disk of a Mac or a Windows PC ignores case; a phone's, a Linux server's and
## the inside of an exported pack do not. A checkout can keep a folder as `Assets/` while the code
## asks for `res://assets/...`: the editor, the tests and a desktop run all find the files, and the
## exported build does not. Nothing on the case-insensitive machine can see it by asking for the
## file, because asking by name is the thing that machine answers for either spelling.
##
## The checks:
##   1. every res:// path written in the code, the scenes, project.godot and export_presets.cfg
##      exists with exactly that case (each path component compared against the folder's
##      listing). A prefix the code joins an id onto ("res://.../icon_%s.svg" stops at the %) is
##      checked as its folder.
##   2. no Unity leftovers (Library/, ProjectSettings/, a capitalised Assets/ ...) and no .meta
##      files where Godot would import and export them (a folder holding .gdignore is never
##      imported, so it is no leftover); and output folders (logs/, builds/) that exist carry a
##      .gdignore, or every screenshot and export in them is imported into the game;
##   3. `needed`: files no res:// string names (found by an id) are on disk; folders in
##      `lower_case_dirs` hold only lower-case names (ids are lower case; a capital is a name no
##      code asks for);
##   4. every imported file under the load folders loads, no .import is left without its source,
##      and nothing there is left without an import (a file Godot never imported does not ship);
##   5. `extra`: the project's own rules, in a script with
##      `static func check(c: GateAssetCheck) -> void` that calls c.fail("...") for each fault.

var sources: Array[String] = ["res://"]
var root_files: Array[String] = ["res://project.godot", "res://export_presets.cfg"]
var unity_dirs: Array[String] = ["Library", "ProjectSettings", "UserSettings", "Packages", "Temp", "obj", "Assets", "Tools", "Builds", "Logs"]
var output_dirs: Array[String] = ["logs", "Logs", "builds"]
var needed: Array[String] = []
var lower_case_dirs: Array[String] = []
var load_dirs: Array[String] = ["res://assets"]
var load_skip_ext: Array[String] = ["json", "txt", "md", "cfg", "gdignore"]
var skip: Array[String] = []

var failures: Array[String] = []
var counts := {}


func fail(msg: String) -> void:
	failures.append(msg)
	print("  FAIL  " + msg)


## Read the settings from project_gates.json "assets".
func configure() -> void:
	sources = GatesConfig.strings("assets", "sources", sources)
	root_files = GatesConfig.strings("assets", "root_files", root_files)
	unity_dirs = GatesConfig.strings("assets", "unity_dirs", unity_dirs)
	output_dirs = GatesConfig.strings("assets", "output_dirs", output_dirs)
	needed = GatesConfig.strings("assets", "needed", needed)
	lower_case_dirs = GatesConfig.strings("assets", "lower_case_dirs", lower_case_dirs)
	load_dirs = GatesConfig.strings("assets", "load_dirs", load_dirs)
	load_skip_ext = GatesConfig.strings("assets", "load_skip_ext", load_skip_ext)
	skip = GatesConfig.strings("assets", "skip", skip)


func run_all() -> bool:
	check_paths()
	check_unity_leftovers()
	check_needed()
	check_loads()
	var extra := GatesConfig.string("assets", "extra", "")
	if extra != "":
		if not ResourceLoader.exists(extra):
			fail("assets.extra names %s, which is not there" % extra)
		else:
			var s: Script = load(extra)
			s.call("check", self)
	return failures.is_empty()


## Does `path` exist with exactly this case?
static func exists_exact(path: String) -> bool:
	var rel := path.trim_prefix("res://").trim_suffix("/")
	if rel.is_empty():
		return true
	var parts := rel.split("/")
	var at := "res://"
	for i in parts.size():
		var part := parts[i]
		var names: PackedStringArray = DirAccess.get_directories_at(at)
		if i == parts.size() - 1:
			names.append_array(DirAccess.get_files_at(at))
		if not names.has(part):
			return false
		at = at.path_join(part)
	return true


func _skipped(path: String) -> bool:
	for s in skip:
		if path.begins_with(s):
			return true
	return false


func check_paths() -> void:
	var files: PackedStringArray = []
	for dir in sources:
		if DirAccess.dir_exists_absolute(dir):
			_collect(dir, files)
	for f in root_files:
		if FileAccess.file_exists(f):
			files.append(f)
	var re := RegEx.create_from_string("\"(res://[^\"%*]*)")
	var seen := {}
	for f in files:
		var text := FileAccess.get_file_as_string(f)
		for m in re.search_all(text):
			var p := m.get_string(1)
			if seen.has(p):
				continue
			seen[p] = true
			if not p.ends_with("/") and not p.get_file().contains("."):
				p = p.get_base_dir()
			if p == "res:" or p == "res:/":
				continue
			if not exists_exact(p):
				fail("%s names %s, which is not on disk with that case" % [f, p])
	counts["paths"] = seen.size()
	print("  checked %d res:// paths in %d files" % [seen.size(), files.size()])


## This add-on's own folder (res://addons/project_gates): its res:// strings are examples and
## defaults, not paths the project uses, so the path scan leaves it out.
func addon_root() -> String:
	return (get_script() as Script).resource_path.get_base_dir()


func _collect(dir: String, out: PackedStringArray) -> void:
	if _skipped(dir) or FileAccess.file_exists(dir.path_join(".gdignore")) or dir == addon_root():
		return
	if dir != "res://" and FileAccess.file_exists(dir.path_join("project.godot")):
		return
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd") or f.ends_with(".tscn") or f.ends_with(".tres"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		if not d.begins_with("."):
			_collect(dir.path_join(d), out)


func check_unity_leftovers() -> void:
	_walk_unity("res://")


func _walk_unity(dir: String) -> void:
	if FileAccess.file_exists(dir.path_join(".gdignore")) or _skipped(dir):
		return
	if dir != "res://" and FileAccess.file_exists(dir.path_join("project.godot")):
		return
	for d in DirAccess.get_directories_at(dir):
		if d.begins_with(".") or FileAccess.file_exists(dir.path_join(d).path_join(".gdignore")):
			continue
		if dir == "res://" and output_dirs.has(d):
			fail("%s holds output (screenshots, exports) and has no .gdignore: Godot imports all of it" % dir.path_join(d))
			continue
		if dir == "res://" and unity_dirs.has(d):
			fail("%s is a Unity folder Godot would import and export; move it out" % dir.path_join(d))
			continue
		_walk_unity(dir.path_join(d))
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".meta"):
			fail("%s is a Unity .meta file" % dir.path_join(f))
			return


func check_needed() -> void:
	for p in needed:
		if not exists_exact(p):
			fail("%s is missing (or not with that case)" % p)
	for d in lower_case_dirs:
		if not DirAccess.dir_exists_absolute(d):
			continue
		for f in DirAccess.get_files_at(d):
			if f != f.to_lower():
				fail("%s is not lower case" % d.path_join(f))


func check_loads() -> void:
	var n := [0]
	for d in load_dirs:
		if DirAccess.dir_exists_absolute(d):
			_load_all(d, n)
	counts["loads"] = n[0]
	print("  %d imported files load" % n[0])


func _load_all(dir: String, n: Array) -> void:
	if FileAccess.file_exists(dir.path_join(".gdignore")) or _skipped(dir):
		return
	for f in DirAccess.get_files_at(dir):
		var ext := f.get_extension().to_lower()
		if f.begins_with(".") or ext == "import" or ext == "uid" or load_skip_ext.has(ext) or ext == "gd" or ext == "tscn" or ext == "tres":
			pass
		elif not FileAccess.file_exists(dir.path_join(f + ".import")):
			fail("%s has no import: Godot never imported it, so it does not ship" % dir.path_join(f))
		if ext != "import":
			continue
		var path := dir.path_join(f.trim_suffix(".import"))
		if not FileAccess.file_exists(path):
			fail("%s is left over: its source is gone" % (path + ".import"))
			continue
		if ResourceLoader.load(path) == null:
			fail("%s does not load" % path)
		n[0] += 1
	for d in DirAccess.get_directories_at(dir):
		if not d.begins_with("."):
			_load_all(dir.path_join(d), n)
