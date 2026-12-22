extends GateTestLayer
## Runs only when named.


func _init() -> void:
	layer_name = "slow"
	runs_by_default = false


func run() -> void:
	check(true, "the slow layer ran")
