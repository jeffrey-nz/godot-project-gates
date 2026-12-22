extends SceneTree
## The project's files are where its code looks for them, with that case (GateAssetCheck).
##
##   godot --headless --path . -s res://addons/project_gates/check_assets.gd     exit 0 = all passed
##
## Settings: project_gates.json "assets". Run --import first.


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	if OS.get_cmdline_user_args().has("--help"):
		print("check_assets: res:// paths exist with that case, no Unity leftovers, imports load. Settings: project_gates.json assets.")
		quit(0)
		return
	var c := GateAssetCheck.new()
	c.configure()
	var ok := c.run_all()
	print("  %s  assets" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)
