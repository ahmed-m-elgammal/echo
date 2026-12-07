extends RefCounted
## The applier's world writes, op by op, each against the real content rather than a shape
## invented here: a need moved through one writer, a relationship axis moved with its sign,
## and every op refusing a name this world has not got instead of doing nothing.

const ContentFilesScript := preload("res://scripts/content_files.gd")


var _config: Dictionary = {}


func run(h: TestHarness) -> void:
	_config = _content_config()
	_a_need_moves(h)
	_a_relationship_axis_moves(h)
	_it_refuses_a_name_the_world_has_not_got(h)
	_the_one_conditional(h)
	_a_rule_gives_a_belief(h)
	_every_authored_op_is_applied_or_named(h)


func _content_config() -> Dictionary:
	var files := ContentFilesScript.read_all()
	return {"content": files, "schema": String(files["schema/echo.schema.json"])}


func _db() -> ContentDb:
	var db := ContentDb.new()
	var files := ContentFilesScript.read_all()
	db.load_from(files, String(files["schema/echo.schema.json"]))
	return db


func _ctx(sim: Variant, db: ContentDb) -> Dictionary:
	var state := EpisodeState.new(EpisodeState.declared_from(db.episode()))
	return {"t": 300, "world": sim.world(), "state": state,
		"belief": BeliefRouter.new(db, {}), "moved": {}}


## A need is clamped at both ends and carries the second it last moved, because belief and
## need decay need an age and a value alone cannot say how stale it is.
func _a_need_moves(h: TestHarness) -> void:
	h.suite("apply: a need moves through one writer, clamped, with the second it moved")
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	var db := _db()
	var ctx := _ctx(sim, db)
	var world: WorldState = ctx["world"]
	var before := int(world.residents["yusra"]["needs"]["security"]["value"])
	var moved := RuleApply.apply({"op": "need.delta", "who": "yusra", "need": "security",
		"delta": -250}, ctx)
	h.equal(String(moved["problem"]), "", "the need moves")
	h.equal(int(world.residents["yusra"]["needs"]["security"]["value"]), before - 250,
		"the value is the one it moved by")
	h.equal(int(world.residents["yusra"]["needs"]["security"]["last_update_t"]), 300,
		"and the second it moved travels with it")
	h.equal(String(moved["record"]["op"]), "need_delta", "the record is a need move")
	h.equal(String(moved["record"]["path"]), "yusra:security", "naming the need it moved")
	h.equal(int(moved["record"]["to"]), before - 250, "and the value it moved to")
	var down := RuleApply.apply({"op": "need.delta", "who": "yusra", "need": "security",
		"delta": -5000}, ctx)
	h.equal(String(down["problem"]), "", "a delta past the floor still applies")
	h.equal(int(world.residents["yusra"]["needs"]["security"]["value"]), 0, "and stops at zero")
	var up := RuleApply.apply({"op": "need.delta", "who": "yusra", "need": "security",
		"delta": 5000}, ctx)
	h.equal(String(up["problem"]), "", "a delta past the ceiling applies")
	h.equal(int(world.residents["yusra"]["needs"]["security"]["value"]), 1000, "and stops at a thousand")


## Trust is signed, so the clamp is symmetric: distrust is a negative trust, not a small one.
func _a_relationship_axis_moves(h: TestHarness) -> void:
	h.suite("apply: a relationship axis is signed, and its clamp is symmetric")
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	var db := _db()
	var ctx := _ctx(sim, db)
	var world: WorldState = ctx["world"]
	var before := int(world.relationships["nabil:sami"]["trust_milli"])
	var moved := RuleApply.apply({"op": "rel.delta", "from": "nabil", "to": "sami",
		"axis": "trust", "delta": -150}, ctx)
	h.equal(String(moved["problem"]), "", "the axis moves")
	h.equal(int(world.relationships["nabil:sami"]["trust_milli"]), before - 150,
		"and the value is the one it moved by")
	h.equal(String(moved["record"]["path"]), "nabil:sami.trust_milli", "the record names the axis")
	var floor_ward := RuleApply.apply({"op": "rel.delta", "from": "nabil", "to": "sami",
		"axis": "trust", "delta": -5000}, ctx)
	h.equal(String(floor_ward["problem"]), "", "a delta past the floor applies")
	h.equal(int(world.relationships["nabil:sami"]["trust_milli"]), -1000, "and stops at minus a thousand")
	var ceiling_ward := RuleApply.apply({"op": "rel.delta", "from": "nabil", "to": "sami",
		"axis": "trust", "delta": 5000}, ctx)
	h.equal(String(ceiling_ward["problem"]), "", "a delta past the ceiling applies")
	h.equal(int(world.relationships["nabil:sami"]["trust_milli"]), 1000, "and stops at a thousand")


## The refusals are the point: a rule that names a person or a need the world has not got is
## a rule that would otherwise fire with an event in the log and nothing under it.
func _it_refuses_a_name_the_world_has_not_got(h: TestHarness) -> void:
	h.suite("apply: a need or a relationship the world has not got refuses, naming it")
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	var db := _db()
	var ctx := _ctx(sim, db)
	var world: WorldState = ctx["world"]
	var before_need := int(world.residents["yusra"]["needs"]["security"]["value"])
	var before_trust := int(world.relationships["nabil:sami"]["trust_milli"])
	var ghost := RuleApply.apply({"op": "need.delta", "who": "nobody", "need": "security",
		"delta": -100}, ctx)
	h.expect(String(ghost["problem"]).contains("nobody"),
		"a need on a resident this world has not got refuses, naming them")
	var unknown_need := RuleApply.apply({"op": "need.delta", "who": "yusra", "need": "patience",
		"delta": -100}, ctx)
	h.expect(String(unknown_need["problem"]).contains("patience"),
		"a need the content does not declare refuses, naming it")
	var no_pair := RuleApply.apply({"op": "rel.delta", "from": "abdo", "to": "asker",
		"axis": "trust", "delta": 100}, ctx)
	h.expect(String(no_pair["problem"]).contains("asker"),
		"a relationship the world has not got refuses, naming it")
	var no_axis := RuleApply.apply({"op": "rel.delta", "from": "nabil", "to": "sami",
		"axis": "patience", "delta": 100}, ctx)
	h.expect(String(no_axis["problem"]).contains("patience"),
		"an axis the relationship has not got refuses, naming it")
	h.equal(int(world.residents["yusra"]["needs"]["security"]["value"]), before_need,
		"and no refusal moved a need")
	h.equal(int(world.relationships["nabil:sami"]["trust_milli"]), before_trust,
		"and no refusal moved a relationship")
	# The content has the case, so the wall is measured against it rather than against a
	# shape invented here: every rel.delta the data authors is applied, and one that the
	# world cannot honour must name what it could not find.
	var rows: Array = JSON.parse_string(String(ContentFilesScript.read_all()["world/rules.json"]))["payload"]
	var refusals := 0
	var unnamed := 0
	for row in rows:
		var block := EffectParser.parse(row["then"], String(row["id"]))
		for effect in block["effects"]:
			if String(effect["op"]) != "rel.delta":
				continue
			var applied := RuleApply.apply(effect, ctx)
			var problem := String(applied["problem"])
			if problem == "":
				continue
			refusals += 1
			if not problem.contains(String(effect["to"])) and not problem.contains(String(effect["axis"])):
				unnamed += 1
	h.equal(unnamed, 0, "every authored relationship the world cannot honour is named in its refusal")
	h.expect(refusals > 0, "and the content does author at least one the world cannot honour (%d)" % refusals)


## The one conditional the content writes: the roof vote is approved if the quote is on the
## floor and Yusra's esteem is over three hundred, and deferred otherwise. Both answers are
## tested, because a conditional tested only where it says yes is a write with no guard.
func _the_one_conditional(h: TestHarness) -> void:
	h.suite("apply: the content's one conditional writes both of its answers")
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	var db := _db()
	var ctx := _ctx(sim, db)
	var world: WorldState = ctx["world"]
	var state: EpisodeState = ctx["state"]
	var block := EffectParser.parse(db.by_id("rule", "rule_roof_vote")["then"], "rule_roof_vote")
	h.equal(block["problems"], [], "the conditional parses at load")
	var conditional := {}
	for effect in block["effects"]:
		if String(effect["op"]) == "state.if":
			conditional = effect
	h.expect(not conditional.is_empty(), "the block carries the conditional")
	h.expect((conditional["terms"] as Array).size() > 0,
		"and it carries its guard's terms, parsed rather than handed to the applier as text")
	world.adjust_need("yusra", "esteem", 1000, 300)
	var deferred := RuleApply.apply(conditional, ctx)
	h.equal(String(deferred["problem"]), "", "the conditional applies")
	h.equal(state.get_value("meeting.roof_vote", null), "deferred",
		"with the quote off the floor it writes the answer for no")
	h.equal(world.move_object("obj_roof_quote", "hall_main", ""), "", "the quote goes to the floor")
	world.adjust_need("yusra", "esteem", -1000, 300)
	world.adjust_need("yusra", "esteem", 400, 300)
	var approved := RuleApply.apply(conditional, ctx)
	h.equal(String(approved["problem"]), "", "the conditional applies again")
	h.equal(state.get_value("meeting.roof_vote", null), "approved",
		"and with both terms true it writes the answer for yes")
	h.equal(String(approved["record"]["path"]), "episode.meeting.roof_vote",
		"the record names the path it wrote")
	var unreadable := {"op": "state.if", "path": "meeting.roof_vote", "then": "approved",
		"else": "deferred", "terms": [{"kind": "glimpses"}]}
	var refused := RuleApply.apply(unreadable, ctx)
	h.expect(String(refused["problem"]).contains("glimpses"),
		"a term nobody implements refuses the conditional, naming the term")
	h.equal(state.get_value("meeting.roof_vote", null), "approved", "and the refusal wrote nothing")


## The applier's definition of done, measured against the content rather than against the
## parser's list: every op the 28 rules author is either applied or named with its reason, so
## an op that is written and not applied cannot pass, and one that is applied cannot keep an
## excuse. The counts are printed because the number in a report has to come from somewhere.
func _every_authored_op_is_applied_or_named(h: TestHarness) -> void:
	h.suite("apply: every op the content authors is applied or named with its reason")
	var files := ContentFilesScript.read_all()
	var rows: Array = JSON.parse_string(String(files["world/rules.json"]))["payload"]
	var authored := {}
	for row in rows:
		var block := EffectParser.parse(row["then"], String(row["id"]))
		h.equal(block["problems"], [], "%s parses" % String(row["id"]))
		for effect in block["effects"]:
			var op := String(effect["op"])
			authored[op] = int(authored.get(op, 0)) + 1
	var unaccounted: Array = []
	var both: Array = []
	for op in authored.keys():
		var applied := RuleApply.OPS.has(String(op))
		var excused := RuleApply.NOT_YET.has(String(op))
		if applied and excused:
			both.append(String(op))
		if not applied and not excused:
			unaccounted.append(String(op))
	h.equal(unaccounted, [], "no op the content authors is in neither list")
	h.equal(both, [], "and none is in both")
	var parsed_only: Array = []
	for op in EffectParser.OPS:
		if not RuleApply.OPS.has(String(op)) and not RuleApply.NOT_YET.has(String(op)):
			parsed_only.append(String(op))
	h.equal(parsed_only, [], "and every op the parser can emit is accounted for too")
	var total := 0
	var applied_lines := 0
	for op in authored.keys():
		total += int(authored[op])
		if RuleApply.OPS.has(String(op)):
			applied_lines += int(authored[op])
	h.expect(total > applied_lines,
		"%d of %d authored effect lines are applied, and the rest are named: %s"
			% [applied_lines, total, str(authored)])


## A rule's belief carries the rule as its provenance, in the vocabulary the seeded rows use,
## and never an event id: a belief gained twice has two causes and one row, so the row is the
## wrong side to hold one (docs/02). Every way of naming something this world has not got is a
## refusal that names itself rather than a write that did nothing.
func _a_rule_gives_a_belief(h: TestHarness) -> void:
	h.suite("apply: a rule gives a belief with the rule as its provenance, and refuses a bad name")
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	var db := _db()
	var names := {}
	for row in db.records("resident"):
		names[String(row["id"])] = String(row.get("name", row["id"]))
	var belief := BeliefRouter.new(db, names)
	var ctx := {"t": 300, "world": sim.world(),
		"state": EpisodeState.new(EpisodeState.declared_from(db.episode())),
		"belief": belief, "moved": {}, "rule_id": "rule_sami_takes_letter"}
	var line := {"op": "belief.gain", "who": "sami", "fact": "f_sami_took",
		"confidence_milli": 1000}
	var gained := RuleApply.apply(line, ctx)
	h.equal(String(gained["problem"]), "", "the belief is gained")
	var row := belief.q_belief("sami", "f_sami_took")
	h.equal(String(row["source"]), "rule:rule_sami_takes_letter",
		"and its provenance is the rule that concluded it")
	h.expect(int(row["confidence_milli"]) > 500,
		"the resident leans to it (%d milli)" % int(row["confidence_milli"]))
	h.equal(String(gained["record"]["op"]), "belief_gain", "the record is a belief gain")
	h.equal(String(gained["record"]["path"]), "sami:f_sami_took", "naming who and what")
	var again := RuleApply.apply(line, ctx)
	h.equal(String(again["problem"]), "", "the same rule concluding it again is not a refusal")
	h.equal(bool(again["record"].get("already", false)), true,
		"and the record says the evidence was already counted")
	var no_one := RuleApply.apply({"op": "belief.gain", "who": "nobody", "fact": "f_sami_took",
		"confidence_milli": 500}, ctx)
	h.expect(String(no_one["problem"]).contains("no such resident"), "an unknown resident refuses")
	var no_fact := RuleApply.apply({"op": "belief.gain", "who": "sami", "fact": "f_nothing",
		"confidence_milli": 500}, ctx)
	h.expect(String(no_fact["problem"]).contains("no such fact"), "an unknown fact refuses")
	var too_sure := RuleApply.apply({"op": "belief.gain", "who": "sami", "fact": "f_sami_took",
		"confidence_milli": 1001}, ctx)
	h.expect(String(too_sure["problem"]).contains("outside 0..1000"),
		"a confidence outside the scale refuses")
	var anonymous := ctx.duplicate(true)
	anonymous.erase("rule_id")
	var unnamed := RuleApply.apply(line, anonymous)
	h.expect(String(unnamed["problem"]).contains("names the rule"),
		"a gain with no rule behind it refuses rather than writing a belief with no anchor")
	h.equal(String(belief.q_belief("nobody", "f_sami_took").get("fact", "")), "",
		"and none of the refusals wrote a row")
