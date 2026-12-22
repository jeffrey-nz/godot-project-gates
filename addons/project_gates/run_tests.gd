extends SceneTree
## The headless tests: every layer in the project's layer folders (tests/layers by default). A
## layer is any .gd there that extends GateTestLayer: drop a file in and it runs, by default unless
## it sets runs_by_default = false.
##
##   godot --headless --path . -s res://addons/project_gates/run_tests.gd               every default layer
##   godot --headless --path . -s res://addons/project_gates/run_tests.gd -- unit rules   just those
##   ... -- reach singles      a layer and its words (the layer reads them as `args`)
##   ... -- quick              a group from project_gates.json "layers.groups"
##   ... -- --help             this text, and nothing is run
##
## Exit 0 means every check in every layer that ran passed; 1 that a check failed or a layer file
## does not load; 2 that a word names no layer. tools/gates.sh runs this after the compile and
## asset checks, and fails the run on any SCRIPT ERROR line, because a layer that errors part-way
## reports only the checks it reached.
##
## A layer that cannot instantiate fails the run. `before_each`, a script with a static
## before_layer(name), puts the world back between layers (a layer that leaves a setting changed
## breaks the next).

const DEFAULT_DIRS: Array[String] = ["res://tests/layers"]


func _init() -> void:
	_main.call_deferred()


func _main() -> void:
	var words: PackedStringArray = OS.get_cmdline_user_args()
	if words.has("--help") or words.has("-h"):
		print(FileAccess.get_file_as_string((get_script() as Script).resource_path).split("\n## Exit")[0])
		quit(0)
		return
	var dirs := GatesConfig.strings("layers", "dirs", DEFAULT_DIRS)
	var groups: Dictionary = GatesConfig.section("layers").get("groups", {})
	var hook_path := GatesConfig.string("layers", "before_each", "")
	var hook: Script = load(hook_path) if hook_path != "" and ResourceLoader.exists(hook_path) else null

	var all: Array[GateTestLayer] = []
	for dir in dirs:
		if not DirAccess.dir_exists_absolute(dir):
			continue
		var files := Array(DirAccess.get_files_at(dir))
		files.sort()
		for f: String in files:
			if not f.ends_with(".gd"):
				continue
			var script: GDScript = load(dir.path_join(f))
			if script == null or not script.can_instantiate():
				print("  FAIL  %s does not load" % dir.path_join(f))
				quit(1)
				return
			var obj: Variant = script.new()
			if not obj is GateTestLayer:
				continue                                   # a helper living beside the layers
			var layer: GateTestLayer = obj
			layer.tree = self
			layer.root = root
			all.append(layer)

	# Words: a layer's name starts a run, anything after it is its argument; a group stands for
	# its layers.
	var names := {}
	for l in all:
		names[l.layer_name] = l
	var expanded: Array[String] = []
	for w in words:
		if groups.has(w):
			for g: Variant in groups[w]:
				expanded.append(str(g))
		else:
			expanded.append(w)
	var runs: Array[GateTestLayer] = []
	for w in expanded:
		if names.has(w):
			runs.append(names[w])
		elif runs.is_empty():
			print("  FAIL  unknown layer: %s  (layers: %s)" % [w, ", ".join(PackedStringArray(names.keys()))])
			quit(2)
			return
		else:
			var last: GateTestLayer = runs[runs.size() - 1]
			last.args.append(w)
	if expanded.is_empty():
		for l in all:
			if l.runs_by_default:
				runs.append(l)

	var failed := 0
	var passed := 0
	var t_all := Time.get_ticks_msec()
	for layer in runs:
		print("%s" % layer.layer_name)
		if hook != null:
			hook.call("before_layer", layer.layer_name)
		var t0 := Time.get_ticks_msec()
		await layer.run()
		var secs := (Time.get_ticks_msec() - t0) / 1000.0
		print("  %s  %s: %d passed, %d failed (%.1f s)" % [
			"PASS" if layer.failed == 0 else "FAIL", layer.layer_name, layer.passed, layer.failed, secs])
		failed += layer.failed
		passed += layer.passed
	if runs.is_empty():
		print("  no layers matched %s" % [words])
	print("%s  %d checks, %d failed (%.1f s)" % ["PASS" if failed == 0 else "FAIL", passed + failed, failed,
			(Time.get_ticks_msec() - t_all) / 1000.0])
	quit(1 if failed > 0 else 0)
