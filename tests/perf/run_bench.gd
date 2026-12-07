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
const BeliefStoreScript := preload("res://sim/cognition/belief_store.gd")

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
	_measure_belief_update(db)
	_measure_belief_decay(db)
	_measure_worst_tick(db, config, horizon)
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


## Belief is measured at the size the content actually gives it: one cell per
## resident per fact, so residents x facts is the widest this store gets today. That
## is read from data/ on every run rather than written down here, so the measurement
## follows the content. A belief update is the single write path (BeliefStore.believe,
## reached through observe), and a decay pass is the walk over every cell that the
## ageing cadence runs once per six sim-hours.
const BELIEF_ROUNDS := 3
const DECAY_PASSES := 400


func _belief_store(db: ContentDb) -> RefCounted:
	var canonical := {}
	for row in db.records("fact"):
		canonical[String(row["id"])] = row["value"]
	return BeliefStoreScript.new(db.tuning_block("belief"), canonical)


func _belief_scale(db: ContentDb) -> Array:
	var facts := db.records("fact")
	var residents := db.ids("resident")
	residents.sort()
	return [facts, residents]


func _measure_belief_update(db: ContentDb) -> void:
	var scale := _belief_scale(db)
	var facts: Array = scale[0]
	var residents: Array = scale[1]
	var cells := facts.size() * residents.size()
	if cells <= 0:
		_failures.append("belief update guard: data/ holds %d facts and %d residents, so there is nothing to update" % [facts.size(), residents.size()])
		return
	# First touch creates the cell, and that happens once per cell per day, so it is
	# reported beside the number rather than folded into it: the budget is the steady
	# update, a cell that already exists learning something new, which is what recurs.
	var store: RefCounted = _belief_store(db)
	var touch_started := Time.get_ticks_usec()
	for who in residents:
		for row in facts:
			store.observe(String(who), String(row["id"]), row["value"], 900,
				"ev:touch:%s:%s" % [who, String(row["id"])], 600)
	var first_touch := float(Time.get_ticks_usec() - touch_started) / float(cells)
	if store.count() != cells:
		_failures.append("belief update guard: the store holds %d cells, expected %d (residents x facts)" % [store.count(), cells])
		return
	# The evidence cap is four per cell, so three more updates each is the most the
	# store will accept before every cell refuses and the timing measures refusals.
	var applied := 0
	var usec := 0
	for round_index in BELIEF_ROUNDS:
		var started := Time.get_ticks_usec()
		for who in residents:
			for row in facts:
				var fact_id := String(row["id"])
				var delta: Dictionary = store.observe(String(who), fact_id, row["value"], 900,
					"ev:r%d:%s:%s" % [round_index, who, fact_id], 600 + round_index)
				if bool(delta["applied"]):
					applied += 1
		usec += Time.get_ticks_usec() - started
	var per_update := float(usec) / float(maxi(applied, 1))
	_judge("belief update, us per update at %d cells" % cells, per_update, "belief_update_us_per_update", "%.2f us" % per_update, "us")
	print("   (first touch, cell creation included: %.2f us per cell)" % first_touch)
	if applied != BELIEF_ROUNDS * cells:
		_failures.append("belief update guard: %d of %d updates applied, so the timing includes refusals" % [applied, BELIEF_ROUNDS * cells])


func _measure_belief_decay(db: ContentDb) -> void:
	var scale := _belief_scale(db)
	var facts: Array = scale[0]
	var residents: Array = scale[1]
	var cells := facts.size() * residents.size()
	if cells <= 0:
		_failures.append("belief decay guard: data/ holds %d facts and %d residents, so there is nothing to age" % [facts.size(), residents.size()])
		return
	var belief_tuning := db.tuning_block("belief")
	var shift := int(belief_tuning.get("decay_shift_milli", 0))
	var threshold := int(belief_tuning.get("event_threshold_milli", 0))
	if shift <= 0:
		_failures.append("belief decay guard: data/world/tuning.json has no belief.decay_shift_milli, so a pass would move nothing")
		return
	var store: RefCounted = _belief_store(db)
	# A cell with no trail is an authored belief, and the pass skips it by design, so
	# every cell is given one piece of evidence first: this measures the walk over
	# cells that can actually age.
	for who in residents:
		for row in facts:
			store.observe(String(who), String(row["id"]), row["value"], 900,
				"ev:%s:%s" % [who, String(row["id"])], 600)
	var reported := 0
	var first_pass := 0
	var started := Time.get_ticks_usec()
	for pass_index in DECAY_PASSES:
		var pass_started := Time.get_ticks_usec()
		var out: Array = store.decay_step(shift, threshold)
		if pass_index == 0:
			reported = out.size()
			first_pass = Time.get_ticks_usec() - pass_started
	var per_pass := float(Time.get_ticks_usec() - started) / float(DECAY_PASSES)
	_judge("belief decay, us per pass over %d cells" % cells, per_pass, "belief_decay_us_per_pass", "%.1f us" % per_pass, "us")
	print("   (the first pass, with %d of %d cells reporting, cost %.1f us)" % [reported, cells, float(first_pass)])
	if store.count() != cells:
		_failures.append("belief decay guard: the store holds %d cells, expected %d (residents x facts)" % [store.count(), cells])
	if reported <= 0:
		_failures.append("belief decay guard: the first pass reported no cell, so it did not walk the store")


## A daily mean cannot see a hitch. A decay pass spends milliseconds inside one tick
## and nothing in the ticks around it, so a per-tick average divides it away and a
## frame that stutters passes every budget in this file. This steps the same day one
## tick at a time and keeps the slowest single tick, so any pass that lands its whole
## cost in one place has a ceiling of its own to face.
##
## Stepping is measurement only: the stepped run must end at the same tick and hash to
## the same digest as the one-call run, or the guard fails and the number means
## nothing.
func _measure_worst_tick(db: ContentDb, config: Dictionary, horizon: int) -> void:
	var once := EchoSim.create(EPISODE, 4242, config)
	var whole := once.advance_to(horizon)
	var once_digest := once.digest()
	var once_ticks := int(whole["t"])

	var sim := EchoSim.create(EPISODE, 4242, config)
	var worst := 0
	var worst_t := 0
	var ticks := 0
	var processed := 0
	# The clock only moves when something is queued, so a target second with nothing due
	# costs a peek and returns the same t. Stepping the target one second at a time
	# therefore lands the whole of each second's work, however much of it there is, inside
	# one timed call, which is the hitch a frame would feel.
	for target in range(1, horizon + 1):
		var started := Time.get_ticks_usec()
		var result := sim.advance_to(target)
		var elapsed := Time.get_ticks_usec() - started
		var reached := int(result["t"])
		if reached > ticks:
			ticks = reached
		processed += int(result["events"].size())
		if elapsed > worst:
			worst = elapsed
			worst_t = reached
	var stepped_digest := sim.digest()
	var worst_ms := float(worst) / 1000.0
	var tick_budget := db.tuning_int("tick_budget")
	_judge("worst single tick, ms", worst_ms, "worst_tick_ms", "%.3f ms" % worst_ms, "ms")
	print("   (the slowest second is t=%d at %.3f ms, %.1f times the %d us tick_budget)" % [worst_t, worst_ms, worst_ms * 1000.0 / float(maxi(tick_budget, 1)), tick_budget])
	if once_digest != stepped_digest or once_ticks != ticks:
		_failures.append("worst tick guard: stepping the clock changed the run (one call reached t=%d digest %s, stepping reached t=%d digest %s)" % [once_ticks, once_digest.substr(0, 12), ticks, stepped_digest.substr(0, 12)])
	if processed <= 0:
		_failures.append("worst tick guard: no event was processed by any single-second step, so nothing was timed")
	if ticks < MIN_TICKS:
		_failures.append("worst tick guard: the clock reached only t=%d, too few seconds to find a slow one" % ticks)


## The clock stops when the queue runs dry, and the queue is fed by two things: the
## authored expectation deadlines (expectations.gd:37) and the belief decay cadence
## (belief_router.gd:107, one pass every 21600 s). It is not a content gap: the seven
## residents' schedules cover 0..840 authored minutes with no gap, and
## validate_data.py checks start-at-0, end-at-clock_end_t and no-gap. The beats and
## the block boundaries are still not queued, so with the decay passes at 21600 and
## 43200 the run stops at t=43200 of the declared 50400, two hours short, and the
## episode never closes. When the director queues the beats, a run reaches 50400.
##
## So this measures a partial day and normalises it to a fixed 18000-tick day.
## TICKS_PER_DAY is a placeholder: recalibrate it and tick_ms_per_sim_day in
## budgets.json when a run reaches clock_end_t, and say so in the note there. The
## normalised figure is a throughput number and not a frame number, because the
## day's work is lumpy: a decay pass costs milliseconds in one tick and nothing in
## the ticks between, which is why belief decay has a metric of its own below.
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
