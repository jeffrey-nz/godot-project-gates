extends RefCounted
## The project's own asset rule (project_gates.json assets.extra), which fails.


static func check(c: GateAssetCheck) -> void:
	c.fail("the project's own rule: res://assets holds no title card")
