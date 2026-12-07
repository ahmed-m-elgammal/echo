class_name Clock
extends RefCounted
## Integer seconds, event-stepped, one total order. The clock decides nothing
## for a resident: it pops the item that is due and hands it to the session's
## dispatcher, which owns every rule and every world write (AGENTS.md section 4).
##
## Phase is the coarse stage inside a tick (0 perceive, 1 decide, 2 act,
## 3 consequence) so everyone perceives a tick's outcomes before anyone decides
## on them. Priority is the authored band inside the phase. seq breaks the rest,
## and it is a counter, never insertion order.

enum Phase { PERCEIVE, DECIDE, ACT, CONSEQUENCE }
enum Band { CANCEL, SCHEDULED, REACTION, MAINTENANCE }

var _t := 0
var _seq := 0
var _queue := SimQueue.new()
var _budget: int
var _dispatcher: Callable
var _diagnostics: Array = []


func _init(tick_budget: int) -> void:
	_budget = tick_budget


func set_dispatcher(dispatcher: Callable) -> void:
	_dispatcher = dispatcher


func now() -> int:
	return _t


func next_seq() -> int:
	return _seq + 1


func pending_count() -> int:
	return _queue.size()


## Schedules an item and returns its queue id. Scheduling into the past is
## refused with a diagnostic: a reaction that reaches backwards is a bug, and
## one that re-queues into its own tick is how a freeze happens, so reactions
## schedule at t+1 and nothing else may either.
func schedule(at_t: int, phase: int, priority: int, payload: Dictionary) -> String:
	if at_t < _t:
		_diagnostics.append("schedule refused: t=%d is behind now=%d" % [at_t, _t])
		return ""
	_seq += 1
	var id := "q:%06d" % _seq
	_queue.push({
		"id": id,
		"t": at_t,
		"phase": phase,
		"priority": priority,
		"seq": _seq,
		"payload": payload,
	})
	return id


## Removes the item outright rather than masking it. A mask lives outside the
## queue, so a snapshot taken between the cancel and the pop would restore a
## cancelled item and fire it: the queue is the only record of what is pending,
## so a cancel has to change the queue.
func cancel(id: String) -> bool:
	if id == "":
		return false
	return _queue.remove(id)


func queue_items() -> Array:
	return _queue.to_array()


## One time step: everything due at the earliest queued second, up to the budget.
## When the next item is due, or -1 when the queue is empty. A caller that has to run
## something of its own between two items needs this: without it the only way to ask is to
## duplicate the queue and look, and the clock is the one that knows.
func next_due() -> int:
	if _queue.is_empty():
		return -1
	return int(_queue.peek()["t"])


func tick() -> Dictionary:
	_diagnostics = []
	var out := {"t": _t, "events": [], "notability": 0, "episode_closed": false, "more_pending": false, "diagnostics": []}
	if _queue.is_empty():
		return out
	var due := int(_queue.peek()["t"])
	# The clock reads the second it is processing, not the last one it finished.
	# Handlers stamp events and schedule reactions off now(), and a reaction
	# queued a second later must be a second later than this item.
	_t = due
	var processed := 0
	while not _queue.is_empty() and int(_queue.peek()["t"]) == due:
		if processed >= _budget:
			out["more_pending"] = true
			break
		var item: Dictionary = _queue.pop()
		processed += 1
		var id := String(item["id"])
		var result: Variant = _dispatcher.call(item)
		if not (result is Dictionary) or not result.has("events") or not result.has("notability"):
			_diagnostics.append("dispatcher gave no events/notability for %s" % id)
			continue
		for line in result.get("diagnostics", []):
			_diagnostics.append(String(line))
		for event_id in result["events"]:
			out["events"].append(event_id)
		if int(result["notability"]) > int(out["notability"]):
			out["notability"] = int(result["notability"])
		if result.has("episode_closed") and bool(result["episode_closed"]):
			out["episode_closed"] = true
	out["t"] = _t
	out["diagnostics"] = _diagnostics.duplicate()
	return out


func advance_to(t_max: int) -> Dictionary:
	var out := {"t": _t, "events": [], "notability": 0, "episode_closed": false, "more_pending": false, "diagnostics": []}
	while not _queue.is_empty() and int(_queue.peek()["t"]) <= t_max:
		var step := tick()
		_merge(out, step)
		if bool(step["episode_closed"]):
			break
	# `t` does not jump to t_max. The clock's current second is the last second it
	# actually processed, so a caller that chunks its advance calls cannot change
	# what a handler stamped into the ledger: two ways of reaching the same moment
	# leave the same state (docs/04 invariant 8).
	out["t"] = _t
	return out


## Runs until a committed event clears the threshold or the queue empties.
func advance_to_next_notable(min_notability: int) -> Dictionary:
	var out := {"t": _t, "events": [], "notability": 0, "episode_closed": false, "more_pending": false, "diagnostics": []}
	while not _queue.is_empty():
		var step := tick()
		_merge(out, step)
		if bool(step["episode_closed"]) or int(step["notability"]) >= min_notability:
			break
	out["t"] = _t
	return out


func restore(at_t: int, seq: int, items: Array) -> void:
	_t = at_t
	_seq = seq
	_queue.from_array(items)


func _merge(into: Dictionary, step: Dictionary) -> void:
	for event_id in step["events"]:
		into["events"].append(event_id)
	if int(step["notability"]) > int(into["notability"]):
		into["notability"] = int(step["notability"])
	if bool(step["episode_closed"]):
		into["episode_closed"] = true
	if bool(step["more_pending"]):
		into["more_pending"] = true
	for line in step["diagnostics"]:
		into["diagnostics"].append(line)
