class_name MemoryChunk
extends RefCounted
## One encoded memory: a pointer into the event log plus the resident's version of
## it (belief-and-memory §4.1-4.3). Chunks never copy an event payload, so a content
## edit cannot leave two copies of the truth disagreeing.
##
## Field names follow $defs.memory where the two overlap (resident, event,
## encoded_t, salience, tags, retrievals, last_retrieved_t, distortion). The ACT-R
## state the runtime needs and an authored row never carries is the three use
## timestamps and the derived offset.
##
## Every stored number is an integer. The activation arithmetic runs in float
## inside base_level_milli and is quantised to thousandths before it leaves this
## function, which is the pattern docs/03 §3 sets: nothing that gates a retrieval
## is a float.

const K_RECENT := 3
## ACT-R's times are real seconds; the sim counts minutes. TIME_SCALE 0.25 s per
## sim minute (§4.10) makes one sim minute one quarter-second, so lags are counted
## in quarter-seconds and the units cancel out of the log. A lag of zero is floored
## to one quarter-second: an event encoded this minute is old by a quarter of a
## second, never by nothing.
const MIN_LAG := 1
## A lag counted in quarter-seconds is not an ACT-R second: (0.25)^-0.5 = 2, so the
## whole bracket scales by two and the log gains ln(2). Without this the base level
## sits 693 milli too low and a single sighting forgets in a fifth of the time the
## retention target asks for.
const QUARTER_SECOND_SCALE := 2.0

var id: String
var event_id: String
var summary_key: String
var tags: Array = []
var slot_source: String
var slot_place: String
var slot_time_bucket: int
var belief_refs: Array = []
var valence_milli := 0
var salience := 0
var salience_offset_milli := 0
var distortion: String = ""
var encoded_t := 0
var retrievals := 0
var use_t1 := 0
var use_t2 := 0
var use_t3 := 0
## The last second this memory was used: its encoding, or its last reinforcement. A
## retrieval alone is not a use (docs/03 makes reinforcement the separate write), so this
## is not the last time it came to mind. Meaningful only when retrievals > 0, which is the
## flag: a time value cannot be one now that times are signed (docs/02), because a
## pre-episode memory is used at a negative second and -1 is a real one.
var last_retrieved_t := 0
var archived := false


## Petrov's k-recent approximation: the three most recent lags exactly, the distant
## past integrated as a uniform spread with the density term kept. Constant storage
## and constant time, and tests/suites/memory_suite.gd checks it against the exact
## sum rather than trusting the derivation.
func base_level_milli(now_t: int) -> int:
	var l1 := _lag(use_t1, now_t)
	if retrievals <= 1:
		return _milli(log(QUARTER_SECOND_SCALE / sqrt(l1)))
	var l2 := _lag(use_t2, now_t)
	if retrievals == 2:
		return _milli(log(QUARTER_SECOND_SCALE * (1.0 / sqrt(l1) + 1.0 / sqrt(l2))))
	var l3 := _lag(use_t3, now_t)
	var recent := 1.0 / sqrt(l1) + 1.0 / sqrt(l2) + 1.0 / sqrt(l3)
	var span := sqrt(_lag(encoded_t, now_t) * 1.0) + sqrt(l3 * 1.0)
	var distant := 0.0 if span <= 0.0 else 2.0 * (retrievals - K_RECENT) / span
	return _milli(log(QUARTER_SECOND_SCALE * (recent + distant)))


## A use is one encoding or one reinforcement, newest first, constant size.
func use(t: int) -> void:
	retrievals += 1
	use_t3 = use_t2
	use_t2 = use_t1
	use_t1 = t
	last_retrieved_t = t


func has_tag(tag: String) -> bool:
	return tags.has(tag)


func _lag(at_t: int, now_t: int) -> int:
	return maxi(now_t - at_t, MIN_LAG)


func _milli(value) -> int:
	return roundi(value * 1000.0)


func to_dict(resident: String) -> Dictionary:
	return {
		"resident": resident,
		"id": id,
		"event": event_id,
		"summary": summary_key,
		"tags": tags.duplicate(),
		"slot_source": slot_source,
		"slot_place": slot_place,
		"slot_time_bucket": slot_time_bucket,
		"belief_refs": belief_refs.duplicate(),
		"valence_milli": valence_milli,
		"salience": salience,
		"salience_offset_milli": salience_offset_milli,
		"distortion": distortion,
		"encoded_t": encoded_t,
		"retrievals": retrievals,
		"use_t1": use_t1,
		"use_t2": use_t2,
		"use_t3": use_t3,
		"last_retrieved_t": last_retrieved_t,
		"archived": archived,
	}


static func from_dict(saved: Dictionary) -> MemoryChunk:
	var chunk := MemoryChunk.new()
	chunk.id = str(saved.get("id", ""))
	chunk.event_id = str(saved.get("event", ""))
	chunk.summary_key = str(saved.get("summary", ""))
	for tag in saved.get("tags", []):
		chunk.tags.append(str(tag))
	chunk.slot_source = str(saved.get("slot_source", ""))
	chunk.slot_place = str(saved.get("slot_place", ""))
	chunk.slot_time_bucket = int(saved.get("slot_time_bucket", 0))
	for ref in saved.get("belief_refs", []):
		chunk.belief_refs.append(str(ref))
	chunk.valence_milli = int(saved.get("valence_milli", 0))
	chunk.salience = int(saved.get("salience", 0))
	chunk.salience_offset_milli = int(saved.get("salience_offset_milli", 0))
	chunk.distortion = str(saved.get("distortion", ""))
	chunk.encoded_t = int(saved.get("encoded_t", 0))
	chunk.retrievals = int(saved.get("retrievals", 0))
	chunk.use_t1 = int(saved.get("use_t1", 0))
	chunk.use_t2 = int(saved.get("use_t2", 0))
	chunk.use_t3 = int(saved.get("use_t3", 0))
	chunk.last_retrieved_t = int(saved.get("last_retrieved_t", 0))
	chunk.archived = bool(saved.get("archived", false))
	return chunk
