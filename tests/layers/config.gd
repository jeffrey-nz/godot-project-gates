extends GateTestLayer
## GatesConfig: sections, lists and strings from the JSON file, and the fallbacks.


func _init() -> void:
	layer_name = "config"


func run() -> void:
	var real := GatesConfig.data()

	section("the file")
	check(FileAccess.file_exists(GatesConfig.PATHS[0]), "this repo's settings are at %s" % GatesConfig.PATHS[0])
	eq(GatesConfig.strings("layers", "dirs", [] as Array[String]), ["res://tests/layers"] as Array[String], "layers.dirs is read from it")
	eq(GatesConfig.string("layers", "before_each"), "res://tests/reset.gd", "layers.before_each too")

	section("given settings")
	GatesConfig.use({"scripts": {"dirs": ["res://a", 7], "skip": "not a list"}, "assets": "not a section", "layers": {"before_each": "res://x.gd"}})
	eq(GatesConfig.strings("scripts", "dirs", [] as Array[String]), ["res://a", "7"] as Array[String], "a list comes back as strings")
	eq(GatesConfig.strings("scripts", "skip", ["res://fallback"] as Array[String]), ["res://fallback"] as Array[String], "a value that is not a list gives the fallback")
	eq(GatesConfig.strings("scripts", "absent", ["res://fallback"] as Array[String]), ["res://fallback"] as Array[String], "so does a missing key")
	eq(GatesConfig.section("assets"), {}, "a section that is not an object reads as empty")
	eq(GatesConfig.section("nowhere"), {}, "so does a missing section")
	eq(GatesConfig.string("layers", "before_each"), "res://x.gd", "a string")
	eq(GatesConfig.string("layers", "absent", "fallback"), "fallback", "a missing string gives the fallback")

	section("no settings at all")
	GatesConfig.use({})
	var c := GateAssetCheck.new()
	c.configure()
	eq(c.sources, ["res://"] as Array[String], "the asset check scans the whole project")
	eq(c.load_dirs, ["res://assets"] as Array[String], "and loads what is under res://assets")
	check(c.output_dirs.has("logs") and c.output_dirs.has("builds"), "logs/ and builds/ are output folders")

	GatesConfig.use(real)
