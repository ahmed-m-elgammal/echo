extends RefCounted
## The probability draw, as the definition it has to meet rather than four guesses. Each is a
## named skip carrying the measurement that says why it cannot run yet, so the commit that
## lands the piece unskips exactly one of them and a skip cannot rot into a permanent excuse.
##
## The definition, from the day's requirement: an opportunity is the guard's rising edge. A
## rule false at tick n and true at n+1 has one opportunity at n+1; a guard true at tick 0
## counts as a rising edge; a guard that stays true across ticks has one opportunity, not one
## per tick. One draw per opportunity, from a stream named `rule:<id>`: per rule, so retuning
## one rule's p shifts no other rule's draws and none of its own later ones, because the
## number of draws a rule takes does not depend on p. A p of 1000 does not draw at all, so it
## never appears in draws_taken. The previous tick's guard result per rule is carried in the
## snapshot beside rng_state, so a restore does not hand a rule an opportunity it has had.


func run(h: TestHarness) -> void:
	h.suite("rules: the probability draw, when it lands")
	h.skip("an opportunity is the guard's rising edge",
		"no opportunity state exists: grep p_permille across sim/ finds it only in "
		+ "reference_check's seed rule, and RuleEngine carries a fired set keyed by rule and "
		+ "tick (rule_engine.gd:84-89), which is the wrong unit. Tick 0 counting as a rising "
		+ "edge and a guard held for 200 ticks counting once both need the previous result")
	h.skip("one draw per opportunity, not one per tick",
		"same missing state, and it is the property that makes the p column mean anything: "
		+ "with a per-tick unit a p 400 rule reaches certainty in minutes and the authored "
		+ "number is decoration")
	h.skip("each rule draws from its own stream, named rule:<id>",
		"SimRng.draw takes a stream name and sim/clock/sim_rng.gd has the machinery, but no rule "
		+ "names one. The content's note names the stream 'rule:<id>', per rule, so retuning one "
		+ "rule's p shifts only that rule's later draws")
	h.skip("a p of 1000 does not draw and does not appear in draws_taken",
		"no draw exists to skip, and a deterministic rule that reported a draw would make the "
		+ "diagnostic unreadable: most of the rules are certain")
	h.skip("the previous tick's guard result per rule survives a snapshot",
		"RuleEngine has no to_dict or from_dict, so the fired and opportunity state is outside "
		+ "the snapshot. rng_state survives (world_state.gd:57), so the draws replay, but the "
		+ "bookkeeping does not: a restored day hands a rule an opportunity it has already had")
