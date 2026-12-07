extends RefCounted
## docs/04's fourteen contract checks, enumerated in full. A check that can run
## now runs; one that needs a system that is not built reports SKIP with the
## task that will build it, so the run is honest about what "green" covers.

const ContentFilesScript := preload("res://scripts/content_files.gd")

var _config: Dictionary = {}


func run(h: TestHarness) -> void:
	var files := ContentFilesScript.read_all()
	_config = {"content": files, "schema": String(files["schema/echo.schema.json"])}
	h.suite("contract: docs/04, check by check")
	_check_1(h)
	_check_2(h)
	h.skip("3 intervention determinism", "M2-21 builds the intervention ledger")
	h.skip("4 order independence", "M2-21 builds the intervention ledger: this is the two-interventions-one-digest check, not the rule-order check, which has its own test")
	h.skip("5 schedules run", "M2-09 runs the authored day")
	h.skip("6 knowledge gating", "M2-11 perception and M2-12 belief")
	h.skip("7 belief gating", "the store answers, but acting only on what a resident believes is the decision layer")
	_check_8(h)
	_check_9(h)
	h.skip("10 compaction safety", "M2-20 compacts the log")
	h.skip("11 log bound", "M2-20 compacts and bounds the log")
	h.skip("12 four interventions", "M2-21 to M2-23")
	h.skip("13 three families", "M2-24 outcome evaluation")
	_invariant_10(h)
	_decay_window(h)
	_check_14(h)


func _check_1(h: TestHarness) -> void:
	var a := EchoSim.create(&"the_missing_letter", 99, _config)
	var b := EchoSim.create(&"the_missing_letter", 99, _config)
	var same := true
	for beat in 60:
		a.advance_to((beat + 1) * 840)
		b.advance_to((beat + 1) * 840)
		if a.digest() != b.digest():
			same = false
			break
	h.expect(same, "1 determinism: identical digest at every beat")


func _check_2(h: TestHarness) -> void:
	var original := EchoSim.create(&"the_missing_letter", 5, _config)
	original.advance_to(300 * 60)
	var snap: Dictionary = original.snapshot()
	# docs/04 invariant 9: the snapshot carries log_head, and the save layer writes
	# the log beside it. This is the save layer's half of the round trip.
	snap["log"] = original.q_events({})
	var restored := EchoSim.create(&"the_missing_letter", 5, _config)
	restored.restore(snap)
	original.advance_to(840 * 60)
	restored.advance_to(840 * 60)
	var ids_a: Array = []
	for event in original.q_events({}):
		ids_a.append(String(event["id"]))
	var ids_b: Array = []
	for event in restored.q_events({}):
		ids_b.append(String(event["id"]))
	h.expect(original.digest() == restored.digest() and ids_a == ids_b, "2 restore: identical digest and event ids")


## The roots are authored content, not a list kept here: the network names the types
## whose authority is content rather than another event, so an empty cause is honest
## for them and a fake cause is not (docs/02, the network's `_roots`).
func _roots() -> Array:
	var network: Variant = JSON.parse_string(String(_config["content"]["episodes/the_missing_letter.event_network.json"]))
	if not (network is Dictionary):
		return []
	var block: Variant = (network as Dictionary).get("_roots", {})
	if not (block is Dictionary):
		return []
	return ((block as Dictionary).get("types", []) as Array).duplicate()


func _check_8(h: TestHarness) -> void:
	var sim := EchoSim.create(&"the_missing_letter", 5, _config)
	sim.advance_to(50400)
	var roots := _roots()
	h.expect(roots.has("beat.fired"), "the network names a beat a root, so check 8 reads it from there")
	var orphans: Array = []
	for event in sim.q_events({}):
		var mechanism := String(event.get("mechanism", ""))
		var direct: Array = event["cause"]["direct"]
		var inputs: Dictionary = event.get("inputs", {})
		var authored := inputs.has("authored_source") and bool(inputs["authored_source"]["value"])
		if mechanism != "" and direct.is_empty() and not authored and not roots.has(String(event["type"])):
			orphans.append(String(event["id"]))
	h.expect(orphans.is_empty(), "8 chain completeness: every mechanism event has a parent or is an episode seed %s" % str(orphans))


## docs/04 invariant 10: the run reaches its declared horizon, and the day it reached
## is a whole day rather than a morning. The half-day assertion is what gives the
## check teeth: it shows a day that stops at noon fails it.
func _invariant_10(h: TestHarness) -> void:
	h.suite("contract: invariant 10, the day is real and reaches its horizon")
	var quarter := 12600
	var sim := EchoSim.create(&"the_missing_letter", 5, _config)
	sim.advance_to(50400)
	h.equal(int(sim.q_episode()["t"]), 50400, "the run reaches clock_end_t")
	var filled: Array = [0, 0, 0, 0]
	for event in sim.q_events({}):
		filled[mini(3, maxi(0, int(event["t"]) / quarter))] += 1
	for i in 4:
		h.expect(int(filled[i]) > 0, "quarter %d of the declared day holds events" % (i + 1))
	var half := EchoSim.create(&"the_missing_letter", 5, _config)
	half.advance_to(18000)
	var half_filled: Array = [0, 0, 0, 0]
	for event in half.q_events({}):
		half_filled[mini(3, maxi(0, int(event["t"]) / quarter))] += 1
	h.expect(int(half_filled[3]) == 0, "and a day stopped at noon would fail the same check")


func _check_9(h: TestHarness) -> void:
	var sim := EchoSim.create(&"the_missing_letter", 5, _config)
	sim.advance_to(50400)
	var dangling: Array = []
	for event in sim.q_events({}):
		var graph: Dictionary = sim.q_chain(String(event["id"]), &"both", 4)
		for missing in graph["missing"]:
			if not dangling.has(missing):
				dangling.append(missing)
	h.expect(dangling.is_empty(), "9 chain resolution: no dangling ids %s" % str(dangling))


## docs/03: the ageing pass may spread across decay_window_ticks, so it never lands whole
## in one tick. This is the contract's own line; decay_window_suite holds the detail.
func _decay_window(h: TestHarness) -> void:
	h.suite("contract: belief decay spreads across its window")
	var sim := EchoSim.create(&"the_missing_letter", 5, _config)
	sim.advance_to(21600)
	var cursor := -1
	for item in sim.snapshot()["queue"]:
		var payload: Dictionary = item.get("payload", {})
		if String(payload.get("kind", "")) == "belief_decay":
			cursor = maxi(cursor, int(payload.get("cursor", 0)))
	h.expect(cursor > 0, "the tick after the mark carries the slice that has not run yet")
	sim.advance_to(21660)
	var held := false
	for item in sim.snapshot()["queue"]:
		var payload: Dictionary = item.get("payload", {})
		if String(payload.get("kind", "")) == "belief_decay" and int(item["t"]) > 21660:
			held = true
	h.expect(held, "and the pass re-arms its own cadence once the window is done")


func _check_14(h: TestHarness) -> void:
	var sim := EchoSim.create(&"the_missing_letter", 5, _config)
	sim.advance_to(9000)
	var snap: Dictionary = sim.snapshot()
	var loaded := EchoSim.create(&"the_missing_letter", 5, _config)
	loaded.restore(snap)
	var next: Dictionary = loaded.advance_to(10000)
	var straight := EchoSim.create(&"the_missing_letter", 5, _config)
	straight.advance_to(9000)
	var straight_next: Dictionary = straight.advance_to(10000)
	h.equal(next["events"], straight_next["events"], "14 save round trip: the next tick emits the same event ids")
