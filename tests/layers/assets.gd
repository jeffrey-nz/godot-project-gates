extends GateTestLayer
## GateAssetCheck on this repo's own fixtures. The faults that have to sit at a project's root (an
## output folder without a .gdignore, a leftover folder) are planted in
## tests/fixtures/projects/faulty and checked from outside (tests/test_gates.py).

const FIXTURES := "res://tests/fixtures"


func _init() -> void:
	layer_name = "assets"


func run() -> void:
	section("exact case (a disk that ignores case answers for either spelling; this does not)")
	check(GateAssetCheck.exists_exact(FIXTURES.path_join("Mixed_Case.txt")), "the name as it is on disk")
	check(not GateAssetCheck.exists_exact(FIXTURES.path_join("mixed_case.txt")), "the same name in other case is NOT there")
	check(not GateAssetCheck.exists_exact("res://tests/Fixtures/Mixed_Case.txt"), "a folder in the wrong case is caught too")
	check(GateAssetCheck.exists_exact(FIXTURES + "/"), "a folder, with its slash")
	check(GateAssetCheck.exists_exact("res://"), "the root")
	check(not GateAssetCheck.exists_exact(FIXTURES.path_join("nothing.txt")), "a file that is not there")
	note("on this disk FileAccess.file_exists says %s to the wrong-case name" % FileAccess.file_exists(FIXTURES.path_join("mixed_case.txt")))

	section("paths written in the code")
	var good := _check()
	good.sources = [FIXTURES.path_join("sources")]
	good.check_paths()
	eq(good.failures, [] as Array[String], "every path in tests/fixtures/sources is on disk with that case")
	eq(good.counts.get("paths", 0), 3, "three paths: two files and a built name, checked as its folder")
	note("(the FAIL lines below are planted faults)")
	var wrong := _check()
	wrong.sources = [FIXTURES.path_join("wrong_case")]
	wrong.check_paths()
	eq(wrong.failures, ["res://tests/fixtures/wrong_case/names.gd names res://Tests/fixtures/Mixed_Case.txt, which is not on disk with that case"] as Array[String],
			"a wrong-case path is named, with the file that wrote it")
	var skipped := _check()
	skipped.sources = [FIXTURES.path_join("wrong_case")]
	skipped.skip = [FIXTURES.path_join("wrong_case")]
	skipped.check_paths()
	eq(skipped.failures, [] as Array[String], "a skipped folder is not scanned")
	var ignored := _check()
	ignored.sources = [FIXTURES.path_join("projects")]
	ignored.check_paths()
	eq(ignored.counts.get("paths", -1), 0, "a folder holding a .gdignore is not scanned")
	check(good.addon_root() == "res://addons/project_gates", "the add-on's own folder is left out of the scan")

	section("needed files and lower-case folders")
	var need := _check()
	need.needed = [FIXTURES.path_join("Mixed_Case.txt"), FIXTURES.path_join("mixed_case.txt")]
	need.lower_case_dirs = [FIXTURES, FIXTURES.path_join("assets"), FIXTURES.path_join("not_there")]
	need.check_needed()
	eq(need.failures, [
		"res://tests/fixtures/mixed_case.txt is missing (or not with that case)",
		"res://tests/fixtures/Mixed_Case.txt is not lower case",
	] as Array[String], "a needed file in the wrong case, and a capital in a lower-case folder")

	section("imports")
	var loads := _check()
	loads.load_dirs = [FIXTURES.path_join("assets"), FIXTURES.path_join("not_there")]
	loads.check_loads()
	eq(loads.failures, [] as Array[String], "the imported picture loads")
	eq(loads.counts.get("loads", 0), 1, "one imported file")
	var bare := _check()
	bare.load_dirs = [FIXTURES]
	bare.load_skip_ext = []
	bare.skip = [FIXTURES.path_join("sources"), FIXTURES.path_join("wrong_case")]
	bare.check_loads()
	eq(bare.failures, ["res://tests/fixtures/Mixed_Case.txt has no import: Godot never imported it, so it does not ship"] as Array[String],
			"a file with no import is named (and .txt is checked only because load_skip_ext was emptied)")

	section("leftovers")
	var left := _check()
	left.check_unity_leftovers()
	eq(left.failures, [] as Array[String], "this repo has no leftover folders, .meta files or bare output folders")

	section("the project's own rule")
	var real := GatesConfig.data()
	GatesConfig.use({"assets": {"sources": [], "root_files": [], "load_dirs": [], "extra": "res://tests/not_there.gd"}})
	var extra := GateAssetCheck.new()
	extra.configure()
	check(not extra.run_all(), "run_all fails when assets.extra names a script that is not there")
	eq(extra.failures, ["assets.extra names res://tests/not_there.gd, which is not there"] as Array[String], "...and says so")
	GatesConfig.use(real)


func _check() -> GateAssetCheck:
	var c := GateAssetCheck.new()
	c.root_files = []
	return c
