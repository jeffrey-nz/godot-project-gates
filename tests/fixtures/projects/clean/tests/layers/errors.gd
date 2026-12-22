extends GateTestLayer
## A planted fault, run only when named: a script error part-way. The check after it never runs,
## nothing counts as failed, and the runner's own summary says PASS.


func _init() -> void:
	layer_name = "errors"
	runs_by_default = false


func run() -> void:
	check(true, "reached before the error")
	var nothing: Node = null
	nothing.queue_free()
	check(false, "never reached")
