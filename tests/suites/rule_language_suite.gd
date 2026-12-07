extends RefCounted
## The rule language: the twenty-three guards and then-blocks in the content, and the
## two refusals that keep the language honest. An unknown term or an unknown op is a
## load failure that names it, never a term that reads false or a line that is skipped,
## because that is how six dead guard terms once switched off a third of the day while
## every suite stayed green.

const ContentFilesScript := preload("res://scripts/content_files.gd")


func run(h: TestHarness) -> void:
	_the_content_parses(h)
	_unknown_term_refuses(h)
	_unknown_op_refuses(h)
	_the_language(h)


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
	var moved: Dictionary = EffectParser.parse(["move obj_letter to shop_back {container: crates}"],
		"rule_probe")
	h.equal(String(moved["effects"][0]["container"]), "crates", "a move keeps the container it names")
	h.equal(String(moved["effects"][0]["to"]), "shop_back", "and the space")
	var emitted: Dictionary = EffectParser.parse(["emit object.moved {obj: obj_tray, to: obj_cupboard}"],
		"rule_probe")
	h.equal(String(emitted["effects"][0]["subject"]), "obj_tray",
		"an emitted event's subject token is the first field's value, which is what the text is keyed on")
