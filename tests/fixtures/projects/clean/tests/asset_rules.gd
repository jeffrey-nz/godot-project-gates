extends RefCounted
## The project's own asset rule (project_gates.json assets.extra): at least two flags.


static func check(c: GateAssetCheck) -> void:
	var flags := 0
	for f in DirAccess.get_files_at("res://assets/flags"):
		if f.ends_with(".svg"):
			flags += 1
	if flags < 2:
		c.fail("res://assets/flags holds %d flags; the game needs 2" % flags)
	print("  the project's own rule ran (%d flags)" % flags)
