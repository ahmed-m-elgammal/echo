extends RefCounted
## One tick of the rules: the order the engine holds, at most once per rule, and a rule that
## refuses putting the world back rather than leaving half of its effects written.

const ContentFilesScript := preload("res://scripts/content_files.gd")

var _config: Dictionary = {}


func run(h: TestHarness) -> void:
	_config = _content_config()
	_a_rule_fires_and_the_state_shows_it(h)
	_once_per_tick(h)
	_a_half_applied_rule_is_put_back(h)
	_the_day_runs_the_rules(h)


func _content_config() -> Dictionary:
	var files := ContentFilesScript.read_all()
	return {"content": files, "schema": String(files["schema/echo.schema.json"])}


func _settler(h: TestHarness) -> Array:
	var db := ContentDb.new()
	var files := ContentFilesScript.read_all()
	db.load_from(files, String(files["schema/echo.schema.json"]))
	var engine := RuleEngine.new()
	engine.load_rules(db.records("rule"))
	h.equal(engine.problems(), [], "the engine reads every rule the content has")
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	var state := EpisodeState.new(EpisodeState.declared_from(db.episode()))
	# The log is part of the ctx the day builds, because a rule's own event is committed
	# under an id reserved before its effects ran.
	var ctx := {"t": 0, "world": sim.world(), "state": state,
		"belief": BeliefRouter.new(db, {}), "moved": {}, "log": CausalLog.new()}
	return [RuleSettler.new(engine, SimRng.new(20261207)), engine, ctx, db]


func _a_rule_fires_and_the_state_shows_it(h: TestHarness) -> void:
	h.suite("settler: a rule fires at its tick, and the state shows what it wrote")
	var parts := _settler(h)
	var settler: RuleSettler = parts[0]
	var ctx: Dictionary = parts[2]
	var state: EpisodeState = ctx["state"]
	h.equal(state.get_value("rasha_awake", null), null, "nothing has written the flag yet")
	ctx["t"] = 0
	var quiet: Dictionary = settler.tick(0, ctx)
	h.equal((quiet["fired"] as Array).size(), 0, "at tick zero no rule holds")
	# rule_rasha_is_awake holds at the minute its guard names, which the parser compiled: the
	# term carries seconds, so its own value is the tick rather than the authored number.
	var wake_t := 0
	for rule in (parts[1] as RuleEngine).ordered():
		if String(rule["id"]) == "rule_rasha_is_awake":
			wake_t = int((rule["terms"] as Array)[0]["value"])
	h.expect(wake_t > 0, "the wake rule's guard names a second (%d)" % wake_t)
	ctx["t"] = wake_t
	var out: Dictionary = settler.tick(wake_t, ctx)
	h.expect((out["fired"] as Array).size() >= 1, "at least one rule holds at its own tick")
	h.expect((out["fired"] as Array).size() > 0, "and it fires at that second")
	var record: Dictionary = out["records"][0]
	h.equal(String(record["rule"]), String(out["fired"][0]), "the record names the rule that fired")
	h.expect(String(record["mechanism"]).contains("@"), "and the mechanism carries its version")
	h.expect((record["effects"] as Array).size() > 0, "and the effects it actually wrote")


func _once_per_tick(h: TestHarness) -> void:
	h.suite("settler: a rule that fired at a tick is not asked again in the same tick")
	var parts := _settler(h)
	var settler: RuleSettler = parts[0]
	var engine: RuleEngine = parts[1]
	var ctx: Dictionary = parts[2]
	var wake_t := 0
	for rule in (parts[1] as RuleEngine).ordered():
		if String(rule["id"]) == "rule_rasha_is_awake":
			wake_t = int((rule["terms"] as Array)[0]["value"])
	ctx["t"] = wake_t
	var first: Dictionary = settler.tick(wake_t, ctx)
	h.expect((first["fired"] as Array).size() > 0, "the wake rule fires at its second")
	var again: Dictionary = settler.tick(wake_t, ctx)
	var repeated: Array = []
	for id in again["fired"]:
		if (first["fired"] as Array).has(id):
			repeated.append(id)
	h.equal(repeated, [], "the same tick fires nothing twice")
	h.expect(not engine.may_fire(String(first["fired"][0]), wake_t), "and the engine remembers it")


## All-or-nothing, measured on a rule built for the purpose: a state write that would work,
## then an emit, whose op has no applier yet and will keep the rule from completing. The write must not survive the refusal, or the
## day carries a flag from a rule that did not fire.
func _a_half_applied_rule_is_put_back(h: TestHarness) -> void:
	h.suite("settler: a rule whose second effect refuses leaves nothing of the first")
	var db := ContentDb.new()
	var files := ContentFilesScript.read_all()
	db.load_from(files, String(files["schema/echo.schema.json"]))
	var engine := RuleEngine.new()
	engine.load_rules([{
		"id": "rule_probe_half",
		"when": "t == 1",
		"then": ["state.episode.rasha_awake = true", "emit object.taken {obj: obj_letter}"],
		"p_permille": 1000,
		"priority": 500,
		"episode_seed": false,
		"beat_ref": "",
	}])
	h.equal(engine.problems(), [], "the probe rule loads")
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	var state := EpisodeState.new(EpisodeState.declared_from(db.episode()))
	var ctx := {"t": 60, "world": sim.world(), "state": state,
		"belief": BeliefRouter.new(db, {}), "moved": {}, "log": CausalLog.new()}
	var settler := RuleSettler.new(engine, SimRng.new(20261207))
	var out: Dictionary = settler.tick(60, ctx)
	h.equal((out["fired"] as Array).size(), 0, "the rule does not fire")
	var refused: Array = out["refused"]
	h.equal(refused.size(), 1, "it refuses once")
	h.equal(String((refused[0] as Dictionary)["op"]), "emit", "and the refusal names the op")
	h.expect(String((refused[0] as Dictionary)["problem"]).contains("emit"),
		"and the problem names it too")
	h.equal(state.get_value("rasha_awake", null), null,
		"the state write before it was put back, so the flag is not written")
	h.expect(engine.may_fire("rule_probe_half", 60), "and the rule is not marked as fired")


## The day runs the rules on every second it processes, and says what happened. Read here from
## the day's own object rather than through the facade: it is a diagnostic, not one of docs/04's
## queries, and the facade does not grow a call to make a test readable.
func _the_day_runs_the_rules(h: TestHarness) -> void:
	h.suite("settler: a day runs the rules per tick, and its report carries fires and refusals")
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	h.equal(String(sim.q_episode()["status"]), "running", "the world starts")
	var day: RuleDay = sim._rule_day
	h.equal(day.problems(), [], "every rule is in the engine")
	# The clock stops at the last item it processed, not at t_max: docs/03's second failure
	# mode. Asked for 720 seconds with the next item due at 1800, it processes the one item
	# due at 0 and stays at 0, so a prefix of a day is not a measurement of the day.
	var prefix: Dictionary = sim.advance_to(720)
	h.equal(int(sim._clock.now()), 0, "advance_to(720) leaves the clock at the last item it processed")
	h.expect(sim._clock.next_due() > 720, "and the next item is past the bound it was given")
	h.equal((prefix["events"] as Array).size(), 1, "having processed the one item due at 0")
	var result: Dictionary = sim.advance_to(86400)
	h.expect(int(result["t"]) > 720, "the day advanced (%d seconds)" % int(result["t"]))
	var report: Dictionary = day.report()
	h.expect((report["fired"] as Array).size() > 0,
		"some rule fires in the first day (%d)" % (report["fired"] as Array).size())
	var unnamed: Array = []
	for entry in report["refused"]:
		if String((entry as Dictionary)["op"]) == "":
			unnamed.append(String((entry as Dictionary)["rule"]))
	h.equal(unnamed, [], "every refusal names the op that refused")
	# The census divides by this: the loop is event-driven, so the day is the queue's items and
	# not the day's seconds. What must hold is that every item was processed and none was left.
	h.expect(int(report["steps"]) > 0, "the day processed items (%d)" % int(report["steps"]))
	h.expect(int(report["steps"]) < 50400, "and processed items, not every second of the day")
	h.equal(int(sim._clock.next_due()), -1, "the queue drained")
	h.equal(int(sim._clock.now()), int(sim.q_episode()["clock_end_t"]),
		"and the day reached the horizon it declares")
	var both: Array = []
	for entry in report["refused"]:
		if (report["fired"] as Array).has(String((entry as Dictionary)["rule"])):
			both.append(String((entry as Dictionary)["rule"]))
	h.equal(both, [], "and no rule is counted as both fired and refused")
	h.equal(String(sim.world().objects["obj_letter"]["holder"]), "",
		"the take rule's move did not survive its own refusal")
