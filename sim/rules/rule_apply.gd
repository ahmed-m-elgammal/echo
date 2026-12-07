class_name RuleApply
extends RefCounted
## What a rule does when its guard holds, one effect at a time. Every op either writes
## and says what it wrote, or refuses and names itself: an op that silently does nothing
## leaves the rule half-fired, with an event in the log and a digest on a world that did
## not happen.
##
## The applier is grown one op at a time, and an op that is not here yet refuses rather
## than passing. That is why the set below is short and honest instead of long and
## partly inert.

const OPS := ["state.set"]


## {"record": {...}, "problem": String}. A record is what the effect wrote, in the
## shape the event's `effects` array takes; a problem means nothing was written.
static func apply(effect: Dictionary, ctx: Dictionary) -> Dictionary:
	var op := String(effect.get("op", ""))
	match op:
		"state.set":
			var path := String(effect["path"])
			var problem := (ctx["state"] as EpisodeState).set_value(path, effect["value"])
			if problem != "":
				return {"record": {}, "problem": problem}
			return {"record": {"op": "set_state", "path": "episode." + path,
				"to": effect["value"]}, "problem": ""}
	return {"record": {}, "problem": "effect op '%s' has no applier, and an op skipped is a rule that did half of what it says" % op}
