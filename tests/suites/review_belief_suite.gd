extends RefCounted
## Review gates for belief and for the memory retrieval path belief leans on. The
## posterior is checked against arithmetic done by hand, not against the code's own
## constants; credibility and the truth wall are checked at their boundaries; and the
## per-beat cache is checked for equivalence rather than speed.

const BeliefStoreScript := preload("res://sim/cognition/belief_store.gd")
const RouterScript := preload("res://sim/cognition/memory_router.gd")
const PinsScript := preload("res://sim/cognition/pin_ledger.gd")
const CueScript := preload("res://sim/cognition/retrieval_cue.gd")

const BELIEF := {"decay_interval": 21600, "decay_shift_milli": 150, "event_threshold_milli": 100,
	"evidence_cap": 4, "cue_confidence_milli": 600}
const MEMORY := {"encode_threshold": 400, "offset_span_milli": 2250, "offset_floor_milli": -300,
	"overlap_bonus_milli": 40, "retrieval_threshold_milli": 2000, "noise_milli": 250,
	"mismatch_penalty_milli": 1000, "association_max_milli": 2000, "live_cap": 120,
	"cold_cap": 200, "top_k": 3}

var _config: Dictionary = {}


func run(h: TestHarness) -> void:
	var files := preload("res://scripts/content_files.gd").read_all()
	_config = {"content": files, "schema": String(files["schema/echo.schema.json"])}
	_posterior_against_paper(h)
	_credibility_caps(h)
	_the_truth_wall(h)
	_the_need_clock(h)
	_the_cache_is_equivalent(h)
	_a_hash_is_not_an_identity(h)
	_peek_does_not_shift_rates(h)


func _store() -> RefCounted:
	return BeliefStoreScript.new(BELIEF.duplicate(true), {"f_binary": true})


## Bayes by hand. A likelihood of [750, 250] is a 3:1 report; from a flat prior two of
## them leave 9:1, which is 900 milli, and a 3:1 report the other way takes it to 750.
## A half-credible report (kappa 500) is a mixture, so 3:1 from flat lands on 625.
func _posterior_against_paper(h: TestHarness) -> void:
	h.suite("belief: the posterior against arithmetic done by hand")
	var store := _store()
	store.observe("abdo", "f_binary", true, 750, "ev:000001", 10)
	h.equal(store.posterior("abdo", "f_binary")["confidence_milli"], 750, "one 3:1 report from flat is 750")
	store.observe("abdo", "f_binary", true, 750, "ev:000002", 20)
	h.equal(store.posterior("abdo", "f_binary")["confidence_milli"], 900, "two of them are 9:1, which is 900")
	store.observe("abdo", "f_binary", false, 750, "ev:000003", 30)
	h.equal(store.posterior("abdo", "f_binary")["confidence_milli"], 750, "and a 3:1 report the other way is 750")

	var half := _store()
	half.observe("abdo", "f_binary", true, 500, "ev:000004", 10)
	var applied: Dictionary = half.believe("abdo", "f_binary", true, 500, [750, 250], "told", "ev:000005", "told:x", 20)
	h.expect(bool(applied["applied"]), "a half-credible report is applied")
	var milli := int(half.posterior("abdo", "f_binary")["confidence_milli"])
	h.expect(absi(milli - 625) <= 3, "a half-credible 3:1 report from flat is 625 (got %d)" % milli)

	var certain := _store()
	certain.observe("abdo", "f_binary", true, 999, "ev:000006", 10)
	certain.observe("abdo", "f_binary", true, 1000, "ev:000007", 20)
	h.expect(int(certain.posterior("abdo", "f_binary")["confidence_milli"]) < 1000,
		"no amount of evidence reports certainty, because the weights are clamped")


## docs/03 section 2: a resident's own sight reaches 1000, secondhand stops at 850,
## inference at 700. The cap is on what is reported, not on what is stored.
func _credibility_caps(h: TestHarness) -> void:
	h.suite("belief: credibility caps what is reported, at the boundary")
	var store := _store()
	store.observe("abdo", "f_binary", true, 900, "ev:000001", 10)
	var told: Dictionary = store.tell("abdo", "rasha", "f_binary", 1000, 1000, 20)
	h.expect(bool(told["applied"]), "the claim is passed on")
	for i in 6:
		store.believe("rasha", "f_binary", true, 1000, [1000, 0], "told", "ev:%06d" % (100 + i), "told:abdo", 30 + i)
	var told_cell: RefCounted = store.belief("rasha", "f_binary")
	h.expect(told_cell != null, "the listener holds the claim")
	h.expect(told_cell.confidence_milli() <= 850, "a belief that arrived secondhand never reports past 850 (%d)" % told_cell.confidence_milli())
	h.expect(told_cell.posterior_milli()[told_cell.winning_index()] > 900, "though what is stored can be far stronger")
	var own: RefCounted = store.belief("abdo", "f_binary")
	h.equal(own.confidence_milli(), 900, "the resident who saw it reports what they saw")
	h.expect(own.cap_milli() == 1000, "and their cap is the whole scale")


## The wall: a resident with no evidence holds nothing, whatever the world knows, and
## the same evidence gives the same weights in a world whose truth is the opposite.
func _the_truth_wall(h: TestHarness) -> void:
	h.suite("belief: the world's truth does not reach a resident who has not perceived it")
	var quiet: RefCounted = BeliefStoreScript.new(BELIEF.duplicate(true), {"f_binary": true})
	h.expect(quiet.belief("abdo", "f_binary") == null, "no evidence means no cell, not a belief seeded from truth")
	h.equal(quiet.rows("abdo").size(), 0, "and the resident's rows are empty")
	h.equal(quiet.held_facts("abdo", 600).size(), 0, "nothing is held firmly enough to act on")

	var a: RefCounted = BeliefStoreScript.new(BELIEF.duplicate(true), {"f_binary": true})
	var b: RefCounted = BeliefStoreScript.new(BELIEF.duplicate(true), {"f_binary": false})
	a.observe("abdo", "f_binary", true, 800, "ev:000001", 10)
	b.observe("abdo", "f_binary", true, 800, "ev:000001", 10)
	h.equal(a.belief("abdo", "f_binary").posterior_milli(), b.belief("abdo", "f_binary").posterior_milli(),
		"the same evidence gives the same posterior in a world where the claim is true and one where it is false")


## A need's clock is state: touching it moves the digest, and it survives a save.
func _the_need_clock(h: TestHarness) -> void:
	h.suite("belief: a need's last write is state and survives a save")
	var sim := EchoSim.create(&"the_missing_letter", 5, _config)
	sim.advance_to(9000)
	var before := sim.digest()
	var snap: Dictionary = sim.snapshot()
	var who: String = (snap["residents"] as Dictionary).keys()[0]
	var needs: Dictionary = snap["residents"][who]["needs"]
	var kind: String = needs.keys()[0]
	var world: RefCounted = sim.world()
	h.expect(world.touch_need(who, kind, -50, 9000), "the need moves through its one write path")
	h.expect(sim.digest() != before, "and the digest moves with it")
	var reloaded: Variant = JSON.parse_string(JSON.stringify(sim.snapshot()))
	reloaded["log"] = sim.q_events({})
	var loaded := EchoSim.create(&"the_missing_letter", 5, _config)
	loaded.restore(reloaded)
	h.equal(loaded.digest(), sim.digest(), "a save written as text carries the clock back")
	h.equal(int(loaded.snapshot()["residents"][who]["needs"][kind]["last_update_t"]), 9000,
		"and the second it was last written is the one that was saved")


## The cache is an optimisation, so it has to be invisible: same answer as an uncached
## call, no random stream consumed, one store call per resident per beat, and the store
## itself unchanged by being asked.
func _the_cache_is_equivalent(h: TestHarness) -> void:
	h.suite("belief: the per-beat cache changes nothing but the cost")
	var pins: RefCounted = PinsScript.new(400)
	var router: RefCounted = RouterScript.new(pins, MEMORY.duplicate(true), 100)
	router.add("abdo")
	var store: RefCounted = router.store("abdo")
	for i in 120:
		store.encode("ev:%06d" % i, 700, ["place:hall", "object:tray_%d" % (i % 12)], 100 + i)
	var cue: RefCounted = CueScript.make([], ["place:hall"])
	var rng := SimRng.new(9)
	var direct: Array = store.retrieve(cue, 900, SimRng.new(9))
	var cached: Array = router.retrieve("abdo", cue, 900, rng)
	h.equal(_plain(cached), _plain(direct), "the cached answer is the answer the store gives")
	var again: Array = router.retrieve("abdo", cue, 900, rng)
	h.equal(_plain(again), _plain(cached), "and asking again in the same beat gives the same answer")
	h.equal(router.retrievals_run("abdo"), 1, "while the store was asked once")
	h.equal(rng.counters().size(), 0, "and no random stream was consumed by a query")
	var before: String = JSON.stringify(store.to_list())
	router.retrieve("abdo", cue, 900, rng)
	h.equal(JSON.stringify(store.to_list()), before, "a retrieval leaves the store unchanged")
	router.retrieve("abdo", cue, 901, rng)
	h.equal(router.retrievals_run("abdo"), 2, "the next beat is a new beat, so the store is asked again")


## The cache key joins the cue's slots with "|" and "//" and then throws the result
## through String.hash(), a 32-bit value used as an identity. The join alone collides:
## one slot named "a|b" and two slots named "a" and "b" produce the same key, so the
## second resident question of a beat is answered with the first one's memories. The
## answer stops being the function of the store and the second that the comment
## promises, and a player who types a "|" in a detail can reach it.
func _a_hash_is_not_an_identity(h: TestHarness) -> void:
	h.suite("belief: the retrieval cache keys on an exact cue, not on a joined hash")
	var pins: RefCounted = PinsScript.new(400)
	var router: RefCounted = RouterScript.new(pins, MEMORY.duplicate(true), 100)
	router.add("abdo")
	var store: RefCounted = router.store("abdo")
	for i in 12:
		store.encode("ev:%06d" % i, 700, ["a|b"], 100 + i)
	for i in 12:
		store.encode("ev:%06d" % (100 + i), 700, ["a", "b"], 200 + i)
	var rng := SimRng.new(3)
	var one_slot: RefCounted = CueScript.make(["a|b"], [])
	var two_slots: RefCounted = CueScript.make(["a", "b"], [])
	router.retrieve("abdo", one_slot, 900, rng)
	var shared: Array = router.retrieve("abdo", two_slots, 900, rng)
	var direct: Array = store.retrieve(two_slots, 900, SimRng.new(3))
	h.expect(not direct.is_empty(), "the second cue does match memories of its own")
	h.equal(_plain(shared), _plain(direct), "a second cue in the same beat gets its own memories, not a colliding cue's")
	h.equal(router.retrievals_run("abdo"), 2, "and the store is asked for each distinct cue")


## peek must be the first draw of its stream, or a rate measured one way is not the rate
## the game gets the other way.
func _peek_does_not_shift_rates(h: TestHarness) -> void:
	h.suite("belief: peek is the first draw, and time still varies the noise")
	var a := SimRng.new(11)
	var b := SimRng.new(11)
	h.equal(a.peek("memory:abdo:900", 501), b.draw("memory:abdo:900", 501), "peek returns what the first draw would")
	h.equal(a.draws_taken("memory:abdo:900"), 0, "and consumes nothing")
	h.expect(SimRng.new(11).peek("memory:abdo:900", 501) != SimRng.new(11).peek("memory:abdo:901", 501),
		"two seconds give two draws, so recall is still stochastic over time")


func _plain(hits: Array) -> Array:
	var out: Array = []
	for hit in hits:
		out.append(hit.to_dict())
	return out
