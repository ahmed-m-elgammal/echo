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


## The dangerous pair: `who.attribute <op> n` is a trait test, `need(who, name) < v` is a
## need test, and neither may ever be emitted as the other.
##
## The previous version of this section asserted that the content's four attribute guards
## parsed as traits, and that assertion encoded the wrong referent: `security` and `esteem`
## are need ids, so the four guards were need reads written in the trait form, and the test
## was counting a defect as a requirement. The fixture below therefore takes its attribute
## name from traits.json, and the content check takes its names from needs.json: the kind
## is proven by the grammar, and the name is proven by the store it belongs to.
func _a_trait_is_not_a_need(h: TestHarness) -> void:
	h.suite("rules: a trait test is never emitted as a need test")
	var files := ContentFilesScript.read_all()
	var need_ids := _ids(files["world/needs.json"])
	var trait_ids := _ids(files["world/traits.json"])
	var fixture := String(trait_ids[0])
	var trait_term: Dictionary = (_parse("nabil.%s < 350" % fixture)["terms"] as Array)[0]
	h.equal(String(trait_term["kind"]), "trait", "a resident attribute is a trait")
	h.equal(String(trait_term["trait"]), fixture, "and names the attribute, a real trait id")
	h.expect(not trait_term.has("need"), "and carries no need field at all")
	var need_term: Dictionary = (_parse("need(nabil, security) < 400")["terms"] as Array)[0]
	h.equal(String(need_term["kind"]), "need", "the need form is a need")
	h.equal(String(need_term["need"]), "security", "and names the need")
	h.expect(not need_term.has("trait"), "and carries no trait field at all")
	_vocabulary_is_one_reading(h, files, need_ids, trait_ids)


## A kind is only as good as the referent behind it. Every trait and need term the content
## compiles must name an id from the file that holds that vocabulary, and a need id in
## attribute position is the defect this section exists to catch: the parser compiles it as
## a trait test on an attribute no resident has, which is dead in a way every scan passes.
func _vocabulary_is_one_reading(h: TestHarness, files: Dictionary, need_ids: Array,
		trait_ids: Array) -> void:
	var rules: Array = JSON.parse_string(String(files["world/rules.json"]))["payload"]
	var wrong: Array = []
	var need_terms := 0
	for row in rules:
		var id := String(row["id"])
		for term in _walk(GuardParser.parse(String(row["when"]), id)["terms"]):
			var kind := String(term.get("kind", ""))
			if kind == "trait":
				var attr := String(term["trait"])
				if need_ids.has(attr):
					wrong.append("%s reads %s in attribute position, and %s is a need id" % [id, attr, attr])
				elif not trait_ids.has(attr):
					wrong.append("%s reads trait %s, which traits.json does not hold" % [id, attr])
			elif kind == "need":
				need_terms += 1
				if not need_ids.has(String(term["need"])):
					wrong.append("%s reads need %s, which needs.json does not hold" % [id, String(term["need"])])
	h.equal(wrong.size(), 0, "every trait and need term names a closed-vocabulary id (%s)" % " | ".join(wrong))
	h.expect(need_terms >= 4, "the content reads needs (%d terms)" % need_terms)
	# The shape the four guards had, still accepted by the grammar, is refused by the name:
	# this is the same judgement data/validate_guards.py makes, reached from the parser's
	# own terms instead of from the guard text.
	var old_shape: Dictionary = (_parse("yusra.security < 400")["terms"] as Array)[0]
	h.equal(String(old_shape["kind"]), "trait", "the old shape parses as a trait")
	h.expect(need_ids.has(String(old_shape["trait"])),
		"and its name is a need id, so the vocabulary check refuses it")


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
