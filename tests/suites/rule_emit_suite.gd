extends RefCounted
## A rule's own event, op by op: what the record says, when it is committed, and every way it
## refuses.
##
## The commit is the part that has to be built rather than assumed. The event is staged under an
## id reserved before the effects ran and committed only after all of them applied, because a
## rule that refuses halfway must leave no event behind: an event in the log whose effects did
## not happen is a morning that never occurred, and the twenty rules downstream of it read the
## log, not the world.

const ContentFilesScript := preload("res://scripts/content_files.gd")

## The pre-clock tick docs/02 names: Wednesday 18:40, the evening before the day opens. Authored
## times are minutes and the clock counts seconds, so the rule's guard says -740 and the tick is
## -44400 (docs/07 D1).
const SEED_MINUTES := -740
const SEED_T := -44400

var _config: Dictionary = {}


func run(h: TestHarness) -> void:
	_config = _content_config()
	_the_seeds_event_is_the_logs_first_record(h)
	_a_rule_that_refuses_commits_nothing(h)
	_it_refuses_an_event_the_network_has_no_node_for(h)
	_it_refuses_an_event_with_no_authored_line(h)
	_it_refuses_a_seed_with_no_single_state_cause(h)
	_an_ordinary_rules_event_waits_for_the_clocks_root(h)
	_the_seed_completes_and_the_tray_moves(h)


func _content_config() -> Dictionary:
	var files := ContentFilesScript.read_all()
	return {"content": files, "schema": str(files["schema/echo.schema.json"])}


func _db() -> ContentDb:
	var db := ContentDb.new()
	var files := ContentFilesScript.read_all()
	db.load_from(files, str(files["schema/echo.schema.json"]))
	return db


## The ctx the day builds for the pre-clock pass, with the log and the network on it, because a
## rule's event needs both: the id is the log's and the notability and the line are the content's.
func _ctx(sim: Variant, db: ContentDb, log: CausalLog) -> Dictionary:
	var state := EpisodeState.new(EpisodeState.declared_from(db.episode()))
	var names := {}
	for row in db.records("resident"):
		names[str(row["id"])] = str(row.get("name", row["id"]))
	return {"t": SEED_T, "world": sim.world(), "state": state,
		"belief": BeliefRouter.new(db, names), "moved": {}, "log": log,
		"texts": db.event_texts(), "network": db.network(),
		"root_types": db.network().roots(),
		"seed_state": {"episode.weather.floor_wet": true}}


func _engine(rules: Array) -> RuleEngine:
	var engine := RuleEngine.new()
	engine.load_rules(rules)
	return engine


## The seed's event is the log's first record: at a negative t, with an empty cause.direct and
## the authored state behind it. Everything the record says comes from content, so a wrong line
## or a wrong notability would be a number this file invented.
func _the_seeds_event_is_the_logs_first_record(h: TestHarness) -> void:
	h.suite("emit: the seed's event is the log's first record, with an empty cause and its state")
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	var db := _db()
	var log := CausalLog.new()
	var ctx := _ctx(sim, db, log)
	var engine := _engine([{
		"id": "rule_probe_seed",
		"when": "t == %d" % SEED_MINUTES,
		"then": ["emit object.moved {obj: obj_tray, to: obj_cupboard}"],
		"p_permille": 1000,
		"priority": 900,
		"episode_seed": true,
		"beat_ref": "b_open",
	}])
	h.equal(engine.problems(), [], "the probe seed rule loads")
	var out: Dictionary = RuleSettler.new(engine, SimRng.new(20261207)).seed(SEED_T, ctx)
	h.equal((out["fired"] as Array).size(), 1, "the seed fires")
	h.equal((out["refused"] as Array).size(), 0, "and refuses nothing")
	h.equal((out["events"] as Array).size(), 1, "it commits one event")
	h.equal(log.size(), 1, "the log holds it, and it is the log's first record")
	var record: Dictionary = log.get_event(str((out["events"] as Array)[0]))
	h.equal(EventRecord.check(record), "", "the record is committable")
	h.equal(int(record["t"]), SEED_T, "it happened at the pre-clock tick, which is negative")
	h.equal(str(record["type"]), "object.moved", "its type is the one the content names")
	h.equal((record["cause"]["direct"] as Array).size(), 0, "and it has no cause.direct")
	h.equal(str(record["cause"]["rule"]), "rule_probe_seed", "its cause names the rule")
	var contributing: Array = record["cause"]["contributing"]
	h.equal(contributing.size(), 1, "the authored state cause is one factor")
	h.equal(str((contributing[0] as Dictionary)["ref"]), "state:episode.weather.floor_wet",
		"naming the wet floor the pre_clock block authored")
	h.equal(int((contributing[0] as Dictionary)["weight"]), 1000,
		"at the rule's whole budget, because a seed is certain")
	h.equal(str(record["mechanism"]), "rule_probe_seed@v1", "the mechanism names the rule and version")
	h.equal(int(record["notability"]), db.network().notability_base("object.moved"),
		"its notability is the network's base for the type")
	h.equal(str(record["text"]), str(db.event_texts().get("object.moved:obj_tray", "")),
		"and its line is the authored one for the type and subject")
	h.equal((record["objects"] as Array), ["obj_tray"], "the object the effect named is on the record")
	h.equal((record["effects"] as Array).size(), 0,
		"the record of its own emission is not an effect of itself")


## All or nothing: the event is staged and committed after the last effect, so a rule that
## refuses at a later effect leaves the log as it found it. The reserved id is spent, which is
## the gap docs/02 allows: a gap is honest, an event nobody's effects made is not.
func _a_rule_that_refuses_commits_nothing(h: TestHarness) -> void:
	h.suite("emit: a rule that refuses after its event is staged commits nothing")
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	var db := _db()
	var log := CausalLog.new()
	var ctx := _ctx(sim, db, log)
	var engine := _engine([{
		"id": "rule_probe_half",
		"when": "t == %d" % SEED_MINUTES,
		"then": ["state.episode.rasha_awake = true", "emit object.moved {obj: obj_tray}",
			"belief.gain abdo f_tray_moved 1000", "memory.encode abdo salience 120"],
		"p_permille": 1000,
		"priority": 500,
		"episode_seed": true,
		"beat_ref": "b_open",
	}])
	h.equal(engine.problems(), [], "the probe rule loads")
	# Abdo may already hold the fact from content, so the check is that the gain did not
	# survive the refusal: the value after is the value before, whatever that was.
	var belief_before: Variant = (ctx["belief"] as BeliefRouter).belief_value("abdo", "f_tray_moved")
	var out: Dictionary = RuleSettler.new(engine, SimRng.new(20261207)).seed(SEED_T, ctx)
	h.equal((out["fired"] as Array).size(), 0, "the rule does not fire")
	h.equal((out["refused"] as Array).size(), 1, "it refuses once")
	h.equal(str((out["refused"][0] as Dictionary)["op"]), "memory.encode",
		"at the op after the event was staged and the belief gained")
	h.equal((ctx["belief"] as BeliefRouter).belief_value("abdo", "f_tray_moved"), belief_before,
		"the belief the rule gained is put back with the world")
	h.equal(log.size(), 0, "and the log holds no event")
	h.equal((ctx["state"] as EpisodeState).get_value("rasha_awake", null), null,
		"the state write before it was put back")
	var after := log.commit({"t": 0, "type": "beat.fired", "cause": {"direct": []},
		"effects": [], "notability": 0, "text": "probe"})
	h.equal(after, "ev:000002", "the reserved id is spent, and the gap it leaves is allowed")


func _it_refuses_an_event_the_network_has_no_node_for(h: TestHarness) -> void:
	h.suite("emit: a type the network has no node for refuses, so no one guesses its notability")
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	var db := _db()
	var ctx := _ctx(sim, db, CausalLog.new())
	var out := RuleApply.apply({"op": "emit", "type": "object.vanished",
		"fields": {"obj": "obj_tray"}, "subject": "obj_tray"}, ctx)
	h.equal(str(out["problem"]).contains("no node"), true,
		"the refusal names the missing node: %s" % str(out["problem"]))


func _it_refuses_an_event_with_no_authored_line(h: TestHarness) -> void:
	h.suite("emit: an event with no authored line refuses, naming the type and the subject")
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	var db := _db()
	var ctx := _ctx(sim, db, CausalLog.new())
	var out := RuleApply.apply({"op": "emit", "type": "object.moved",
		"fields": {"obj": "obj_cupboard"}, "subject": "obj_cupboard"}, ctx)
	h.equal(str(out["problem"]).contains("object.moved"), true,
		"the refusal names the type: %s" % str(out["problem"]))
	h.equal(str(out["problem"]).contains("obj_cupboard"), true,
		"and the subject it looked for")


func _it_refuses_a_seed_with_no_single_state_cause(h: TestHarness) -> void:
	h.suite("emit: a seed whose state cause is not one entry refuses rather than splitting a budget")
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	var db := _db()
	var ctx := _ctx(sim, db, CausalLog.new())
	ctx["seed"] = true
	ctx["rule_id"] = "rule_probe_seed"
	ctx["p_permille"] = 1000
	ctx["seed_state"] = {"episode.weather.floor_wet": true, "space.hall_store.unlocked": true}
	var out := RuleApply.apply({"op": "emit", "type": "object.moved",
		"fields": {"obj": "obj_tray"}, "subject": "obj_tray"}, ctx)
	h.equal(str(out["problem"]).contains("exactly one authored state cause"), true,
		"the refusal says what the content has to supply: %s" % str(out["problem"]))


## The clock's root is a separate mechanism and comes later, so an ordinary rule's event waits
## for it instead of standing as a second kind of root. The refusal names it, because a refusal
## that says "not yet" without saying what it waits for is a stub with a sentence on it.
func _an_ordinary_rules_event_waits_for_the_clocks_root(h: TestHarness) -> void:
	h.suite("emit: an ordinary rule's event waits for the clock's root and names it")
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	var db := _db()
	var ctx := _ctx(sim, db, CausalLog.new())
	ctx["seed"] = false
	ctx["rule_id"] = "rule_meeting_opens"
	var out := RuleApply.apply({"op": "emit", "type": "object.moved",
		"fields": {"obj": "obj_tray"}, "subject": "obj_tray"}, ctx)
	h.equal(str(out["problem"]).contains("clock.advanced"), true,
		"the refusal names the root it needs: %s" % str(out["problem"]))


## The reviewer's yardstick for the whole chain: the seed's four effects all apply, so the
## event is committed, the tray is in the cupboard before the first tick, and the twenty rules
## downstream of it can hold their guards. The memory is the one that does not land, and it is
## authored not to: 120 is under the store's 400 threshold, because Abdo moves the tray and
## forgets it. That is an outcome the record states, not a refusal and not a silent skip.
func _the_seed_completes_and_the_tray_moves(h: TestHarness) -> void:
	h.suite("emit: the seed's four effects complete, the tray moves, and the memory is not kept")
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	var pre: Dictionary = (sim._rule_day as RuleDay).report()["pre_clock"]
	h.equal((pre["fired"] as Array), ["rule_abdo_moves_tray"], "the seed fires at the pre-clock tick")
	h.equal((pre["refused"] as Array).size(), 0, "and refuses nothing")
	var tray: Dictionary = sim.world().objects["obj_tray"]
	h.equal(str(tray["container"]), "obj_cupboard", "the tray is in the cupboard")
	h.equal(str(tray["space"]), "hall_store", "and it is still in the hall store")
	h.equal(str(tray["holder"]), "", "in nobody's hands")
	var moved: Dictionary = {}
	for record in (sim._log as CausalLog).all_records():
		if str(record["type"]) == "object.moved":
			moved = record
	h.expect(not moved.is_empty(), "the seed's event is in the log")
	h.equal(int(moved.get("t", 0)), SEED_T, "at the pre-clock tick, before the day opens")
	var encoded: Dictionary = {}
	for effect in (moved.get("effects", []) as Array):
		if str(effect["op"]) == "encode_memory":
			encoded = effect
	h.equal(encoded.get("encoded", true), false,
		"the memory was asked for and not kept: the authored salience is under the threshold")
	h.equal(int(encoded.get("salience", 0)), 120, "at the salience the content authored")
