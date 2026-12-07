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
		["r.security < 400", "trait"],
		["r.holds obj_letter", "holds"],
		["r.transition hall_yard->shop_front", "transition"],
		["object_in(obj_letter, obj_tray)", "object_in"],
		["object_visible(obj_letter)", "object_visible"],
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


## The dangerous pair: `r.attribute < n` is a resident trait, `need(r, n) < v` is a need,
## and neither may ever be emitted as the other, whatever an evaluator decides to read.
func _a_trait_is_not_a_need(h: TestHarness) -> void:
	h.suite("rules: a trait test is never emitted as a need test")
	var trait_out: Dictionary = _parse("nabil.security < 350")
	var need_out: Dictionary = _parse("need(nabil, rest) < 400")
	var trait_list: Array = trait_out["terms"]
	var need_list: Array = need_out["terms"]
	var trait_term: Dictionary = trait_list[0]
	var need_term: Dictionary = need_list[0]
	h.equal(String(trait_term["kind"]), "trait", "a resident attribute is a trait")
	h.equal(String(trait_term["trait"]), "security", "and names the attribute")
	h.expect(not trait_term.has("need"), "and carries no need field at all")
	h.equal(String(need_term["kind"]), "need", "the need form is a need")
	h.equal(String(need_term["need"]), "rest", "and names the need")
	h.expect(not need_term.has("trait"), "and carries no trait field at all")
	var rules: Array = JSON.parse_string(String(ContentFilesScript.read_all()["world/rules.json"]))["payload"]
	var traits_found := 0
	for row in rules:
		for term in GuardParser.parse(String(row["when"]), String(row["id"]))["terms"]:
			if String(term.get("kind", "")) == "trait":
				traits_found += 1
	h.expect(traits_found >= 4, "the content's four attribute guards parse as traits (found %d)" % traits_found)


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
