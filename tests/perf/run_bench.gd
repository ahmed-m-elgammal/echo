extends SceneTree
## Headless performance budget gate.
##   godot --headless --path . --script res://tests/perf/run_bench.gd
##
## Measures the three numbers the design leans on, compares each against a budget
## in tests/perf/budgets.json, and exits 1 when one is exceeded. CI runs it after
## the test suite, so a budget is a thing that fails a build rather than a number
## someone has to remember.
##
## This measures from outside. AGENTS.md bans budgeting simulation work in
## milliseconds inside sim/, because behaviour that branches on the wall clock is
## not deterministic. Nothing here feeds a measurement back into the simulation:
## the gate reads, compares and fails, and the simulation never asks the time.
##
## Every metric also carries a work guard. A measurement that did no work passes
## any ceiling, so an empty store, a zero, or a day with no events is a failure
## rather than a pass. A check that cannot fail is not a check.

const ContentFilesScript := preload("res://scripts/content_files.gd")
const StoreScript := preload("res://sim/cognition/memory_store.gd")
const CueScript := preload("res://sim/cognition/retrieval_cue.gd")

const BUDGETS_PATH := "res://tests/perf/budgets.json"
const ENCODES := 2000
const RETRIEVALS := 2000
const EPISODE := &"the_missing_letter"

var _rows: Array = []
var _failures: Array = []
var _budgets: Dictionary = {}
var _tuning: Dictionary = {}


func _initialize() -> void:
	if not _load_budgets():
		printerr("FAIL: could not read %s" % BUDGETS_PATH)
		quit(1)
		return
	var content := ContentFilesScript.read_all()
	var schema := String(content["schema/echo.schema.json"])
	# The same loader the simulation uses, so the tuning and the horizon here are
	# the numbers the sim actually runs with, not a copy that can drift.
	var db := ContentDb.new()
	var loaded := db.load_from(content, schema)
	if not bool(loaded["ok"]):
		printerr("FAIL: data/ does not validate, so there is nothing to measure")
		for issue in loaded["errors"]:
			printerr("  - %s" % db.format_issue(issue))
		quit(1)
		return
	_tuning = db.tuning_block("memory")
	if _tuning.is_empty():
		printerr("FAIL: data/world/tuning.json has no memory block")
		quit(1)
		return
	var horizon := db.clock_end_t()
	if horizon <= 0:
		printerr("FAIL: the content reports no clock_end_t, so there is no authored day to measure")
		quit(1)
		return
	var config := {"content": content, "schema": schema}

	_measure_encode()
	_measure_retrieve()
	_measure_sim_day(config, horizon)

	print("")
	print("-- performance budget: measured / budget")
	for row in _rows:
		print("   %-38s %10s / %10s   %s" % [row["name"], row["measured"], row["budget"], row["headroom"]])
	if _failures.is_empty():
		print("PASS: %d metrics inside budget" % _rows.size())
		quit(0)
	else:
		printerr("FAIL: %d problem(s) across %d metrics" % [_failures.size(), _rows.size()])
		for line in _failures:
			printerr("  - %s" % line)
		quit(1)


func _load_budgets() -> bool:
	if not FileAccess.file_exists(BUDGETS_PATH):
		return false
	var file := FileAccess.open(BUDGETS_PATH, FileAccess.READ)
	if file == null:
		return false
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return false
	_budgets = parsed
	return true


func _measure_encode() -> void:
	var store: RefCounted = StoreScript.new(&"bench", _tuning.duplicate())
	var tags := ["place:hall", "person:abdo", "object:tray", "topic:letter"]
	var encoded := 0
	var started := Time.get_ticks_usec()
	for i in ENCODES:
		var id: String = store.encode("ev:%06d" % i, 400 + (i % 600), tags.slice(0, 2 + (i % 3)), 600 + i)
		if id != "":
			encoded += 1
	var elapsed := Time.get_ticks_usec() - started
	var per_event := float(elapsed) / float(ENCODES)
	_judge("encode, us per event at live_cap", per_event, "encode_us_per_event", "%.1f us" % per_event, "us")
	if encoded < ENCODES / 2:
		_failures.append("encode guard: only %d of %d events were encoded, so the timing measured almost nothing" % [encoded, ENCODES])
	if store.live_count() <= 0:
		_failures.append("encode guard: the store is empty after %d encodes" % ENCODES)


func _measure_retrieve() -> void:
	var store: RefCounted = StoreScript.new(&"bench", _tuning.duplicate())
	var cap := int(_tuning.get("live_cap", 0))
	if cap <= 0:
		_failures.append("retrieve guard: no live_cap in the tuning, so the store cannot be filled to its bound")
		return
	# Fill past the cap so every retrieval runs against a full, evicting store.
	for i in cap * 4:
		store.encode("ev:%06d" % i, 400 + (i % 600), ["place:hall", "person:abdo"], 600 + i)
	var cue: RefCounted = CueScript.make([], ["place:hall"])
	var rng := SimRng.new(11)
	var hits := 0
	var started := Time.get_ticks_usec()
	for i in RETRIEVALS:
		hits += store.retrieve(cue, 900 + i, rng).size()
	var elapsed := Time.get_ticks_usec() - started
	var per_attempt := float(elapsed) / 1000.0 / float(RETRIEVALS)
	_judge("retrieve, ms per attempt at live_cap", per_attempt, "retrieval_ms_per_attempt", "%.3f ms" % per_attempt, "ms")
	if hits == 0:
		_failures.append("retrieve guard: %d retrievals against a full store returned nothing" % RETRIEVALS)
	if store.live_count() != cap:
		_failures.append("retrieve guard: the store holds %d chunks, expected the live_cap of %d" % [store.live_count(), cap])


## The clock stops when the authored queue runs dry. That is not a content gap:
## the seven residents' schedules cover 0..840 authored minutes with no gap, and
## validate_data.py checks start-at-0, end-at-clock_end_t and no-gap. The run
## stops at t=18000 because that is the last authored expectation deadline
## (rasha, by_t 300 minutes) and nothing in sim/ queues the beats or the block
## boundaries yet: expectations.gd:37 is the only clock.schedule call in the
## tree, so advance_to returns the moment the last deadline fires and the
## afternoon is never simulated. A code gap in the director, one layer below the
## content, and this comment said "content" until the schema owner corrected it.
##
## So this measures a half-run day and normalises it to a fixed 18000-tick day.
## TICKS_PER_DAY is a placeholder until the beats are queued: when a run reaches
## the declared clock_end_t of 50400, recalibrate this and tick_ms_per_sim_day in
## budgets.json against the real day, and say so in the note there.
const TICKS_PER_DAY := 18000
const MIN_TICKS := 1000


func _measure_sim_day(config: Dictionary, horizon: int) -> void:
	var best := -1.0
	var ticks := 0
	var events := 0
	var closed := false
	for _attempt in 3:
		var sim := EchoSim.create(EPISODE, 4242, config)
		var started := Time.get_ticks_usec()
		var result := sim.advance_to(horizon)
		var elapsed := float(Time.get_ticks_usec() - started) / 1000.0
		ticks = int(result["t"])
		events = int(result["events"].size())
		closed = bool(sim.q_episode()["closed"])
		if ticks > horizon:
			_failures.append("sim day guard: the clock ran past the authored horizon (%d > %d)" % [ticks, horizon])
		if best < 0.0 or elapsed < best:
			best = elapsed
	var per_day := best * float(TICKS_PER_DAY) / float(maxi(ticks, 1))
	_judge("authored timeline, ms per %d ticks" % TICKS_PER_DAY, per_day, "tick_ms_per_sim_day", "%.3f ms" % per_day, "ms")
	print("   (ran %d of %d declared ticks in %.3f ms, %d events, episode closed=%s)" % [ticks, horizon, best, events, str(closed)])
	# The line that found the queue-dry stop. It stays: a run that stops short of
	# the declared day says so on every invocation instead of passing quietly.
	if ticks < horizon:
		print("   (%d ticks of the declared day were never simulated: the authored queue ran dry early)" % (horizon - ticks))
	if ticks < MIN_TICKS:
		_failures.append("sim day guard: only %d ticks were simulated, too few to time a day" % ticks)
	if events <= 0:
		_failures.append("sim day guard: the run committed no events, so the measurement is of an empty timeline")


func _judge(name: String, measured: float, key: String, shown: String, unit: String) -> void:
	var budget := float(_budgets.get(key, 0.0))
	if budget <= 0.0:
		_failures.append("%s: no %s in %s" % [name, key, BUDGETS_PATH])
		return
	var headroom := "%.0f%% under" % ((1.0 - measured / budget) * 100.0)
	if measured <= 0.0:
		_failures.append("%s: measured %s, which means the workload did not run" % [name, shown])
	elif measured > budget:
		headroom = "OVER by %.0f%%" % ((measured / budget - 1.0) * 100.0)
		_failures.append("%s: %s exceeds the budget of %s %s" % [name, shown, str(budget), unit])
	_rows.append({
		"name": name,
		"measured": shown,
		"budget": ("%.3f %s" % [budget, unit]) if unit == "ms" else ("%.1f %s" % [budget, unit]),
		"headroom": headroom,
	})
