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

const OPS := ["state.set", "state.if", "move", "need.delta", "rel.delta", "emit", "belief.gain", "memory.encode"]

## The ops the content authors and this applier does not apply yet, each with the reason.
## This list is the applier's definition of done: 91 effect lines across the 28 rules, and
## every one of them has to end up in OPS rather than here. The coverage test refuses an op
## that is in neither list, so an op the content writes and nobody applies cannot pass
## unnoticed, and refuses one in both, so landing an applier deletes its line here.
const NOT_YET := {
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
		"emit":
			return _emit(effect, ctx)
		"belief.gain":
			return _belief(effect, ctx)
		"memory.encode":
			return _memory(effect, ctx)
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


## A rule's own event, staged rather than committed: the record is built here and the settler
## commits it once every effect of the rule has succeeded, so a rule that refuses halfway
## leaves no event behind. The id was reserved before the effects ran, because a belief the
## same rule gains cites this event, and docs/02's origin is an event id.
##
## The type, the notability and the line all come from the content: the type must be a node in
## the authored network (its notability_base is the only per-type number there is, and a miss
## is -1 rather than 0, so a missing node cannot read as "unimportant"), and the line is the
## event text table keyed on the type and the subject the parser took from the first field.
static func _emit(effect: Dictionary, ctx: Dictionary) -> Dictionary:
	var network: Variant = ctx.get("network", null)
	var texts: Variant = ctx.get("texts", null)
	if network == null or texts == null:
		return {"record": {}, "problem": "emit: the applier was handed no network or text table"}
	var type := String(effect["type"])
	var notability := (network as EventNetwork).notability_base(type)
	if notability < 0:
		return {"record": {}, "problem": "emit: the event network has no node for '%s', so no one can say how notable it is" % type}
	var subject := String(effect["subject"])
	var text := String((texts as Dictionary).get("%s:%s" % [type, subject], ""))
	if text == "":
		return {"record": {}, "problem": "emit: no line for '%s' with subject '%s' in the event text table" % [type, subject]}
	var rule_id := String(ctx.get("rule_id", ""))
	var cause := {"direct": [], "rule": rule_id}
	if bool(ctx.get("seed", false)):
		# docs/02: the seed's event is the log's first record, with an empty cause.direct and an
		# authored state cause naming the wet floor. The state cause is the pre_clock block's own
		# state, and it goes in `contributing` because that is the only field the record has for a
		# factor that is not an event: a `ref` of `state:<path>` is what the schema names, and the
		# weight is the rule's whole budget because a seed is certain (p_permille is 1000 by
		# validator). A block with two state entries would need an authored share of that budget,
		# and guessing one would be a number nobody chose, so it refuses instead.
		var seed_state: Dictionary = ctx.get("seed_state", {})
		if seed_state.size() != 1:
			return {"record": {}, "problem": "emit: the seed's event needs exactly one authored state cause and the pre_clock block has %d" % seed_state.size()}
		var path := String(seed_state.keys()[0])
		cause["contributing"] = [{"ref": "state:%s" % path, "weight": int(ctx.get("p_permille", 1000))}]
	else:
		# Every other rule's event hangs off the second it happened in, and docs/03 makes
		# clock.advanced that root. The network names which types may be roots, so it is asked
		# before the refusal claims the clock's type is one of them.
		if not (ctx.get("root_types", []) as Array).has("clock.advanced"):
			return {"record": {}, "problem": "emit: a rule event's parent is the step's clock.advanced, and the network does not name that type as a root"}
		return {"record": {}, "problem": "emit: a rule event needs the step's clock.advanced root, and the clock does not emit it yet"}
	var record := EventRecord.build({
		"t": int(ctx["t"]), "type": type, "cause": cause, "effects": [],
		"notability": notability, "text": text, "mechanism": "%s@%s" % [String(ctx.get("rule_id", "")), RuleEngine.VERSION],
	})
	var fields: Dictionary = effect["fields"]
	if fields.has("obj"):
		record["objects"] = [String(fields["obj"])]
	if fields.has("resident"):
		record["actor"] = String(fields["resident"])
	var reserved: Array = ctx.get("emit_ids", [])
	var id := "" if reserved.is_empty() else String((reserved as Array).pop_front())
	if id == "":
		return {"record": {}, "problem": "emit: no id was reserved for this rule's event"}
	record["id"] = id
	ctx["event_id"] = id
	(ctx["pending"] as Array).append({"record": record, "id": id})
	return {"record": {"op": "emit", "path": type, "notability": notability}, "problem": ""}


## A rule giving a resident a belief. The provenance is the rule, and the value is the answer
## the world holds for that fact: the gain line names a fact and a confidence and no answer,
## because a gain that named one would be belief.revise written a second way.
static func _belief(effect: Dictionary, ctx: Dictionary) -> Dictionary:
	var belief: Variant = ctx.get("belief", null)
	if belief == null:
		return {"record": {}, "problem": "belief.gain: the applier was handed no belief store"}
	var who := String(effect["who"])
	var fact := String(effect["fact"])
	var out: Dictionary = (belief as BeliefRouter).gain(who, fact, int(effect["confidence_milli"]),
		String(ctx.get("rule_id", "")), int(ctx["t"]), String(ctx.get("event_id", "")))
	if String(out["problem"]) != "":
		return {"record": {}, "problem": String(out["problem"])}
	var record := {"op": "belief_gain", "path": "%s:%s" % [who, fact],
		"confidence_milli": int(out["confidence_milli"])}
	if bool(out["already"]):
		record["already"] = true
	return {"record": record, "problem": ""}


## A rule encoding a memory of its own event. The event is the rule's, so the id is the one
## reserved for it: a memory of a moment with no event id is a memory that cannot be traced
## back to what happened, and the whole memory layer is a route back.
static func _memory(effect: Dictionary, ctx: Dictionary) -> Dictionary:
	var memory: Variant = ctx.get("memory", null)
	if memory == null:
		return {"record": {}, "problem": "memory.encode: the applier was handed no memory router"}
	var pending: Array = ctx.get("pending", [])
	if pending.is_empty():
		return {"record": {}, "problem": "memory.encode: the rule emits no event of its own, so there is nothing to remember"}
	var record: Dictionary = (pending[pending.size() - 1] as Dictionary)["record"]
	var who := String(effect["who"])
	if not (memory as MemoryRouter).has(who):
		return {"record": {}, "problem": "memory.encode: the world has no memory store for '%s'" % who}
	var salience := int(effect["salience"])
	var memory_id := (memory as MemoryRouter).encode_at(who, record, salience)
	if memory_id == "":
		# The store keeps nothing under its encode threshold, and a rule whose salience is
		# under it is a moment this resident does not remember: the seed is authored at 120
		# against a threshold of 400, because Abdo moves the tray and forgets it. That is an
		# outcome and not a refusal, and the record says so rather than looking like a keep.
		return {"record": {"op": "encode_memory", "path": who, "to": "", "salience": salience,
			"encoded": false}, "problem": ""}
	return {"record": {"op": "encode_memory", "path": who, "to": memory_id,
		"salience": salience, "encoded": true}, "problem": ""}
