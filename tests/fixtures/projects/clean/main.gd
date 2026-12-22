extends Node
## A small project with nothing wrong: every path it names is on disk with that case, and in the
## exported pack.

const ICON := "res://assets/icon.svg"
const LEVELS := "res://data/levels.json"
const FLAGS := "res://assets/flags"
## Not a resource Godot imports: the presets' include_filter carries it into the pack.
const WORDS := "res://data/words.txt"


func icon() -> Texture2D:
	return load(ICON)


func flag(id: String) -> Texture2D:
	return load("res://assets/flags/flag_%s.svg" % id)


func other_flag() -> Texture2D:
	return load(FLAGS.path_join("flag_b.svg"))


func levels() -> Array:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(LEVELS))
	var doc: Dictionary = parsed
	var list: Array = doc["levels"]
	return list
