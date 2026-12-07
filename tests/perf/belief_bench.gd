extends RefCounted
## The belief measurements for the perf gate.
##
## Split out of run_bench.gd because that file is held to 300 lines
## (tools/check_code_rules.sh), and these two measurements have the most to say.
##
## Belief is measured at the size the content actually gives it: one cell per resident
## per fact, so residents x facts is the widest this store gets today. That is read
## from data/ on every run rather than written down here, so the measurement follows
## the content instead of a constant someone forgot to update.
##
## A belief update is the single write path (BeliefStore.believe, reached through
## observe). A decay pass is the walk over every cell that the ageing cadence runs once
## per six sim-hours. The pass may be spread across decay_window_ticks (60 s, docs/03)
## instead of landing in one second, so this measures the whole pass, which is the same
## work either way; the day bench's worst-tick metric is what says whether it lands
## whole.

const BeliefStoreScript := preload("res://sim/cognition/belief_store.gd")
const BELIEF_ROUNDS := 3
const DECAY_PASSES := 200

var rows: Array = []
var notes: Array = []
var failures: Array = []


func measure(db: ContentDb) -> void:
	_update(db)
	_decay(db)


func _store(db: ContentDb) -> RefCounted:
	var canonical := {}
	for row in db.records("fact"):
		canonical[String(row["id"])] = row["value"]
	return BeliefStoreScript.new(db.tuning_block("belief"), canonical)


func _scale(db: ContentDb) -> Array:
	var facts := db.records("fact")
	var residents := db.ids("resident")
	residents.sort()
	return [facts, residents]


func _update(db: ContentDb) -> void:
	var scale := _scale(db)
	var facts: Array = scale[0]
	var residents: Array = scale[1]
	var cells := facts.size() * residents.size()
	if cells <= 0:
		failures.append("belief update guard: data/ holds %d facts and %d residents, so there is nothing to update" % [facts.size(), residents.size()])
		return
	# First touch creates the cell, and that happens once per cell per day, so it is
	# reported beside the number rather than folded into it: the budget is the steady
	# update, a cell that already exists learning something new, which is what recurs.
	var store: RefCounted = _store(db)
	var touch_started := Time.get_ticks_usec()
	for who in residents:
		for row in facts:
			store.observe(String(who), String(row["id"]), row["value"], 900,
				"ev:touch:%s:%s" % [who, String(row["id"])], 600)
	var first_touch := float(Time.get_ticks_usec() - touch_started) / float(cells)
	if store.count() != cells:
		failures.append("belief update guard: the store holds %d cells, expected %d (residents x facts)" % [store.count(), cells])
		return
	# The evidence cap is four per cell, so three more updates each is the most the store
	# will accept before every cell refuses and the timing measures refusals.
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
	rows.append({"name": "belief update, us per update at %d cells" % cells, "value": per_update,
		"key": "belief_update_us_per_update", "shown": "%.2f us" % per_update, "unit": "us"})
	notes.append("   (first touch, cell creation included: %.2f us per cell)" % first_touch)
	if applied != BELIEF_ROUNDS * cells:
		failures.append("belief update guard: %d of %d updates applied, so the timing includes refusals" % [applied, BELIEF_ROUNDS * cells])


func _decay(db: ContentDb) -> void:
	var scale := _scale(db)
	var facts: Array = scale[0]
	var residents: Array = scale[1]
	var cells := facts.size() * residents.size()
	if cells <= 0:
		failures.append("belief decay guard: data/ holds %d facts and %d residents, so there is nothing to age" % [facts.size(), residents.size()])
		return
	var belief_tuning := db.tuning_block("belief")
	var shift := int(belief_tuning.get("decay_shift_milli", 0))
	# The shipped threshold, because that is the pass the simulation actually runs.
	var threshold := int(belief_tuning.get("event_threshold_milli", 0))
	if shift <= 0:
		failures.append("belief decay guard: data/world/tuning.json has no belief.decay_shift_milli, so a pass would move nothing")
		return
	var store: RefCounted = _store(db)
	# A cell with no trail is an authored belief and the pass skips it by design, so every
	# cell is given one piece of evidence first: this measures the walk over cells that
	# can actually age.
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
	rows.append({"name": "belief decay, us per pass over %d cells" % cells, "value": per_pass,
		"key": "belief_decay_us_per_pass", "shown": "%.1f us" % per_pass, "unit": "us"})
	notes.append("   (the first pass, with %d of %d cells reporting, cost %.1f us)" % [reported, cells, float(first_pass)])
	# A second reading with the threshold at 1000, where nothing can emit, splits the pass
	# into per-cell work and commit work. The difference is what the commits cost, and that
	# decides whether a slow pass wants a cheaper walk or a pass spread across the window.
	var quiet_started := Time.get_ticks_usec()
	for pass_index in DECAY_PASSES:
		store.decay_step(shift, 1000)
	var quiet_pass := float(Time.get_ticks_usec() - quiet_started) / float(DECAY_PASSES)
	var commit_cost := per_pass - quiet_pass
	if commit_cost <= 0.0:
		notes.append("   (the same pass with the threshold at 1000, so nothing can emit: %.1f us, so the commits cost nothing measurable and the pass is all per-cell work)" % quiet_pass)
	else:
		notes.append("   (the same pass with the threshold at 1000, so nothing can emit: %.1f us, so the commits cost %.1f us of it)" % [quiet_pass, commit_cost])
	if store.count() != cells:
		failures.append("belief decay guard: the store holds %d cells, expected %d (residents x facts)" % [store.count(), cells])
	if reported <= 0:
		failures.append("belief decay guard: the first pass reported no cell, so it did not walk the store")
