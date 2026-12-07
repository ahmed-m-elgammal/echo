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


## {"value": bool, "problem": String}. A non-empty problem means the term was not
## evaluated at all, and the caller must refuse rather than treat it as unsatisfied.
static func holds(term: Dictionary, ctx: Dictionary) -> Dictionary:
	var kind := String(term.get("kind", ""))
	match kind:
		"not":
			var inner: Dictionary = holds(term["term"], ctx)
			if String(inner["problem"]) != "":
				return inner
			return {"value": not bool(inner["value"]), "problem": ""}
		"time":
			return _answer(_compare(int(ctx["t"]), String(term["op"]), int(term["value"])))
		"space":
			return _answer(_space_of(ctx, String(term["who"])) == String(term["space"]))
		"same_space":
			var here := _space_of(ctx, String(term["who"]))
			var there := _space_of(ctx, String(term["other"]))
			return _answer(here != "" and here == there)
		"believes":
			var row: Dictionary = (ctx["belief"] as BeliefRouter).q_belief(
				String(term["who"]), String(term["fact"]))
			if row.is_empty():
				return _answer(false)
			return _answer(row["value"] == term["value"])
		"need":
			var needs: Dictionary = _resident(ctx, String(term["who"])).get("needs", {})
			if not needs.has(String(term["need"])):
				return {"value": false, "problem": "need '%s' is not a need this world has" % term["need"]}
			var row: Dictionary = needs[String(term["need"])]
			return _answer(_compare(int(row["value"]), String(term["op"]), int(term["value"])))
		"holds":
			var held: Array = _resident(ctx, String(term["who"])).get("held", [])
			return _answer(held.has(String(term["object"])))
		"flag":
			# A declared path nobody has written yet is false, not unknown: the episode
			# declares booleans, and a missing one is a flag that has not been set. Reading
			# it as null made `flag == false` and `not flag` disagree about the same path,
			# and the first spelling is the one a rule can be written in and never fire.
			var value: Variant = (ctx["state"] as EpisodeState).get_value(String(term["path"]), false)
			return _answer(value == term["value"])
		"object_in_space":
			# `obj in space` is the infix spelling of the same question object_in asks with a
			# container, so it reads the object's space and nothing else.
			return _answer(String(_object(ctx, String(term["object"])).get("space", ""))
				== String(term["space"]))
		"object_in":
			return _answer(String(_object(ctx, String(term["object"])).get("container", ""))
				== String(term["container"]))
		"object_visible":
			return _answer(_visible(ctx, String(term["who"]), String(term["object"])))
		"transition":
			var moved: Dictionary = ctx.get("moved", {}).get(String(term["who"]), {})
			return _answer(not moved.is_empty() and String(moved["from"]) == String(term["from"])
				and String(moved["to"]) == String(term["to"]))
	return {"value": false,
		"problem": "term kind '%s' has no evaluation, and a kind read as false is a rule that never fires" % kind}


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


static func _compare(left: int, op: String, right: int) -> bool:
	match op:
		"==":
			return left == right
		">=":
			return left >= right
		"<=":
			return left <= right
		">":
			return left > right
		"<":
			return left < right
	return false


static func _answer(value: bool) -> Dictionary:
	return {"value": value, "problem": ""}


## Every kind in the language, so a coverage test asks the question of the evaluator
## rather than of a hand-written list: a kind the parser grows without an answer here
## fails that test instead of quietly reading false in a live day.
static func covers(kind: String) -> bool:
	return KINDS.has(kind)
