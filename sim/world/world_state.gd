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
	if not residents.has(resident_id):
		return false
	var needs: Dictionary = residents[resident_id]["needs"]
	if not needs.has(kind):
		return false
	var row: Dictionary = needs[kind]
	row["value"] = clampi(int(row["value"]) + delta, 0, 1000)
	row["last_update_t"] = t
	return true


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
