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


## Salience is the event's notability plus the participation bonus, which is the
## authored half of docs/03's "base salience adjusted by trait and by
## participation". The trait half arrives with the modifier vector and is one
## additive term here.
func encode_event(record: Dictionary) -> String:
	var who := str(record.get("actor", ""))
	if not _stores.has(who):
		return ""
	var salience := clampi(int(record.get("notability", 0)) + _participant_bonus, 0, 1000)
	return _stores[who].encode(str(record.get("id", "")), salience, tags_of(record), int(record.get("t", 0)))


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
