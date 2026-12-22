extends GateTestLayer
## The runner's hook and the helpers a layer inherits.


func _init() -> void:
	layer_name = "helpers"


func run() -> void:
	section("the runner")
	var hook: Script = load("res://tests/reset.gd")
	var calls: Array = hook.get("calls")
	check(calls.has("helpers"), "before_each ran before this layer (tests/project_gates.json)")
	check(tree != null and root != null, "the layer is given the tree and its root")

	section("checks")
	var probe := GateTestLayer.new()
	check(probe.check(true, "") and probe.passed == 1 and probe.failed == 0, "a check that holds counts as passed")
	note("(the three FAIL lines below are planted: a probe layer's failed checks)")
	check(not probe.check(false, "planted") and probe.failed == 1, "a check that does not counts as failed")
	check(not probe.eq(1, 2, "planted") and probe.failed == 2, "eq compares")
	check(not probe.near(1.0, 2.0, 0.5, "planted") and probe.failed == 3, "near compares within a margin")
	check(probe.near(1.0, 1.4, 0.5, "") and probe.passed == 2, "...and passes inside it")

	section("files")
	var d := scratch_dir("x")
	check(d.begins_with("user://test_scratch/helpers"), "a scratch folder is under user://test_scratch/<layer>")
	write_file(d.path_join("a/b.txt"), "hello")
	check(FileAccess.file_exists(d.path_join("a/b.txt")), "write_file makes the folders")
	var raw := PackedByteArray([0, 255, 10, 13, 0])
	check(write_bytes(d.path_join("b/raw.bin"), raw), "write_bytes")
	eq(FileAccess.get_file_as_bytes(d.path_join("b/raw.bin")), raw, "...byte for byte, zeros and newlines too")
	write_file(d.path_join(".hidden"), "a dotfile")
	rm_tree(d)
	check(not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(d)), "rm_tree removes the folder, hidden files too")
	rm_tree(d)
	check(true, "rm_tree of a folder that is not there does nothing")

	section("waiting")
	var asks := [0]
	var held := await until(func() -> bool:
		asks[0] += 1
		return asks[0] >= 3, 2.0)
	check(held and asks[0] == 3, "until: frames until the condition holds (%d asks)" % asks[0])
	var t0 := Time.get_ticks_msec()
	check(not await until(func() -> bool: return false, 0.05), "...false when it never does")
	check(Time.get_ticks_msec() - t0 < 1000, "...after at most its seconds")
	var f0 := Engine.get_process_frames()
	await frames(3)
	check(Engine.get_process_frames() - f0 >= 2, "frames waits for process frames")
	var p0 := Engine.get_physics_frames()
	await ticks(2)
	check(Engine.get_physics_frames() - p0 >= 1, "ticks waits for physics frames")

	section("synthetic input")
	var down := touch_event(1, Vector2(3, 4), true)
	check(down.index == 1 and down.position == Vector2(3, 4) and down.pressed, "a touch")
	var drag := drag_event(2, Vector2(5, 6))
	check(drag.index == 2 and drag.position == Vector2(5, 6), "a drag")
	var click := click_event(Vector2(7, 8), true)
	check(click.button_index == MOUSE_BUTTON_LEFT and click.position == Vector2(7, 8) and click.pressed, "a click")

	section("readability")
	near(contrast(Color.BLACK, Color.WHITE), 21.0, 0.01, "black on white is 21:1")
	near(contrast(Color.WHITE, Color.WHITE), 1.0, 0.001, "white on white is 1:1")
