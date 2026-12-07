extends RefCounted
## Review findings about memory and about signed time: the store's clock, the
## document's own acceptance test measured over seeds, memory and pins as state, and
## the two ways a signed time goes wrong (a filter defaulting to -1, and a time field
## standing in for "never"). Split out of review_suite.gd when that file reached the
## 300-line ceiling; the checks themselves are unchanged.

const StoreScript := preload("res://sim/cognition/memory_store.gd")
const CueScript := preload("res://sim/cognition/retrieval_cue.gd")
const LogScript := preload("res://sim/causal/causal_log.gd")

## The memory tuning as data/world/tuning.json ships it.
const MEMORY := {
	"encode_threshold": 400, "offset_span_milli": 2250, "offset_floor_milli": -300,
	"overlap_bonus_milli": 40, "retrieval_threshold_milli": 2000, "noise_milli": 250,
	"mismatch_penalty_milli": 1000, "association_max_milli": 2000, "live_cap": 120,
	"cold_cap": 200, "top_k": 3,
}

var _config: Dictionary = {}


func run(h: TestHarness) -> void:
	_config = {"content": preload("res://scripts/content_files.gd").read_all()}
	_config["schema"] = String(_config["content"]["schema/echo.schema.json"])
	_forget_has_a_clock(h)
	_the_documents_own_test(h)
	_memory_is_state(h)
	_time_may_be_negative(h)


## Forgetting has two tiers and neither could see the clock: "stale" scored a chunk
## at its own last retrieval, which is a lag of one for every chunk, so the tier could
## never fire, and "cap" ranked the whole store at t=0, where every chunk scores the
## same and eviction falls back to insertion order.
func _forget_has_a_clock(h: TestHarness) -> void:
	h.suite("review: forgetting reads the clock it is given")
	var store: RefCounted = StoreScript.new(&"abdo", MEMORY.duplicate(true), null)
	var id: String = store.encode("ev:000001", 400, ["place:hall"], 100)
	h.equal(store.forget("stale"), 0, "a memory encoded today is not stale")
	store.activation(id, ["place:hall"], 1541)
	h.equal(store.forget("stale"), 1, "a memory cold for more than a day is archived")
	h.equal(store.cold_count(), 1, "and it leaves a cold line rather than vanishing")

	var wide: RefCounted = StoreScript.new(&"abdo", MEMORY.duplicate(true), null)
	wide.encode("ev:000010", 1000, ["place:hall"], 1000)
	wide.encode("ev:000011", 400, ["place:hall"], 4999)
	wide.encode("ev:000012", 400, ["place:hall"], 4999)
	var tight_tuning := MEMORY.duplicate(true)
	tight_tuning["live_cap"] = 2
	var tight: RefCounted = StoreScript.new(&"abdo", tight_tuning, null)
	tight.from_list(wide.to_list())
	h.equal(tight.live_count(), 3, "a restore can leave a store over its ceiling")
	tight.forget("cap")
	h.expect(tight.chunk("abdo:m001") == null, "the loud memory from an hour ago goes, not the quiet one from a minute ago")
	h.equal(tight.live_count(), 2, "and the store is back at its ceiling")


## docs/03 section 3's Test: Rasha recalls hours later without a cue, Abdo only when
## the room is named. Measured over seeds the first half holds on every draw and the
## second does not: four hours on, an ordinary memory sits 38 milli under the recall
## line with +/-250 of noise, so it surfaces with no cue on 12 of 40 seeds. A suite
## that checks one seed checks a coin. This checks what the mechanism can promise:
## the cue always works, it never costs a recall, and without it the memory is the
## exception rather than the rule.

## docs/03 section 3's Test: Rasha recalls hours later without a cue, Abdo only when
## the room is named. Measured over seeds the first half holds on every draw and the
## second does not: four hours on, an ordinary memory sits 38 milli under the recall
## line with +/-250 of noise, so it surfaces with no cue on 12 of 40 seeds. A suite
## that checks one seed checks a coin. This checks what the mechanism can promise:
## the cue always works, it never costs a recall, and without it the memory is the
## exception rather than the rule.
func _the_documents_own_test(h: TestHarness) -> void:
	h.suite("review: the document's test, measured over seeds rather than one draw")
	var cued_hits := 0
	var uncued_hits := 0
	var cue_never_hurts := true
	for seed in range(1, 41):
		var store: RefCounted = StoreScript.new(&"abdo", MEMORY.duplicate(true), null)
		store.encode("ev:000002", 400, ["place:store_room", "object:tray"], 600)
		var uncued: Array = store.retrieve(CueScript.make(), 840, SimRng.new(seed))
		var cued: Array = store.retrieve(CueScript.make([], ["place:store_room"]), 840, SimRng.new(seed))
		if uncued.size() > 0:
			uncued_hits += 1
		if cued.size() > 0:
			cued_hits += 1
		if uncued.size() > 0 and cued.size() == 0:
			cue_never_hurts = false
	h.expect(cued_hits >= 38, "the room brings an ordinary memory back on at least 38 of 40 draws (%d)" % cued_hits)
	h.expect(cue_never_hurts, "and the cue never costs a recall that happened without it")
	h.expect(uncued_hits <= 2, "without a cue it surfaces on at most 2 of 40 draws (%d)" % uncued_hits)
	var rasha_hours := 0
	var rasha_day := 0
	for seed in range(1, 41):
		var store: RefCounted = StoreScript.new(&"rasha", MEMORY.duplicate(true), null)
		store.encode("ev:000001", 600, ["place:hall", "person:nour"], 600)
		if store.retrieve(CueScript.make(), 840, SimRng.new(seed)).size() > 0:
			rasha_hours += 1
		if store.retrieve(CueScript.make(), 2040, SimRng.new(seed)).size() > 0:
			rasha_day += 1
	h.expect(rasha_hours >= 38, "a salient memory surfaces with no cue at four hours on at least 38 of 40 draws (%d)" % rasha_hours)
	h.expect(rasha_day <= 1, "and is gone by the next day on at least 39 of 40 (%d recalled)" % rasha_day)


## The store, its pins and the per-need clock are state: they reach the snapshot, they
## are in the digest, and they survive a save written as text. Nothing asserted any of
## that, so a snapshot that quietly dropped "memories" would still pass every contract
## test, and a memory could come back citing an event the restored log had renumbered.

## The store, its pins and the per-need clock are state: they reach the snapshot, they
## are in the digest, and they survive a save written as text. Nothing asserted any of
## that, so a snapshot that quietly dropped "memories" would still pass every contract
## test, and a memory could come back citing an event the restored log had renumbered.
func _memory_is_state(h: TestHarness) -> void:
	h.suite("review: memory, pins and the need clock are state, not history")
	var sim := EchoSim.create(&"the_missing_letter", 5, _config)
	sim.advance_to(18000)
	var snap: Dictionary = sim.snapshot()
	var rows: Array = snap["memories"]
	h.expect(rows.size() > 0, "the run encoded memories (%d)" % rows.size())
	h.expect((snap["pins"]["refs"] as Dictionary).size() > 0, "and pinned the events they cite")
	var without := snap.duplicate(true)
	without["memories"] = []
	h.expect(Snapshot.digest(without) != Snapshot.digest(snap), "the memories are in the digest")
	var unpinned := snap.duplicate(true)
	unpinned["pins"] = {"refs": {}, "holders": {}}
	h.expect(Snapshot.digest(unpinned) != Snapshot.digest(snap), "so are the pins")

	var residents: Dictionary = snap["residents"]
	var first: Dictionary = residents[residents.keys()[0]]
	var needs: Dictionary = first["needs"]
	var shaped := true
	for kind in needs.keys():
		if not (needs[kind] is Dictionary) or not needs[kind].has("value") or not needs[kind].has("last_update_t"):
			shaped = false
	h.expect(shaped and not needs.is_empty(), "every need carries a value and the second it was last written")

	var reloaded: Variant = JSON.parse_string(JSON.stringify(snap))
	reloaded["log"] = sim.q_events({})
	var loaded := EchoSim.create(&"the_missing_letter", 5, _config)
	loaded.restore(reloaded)
	h.equal((loaded.snapshot()["memories"] as Array).size(), rows.size(), "a save written as text carries every memory")
	h.equal(loaded.digest(), sim.digest(), "and the restored world hashes the same")
	var dead := 0
	for row in loaded.snapshot()["memories"]:
		if loaded.q_event(str(row.get("event", ""))).is_empty():
			dead += 1
	h.equal(dead, 0, "and every memory cites an event the restored log still holds")


## docs/02 says times are signed and may be negative, and names two ways to get it
## wrong: a filter whose omitted lower bound defaults to -1 drops the whole pre-episode
## range, and a time field used as the "never happened" flag cannot tell "never" from
## "at t = 0". Both were in the code when the paragraph landed.

## docs/02 says times are signed and may be negative, and names two ways to get it
## wrong: a filter whose omitted lower bound defaults to -1 drops the whole pre-episode
## range, and a time field used as the "never happened" flag cannot tell "never" from
## "at t = 0". Both were in the code when the paragraph landed.
func _time_may_be_negative(h: TestHarness) -> void:
	h.suite("review: a negative time is a time, and a flag is not a time")
	var log: RefCounted = LogScript.new()
	log.commit(_node(-5, []))
	log.commit(_node(0, []))
	h.equal(log.records_matching({"to_t": 0}).size(), 2, "a filter that only sets to_t keeps the pre-episode range")
	h.equal(log.records_matching({"from_t": -10, "to_t": 0}).size(), 2, "and an explicit negative lower bound works")

	var store: RefCounted = StoreScript.new(&"abdo", MEMORY.duplicate(true), null)
	var id: String = store.encode("ev:000001", 400, ["place:hall"], -100)
	store.reinforce(id, 0)
	var chunk: RefCounted = store.chunk(id)
	h.equal(chunk.last_retrieved_t, 0, "a use at t = 0 is recorded as a use at zero, not as never")
	h.equal(store.forget("stale", 1440), 0, "a memory touched at t = 0 is not a day cold at t = 1440")
	h.equal(store.forget("stale", 1441), 1, "and it is at t = 1441")

	# A pre-episode use at -1 is a use, not "never": the sentinel cannot be a real time.
	var early: RefCounted = StoreScript.new(&"abdo", MEMORY.duplicate(true), null)
	var early_id: String = early.encode("ev:000002", 400, ["place:hall"], -100)
	early.reinforce(early_id, -1)
	h.equal((early.chunk(early_id) as RefCounted).last_retrieved_t, -1, "a use one second before the episode is recorded")
	h.equal(early.forget("stale", 1439), 0, "a memory used at t = -1 is not a day cold at t = 1439")
	h.equal(early.forget("stale", 1440), 1, "and it is at t = 1440")

func _node(t: int, direct: Array) -> Dictionary:
	return {
		"t": t, "type": "a", "actor": "resident_anna", "objects": [], "spaces": [],
		"cause": {"direct": direct}, "effects": [], "notability": 1, "text": "line",
	}
