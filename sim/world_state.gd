extends RefCounted
## Canonical world state for the pipeline proof.
##
## This class is the contract that matters: it holds state and steps forward
## with no Node, no SceneTree and no rendering dependency, so the world can be
## simulated and tested headless (`godot --headless --script
## res://tests/run_tests.gd`). Gameplay systems are deliberately absent - this
## only proves the seam between simulation and presentation exists.
##
## Replacing this file with the real world model (see docs/ and data/) must not
## require touching the presentation layer, and vice versa.

const SAVE_VERSION := 1

var world_seed: int = 0
var tick: int = 0
var taps: int = 0
var checksum: int = 0

var _state: int = 0


func _init(p_seed: int = 0) -> void:
	world_seed = p_seed
	_state = p_seed ^ 0x2545F491


## A named-stream stand-in: shifts and masks only, so the proof is as portable
## and as replayable as the rest of sim/ (AGENTS.md section 3).
func _next() -> int:
	_state = (_state ^ (_state << 13)) & 0x7FFFFFFFFFFFFFFF
	_state = _state ^ (_state >> 7)
	_state = (_state ^ (_state << 17)) & 0x7FFFFFFFFFFFFFFF
	return _state


## Advance the world one tick. Deterministic for a given seed and step count.
func advance(steps: int = 1) -> void:
	for _i in steps:
		tick += 1
		checksum = (checksum * 31 + _next() % 1000001) % 1000000007


## A player tap is an input to the world, not a rule of it.
func tap() -> void:
	taps += 1
	advance(1)


func to_dict() -> Dictionary:
	return {
		"version": SAVE_VERSION,
		"world_seed": world_seed,
		"tick": tick,
		"taps": taps,
		"checksum": checksum,
		"rng_state": _state,
	}


## Restore from a save dictionary. Returns false when the save is a version
## this build cannot read, so the caller decides what to do about it.
func from_dict(data: Dictionary) -> bool:
	if int(data.get("version", -1)) != SAVE_VERSION:
		return false
	world_seed = int(data.get("world_seed", 0))
	tick = int(data.get("tick", 0))
	taps = int(data.get("taps", 0))
	checksum = int(data.get("checksum", 0))
	_state = int(data.get("rng_state", world_seed ^ 0x2545F491))
	return true
