extends RefCounted
## The draw's definition, asserted rather than described. Four properties and one skip, and
## the skip is the only part that is still absent: the engine's own state is not in the
## simulation's snapshot.
##
## The definition: an opportunity is the guard's rising edge. A rule false at tick n and
## true at n+1 has one opportunity at n+1; a guard true at tick 0 counts as a rising edge; a
## guard that stays true across ticks has one opportunity, not one per tick. One draw per
## opportunity, from a stream named `rule:<id>`, so retuning one rule's p shifts no other
## rule's draws and none of its own later ones. A p of 1000 does not draw at all, and a p of
## 0 is a rule switched off, which also takes no draw so switching it off cannot shift
## anyone else's.

const ContentFilesScript := preload("res://scripts/content_files.gd")
const CANDIDATE := "rule_the_room_hears_it"
const OTHER := "rule_yusra_lies_to_mariam"


func run(h: TestHarness) -> void:
	var rows := _rows()
	_a_rising_edge(h, rows)
	_one_draw_per_opportunity(h, rows)
	_certain_and_off_draw_nothing(h, rows)
	_its_own_stream(h, rows)
	_the_state_is_in_the_snapshot(h)


func _rows() -> Array:
	var files := ContentFilesScript.read_all()
	return JSON.parse_string(String(files["world/rules.json"]))["payload"]


## A real rule with a p of this test's choosing, so the guard and the then block are the
## content's own rather than a shape invented here.
func _with(rows: Array, id: String, p: int) -> Dictionary:
	for row in rows:
		if String(row["id"]) == id:
			var copy: Dictionary = (row as Dictionary).duplicate(true)
			copy["p_permille"] = p
			return copy
	return {}


func _engine(rows: Array, specs: Array) -> RuleEngine:
	var engine := RuleEngine.new()
	var loaded: Array = []
	for spec in specs:
		loaded.append(_with(rows, String(spec["id"]), int(spec["p"])))
	engine.load_rules(loaded)
	return engine


func _a_rising_edge(h: TestHarness, rows: Array) -> void:
	h.suite("draw: an opportunity is the guard's rising edge")
	var engine := _engine(rows, [{"id": CANDIDATE, "p": 400}])
	h.equal(engine.problems(), [], "the engine reads the rule it is asked about")
	var rng := SimRng.new(17)
	h.expect(not bool(engine.chance(CANDIDATE, false, rng)["opportunity"]),
		"a guard that is false is not an opportunity")
	h.equal(rng.draws_taken("rule:" + CANDIDATE), 0, "and takes no draw")
	h.expect(bool(engine.chance(CANDIDATE, true, rng)["opportunity"]),
		"the tick it becomes true is one, which is the rising edge")
	h.equal(rng.draws_taken("rule:" + CANDIDATE), 1, "and it took exactly one draw")
	h.expect(not bool(engine.chance(CANDIDATE, true, rng)["opportunity"]),
		"the next tick with the guard still true is not a second opportunity")
	h.equal(rng.draws_taken("rule:" + CANDIDATE), 1, "so the stream has not moved")


func _one_draw_per_opportunity(h: TestHarness, rows: Array) -> void:
	h.suite("draw: a guard held for five hundred ticks is one opportunity and one draw")
	var engine := _engine(rows, [{"id": CANDIDATE, "p": 400}])
	var rng := SimRng.new(23)
	var opportunities := 0
	for _i in 500:
		if bool(engine.chance(CANDIDATE, true, rng)["opportunity"]):
			opportunities += 1
	h.equal(opportunities, 1, "five hundred asks with the guard held give one opportunity")
	h.equal(rng.draws_taken("rule:" + CANDIDATE), 1, "and one draw, which is what makes p a rate")


func _certain_and_off_draw_nothing(h: TestHarness, rows: Array) -> void:
	h.suite("draw: a certain rule and a switched-off rule both take no draw")
	var certain := _engine(rows, [{"id": CANDIDATE, "p": 1000}])
	var rng := SimRng.new(31)
	h.expect(bool(certain.chance(CANDIDATE, true, rng)["fire"]), "a p 1000 rule fires at its opportunity")
	h.equal(rng.draws_taken("rule:" + CANDIDATE), 0, "and does not appear in draws_taken")
	var off := _engine(rows, [{"id": CANDIDATE, "p": 0}])
	h.expect(not bool(off.chance(CANDIDATE, true, rng)["fire"]), "a p 0 rule never fires")
	h.equal(rng.draws_taken("rule:" + CANDIDATE), 0, "and takes no draw either, so switching it off shifts nobody")


func _its_own_stream(h: TestHarness, rows: Array) -> void:
	h.suite("draw: each rule draws from its own stream, so a neighbour moves nothing")
	var alone := _pattern(rows, [{"id": CANDIDATE, "p": 400}], 40)
	var beside := _pattern(rows, [{"id": CANDIDATE, "p": 400}, {"id": OTHER, "p": 400}], 40)
	h.equal(beside, alone, "a second rule drawing in the same ticks does not change this rule's pattern")
	var raised := _pattern(rows, [{"id": CANDIDATE, "p": 700}], 40)
	var kept := true
	for index in alone.size():
		if bool(alone[index]) and not bool(raised[index]):
			kept = false
	h.expect(kept, "and raising p keeps every opportunity that already fired, so p is a threshold on one sequence")


## Every opportunity the first rule gets, one per tick of the loop, at a fixed seed.
func _pattern(rows: Array, specs: Array, count: int) -> Array:
	var engine := _engine(rows, specs)
	var rng := SimRng.new(4242)
	var out: Array = []
	for _i in count:
		for spec in specs:
			engine.chance(String(spec["id"]), false, rng)
		out.append(bool(engine.chance(String(specs[0]["id"]), true, rng)["fire"]))
	return out


func _the_state_is_in_the_snapshot(h: TestHarness) -> void:
	h.suite("draw: the engine's state is in the simulation's snapshot")
	h.skip("a save taken with a guard held restores without a free opportunity",
		"the engine keeps the state and can round-trip it (rule_engine.gd to_dict and from_dict, "
		+ "tested by the engine's own suite), but the simulation's snapshot does not carry it: "
		+ "echo_sim.gd's snapshot holds world, pins and episode_state, and no rule engine state, "
		+ "so a save taken mid-hold restores to a day that hands the rule an opportunity it has "
		+ "already had. Unskip in the commit that puts RuleEngine.to_dict into the snapshot and "
		+ "refuses a save whose engine version is not this engine's")
