class_name GateTestLayer
extends RefCounted
## GateTestLayer: one layer of tests for the runner (run_tests.gd). A layer is a file in
## tests/layers/ that extends this, names itself in _init, and does its checks in run(). run() may
## await (a scenario steps real physics: `await frames(10)`).
##
##   extends GateTestLayer
##   func _init() -> void: layer_name = "unit"
##   func run() -> void:
##       section("the ladder")
##       check(Ladder.points(0) == 10, "the first rung pays 10")
##
## Helpers: scratch folders, writes (text and bytes), frame waits and until(cond, secs), synthetic
## touches and clicks, and WCAG contrast. `args` are the words after the layer's name on the
## command line.
##
## A failed check prints "    FAIL  [section] what"; the runner sums them. A layer that hits a
## SCRIPT ERROR stops where it was and its later checks never run: tools/gates.sh fails the run on
## the error line, because the counts alone say PASS.

var layer_name := "unnamed"
## Off: the layer runs only when named (a slow balance layer).
var runs_by_default := true
var tree: SceneTree
var root: Window
var args: PackedStringArray = []

var passed := 0
var failed := 0
var _section := ""


func run() -> void:
	pass


func section(title: String) -> void:
	_section = title
	print("  · %s" % title)


func check(ok: bool, what: String) -> bool:
	if ok:
		passed += 1
	else:
		failed += 1
		print("    FAIL  %s%s" % [("[%s] " % _section) if _section != "" else "", what])
	return ok


func eq(actual: Variant, expected: Variant, what: String) -> bool:
	return check(actual == expected, "%s: %s, expected %s" % [what, actual, expected])


func near(actual: float, expected: float, eps: float, what: String) -> bool:
	return check(absf(actual - expected) <= eps, "%s: %s, expected %s ±%s" % [what, actual, expected, eps])


func note(text: String) -> void:
	print("      %s" % text)


## Wait n physics ticks (scenarios).
func ticks(n: int) -> void:
	for i in n:
		await tree.physics_frame


## Wait n process frames. SceneTree.process_frame is emitted BEFORE the nodes' _process, so after
## frames(1) the nodes have not yet run that frame: wait one more to see what they did.
func frames(n: int) -> void:
	for i in n:
		await tree.process_frame


## Wait frames until `cond` holds, at most `secs` of real time. True when it held.
func until(cond: Callable, secs: float) -> bool:
	var t0 := Time.get_ticks_msec()
	while not cond.call():
		if Time.get_ticks_msec() - t0 >= secs * 1000.0:
			return false
		await tree.process_frame
	return true


# ── FILES ────────────────────────────────────────────────────────────────────────────────

## A fresh, empty folder for this layer under user://test_scratch/ (never the player's files).
func scratch_dir(sub := "") -> String:
	var d := "user://test_scratch".path_join(layer_name)
	if sub != "":
		d = d.path_join(sub)
	rm_tree(d)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(d))
	return d


## Remove a folder and everything in it, hidden files too (no-op when absent). DirAccess leaves
## hidden files out unless asked, so a helper without include_hidden leaves a dotfile and the
## folder behind, and the next run is not the fresh start it thinks it is.
static func rm_tree(dir: String) -> void:
	var abs_dir := ProjectSettings.globalize_path(dir) if dir.begins_with("user://") or dir.begins_with("res://") else dir
	var da := DirAccess.open(abs_dir)
	if da == null:
		return
	da.include_hidden = true
	da.include_navigational = false
	for f in da.get_files():
		DirAccess.remove_absolute(abs_dir.path_join(f))
	for d in da.get_directories():
		rm_tree(abs_dir.path_join(d))
	DirAccess.remove_absolute(abs_dir)


static func write_file(path: String, text: String) -> bool:
	var dir := path.get_base_dir()
	if dir != "":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir) if dir.begins_with("user://") else dir)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	return true


## Bytes to a file, as they are (a fixture: a truncated save). Makes the folders.
static func write_bytes(path: String, bytes: PackedByteArray) -> bool:
	var dir := path.get_base_dir()
	if dir != "":
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir) if dir.begins_with("user://") else dir)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(bytes)
	f.close()
	return true


# ── SYNTHETIC INPUT ──────────────────────────────────────────────────────────────────────

static func touch_event(index: int, at: Vector2, pressed: bool) -> InputEventScreenTouch:
	var t := InputEventScreenTouch.new()
	t.index = index
	t.position = at
	t.pressed = pressed
	return t


static func drag_event(index: int, at: Vector2) -> InputEventScreenDrag:
	var d := InputEventScreenDrag.new()
	d.index = index
	d.position = at
	return d


static func click_event(at: Vector2, pressed: bool, button := MOUSE_BUTTON_LEFT) -> InputEventMouseButton:
	var m := InputEventMouseButton.new()
	m.button_index = button
	m.position = at
	m.global_position = at
	m.pressed = pressed
	return m


## A tap through the real input path: down this frame, up the next.
func tap(at: Vector2, index := 0) -> void:
	Input.parse_input_event(touch_event(index, at, true))
	await tree.process_frame
	Input.parse_input_event(touch_event(index, at, false))
	await tree.process_frame


# ── READABILITY ──────────────────────────────────────────────────────────────────────────

## WCAG 2 contrast ratio between two colours (1..21). Body text wants 4.5, large text 3.
static func contrast(a: Color, b: Color) -> float:
	var la := _lum(a)
	var lb := _lum(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


static func _lum(c: Color) -> float:
	var ch: Array[float] = [c.r, c.g, c.b]
	var out: Array[float] = []
	for v in ch:
		out.append(v / 12.92 if v <= 0.03928 else pow((v + 0.055) / 1.055, 2.4))
	return 0.2126 * out[0] + 0.7152 * out[1] + 0.0722 * out[2]
