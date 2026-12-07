class_name ContentFiles
extends RefCounted
## The only code that opens a data file. docs/04 invariant 3 keeps file IO out of
## the simulation, so the layer reads data/ once and hands the texts to
## EchoSim.create. Nothing else in scripts/ or tests/ reads data/ directly.

const ROOT := "res://data/"
const SCHEMA := "schema/echo.schema.json"
const DIRS := ["world", "episodes"]


## Every data file, keyed by its path relative to data/. An unreadable file is
## an empty string rather than a silent skip, so ContentDb reports it as a
## missing file with the path a designer needs.
static func read_all() -> Dictionary:
	var out := {}
	out[SCHEMA] = _read(ROOT + SCHEMA)
	for dir_name in DIRS:
		var dir := DirAccess.open(ROOT + dir_name)
		if dir == null:
			continue
		for file_name in dir.get_files():
			if not file_name.ends_with(".json"):
				continue
			out["%s/%s" % [dir_name, file_name]] = _read("%s%s/%s" % [ROOT, dir_name, file_name])
	return out


static func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	return file.get_as_text()
