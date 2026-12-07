extends RefCounted
## Independent review findings, each one a check that failed before the fix in the
## same commit. The four properties here are the ones a builder cannot see by
## reading his own code: state that only breaks when a save goes through text,
## a clock read from inside a handler, a cancel that outlives the queue, and a
## cause walk that costs more than the graph it walks.

const ContentFilesScript := preload("res://scripts/content_files.gd")
const LogScript := preload("res://sim/causal/causal_log.gd")
const StoreScript := preload("res://sim/cognition/memory_store.gd")
const CueScript := preload("res://sim/cognition/retrieval_cue.gd")

## The memory tuning as data/world/tuning.json ships it.
const MEMORY := {
	"encode_threshold": 400, "offset_span_milli": 2250, "offset_floor_milli": -300, "overlap_bonus_milli": 40,
	"retrieval_threshold_milli": 2000, "noise_milli": 250, "mismatch_penalty_milli": 1000,
	"association_max_milli": 2000, "live_cap": 120, "cold_cap": 200, "top_k": 3,
}

var _config: Dictionary = {}


func run(h: TestHarness) -> void:
	_config = {"content": ContentFilesScript.read_all()}
	_config["schema"] = String(_config["content"]["schema/echo.schema.json"])
	_save_through_text(h)
	_now_inside_a_handler(h)
	_cancel_survives_a_restore(h)
	_chain_visits_a_node_once(h)
	_snapshot_is_a_copy(h)
	_restore_never_reissues_a_name(h)
	_restore_replaces_the_history(h)
	_digest_ignores_the_head(h)
	_forget_has_a_clock(h)
	_the_documents_own_test(h)
	_memory_is_state(h)


## A save is a file. Every real save goes through JSON text, which hands numbers
## back as doubles, so the restore path is where a float re-enters state and the
## digest stops matching the run it came from (docs/04 invariants 1 and 7).
func _save_through_text(h: TestHarness) -> void:
	h.suite("review: a save that is written as text restores to the same world")
	var sim := EchoSim.create(&"the_missing_letter", 5, _config)
	sim.advance_to(9000)
	var as_text := JSON.stringify(sim.snapshot())
	var reloaded: Variant = JSON.parse_string(as_text)
	# The save layer writes the log beside the snapshot (docs/04 invariant 9), so
	# a real load hands the records back with it.
	reloaded["log"] = sim.q_events({})
	var loaded := EchoSim.create(&"the_missing_letter", 5, _config)
	loaded.restore(reloaded)
	h.expect(not Snapshot.contains_float(loaded.snapshot()), "no float reaches state through a save file")
	h.equal(loaded.digest(), sim.digest(), "a snapshot written as text and read back hashes the same")
	sim.advance_to(50400)
	loaded.advance_to(50400)
	h.equal(loaded.digest(), sim.digest(), "and both continue to the same end state")
	h.equal(loaded.q_events({}).size(), sim.q_events({}).size(), "with the same events behind them")


## now() is what every handler stamps an event with and schedules a reaction off.
## If it reports the second before the one being processed, an event is dated
## early and a reaction queued "one second later" lands in the past.
func _now_inside_a_handler(h: TestHarness) -> void:
	h.suite("review: the clock reads the second it is processing")
	var clock: RefCounted = Clock.new(500)
	var seen: Array = []
	clock.set_dispatcher(func(item):
		seen.append([int(item["t"]), clock.now()])
		return {"events": [], "notability": 0})
	clock.schedule(100, 1, 1, {"kind": "a"})
	clock.schedule(200, 1, 1, {"kind": "b"})
	clock.advance_to(300)
	h.equal(seen, [[100, 100], [200, 200]], "a handler sees now() equal to the item's own second")


## A cancelled item must not be resurrected by a save taken between the cancel
## and the second it would have fired.
func _cancel_survives_a_restore(h: TestHarness) -> void:
	h.suite("review: a cancelled item stays cancelled across a restore")
	var clock: RefCounted = Clock.new(500)
	var fired: Array = []
	clock.set_dispatcher(func(item): fired.append(String(item["payload"]["kind"])); return {"events": [], "notability": 0})
	var cancelled: String = clock.schedule(60, 1, 1, {"kind": "cancelled"})
	clock.schedule(120, 1, 1, {"kind": "kept"})
	h.expect(clock.cancel(cancelled), "the item is in the queue and the cancel is accepted")
	var restored: RefCounted = Clock.new(500)
	var fired_after: Array = []
	restored.set_dispatcher(func(item): fired_after.append(String(item["payload"]["kind"])); return {"events": [], "notability": 0})
	restored.restore(clock.now(), 2, clock.queue_items())
	restored.advance_to(200)
	h.equal(fired, [], "the cancelled item never ran in the original clock")
	h.equal(fired_after, ["kept"], "and does not come back after the snapshot is restored")


## One node with two parents is reached twice; the second path must not put it in
## the frontier again, or a converging graph costs a power of two per level.
func _chain_visits_a_node_once(h: TestHarness) -> void:
	h.suite("review: a converging cause graph costs its nodes, not its paths")
	var log: RefCounted = LogScript.new()
	var root: String = log.commit(_node(0, []))
	var level: Array = [root]
	var depth := 18
	for d in depth:
		var parents: Array = []
		for parent in level:
			parents.append({"event": String(parent), "kind": "trigger"})
		var next: Array = []
		for k in 2:
			next.append(log.commit(_node(d, parents)))
		level = next
	var started := Time.get_ticks_usec()
	var graph: Dictionary = log.chain(root, "forward", depth)
	var walk := Time.get_ticks_usec() - started
	h.equal(graph["nodes"].size(), 1 + (depth - 1) * 2, "every node in the graph is in the answer")
	h.equal(graph["edges"].size(), 2 + (depth - 1) * 4, "and every edge")
	h.expect(walk < 500000, "the walk costs microseconds, not a power of two per level (%d us)" % walk)


## docs/04 invariant 9: every part of a snapshot is a deep copy, so a caller
## that edits one cannot change the simulation through it.
func _snapshot_is_a_copy(h: TestHarness) -> void:
	h.suite("review: a snapshot cannot be used to write into the simulation")
	var clock: RefCounted = Clock.new(500)
	clock.set_dispatcher(func(item): return {"events": [], "notability": 0})
	clock.schedule(60, 1, 1, {"kind": "a"})
	var items: Array = clock.queue_items()
	items[0]["t"] = 999
	items[0]["payload"]["kind"] = "tampered"
	var live: Array = clock.queue_items()
	h.equal(int(live[0]["t"]), 60, "editing a queue item in the copy leaves the queued second alone")
	h.equal(String(live[0]["payload"]["kind"]), "a", "and leaves its payload alone")


## An id is a name: a restore must never hand out one that is already in use.
func _restore_never_reissues_a_name(h: TestHarness) -> void:
	h.suite("review: a restore never reissues an event id")
	var log: RefCounted = LogScript.new()
	for i in 3:
		log.commit(_node(i, []))
	var restored: RefCounted = LogScript.new()
	restored.load(log.to_records())
	restored.set_next_event_id(1)
	var issued: String = restored.commit(_node(9, []))
	h.equal(issued, "ev:000004", "the counter stays ahead of every name already in the log")
	var ids: Array = []
	for record in restored.all_records():
		ids.append(String(record["id"]))
	var unique := {}
	for id in ids:
		unique[id] = true
	h.equal(unique.size(), ids.size(), "no two records share an id after a low restore")


## docs/04 invariant 8, and the one line of snapshot.gd that makes it true: the
## head is history, so it must not reach the hash. The check that used to guard
## this erased "log" from the snapshot; the log left the snapshot and the check
## left with it, so log_head was unguarded.
func _digest_ignores_the_head(h: TestHarness) -> void:
	h.suite("review: the digest ignores log_head")
	var sim := EchoSim.create(&"the_missing_letter", 5, _config)
	sim.advance_to(18000)
	var snap: Dictionary = sim.snapshot()
	h.equal(Snapshot.digest(snap), sim.digest(), "a snapshot hashes to the simulation's own digest")
	snap["log_head"] = "ev:999999"
	h.equal(Snapshot.digest(snap), sim.digest(), "and a different head hashes the same")


## A load lands in an instance that may already have run. The world is replaced;
## the log has to be too, or the investigation screen shows the run that was
## replaced, under ids that resolve against state that is gone.
func _restore_replaces_the_history(h: TestHarness) -> void:
	h.suite("review: a restore into a used simulation does not keep the old history")
	var sim := EchoSim.create(&"the_missing_letter", 5, _config)
	sim.advance_to(9000)
	var snap: Dictionary = sim.snapshot()
	var at_snapshot := sim.q_events({}).size()
	sim.advance_to(18000)
	var after_running_on := sim.q_events({}).size()
	h.expect(at_snapshot > 0 and after_running_on > at_snapshot, "the run behind the snapshot has events (%d, then %d)" % [at_snapshot, after_running_on])
	sim.restore(snap)
	h.equal(sim.q_events({}).size(), 0, "restoring a snapshot that carries no records leaves no history behind")
	var fresh := EchoSim.create(&"the_missing_letter", 5, _config)
	fresh.restore(snap)
	h.equal(sim.digest(), fresh.digest(), "and the same state, counter included, as a fresh simulation restored from it")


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


func _node(t: int, direct: Array) -> Dictionary:
	return {
		"t": t, "type": "object.moved", "actor": "mariam",
		"cause": {"direct": direct}, "effects": [], "notability": 100,
		"text": "a line that says what happened",
	}
