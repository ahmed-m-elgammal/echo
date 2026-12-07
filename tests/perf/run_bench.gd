extends SceneTree
## Headless performance budget gate.
##   godot --headless --path . --script res://tests/perf/run_bench.gd
##
## Measures the numbers the design leans on, compares each against a budget in
## tests/perf/budgets.json, and exits 1 when one is exceeded. CI runs it after the test
## suite, so a budget is a thing that fails a build rather than a number someone has to
## remember.
##
## This file is the driver: the memory numbers are here, the belief numbers are in
## belief_bench.gd and the day numbers are in day_bench.gd, each held to the 300-line
## rule in tools/check_code_rules.sh. A module reports rows to judge, lines to print and
## failures to raise; it does no judging of its own.
##
## This measures from outside. AGENTS.md bans budgeting simulation work in milliseconds
## inside sim/, because behaviour that branches on the wall clock is not deterministic.
## Nothing here feeds a measurement back into the simulation: the gate reads, compares
## and fails, and the simulation never asks the time.
##
## Every metric also carries a work guard. A measurement that did no work passes any
## ceiling, so an empty store, a zero, or a day with no events is a failure rather than a
## pass. A check that cannot fail is not a check.

const ContentFilesScript := preload("res://scripts/content_files.gd")
const StoreScript := preload("res://sim/cognition/memory_store.gd")
const CueScript := preload("res://sim/cognition/retrieval_cue.gd")
const BeliefBenchScript := preload("res://tests/perf/belief_bench.gd")
const DayBenchScript := preload("res://tests/perf/day_bench.gd")

const BUDGETS_PATH := "res://tests/perf/budgets.json"
const ENCODES := 2000
const RETRIEVALS := 2000
## Every ceiling in the file is set at roughly four times the slower machine's reading.
## A ceiling that drifts far beyond that stops measuring anything: one here reached eight
## times the real cost and let a commit that halved the work pass unnoticed, and the day
## divisor was the same defect wearing a different symptom. So a metric that comes in at
## more than one and a half times the calibration ratio says so out loud. The threshold is
## not a quarter, because a quarter is exactly what a healthy ceiling looks like: five of
## the six ceilings sat between 4.0 and 5.4 times their measurement on a healthy run.
const CALIBRATION_RATIO := 4.0
const DRIFT_ALERT_RATIO := CALIBRATION_RATIO * 1.5

var _rows: Array = []
var _failures: Array = []
var _warnings: Array = []
var _budgets: Dictionary = {}
var _tuning: Dictionary = {}


func _initialize() -> void:
	if not _load_budgets():
		printerr("FAIL: could not read %s" % BUDGETS_PATH)
		quit(1)
		return
	var content := ContentFilesScript.read_all()
	var schema := String(content["schema/echo.schema.json"])
	# The same loader the simulation uses, so the tuning and the horizon here are the
	# numbers the sim actually runs with, not a copy that can drift.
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
	var config := {"content": content, "schema": schema}

	_measure_encode()
	_measure_retrieve()
	var belief: RefCounted = BeliefBenchScript.new()
	belief.measure(db)
	_collect(belief)
	var day: RefCounted = DayBenchScript.new()
	day.measure(db, config)
	_collect(day)

	print("")
	print("-- performance budget: measured / budget")
	for row in _rows:
		print("   %-42s %10s / %10s   %s" % [row["name"], row["measured"], row["budget"], row["headroom"]])
	if not _warnings.is_empty():
		print("")
		print("NOTE: %d ceiling(s) are more than %.0f times the measured cost" % [_warnings.size(), DRIFT_ALERT_RATIO])
		for line in _warnings:
			print("   - %s" % line)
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


## A bench module judges nothing: it hands back what it measured, what it wants printed
## and what went wrong, and the gate decides.
func _collect(bench: RefCounted) -> void:
	for row in bench.rows:
		_judge(String(row["name"]), float(row["value"]), String(row["key"]), String(row["shown"]), String(row["unit"]))
	for line in bench.notes:
		print(line)
	for line in bench.failures:
		_failures.append(line)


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
	var budget_shown := ("%.3f %s" % [budget, unit]) if unit == "ms" else ("%.1f %s" % [budget, unit])
	_rows.append({
		"name": name,
		"measured": shown,
		"budget": budget_shown,
		"headroom": headroom,
	})
	# The guard for the class rather than the instance. A ceiling far above the measured
	# cost cannot catch a regression, and nothing about a green run says so: this is the
	# line that would have caught 15500 against 1864, and the 18000-tick divisor.
	#
	# It only speaks on the machine the ceiling was set against. The runner is consistently
	# faster than this sandbox on belief and slower on the day, so comparing a sandbox
	# ceiling against a runner reading reports drift that is really a different box; the
	# reading that decides whether a ceiling has drifted is the one from the machine that
	# set it. A ceiling with no recorded provenance still speaks, so a new metric cannot
	# slip past by being undocumented.
	var set_against := String(_budgets.get("_set_against", {}).get(key, {}).get("machine", ""))
	var speaks := set_against == "" or set_against == _machine()
	if measured > 0.0 and budget / measured > DRIFT_ALERT_RATIO and speaks:
		_warnings.append("%s measured %s on the %s against a ceiling of %s, which is %.1f times the cost: every ceiling here is set at about %.0f times the slower machine, so this one has drifted and can no longer catch a regression. Either the code got much faster or the ceiling was set for another machine. Tighten it in %s." % [name, shown, _machine(), budget_shown, budget / measured, CALIBRATION_RATIO, BUDGETS_PATH])


## Which machine this run is on, named the same way as _set_against in budgets.json.
func _machine() -> String:
	return "CI runner" if OS.has_environment("GITHUB_ACTIONS") else "sandbox"
