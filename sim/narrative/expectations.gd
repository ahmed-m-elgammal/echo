class_name Expectations
extends RefCounted
## D7: an absence is an event. An authored expectation carries a deadline; when
## the deadline passes without a satisfying event, the checkpoint commits
## expectation_failed with a direct edge to whatever created the expectation,
## or to the authored state when the episode opened with it.
##
## The words come from data/world/event_text.json, not from this file: the
## loader refuses to start when a template is missing, which is the
## render-template lint docs/02 asks for.

var _open: Dictionary = {}
var _met: Array = []
var _clock: Clock
var _names: Dictionary
var _templates: Dictionary
var _notability: int


func _init(db: ContentDb, clock: Clock, names: Dictionary) -> void:
	_clock = clock
	_names = names
	_notability = db.tuning_int("notability_expectation_failed")
	_templates = db.event_texts()
	for row in db.episode()["expectations"]:
		var record := {
			"id": String(row["id"]),
			"who": String(row["who"]),
			"what": String(row["what"]),
			"subject": String(row["subject"]) if row.has("subject") and row["subject"] != null else "",
			"by_t": db.minutes_to_ticks(int(row["by_t"])),
			"on_met": String(row["on_met"]) if row.has("on_met") and row["on_met"] != null else "",
			"confidence": int(row["confidence"]),
			"source_event": String(row["source_event"]) if row.has("source_event") and row["source_event"] != null else "",
		}
		_open[record["id"]] = record
		clock.schedule(int(record["by_t"]), Clock.Phase.CONSEQUENCE, Clock.Band.MAINTENANCE,
			{"kind": "expectation_deadline", "expectation": String(record["id"])})


## The record fields for the failure, or {} when the expectation was already
## met or cancelled. The caller commits it, so this file never writes the log.
func fire(expectation_id: String, item: Dictionary) -> Dictionary:
	if not _open.has(expectation_id):
		return {}
	var record: Dictionary = _open[expectation_id]
	_open.erase(expectation_id)
	var direct: Array = []
	if String(record["source_event"]) != "":
		direct.append({"event": String(record["source_event"]), "kind": "trigger"})
	return {
		"t": int(item["t"]),
		"seq": int(item["seq"]),
		"type": "expectation_failed",
		"actor": String(record["who"]),
		"target": null if String(record["subject"]) == "" else String(record["subject"]),
		"cause": {"direct": direct},
		"effects": [],
		"notability": _notability,
		"text": render(record),
		"mechanism": "expectation@v1",
		"provenance": "observed",
		"visibility": "private",
		"inputs": {
			"by_t": {"value": int(record["by_t"]), "from_event": null},
			"confidence": {"value": int(record["confidence"]), "from_event": null},
			"authored_source": {"value": String(record["source_event"]) == "", "from_event": null},
		},
	}


func render(record: Dictionary) -> String:
	var template := String(_templates.get("expectation_failed:" + String(record["what"]), ""))
	if template == "":
		return ""
	return template.replace("{who}", String(_names.get(String(record["who"]), String(record["who"]))))


## Called for every committed event: an expectation whose declared event has
## happened is met, and a met expectation never fires.
func note_event(record: Dictionary) -> Array:
	var cancelled: Array = []
	for expectation_id in _open.keys():
		var expectation: Dictionary = _open[expectation_id]
		if String(expectation["on_met"]) == "" or String(expectation["on_met"]) != String(record["type"]):
			continue
		_met.append(String(expectation_id))
		cancelled.append(String(expectation_id))
	for expectation_id in cancelled:
		_open.erase(expectation_id)
	return cancelled


func open_count() -> int:
	return _open.size()


func met() -> Array:
	return _met


func to_dict() -> Dictionary:
	var open_rows: Array = []
	for expectation_id in _open.keys():
		open_rows.append(_open[expectation_id].duplicate(true))
	open_rows.sort_custom(func(a, b): return String(a["id"]) < String(b["id"]))
	return {"open": open_rows, "met": _met.duplicate()}


func from_dict(data: Dictionary) -> void:
	_open = {}
	for row in data["open"]:
		_open[String(row["id"])] = row.duplicate(true)
	_met = data["met"].duplicate()
