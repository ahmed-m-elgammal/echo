class_name EventRecord
extends RefCounted
## The shape of one committed event, and the cheap check the hot path runs on
## every commit. The full JSON Schema check is a test, not a per-event cost:
## this one is O(1) and allocates nothing unless the record is bad.
##
## The field set is the schema's eventRecord (docs/02, docs/07 D5). `notability`
## is the importance score; the memory layer's `salience` is a different number
## and does not appear here.

const REQUIRED := ["t", "type", "cause", "effects", "notability", "text"]
const ALLOWED := [
	"id", "t", "seq", "type", "actor", "target", "objects", "spaces", "cause",
	"knowledge_used", "effects", "perceivers", "text", "pinned", "pinned_reason",
	"cites", "pin_refs", "notability", "mechanism", "inputs", "trace",
	"provenance", "visibility",
]
const EDGE_KINDS := ["trigger", "precondition", "enables"]
const PROVENANCE := ["observed", "inferred", "interpreted", "intervened"]
const VISIBILITY := ["public", "private", "hidden"]
const MAX_NOTABILITY := 1000


## Builds a record in a stable key order. Optional fields are written only when
## the emitter supplied them, so a record never claims a value nobody chose.
static func build(fields: Dictionary) -> Dictionary:
	var record := {}
	for key in ALLOWED:
		if fields.has(key):
			record[key] = fields[key]
	return record


## "" when the record is committable, otherwise the first problem found.
static func check(record: Dictionary) -> String:
	for key in REQUIRED:
		if not record.has(key):
			return "missing required field '%s'" % key
	if record.has("id") and not is_event_id(String(record["id"])):
		return "id '%s' is not ev:NNNNNN" % record["id"]
	if typeof(record["t"]) != TYPE_INT:
		return "t must be an integer"
	if typeof(record["type"]) != TYPE_STRING or String(record["type"]) == "":
		return "type must be a non-empty string"
	if typeof(record["text"]) != TYPE_STRING:
		return "text must be a string"
	if typeof(record["notability"]) != TYPE_INT:
		return "notability must be an integer"
	if int(record["notability"]) < 0 or int(record["notability"]) > MAX_NOTABILITY:
		return "notability %d is outside 0..%d" % [int(record["notability"]), MAX_NOTABILITY]
	if not (record["effects"] is Array):
		return "effects must be an array"
	if not (record["cause"] is Dictionary):
		return "cause must be an object"
	var cause: Dictionary = record["cause"]
	if not (cause.get("direct", null) is Array):
		return "cause.direct must be an array"
	for edge in cause["direct"]:
		if not (edge is Dictionary) or not edge.has("event") or not edge.has("kind"):
			return "cause.direct entry needs event and kind"
		if not EDGE_KINDS.has(String(edge["kind"])):
			return "cause.direct kind '%s' is not one of %s" % [edge["kind"], str(EDGE_KINDS)]
	if record.has("provenance") and not PROVENANCE.has(String(record["provenance"])):
		return "provenance '%s' is not one of %s" % [record["provenance"], str(PROVENANCE)]
	if record.has("visibility") and not VISIBILITY.has(String(record["visibility"])):
		return "visibility '%s' is not one of %s" % [record["visibility"], str(VISIBILITY)]
	for key in record.keys():
		if not ALLOWED.has(String(key)):
			return "field '%s' is not part of the event record" % key
	return ""


static func is_event_id(text: String) -> bool:
	if text.length() != 9 or not text.begins_with("ev:"):
		return false
	for i in range(3, 9):
		var code := text.unicode_at(i)
		if code < 48 or code > 57:
			return false
	return true
