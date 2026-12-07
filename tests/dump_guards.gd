extends SceneTree
## Prints the engine's parsed guards as JSON and nothing else, so CI and the data
## validator read one reading of the content instead of two.
##
##   godot --headless --path . --script res://tests/dump_guards.gd
##
## Exits 1 when a guard does not parse, because a dump of a guard nobody could read is
## worse than no dump: a validator would then be checking the terms that survived.

const ContentFilesScript := preload("res://scripts/content_files.gd")


func _initialize() -> void:
	var files := ContentFilesScript.read_all()
	var rules: Array = JSON.parse_string(String(files["world/rules.json"]))["payload"]
	var dump := GuardDump.of(rules)
	dump["kinds"] = GuardDump.kinds(dump)
	print(JSON.stringify(dump))
	if not (dump["problems"] as Array).is_empty():
		printerr("guard dump refused: %s" % str(dump["problems"]))
		quit(1)
		return
	quit(0)
