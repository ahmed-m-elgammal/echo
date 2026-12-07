class_name WorldState
extends RefCounted
## Truth: where people and objects are, what is locked, what is held, and which
## event last wrote a fact. It knows nothing about beliefs, decisions or the UI
## (AGENTS.md section 4).
##
## Only ACT writes here. The fields are flat and integer-valued so the snapshot
## is a literal copy and no float can enter state (docs/04 invariant 1).

var spaces: Dictionary = {}
var objects: Dictionary = {}
var residents: Dictionary = {}
var relationships: Dictionary = {}
var fact_writer: Dictionary = {}


## Records in, no database handle: content is wired to the world by the session,
## so world never depends on the loader (AGENTS.md section 4 dependency order).
func build(space_rows: Array, object_rows: Array, relationship_rows: Array,
		schedules: Dictionary, residents_by_id: Dictionary) -> void:
	spaces = {}
	objects = {}
	residents = {}
	relationships = {}
	fact_writer = {}
	for row in space_rows:
		spaces[String(row["id"])] = {
			"locked_by": String(row["locked_by"]) if row["locked_by"] != null else "",
			"blocked": false,
		}
	for row in object_rows:
		objects[String(row["id"])] = {
			"space": String(row["space"]),
			"container": String(row["container"]) if row.has("container") and row["container"] != null else "",
			"holder": "",
			"version": 0,
			"portable": bool(row["portable"]),
		}
	for resident_id in residents_by_id.keys():
		var block := ScheduleLoader.block_at(schedules.get(resident_id, {}), 0)
		residents[String(resident_id)] = {
			"space": String(block["space"]) if not block.is_empty() else "",
			"needs": _needs_with_clock(residents_by_id[resident_id]["needs"]),
			"held": [],
			"plan": [],
		}
	for row in relationship_rows:
		relationships["%s:%s" % [row["from"], row["to"]]] = {
			"trust_milli": int(row["trust_milli"]),
			"affection_milli": int(row["affection_milli"]),
			"resentment_milli": int(row["resentment_milli"]),
			"respect_milli": int(row["respect_milli"]),
		}


## Presence from the authored schedule. A block boundary is derived, so nothing
## authored writes here and it is the one writer of residents[].space outside ACT
## (docs/02 "A schedule boundary is not an event"). Returns whether the resident
## actually moved, so a boundary that changes nothing is not counted as a change.
func move_to(resident_id: String, space: String) -> bool:
	var row: Dictionary = residents.get(resident_id, {})
	if row.is_empty() or String(row.get("space", "")) == space:
		return false
	row["space"] = space
	return true


## The one writer of who holds what. objects[].holder and residents[].held are two
## representations of one fact, and nothing else may write either: a letter in a hand for
## one term and in no hand for the other is the null-flag defect one layer out, and two
## guards would disagree in a live day with nothing to say so.
##
## `to` is a resident's inventory (`sami.inventory`) or a space id. The container is a
## name the content owns and is stored as written: an applier that dropped a name it did
## not recognise would put the object somewhere the rule did not say. Returns "" when it
## moved, or a problem naming what it could not find, because a move that half-happens
## leaves a rule that did half of what it says.
func move_object(object_id: String, to: String, container: String) -> String:
	if not objects.has(object_id):
		return "move: no object '%s' in this world" % object_id
	var row: Dictionary = objects[object_id]
	var holder := ""
	var space := String(row["space"])
	if to.ends_with(".inventory"):
		# Portable is about being carried, so it gates the hand and not the place. A cupboard
		# is where a thing that cannot be carried goes, and the seed rule moves the tray into
		# one: refusing that made the day's first link impossible for a reason nothing named.
		if not bool(row["portable"]):
			return "move: '%s' cannot be carried, so no rule puts it in a hand" % object_id
		holder = to.substr(0, to.length() - ".inventory".length())
		if not residents.has(holder):
			return "move: no resident '%s' to hold '%s'" % [holder, object_id]
		space = String(residents[holder]["space"])
		if space == "":
			return "move: '%s' is in no space, so a hand of theirs would be nowhere" % holder
	elif spaces.has(to):
		space = to
	else:
		return "move: '%s' is neither a resident's inventory nor a space in this world" % to
	var was := String(row["holder"])
	if was != "":
		_release(residents.get(was, {}), object_id)
	row["holder"] = holder
	row["space"] = space
	row["container"] = "" if holder != "" else container
	row["version"] = int(row["version"]) + 1
	if holder != "":
		_take(residents[holder], object_id)
	return ""


## Held lists are sorted, because the list is in the snapshot and the digest: the same
## two hands filled in a different order would be two different worlds.
func _take(row: Dictionary, object_id: String) -> void:
	var held: Array = row["held"]
	if not held.has(object_id):
		held.append(object_id)
	held.sort()


func _release(row: Dictionary, object_id: String) -> void:
	if row.is_empty():
		return
	(row["held"] as Array).erase(object_id)


## A need carries the tick it was last changed, because belief and need decay
## need an age and a value alone cannot say how stale it is (docs/04's snapshot
## shows needs with last_update_t).
func _needs_with_clock(needs: Dictionary) -> Dictionary:
	var out := {}
	for kind in needs.keys():
		out[String(kind)] = {"value": int(needs[kind]), "last_update_t": 0}
	return out


## The only way a need moves, so its value and the second it last moved travel
## together. Decay is computed from that age rather than stored (docs/02: needs
## decay without emitting), which means a need whose clock does not move is a need
## that can never be aged, and a save cannot tell a fresh 600 from a stale one.
## Returns false for a resident or need this world does not have, rather than
## inventing a row: the cast and its needs are content.
func touch_need(resident_id: String, kind: String, delta: int, t: int) -> bool:
	return adjust_need(resident_id, kind, delta, t) == ""


## The one writer of a need. Returns "" when it moved, or a problem naming the resident or
## the need this world has not got, because a rule that quietly moved nothing is a rule
## that fired with an event in the log and no change under it.
func adjust_need(resident_id: String, kind: String, delta: int, t: int) -> String:
	if not residents.has(resident_id):
		return "need: no resident '%s' in this world" % resident_id
	var needs: Dictionary = residents[resident_id]["needs"]
	if not needs.has(kind):
		return "need: '%s' has no need '%s'" % [resident_id, kind]
	var row: Dictionary = needs[kind]
	row["value"] = clampi(int(row["value"]) + delta, 0, 1000)
	row["last_update_t"] = t
	return ""


## A relationship axis is signed: distrust is a negative trust, not a small one, so the
## clamp is symmetric and the zero is the middle rather than the floor.
func adjust_relation(from_id: String, to_id: String, axis: String, delta: int) -> String:
	var key := "%s:%s" % [from_id, to_id]
	if not relationships.has(key):
		return "rel: this world has no relationship '%s'" % key
	var row: Dictionary = relationships[key]
	var field := axis + "_milli"
	if not row.has(field):
		return "rel: '%s' has no axis '%s'" % [key, axis]
	row[field] = clampi(int(row[field]) + delta, -1000, 1000)
	return ""


func objects_in(space_id: String) -> Array:
	var out: Array = []
	for object_id in objects.keys():
		if String(objects[object_id]["space"]) == space_id:
			out.append({"id": object_id, "holder": objects[object_id]["holder"], "version": objects[object_id]["version"]})
	out.sort_custom(func(a, b): return String(a["id"]) < String(b["id"]))
	return out


func to_dict() -> Dictionary:
	return {
		"spaces": spaces.duplicate(true),
		"objects": objects.duplicate(true),
		"residents": residents.duplicate(true),
		"relationships": relationships.duplicate(true),
		"fact_writer": fact_writer.duplicate(true),
	}


func from_dict(data: Dictionary) -> void:
	spaces = data["spaces"].duplicate(true)
	objects = data["objects"].duplicate(true)
	residents = data["residents"].duplicate(true)
	relationships = data["relationships"].duplicate(true)
	fact_writer = data["fact_writer"].duplicate(true)
