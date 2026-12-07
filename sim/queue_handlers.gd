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


func _init(log: CausalLog, clock: Clock, end_t: int, expectations: Expectations,
		memory: MemoryRouter, belief: BeliefRouter) -> void:
	_log = log
	_clock = clock
	_end_t = end_t
	_expectations = expectations
	_memory = memory
	_belief = belief


func dispatch(item: Dictionary) -> Dictionary:
	var payload: Dictionary = item["payload"]
	match String(payload.get("kind", "")):
		"expectation_deadline":
			return _expectation_failed(String(payload["expectation"]), item)
		"belief_decay":
			return _belief_decay(item)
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


## Belief that fades is an event too (docs/03 section 2), and the pass re-arms
## itself so the cadence is in the queue rather than in the code.
func _belief_decay(item: Dictionary) -> Dictionary:
	var events: Array = []
	var notability := 0
	for fields in _belief.decay_pass(int(item["t"])):
		var event_id := _log.commit(fields)
		if event_id == "":
			return _none(["belief.updated record was rejected: %s" % _log.rejected()[-1]])
		events.append(event_id)
		notability = maxi(notability, int(fields["notability"]))
	_belief.arm(_clock, _end_t)
	return {"events": events, "notability": notability, "diagnostics": []}


func _none(diagnostics: Array) -> Dictionary:
	return {"events": [], "notability": 0, "diagnostics": diagnostics}
