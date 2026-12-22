extends RefCounted
## The before_each hook (tests/project_gates.json layers.before_each): the runner calls it before
## every layer, so a project can put its world back between layers. This one only keeps a record.

static var calls: Array[String] = []


static func before_layer(layer_name: String) -> void:
	calls.append(layer_name)
