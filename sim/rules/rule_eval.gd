class_name RuleEval
extends RefCounted
## What a parsed term means, asked of the world. One reading of each kind, here and
## nowhere else, so a guard means the same thing to the engine as it does to the dump.
##
## An unknown kind is a refusal, never false. An evaluator that answers "false" for a
## kind it does not implement is the parser defect one layer down: the rule never fires,
## the day runs with fewer rules than the data has, and the only trace is a day that
## looked quiet. The answer carries the problem so the caller can refuse the tick rather
## than swallow it.
##
## The context is the world as it stands: `t` in seconds, the world, the belief store,
## the episode state, and the moves that happened this tick.
##
## A term is asked about a hundred times a second of the day, so the answer is an int and
## not a Dictionary: a guard's answer is usually no, and building a container to say so was
## most of what a step cost. The three answers are ANSWER_FALSE, ANSWER_TRUE and
## ANSWER_REFUSED, and a refusal leaves its reason in last_problem.

const KINDS := ["time", "space", "same_space", "believes", "need", "holds", "flag",
	"object_in", "object_in_space", "object_visible", "transition", "not"]
## Kinds the parser can emit and this evaluator does not answer yet. Each names why, and
## the coverage test refuses a kind that is in neither list and one that is in both, so an
## implementation deletes its line instead of leaving the excuse behind. None of these is
## used by a guard in the content yet, which is why they are excused rather than done: the
## day one is written, it refuses the tick and names itself instead of reading false.
const NOT_YET := {
	"belief_confidence": "not implemented: no guard reads a confidence yet",
	"has_trait": "not implemented: no guard reads trait membership yet",
	"modifier": "not implemented: no guard reads a modifier sum yet",
	"rel": "not implemented: no guard reads a relationship yet",
	"count": "not implemented: no guard counts over the cast yet",
	"space_private": "not implemented: no guard asks whether a space is private yet",
	"space_locked_by": "not implemented: no guard reads a lock yet",
}

const ANSWER_FALSE := 0
const ANSWER_TRUE := 1
const ANSWER_REFUSED := 2

## Comparison operators as ints: the compiled term knows which one it is, so a read does not
## convert an op to a String and match on its spelling.
const OP_EQ := 0
const OP_GE := 1
const OP_LE := 2
const OP_GT := 3
const OP_LT := 4

## What the last answer could not read, when it answered ANSWER_REFUSED. One static string
## rather than a container in every answer: the refusal is rare and the answer is not.
static var last_problem: String = ""


## Typed fields, filled once when the engine loads the rule. It is built from the same parsed
## term the interpreter reads rather than from a second reading of the guard text, so there is
## one parse and the compiled form cannot disagree with it about what the term says.
static func compile(term: Dictionary) -> Dictionary:
	var out := term.duplicate(true)
	out["_k"] = KINDS.find(String(term.get("kind", "")))
	if term.has("op"):
		out["_op"] = _op_code(String(term["op"]))
	if String(term.get("kind", "")) == "flag":
		out["_path"] = EpisodeState.normalise(String(term["path"]))
	if String(term.get("kind", "")) == "not":
		out["_t"] = compile(term["term"])
	return out


static func _op_code(op: String) -> int:
	match op:
		"==":
			return OP_EQ
		">=":
			return OP_GE
		"<=":
			return OP_LE
		">":
			return OP_GT
		"<":
			return OP_LT
	return -1


## One term, answered as one of the three. A kind this file has not implemented answers
## ANSWER_REFUSED and names itself, exactly as the interpreter does: a fast term that read
## false where the interpreter refused would be the same defect at a hundred times the speed.
## A term that was never compiled is compiled here, so a caller holding a parsed term still
## gets the same answer.
static func answer(term: Dictionary, ctx: Dictionary) -> int:
	last_problem = ""
	var k := int(term.get("_k", -1))
	# A term handed in parsed rather than compiled is compiled here, once. The guard against
	# recursing is the compiled marker itself: a kind this file does not implement compiles to
	# _k = -1 and must fall through to the refusal rather than compile itself again.
	if k < 0 and not term.has("_k") and term.has("kind"):
		return answer(compile(term), ctx)
	match k:
		0:
			return _cmp_answer(int(ctx["t"]), int(term.get("_op", -1)), int(term["value"]))
		1:
			var world_rows: Dictionary = (ctx["world"] as WorldState).residents
			if not world_rows.has(term["who"]):
				return ANSWER_FALSE
			return ANSWER_TRUE if (world_rows[term["who"]] as Dictionary)["space"] == term["space"] else ANSWER_FALSE
		2:
			var residents: Dictionary = (ctx["world"] as WorldState).residents
			if not residents.has(term["who"]) or not residents.has(term["other"]):
				return ANSWER_FALSE
			var here := String((residents[term["who"]] as Dictionary)["space"])
			var there := String((residents[term["other"]] as Dictionary)["space"])
			return ANSWER_TRUE if here != "" and here == there else ANSWER_FALSE
		3:
			var held: Variant = (ctx["belief"] as BeliefRouter).belief_value(term["who"], term["fact"])
			return ANSWER_TRUE if held != null and held == term["value"] else ANSWER_FALSE
		4:
			var people: Dictionary = (ctx["world"] as WorldState).residents
			if not people.has(term["who"]):
				return ANSWER_FALSE
			var needs: Dictionary = (people[term["who"]] as Dictionary)["needs"]
			var need_id := String(term["need"])
			if not needs.has(need_id):
				last_problem = "need '%s' is not a need this world has" % need_id
				return ANSWER_REFUSED
			var row: Dictionary = needs[need_id]
			return _cmp_answer(int(row["value"]), int(term.get("_op", -1)), int(term["value"]))
		5:
			var holders: Dictionary = (ctx["world"] as WorldState).residents
			if not holders.has(term["who"]):
				return ANSWER_FALSE
			return ANSWER_TRUE if ((holders[term["who"]] as Dictionary)["held"] as Array).has(term["object"]) else ANSWER_FALSE
		6:
			var flag: Variant = (ctx["state"] as EpisodeState).get_value(
				String(term.get("_path", term.get("path", ""))), false)
			return ANSWER_TRUE if flag == term["value"] else ANSWER_FALSE
		7:
			var object_rows: Dictionary = (ctx["world"] as WorldState).objects
			if not object_rows.has(term["object"]):
				return ANSWER_FALSE
			return ANSWER_TRUE if String((object_rows[term["object"]] as Dictionary)["container"]) == term["container"] else ANSWER_FALSE
		8:
			var placed: Dictionary = (ctx["world"] as WorldState).objects
			if not placed.has(term["object"]):
				return ANSWER_FALSE
			return ANSWER_TRUE if String((placed[term["object"]] as Dictionary)["space"]) == term["space"] else ANSWER_FALSE
		9:
			return ANSWER_TRUE if _visible(ctx, term["who"], term["object"]) else ANSWER_FALSE
		10:
			var moves: Dictionary = ctx.get("moved", {})
			if not moves.has(term["who"]):
				return ANSWER_FALSE
			var moved: Dictionary = moves[term["who"]]
			return ANSWER_TRUE if moved["from"] == term["from"] and moved["to"] == term["to"] else ANSWER_FALSE
		11:
			var inner := answer(term["_t"], ctx)
			if inner == ANSWER_REFUSED:
				return ANSWER_REFUSED
			return ANSWER_TRUE if inner == ANSWER_FALSE else ANSWER_FALSE
	last_problem = "term kind '%s' has no evaluation, and a kind read as false is a rule that never fires" % String(term.get("kind", ""))
	return ANSWER_REFUSED


static func _cmp_answer(left: int, op: int, right: int) -> int:
	if op == OP_EQ:
		return ANSWER_TRUE if left == right else ANSWER_FALSE
	if op == OP_GE:
		return ANSWER_TRUE if left >= right else ANSWER_FALSE
	if op == OP_LE:
		return ANSWER_TRUE if left <= right else ANSWER_FALSE
	if op == OP_GT:
		return ANSWER_TRUE if left > right else ANSWER_FALSE
	if op == OP_LT:
		return ANSWER_TRUE if left < right else ANSWER_FALSE
	last_problem = "a comparison with no operator cannot be read"
	return ANSWER_REFUSED


## The three-way answer in the shape a reader wants: the dump and the suites read this, and
## the live path is answer().
static func holds(term: Dictionary, ctx: Dictionary) -> Dictionary:
	var code := answer(term, ctx)
	if code == ANSWER_REFUSED:
		return {"value": false, "problem": last_problem}
	return {"value": code == ANSWER_TRUE, "problem": ""}


## docs/01: the object's space is the resident's own space, or is listed in
## spaces[resident's space].visible_from, which is what lets Rasha's window work with the
## same term she would use standing in the yard.
static func _visible(ctx: Dictionary, who: String, object_id: String) -> bool:
	var where := _space_of(ctx, who)
	if where == "":
		return false
	var obj: Dictionary = _object(ctx, object_id)
	if obj.is_empty() or String(obj.get("holder", "")) != "":
		return false
	var at := String(obj.get("space", ""))
	if at == where:
		return true
	var space: Dictionary = (ctx["world"] as WorldState).spaces.get(where, {})
	return (space.get("visible_from", []) as Array).has(at)


static func _space_of(ctx: Dictionary, who: String) -> String:
	return String(_resident(ctx, who).get("space", ""))


static func _resident(ctx: Dictionary, who: String) -> Dictionary:
	return (ctx["world"] as WorldState).residents.get(who, {})


static func _object(ctx: Dictionary, object_id: String) -> Dictionary:
	return (ctx["world"] as WorldState).objects.get(object_id, {})


## Every kind in the language, so a coverage test asks the question of the evaluator
## rather than of a hand-written list: a kind the parser grows without an answer here
## fails that test instead of quietly reading false in a live day.
static func covers(kind: String) -> bool:
	return KINDS.has(kind)
