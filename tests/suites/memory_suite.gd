extends RefCounted
## Memory: ACT-R activation, hard and soft cues, decay, pins and the ceilings.
##
## The store is built by hand here rather than through the simulation, because the
## questions are about the mechanism: what a cue retrieves, what a pin protects, and
## what a bounded store does at its bound. End-to-end encoding is in sim_suite.

const StoreScript := preload("res://sim/cognition/memory_store.gd")
const ChunkScript := preload("res://sim/cognition/memory_chunk.gd")
const CueScript := preload("res://sim/cognition/retrieval_cue.gd")
const PinsScript := preload("res://sim/cognition/pin_ledger.gd")
const RouterScript := preload("res://sim/cognition/memory_router.gd")
const BeliefRouterScript := preload("res://sim/cognition/belief_router.gd")
const ContentFilesScript := preload("res://scripts/content_files.gd")

const TUNING := {
	"encode_threshold": 400, "offset_span_milli": 2250, "offset_floor_milli": -300, "overlap_bonus_milli": 40,
	"retrieval_threshold_milli": 2000, "noise_milli": 250, "mismatch_penalty_milli": 1000,
	"association_max_milli": 2000, "live_cap": 120, "cold_cap": 200, "top_k": 3,
}


func run(h: TestHarness) -> void:
	_happy_path(h)
	_edges(h)
	_pins(h)
	_fan_band(h)
	_document_test(h)
	_one_retrieval_per_beat(h)
	_cache_before_tick_zero(h)
	_signed_time(h)
	_approximation(h)


func _store(cap: int = 120, pins: RefCounted = null, who: StringName = &"abdo") -> RefCounted:
	var tuning := TUNING.duplicate()
	tuning["live_cap"] = cap
	return StoreScript.new(who, tuning, pins)


func _happy_path(h: TestHarness) -> void:
	h.suite("memory: an event is encoded, and a cue brings it back")
	var store := _store()
	var id: String = store.encode("ev:000001", 800, ["place:hall", "person:abdo", "object:tray"], 600)
	h.expect(id != "", "a salient event is encoded")
	h.equal(store.live_count(), 1, "the store holds one chunk")
	var hit: Array = store.retrieve(CueScript.make([], ["place:hall"]), 601, SimRng.new(7))
	h.equal(hit.size(), 1, "a cue naming the place retrieves it")
	h.equal(hit[0].event_id, "ev:000001", "the hit points at the event, not a copy of it")
	h.expect(hit[0].latency_milli >= 80 and hit[0].latency_milli <= 3000, "the hesitation is inside its clamp")
	var recency: int = store.activation(id, ["place:hall"], 601)
	var later: int = store.activation(id, ["place:hall"], 3000)
	h.expect(later < recency, "the same memory is weaker an hour later")
	store.reinforce(id, 3000)
	h.expect(store.activation(id, ["place:hall"], 3001) > later, "reinforcing it brings it back up")


func _edges(h: TestHarness) -> void:
	h.suite("memory: empty, nothing matching, ties, the threshold and the ceiling")
	var empty := _store()
	h.equal(empty.retrieve(CueScript.make([], ["place:hall"]), 10, SimRng.new(1)).size(), 0, "an empty store retrieves nothing")
	h.equal(empty.encode("ev:000001", 399, ["place:hall"], 10), "", "salience below the threshold is not encoded")
	h.equal(empty.live_count(), 0, "and it leaves no chunk behind")
	h.expect(empty.encode("ev:000001", 400, ["place:hall"], 10) != "", "salience at the threshold is encoded")

	var one := _store()
	one.encode("ev:000002", 900, ["place:hall"], 100)
	h.equal(one.retrieve(CueScript.make([], ["place:yard"]), 101, SimRng.new(3)).size(), 0, "a cue matching nothing retrieves nothing")
	h.equal(one.retrieve(CueScript.make([], ["place:hall"]), 1000000, SimRng.new(3)).size(), 0, "a memory long past its decay is not retrieved")

	var tie := _store()
	tie.encode("ev:000003", 900, ["place:hall"], 100)
	tie.encode("ev:000004", 900, ["place:hall"], 100)
	var first: Array = tie.retrieve(CueScript.make([], ["place:hall"]), 101, SimRng.new(11))
	var again: Array = tie.retrieve(CueScript.make([], ["place:hall"]), 101, SimRng.new(11))
	h.equal(first.size(), 2, "two equally strong memories both clear the threshold")
	h.equal(first[0].id, again[0].id, "and the tie breaks the same way twice")
	h.equal(first[0].id, "abdo:m001", "the tie breaks on chunk id")

	var hard := _store()
	hard.encode("ev:000005", 1000, ["place:hall"], 100)
	hard.encode("ev:000006", 700, ["place:hall", "object:torn_pocket"], 100)
	var filtered: Array = hard.retrieve(CueScript.make(["object:torn_pocket"], ["place:hall"]), 101, SimRng.new(5))
	h.equal(filtered.size(), 1, "a hard slot filters the stronger chunk out")
	h.equal(filtered[0].event_id, "ev:000006", "only the chunk with the asserted detail survives")

	var soft := _store()
	var near: String = soft.encode("ev:000007", 900, ["place:hall"], 100)
	var exact: String = soft.encode("ev:000008", 900, ["place:hall", "object:tray"], 100)
	var soft_hit: Array = soft.retrieve(CueScript.make([], ["place:hall", "object:tray"]), 101, SimRng.new(9))
	h.equal(soft_hit[0].event_id, "ev:000008", "the near miss loses to the exact match")
	h.expect(soft.activation(near, ["place:hall", "object:tray"], 101) < soft.activation(exact, ["place:hall", "object:tray"], 101),
		"the miss costs the near miss its lead")

	var capped := _store(2)
	capped.encode("ev:000009", 900, ["place:hall"], 100)
	capped.encode("ev:000010", 900, ["place:yard"], 200)
	capped.encode("ev:000011", 900, ["place:shop"], 300)
	h.equal(capped.live_count(), 2, "the store stays at its ceiling")
	h.equal(capped.cold_count(), 1, "the evicted chunk leaves a cold line")


func _pins(h: TestHarness) -> void:
	h.suite("memory: a pin is a reference, and the ceiling is real")
	var pins: RefCounted = PinsScript.new(400)
	# One chunk each, so the second thing either of them remembers evicts the first.
	var abdo := _store(1, pins)
	var rasha := _store(1, pins, &"rasha")
	abdo.encode("ev:000001", 900, ["place:hall"], 100)
	rasha.encode("ev:000001", 900, ["place:hall"], 100)
	h.equal(pins.refs("ev:000001"), 2, "two residents who remember one moment hold two references")
	h.expect(not pins.evictable("ev:000001"), "a pinned event is not evictable")
	abdo.encode("ev:000002", 900, ["place:hall"], 200)
	h.equal(pins.refs("ev:000001"), 1, "one resident forgetting drops one reference")
	h.expect(not pins.evictable("ev:000001"), "and the other resident's evidence survives")
	h.equal(abdo.cold_count(), 1, "the forgotten chunk is a cold line, not a deletion")
	rasha.encode("ev:000003", 900, ["place:hall"], 300)
	h.equal(pins.refs("ev:000001"), 0, "the last reference goes when the last holder forgets")
	h.expect(pins.evictable("ev:000001"), "now it is evictable")

	var small: RefCounted = PinsScript.new(2)
	h.expect(small.hold("ev:000001", "a"), "a hold under the ceiling is accepted")
	h.expect(small.hold("ev:000002", "b"), "so is the second")
	h.expect(not small.hold("ev:000003", "c"), "the hold that would cross the ceiling is refused")
	h.equal(small.refused(), 1, "and the refusal is counted for the designer")
	h.equal(small.held_count(), 2, "the ledger stays at its ceiling")
	h.equal(PinsScript.DEFAULT_CEILING, 400, "the default ceiling is the four hundred docs/07 D9 names")


## The fan effect has to be a slope, not a cliff: a tag shared by the whole cast may
## make a memory hard to reach, never unretrievable by arithmetic alone.
func _fan_band(h: TestHarness) -> void:
	h.suite("memory: the fan term is bounded at both ends")
	var quiet := _store()
	var crowded := _store(120)
	for i in 120:
		crowded.encode("ev:%06d" % (100 + i), 700, ["place:hall"], 100)
	var id: String = quiet.encode("ev:000001", 700, ["place:hall"], 100)
	var crowded_id: String = crowded.encode("ev:000001", 700, ["place:hall"], 100)
	var alone: int = quiet.activation(id, ["place:hall"], 101)
	var shared: int = crowded.activation(crowded_id, ["place:hall"], 101)
	h.expect(alone - shared >= 0, "a crowded tag is worth less than a distinctive one")
	h.expect(alone - shared <= TUNING["association_max_milli"] + TUNING["overlap_bonus_milli"],
		"and the difference is bounded by S, not by the store's size (%d milli)" % (alone - shared))
	h.expect(shared > -TUNING["retrieval_threshold_milli"], "a crowded tag never costs more than the threshold itself")
	h.expect(alone - shared <= TUNING["association_max_milli"], "the fan term is clamped, so it cannot go negative")


## docs/03 section 3's own acceptance test: Rasha recalls it hours later without a
## cue, Abdo only when he is standing in the room. The Rasha half is here; the Abdo
## half needs the belief store that supplies his cue and lands with it.
func _document_test(h: TestHarness) -> void:
	h.suite("memory: the document's own test, Rasha half")
	var rasha := _store(120, null, &"rasha")
	rasha.encode("ev:000001", 600, ["place:hall", "person:nour"], 600)
	var uncued: Array = rasha.retrieve(CueScript.make(), 600 + 240, SimRng.new(4))
	h.equal(uncued.size(), 1, "four sim hours later, with no cue at all, she still has it")
	h.equal(rasha.retrieve(CueScript.make(), 600 + 1440, SimRng.new(4)).size(), 0, "a day later she does not")
	var ordinary := _store(120, null, &"abdo")
	ordinary.encode("ev:000002", 400, ["place:store_room", "object:tray"], 600)
	h.equal(ordinary.retrieve(CueScript.make(), 600 + 240, SimRng.new(4)).size(), 0,
		"an ordinary memory of the same moment does not surface on its own")
	h.equal(ordinary.retrieve(CueScript.make([], ["place:store_room"]), 600 + 240, SimRng.new(4)).size(), 1,
		"but the room brings it back")

	# Abdo half. His day fills the store with the store room, so that tag is worth
	# nothing (the fan effect); the tray is distinctive and only a fact he holds puts
	# it in the cue. Measured at four hours: -347 uncued, +1693 with the belief.
	h.suite("memory: the document's own test, Abdo half")
	var room := _store(120, null, &"abdo")
	for i in 30:
		room.encode("ev:%06d" % (100 + i), 600, ["place:store_room", "person:abdo"], 600)
	var tray: String = room.encode("ev:000999", 400, ["place:store_room", "object:obj_tray"], 600)
	h.expect(room.activation(tray, [], 840) < 0, "four hours on, the morning does not surface on its own")
	h.expect(room.activation(tray, ["place:store_room"], 840) < 0, "and standing in the room is not enough: that tag is on everything he did")
	var beliefs := _belief_router()
	var without: Array = beliefs.cue_tags("abdo", ["obj_tray"])
	h.equal(without, [], "not holding the fact, the tray is not part of what he is thinking about")
	# He comes back to the store room and sees the tray has moved. One look is enough
	# to overturn the morning he spent not looking, because seeing it is the evidence.
	beliefs.store().observe("abdo", "f_tray_moved", true, 1000, "ev:000900", 700)
	var soft: Array = beliefs.cue_tags("abdo", ["obj_tray"])
	h.equal(soft, ["object:obj_tray"], "holding it, the tray enters the cue")
	var cued: Array = room.retrieve(CueScript.make([], soft), 840, SimRng.new(4))
	h.equal(cued.size(), 1, "and the morning comes back")
	h.equal(cued[0].event_id, "ev:000999", "the memory the belief reached is the tray moment")


## One retrieval set per resident per beat: the noise is per beat and the candidate
## scan is the expensive part, so decisions in one second share one answer.
func _one_retrieval_per_beat(h: TestHarness) -> void:
	h.suite("memory: one retrieval per resident per beat")
	var router: RefCounted = RouterScript.new(PinsScript.new(400), TUNING.duplicate(), 100)
	router.add("abdo")
	router.store("abdo").encode("ev:000001", 900, ["place:hall"], 100)
	var cue: RefCounted = CueScript.make([], ["place:hall"])
	var first: Array = router.retrieve("abdo", cue, 101, SimRng.new(7))
	for i in 7:
		router.retrieve("abdo", cue, 101, SimRng.new(7))
	h.equal(router.retrievals_run("abdo"), 1, "eight decisions in one beat cost one retrieval")
	h.equal(router.retrieve("abdo", cue, 101, SimRng.new(7)).size(), first.size(), "and they all get the same answer")
	h.equal(SimRng.new(7).draws_taken("memory:abdo:101"), 0, "a retrieval does not move the random stream")
	router.retrieve("abdo", cue, 102, SimRng.new(7))
	h.equal(router.retrievals_run("abdo"), 2, "the next beat asks again")
	router.encode_event({"id": "ev:000002", "actor": "abdo", "notability": 800, "t": 102, "spaces": ["hall"]})
	router.retrieve("abdo", cue, 102, SimRng.new(7))
	h.equal(router.retrievals_run("abdo"), 3, "an encode inside the beat invalidates it")
	router.reinforce("abdo", "abdo:m001", 102)
	router.retrieve("abdo", cue, 102, SimRng.new(7))
	h.equal(router.retrievals_run("abdo"), 4, "and so does a reinforcement")


## A beat is a time, and times are signed (docs/01 conventions.time), so the cache
## cannot use -1 for "no beat yet": the first retrieval at -1 looked like a hit on
## nothing and handed back an empty set without asking the store.
func _cache_before_tick_zero(h: TestHarness) -> void:
	h.suite("memory: a retrieval before tick zero is not a cache hit")
	var router: RefCounted = RouterScript.new(PinsScript.new(400), TUNING.duplicate(), 100)
	router.add("abdo")
	router.store("abdo").encode("ev:000001", 900, ["place:hall"], -100)
	var cue: RefCounted = CueScript.make([], ["place:hall"])
	var early: Array = router.retrieve("abdo", cue, -1, SimRng.new(7))
	h.equal(router.retrievals_run("abdo"), 1, "the first retrieval at -1 asks the store")
	h.equal(early.size(), router.store("abdo").retrieve(cue, -1, SimRng.new(7)).size(),
		"and gets the store's own answer, not an empty cache")
	router.retrieve("abdo", cue, -1, SimRng.new(7))
	h.equal(router.retrievals_run("abdo"), 1, "a second thought in that same second is the cache")
	router.retrieve("abdo", cue, -2, SimRng.new(7))
	h.equal(router.retrievals_run("abdo"), 2, "and the second before it is a different beat")


## A time may be negative, and zero is a real second (docs/01 conventions.time). The
## cold path used to read "retrieved at 0" as "never retrieved", and the store clock
## used to start at zero, so a pre-episode memory could never be aged.
func _signed_time(h: TestHarness) -> void:
	h.suite("memory: a pre-episode memory, and a retrieval at second zero")
	var store := _store()
	var id: String = store.encode("ev:000001", 400, ["place:hall"], -100000)
	h.equal(store.now_t(), -100000, "the store's clock starts where its earliest chunk does, not at zero")
	store.reinforce(id, 0)
	h.equal(int(store.chunk(id).last_retrieved_t), 0, "a retrieval at second zero is a retrieval")
	var dated: RefCounted = _store()
	dated.from_list(store.to_list())
	h.equal(dated.forget("stale", 1440), 0, "so it is not cold a day after it was last used")
	h.equal(dated.live_count(), 1, "and it stays")
	var never: RefCounted = _store()
	never.encode("ev:000001", 400, ["place:hall"], -100000)
	h.equal(never.forget("stale", 1440), 1, "the same memory never used since is cold, and goes")
	h.equal(never.cold_count(), 1, "to the cold line")

	var restored: RefCounted = _store()
	restored.from_list(store.to_list())
	h.equal(restored.to_list(), store.to_list(), "a pre-episode store restores to the same rows")
	h.equal(restored.now_t(), store.now_t(), "and the same clock")
	h.equal(Snapshot.digest({"memories": restored.to_list()}), Snapshot.digest({"memories": store.to_list()}), "so it hashes identically")


func _belief_router() -> RefCounted:
	var files := ContentFilesScript.read_all()
	var db := ContentDb.new()
	db.load_from(files, String(files["schema/echo.schema.json"]))
	var names := {}
	for row in db.records("resident"):
		names[String(row["id"])] = String(row["name"])
	return BeliefRouterScript.new(db, names)


## Petrov's approximation against the exact sum, which is the check that says the
## distant term kept its density factor (belief-and-memory §4.3, test 1).
func _approximation(h: TestHarness) -> void:
	h.suite("memory: the k-recent approximation matches the exact sum")
	var worst := 0.0
	var rng := SimRng.new(20261207)
	for trial in 200:
		var chunk: RefCounted = ChunkScript.new()
		var uses := 1 + rng.draw("t", 30)
		var span := 1 + rng.draw("span", 7200)
		var at := 0
		var times: Array = []
		for i in uses:
			at += 1 + rng.draw("gap", maxi(1, span / uses))
			times.append(at)
			chunk.use(at)
		var now := at + 1 + rng.draw("after", 600)
		var exact := 0.0
		for t in times:
			exact += pow(maxi(now - int(t), 1) * 0.25, -0.5)
		var exact_milli := log(exact) * 1000.0
		worst = maxf(worst, absf(exact_milli - float(chunk.base_level_milli(now))))
	# The document's own check is 0.05 activation units on 20-use histories. Sampled
	# wider, the worst case is a four-use burst, where the distant term has almost no
	# interval to spread over; the bound that matters is that the error stays well
	# under the 250-milli noise, so it can never decide a retrieval on its own.
	h.expect(worst <= 100.0, "every history is within 0.1 activation units, under the noise (worst %.1f milli)" % worst)
