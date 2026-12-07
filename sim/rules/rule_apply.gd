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

const OPS := ["state.set", "state.if", "move", "need.delta", "rel.delta"]

## The ops the content authors and this applier does not apply yet, each with the reason.
## This list is the applier's definition of done: 91 effect lines across the 28 rules, and
## every one of them has to end up in OPS rather than here. The coverage test refuses an op
## that is in neither list, so an op the content writes and nobody applies cannot pass
## unnoticed, and refuses one in both, so landing an applier deletes its line here.
const NOT_YET := {
	"emit": "no applier: a rule event needs its notability from the network, and ContentDb does not load the network yet",
	"belief.gain": "no applier: the belief store has evidence and decay and no gain entry point yet",
	"memory.encode": "no applier: the memory router encodes a committed event, and a rule event is not committed yet",
	"memory.retrieve": "no applier: retrieval needs a cue and a stream, and no rule asks for one yet",
	"queue": "no applier: the applier holds no clock, so it cannot schedule the reaction it is told to",
}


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
		"move":
			return _move(effect, ctx)
		"state.if":
			return _state_if(effect, ctx)
		"need.delta":
			return _need(effect, ctx)
		"rel.delta":
			return _rel(effect, ctx)
	return {"record": {}, "problem": "effect op '%s' has no applier, and an op skipped is a rule that did half of what it says" % op}


## A move is applied by the world, because the world is the only owner of where things are
## and who holds them, and it writes both representations of a hand in one place. The
## record is docs/02's shape: the object, where it came from, where it went.
static func _move(effect: Dictionary, ctx: Dictionary) -> Dictionary:
	var world: Variant = ctx.get("world", null)
	if world == null:
		return {"record": {}, "problem": "move: the applier was handed no world, so no object can be found"}
	var object_id := String(effect["object"])
	var was := _location(world as WorldState, object_id)
	var container := String(effect.get("container", ""))
	var problem := (world as WorldState).move_object(object_id, String(effect["to"]), container)
	if problem != "":
		return {"record": {}, "problem": problem}
	var record := {"op": "move", "path": object_id, "from": was, "to": String(effect["to"])}
	if container != "":
		record["container"] = container
	return {"record": record, "problem": ""}


## Where the object is now, in the words the rule language uses: the hand it is in, or the
## space it sits in. Empty when the world has no such object, which the move refuses.
static func _location(world: WorldState, object_id: String) -> String:
	if not world.objects.has(object_id):
		return ""
	var holder := String(world.objects[object_id]["holder"])
	if holder != "":
		return holder + ".inventory"
	return String(world.objects[object_id]["space"])


## A need moves through the world, which is the only writer, so its value and the second it
## last moved travel together. The record carries the value it moved to, because a record
## that says only the delta cannot be read without the state it started from.
static func _need(effect: Dictionary, ctx: Dictionary) -> Dictionary:
	var world: Variant = ctx.get("world", null)
	if world == null:
		return {"record": {}, "problem": "need.delta: the applier was handed no world"}
	var who := String(effect["who"])
	var kind := String(effect["need"])
	var problem := (world as WorldState).adjust_need(who, kind, int(effect["delta"]), int(ctx["t"]))
	if problem != "":
		return {"record": {}, "problem": problem}
	return {"record": {"op": "need_delta", "path": "%s:%s" % [who, kind],
		"delta": int(effect["delta"]),
		"to": int((world as WorldState).residents[who]["needs"][kind]["value"])}, "problem": ""}


static func _rel(effect: Dictionary, ctx: Dictionary) -> Dictionary:
	var world: Variant = ctx.get("world", null)
	if world == null:
		return {"record": {}, "problem": "rel.delta: the applier was handed no world"}
	var from_id := String(effect["from"])
	var to_id := String(effect["to"])
	var axis := String(effect["axis"])
	var problem := (world as WorldState).adjust_relation(from_id, to_id, axis, int(effect["delta"]))
	if problem != "":
		return {"record": {}, "problem": problem}
	return {"record": {"op": "rel_delta", "path": "%s:%s.%s_milli" % [from_id, to_id, axis],
		"delta": int(effect["delta"]),
		"to": int((world as WorldState).relationships["%s:%s" % [from_id, to_id]][axis + "_milli"])},
		"problem": ""}


## The one conditional the content writes. Its terms were parsed at load, so a guard nobody
## can read refused the world before it started; here it is asked of the world as it stands.
## A term that refuses refuses the write, because a conditional whose guard cannot be
## evaluated is a value nobody chose.
static func _state_if(effect: Dictionary, ctx: Dictionary) -> Dictionary:
	var holds := true
	for term in effect["terms"]:
		var answer: Dictionary = RuleEval.holds(term, ctx)
		if String(answer["problem"]) != "":
			return {"record": {}, "problem": String(answer["problem"])}
		holds = holds and bool(answer["value"])
	var path := String(effect["path"])
	var value: Variant = effect["then"] if holds else effect["else"]
	var problem := (ctx["state"] as EpisodeState).set_value(path, value)
	if problem != "":
		return {"record": {}, "problem": problem}
	return {"record": {"op": "set_state", "path": "episode." + path, "to": value}, "problem": ""}
