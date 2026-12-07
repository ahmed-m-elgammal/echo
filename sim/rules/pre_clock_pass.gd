class_name PreClockPass
extends RefCounted
## The tick before the clock starts (docs/02, "Before the clock starts").
##
## The day opens at t=0 and its first link happened the evening before: Abdo moved the tray
## into the cupboard on Wednesday, and the day is a consequence of that. Nothing in the day
## precedes it, so the episode carries a `pre_clock` block and the engine runs the seeded
## rules once at that tick, before the first step.
##
## Five things here are docs/02's rather than this file's: one tick and not a window, only
## the rules marked episode_seed, no draw at all, nothing reset at t=0, and the block and the
## rule naming the same tick. The block is also a writer of `state.episode`, which is why it
## writes through the same EpisodeState the effects do rather than beside it.


## {"ran": bool, "t": int, "fired": [id], "refused": [{rule, t, op, problem}], "records": [...],
## "problems": [String]}. `problems` are the block's own writes that could not land; the
## refused list is the seed's, and a seed that cannot run says which op stopped it.
static func run(db: ContentDb, world: WorldState, state: EpisodeState, belief: BeliefRouter,
		memory: MemoryRouter, settler: RuleSettler, log: CausalLog, texts: Dictionary,
		network: EventNetwork) -> Dictionary:
	var pre: Dictionary = db.episode().get("pre_clock", {})
	if pre.is_empty():
		return {"ran": false, "t": 0, "fired": [], "refused": [], "records": [], "problems": []}
	# `at_t` is authored in minutes like every other authored time (docs/07 D1), so the pass
	# runs in seconds, which is the unit the guard's own time term was compiled in.
	var t := int(pre["at_t"]) * 60
	var problems: Array = []
	for who in (pre.get("spaces", {}) as Dictionary).keys():
		var space := String((pre["spaces"] as Dictionary)[who])
		if not world.move_to(String(who), space):
			problems.append("pre_clock places '%s' in '%s', and the world has no such place" % [who, space])
	for path in (pre.get("state", {}) as Dictionary).keys():
		var problem := state.set_value(String(path), (pre["state"] as Dictionary)[path])
		if problem != "":
			problems.append("pre_clock state '%s': %s" % [path, problem])
	var ctx := {"t": t, "world": world, "state": state, "belief": belief, "memory": memory, "moved": {},
		"log": log, "texts": texts, "network": network, "root_types": network.roots(),
		"seed_state": pre.get("state", {})}
	var out := settler.seed(t, ctx)
	out["ran"] = true
	out["t"] = t
	out["problems"] = problems
	return out
