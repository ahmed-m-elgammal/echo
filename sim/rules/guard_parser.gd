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
	var term := _call(text) if text.contains("(") else _comparison(text)
	if term.is_empty():
		problems.append("%s: unknown term '%s'" % [rule_id, text])
		return {}
	term["text"] = text
	return term


## `object_in(obj_letter, obj_tray)`, `object_visible(obj_letter)`.
static func _call(text: String) -> Dictionary:
	var open := text.find("(")
	if open < 0 or not text.ends_with(")"):
		return {}
	var name := text.substr(0, open).strip_edges()
	var inner := text.substr(open + 1, text.length() - open - 2)
	var args := inner.split(",")
	for i in range(args.size()):
		args[i] = String(args[i]).strip_edges()
	match name:
		"object_in":
			if args.size() == 2:
				return {"kind": "object_in", "object": args[0], "space": args[1]}
		"object_visible":
			if args.size() == 1:
				return {"kind": "object_visible", "object": args[0]}
		_:
			return {}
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
		return {"kind": "time", "op": op, "value": right.to_int()}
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
			return {"kind": "need", "who": who, "need": field, "op": op, "value": right.to_int()}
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
