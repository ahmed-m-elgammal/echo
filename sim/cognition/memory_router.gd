class_name MemoryRouter
extends RefCounted
## The simulation's handle on memory: one MemoryStore per resident, the encoding
## policy, the pin ledger, and the rows the snapshot carries.
##
## Encoding policy lives here rather than in the store because it is about who was
## there, which the event record answers and a store does not: perception gates
## encoding, and the actor of an event is the resident who was present when it
## happened. The cue vocabulary is the event's own slots, prefixed so a resident id
## and an object id can never collide. Nothing here invents a tag.

const TAG_PERSON := "person:"
const TAG_PLACE := "place:"
const TAG_OBJECT := "object:"

var _stores: Dictionary = {}
## Which second the cache belongs to, and whether there has been one at all. A beat
## is a time, and times are signed (docs/01 conventions.time), so -1 cannot stand
## for "no beat": a retrieval at -1 would look like a cache hit on nothing.
var _has_beat := false
var _beat := 0
var _cache: Dictionary = {}
var _retrievals: Dictionary = {}
var _pins: PinLedger
var _tuning: Dictionary
var _participant_bonus: int


func _init(pins: PinLedger, tuning: Dictionary, participant_bonus: int) -> void:
	_pins = pins
	_tuning = tuning.duplicate(true)
	_participant_bonus = participant_bonus


func add(resident_id: String) -> void:
	_stores[resident_id] = MemoryStore.new(StringName(resident_id), _tuning, _pins)


func has(resident_id: String) -> bool:
	return _stores.has(resident_id)


func store(resident_id: String) -> MemoryStore:
	return _stores.get(resident_id, null)


func pins() -> PinLedger:
	return _pins


## One retrieval set per resident per beat per cue, reused by every decision that
## resident makes in that beat. The noise is per beat and the candidate scan is the
## expensive part, so a resident who thinks eight times in a second pays for one
## retrieval and the cost tracks residents rather than decisions. It is an
## optimisation and not state: the answer is a pure function of the store and the
## second, so the cache is absent from the snapshot and cannot make a restored world
## diverge. The cue is held and compared as its exact slots rather than as a hash of
## them, because a lossy key would answer one cue with another cue's memories.
func retrieve(resident_id: String, cue: RetrievalCue, t: int, rng: SimRng) -> Array:
	if not _stores.has(resident_id):
		return []
	if not _has_beat or t != _beat:
		_has_beat = true
		_beat = t
		_cache = {}
	var hard := cue.hard_strings()
	var soft := cue.soft_strings()
	var held: Dictionary = _cache.get(resident_id, {})
	if held.has("hits") and held["hard"] == hard and held["soft"] == soft:
		return (held["hits"] as Array).duplicate(true)
	var hits: Array = _stores[resident_id].retrieve(cue, t, rng)
	_cache[resident_id] = {"hard": hard, "soft": soft, "hits": hits.duplicate(true)}
	_retrievals[resident_id] = int(_retrievals.get(resident_id, 0)) + 1
	return hits


## How many times this resident's store was actually asked, so the test can assert
## one retrieval per beat instead of trusting the comment.
func retrievals_run(resident_id: String) -> int:
	return int(_retrievals.get(resident_id, 0))


func reinforce(resident_id: String, memory_id: String, t: int) -> void:
	if not _stores.has(resident_id):
		return
	_stores[resident_id].reinforce(memory_id, t)
	_cache.erase(resident_id)


## Salience is the event's notability plus the participation bonus, which is the
## authored half of docs/03's "base salience adjusted by trait and by
## participation". The trait half arrives with the modifier vector and is one
## additive term here.
func encode_event(record: Dictionary) -> String:
	var who := str(record.get("actor", ""))
	if not _stores.has(who):
		return ""
	var salience := clampi(int(record.get("notability", 0)) + _participant_bonus, 0, 1000)
	var memory_id: String = _stores[who].encode(str(record.get("id", "")), salience, tags_of(record), int(record.get("t", 0)))
	if memory_id != "":
		_cache.erase(who)
	return memory_id


## A rule's memory of the event it just emitted. The salience is authored on the effect line
## rather than derived from the event's notability, because the content says how much this one
## matters to this resident, and the event's notability says how much it matters at all.
func encode_at(resident_id: String, record: Dictionary, salience: int) -> String:
	if not _stores.has(resident_id):
		return ""
	var memory_id: String = _stores[resident_id].encode(str(record.get("id", "")),
		clampi(salience, 0, 1000), tags_of(record), int(record.get("t", 0)))
	if memory_id != "":
		_cache.erase(resident_id)
	return memory_id


static func tags_of(record: Dictionary) -> Array:
	var tags: Array = []
	if record.has("actor"):
		tags.append(TAG_PERSON + str(record["actor"]))
	if record.has("target"):
		tags.append(TAG_PERSON + str(record["target"]))
	for object_id in record.get("objects", []):
		tags.append(TAG_OBJECT + str(object_id))
	for space_id in record.get("spaces", []):
		tags.append(TAG_PLACE + str(space_id))
	return tags


func to_rows() -> Array:
	var rows: Array = []
	var ids: Array = _stores.keys()
	ids.sort()
	for resident_id in ids:
		for row in _stores[resident_id].to_list():
			rows.append(row)
	return rows


## Rebuild every store from the snapshot's flat rows. A row whose resident is not
## in this world is dropped: the cast is content, and a save outlives one edit.
func restore(rows: Array, resident_ids: Array) -> void:
	_stores = {}
	for resident_id in resident_ids:
		add(str(resident_id))
	var by_resident := {}
	for row in rows:
		if not (row is Dictionary):
			continue
		var who := str(row.get("resident", ""))
		if not _stores.has(who):
			continue
		if not by_resident.has(who):
			by_resident[who] = []
		by_resident[who].append(row)
	for who in by_resident.keys():
		_stores[who].from_list(by_resident[who])
