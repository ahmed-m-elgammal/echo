class_name RuleSettler
extends RefCounted
## One tick of the rules, the way the settle pass calls it: in the engine's order, at most
## once per rule per tick, and each rule all-or-nothing.
##
## All-or-nothing is the part that has to be built rather than assumed. A then block is four
## effects and the third may refuse because its op has no applier, so applying them one by one
## leaves the first two written and the rule half-fired: an event in the log, a digest on a
## world that did not happen, and a day that looks like it ran. So the world and the episode
## state are copied before a rule applies and put back if any effect refuses.
##
## A refusal is not a skip. It comes back in the report with the op that refused, because a
## day that drops one and prints a fire count is a census of half a day.

var _engine: RuleEngine
var _rng: SimRng


func _init(engine: RuleEngine, rng: SimRng) -> void:
	_engine = engine
	_rng = rng


## {"fired": [id], "refused": [{rule, t, op, problem}], "records": [{rule, t, mechanism, effects}]}.
## A rule that fires is in exactly one of fired and refused, never both and never neither.
func tick(t: int, ctx: Dictionary) -> Dictionary:
	var fired: Array = []
	var refused: Array = []
	var records: Array = []
	for rule in _engine.ordered():
		var id := String(rule["id"])
		if not _engine.may_fire(id, t):
			continue
		var guard := _guard(rule, ctx)
		if String(guard["problem"]) != "":
			# A guard nobody can read is not an opportunity: the rule is asked again next tick
			# from the same false it would have had if the term had simply been untrue.
			_engine.chance_code(id, false, _rng)
			refused.append({"rule": id, "t": t, "op": "guard", "problem": String(guard["problem"])})
			continue
		var chance := _engine.chance_code(id, bool(guard["value"]), _rng)
		if chance == RuleEngine.CHANCE_REFUSED:
			refused.append({"rule": id, "t": t, "op": "chance", "problem": RuleEngine.last_problem})
			continue
		if chance != RuleEngine.CHANCE_FIRE:
			continue
		var applied := _apply(rule, ctx)
		if String(applied["problem"]) != "":
			refused.append({"rule": id, "t": t, "op": String(applied["op"]),
				"problem": String(applied["problem"])})
			continue
		_engine.mark_fired(id, t)
		fired.append(id)
		records.append({"rule": id, "t": t, "mechanism": String(rule["mechanism"]),
			"effects": applied["records"]})
	return {"fired": fired, "refused": refused, "records": records}


## Every term true, or the first term that refuses. A term that answers false ends the guard
## without a problem, which is a rule that simply does not hold.
func _guard(rule: Dictionary, ctx: Dictionary) -> Dictionary:
	for term in rule["terms"]:
		var code := RuleEval.answer(term, ctx)
		if code == RuleEval.ANSWER_REFUSED:
			return {"value": false, "problem": RuleEval.last_problem}
		if code == RuleEval.ANSWER_FALSE:
			return {"value": false, "problem": ""}
	return {"value": true, "problem": ""}


## The effects in order, with the world and the state put back if one refuses. The record
## says which op refused, so a diagnostic names it rather than counting a rule as fired.
func _apply(rule: Dictionary, ctx: Dictionary) -> Dictionary:
	var world: WorldState = ctx["world"]
	var state: EpisodeState = ctx["state"]
	var world_before: Dictionary = world.to_dict()
	var state_before: Dictionary = state.to_dict()
	var records: Array = []
	for effect in rule["effects"]:
		var out := RuleApply.apply(effect, ctx)
		if String(out["problem"]) != "":
			world.from_dict(world_before)
			state.from_dict(state_before)
			return {"records": [], "op": String(effect["op"]), "problem": String(out["problem"])}
		records.append(out["record"])
	return {"records": records, "op": "", "problem": ""}


## The pre-clock pass: the rules marked episode_seed, once, at the tick before the clock
## starts, with no draw taken at all. docs/02 fixes all three: one tick and not a window, only
## the seed, and no stream, so the day's first draw does not depend on whether a pre-clock
## rule fired. An ordinary rule is not asked here however its guard reads.
func seed(t: int, ctx: Dictionary) -> Dictionary:
	var fired: Array = []
	var refused: Array = []
	var records: Array = []
	for rule in _engine.seeded():
		var id := String(rule["id"])
		var guard := _guard(rule, ctx)
		if String(guard["problem"]) != "":
			refused.append({"rule": id, "t": t, "op": "guard", "problem": String(guard["problem"])})
			continue
		if not bool(guard["value"]):
			refused.append({"rule": id, "t": t, "op": "guard",
				"problem": "the seed's guard does not hold at pre_clock.at_t, and a seed that cannot fire leaves the day without its first link"})
			continue
		ctx["rule_id"] = id
		var applied := _apply(rule, ctx)
		if String(applied["problem"]) != "":
			refused.append({"rule": id, "t": t, "op": String(applied["op"]),
				"problem": String(applied["problem"])})
			continue
		_engine.mark_fired(id, t)
		fired.append(id)
		records.append({"rule": id, "t": t, "mechanism": String(rule["mechanism"]),
			"effects": applied["records"]})
	return {"fired": fired, "refused": refused, "records": records}
