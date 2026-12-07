extends RefCounted
## The facade: determinism proven by digest and by event ids, chunk
## independence, snapshot and restore mid-run, and a refusal that refuses.

const ContentFilesScript := preload("res://scripts/content_files.gd")

var _config: Dictionary = {}


func run(h: TestHarness) -> void:
	_config = _content_config()
	_boot(h)
	_determinism(h)
	_restore(h)
	_need_clock(h)
	_refusals(h)


func _content_config() -> Dictionary:
	var files := ContentFilesScript.read_all()
	return {"content": files, "schema": String(files["schema/echo.schema.json"])}


func _boot(h: TestHarness) -> void:
	h.suite("sim: the episode boots from content")
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	var episode: Dictionary = sim.q_episode()
	h.equal(String(episode["status"]), "running", "the world starts")
	h.equal(int(episode["clock_end_t"]), 50400, "the day ends at 50400 seconds")
	h.equal(int(episode["tokens_left"]), 3, "the intervention budget comes from the episode")
	var contents: Array = sim.q_contents(&"hall_store")
	h.expect(contents.size() > 0, "the store room holds objects")
	h.expect(sim.q_contents(&"nowhere").is_empty(), "a space that does not exist holds nothing")
	var held: Dictionary = sim.q_belief(&"mariam", &"f_mariam_brother")
	h.equal(held["value"], true, "an authored belief is in the store at tick zero")
	h.equal(int(held["confidence_milli"]), 1000, "with the confidence content gave it, not a rounded one")
	h.equal(sim.q_belief(&"mariam", &"f_sami_took"), {}, "and a fact she never met has no row at all")
	h.expect(sim.q_beliefs(&"mariam").size() >= 5, "her whole store answers")
	h.expect(str(sim.snapshot()["queue"]).contains("belief_decay"), "the ageing pass is a queued consequence, not a read-time fix")
	var refused: Dictionary = sim.intervene({"type": "move_object"})
	h.expect(not bool(refused["accepted"]), "an intervention is refused while M2-21 is unbuilt")
	h.equal(String(refused["reason_code"]), "unsupported_intervention", "the refusal carries a code the UI can render")
	# The seed rule fires before the clock starts, so tick zero holds its event and nothing
	# else. This used to assert zero events; it now names the event, the rule that caused it and
	# the absence of anything before it, so a second event at zero fails here instead of passing.
	var at_zero: Array = sim.q_events({})
	h.equal(at_zero.size(), 1, "tick zero holds one event, the seed's own, and nothing else")
	if at_zero.size() == 1:
		var seed_event: Dictionary = at_zero[0]
		h.equal(String(seed_event["type"]), "object.moved", "and it is the tray moving")
		var seed_cause: Dictionary = seed_event.get("cause", {})
		h.equal(String(seed_cause.get("rule", "")), "rule_abdo_moves_tray",
			"caused by the seed rule rather than by the clock")
		h.expect((seed_cause.get("direct", []) as Array).is_empty(),
			"with no event before it, because it fires before the clock starts")


func _determinism(h: TestHarness) -> void:
	h.suite("sim: determinism, proven by digest and by event ids")
	var a := h.sim(&"the_missing_letter", 4242, _config)
	var b := h.sim(&"the_missing_letter", 4242, _config)
	h.equal(a.digest(), b.digest(), "two fresh worlds with the same seed hash the same")
	a.advance_to(50400)
	b.advance_to(50400)
	h.equal(a.digest(), b.digest(), "a full day later the digests still match")
	var ids_a: Array = []
	for event in a.q_events({}):
		ids_a.append(String(event["id"]))
	var ids_b: Array = []
	for event in b.q_events({}):
		ids_b.append(String(event["id"]))
	h.equal(ids_a, ids_b, "the same seed produces the same event ids in the same order")
	var absences: Array = a.q_events({"type": "expectation_failed"})
	h.expect(absences.size() == 7, "the seven authored expectations each failed once")
	# One belief moved over the whole day and it is the seed's. The check names whose it is and
	# which event caused it, so a second belief moving fails here rather than being averaged away
	# by a count that reads the same for one and for one too many.
	var seed_id := String((a.q_events({})[0] as Dictionary)["id"])
	var moved: Array = a.q_events({"type": "belief.updated"})
	h.equal(moved.size(), 1, "one belief moved over the day, and only one")
	if moved.size() == 1:
		var belief_event: Dictionary = moved[0]
		h.equal(String(belief_event.get("actor", "")), "abdo", "and it is abdo's")
		var belief_cause: Dictionary = belief_event.get("cause", {})
		var belief_direct: Array = belief_cause.get("direct", [])
		h.expect(belief_direct.size() == 1
			and String((belief_direct[0] as Dictionary).get("event", "")) == seed_id,
			"caused by the seed's event, so the line hangs off the morning rather than floating")
		h.expect(String(belief_event.get("text", "")).contains("tray"), "and it says what moved")
	var first: Dictionary = a.q_event(String(absences[0]["id"]))
	h.equal(String(first["type"]), "expectation_failed", "the first event is the first absence")
	h.expect(String(first["text"]).contains("Mariam"), "the line comes from the event text data")
	h.expect(int(first["notability"]) > 0, "an absence is notable")

	h.suite("sim: the event stream does not depend on how time is asked for")
	var chunked := h.sim(&"the_missing_letter", 4242, _config)
	for i in 60:
		chunked.advance_to((i + 1) * 840)
	h.equal(chunked.digest(), a.digest(), "sixty small advances reach the same state as one large one")
	var chunked_ids: Array = []
	for event in chunked.q_events({}):
		chunked_ids.append(String(event["id"]))
	h.equal(chunked_ids, ids_a, "and the same event ids")


func _restore(h: TestHarness) -> void:
	h.suite("sim: snapshot and restore, taken mid-run")
	var original := h.sim(&"the_missing_letter", 777, _config)
	original.advance_to(9000)
	var snap: Dictionary = original.snapshot()
	var digest_at_snapshot: String = original.digest()
	h.expect(not Snapshot.contains_float(snap), "no float reaches the snapshot")
	h.equal(int(snap["t"]), 9000, "the snapshot is taken where the run is")
	h.expect(original.q_events({}).size() >= 2, "some of the day has already happened")
	# The log is history and lives in the save layer (docs/04 invariant 9), so a
	# real load hands it back next to the snapshot. That is what this line stands
	# in for, and it is why the restore has to take each id from its record.
	snap["log"] = original.q_events({})
	var restored := h.sim(&"the_missing_letter", 777, _config)
	restored.restore(snap)
	h.equal(restored.digest(), original.digest(), "restore reproduces the state hash exactly")
	original.advance_to(50400)
	restored.advance_to(50400)
	h.equal(restored.digest(), original.digest(), "both continue to the same end state")
	var ids_a: Array = []
	for event in original.q_events({}):
		ids_a.append(String(event["id"]))
	var ids_b: Array = []
	for event in restored.q_events({}):
		ids_b.append(String(event["id"]))
	h.equal(ids_b, ids_a, "the restored run emits the same event ids")
	h.expect(original.snapshot().has("beliefs"), "the snapshot carries the beliefs")
	h.equal(restored.q_beliefs(&"nabil"), original.q_beliefs(&"nabil"), "and a restored world holds the same ones")
	h.expect(not original.snapshot().has("log"), "the snapshot carries log_head and not the log")
	var handed := original.snapshot()
	var before := original.digest()
	handed["queue"].clear()
	handed["residents"].clear()
	handed["memories"].clear()
	handed["beliefs"].clear()
	h.equal(original.digest(), before, "editing a returned snapshot leaves the simulation untouched")


## The need clock is state: a need whose value and second are saved separately is a
## need nothing can age. Two worlds that differ only in when a need last moved must
## hash differently, or the field is a constant pretending to be a timestamp.
func _need_clock(h: TestHarness) -> void:
	h.suite("sim: the need clock is state, and it is in the digest")
	var world := WorldState.new()
	world.build([], [], [], {}, {"abdo": {"needs": {"rest": 500}}})
	h.expect(world.touch_need("abdo", "rest", -100, 700), "a need moves through one write path")
	h.equal(int(world.residents["abdo"]["needs"]["rest"]["value"]), 400, "and the value moves")
	h.equal(int(world.residents["abdo"]["needs"]["rest"]["last_update_t"]), 700, "and the second it moved moves with it")
	h.expect(not world.touch_need("abdo", "restlessness", -100, 700), "a need the world does not have is refused")
	h.expect(not world.touch_need("nobody", "rest", -100, 700), "and so is a resident it does not have")

	var sim := h.sim(&"the_missing_letter", 9, _config)
	var a: Dictionary = sim.snapshot()
	var b: Dictionary = a.duplicate(true)
	var who := String((b["residents"] as Dictionary).keys()[0])
	var kind := String((b["residents"][who]["needs"] as Dictionary).keys()[0])
	b["residents"][who]["needs"][kind]["last_update_t"] = int(b["residents"][who]["needs"][kind]["last_update_t"]) + 1
	h.expect(Snapshot.digest(a) != Snapshot.digest(b), "a need that last moved a second later hashes differently")
	b["residents"][who]["needs"][kind]["last_update_t"] = int(b["residents"][who]["needs"][kind]["last_update_t"]) - 1
	h.equal(Snapshot.digest(a), Snapshot.digest(b), "and putting it back restores the hash")
	var c: Dictionary = a.duplicate(true)
	var beliefs: Array = c["beliefs"]
	h.expect(beliefs.size() > 0, "the snapshot carries belief rows")
	beliefs[0]["confidence_milli"] = int(beliefs[0]["confidence_milli"]) - 1
	h.expect(Snapshot.digest(a) != Snapshot.digest(c), "a belief a milli less sure hashes differently")


func _refusals(h: TestHarness) -> void:
	h.suite("sim: a bad start refuses to start")
	var no_config := EchoSim.create(&"the_missing_letter", 1, {})
	h.equal(String(no_config.q_episode()["status"]), "refused", "a create without content is refused")
	h.equal(no_config.tick()["events"], [], "a refused world does not tick")
	h.equal(no_config.digest(), "", "a refused world has no digest")
	var broken := _content_config()
	broken["content"]["world/residents.json"] = String(broken["content"]["world/residents.json"]).replace("\"age\": 41,", "\"age\": \"41\",")
	var bad := EchoSim.create(&"the_missing_letter", 1, broken)
	h.equal(String(bad.q_episode()["status"]), "refused", "a bad record refuses the start")
	var issues: Array = bad.q_episode()["issues"]
	h.expect(issues.size() > 0, "the refusal carries the issues")
	h.equal(String(issues[0]["file"]), "world/residents.json", "the issue names the file")
	h.expect(int(issues[0]["line"]) > 1, "the issue names the line")
	var no_key := _content_config()
	var tuning: Dictionary = JSON.parse_string(String(no_key["content"]["world/tuning.json"]))
	tuning["payload"]["belief"].erase("decay_window_ticks")
	no_key["content"]["world/tuning.json"] = JSON.stringify(tuning)
	var thin := EchoSim.create(&"the_missing_letter", 1, no_key)
	h.equal(String(thin.q_episode()["status"]), "refused",
		"a belief block missing a key refuses the boot rather than reading it as zero")
	h.expect(String(thin.q_episode()["issues"][0]["path"]).contains("decay_window_ticks"),
		"and the refusal names the key it is missing")
	var wrong_episode := EchoSim.create(&"an_episode_that_does_not_exist", 1, _config)
	h.equal(String(wrong_episode.q_episode()["status"]), "refused", "asking for an episode the content does not hold is refused")
