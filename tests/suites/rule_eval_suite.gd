extends RefCounted
## The evaluator, against a state built from the content rather than a hand-made one: the
## seed rule's guard is three real terms, and it is true only when the floor is wet.

const ContentFilesScript := preload("res://scripts/content_files.gd")

var _config: Dictionary = {}


func run(h: TestHarness) -> void:
	_config = _content_config()
	_every_kind_answers(h)
	_a_real_rule(h)


func _content_config() -> Dictionary:
	var files := ContentFilesScript.read_all()
	return {"content": files, "schema": String(files["schema/echo.schema.json"])}


## The kinds the dump can report must all have an answer, including any kind the content
## does not use yet, because an unimplemented kind that reads false is a dead rule.
func _every_kind_answers(h: TestHarness) -> void:
	h.suite("rules: every kind the dump reports has an evaluation")
	var files := ContentFilesScript.read_all()
	var rows: Array = JSON.parse_string(String(files["world/rules.json"]))["payload"]
	for kind in GuardDump.kinds(GuardDump.of(rows)):
		h.expect(RuleEval.covers(String(kind)), "kind '%s' has an evaluation" % kind)
	var unknown := RuleEval.holds({"kind": "glimpses", "who": "abdo"}, {})
	h.expect(not bool(unknown["value"]), "a kind nobody implements does not answer true")
	h.expect(String(unknown["problem"]).contains("glimpses"),
		"it refuses, naming the kind: %s" % unknown["problem"])


func _a_real_rule(h: TestHarness) -> void:
	h.suite("rules: the seed rule's guard, evaluated against the world the content builds")
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	var db := ContentDb.new()
	var files := ContentFilesScript.read_all()
	db.load_from(files, String(files["schema/echo.schema.json"]))
	var row: Dictionary = db.by_id("rule", "rule_abdo_moves_tray")
	var terms: Array = GuardParser.parse(String(row["when"]), String(row["id"]))["terms"]
	h.equal(terms.size(), 3, "the seed rule's guard is three terms")
	var world: WorldState = sim.world()
	world.move_to("abdo", "hall_store")
	var state := EpisodeState.new(EpisodeState.declared_from(db.episode()))
	var ctx := {"t": int(terms[0]["value"]), "world": world, "state": state,
		"belief": BeliefRouter.new(db, {}), "moved": {}}
	var dry := true
	for term in terms:
		dry = dry and bool(RuleEval.holds(term, ctx)["value"])
	h.expect(not dry, "with a dry floor the seed rule does not hold")
	state.set_value("weather.floor_wet", true)
	var wet := true
	for term in terms:
		var answer: Dictionary = RuleEval.holds(term, ctx)
		h.equal(String(answer["problem"]), "", "term '%s' evaluates without a problem" % term["text"])
		wet = wet and bool(answer["value"])
	h.expect(wet, "with the floor wet and Abdo in the store-room, all three terms hold")
	var later := ctx.duplicate(true)
	later["t"] = 0
	h.expect(not bool(RuleEval.holds(terms[0], later)["value"]),
		"and the clock term is false once the day has started, so the seed cannot fire twice")
