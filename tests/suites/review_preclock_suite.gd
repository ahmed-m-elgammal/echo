extends RefCounted

const ContentFilesScript := preload("res://scripts/content_files.gd")
## The pre-clock pass, as the contract docs/02 states rather than as the day behaves. It is two
## tests rather than one, because the pass exists now and the seed's effect does not: the first
## asserts what holds, and the second is a named skip whose reason narrowed to the one thing
## still untrue. Half a test, with the tray assertion dropped, would read as coverage of
## something it had stopped checking.
##
## docs/02: "The engine evaluates rules once at that tick, and it evaluates only the rules marked
## episode_seed. No ordinary rule runs there, however its guard reads. Then the clock starts at 0
## with whatever the seed left behind." Nothing is reset at t=0, so the seed's effect is ordinary
## world state from that tick onward.


func run(h: TestHarness) -> void:
	_the_seed_is_asked_at_its_tick(h)
	_the_tray_is_in_the_cupboard_before_the_first_tick(h)


## What holds today: the pass exists, it runs at the tick the block names, and the seed is the
## rule it asks. It is one test and not half of one, so the tray check below is not quietly
## dropped from a green assertion: the seed refuses at emit, which has no applier, and the
## refusal says so.
func _the_seed_is_asked_at_its_tick(h: TestHarness) -> void:
	h.suite("pre-clock: the pass runs at pre_clock.at_t, and the seed is the rule it asks")
	var files := ContentFilesScript.read_all()
	var config := {"content": files, "schema": String(files["schema/echo.schema.json"])}
	var sim := EchoSim.create(&"the_missing_letter", 4242, config)
	h.expect(not sim.snapshot().is_empty(), "the world under test constructed")
	var pre: Dictionary = (sim._rule_day.report() as Dictionary)["pre_clock"]
	h.equal(bool(pre["ran"]), true, "the pre-clock pass ran")
	h.equal(int(pre["t"]), -44400, "at the authored tick, in seconds")
	h.equal((pre["problems"] as Array).size(), 0, "and the block's own writes all landed")
	h.equal(String(sim.world().residents["abdo"]["space"]), "hall_store",
		"the block's placement is the world the clock starts from")
	h.equal(sim._state.get_value("episode.weather.floor_wet", null), true,
		"and its flag is ordinary episode state from that tick onward")
	var named: Array = []
	for entry in pre["refused"]:
		named.append(String((entry as Dictionary)["rule"]))
	for entry in pre["fired"]:
		named.append(String(entry))
	h.expect(named.has("rule_abdo_moves_tray"),
		"the report names the seed rule rather than passing over it in silence")
	h.equal(int(sim._clock.now()), 0, "and the clock still starts at zero")
	h.equal(int(sim._rule_day.report()["steps"]), 0, "with no step taken before it")


## What does not hold yet, with the one reason narrowed to what is still untrue.
func _the_tray_is_in_the_cupboard_before_the_first_tick(h: TestHarness) -> void:
	h.suite("pre-clock: the seed's effect is the world at t=0")
	h.skip("obj_tray is in obj_cupboard before the first tick",
		"the seed reaches its third effect and refuses at emit, which has no applier: the "
		+ "report reads op emit with 'effect op emit has no applier'. The move before it is "
		+ "put back by all-or-nothing, so obj_tray stays in hall_store with an empty container. "
		+ "Unskip when emit lands with the seed's authored root event, then belief.gain and "
		+ "memory.encode, which the same then block needs before the rule can complete")
