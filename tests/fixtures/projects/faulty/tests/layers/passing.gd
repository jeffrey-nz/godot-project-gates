extends GateTestLayer


func _init() -> void:
	layer_name = "passing"


func run() -> void:
	check(true, "fine")
