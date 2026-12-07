extends SceneTree
## Headless simulation tests. No scene, no rendering, no window:
##   godot --headless --path . --script res://tests/run_tests.gd
## Exits 0 on pass, 1 on failure, so CI can gate on it.
##
## Suites are separate files so no test file approaches the 300-line ceiling. A
## suite that cannot run yet reports SKIP with the reason, and the skip count is
## printed: a green run must never hide work that is not built.

const SUITES := [
	"res://tests/suites/content_suite.gd",
	"res://tests/suites/queue_suite.gd",
	"res://tests/suites/rng_suite.gd",
	"res://tests/suites/settle_suite.gd",
	"res://tests/suites/causal_suite.gd",
	"res://tests/suites/memory_suite.gd",
	"res://tests/suites/belief_suite.gd",
	"res://tests/suites/sim_suite.gd",
	"res://tests/suites/director_suite.gd",
	"res://tests/suites/reachability_suite.gd",
	"res://tests/suites/rule_language_suite.gd",
	"res://tests/suites/state_suite.gd",
	"res://tests/suites/rule_load_suite.gd",
	"res://tests/suites/rule_eval_suite.gd",
	"res://tests/suites/rule_draw_suite.gd",
	"res://tests/suites/rule_apply_suite.gd",
	"res://tests/suites/rule_settler_suite.gd",
	"res://tests/suites/rule_emit_suite.gd",
	"res://tests/suites/review_rule_language_suite.gd",
	"res://tests/suites/review_rule_draw_suite.gd",
	"res://tests/suites/review_preclock_suite.gd",
	"res://tests/suites/decay_window_suite.gd",
	"res://tests/suites/boundary_suite.gd",
	"res://tests/suites/contract_suite.gd",
	"res://tests/suites/review_suite.gd",
	"res://tests/suites/review_memory_suite.gd",
	"res://tests/suites/review_belief_suite.gd",
	"res://tests/suites/inspection_suite.gd",
	"res://tests/suites/reading_book_suite.gd",
]

const WorldStateScript := preload("res://sim/world_state.gd")


func _initialize() -> void:
	var harness := TestHarness.new()
	# Refusals are expected here: several suites refuse a world on purpose to prove the
	# wall works. They are captured and counted rather than printed, and each suite line
	# says how many, so a reader can tell quiet from absent.
	Refusals.quiet = true
	_check_pipeline_proof(harness)
	_check_empty_section_proof(harness)
	for path in SUITES:
		var started := Time.get_ticks_msec()
		var script: GDScript = load(path)
		# A suite that fails to compile must fail the run. Without this the whole
		# file is silently skipped and the total simply drops, which is a green
		# tick over a suite that never ran.
		if script == null or not script.can_instantiate():
			harness.expect(false, "%s failed to compile, so none of its checks ran" % path.get_file())
			continue
		var suite: RefCounted = script.new()
		var before_checks: int = harness.checks
		var before_skips: int = harness.skips
		var before_refusals: int = Refusals.count
		suite.run(harness)
		print("   (%s: %d checks, %d skipped, %d refusals captured, %d ms)" % [
			path.get_file(),
			harness.checks - before_checks,
			harness.skips - before_skips,
			Refusals.count - before_refusals,
			Time.get_ticks_msec() - started,
		])
	harness.close()
	harness.skip_report()
	print("")
	if harness.failures == 0:
		print("-- refusals captured: %d, all from suites that refuse a world on purpose" % Refusals.count)
		print("PASS: %d checks passed, %d skipped, %d checks total, in %d suite files and %d named sections" % [
			harness.checks, harness.skips, harness.checks + harness.skips, SUITES.size(), harness.suites,
		])
		quit(0)
	else:
		printerr("FAIL: %d of %d checks failed, %d skipped, in %d suite files and %d named sections" % [
			harness.failures, harness.checks, harness.skips, SUITES.size(), harness.suites,
		])
		for label in harness.failures_list:
			printerr("  - %s" % label)
		quit(1)


## The M0 pipeline proof still runs: the seam between simulation and
## presentation is what every later system stands on.
## The empty-section rule is itself checked, because a rule that never fires is the same
## false green one layer up: a harness with a section that records nothing must fail, and
## one whose sections all record something must not.
func _check_empty_section_proof(harness: TestHarness) -> void:
	harness.suite("harness: a section with no checks fails")
	var probe := TestHarness.new()
	probe.suite("a section that runs nothing")
	probe.suite("a section that runs one check")
	probe.expect(true, "this section has a check")
	probe.close()
	harness.expect(probe.failures == 1, "the empty section is one failure")
	harness.expect(probe.failures_list[0].contains("a section that runs nothing"),
		"and the failure names the section that never ran")


func _check_pipeline_proof(harness: TestHarness) -> void:
	harness.suite("pipeline proof")
	var a: RefCounted = WorldStateScript.new(4242)
	var b: RefCounted = WorldStateScript.new(4242)
	a.advance(250)
	b.advance(250)
	var c: RefCounted = WorldStateScript.new(99)
	c.advance(250)
	var restored: RefCounted = WorldStateScript.new(0)
	var ok: bool = restored.from_dict(JSON.parse_string(JSON.stringify(a.to_dict())))
	var future: RefCounted = WorldStateScript.new(1)
	harness.expect(a.tick == 250, "250 steps advance the clock to 250")
	harness.expect(a.checksum == b.checksum, "same seed and steps give the same checksum")
	harness.expect(a.checksum != c.checksum, "a different seed gives a different world")
	harness.expect(ok, "a current-version save is accepted")
	harness.expect(restored.checksum == a.checksum, "checksum survives the round trip")
	harness.expect(future.from_dict({"version": 999}) == false, "an unknown save version is refused")
