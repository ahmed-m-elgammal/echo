extends RefCounted
## The probability draw, to the definition rather than to a convenient reading of it.
##
## An opportunity is the guard's rising edge. One draw per opportunity, from the rule's
## own stream. A certain rule does not draw. The previous guard answer is state, so a
## restore does not hand a rule an opportunity it has already had.
##
## The reason this is not a detail: asked once per tick, a p 400 rule would reach
## certainty within minutes and every p_permille in the content would be decoration.

const ContentFilesScript := preload("res://scripts/content_files.gd")

const CANDIDATE := "rule_rasha_is_awake"
const OTHER := "rule_yusra_tray_empty"


func run(h: TestHarness) -> void:
	var rows := _rows()
	_a_rising_edge(h, rows)
	_one_draw_per_opportunity(h, rows)
	_its_own_stream(h, rows)
	_certainty_draws_nothing(h, rows)
	_the_state_survives(h, rows)
	_it_refuses_what_it_cannot_answer(h, rows)


func _rows() -> Array:
	var files := ContentFilesScript.read_all()
	return JSON.parse_string(String(files["world/rules.json"]))["payload"]


## A copy of a real rule with a p of the test's choosing, so the guard and the then block
## under test are the content's own rather than a shape invented here.
func _with(rows: Array, id: String, p: int) -> Dictionary:
	for row in rows:
		if String(row["id"]) == id:
			var copy: Dictionary = (row as Dictionary).duplicate(true)
			copy["p_permille"] = p
			return copy
	return {}


func _a_rising_edge(h: TestHarness, rows: Array) -> void:
	h.suite("rules: an opportunity is the guard's rising edge, not a tick")
	var engine := RuleEngine.new()
	engine.load_rules([_with(rows, CANDIDATE, 400)])
	h.equal(engine.problems(), [], "the engine reads the rule it is asked about")
	var rng := SimRng.new(7)
	h.expect(bool(engine.chance(CANDIDATE, true, rng)["opportunity"]),
		"a guard true at the first tick is a rising edge")
	h.equal(rng.draws_taken("rule:" + CANDIDATE), 1, "and it took one draw")
	var held := 0
	for _i in 199:
		if bool(engine.chance(CANDIDATE, true, rng)["opportunity"]):
			held += 1
	h.equal(held, 0, "two hundred ticks of a guard that holds is one opportunity, not two hundred")
	h.equal(rng.draws_taken("rule:" + CANDIDATE), 1, "and still one draw")
	h.expect(not bool(engine.chance(CANDIDATE, false, rng)["opportunity"]),
		"a guard that falls is not an opportunity")
	h.expect(bool(engine.chance(CANDIDATE, true, rng)["opportunity"]),
		"and its return is a new one")
	h.equal(rng.draws_taken("rule:" + CANDIDATE), 2, "which took a second draw")


## Over many seeds, because one draw says nothing about a rate. p 400 must fire about four
## times in ten, and each of those days must have drawn exactly once however long its
## guard held.
func _one_draw_per_opportunity(h: TestHarness, rows: Array) -> void:
	h.suite("rules: p 400 fires about four times in ten, and one opportunity draws once")
	var seeds := 200
	var fired := 0
	var drawn := 0
	for index in seeds:
		var engine := RuleEngine.new()
		engine.load_rules([_with(rows, CANDIDATE, 400)])
		var rng := SimRng.new(9000 + index)
		if bool(engine.chance(CANDIDATE, true, rng)["fire"]):
			fired += 1
		for _tick in 500:
			engine.chance(CANDIDATE, true, rng)
		drawn += rng.draws_taken("rule:" + CANDIDATE)
	h.equal(drawn, seeds, "one draw per opportunity across every seed, not one per tick")
	h.expect(fired >= 60 and fired <= 100,
		"p 400 fires about four times in ten over 200 seeds, and fired %d" % fired)


## The draws are the same numbers whatever p is and whoever else is drawing, so retuning a
## rule is a threshold rather than a reroll.
func _its_own_stream(h: TestHarness, rows: Array) -> void:
	h.suite("rules: each rule draws from its own stream, named rule:<id>")
	var low := _pattern(rows, [{"id": CANDIDATE, "p": 400}], 40)
	var high := _pattern(rows, [{"id": CANDIDATE, "p": 700}], 40)
	var kept := true
	for index in low.size():
		if bool(low[index]) and not bool(high[index]):
			kept = false
	h.expect(kept, "every opportunity that fires at 400 also fires at 700, so the draws are one sequence")
	var together := _pattern(rows, [{"id": CANDIDATE, "p": 400}, {"id": OTHER, "p": 400}], 40)
	h.equal(together, low, "a second rule drawing beside it does not move this rule's pattern")


## Every opportunity a rule gets, from its own rising edges, at a fixed seed.
func _pattern(rows: Array, specs: Array, count: int) -> Array:
	var engine := RuleEngine.new()
	var loaded: Array = []
	for spec in specs:
		loaded.append(_with(rows, String(spec["id"]), int(spec["p"])))
	engine.load_rules(loaded)
	var rng := SimRng.new(4242)
	var out: Array = []
	for _i in count:
		for spec in specs:
			engine.chance(String(spec["id"]), false, rng)
		out.append(bool(engine.chance(String(specs[0]["id"]), true, rng)["fire"]))
	return out


func _certainty_draws_nothing(h: TestHarness, rows: Array) -> void:
	h.suite("rules: a certain rule fires and takes no draw at all")
	var engine := RuleEngine.new()
	engine.load_rules([_with(rows, CANDIDATE, 1000)])
	var rng := SimRng.new(11)
	h.expect(bool(engine.chance(CANDIDATE, true, rng)["fire"]), "a certain rule fires at its opportunity")
	h.equal(rng.draws_taken("rule:" + CANDIDATE), 0, "and does not appear in draws_taken")
	h.equal(rng.counters().size(), 0, "so its stream does not exist, which is what a diagnostic should read")
	var off := RuleEngine.new()
	off.load_rules([_with(rows, CANDIDATE, 0)])
	h.expect(not bool(off.chance(CANDIDATE, true, rng)["fire"]), "a rule switched off never fires")
	h.equal(rng.counters().size(), 0, "and takes no draw, so switching it off shifts nobody else")


func _the_state_survives(h: TestHarness, rows: Array) -> void:
	h.suite("rules: the guard's last answer survives a save, so a restore takes no free draw")
	var engine := RuleEngine.new()
	engine.load_rules([_with(rows, CANDIDATE, 400)])
	var rng := SimRng.new(5)
	engine.chance(CANDIDATE, true, rng)
	engine.mark_fired(CANDIDATE, 3)
	var saved := engine.to_dict()
	var restored := RuleEngine.new()
	restored.load_rules([_with(rows, CANDIDATE, 400)])
	h.equal(restored.from_dict(saved), "", "the save is read")
	h.expect(not bool(restored.chance(CANDIDATE, true, rng)["opportunity"]),
		"a restored day does not hand the rule the opportunity it already had")
	h.expect(not restored.may_fire(CANDIDATE, 3), "and the fired set came back with it")
	h.equal(rng.draws_taken("rule:" + CANDIDATE), 1, "so the restored day draws no second time")


func _it_refuses_what_it_cannot_answer(h: TestHarness, rows: Array) -> void:
	h.suite("rules: the draw refuses what it cannot answer, naming it")
	var engine := RuleEngine.new()
	engine.load_rules([_with(rows, CANDIDATE, 400)])
	var rng := SimRng.new(3)
	var ghost := engine.chance("rule_nobody", true, rng)
	h.expect(String(ghost["problem"]).contains("rule_nobody"),
		"asking about a rule the engine has not got refuses, naming it")
	h.equal(rng.counters().size(), 0, "and draws nothing")
	var streamless := RuleEngine.new()
	streamless.load_rules([_with(rows, CANDIDATE, 400)])
	var no_stream := streamless.chance(CANDIDATE, true, null)
	h.expect(String(no_stream["problem"]).contains(CANDIDATE),
		"a rule that has to draw and has no stream refuses rather than firing")
	var wrong := RuleEngine.new()
	h.expect(String(wrong.from_dict({"version": "v0", "fired": {}, "last_guard": {}})).contains("v0"),
		"a save from another version is refused, naming the version")
	h.expect(String(wrong.from_dict({"version": RuleEngine.VERSION, "fired": {}})).contains("last_guard"),
		"a save missing a key is refused, naming the key")
	var unreadable: Array = rows.duplicate()
	var broken: Dictionary = _with(rows, CANDIDATE, 400)
	broken.erase("p_permille")
	unreadable.append(broken)
	var partial := RuleEngine.new()
	partial.load_rules(unreadable)
	h.expect(partial.problems().size() > 0, "a rule with no chance is reported rather than silently dropped")
