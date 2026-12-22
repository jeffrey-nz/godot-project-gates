extends GateTestLayer


func _init() -> void:
	layer_name = "unit"


func run() -> void:
	section("sums")
	eq(2 + 2, 4, "two and two")
	var hook: Script = load("res://tests/reset.gd")
	var calls: Array = hook.get("calls")
	check(calls.has("unit"), "before_each ran before this layer")
	note("words: %s" % ",".join(args))
