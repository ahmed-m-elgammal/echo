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


## Portable is about being carried, not about being moved. The seed rule puts a tray that
## cannot be carried into a cupboard in the same room, and the world used to refuse it, which
## left the day's first link impossible with nothing in the log to say why.
func _a_thing_that_cannot_be_carried_still_goes_in_a_cupboard(h: TestHarness) -> void:
	h.suite("apply: a thing that cannot be carried still moves into a container")
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	var world: WorldState = sim.world()
	var heavy := ""
	for object_id in world.objects.keys():
		if not bool(world.objects[object_id]["portable"]):
			heavy = String(object_id)
			break
	h.expect(heavy != "", "the content has an object that cannot be carried")
	if heavy == "":
		return
	var room := String(world.objects[heavy]["space"])
	var into := RuleApply.apply({"op": "move", "object": heavy, "to": room,
		"container": "obj_cupboard"}, {"t": 0, "world": world})
	h.equal(String(into["problem"]), "", "it moves into a container in its own room")
	h.equal(String(world.objects[heavy]["container"]), "obj_cupboard", "and the container holds it")
	h.equal(String(world.objects[heavy]["space"]), room, "in the room it was already in")
	var hand := RuleApply.apply({"op": "move", "object": heavy, "to": "abdo.inventory"},
		{"t": 0, "world": world})
	h.expect(String(hand["problem"]).contains("cannot be carried"),
		"and a hand still refuses it, because that is what portable is about")
