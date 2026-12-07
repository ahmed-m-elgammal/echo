extends RefCounted
## The rule language against docs/01's predicate table: one test per documented form, and
## the two pairs that must never collapse again. A trait test emitted as a need test made
## two guards dead in a way every scan we had would pass, and a time term left in authored
## minutes would have made every clock guard 60 times off the moment an evaluator read it.

const ContentFilesScript := preload("res://scripts/content_files.gd")


func run(h: TestHarness) -> void:
	_every_documented_form(h)
	_a_trait_is_not_a_need(h)
	_a_time_term_carries_seconds(h)
	_a_refusal_says_what_was_expected(h)
	_a_term_names_what_it_holds(h)
	_a_visibility_test_names_its_eyes(h)
	_the_draw_is_not_built(h)


func _parse(text: String) -> Dictionary:
	return GuardParser.parse(text, "rule_probe")


func _every_documented_form(h: TestHarness) -> void:
	h.suite("rules: every form docs/01 lists parses to its own kind")
	var cases := [
		["r.space == 'hall_main'", "space"],
		["r.space == s.space", "same_space"],
		["mariam.space.private", "space_private"],
		["r.believes f_x", "believes"],
		["r.believes f_x == false", "believes"],
		["r.belief(f_x).confidence_milli >= 600", "belief_confidence"],
		["has_trait(r, proud)", "has_trait"],
		["modifier(r, disclosure) < 350", "modifier"],
		["r.holds obj_letter", "holds"],
		["r.transition hall_yard->shop_front", "transition"],
		["object_in(obj_letter, obj_tray)", "object_in"],
		["object_visible(rasha, obj_letter)", "object_visible"],
		["hall_store.locked_by(obj_key)", "space_locked_by"],
		["rel(a, b).trust_milli >= 300", "rel"],
		["need(r, rest) < 400", "need"],
		["t == 720", "time"],
		["count(r in cast where r.space == 'hall_main') >= 2", "count"],
		["state.episode.meeting.open", "flag"],
		["state.episode.meeting.open == false", "flag"],
	]
	for row in cases:
		var out: Dictionary = _parse(String(row[0]))
		h.equal((out["problems"] as Array).size(), 0, "%s parses" % String(row[0]))
		var terms: Array = out["terms"]
		var kind := ""
		if not terms.is_empty():
			kind = String(terms[0]["kind"])
		h.equal(kind, String(row[1]), "%s is a %s term" % [String(row[0]), String(row[1])])


## The dangerous pair: `has_trait(who, name)` is membership, `need(who, name) < v` is a need,
## and neither may ever be emitted as the other. The form they replaced, `who.attribute <op> n`,
## is refused by name, because it read a number for a trait id and no store holds one: that is
## the shape that let four spine guards read needs as traits while every scan passed.
func _a_trait_is_not_a_need(h: TestHarness) -> void:
	h.suite("rules: a trait test is never emitted as a need test")
	var files := ContentFilesScript.read_all()
	var need_ids := _ids(files["world/needs.json"])
	var trait_ids := _ids(files["world/traits.json"])
	var modifiers := _modifier_names(files["world/traits.json"])
	var fixture := String(trait_ids[0])
	var trait_term: Dictionary = (_parse("has_trait(nabil, %s)" % fixture)["terms"] as Array)[0]
	h.equal(String(trait_term["kind"]), "has_trait", "has_trait is a membership term")
	h.equal(String(trait_term["trait"]), fixture, "and names the trait, a real trait id")
	h.expect(not trait_term.has("need"), "and carries no need field at all")
	var need_term: Dictionary = (_parse("need(nabil, security) < 400")["terms"] as Array)[0]
	h.equal(String(need_term["kind"]), "need", "the need form is a need")
	h.equal(String(need_term["need"]), "security", "and names the need")
	h.expect(not need_term.has("trait"), "and carries no trait field at all")
	var numeric: Dictionary = (_parse("modifier(nabil, %s) >= 200" % String(modifiers[0]))["terms"] as Array)[0]
	h.equal(String(numeric["kind"]), "modifier", "modifier is a numeric term")
	h.equal(String(numeric["modifier"]), String(modifiers[0]), "and names a modifier traits.json holds")
	_vocabulary_is_one_reading(h, files, need_ids, trait_ids, modifiers)


## A kind is only as good as the referent behind it. Every trait, modifier and need term the
## content compiles must name an id from the file that holds that vocabulary; the retired
## attribute form is refused with the two replacements named; and a name from the wrong list
## is refused rather than compiled into a term that can never be true.
func _vocabulary_is_one_reading(h: TestHarness, files: Dictionary, need_ids: Array,
		trait_ids: Array, modifiers: Array) -> void:
	var rules: Array = JSON.parse_string(String(files["world/rules.json"]))["payload"]
	var vocabulary := {"traits": trait_ids, "modifiers": modifiers}
	var wrong: Array = []
	var need_terms := 0
	for row in rules:
		var id := String(row["id"])
		var out: Dictionary = GuardParser.parse(String(row["when"]), id, vocabulary)
		h.expect((out["problems"] as Array).is_empty(), "%s reads only closed-vocabulary names (%s)"
			% [id, " | ".join(out["problems"] as Array)])
		for term in _walk(out["terms"]):
			var kind := String(term.get("kind", ""))
			if kind == "need":
				need_terms += 1
				if not need_ids.has(String(term["need"])):
					wrong.append("%s reads need %s, which needs.json does not hold" % [id, String(term["need"])])
			elif kind == "has_trait" and not trait_ids.has(String(term["trait"])):
				wrong.append("%s reads trait %s, which traits.json does not hold" % [id, String(term["trait"])])
			elif kind == "modifier" and not modifiers.has(String(term["modifier"])):
				wrong.append("%s reads modifier %s, which no trait holds" % [id, String(term["modifier"])])
	h.equal(wrong.size(), 0, "every trait, modifier and need term names a closed-vocabulary id (%s)"
		% " | ".join(wrong))
	h.expect(need_terms >= 4, "the content reads needs (%d terms)" % need_terms)
	var retired: Dictionary = _parse("yusra.security < 400")
	h.equal((retired["problems"] as Array).size(), 1, "the retired attribute form is refused")
	var message := " ".join(retired["problems"] as Array)
	h.expect(message.contains("has_trait") and message.contains("modifier"),
		"and the refusal names both replacements (%s)" % message)
	var crossed: Dictionary = GuardParser.parse("modifier(nabil, %s) >= 1" % String(trait_ids[0]), "probe", vocabulary)
	h.expect(not (crossed["problems"] as Array).is_empty(), "a trait id in modifier position is refused")
	var crossed_back: Dictionary = GuardParser.parse("has_trait(nabil, %s)" % String(modifiers[0]), "probe", vocabulary)
	h.expect(not (crossed_back["problems"] as Array).is_empty(), "a modifier name in has_trait is refused")


func _ids(text: String) -> Array:
	var out: Array = []
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null:
		return out
	for row in parsed["payload"]:
		out.append(String(row["id"]))
	return out


func _walk(terms: Array) -> Array:
	var out: Array = []
	for term in terms:
		var t: Dictionary = term
		out.append(t)
		if t.has("term"):
			out.append_array(_walk([t["term"]]))
		if t.has("terms"):
			out.append_array(_walk(t["terms"]))
	return out


func _modifier_names(text: String) -> Array:
	var out: Array = []
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null:
		return out
	for row in parsed["payload"]:
		for name in (row.get("modifiers", {}) as Dictionary).keys():
			if not out.has(String(name)):
				out.append(String(name))
	out.sort()
	return out


## docs/01: n in a clock test is authored in minutes and the parser compiles it to the
## clock's seconds, so a guard is 60 times off if either end forgets. The authored number
## stays on the term for a diagnostic.
func _a_time_term_carries_seconds(h: TestHarness) -> void:
	h.suite("rules: a time term carries seconds and keeps the authored minutes")
	var early: Dictionary = _parse("t == -740")
	var early_terms: Array = early["terms"]
	var term: Dictionary = early_terms[0]
	h.equal(int(term["value"]), -44400, "-740 minutes is -44400 seconds")
	h.equal(int(term["authored_minutes"]), -740, "and the authored number is still on the term")
	var late: Dictionary = _parse("t >= 690")
	var late_terms: Array = late["terms"]
	h.equal(int(late_terms[0]["value"]), 41400, "690 minutes is 41400 seconds")


func _a_refusal_says_what_was_expected(h: TestHarness) -> void:
	h.suite("rules: a refusal names the rule, the token and what was expected")
	var out: Dictionary = _parse("sami.space == 'hall_store' and sami.glances at obj_letter")
	h.equal((out["terms"] as Array).size(), 0, "one unreadable term yields no terms")
	var problem := String((out["problems"] as Array)[0])
	h.expect(problem.contains("rule_probe"), "the refusal names the rule")
	h.expect(problem.contains("sami.glances"), "the token it could not read")
	h.expect(problem.contains("expected"), "and what the parser expected instead")


## A key whose name describes the wrong thing outlives every refactor that does not break:
## `object_in`'s container was keyed "space", and `space.locked_by` dropped its subject
## entirely, so an evaluator would have read a container as a location and a lock with no
## lock. Both are unused by content today, which is exactly why the shape has to be right
## before the evaluator is written against it.
func _a_term_names_what_it_holds(h: TestHarness) -> void:
	h.suite("rules: a term's keys name what they hold")
	var inside: Dictionary = (_parse("object_in(obj_letter, obj_tray)")["terms"] as Array)[0]
	h.equal(String(inside["container"]), "obj_tray", "object_in carries its container")
	h.equal(inside.has("space"), false, "object_in does not call its container a space")
	var lock: Dictionary = (_parse("hall_store.locked_by(obj_keys)")["terms"] as Array)[0]
	h.equal(String(lock["space"]), "hall_store", "a locked_by term carries the space it locks")
	h.equal(String(lock["object"]), "obj_keys", "a locked_by term carries the object that locks it")


## `object_visible(o)` left out whose eyes it was, so the same guard meant different things to
## different readers. The content is two-argument now, and the one-argument form is refused
## with the two-argument shape named, because a refusal that only says "unknown term" leaves
## the author guessing at the form the parser wants.
func _a_visibility_test_names_its_eyes(h: TestHarness) -> void:
	h.suite("rules: a visibility test names the resident whose eyes it is")
	var out: Dictionary = _parse("object_visible(obj_letter)")
	h.equal((out["problems"] as Array).size(), 1, "the one-argument form is refused")
	var message := " ".join(out["problems"] as Array)
	h.expect(message.contains("object_visible(who, o)"), "and the refusal names the two-argument form")
	var good: Dictionary = (_parse("object_visible(rasha, obj_letter)")["terms"] as Array)[0]
	h.equal(String(good["who"]), "rasha", "the two-argument form carries the resident")
	h.equal(String(good["object"]), "obj_letter", "and the object")


## The probability draw, as four properties that have to hold together, none of which the
## engine has yet. They are named skips rather than a red main because nothing fires a rule
## in a day yet, and a rule that cannot fire cannot draw; the reason on each one is the
## measurement, and each unskips in the commit that lands the piece it describes.
func _the_draw_is_not_built(h: TestHarness) -> void:
	h.suite("rules: the probability draw, when it lands")
	h.skip("a p below 1000 draws once per opportunity, not once per tick",
		"nothing in sim/ reads p_permille: grep finds it only in reference_check's seed rule. "
		+ "The engine's once-only guarantee is per rule per tick (rule_engine.gd:84-89), so a "
		+ "rule whose guard persists fires on every tick and every authored p is decoration")
	h.skip("a second opportunity needs the guard to go false and true again",
		"same: with no opportunity state there is no way to tell a guard that has held for two "
		+ "hundred ticks from one that just turned true")
	h.skip("each rule draws from its own stream",
		"SimRng.draw takes a stream name and sim/clock/sim_rng.gd has the machinery, but no rule "
		+ "names one. The content's own note says the stream is 'rule:<id>:<tick>', which is per "
		+ "tick, so retuning one rule's p would shift every later draw in that rule and no other")
	h.skip("the draw state survives a snapshot and a restore",
		"RuleEngine has no to_dict or from_dict, so its fired set and any opportunity state are "
		+ "lost on restore. The world's rng_state does survive (world_state.gd:57), so the draws "
		+ "themselves replay, but the bookkeeping does not: a restored day hands the rule a fresh "
		+ "opportunity it has already had, which is the decay cursor's shape again")
