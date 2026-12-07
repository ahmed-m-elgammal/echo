class_name GuardParser
extends RefCounted
## A guard, in the terms the content writes it in, turned into a list of terms the
## engine can evaluate. The guard language is small on purpose: nineteen guards use
## eight shapes, and a parser that grows a shape only when the data grows one is a
## parser that can still be read.
##
## An unknown term is a refusal, never a false. Six guard terms once had no producer
## and the day ran green for hours with a third of its rules switched off; a parser
## with a fallback would rebuild that hole one layer down, because "unsatisfied" and
## "unreadable" would arrive as the same value.
##
## Terms are dictionaries, and every one carries its own `text` so a refusal or a
## trace can quote the words the author wrote rather than a reconstruction of them.

const OPS := ["==", ">=", "<=", ">", "<"]
const MINUTES_PER_TICK := 60
## What a refusal can offer a person who has to fix the guard without opening this file.
const EXPECTED := "r.space == 'id', r.space == s.space, r.space.private, r.believes f, " \
	+ "r.believes f == true|false, r.belief(f).confidence_milli >= n, r.<attribute> <op> n, " \
	+ "r.holds o, r.transition a->b, object_in(a, b), object_visible(o), space.locked_by(o), " \
	+ "rel(a, b).<field> <op> n, need(r, n) <op> v, t <op> n, state.<path> == value"


## Returns {"terms": [...], "problems": [...]}. Problems name the rule and the term;
## a guard with any problem yields no terms at all, because half a guard is a rule
## that fires for the wrong reason.
static func parse(text: String, rule_id: String) -> Dictionary:
	var terms: Array = []
	var problems: Array = []
	if text.strip_edges() == "":
		return {"terms": [], "problems": ["%s: the guard is empty, and an empty guard is a rule that always fires" % rule_id]}
	for piece in split_and(text):
		var term := _term(piece, rule_id, problems)
		if not term.is_empty():
			terms.append(term)
	if not problems.is_empty():
		return {"terms": [], "problems": problems}
	if terms.is_empty():
		problems.append("%s: the guard is empty" % rule_id)
	return {"terms": terms, "problems": problems}


## Splits a conjunction on ` and ` while leaving the inside of a call alone, so
## `object_in(a, b) and c` is two terms and `f(a, b and c)` would be one. The data
## has no nested conjunction, and this is where that would stop being true.
static func split_and(text: String) -> Array:
	var out: Array = []
	var depth := 0
	var start := 0
	var i := 0
	while i < text.length():
		var c := text[i]
		if c == "(":
			depth += 1
		elif c == ")":
			depth -= 1
		elif depth == 0 and text.substr(i, 5) == " and ":
			out.append(text.substr(start, i - start).strip_edges())
			i += 5
			start = i
			continue
		i += 1
	out.append(text.substr(start).strip_edges())
	return out


static func _term(piece: String, rule_id: String, problems: Array) -> Dictionary:
	var text := piece.strip_edges()
	if text.begins_with("not "):
		var inner := _term(text.substr(4), rule_id, problems)
		if inner.is_empty():
			return {}
		return {"kind": "not", "term": inner, "text": text}
	var term := _call_term(text, rule_id, problems) if text.contains("(") else _comparison(text)
	if term.is_empty():
		problems.append("%s: unknown term '%s'; expected %s" % [rule_id, text, EXPECTED])
		return {}
	term["text"] = text
	return term


## Every form with parentheses in it, which is where the grammar's shapes differ most:
## a bare call (`object_visible(o)`, `hall_store.locked_by(o)`), a call with a suffix
## (`rel(a, b).trust_milli >= 300`, `r.belief(f).confidence_milli >= 600`), a call with a
## comparison after it (`need(r, n) < 400`), and the counting form (`count(r in cast
## where P) >= 2`). One reader for all four keeps the paren handling in one place.
static func _call_term(text: String, rule_id: String, problems: Array) -> Dictionary:
	var open := text.find("(")
	if open < 0:
		return {}
	var depth := 0
	var close := -1
	for i in range(open, text.length()):
		if text[i] == "(":
			depth += 1
		elif text[i] == ")":
			depth -= 1
			if depth == 0:
				close = i
				break
	if close < 0:
		return {}
	var name := text.substr(0, open).strip_edges()
	var args: Array = []
	for piece in text.substr(open + 1, close - open - 1).split(","):
		args.append(String(piece).strip_edges())
	var rest := text.substr(close + 1).strip_edges()
	if rest == "":
		match name:
			"object_in":
				if args.size() == 2:
					# The second argument is a container, which may be a space or an object
					# that holds things; calling it "space" made the term read as a location.
					return {"kind": "object_in", "object": args[0], "container": args[1]}
			"object_visible":
				# Whose eyes, and the answer has to be on the term: `object_visible(o)` alone
				# leaves the resident out, and a term whose meaning depends on a subject it
				# does not carry is a second reading waiting to happen. The two-argument form
				# is the one the content is moving to; the one-argument form still parses, with
				# an empty subject, until the guard changes and the refusal replaces it.
				if args.size() == 2:
					return {"kind": "object_visible", "who": args[0], "object": args[1]}
				if args.size() == 1:
					return {"kind": "object_visible", "who": "", "object": args[0]}
		# `<space>.locked_by(o)`: the subject before the dot is the space, as with
		# `rel(a, b).field`. A term without its subject cannot be evaluated.
		if name.ends_with(".locked_by") and args.size() == 1:
			return {"kind": "space_locked_by",
				"space": name.substr(0, name.length() - ".locked_by".length()), "object": args[0]}
		return {}
	# The comparison may start the rest ("< 400") or follow a suffix (".field >= 300"), so
	# it is searched with a leading space on both sides rather than assuming one.
	var op := ""
	var value := ""
	var spaced := " " + rest
	for candidate in OPS:
		var at: int = spaced.find(" %s " % candidate)
		if at >= 0:
			op = candidate
			value = spaced.substr(at + candidate.length() + 2).strip_edges()
			break
	if rest.begins_with(".") and op != "":
		var field := rest.substr(1, rest.find(" ") - 1).strip_edges()
		if name == "rel" and args.size() == 2:
			return {"kind": "rel", "a": args[0], "b": args[1], "field": field, "op": op,
				"value": value.to_int()}
		if name.ends_with(".belief") and args.size() == 1 and field == "confidence_milli":
			return {"kind": "belief_confidence", "who": name.get_slice(".", 0),
				"fact": args[0], "op": op, "value": value.to_int()}
		return {}
	if op == "" or not value.is_valid_int():
		return {}
	if name == "need" and args.size() == 2:
		return {"kind": "need", "who": args[0], "need": args[1], "op": op,
			"value": value.to_int()}
	if name == "count" and args.size() == 1:
		var inner: String = String(args[0])
		var at: int = inner.find(" in cast where ")
		if at < 0:
			return {}
		var var_name: String = inner.substr(0, at).strip_edges()
		var predicate: String = inner.substr(at + " in cast where ".length()).strip_edges()
		var inner_terms: Dictionary = parse(predicate, rule_id)
		if not (inner_terms["problems"] as Array).is_empty():
			problems.append_array(inner_terms["problems"])
			return {}
		return {"kind": "count", "var": var_name, "terms": inner_terms["terms"], "op": op,
			"value": value.to_int()}
	return {}


## Everything written with an operator, or as a bare property. A bare term is a
## claim that the thing is true: `mariam.space.private`, `state.episode.meeting.open`.
static func _comparison(text: String) -> Dictionary:
	for op in OPS:
		var at := text.find(" %s " % op)
		if at < 0:
			continue
		var left := text.substr(0, at).strip_edges()
		var right := text.substr(at + op.length() + 2).strip_edges()
		return _binary(left, op, right)
	if text.contains("->"):
		var parts := text.split(" ")
		if parts.size() != 2:
			return {}
		var who := _who_of(parts[0])
		var arrow := String(parts[1]).find("->")
		if who == "" or arrow < 0:
			return {}
		return {"kind": "transition", "who": who,
			"from": String(parts[1]).substr(0, arrow),
			"to": String(parts[1]).substr(arrow + 2)}
	if text.contains(" in "):
		var halves := text.split(" in ")
		if halves.size() != 2:
			return {}
		return {"kind": "object_in_space", "object": String(halves[0]).strip_edges(),
			"space": String(halves[1]).strip_edges()}
	var words := text.split(" ")
	if words.size() == 2 and String(words[0]).ends_with(".believes"):
		var who := String(words[0]).get_slice(".", 0)
		if who != "":
			return {"kind": "believes", "who": who, "fact": String(words[1]), "value": true}
	return _bare(text)


static func _binary(left: String, op: String, right: String) -> Dictionary:
	var dotted := left.split(".")
	if left.contains(".believes "):
		var parts := left.split(" ")
		if parts.size() == 2 and op == "==" and (right == "true" or right == "false"):
			return {"kind": "believes", "who": String(parts[0]).get_slice(".", 0),
				"fact": String(parts[1]), "value": right == "true"}
		return {}
	if left == "t":
		if not right.is_valid_int():
			return {}
		# docs/01: n in a clock test is authored in minutes and the parser compiles it to
		# the clock's seconds. The authored number stays on the term so a diagnostic can
		# quote the guard in the author's own unit.
		return {"kind": "time", "op": op, "value": right.to_int() * MINUTES_PER_TICK,
			"authored_minutes": right.to_int()}
	if left.begins_with("state.episode."):
		var path := left.substr("state.episode.".length())
		if op == "==" and right == "false":
			return {"kind": "flag", "path": path, "value": false}
		if op == "==" and right == "true":
			return {"kind": "flag", "path": path, "value": true}
		return {}
	if dotted.size() == 2:
		var who := String(dotted[0])
		var field := String(dotted[1])
		if field == "space":
			if right.begins_with("'") and right.ends_with("'"):
				return {"kind": "space", "who": who, "space": right.substr(1, right.length() - 2)}
			if right.ends_with(".space"):
				return {"kind": "same_space", "who": who, "other": right.get_slice(".", 0)}
			return {}
		if op != "==" and right.is_valid_int():
			# A resident attribute is a trait in residents.json; a need is only ever the
			# need(r, n) form below. Emitting a need test for a trait made two guards dead
			# in a way every scan we had would pass, so the two kinds never collapse.
			return {"kind": "trait", "who": who, "trait": field, "op": op, "value": right.to_int()}
	return {}


## A bare claim: a flag under state.episode, a private space, or a held object.
static func _bare(text: String) -> Dictionary:
	if text.begins_with("state.episode."):
		return {"kind": "flag", "path": text.substr("state.episode.".length()), "value": true}
	var words := text.split(" ")
	if words.size() == 1:
		var dotted := text.split(".")
		if dotted.size() == 3 and String(dotted[1]) == "space" and String(dotted[2]) == "private":
			return {"kind": "space_private", "who": String(dotted[0])}
	if words.size() == 2 and String(words[0]).ends_with(".holds"):
		var who := String(words[0]).get_slice(".", 0)
		if who != "":
			return {"kind": "holds", "who": who, "object": String(words[1])}
	return {}


static func _who_of(text: String) -> String:
	if text.ends_with(".transition"):
		return text.substr(0, text.length() - ".transition".length())
	return ""
