extends RefCounted
## The authored day: beats queued at their at_t and firing `beat.fired`, boundaries
## derived from the schedules and committing nothing (docs/03 step 8, docs/02 "A
## schedule boundary is not an event").
##
## The two failures this suite exists to catch are a day that runs dry before its
## horizon, and a beat that quietly becomes notable or becomes a memory.

const ContentFilesScript := preload("res://scripts/content_files.gd")

var _config: Dictionary = {}


func run(h: TestHarness) -> void:
	var files := ContentFilesScript.read_all()
	_config = {"content": files, "schema": String(files["schema/echo.schema.json"])}
	_the_day_is_queued(h)
	_a_beat_is_a_root(h)
	_a_beat_is_not_a_memory(h)
	_a_boundary_moves_people(h)
	_a_boundary_names_a_bad_space(h)
	_the_day_is_reproducible(h)


func _sim(seed: int) -> EchoSim:
	return EchoSim.create(&"the_missing_letter", seed, _config)


func _the_day_is_queued(h: TestHarness) -> void:
	h.suite("director: every authored beat is queued, and every one fires")
	var sim := _sim(11)
	h.equal(sim.q_episode()["beats_fired"], [], "nothing has fired at tick zero")
	sim.advance_to(50400)
	h.equal(int(sim.q_episode()["t"]), 50400, "the run reaches the declared horizon")
	var fired: Array = sim.q_episode()["beats_fired"]
	h.equal(fired.size(), 10, "all ten authored beats fired")
	h.equal(String(fired[0]), "b_open@v1", "in authored order, the opening first")
	h.equal(String(fired[-1]), "b_aftermath@v1", "and the close last")
	var at: Array = []
	for event in sim.q_events({"type": "beat.fired"}):
		at.append(int(event["t"]))
	var sorted := at.duplicate()
	sorted.sort()
	h.equal(at, sorted, "the beats are in time order in the log")


func _a_beat_is_a_root(h: TestHarness) -> void:
	h.suite("director: a beat is a root, and no resident sees it")
	var sim := _sim(12)
	sim.advance_to(0)
	var events: Array = sim.q_events({"type": "beat.fired"})
	h.equal(events.size(), 1, "the opening beat fires at tick zero")
	var beat: Dictionary = events[0]
	h.equal(String(beat["mechanism"]), "b_open@v1", "the mechanism names the beat and its version")
	h.equal(beat["cause"]["direct"], [], "it carries no cause, because it is authored")
	h.equal(beat["perceivers"], [], "nobody perceived it")
	h.equal(int(beat["notability"]), 0, "structure is logged and never notable")
	h.expect(String(beat["text"]) != "", "the line comes from the event text data")
	h.expect(not String(beat["text"]).contains("{"), "and carries no unfilled placeholder")
	h.equal(String(beat["inputs"]["episode"]["value"]), "the_missing_letter", "it names the episode it belongs to")
	h.equal(beat["inputs"]["at_t"]["from_event"], null, "a beat reads nothing an event supplied")


func _a_beat_is_not_a_memory(h: TestHarness) -> void:
	h.suite("director: a beat encodes no memory for anyone")
	var sim := _sim(13)
	var before: int = (sim.snapshot()["memories"] as Array).size()
	sim.advance_to(0)
	h.equal((sim.snapshot()["memories"] as Array).size(), before,
		"the opening beat leaves every memory store as it was")


func _a_boundary_moves_people(h: TestHarness) -> void:
	h.suite("director: a boundary moves people and commits nothing")
	var sim := _sim(14)
	# mariam's second block starts at minute 90, so the boundary is at 5400 seconds.
	sim.advance_to(5399)
	var before_events: int = sim.q_events({}).size()
	var early: String = String(sim.snapshot()["residents"]["mariam"]["space"])
	sim.advance_to(5400)
	var late: String = String(sim.snapshot()["residents"]["mariam"]["space"])
	h.expect(early != late, "she is somewhere else after the boundary")
	h.equal(late, "building_yard", "in the space the authored block names")
	h.equal(sim.q_events({}).size(), before_events, "and the boundary commits no event")


## A schedule naming a space the world does not have is a content bug the validator does
## not catch, so the boundary reports it instead of moving someone into nothing.
func _a_boundary_names_a_bad_space(h: TestHarness) -> void:
	h.suite("director: a boundary naming a space that does not exist is reported")
	var broken: Dictionary = _config["content"].duplicate(true)
	broken["world/schedules.json"] = String(broken["world/schedules.json"]).replace(
		"\"space\": \"building_yard\"", "\"space\": \"nowhere\"")
	var sim := EchoSim.create(&"the_missing_letter", 15, {"content": broken, "schema": _config["schema"]})
	h.equal(String(sim.q_episode()["status"]), "running", "the world starts: this is a runtime guard")
	sim.advance_to(5400)
	var named := false
	for line in sim.q_episode()["diagnostics"]:
		if String(line).contains("unknown space 'nowhere'"):
			named = true
	h.expect(named, "the boundary names the space a designer mistyped")
	h.equal(String(sim.snapshot()["residents"]["mariam"]["space"]), "mariam_flat",
		"and she stays where she was rather than moving into nothing")
	h.expect(not _sim(15).world().move_to("nobody", "hall"), "a resident this world does not have does not move")


func _the_day_is_reproducible(h: TestHarness) -> void:
	h.suite("director: the day is the same day twice, and it survives a save")
	var a := _sim(16)
	var b := _sim(16)
	a.advance_to(50400)
	b.advance_to(50400)
	h.equal(a.digest(), b.digest(), "two runs of the authored day hash the same")
	var snap: Dictionary = a.snapshot()
	snap["log"] = a.q_events({})
	var restored := _sim(16)
	restored.restore(snap)
	h.equal(restored.q_episode()["beats_fired"], a.q_episode()["beats_fired"],
		"a restored world reports the beats the log holds, not a counter of its own")
	h.equal(restored.digest(), a.digest(), "and it is the same world")
