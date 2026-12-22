extends GateTestLayer


func _init() -> void:
	layer_name = "failing"


func run() -> void:
	section("sums")
	eq(2 + 2, 5, "two and two")
	check(true, "the layer carries on after a failed check")
