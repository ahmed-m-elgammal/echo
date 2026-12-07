extends RefCounted
## The rule language: the twenty-three guards and then-blocks in the content, and the
## two refusals that keep the language honest. An unknown term or an unknown op is a
## load failure that names it, never a term that reads false or a line that is skipped,
## because that is how six dead guard terms once switched off a third of the day while
## every suite stayed green.

const ContentFilesScript := preload("res://scripts/content_files.gd")


func run(h: TestHarness) -> void:
	_a_count_with_the_comparison_inside_refuses(h)
	_the_content_parses(h)
	_unknown_term_refuses(h)
	_unknown_op_refuses(h)
	_the_language(h)
	_the_dump(h)


func _rules() -> Array:
	return JSON.parse_string(String(ContentFilesScript.read_all()["world/rules.json"]))["payload"]


func _the_content_parses(h: TestHarness) -> void:
	h.suite("rules: every guard and every then block in the content parses")
	var rules := _rules()
	h.expect(rules.size() > 0, "the data holds rules")
	var guard_problems: Array = []
	var effect_problems: Array = []
	for row in rules:
		var id := String(row["id"])
		guard_problems.append_array(GuardParser.parse(String(row["when"]), id)["problems"])
		effect_problems.append_array(EffectParser.parse(row["then"], id)["problems"])
	h.equal(guard_problems, [], "no guard in the content is unreadable")
	h.equal(effect_problems, [], "no then block in the content is unreadable")


func _unknown_term_refuses(h: TestHarness) -> void:
	h.suite("rules: an unknown guard term refuses by name")
	var out: Dictionary = GuardParser.parse("sami.space == 'hall_store' and sami.glances at obj_letter",
		"rule_probe")
	h.equal(out["terms"], [], "a guard with one unreadable term yields no terms at all")
	h.equal(out["problems"].size(), 1, "one problem per unreadable term")
	h.expect(String(out["problems"][0]).contains("rule_probe"), "the refusal names the rule")
	h.expect(String(out["problems"][0]).contains("glances"), "and the token it could not read")
	var empty: Dictionary = GuardParser.parse("", "rule_probe")
	h.equal(empty["problems"].size(), 1, "an empty guard is refused rather than read as always true")
	h.expect(String(empty["problems"][0]).contains("empty"), "and says why")


func _unknown_op_refuses(h: TestHarness) -> void:
	h.suite("rules: an unknown effect op refuses by name")
	var out: Dictionary = EffectParser.parse(["belief.gain sami f_sami_took 1000", "frobnicate sami 3"],
		"rule_probe")
	h.equal(out["effects"], [], "a then block with one unreadable line applies nothing")
	h.equal(out["problems"].size(), 1, "one problem per unreadable line")
	h.expect(String(out["problems"][0]).contains("rule_probe"), "the refusal names the rule")
	h.expect(String(out["problems"][0]).contains("frobnicate"), "and the line it could not read")
	var bad_value: Dictionary = EffectParser.parse(["state.episode.meeting.open = maybe"], "rule_probe")
	h.equal(bad_value["problems"].size(), 1, "a state write to a value that is not a literal is refused")


## The dump CI hands the validators: the engine's own parse, every rule, every term.
## It must not be a second implementation, so this asserts it agrees with GuardParser
## term for term rather than trusting that it does.
func _the_dump(h: TestHarness) -> void:
	h.suite("rules: the guard dump is the parser's own output")
	var rules := _rules()
	var dump := GuardDump.of(rules)
	h.equal(int(dump["rules"]), rules.size(), "every rule in the data is in the dump")
	h.equal(dump["problems"], [], "and every guard in it parsed")
	var direct := 0
	for row in rules:
		direct += (GuardParser.parse(String(row["when"]), String(row["id"]))["terms"] as Array).size()
	h.equal((dump["terms"] as Array).size(), direct, "one dump row per parsed term, no more and no fewer")
	h.expect(GuardDump.kinds(dump).size() >= 8, "the dump names the kinds it found")
	var rows_by_id := {}
	for row in dump["rule_rows"]:
		rows_by_id[String(row["id"])] = row
	h.equal(rows_by_id.size(), rules.size(), "a rule row per rule, so a reader never re-derives one")
	var seeds := 0
	for row in dump["rule_rows"]:
		if bool(row["seed"]):
			seeds += 1
	h.equal(seeds, 1, "the seed flag is on the dump, and the day has one seed rule")
	h.expect(bool(rows_by_id[String(rules[0]["id"])]["parsed"]), "a rule row says whether it parsed")
	var first: Dictionary = dump["terms"][0]
	h.expect(first.has("rule") and first.has("index") and first.has("kind"),
		"a row carries the rule, the term's index and its kind")


func _the_language(h: TestHarness) -> void:
	h.suite("rules: the shapes the language has")
	var kinds := {}
	for row in _rules():
		for term in GuardParser.parse(String(row["when"]), String(row["id"]))["terms"]:
			kinds[String(term["kind"])] = true
	h.expect(kinds.size() >= 8, "the content uses the language, not one shape of it: %d kinds" % kinds.size())
	var split: Dictionary = GuardParser.parse("object_in(obj_letter, obj_tray) and t >= 5", "rule_probe")
	h.equal(split["terms"].size(), 2, "a conjunction splits outside a call, not inside one")
	var negated: Dictionary = GuardParser.parse("not state.episode.rasha_awake", "rule_probe")
	h.equal(String(negated["terms"][0]["kind"]), "not", "a negated term keeps its inner term")
	var quoted: Dictionary = GuardParser.parse("yusra.space == 'hall_main'", "rule_probe")
	h.equal(String(quoted["terms"][0]["space"]), "hall_main", "a quoted space loses its quotes")
	var two_eyes: Dictionary = GuardParser.parse("object_visible(sami, obj_letter)", "rule_probe")
	h.equal(String(two_eyes["terms"][0]["who"]), "sami", "a visible test carries whose eyes it is")
	h.equal(String(two_eyes["terms"][0]["object"]), "obj_letter", "and the object")
	var one_eyes: Dictionary = GuardParser.parse("object_visible(obj_letter)", "rule_probe")
	h.equal((one_eyes["problems"] as Array).size(), 1,
		"the one-argument form is refused now the content has moved over")
	h.expect(String((one_eyes["problems"] as Array)[0]).contains("object_visible(who, o)"),
		"and the refusal names the two-argument form")
	var moved: Dictionary = EffectParser.parse(["move obj_letter to shop_back {container: crates}"],
		"rule_probe")
	h.equal(String(moved["effects"][0]["container"]), "crates", "a move keeps the container it names")
	h.equal(String(moved["effects"][0]["to"]), "shop_back", "and the space")
	var emitted: Dictionary = EffectParser.parse(["emit object.moved {obj: obj_tray, to: obj_cupboard}"],
		"rule_probe")
	h.equal(String(emitted["effects"][0]["subject"]), "obj_tray",
		"an emitted event's subject token is the first field's value, which is what the text is keyed on")


## The outcome layer and the guard grammar spell a count differently, and the guard parser has
## to say so rather than read the outcome form as a test with no operator.
func _a_count_with_the_comparison_inside_refuses(h: TestHarness) -> void:
	h.suite("guard language: a count carrying its comparison inside is refused, not read as false")
	var outcome_form := "count(v in cast where v.space == 'hall_store')"
	var parsed := GuardParser.parse(outcome_form, "rule_x")
	h.equal(parsed["terms"], [], "the outcome form produces no term")
	h.expect((parsed["problems"] as Array).size() > 0, "it produces a problem")
	var said := " | ".join(parsed["problems"])
	h.expect(said.contains("outcome layer"), "naming the form it is: %s" % said)
	h.expect(said.contains("count("), "and offering the guard's own spelling")
