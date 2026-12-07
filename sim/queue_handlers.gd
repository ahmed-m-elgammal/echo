class_name QueueHandlers
extends RefCounted
## The session's rules: what a due moment turns into. The clock pops the item and
## hands it here (sim/clock/clock.gd), and this file owns the handler per queue kind,
## the one place a rejected record becomes a diagnostic, and the event ids the tick
## reports.
##
## A handler returns {"events", "notability", "diagnostics"}: the two fields the
## clock reads plus the lines the facade shows. Handlers write the world through the
## modules they hold, never through the clock.

var _log: CausalLog
var _clock: Clock
var _end_t: int
var _expectations: Expectations
var _memory: MemoryRouter
var _belief: BeliefRouter
var _director: Director
var _world: WorldState


func _init(log: CausalLog, clock: Clock, end_t: int, expectations: Expectations,
		memory: MemoryRouter, belief: BeliefRouter, director: Director,
		world: WorldState) -> void:
	_log = log
	_clock = clock
	_end_t = end_t
	_expectations = expectations
	_memory = memory
	_belief = belief
	_director = director
	_world = world


func dispatch(item: Dictionary) -> Dictionary:
	var payload: Dictionary = item["payload"]
	match String(payload.get("kind", "")):
		"expectation_deadline":
			return _expectation_failed(String(payload["expectation"]), item)
		"belief_decay":
			return _belief_decay(item)
		"beat":
			return _beat(item)
		"schedule_boundary":
			return _schedule_boundary(item)
		_:
			return _none(["no handler for queue item kind '%s'" % str(payload.get("kind", ""))])


## D7: the absence is the event. The expectation is what made the silence mean
## something, so its record is committed with a direct edge back to what raised it.
func _expectation_failed(expectation_id: String, item: Dictionary) -> Dictionary:
	var fields := _expectations.fire(expectation_id, item)
	if fields.is_empty():
		return _none([])
	var event_id := _log.commit(fields)
	if event_id == "":
		return _none(["expectation_failed record was rejected: %s" % _log.rejected()[-1]])
	_expectations.note_event(_log.get_event(event_id))
	_memory.encode_event(_log.get_event(event_id))
	return {"events": [event_id], "notability": int(fields["notability"]), "diagnostics": []}


## A beat is the authored moment arriving. It is a root of the network, so it has no
## cause, and no resident experiences it: perceivers is empty and memory is not asked,
## because a beat is structure and not something anyone saw (docs/02 `beat.fired`).
func _beat(item: Dictionary) -> Dictionary:
	var beat_id := String(item["payload"].get("beat", ""))
	var fields: Dictionary = _director.fire(beat_id, int(item["t"]))
	if fields.is_empty():
		return _none(["no authored beat '%s' to fire" % beat_id])
	var event_id := _log.commit(EventRecord.build(fields))
	if event_id == "":
		return _none(["beat.fired record was rejected: %s" % _log.rejected()[-1]])
	return {"events": [event_id], "notability": int(fields["notability"]), "diagnostics": []}


## Presence from the authored blocks. No event and no memory: nobody remembers that
## someone changed rooms, and the log makes no causal claim the network cannot support.
## The space is known here because the loader resolved every block's space, so a
## boundary naming nothing would have refused the world before it started.
func _schedule_boundary(item: Dictionary) -> Dictionary:
	for move in item["payload"].get("moves", []):
		_world.move_to(String(move["resident"]), String(move["space"]))
	return {"events": [], "notability": 0, "diagnostics": []}


## Belief that fades is an event too (docs/03 section 2), and the pass re-arms
## itself so the cadence is in the queue rather than in the code.
func _belief_decay(item: Dictionary) -> Dictionary:
	var events: Array = []
	var notability := 0
	var payload: Dictionary = item["payload"]
	var t := int(item["t"])
	var mark := int(payload.get("mark", t))
	var slice: Dictionary = _belief.decay_pass(t, int(payload.get("cursor", 0)))
	for fields in slice["lines"]:
		var event_id := _log.commit(fields)
		if event_id == "":
			return _none(["belief.updated record was rejected: %s" % _log.rejected()[-1]])
		events.append(event_id)
		notability = maxi(notability, int(fields["notability"]))
	var next := int(slice["next"])
	if next >= 0 and t + 1 <= mark + _belief.window_ticks():
		_clock.schedule(t + 1, Clock.Phase.CONSEQUENCE, Clock.Band.MAINTENANCE,
			{"kind": "belief_decay", "cursor": next, "mark": mark})
	else:
		_belief.arm(_clock, _end_t)
	return {"events": events, "notability": notability, "diagnostics": []}


func _none(diagnostics: Array) -> Dictionary:
	return {"events": [], "notability": 0, "diagnostics": diagnostics}
