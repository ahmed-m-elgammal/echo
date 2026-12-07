class_name GuardDump
extends RefCounted
## Every guard in the content, parsed by the engine's own parser, as data.
##
## The point is that there is one reading of a guard string. A validator that reads
## the text itself is a second reading, and two readings of one string is how
## `yusra.security < 400` stayed green while meaning a trait nobody has: the parser
## said one thing, the validator believed another, and both passed.
##
## So this dump is not a re-implementation and must never become one. It calls
## GuardParser and prints what came back, with the term's kind and its own fields, and
## a validator asks its questions of that instead of of the sentence.
##
## Two time fields, and only one of them is the clock. `value` is ticks and is the only
## field the evaluator reads; a time term authored in minutes arrives here multiplied by
## 60. `authored_minutes` exists so a diagnostic and the seed rule against pre_clock.at_t
## can quote the number the author wrote. Anything that needs to know when a term fires
## reads `value`; anything that shows a person the guard reads `authored_minutes`. Reading
## the human-looking field as the clock is how a term fires an hour early or a day late.


## One row per term: the rule, the term's index in its guard, its kind, and every
## field the parser gave it. `text` is the words the author wrote, kept so a report can
## quote the guard rather than reconstruct it.
static func of(rows: Array) -> Dictionary:
	var terms: Array = []
	var problems: Array = []
	for row in rows:
		var id := String(row["id"])
		var parsed := GuardParser.parse(String(row["when"]), id)
		problems.append_array(parsed["problems"])
		var index := 0
		for term in parsed["terms"]:
			terms.append(_flatten(id, index, term))
			index += 1
	return {"rules": rows.size(), "rule_rows": _rule_rows(rows), "terms": terms, "problems": problems}


## One row per rule, so a reader never has to go back to the guard text to find out what
## the rule is: the seed flag, the priority, the beat it serves and how many terms it
## parsed to. `episode_seed` in particular is the field other readers used to re-derive
## by matching `t == -N`, which was several opinions about one rule.
static func _rule_rows(rows: Array) -> Array:
	var out: Array = []
	for row in rows:
		var id := String(row["id"])
		var parsed := GuardParser.parse(String(row["when"]), id)
		out.append({
			"id": id,
			"seed": bool(row.get("episode_seed", false)),
			"priority": int(row.get("priority", 0)),
			"beat_ref": String(row.get("beat_ref", "")),
			"terms": (parsed["terms"] as Array).size(),
			"parsed": (parsed["problems"] as Array).is_empty(),
		})
	return out


## A negated term carries its inner term, so the dump carries it too rather than
## losing the kind behind a `not`.
static func _flatten(rule_id: String, index: int, term: Dictionary) -> Dictionary:
	var out := {"rule": rule_id, "index": index, "kind": String(term["kind"])}
	for key in term.keys():
		if String(key) == "term":
			out["term"] = _flatten(rule_id, index, term["term"])
			continue
		out[String(key)] = term[key]
	return out


## Every kind the dump contains, so a validator can name a kind no store can satisfy
## without walking the terms itself.
static func kinds(dump: Dictionary) -> Array:
	var seen := {}
	for term in dump["terms"]:
		_collect_kinds(term, seen)
	var out: Array = seen.keys()
	out.sort()
	return out


static func _collect_kinds(term: Dictionary, seen: Dictionary) -> void:
	seen[String(term["kind"])] = true
	if term.has("term"):
		_collect_kinds(term["term"], seen)
