extends RefCounted
## The evaluator, against a state built from the content rather than a hand-made one: the
## seed rule's guard is three real terms, and it is true only when the floor is wet.

const ContentFilesScript := preload("res://scripts/content_files.gd")

var _config: Dictionary = {}


func run(h: TestHarness) -> void:
	_config = _content_config()
	_every_kind_answers(h)
	_a_real_rule(h)
	_a_rule_fires_end_to_end(h)
	_once_per_tick(h)
	_move_writes_both(h)
	_an_unwritten_flag_is_false(h)


func _content_config() -> Dictionary:
	var files := ContentFilesScript.read_all()
	return {"content": files, "schema": String(files["schema/echo.schema.json"])}


## Every kind the parser can emit has either an evaluation or a named reason it has none.
## The list is the parser's own, not the kinds the content happens to use: a kind no guard
## writes today is a kind the next guard can write, and an evaluator with no answer for it
## is a rule that refuses the tick rather than one that reads false.
func _every_kind_answers(h: TestHarness) -> void:
	h.suite("rules: every kind the parser can emit has an evaluation or a named gap")
	var files := ContentFilesScript.read_all()
	var rows: Array = JSON.parse_string(String(files["world/rules.json"]))["payload"]
	var unnamed: Array = []
	for kind in GuardParser.KINDS:
		var k := String(kind)
		var covered := RuleEval.covers(k)
		var excused := RuleEval.NOT_YET.has(k)
		if not covered and not excused:
			unnamed.append(k)
		h.expect(not (covered and excused), "kind '%s' is not both evaluated and excused" % k)
	h.equal(unnamed.size(), 0, "every kind is evaluated or named as a gap (%s)" % " | ".join(unnamed))
	var dump := GuardDump.of(rows)
	var outside: Array = []
	for kind in GuardDump.kinds(dump):
		if not GuardParser.KINDS.has(String(kind)):
			outside.append(String(kind))
	h.equal(outside, [], "every kind the dump finds in the content is one the parser can emit")
	var unknown := RuleEval.holds({"kind": "glimpses", "who": "abdo"}, {})
	h.expect(not bool(unknown["value"]), "a kind nobody implements does not answer true")
	h.expect(String(unknown["problem"]).contains("glimpses"),
		"it refuses, naming the kind: %s" % unknown["problem"])


## One real rule, from guard to a state that changed. rule_rasha_is_awake is the whole
## shape in one op: its guard is the clock and its own flag, and its then block is the
## flag it writes, so the effect is visible in the state afterwards and the rule cannot
## fire twice.
## What stops a rule firing again while its guard keeps holding is the engine's fired set,
## not the content happening to self-disable: a rule that emits on a condition that
## persists would otherwise fire every tick and nothing would say so.
func _once_per_tick(h: TestHarness) -> void:
	h.suite("rules: a rule fires at most once per tick, whatever its guard does")
	var files := ContentFilesScript.read_all()
	var rows: Array = JSON.parse_string(String(files["world/rules.json"]))["payload"]
	var engine := RuleEngine.new()
	engine.load_rules(rows)
	h.equal(engine.size(), rows.size(), "every rule in the data loads into the engine")
	h.expect(engine.may_fire("rule_meeting_opens", 43200), "a rule may fire the first time")
	engine.mark_fired("rule_meeting_opens", 43200)
	h.expect(not engine.may_fire("rule_meeting_opens", 43200), "and not twice in the same tick")
	h.expect(engine.may_fire("rule_meeting_opens", 43201), "but the next tick is a new chance")
	engine.clear_tick(43200)
	h.expect(engine.may_fire("rule_meeting_opens", 43200), "and a cleared tick is a chance again")
	h.equal(engine.fired_count(), 0, "with nothing left recorded")
	var order := []
	for row in engine.ordered():
		order.append("%03d:%s" % [1000 - int(row["priority"]), String(row["id"])])
	var sorted_ok := true
	for i in range(1, order.size()):
		if String(order[i]) < String(order[i - 1]):
			sorted_ok = false
	h.expect(sorted_ok, "the order is priority descending, then id")
	h.equal(engine.seeded().size(), 1, "and one rule fires before the clock starts")


func _a_rule_fires_end_to_end(h: TestHarness) -> void:
	h.suite("rules: a real rule fires end to end and the state shows it")
	var files := ContentFilesScript.read_all()
	var db := ContentDb.new()
	db.load_from(files, String(files["schema/echo.schema.json"]))
	var row: Dictionary = db.by_id("rule", "rule_rasha_is_awake")
	var parsed := GuardParser.parse(String(row["when"]), String(row["id"]))
	var block := EffectParser.parse(row["then"], String(row["id"]))
	h.equal(parsed["problems"], [], "the guard parses")
	h.equal(block["effects"].size(), 1, "the then block is one effect")
	var world := WorldState.new()
	var state := EpisodeState.new(EpisodeState.declared_from(db.episode()))
	var ctx := {"t": 0, "world": world, "state": state,
		"belief": BeliefRouter.new(db, {}), "moved": {}}
	var awake := true
	for term in parsed["terms"]:
		awake = awake and bool(RuleEval.holds(term, ctx)["value"])
	h.expect(not awake, "before the minute the guard names she is asleep and the rule does not hold")
	# The authored guard is in minutes and the term carries seconds, so the tick that
	# turns the rule over is the term's own value: reading 161 here would test the
	# parser's multiplication rather than the rule.
	ctx["t"] = int(parsed["terms"][0]["value"])
	awake = true
	for term in parsed["terms"]:
		awake = awake and bool(RuleEval.holds(term, ctx)["value"])
	h.expect(awake, "at the minute the guard names it holds")
	h.equal(state.get_value("rasha_awake", null), null, "and nothing has written the flag yet")
	var applied := RuleApply.apply(block["effects"][0], ctx)
	h.equal(String(applied["problem"]), "", "the effect applies with no problem")
	h.equal(state.get_value("rasha_awake", null), true, "the state shows what the rule did")
	h.equal(String(applied["record"]["path"]), "episode.rasha_awake", "and the record names the path it wrote")
	awake = true
	for term in parsed["terms"]:
		awake = awake and bool(RuleEval.holds(term, ctx)["value"])
	h.expect(not awake, "so the same rule no longer holds, which is what stops it firing twice")
	var unknown := RuleApply.apply({"op": "glimpses"}, ctx)
	h.expect(String(unknown["problem"]).contains("glimpses"), "an op with no applier refuses, naming itself")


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


## A declared flag nobody has written yet is false. Reading it as null made `flag == false`
## and `not flag` disagree about the same path, and the `== false` spelling is the one that
## fails closed: rule_hoda_keeps_confidence is written that way, its flag is set true by a
## meeting rule and never set false, so before this fix the guard could not be true at any
## tick of the day and the rule was dead in a way every static check passed.
func _an_unwritten_flag_is_false(h: TestHarness) -> void:
	h.suite("rules: a declared flag nobody wrote yet reads false, both ways it can be written")
	var files := ContentFilesScript.read_all()
	var episode: Dictionary = JSON.parse_string(String(files["episodes/the_missing_letter.json"]))["payload"]
	var state := EpisodeState.new(EpisodeState.declared_from(episode))
	h.expect(state.declared("episode.abdo_under_blame"), "the path is declared by the episode")
	h.expect(not state.has("abdo_under_blame"), "and nothing has written it")
	var ctx := {"state": state}
	var is_false: Dictionary = RuleEval.holds(
		(GuardParser.parse("state.episode.abdo_under_blame == false", "probe")["terms"] as Array)[0], ctx)
	var negated: Dictionary = RuleEval.holds(
		(GuardParser.parse("not state.episode.abdo_under_blame", "probe")["terms"] as Array)[0], ctx)
	var is_true: Dictionary = RuleEval.holds(
		(GuardParser.parse("state.episode.abdo_under_blame == true", "probe")["terms"] as Array)[0], ctx)
	h.equal(bool(is_false["value"]), true, "the path equals false before anything sets it")
	h.equal(bool(negated["value"]), true, "and the negation agrees with it")
	h.equal(bool(is_true["value"]), false, "and it does not equal true")
	state.set_value("episode.abdo_under_blame", true)
	var after: Dictionary = RuleEval.holds(
		(GuardParser.parse("state.episode.abdo_under_blame == false", "probe")["terms"] as Array)[0], ctx)
	h.equal(bool(after["value"]), false, "once a rule sets it, the same term answers false")


## A move writes both representations of a hand in one place. Before the applier existed,
## every holds term in the content was false for every resident, because nothing could put
## anything in a hand: the same defect as the flag nothing wrote, one layer out, and it
## would have been invisible until a rule that reads a hand quietly never fired.
func _move_writes_both(h: TestHarness) -> void:
	h.suite("rules: a move writes the object's holder and the resident's hand together")
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	var db := ContentDb.new()
	var files := ContentFilesScript.read_all()
	db.load_from(files, String(files["schema/echo.schema.json"]))
	var world: WorldState = sim.world()
	var state := EpisodeState.new(EpisodeState.declared_from(db.episode()))
	var ctx := {"t": 0, "world": world, "state": state,
		"belief": BeliefRouter.new(db, {}), "moved": {}}
	h.equal(String(world.objects["obj_letter"]["holder"]), "", "the letter starts in no hand")
	h.equal(world.residents["sami"]["held"], [], "and Sami's hands are empty")
	h.expect(not bool(RuleEval.holds({"kind": "holds", "who": "sami",
		"object": "obj_letter"}, ctx)["value"]), "so the holds term is false before the rule runs")
	var take := EffectParser.parse(db.by_id("rule", "rule_sami_takes_letter")["then"],
		"rule_sami_takes_letter")
	h.equal(take["problems"], [], "the take's then block parses")
	var moved := RuleApply.apply(take["effects"][0], ctx)
	h.equal(String(moved["problem"]), "", "the move applies with no problem")
	h.equal(String(world.objects["obj_letter"]["holder"]), "sami", "the object names the hand it is in")
	h.equal(world.residents["sami"]["held"], ["obj_letter"], "and the hand names the object it holds")
	h.equal(String(world.objects["obj_letter"]["space"]), String(world.residents["sami"]["space"]),
		"the letter is wherever Sami is, which is the only place a hand can be")
	h.equal(String(world.objects["obj_letter"]["container"]), "", "a hand is not inside a cupboard")
	h.equal(int(world.objects["obj_letter"]["version"]), 1, "and it is a new version of itself")
	h.expect(bool(RuleEval.holds({"kind": "holds", "who": "sami",
		"object": "obj_letter"}, ctx)["value"]),
		"the holds term that was dead for every resident now answers")
	h.equal(String(moved["record"]["op"]), "move", "the record is a move")
	h.equal(String(moved["record"]["from"]), "hall_store", "it says where the letter came from")
	h.equal(String(moved["record"]["to"]), "sami.inventory", "and where it went")
	var read := EffectParser.parse(db.by_id("rule", "rule_rasha_reads_letter")["then"],
		"rule_rasha_reads_letter")
	var second := RuleApply.apply(read["effects"][0], ctx)
	h.equal(String(second["problem"]), "", "a second hand can take it")
	h.equal(world.residents["sami"]["held"], [], "the first hand lets go")
	h.equal(world.residents["rasha"]["held"], ["obj_letter"], "and the second hand holds it")
	h.equal(String(world.objects["obj_letter"]["holder"]), "rasha", "the object agrees with the hand")
	h.equal(String(second["record"]["from"]), "sami.inventory", "the record says it came from Sami")
	var ghost := RuleApply.apply({"op": "move", "object": "obj_nothing", "to": "sami.inventory",
		"container": ""}, ctx)
	h.expect(String(ghost["problem"]).contains("obj_nothing"),
		"moving an object no world has refuses, naming it")
	var nowhere := RuleApply.apply({"op": "move", "object": "obj_letter", "to": "nowhere.inventory",
		"container": ""}, ctx)
	h.expect(String(nowhere["problem"]).contains("nowhere"),
		"moving into a hand nobody has refuses, naming the name")
	# Portable is about being carried, not about being moved. The content that says so:
	# data/world/rules.json rule_abdo_moves_tray, then[0], "move obj_tray to hall_store
	# {container: obj_cupboard}", against data/world/objects.json where obj_tray has
	# "portable": false and "kind": "furniture" and obj_cupboard is the furniture it goes into.
	# Read either one alone and the old refusal looks right; read together, the authored day
	# cannot start unless a place accepts what a hand cannot. So a space accepts it and a hand
	# does not.
	var heavy := RuleApply.apply({"op": "move", "object": "obj_cupboard", "to": "hall_main",
		"container": ""}, ctx)
	h.equal(String(heavy["problem"]), "", "a thing that cannot be carried still moves to a space")
	h.equal(String(world.objects["obj_cupboard"]["space"]), "hall_main", "and it is there")
	var heavy_hand := RuleApply.apply({"op": "move", "object": "obj_cupboard", "to": "sami.inventory",
		"container": ""}, ctx)
	h.expect(String(heavy_hand["problem"]).contains("cannot be carried"),
		"and a hand refuses it, naming it")
	h.equal(String(world.objects["obj_letter"]["holder"]), "rasha", "and no refusal wrote anything")
	var no_world := RuleApply.apply({"op": "move", "object": "obj_letter", "to": "hall_main",
		"container": ""}, {"t": 0, "state": state})
	h.expect(String(no_world["problem"]).contains("world"),
		"an applier handed no world refuses rather than moving nothing")
