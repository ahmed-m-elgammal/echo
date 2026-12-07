extends RefCounted
## The event record and the causal log: what commits, what is refused, how a
## chain walks, and that none of it is quadratic at realistic event counts.

const LogScript := preload("res://sim/causal/causal_log.gd")


func run(h: TestHarness) -> void:
	_shape(h)
	_edges(h)
	_performance(h)


func _record(t: int, kind: String, direct: Array, notability: int = 100) -> Dictionary:
	return {
		"t": t,
		"type": kind,
		"actor": "mariam",
		"cause": {"direct": direct},
		"effects": [],
		"notability": notability,
		"text": "a line that says what happened",
	}


func _shape(h: TestHarness) -> void:
	h.suite("causal: what commits and what is refused")
	var log: RefCounted = LogScript.new()
	var first: String = log.commit(_record(60, "object.taken", []))
	h.equal(first, "ev:000001", "the first event gets the first id")
	h.equal(log.commit(_record(61, "object.moved", [{"event": first, "kind": "enables"}])), "ev:000002", "ids are sequential and never reused")
	h.equal(log.size(), 2, "both records are in the log")
	h.equal(log.head(), "ev:000002", "the head is the last committed event")
	var missing: Dictionary = _record(62, "object.moved", [])
	missing.erase("text")
	h.equal(log.commit(missing), "", "a record missing a required field is refused")
	h.equal(log.size(), 2, "a refused record is not appended")
	var bad_kind: Dictionary = _record(62, "object.moved", [{"event": first, "kind": "because"}])
	h.equal(log.commit(bad_kind), "", "an edge kind outside the closed vocabulary is refused")
	var stray: Dictionary = _record(62, "object.moved", [])
	stray["salience"] = 10
	h.equal(log.commit(stray), "", "a field outside the event record is refused")
	var floaty: Dictionary = _record(62, "object.moved", [])
	floaty["notability"] = 12.5
	h.equal(log.commit(floaty), "", "a float where an integer gates an outcome is refused")
	var too_loud: Dictionary = _record(62, "object.moved", [])
	too_loud["notability"] = 5000
	h.equal(log.commit(too_loud), "", "notability outside its range is refused")
	h.equal(log.rejected().size(), 5, "every refusal is kept for the diagnostic view")
	h.equal(log.size(), 2, "the log still holds only what it accepted")


func _edges(h: TestHarness) -> void:
	h.suite("causal: chains resolve forwards and backwards")
	var log: RefCounted = LogScript.new()
	var a: String = log.commit(_record(10, "object.placed", []))
	var b: String = log.commit(_record(20, "object.taken", [{"event": a, "kind": "enables"}]))
	var c: String = log.commit(_record(30, "belief.updated", [{"event": b, "kind": "trigger"}]))
	var back: Dictionary = log.chain(c, "back", 3)
	h.equal(back["nodes"].size(), 3, "three links back from the last event")
	h.equal(back["edges"].size(), 2, "two edges between them")
	h.equal(back["missing"].size(), 0, "no dangling ids")
	var forward: Dictionary = log.chain(a, "forward", 3)
	h.equal(forward["nodes"].size(), 3, "three links forward from the first event")
	var shallow: Dictionary = log.chain(c, "back", 1)
	h.equal(shallow["nodes"].size(), 1, "depth one stops at the event itself")
	var both: Dictionary = log.chain(b, "both", 2)
	h.equal(both["nodes"].size(), 3, "both directions reaches both ends")
	var orphan: Dictionary = log.chain("ev:000999", "back", 3)
	h.equal(orphan["missing"].size(), 1, "an id that is not in the log comes back as missing, not as a hole")
	h.equal(log.records_matching({"type": "object.taken"}).size(), 1, "a filter by type finds one event")
	h.equal(log.records_matching({"from_t": 25}).size(), 1, "a filter by time finds one event")
	h.equal(log.records_matching({"limit": 2}).size(), 2, "a limit bounds the answer")
	h.equal(log.records_matching({}).size(), 3, "an empty filter returns everything")


func _performance(h: TestHarness) -> void:
	h.suite("causal: append and lookup stay flat at realistic counts")
	var log: RefCounted = LogScript.new()
	var half := 20000
	var start := Time.get_ticks_usec()
	for i in half:
		log.commit(_record(i, "clock.advanced", []))
	var first_half := Time.get_ticks_usec() - start
	start = Time.get_ticks_usec()
	for i in half:
		log.commit(_record(i, "clock.advanced", []))
	var second_half := Time.get_ticks_usec() - start
	h.equal(log.size(), 2 * half, "40000 events commit")
	h.expect(second_half < first_half * 5, "the second 20000 cost no more than five times the first (%dus vs %dus)" % [second_half, first_half])
	start = Time.get_ticks_usec()
	for i in 20000:
		log.get_event("ev:%06d" % (i + 1))
	var lookups := Time.get_ticks_usec() - start
	h.expect(lookups < first_half * 2, "20000 id lookups cost less than the appends that built them (%dus)" % lookups)
	start = Time.get_ticks_usec()
	var chain: Dictionary = log.chain("ev:000001", "forward", 2)
	var walk := Time.get_ticks_usec() - start
	h.expect(walk < 20000, "a chain walk does not scan the log (%dus, %d nodes)" % [walk, chain["nodes"].size()])
