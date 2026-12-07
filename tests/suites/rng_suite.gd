extends RefCounted
## Named streams: the same seed gives the same draws, a different seed does not,
## and one stream never shifts another. That last one is why adding a resident
## cannot change an existing resident's behaviour.

const RngScript := preload("res://sim/clock/sim_rng.gd")


func run(h: TestHarness) -> void:
	h.suite("rng: named streams, no global state")
	var a: RefCounted = RngScript.new(20261207)
	var b: RefCounted = RngScript.new(20261207)
	var draws_a: Array = []
	var draws_b: Array = []
	for i in 200:
		draws_a.append(a.draw("rule_sami_takes_letter", 1000))
		draws_b.append(b.draw("rule_sami_takes_letter", 1000))
	h.equal(draws_a, draws_b, "same seed, same stream, same 200 draws")
	h.expect(draws_a.size() == 200 and draws_a[0] != draws_a[1], "draws vary inside one stream")
	var c: RefCounted = RngScript.new(99)
	h.expect(c.draw("rule_sami_takes_letter", 1000) != draws_a[0], "a different seed draws differently")

	h.suite("rng: streams are independent and positions are state")
	var d: RefCounted = RngScript.new(7)
	var first: int = d.draw("decide:mariam", 1000)
	d.draw("memory:mariam", 1000)
	var second: int = d.draw("decide:mariam", 1000)
	var fresh: RefCounted = RngScript.new(7)
	h.equal(fresh.draw("decide:mariam", 1000), first, "another stream's draws do not move this one")
	fresh.draw("memory:mariam", 1000)
	h.equal(fresh.draw("decide:mariam", 1000), second, "a draw on another stream leaves this position alone")
	h.equal(d.draws_taken("decide:mariam"), 2, "the stream position is counted")
	var saved: Dictionary = d.counters()
	var restored: RefCounted = RngScript.new(7)
	restored.restore_counters(saved)
	h.equal(restored.draw("decide:mariam", 1000), d.draw("decide:mariam", 1000), "a restored counter continues the stream")

	h.suite("rng: boundaries")
	var e: RefCounted = RngScript.new(1)
	h.equal(e.draw("x", 1), 0, "a bound of one always returns zero")
	h.equal(e.draw("x", 0), 0, "a bound of zero returns zero")
	h.equal(e.draws_taken("x"), 1, "and does not consume the stream")
	var high := 0
	var low := 0
	for i in 1000:
		var value: int = e.draw("spread", 10)
		if value >= 0 and value < 10:
			low += 1
		if value == 9:
			high += 1
	h.equal(low, 1000, "every draw is inside the bound")
	h.expect(high > 50 and high < 200, "draws are spread across the bound, not stuck at one end")
