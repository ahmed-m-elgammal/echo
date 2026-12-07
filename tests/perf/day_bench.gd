extends RefCounted
## The day measurements for the perf gate: the cost of a tick and the worst second.
##
## Both are kept because they answer different questions. The tick cost says what a day of
## this content costs per unit of simulated time; the worst second says whether any of it
## lands as a hitch a frame would feel. A decay pass spends milliseconds inside one tick
## and nothing in the ticks around it, so an average divides it away and a stutter passes
## every ceiling in the file. That is the class the worst-second metric exists for, and
## there will be more of them as belief, decision and perception land.

const EPISODE := &"the_missing_letter"
const SEED := 4242
const SECONDS_PER_UNIT := 1000
const MIN_TICKS := 1000
## The stepped day is run this many times and each second keeps its fastest reading. A
## slow single call is usually the machine and not the code, so taking the fastest of
## three runs per second removes preemption and leaves the work itself. Without this the
## metric measured the sandbox's mood: the same commit read 0.14 ms and 2.5 ms on
## consecutive runs.
const STEP_RUNS := 3

var rows: Array = []
var notes: Array = []
var failures: Array = []


func measure(db: ContentDb, config: Dictionary) -> void:
	var horizon := db.clock_end_t()
	if horizon <= 0:
		failures.append("day guard: the content reports no clock_end_t, so there is no authored day to measure")
		return
	_worst_tick(db, config, horizon)
	_sim_day(config, horizon)


## Stepping the clock is measurement only: the stepped run must end at the same second
## and hash to the same digest as the one-call run, or the guard fails and the number
## means nothing.
func _worst_tick(db: ContentDb, config: Dictionary, horizon: int) -> void:
	var once := EchoSim.create(EPISODE, SEED, config)
	var whole := once.advance_to(horizon)
	var once_digest := once.digest()
	var once_ticks := int(whole["t"])

	var per_second: Array = []
	var reached_at: Array = []
	var processed := 0
	var ticks := 0
	var stepped_digest := ""
	for run_index in STEP_RUNS:
		var sim := EchoSim.create(EPISODE, SEED, config)
		var run_ticks := 0
		for target in range(1, horizon + 1):
			# The clock only moves when something is queued, so a target second with nothing
			# due costs a peek and returns the same t. Stepping the target one second at a
			# time lands the whole of each second's work, however much of it there is, inside
			# one timed call.
			var started := Time.get_ticks_usec()
			var result := sim.advance_to(target)
			var elapsed := Time.get_ticks_usec() - started
			var reached := int(result["t"])
			run_ticks = maxi(run_ticks, reached)
			if run_index == 0:
				per_second.append(elapsed)
				reached_at.append(reached)
				processed += int(result["events"].size())
			elif elapsed < int(per_second[target - 1]):
				per_second[target - 1] = elapsed
		var digest := sim.digest()
		if run_index == 0:
			ticks = run_ticks
			stepped_digest = digest
		elif run_ticks != ticks or digest != stepped_digest:
			failures.append("worst tick guard: two stepped runs of the same day disagree (t=%d digest %s against t=%d digest %s)" % [ticks, stepped_digest.substr(0, 12), run_ticks, digest.substr(0, 12)])
			return
	var worst := 0
	var worst_t := 0
	for i in per_second.size():
		if int(per_second[i]) > worst:
			worst = int(per_second[i])
			worst_t = int(reached_at[i])
	var worst_ms := float(worst) / 1000.0
	var tick_budget := db.tuning_int("tick_budget")
	rows.append({"name": "worst single tick, ms", "value": worst_ms, "key": "worst_tick_ms",
		"shown": "%.3f ms" % worst_ms, "unit": "ms"})
	notes.append("   (the slowest second is t=%d at %.3f ms, %.2f times the %d us tick_budget, fastest of %d stepped runs)" % [worst_t, worst_ms, worst_ms * 1000.0 / float(maxi(tick_budget, 1)), tick_budget, STEP_RUNS])
	if once_digest != stepped_digest or once_ticks != ticks:
		failures.append("worst tick guard: stepping the clock changed the run (one call reached t=%d digest %s, stepping reached t=%d digest %s)" % [once_ticks, once_digest.substr(0, 12), ticks, stepped_digest.substr(0, 12)])
	if processed <= 0:
		failures.append("worst tick guard: no event was processed by any single-second step, so nothing was timed")
	if ticks < MIN_TICKS:
		failures.append("worst tick guard: the clock reached only t=%d, too few seconds to find a slow one" % ticks)


## The day is measured per thousand simulated seconds, not per day, and the absolute cost
## is printed beside it rather than gated. The first ceiling here was calibrated on an
## 18,000-second day, so when the director started queueing the authored beats and the day
## grew to its declared 50,400, the same ceiling silently became 2.8 times tighter: that is
## a calibration error, not a regression, and a gate that punishes authored content for
## getting longer is measuring the wrong thing. The cost of a second is what holds across
## day lengths. The absolute number moves with the content by design, so it is the number
## to read when asking whether a day is affordable, not the number to fail a build on.
##
## The unit is named here rather than left to the key. docs/03 fixes the unit of time as
## one simulated second, stored as an int, and a step as one queue item the clock
## processes, of which a day has a few dozen. The key used to say ticks, and tick now reads
## as the step, so a reader would divide by the wrong thing: 50,400 seconds against a few
## dozen steps. The measurement never changed, only the word for what it divides by.
func _sim_day(config: Dictionary, horizon: int) -> void:
	var best := -1.0
	var ticks := 0
	var events := 0
	var closed := false
	var digest := ""
	# Five attempts and the best, because a day is a short run and a loaded machine can double
	# this reading, so the best attempt is the closest thing to the cost of the code rather
	# than the mean. Before the rules landed it read 25 us per thousand simulated seconds on
	# an idle sandbox and 51 with other builds beside it; a day that runs the rules reads in
	# the four hundreds.
	for _attempt in 5:
		var sim := EchoSim.create(EPISODE, SEED, config)
		var started := Time.get_ticks_usec()
		var result := sim.advance_to(horizon)
		var elapsed := float(Time.get_ticks_usec() - started)
		ticks = int(result["t"])
		events = int(result["events"].size())
		closed = bool(sim.q_episode()["closed"])
		digest = sim.digest()
		if ticks > horizon:
			failures.append("sim day guard: the clock ran past the authored horizon (%d > %d)" % [ticks, horizon])
		if best < 0.0 or elapsed < best:
			best = elapsed
	var per_unit := best * float(SECONDS_PER_UNIT) / float(maxi(ticks, 1))
	rows.append({"name": "authored day, us per %d simulated seconds" % SECONDS_PER_UNIT, "value": per_unit,
		"key": "day_us_per_1000_seconds", "shown": "%.2f us" % per_unit, "unit": "us"})
	notes.append("   (the whole day is %d of %d declared ticks in %.3f ms, %d events, episode closed=%s)" % [ticks, horizon, best / 1000.0, events, str(closed)])
	notes.append("   (digest %s)" % digest)
	# A run that stops short of the declared day says so on every invocation instead of
	# passing quietly. The suite is what gates it (docs/04 invariant 10), so this reports.
	if ticks < horizon:
		notes.append("   (%d ticks of the declared day were never simulated: the authored queue ran dry early)" % (horizon - ticks))
	if ticks < MIN_TICKS:
		failures.append("sim day guard: only %d ticks were simulated, too few to time a day" % ticks)
	if events <= 0:
		failures.append("sim day guard: the run committed no events, so the measurement is of an empty timeline")
