extends RefCounted
## The pre-clock pass, as the contract docs/02 states rather than as the day behaves. One named
## skip carrying the measurement that says why it cannot run, so the commit that lands the pass
## unskips it instead of rewriting the reason.
##
## docs/02: "The engine evaluates rules once at that tick, and it evaluates only the rules marked
## episode_seed. No ordinary rule runs there, however its guard reads. Then the clock starts at 0
## with whatever the seed left behind." Nothing is reset at t=0, so the seed's effect is ordinary
## world state from that tick onward.


func run(h: TestHarness) -> void:
	h.suite("pre-clock: the seed rule fires at the tick before the clock starts")
	h.skip("the seed rule fires at pre_clock.at_t and its effect is there at t=0",
		"no pre-clock pass exists: RuleEngine.seeded() (rule_engine.gd:86) has one caller and it "
		+ "is a test (rule_eval_suite.gd:83), while the day boots at t=0. Measured on the real "
		+ "episode: EchoSim.create then clock.now() is 0, and the seed rule's time term is "
		+ "-44400 for the authored t == -740, so its guard can never hold. rule_abdo_moves_tray "
		+ "fires 0 of 10 seeds, and obj_tray reads space hall_store with an empty container after "
		+ "boot and again after a full 50400 s day, where docs/02 has Abdo moving it into the "
		+ "cupboard the evening before. Unskip in the commit that lands the pass: the fired "
		+ "report names the seed rule, and obj_tray is in obj_cupboard before the first tick")
