extends GateTestLayer
## GateScriptCheck: which scripts the walk reaches. A script that does not compile is planted in
## tests/fixtures/projects/faulty and checked from outside (tests/test_gates.py), because loading
## it here would print a script error into this run.

const GOOD := "extends RefCounted\n\n\nfunc two() -> int:\n\treturn 2\n"


func _init() -> void:
	layer_name = "scripts"


func run() -> void:
	var d := scratch_dir("walk")
	write_file(d.path_join("a.gd"), GOOD)
	write_file(d.path_join("sub/deeper/b.gd"), GOOD)
	write_file(d.path_join("notes.txt"), "not a script")
	write_file(d.path_join("ignored/.gdignore"), "")
	write_file(d.path_join("ignored/c.gd"), GOOD)
	write_file(d.path_join("nested/project.godot"), "config_version=5\n")
	write_file(d.path_join("nested/d.gd"), GOOD)
	write_file(d.path_join(".cache/e.gd"), GOOD)
	write_file(d.path_join("skipped/f.gd"), GOOD)
	write_file(d.path_join("running/g.gd"), GOOD)

	section("the walk")
	var c := GateScriptCheck.new()
	c.skip = [d.path_join("skipped")]
	c.running.append(d.path_join("running/g.gd"))
	var bad := c.run([d, d.path_join("not_there")])
	eq(bad, [] as Array[String], "good scripts compile")
	eq(c.checked, 2, "a.gd and sub/deeper/b.gd are checked; a .gdignore folder, another project, a dot folder, a skipped prefix, a running script and a folder that is not there are not")

	section("one script")
	var one := GateScriptCheck.new()
	check(one.check_one(d.path_join("a.gd")) and one.checked == 1, "check_one loads and counts it")
	one.skip = [d.path_join("sub")]
	check(one.check_one(d.path_join("sub/deeper/b.gd")) and one.checked == 1, "a skipped path is passed over, not counted")

	section("never reloaded")
	var own := GateScriptCheck.new()
	check(own.running.has("res://addons/project_gates/script_check.gd"), "the checker's own script")
	check(own.running.has("res://addons/project_gates/gates_config.gd"), "and the config reader, which is running too")
	rm_tree(d)
