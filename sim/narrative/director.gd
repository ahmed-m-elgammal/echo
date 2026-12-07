class_name Director
extends RefCounted
## The authored day. Every beat is queued at its `at_t` when the episode opens, and
## every block boundary is derived from the schedules and queued the same way
## (docs/03 step 8, docs/02 "A schedule boundary is not an event").
##
## The line this file holds: beats are authored and fire events; boundaries are
## derived and move people. A beat is a root of the event network, so it carries no
## cause and no perceiver, and a boundary commits nothing at all, because the only
## type a move could use has one authored cause, `resident.decided`.

const MECHANISM_VERSION := "v1"
## Structure is logged, never notable: a beat has nothing behind it until the rule
## engine exists, so fast-forward must not stop on one (docs/02 `beat.fired`).
const NOTABILITY := 0

var _db: ContentDb
var _clock: Clock
var _names: Dictionary
var _beats: Dictionary = {}
var _texts: Dictionary


func _init(db: ContentDb, clock: Clock, names: Dictionary) -> void:
	_db = db
	_clock = clock
	_names = names
	_texts = db.event_texts()
	for row in db.episode()["beats"]:
		var beat_id := String(row["id"])
		var at_t := db.minutes_to_ticks(int(row["at_t"]))
		_beats[beat_id] = {"id": beat_id, "at_t": at_t, "kind": String(row["kind"])}
		clock.schedule(at_t, Clock.Phase.CONSEQUENCE, Clock.Band.SCHEDULED,
			{"kind": "beat", "beat": beat_id})


## Every block boundary the schedules derive, except the one at t = 0, where the
## world already starts. Presence has to be right before anyone decides at that
## second, so a boundary lands in the perceive phase; it is maintenance because no
## one authored it. Returns how many boundaries were queued.
func queue_boundaries(schedules: Dictionary) -> int:
	var at: Dictionary = {}
	var residents: Array = schedules.keys()
	residents.sort()
	for resident_id in residents:
		for block in schedules[resident_id]["blocks"]:
			var from_t := int(block["from_t"])
			if from_t <= 0:
				continue
			if not at.has(from_t):
				at[from_t] = []
			at[from_t].append({"resident": String(resident_id), "space": String(block["space"])})
		# The day's last block ends where the episode declares its horizon. Nothing
		# covers the second after that, so the item moves nobody; it is queued so the
		# clock reaches the horizon instead of stopping at the last beat.
		var end_t := _last_end(schedules[resident_id])
		if not at.has(end_t):
			at[end_t] = []
	var times: Array = at.keys()
	times.sort()
	for t in times:
		_clock.schedule(int(t), Clock.Phase.PERCEIVE, Clock.Band.MAINTENANCE,
			{"kind": "schedule_boundary", "moves": at[t]})
	return times.size()


func _last_end(schedule: Dictionary) -> int:
	var last := 0
	for block in schedule.get("blocks", []):
		last = maxi(last, int(block["to_t"]))
	return last


## The record fields for a beat, or {} when no beat has that id or its line is
## missing. The caller commits it: this file never writes the log.
func fire(beat_id: String, t: int) -> Dictionary:
	var beat: Dictionary = _beats.get(beat_id, {})
	if beat.is_empty():
		return {}
	var text := String(_texts.get("beat.fired:%s" % beat_id, ""))
	if text == "":
		return {}
	return {
		"t": t, "type": "beat.fired", "actor": null, "target": null,
		"cause": {"direct": []}, "effects": [], "perceivers": [],
		"notability": NOTABILITY, "text": text,
		"mechanism": "%s@%s" % [beat_id, MECHANISM_VERSION],
		"inputs": {
			"at_t": {"value": int(beat["at_t"]), "from_event": null},
			"episode": {"value": String(_db.episode_id()), "from_event": null},
		},
	}


func beat_ids() -> Array:
	var ids: Array = _beats.keys()
	ids.sort()
	return ids


func beat(beat_id: String) -> Dictionary:
	return (_beats.get(beat_id, {}) as Dictionary).duplicate()
