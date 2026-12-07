extends RefCounted
## The settle pass: it fires reactions until quiescent, and the cap is a
## diagnostic rather than a silent stop.

const SettleScript := preload("res://sim/clock/settle_pass.gd")


func run(h: TestHarness) -> void:
	h.suite("settle: quiescent, bounded, and loud when it caps")
	var settle: RefCounted = SettleScript.new(32)
	var quiet: Dictionary = settle.run([], 100)
	h.equal(int(quiet["iterations"]), 1, "no settlers is quiescent in one pass")
	h.expect(not bool(quiet["capped"]), "a quiet pass is not capped")
	h.equal(quiet["events"].size(), 0, "a quiet pass commits nothing")

	var counter := {"left": 3}
	var fires := func(_t: int) -> Array:
		if int(counter["left"]) <= 0:
			return []
		counter["left"] = int(counter["left"]) - 1
		return ["ev:00000%d" % (4 - int(counter["left"]))]
	var busy: Dictionary = settle.run([fires], 100)
	h.equal(int(busy["iterations"]), 4, "three reactions then a quiescent pass")
	h.equal(busy["events"].size(), 3, "every fired reaction is collected in order")

	var stuck := {"count": 0}
	var runaway := func(_t: int) -> Array:
		stuck["count"] = int(stuck["count"]) + 1
		return ["ev:000001"]
	var capped: Dictionary = settle.run([runaway], 50)
	h.expect(bool(capped["capped"]), "a rule that never settles hits the cap")
	h.equal(int(capped["iterations"]), 32, "the cap is the configured iteration count")
	h.equal(capped["diagnostics"].size(), 1, "hitting the cap leaves one diagnostic")
	h.expect(String(capped["diagnostics"][0]).contains("32"), "the diagnostic names the cap")
