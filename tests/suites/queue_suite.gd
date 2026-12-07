extends RefCounted
## The queue and the clock: one total order, no wall clock, no lost order, and a
## bounded amount of work per tick. These are the properties the whole replay
## story rests on, so they are asserted rather than described.

const ClockScript := preload("res://sim/clock/clock.gd")
const QueueScript := preload("res://sim/clock/sim_queue.gd")

var _seen: Array = []


func run(h: TestHarness) -> void:
	_ordering(h)
	_clock_behaviour(h)
	_edges(h)


func _item(t: int, phase: int, priority: int, seq: int, tag: String) -> Dictionary:
	return {"id": "q:%06d" % seq, "t": t, "phase": phase, "priority": priority, "seq": seq, "payload": {"kind": tag}}


func _ordering(h: TestHarness) -> void:
	h.suite("queue: the order is (t, phase, priority, seq) and nothing else")
	var queue: RefCounted = QueueScript.new()
	queue.push(_item(10, 2, 1, 3, "c"))
	queue.push(_item(10, 0, 1, 4, "a"))
	queue.push(_item(9, 3, 3, 5, "first"))
	queue.push(_item(10, 2, 0, 6, "b"))
	queue.push(_item(10, 1, 1, 7, "decide"))
	var order: Array = []
	while not queue.is_empty():
		order.append(String(queue.pop()["payload"]["kind"]))
	h.equal(order, ["first", "a", "decide", "b", "c"], "time, then phase, then priority, then seq")
	queue.push(_item(5, 0, 0, 1, "x"))
	h.equal(queue.size(), 1, "pop leaves the queue empty and push refills it")
	h.equal(String(queue.peek()["payload"]["kind"]), "x", "peek returns the next item without removing it")
	var copy: Array = queue.to_array()
	h.equal(copy.size(), 1, "to_array copies without consuming")
	h.equal(String(queue.pop()["payload"]["kind"]), "x", "the heap is still intact after to_array")


func _clock_behaviour(h: TestHarness) -> void:
	h.suite("clock: integer seconds, event-stepped, bounded per tick")
	_seen = []
	var clock: RefCounted = ClockScript.new(3)
	clock.set_dispatcher(Callable(self, "_dispatch"))
	h.equal(clock.now(), 0, "day one 00:00:00 is tick zero")
	var id_a: String = clock.schedule(60, 0, 1, {"kind": "a"})
	var id_b: String = clock.schedule(60, 3, 2, {"kind": "b"})
	var id_c: String = clock.schedule(30, 1, 1, {"kind": "c"})
	clock.schedule(-1, 1, 1, {"kind": "past"})
	h.equal(clock.pending_count(), 3, "an item scheduled in the past is refused, not clamped")
	h.expect(id_a != "" and id_b != "" and id_c != "", "scheduling returns a queue id")
	var step: Dictionary = clock.tick()
	h.equal(int(step["t"]), 30, "a tick jumps to the next scheduled second, it does not step by one")
	h.equal(_seen, ["c"], "only the due item ran")
	h.expect(clock.cancel(id_a), "an item can be cancelled")
	var next: Dictionary = clock.tick()
	h.equal(_seen, ["c", "b"], "a cancelled item never runs")
	h.expect(not bool(next["more_pending"]), "three items are inside the budget")
	h.equal(clock.pending_count(), 0, "the queue drains")
	h.equal(clock.tick()["events"], [], "an empty queue returns an empty tick")
	h.equal(clock.now(), 60, "t is monotone")


func _dispatch(item: Dictionary) -> Dictionary:
	var kind := String(item["payload"]["kind"])
	_seen.append(kind)
	return {"events": [], "notability": 1 if kind == "notable" else 0}


func _edges(h: TestHarness) -> void:
	h.suite("clock: budget, exhaustion and the advance calls")
	var clock: RefCounted = ClockScript.new(3)
	clock.set_dispatcher(Callable(self, "_dispatch"))
	for i in 7:
		clock.schedule(5, 0, 0, {"kind": "burst"})
	_seen = []
	var step: Dictionary = clock.tick()
	h.equal(_seen.size(), 3, "a tick processes at most the budget")
	h.expect(bool(step["more_pending"]), "the tick reports that work is pending")
	clock.tick()
	var third: Dictionary = clock.tick()
	h.equal(_seen.size(), 7, "the rest is processed by later ticks at the same second")
	h.expect(not bool(third["more_pending"]), "the last tick reports no more pending work")
	h.equal(clock.now(), 5, "the budget does not move the clock past the due second")

	var advance: RefCounted = ClockScript.new(500)
	advance.set_dispatcher(Callable(self, "_dispatch"))
	advance.schedule(120, 2, 1, {"kind": "late"})
	_seen = []
	var ran: Dictionary = advance.advance_to(3600)
	h.equal(int(ran["t"]), 120, "advance_to leaves now at the last second it processed")
	h.equal(advance.now(), 120, "a bound with nothing due does not move the clock")
	h.equal(_seen.size(), 1, "advance_to runs everything due before the bound")
	advance.schedule(7200, 2, 1, {"kind": "notable"})
	var notable: Dictionary = advance.advance_to_next_notable(1)
	h.equal(int(notable["t"]), 7200, "advance_to_next_notable stops on the notable event")
	h.expect(int(notable["notability"]) >= 1, "the notable score is reported")
	var quiet: Dictionary = advance.advance_to_next_notable(1)
	h.equal(int(quiet["t"]), 7200, "an empty queue leaves time where it was")
	h.equal(int(quiet["notability"]), 0, "nothing notable happened")

	var restored: RefCounted = ClockScript.new(500)
	restored.set_dispatcher(Callable(self, "_dispatch"))
	restored.restore(900, 12, advance.queue_items())
	h.equal(restored.now(), 900, "restore sets the clock")
	h.equal(restored.pending_count(), 0, "restore takes the queue it was given")
