class_name PinLedger
extends RefCounted
## Pins are reference counts, and this is the only place they are counted
## (docs/07 D9: "pins are refcounts, forgetting drops the count, zero means
## evictable and not deleted, and the ceiling is asserted").
##
## The holder is a memory chunk id, so two residents who remember the same moment
## hold two references to it: one resident forgetting cannot delete another
## resident's evidence. Nothing here scores or ranks anything. Notability does not
## keep an event alive; a reference does.

const DEFAULT_CEILING := 400

var _ceiling: int
var _refs: Dictionary = {}
var _holders: Dictionary = {}
var _refused := 0


func _init(ceiling: int = DEFAULT_CEILING) -> void:
	_ceiling = ceiling if ceiling > 0 else DEFAULT_CEILING


## True when the reference was added. A hold that would cross the ceiling is
## refused and counted rather than silently ignored, because a cast that pins more
## than the ceiling is a content problem the designer has to see.
func hold(event_id: String, holder: String) -> bool:
	if event_id == "" or holder == "":
		return false
	var by_holder: Dictionary = _holders.get(event_id, {})
	if by_holder.has(holder):
		return false
	if not _refs.has(event_id) and _refs.size() >= _ceiling:
		_refused += 1
		push_error("pin ceiling %d reached; '%s' was not pinned for %s" % [_ceiling, event_id, holder])
		return false
	by_holder[holder] = true
	_holders[event_id] = by_holder
	_refs[event_id] = int(_refs.get(event_id, 0)) + 1
	assert(_refs.size() <= _ceiling, "pin count %d exceeds the ceiling %d" % [_refs.size(), _ceiling])
	return true


## True when a reference was dropped. Dropping a holder that never held the event
## is a caller bug, not a state change, so it changes nothing.
func release(event_id: String, holder: String) -> bool:
	if not _holders.has(event_id):
		return false
	var by_holder: Dictionary = _holders[event_id]
	if not by_holder.has(holder):
		return false
	by_holder.erase(holder)
	if by_holder.is_empty():
		_holders.erase(event_id)
		_refs.erase(event_id)
	else:
		_refs[event_id] = int(_refs[event_id]) - 1
	return true


func refs(event_id: String) -> int:
	return int(_refs.get(event_id, 0))


## The one question compaction asks before it drops a record.
func evictable(event_id: String) -> bool:
	return refs(event_id) == 0


func holders(event_id: String) -> Array:
	var out: Array = []
	for holder in _holders.get(event_id, {}).keys():
		out.append(str(holder))
	out.sort()
	return out


## Events currently pinned, which is the number the ceiling bounds.
func held_count() -> int:
	return _refs.size()


func ceiling() -> int:
	return _ceiling


func refused() -> int:
	return _refused


func to_dict() -> Dictionary:
	var refs := {}
	var by_holder := {}
	var keys: Array = _refs.keys()
	keys.sort()
	for event_id in keys:
		refs[str(event_id)] = int(_refs[event_id])
		by_holder[str(event_id)] = holders(str(event_id))
	return {"refs": refs, "holders": by_holder}


func from_dict(saved: Dictionary) -> void:
	_refs = {}
	_holders = {}
	for event_id in saved.get("refs", {}).keys():
		_refs[str(event_id)] = int(saved["refs"][event_id])
	for event_id in saved.get("holders", {}).keys():
		var bucket := {}
		for holder in saved["holders"][event_id]:
			bucket[str(holder)] = true
		_holders[str(event_id)] = bucket
