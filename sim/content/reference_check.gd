class_name ReferenceCheck
extends RefCounted
## Cross-references inside the content, resolved once after load. The engine has to
## refuse what `data/validate_data.py` refuses: a reference that names nothing is a
## content bug, and a world that starts with one fails later and further from the
## mistake than the line that made it.
##
## One table walked once over the ids each family already has, so the next reference
## the content grows is a line here rather than a special case in the loader.

const RULES := [
	{"family": "schedule", "field": "resident", "target": "resident"},
	{"family": "schedule", "field": "blocks.space", "target": "space"},
	{"family": "goal", "field": "plan_ref", "target": "plan"},
	{"family": "plan", "field": "goal", "target": "goal"},
	{"family": "object", "field": "space", "target": "space"},
]

const FILE_OF := {
	"schedule": "world/schedules.json",
	"goal": "world/goals.json",
	"plan": "world/plans.json",
	"object": "world/objects.json",
}


## tables is family -> {id: row} and records is family -> the rows as loaded, because
## a schedule has no id of its own: its resident is what names it. Returns one problem
## per dangling reference, in a stable order: {file, path, message}.
static func check(tables: Dictionary, records: Dictionary) -> Array:
	var out: Array = []
	for rule in RULES:
		var family := String(rule["family"])
		var target := String(rule["target"])
		var known: Dictionary = tables.get(target, {})
		for row in _rows_of(family, tables, records):
			var name := String(row.get("id", row.get("resident", "?")))
			var path := String(rule["field"])
			for value in _values(row, path):
				if value == "" or known.has(value):
					continue
				out.append({
					"file": String(FILE_OF.get(family, family)),
					"path": path,
					"message": "%s '%s': %s names '%s', which is not a %s" % [
						family, name, path, value, target,
					],
				})
	return out


static func _rows_of(family: String, tables: Dictionary, records: Dictionary) -> Array:
	var indexed: Dictionary = tables.get(family, {})
	if not indexed.is_empty():
		var ids: Array = indexed.keys()
		ids.sort()
		var out: Array = []
		for id in ids:
			out.append(indexed[id])
		return out
	return records.get(family, [])


## Every string a field path reaches. A path may walk into an array of records
## ("blocks.space") and a leaf may be one string or a list of them.
static func _values(row: Dictionary, path: String) -> Array:
	var out: Array = []
	_walk(row, path.split("."), 0, out)
	return out


static func _walk(node: Variant, parts: PackedStringArray, index: int, out: Array) -> void:
	if not (node is Dictionary) or index >= parts.size():
		return
	var key := String(parts[index])
	if index == parts.size() - 1:
		var leaf: Variant = (node as Dictionary).get(key, null)
		if leaf is Array:
			for item in leaf:
				if item is String:
					out.append(String(item))
		elif leaf is String:
			out.append(String(leaf))
		return
	var next: Variant = (node as Dictionary).get(key, null)
	if next is Dictionary:
		_walk(next, parts, index + 1, out)
	elif next is Array:
		for item in next:
			if item is Dictionary:
				_walk(item, parts, index + 1, out)
