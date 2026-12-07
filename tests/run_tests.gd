extends SceneTree
## Headless simulation tests. No scene, no rendering, no window:
##   godot --headless --path . --script res://tests/run_tests.gd
## Exits 0 on pass, 1 on failure, so CI can gate on it.

const WorldStateScript := preload("res://sim/world_state.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_check_determinism()
	_check_save_round_trip()
	_check_version_guard()
	if _failures == 0:
		print("PASS: %d checks" % _checks)
		quit(0)
	else:
		printerr("FAIL: %d of %d checks failed" % [_failures, _checks])
		quit(1)


func _expect(condition: bool, label: String) -> void:
	_checks += 1
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		printerr("  FAIL %s" % label)


func _check_determinism() -> void:
	print("determinism")
	var a: RefCounted = WorldStateScript.new(4242)
	var b: RefCounted = WorldStateScript.new(4242)
	a.advance(250)
	b.advance(250)
	_expect(a.tick == 250, "250 steps advance the clock to 250")
	_expect(a.checksum == b.checksum, "same seed and same steps give the same checksum")
	var c: RefCounted = WorldStateScript.new(99)
	c.advance(250)
	_expect(c.checksum != a.checksum, "a different seed gives a different world")


func _check_save_round_trip() -> void:
	print("save round trip")
	var original: RefCounted = WorldStateScript.new(7)
	original.tap()
	original.advance(10)
	var restored: RefCounted = WorldStateScript.new(0)
	var ok: bool = restored.from_dict(JSON.parse_string(JSON.stringify(original.to_dict())))
	_expect(ok, "a current-version save is accepted")
	_expect(restored.tick == original.tick, "tick survives the round trip")
	_expect(restored.taps == original.taps, "tap count survives the round trip")
	_expect(restored.checksum == original.checksum, "checksum survives the round trip")
	restored.advance(5)
	original.advance(5)
	_expect(restored.checksum == original.checksum, "the restored world continues the same timeline")


func _check_version_guard() -> void:
	print("save versioning")
	var world: RefCounted = WorldStateScript.new(1)
	var future := {"version": 999, "tick": 5}
	_expect(world.from_dict(future) == false, "an unknown save version is refused")
	_expect(world.tick == 0, "a refused save does not touch live state")
