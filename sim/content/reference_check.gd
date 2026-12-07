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
	{"family": "rule", "field": "beat_ref", "target": "beat"},
]

const FILE_OF := {
	"schedule": "world/schedules.json",
	"goal": "world/goals.json",
	"plan": "world/plans.json",
	"object": "world/objects.json",
	"rule": "world/rules.json",
}

## The validator reads "fires before the clock starts" off the rule's own expression, so
## the engine reads it the same way rather than inventing a second definition.


## tables is family -> {id: row} and records is family -> the rows as loaded, because
## a schedule has no id of its own: its resident is what names it. Returns one problem
## per dangling reference, in a stable order: {file, path, message}.
static func check(tables: Dictionary, records: Dictionary, beats: Array, episode_file: String) -> Array:
	var out: Array = []
	var beat_ids: Dictionary = {}
	for beat in beats:
		if beat is Dictionary and (beat as Dictionary).has("id"):
			beat_ids[String(beat["id"])] = beat
	for rule in RULES:
		var family := String(rule["family"])
		var target := String(rule["target"])
		var known: Dictionary = beat_ids if target == "beat" else tables.get(target, {})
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
	_seed_flags(out, records)
	_named_beats(out, records, beats, episode_file)
	return out


## A rule that fires before the clock starts cannot have a cause, so it is marked; and a
## rule inside the day cannot claim that exemption. Both directions, because a flag that
## only ever gets set is a flag nobody has to justify.
static func _seed_flags(out: Array, records: Dictionary) -> void:
	for row in records.get("rule", []):
		var id := String(row.get("id", "?"))
		var fires_early := _fires_before_the_clock(String(row.get("when", "")), id)
		var marked := bool(row.get("episode_seed", false))
		if marked and not fires_early:
			out.append({"file": FILE_OF["rule"], "path": "episode_seed",
				"message": "rule '%s': marked episode_seed but its when does not fire before the clock starts" % id})
		if fires_early and not marked:
			out.append({"file": FILE_OF["rule"], "path": "episode_seed",
				"message": "rule '%s': fires before the clock starts but is not marked episode_seed" % id})
		if marked and int(row.get("p_permille", 0)) != 1000:
			out.append({"file": FILE_OF["rule"], "path": "p_permille",
				"message": "rule '%s': an episode_seed rule must be certain (p_permille 1000), because the pre-clock pass has no stream to draw from" % id})


## Appendix B applied to beats: a moment nothing reacts at is a beat nobody needed, and
## the engine should say so rather than let the day carry a dead second.
static func _named_beats(out: Array, records: Dictionary, beats: Array, episode_file: String) -> void:
	var named: Dictionary = {}
	for row in records.get("rule", []):
		named[String(row.get("beat_ref", ""))] = true
	for beat in beats:
		if not (beat is Dictionary):
			continue
		var id := String((beat as Dictionary).get("id", "?"))
		if named.has(id):
			continue
		out.append({"file": episode_file, "path": "beats",
			"message": "beat '%s': no rule names it, so the timeline has a moment nothing reacts at" % id})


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


## A rule fires before the clock starts when its guard has a time term before tick 0. It is
## read from the parser's own terms rather than from the text, because a second reader of
## the same string is a second reading of it: the text says `t == -740` in minutes and the
## compiled term says -44400 in ticks, and two readers would disagree about the unit.
static func _fires_before_the_clock(when: String, id: String) -> bool:
	for term in GuardParser.parse(when, id)["terms"]:
		if String(term.get("kind", "")) == "time" and int(term["value"]) < 0:
			return true
	return false
