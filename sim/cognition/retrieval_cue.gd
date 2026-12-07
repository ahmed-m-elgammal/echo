class_name RetrievalCue
extends RefCounted
## A retrieval cue, with the two kinds of slot kept apart by who asserted them
## (docs/03, "Settled: retrieval cues, hard and soft").
##
## A hard slot is a detail the player or an authored line asserts. It filters
## candidates outright, because a detail that only nudges the odds is a detail the
## player cannot trust. A soft slot is context the resident supplies; it adds
## spreading activation and a miss costs a penalty, so an adjacent memory can still
## win. That near miss winning is the misremembering mechanism, not a bug in it.

var hard: Array[StringName] = []
var soft: Array[StringName] = []


static func make(hard_slots: Array = [], soft_slots: Array = []) -> RetrievalCue:
	var cue := RetrievalCue.new()
	for slot in hard_slots:
		cue.hard.append(StringName(slot))
	for slot in soft_slots:
		cue.soft.append(StringName(slot))
	return cue


## Every tag the cue names, hard first, without repeats: the inverted index is
## keyed by tag, so this is the candidate lookup key set.
func tags() -> Array:
	var out: Array = []
	var seen := {}
	for slot in hard:
		var key := str(slot)
		if not seen.has(key):
			seen[key] = true
			out.append(key)
	for slot in soft:
		var key := str(slot)
		if not seen.has(key):
			seen[key] = true
			out.append(key)
	return out


func hard_strings() -> Array:
	var out: Array = []
	for slot in hard:
		out.append(str(slot))
	return out


func soft_strings() -> Array:
	var out: Array = []
	for slot in soft:
		out.append(str(slot))
	return out


func is_empty() -> bool:
	return hard.is_empty() and soft.is_empty()
