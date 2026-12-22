extends RefCounted

static var calls: Array[String] = []


static func before_layer(layer_name: String) -> void:
	calls.append(layer_name)
