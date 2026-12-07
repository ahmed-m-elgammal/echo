class_name MemoryHit
extends RefCounted
## One recalled memory: the chunk, what it scored, how long the resident
## hesitated, and which cue slots it did not match (docs/03 §3; belief-and-memory
## §4.7).
##
## `mismatches` is the misattribution evidence: a hit that won while missing a soft
## slot is a near miss that won on strength, and the investigation view shows it as
## exactly that.

## Latency is the hesitation the player sees: F * exp(-A), clamped, in
## thousandths of a second (belief-and-memory §4.6). The failure latency is the
## pause before "I don't remember you", which no authored line produces reliably.
const FACTOR_MS := 400
const MIN_MS := 80
const MAX_MS := 3000

var id: String
var event_id: String
var activation_milli: int
var latency_milli: int
var mismatches: Array = []
var source_reported: String


static func make(chunk: MemoryChunk, activation: int, latency: int, missed: Array) -> MemoryHit:
	var hit := MemoryHit.new()
	hit.id = chunk.id
	hit.event_id = chunk.event_id
	hit.activation_milli = activation
	hit.latency_milli = latency
	hit.mismatches = missed.duplicate()
	hit.source_reported = chunk.slot_source
	return hit


static func hesitation_milli(activation: int) -> int:
	return clampi(roundi(FACTOR_MS * 1.0 * exp(-activation * 0.001)), MIN_MS, MAX_MS)


func to_dict() -> Dictionary:
	return {
		"id": id,
		"event": event_id,
		"activation_milli": activation_milli,
		"latency_milli": latency_milli,
		"mismatches": mismatches.duplicate(),
		"source": source_reported,
	}
