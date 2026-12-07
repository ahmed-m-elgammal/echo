class_name ContentDb
extends RefCounted
## The only code that reads data/: it parses, validates every record against the schema and
## hands them over. No IO (docs/04 invariant 3), no defaults, no fallbacks: a bad record or a
## missing file names itself, and a bad database hands out nothing. The event network, whose
## per-type numbers a rule event needs, is a different document and lives in its own file.

const WORLD_FILES := [
	{"file": "world/traits.json", "def": "trait"},
	{"file": "world/needs.json", "def": "need"},
	{"file": "world/actions.json", "def": "action"},
	{"file": "world/facts.json", "def": "fact"},
	{"file": "world/spaces.json", "def": "space"},
	{"file": "world/locations.json", "def": "location"},
	{"file": "world/objects.json", "def": "object"},
	{"file": "world/residents.json", "def": "resident"},
	{"file": "world/goals.json", "def": "goal"},
	{"file": "world/relationships.json", "def": "relationship"},
	{"file": "world/schedules.json", "def": "schedule"},
	{"file": "world/plans.json", "def": "plan"},
	{"file": "world/rules.json", "def": "rule"},
]
## Files the schema has no $defs entry for: loaded and named in the notices. Empty today.
const UNSCHEMAED_FILES: Array = []
const TUNING_FILE := "world/tuning.json"
const EVENT_TEXT_FILE := "world/event_text.json"
const EPISODE_PREFIX := "episodes/"
const EPISODE_SUFFIX := ".json"
const NETWORK_SUFFIX := ".event_network.json"
const MINUTES_PER_TICK := 60

var _text: Dictionary = {}
var _lines := ContentSourceMap.new()
var _check: SchemaCheck
var _records: Dictionary = {}
var _by_id: Dictionary = {}
var _episode: Dictionary = {}
var _tuning: Dictionary = {}
var _network := EventNetwork.new()
## Events the engine emits without content asking for them, so their line cannot be
## checked against an authored row.
const ENGINE_TEXTS := ["belief.updated:changed"]
var _event_texts: Dictionary = {}
var _errors: Array = []
var _notices: Array = []


## Returns {"ok", "errors", "notices"}; an issue is {file, line, path, message}.
func load_from(source: Dictionary, schema_text: String) -> Dictionary:
	_text = source.duplicate()
	_lines = ContentSourceMap.new()
	_records.clear()
	_by_id.clear()
	_episode = {}
	_tuning = {}
	_errors = []
	_notices = []
	var schema := _parse("schema/echo.schema.json", schema_text)
	if schema.is_empty():
		return _result()
	_check = SchemaCheck.new(schema)
	for entry in WORLD_FILES:
		_load_manifest(String(entry["file"]), String(entry["def"]))
	for rel in UNSCHEMAED_FILES:
		_notices.append(_issue(String(rel), 1, "", "loaded without a schema definition: add a $defs entry"))
		_load_manifest(String(rel), "")
	_load_episode()
	for problem in _network.read(_text):
		_at(String(problem["file"]), String(problem["path"]), String(problem["message"]))

	_load_tuning()
	_load_event_texts()
	if _errors.is_empty():
		_index()
	else:
		_records.clear()
		_by_id.clear()
	return _result()


## The network's per-type numbers: the one authored source a rule event's notability has.
func network() -> EventNetwork:
	return _network
func ok() -> bool:
	return _errors.is_empty()

func errors() -> Array:
	return _errors

func notices() -> Array:
	return _notices

func episode() -> Dictionary:
	return _episode

func episode_id() -> String:
	return String(_episode.get("id", ""))


func clock_end_t() -> int:
	return int(_episode["clock_end_t"]) * MINUTES_PER_TICK


func tuning_int(key: String) -> int:
	return int(_tuning[key])


func tuning_block(key: String) -> Dictionary:
	return _tuning.get(key, {})


## Template for one event, keyed by type and subject token. "" is already refused.
func event_text(event_type: String, key: String) -> String:
	return String(_event_texts.get("%s:%s" % [event_type, key], ""))


func event_texts() -> Dictionary:
	return _event_texts


func records(family: String) -> Array:
	return _records.get(family, [])


func by_id(family: String, id: String) -> Dictionary:
	var table: Dictionary = _by_id.get(family, {})
	return table.get(id, {})


func has(family: String, id: String) -> bool:
	var table: Dictionary = _by_id.get(family, {})
	return table.has(id)


func ids(family: String) -> Array:
	var table: Dictionary = _by_id.get(family, {})
	return table.keys()


func minutes_to_ticks(minutes: int) -> int:
	return minutes * MINUTES_PER_TICK


func format_issue(issue: Dictionary) -> String:
	return "%s:%d: %s%s" % [
		issue["file"], int(issue["line"]),
		("" if String(issue["path"]) == "" else String(issue["path"]) + ": "),
		issue["message"],
	]


func _load_manifest(rel: String, def_name: String) -> void:
	if not _text.has(rel):
		_errors.append(_issue(rel, 0, "", "file is missing from the content source"))
		return
	var text := String(_text[rel])
	var doc := _parse(rel, text)
	if doc.is_empty():
		return
	_lines.add_file(rel, text)
	for problem in _check.validate_def("", doc):
		_at(rel, String(problem["path"]), String(problem["message"]))
	if not _errors.is_empty():
		return
	var payload: Variant = doc["payload"]
	if not (payload is Array):
		_errors.append(_issue(rel, 1, "payload", "payload must be an array for this file"))
		return
	var rows: Array = payload
	for i in rows.size():
		if not (rows[i] is Dictionary):
			_errors.append(_issue(rel, _lines.span_line(rel, i), "payload[%d]" % i, "record must be an object"))
			continue
		if def_name == "":
			continue
		for problem in _check.validate_def(def_name, rows[i]):
			_at(rel, "payload[%d].%s" % [i, String(problem["path"])], String(problem["message"]))
	if def_name == "":
		_records[rel] = rows.duplicate()
	else:
		_records[def_name] = rows.duplicate()


func _load_episode() -> void:
	var found := 0
	for rel in _text.keys():
		var name := String(rel)
		if not name.begins_with(EPISODE_PREFIX) or not name.ends_with(EPISODE_SUFFIX):
			continue
		if name.ends_with(NETWORK_SUFFIX):
			continue
		found += 1
		var text := String(_text[rel])
		var doc := _parse(name, text)
		if doc.is_empty():
			continue
		_lines.add_file(name, text)
		for problem in _check.validate_def("episode", doc.get("payload", {})):
			_at(name, "payload.%s" % String(problem["path"]), String(problem["message"]))
		_episode = doc.get("payload", {})
		_episode["_file"] = name
	if found == 0:
		_errors.append(_issue(EPISODE_PREFIX, 0, "", "no episode file found in the content source"))


func _load_tuning() -> void:
	if not _text.has(TUNING_FILE):
		_errors.append(_issue(TUNING_FILE, 0, "", "tuning file is missing from the content source"))
		return
	var text := String(_text[TUNING_FILE])
	var doc := _parse(TUNING_FILE, text)
	if doc.is_empty():
		return
	_lines.add_file(TUNING_FILE, text)
	for problem in _check.validate_def("", doc):
		_at(TUNING_FILE, String(problem["path"]), String(problem["message"]))
	var payload: Variant = doc.get("payload", {})
	if not (payload is Dictionary):
		_errors.append(_issue(TUNING_FILE, 1, "payload", "tuning payload must be an object"))
		return
	for problem in _check.validate_def("tuning", payload):
		_at(TUNING_FILE, ContentSourceMap.payload_path(String(problem["path"])), String(problem["message"]))
	_tuning = payload


func _load_event_texts() -> void:
	_event_texts = {}
	if not _text.has(EVENT_TEXT_FILE):
		_errors.append(_issue(EVENT_TEXT_FILE, 0, "", "event text file is missing from the content source"))
		return
	var text := String(_text[EVENT_TEXT_FILE])
	var doc := _parse(EVENT_TEXT_FILE, text)
	if doc.is_empty():
		return
	_lines.add_file(EVENT_TEXT_FILE, text)
	for problem in _check.validate_def("", doc):
		_at(EVENT_TEXT_FILE, String(problem["path"]), String(problem["message"]))
	var rows: Array = doc.get("payload", [])
	for i in rows.size():
		if not (rows[i] is Dictionary):
			continue
		var row: Dictionary = rows[i]
		for problem in _check.validate_def("event_text", row):
			var path := "payload[%d]" % i
			if String(problem["path"]) != "":
				path += "." + String(problem["path"])
			_at(EVENT_TEXT_FILE, path, String(problem["message"]))
		if row.has("event") and row.has("key"):
			_event_texts["%s:%s" % [row["event"], row["key"]]] = String(row.get("text", ""))
	for expectation in _episode.get("expectations", []):
		var key := "expectation_failed:%s" % String(expectation["what"])
		if not _event_texts.has(key):
			_errors.append(_issue(EVENT_TEXT_FILE, 1, key, "no event text for this expectation"))
	# The mechanisms the engine commits itself need a line too: a missing one is a
	for key in ENGINE_TEXTS:
		if not _event_texts.has(key):
			_errors.append(_issue(EVENT_TEXT_FILE, 1, key, "no event text for an event the engine emits"))


func _index() -> void:
	for entry in WORLD_FILES:
		_index_family(String(entry["def"]), _records.get(String(entry["def"]), []))
	for rel in UNSCHEMAED_FILES:
		_index_family(String(rel), _records.get(String(rel), []))
	for problem in ReferenceCheck.check(_by_id, _records, _episode.get("beats", []), EPISODE_PREFIX):
		_at(String(problem["file"]), String(problem["path"]), String(problem["message"]))
	if not _errors.is_empty():
		_records.clear()
		_by_id.clear()


func _index_family(family: String, rows: Array) -> void:
	var table := {}
	for row in rows:
		if row.has("id"):
			table[String(row["id"])] = row
	_by_id[family] = table


func _parse(rel: String, text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK:
		_errors.append(_issue(rel, json.get_error_line(), "", "invalid JSON: %s" % json.get_error_message()))
		return {}
	if not (json.data is Dictionary):
		_errors.append(_issue(rel, 1, "", "top level must be an object"))
		return {}
	return JsonNumbers.integral(json.data)


func _result() -> Dictionary:
	return {"ok": _errors.is_empty(), "errors": _errors, "notices": _notices}


func _issue(rel: String, line: int, path: String, message: String) -> Dictionary:
	return {"file": rel, "line": maxi(1, line), "path": path, "message": message}


func _at(rel: String, path: String, message: String) -> void:
	_errors.append(_issue(rel, _lines.line_of(rel, path), path, message))
