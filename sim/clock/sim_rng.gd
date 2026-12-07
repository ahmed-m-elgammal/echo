class_name SimRng
extends RefCounted
## Named random streams: hash(world_seed, stream, draw_index). There is no
## global RNG and no engine RNG in the simulation, because adding a resident
## must not shift an existing resident's draws (docs/07, what converged 4).
##
## The stream position is state, so it is in the snapshot: a restore that
## forgets the counter is the classic desync (docs/04).
##
## Only shifts, xors and masks are used, so the arithmetic is identical on the
## web export, on iOS and on the desktop test runner.

const MASK := 0x7FFFFFFFFFFFFFFF
const FNV_OFFSET := 2166136261
const FNV_PRIME := 16777619
const SEED_MIX := 2654435761
const INDEX_MIX := 40503

var _world_seed: int
var _counters: Dictionary = {}


func _init(world_seed: int) -> void:
	_world_seed = world_seed


## A draw in [0, bound). A bound of zero or less is a caller bug and returns 0
## without consuming the stream, so it cannot silently shift later draws.
func draw(stream: String, bound: int) -> int:
	if bound <= 0:
		return 0
	var index := int(_counters.get(stream, 0))
	_counters[stream] = index + 1
	return _mix(stream, index) % bound


## The value the first draw of a stream would return, without consuming it.
## Retrieval in a beat has to be a pure function of state: a query that reads
## memories must not move a stream (docs/04 invariant 6), and a save taken mid-beat
## must restore to the same next retrieval rather than to a shifted one.
func peek(stream: String, bound: int) -> int:
	if bound <= 0:
		return 0
	return _mix(stream, 0) % bound


func draws_taken(stream: String) -> int:
	return int(_counters.get(stream, 0))


func counters() -> Dictionary:
	return _counters.duplicate()


func restore_counters(saved: Dictionary) -> void:
	_counters = saved.duplicate()


func _mix(stream: String, index: int) -> int:
	var z: int = (_hash(stream) ^ (_world_seed * SEED_MIX) ^ (index * INDEX_MIX)) & MASK
	z = (z ^ (z << 13)) & MASK
	z = z ^ (z >> 7)
	z = (z ^ (z << 17)) & MASK
	return z


func _hash(text: String) -> int:
	var h := FNV_OFFSET
	for i in text.length():
		h = ((h ^ text.unicode_at(i)) * FNV_PRIME) & 0xFFFFFFFF
	return h
