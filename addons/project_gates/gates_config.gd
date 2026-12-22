class_name GatesConfig
extends RefCounted
## GatesConfig: a project's settings for the gates, from a JSON file. Every key is optional; a
## project with no file gets the defaults each gate documents.
##
##   {
##     "scripts": {"dirs": ["res://game", "res://ui"], "skip": ["res://tools"]},
##     "assets":  {"sources": [...], "root_files": [...], "unity_dirs": [...], "output_dirs": [...],
##                 "needed": [...], "lower_case_dirs": ["res://assets/art"],
##                 "load_dirs": ["res://assets"], "load_skip_ext": ["json", "txt", "md"],
##                 "skip": [...], "extra": "res://tests/asset_rules.gd"},
##     "layers":  {"dirs": ["res://tests/layers"], "groups": {"quick": ["unit", "rules"]},
##                 "before_each": "res://tests/reset.gd"},
##     "export":  {...}     read by tools/check_export.py, not by the GDScript gates
##   }

## Where the file is looked for: the project's tests/ folder, then the project root.
const PATHS: Array[String] = ["res://tests/project_gates.json", "res://project_gates.json"]

static var _data := {}
static var _read := false


static func data() -> Dictionary:
	if not _read:
		_read = true
		for p in PATHS:
			if not FileAccess.file_exists(p):
				continue
			var v: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
			if v is Dictionary:
				_data = v
			else:
				push_warning("GatesConfig: %s is not a JSON object; using the defaults" % p)
			break
	return _data


## One section ({} when absent).
static func section(name: String) -> Dictionary:
	var v: Variant = data().get(name, {})
	return v if v is Dictionary else {}


## A list of strings from a section, or `fallback`.
static func strings(sec: String, key: String, fallback: Array[String]) -> Array[String]:
	var v: Variant = section(sec).get(key, null)
	if not v is Array:
		return fallback
	var out: Array[String] = []
	for s: Variant in v:
		out.append(str(s))
	return out


static func string(sec: String, key: String, fallback := "") -> String:
	return str(section(sec).get(key, fallback))


## Use these settings instead of the file (tests of the gates themselves).
static func use(d: Dictionary) -> void:
	_data = d
	_read = true
