extends SceneTree
## Every script in the project compiles (GateScriptCheck).
##
##   godot --headless --path . -s res://addons/project_gates/check_scripts.gd     exit 0 = all compile
##
## Folders: project_gates.json "scripts.dirs" (default: the whole project), less "scripts.skip".
## Run --import first, or class_name scripts are not registered.


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	if OS.get_cmdline_user_args().has("--help"):
		print("check_scripts: every .gd compiles. Folders from project_gates.json scripts.dirs.")
		quit(0)
		return
	var c := GateScriptCheck.new()
	c.running.append((get_script() as Script).resource_path)
	c.skip = GatesConfig.strings("scripts", "skip", [] as Array[String])
	c.run(GatesConfig.strings("scripts", "dirs", ["res://"] as Array[String]))
	print("  %s  every script compiles (%d)" % ["PASS" if c.bad.is_empty() else "FAIL", c.checked])
	quit(1 if not c.bad.is_empty() else 0)
