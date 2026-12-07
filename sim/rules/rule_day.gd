class_name RuleDay
extends RefCounted
## The rules as the day runs them: one tick at a time, and the record of what fired and what
## refused.
##
## It registers itself with the settle pass rather than being wired by the facade, because the
## facade's surface is docs/04's eight calls and nine queries and a diagnostic is not one of them.
## It keeps its own file because the facade is at its line ceiling.
##
## A refusal is kept rather than dropped: a day that counts only its fires is a census of half a
## day, and the refusal names the op that refused.

var _engine: RuleEngine
var _settler: RuleSettler
var _world: WorldState
var _state: EpisodeState
var _belief: BeliefRouter
var _memory: MemoryRouter
var _log: CausalLog
var _texts: Dictionary
var _network: EventNetwork
var _pre: Dictionary = {}
var _steps: int = 0
var _fired: Array = []
var _refused: Array = []


## `settlers` is the settle pass's own list, which this appends to: the pass calls step() once per
## second the clock processes, because the day runs one queue item at a time.
func _init(db: ContentDb, world: WorldState, state: EpisodeState, belief: BeliefRouter,
		memory: MemoryRouter, log: CausalLog, rng: SimRng, settlers: Array) -> void:
	_engine = RuleEngine.new()
	_engine.load_rules(db.records("rule"))
	_settler = RuleSettler.new(_engine, rng)
	_world = world
	_state = state
	_belief = belief
	_memory = memory
	_log = log
	_texts = db.event_texts()
	_network = db.network()
	_pre = PreClockPass.run(db, world, state, belief, memory, _settler, log, _texts, _network)
	settlers.append(Callable(self, "step"))


## Rules this engine could not read. The loader refuses a world over these before it starts, so a
## non-empty answer here means the wall was bypassed rather than that a rule is missing.
func problems() -> Array:
	return _engine.problems()


## One tick, as the settle pass asks for it. Returns the event ids the rules committed, which is
## what the pass counts to decide whether anything new happened: a rule's own event is committed
## after its effects all applied, and a rule that refuses commits nothing.
func step(t: int) -> Array:
	var out := _settler.tick(t, {
		"t": t, "world": _world, "state": _state, "belief": _belief, "memory": _memory, "moved": {},
		"log": _log, "texts": _texts, "network": _network, "root_types": _network.roots(),
	})
	_steps += 1
	_fired.append_array(out["fired"])
	_refused.append_array(out["refused"])
	return out["events"]


## Every rule that fired and every rule that refused, with the op each refusal names, and the
## number of queue items the day processed. That last number is the one a census divides by: the
## clock is event-driven, so it is the count of seconds with something to process, not the count of
## seconds in the day, and the two are different by design (docs/03: a fixed-step loop would make
## the world unrewindable). The census reads this here rather than through the facade: it is a
## diagnostic, not a contract call.
func report() -> Dictionary:
	return {"steps": _steps, "pre_clock": _pre.duplicate(true),
		"fired": _fired.duplicate(), "refused": _refused.duplicate()}
