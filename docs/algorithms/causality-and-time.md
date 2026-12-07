# Causality and Time

## Structural causal models, event graphs and the discrete event engine for Echo Worlds

**Status:** proposal. Interfaces here are proposed, not canonical. The simulation-schema agent owns the canonical data and event interfaces; where this document and theirs disagree, theirs wins and this one gets amended.

**Engine target:** Godot 4.7.2, GDScript, web export first, iOS later from the same project.

**Companions:** `docs/algorithms/utility-ai-goap.md` (how a resident picks an action), `docs/algorithms/belief-and-memory.md` (what a resident knows and remembers), and the schema agent's `docs/` and `data/` folders.

**Maps to `tasks.md`:** M1-03 (event record), M1-04 (knowledge), M1-10 (debug inspector), M2-01 (event queue and tie-break), M2-19 (causal query), M2-20 (bounded causal graph).

**What this document decides.** Five things, in order of how much other work depends on them:

1. The clock and the queue: what a tick is, how events order when they collide, and what stepping modes the player actually gets.
2. The determinism contract: what must be bit-identical for save, replay and explanation to be true rather than plausible.
3. The causal record: what an event stores, what an edge means, and the one rule that keeps the graph honest.
4. The memory budget: how a session that runs for days does not grow a graph that a phone cannot hold.
5. What is stored versus recomputed, given that the whole world is a function of a seed and a ledger.

The GDD is the source of requirements. Section 11 (causality and the event record), section 12 (time and simulation), section 22.3 and 22.4 (architecture, save and determinism), section 29 (first playable acceptance) and Appendix B (never add complexity that produces no player-visible decision, consequence, mystery or story) are binding. Section numbers below refer to the GDD.

---

## 1. Two different things are both called "event graph"

The GDD asks for "structural causal models with event graphs" (the architecture Ali named) and separately for an "event graph" nowhere, but the phrase carries two established meanings that must not be merged:

**Schruben's event graph** (Schruben 1983, *Simulation modeling with event graphs*, CACM 26:11) is a *modeling* notation. Nodes are event types, edges are "this event schedules that event", and the graph is authored before the world runs. It is static. It says what *can* follow what.

**The causal graph of the structural-model tradition** (Pearl 1995, *Causal diagrams for empirical research*, Biometrika 82:4; Pearl 2009, *Causality*) is a graph over *variables*, with structural equations, used to define interventions and counterfactuals. It is the thing that lets you say "this happened *because of* that" rather than "this happened *after* that".

Echo needs both, and confusing them is how simulation games end up with a log of "related events" instead of a causal chain. So this document keeps them apart by name:

- **The event network**: authored, static, one node per event *type*, edges are scheduling relationships. Lives in content, per episode. Schruben's object. It is the designer's contract with the engine and it is also the engine's upper bound on what can cause what.
- **The causal record**: runtime, one node per event *occurrence*, edges are provenance. Pearl's object, instantiated.

The relationship between them is the load-bearing structural fact of this whole design:

> The causal record is a *walk through* the event network. An edge from occurrence A to occurrence B exists only if (a) the event network has an edge from A's type to B's type, and (b) B's mechanism actually read A's output.

Clause (a) is a content check you can run in CI. Clause (b) is the honesty rule, and section 3.2 is entirely about it. Together they mean a designer can read the event network and know the shape of every explanation the game is capable of producing, before a single frame runs. That is the debug tool GDD §23 asks for, and it is also the only practical way to keep a causal graph from turning into a hairball.

---

## 2. The time engine

### 2.1 The clock

Time is **discrete and integral**: one tick is one simulated second, stored as `int`. Day 1, 00:00:00 is tick 0. A day is 86,400 ticks.

Why integer seconds and not floats:

- Floats accumulate drift. `t += 0.016` twice does not land on the same tick on two devices, and two events that should coincide end up ordered by a 1e-16 difference. Every deterministic simulation that has shipped at scale uses an integer time index as the sort key and floats only for values (Gaffer On Games, *Floating Point Determinism*; Bettner and Terrano 2001, *1500 Archers on a 28.8*, on lockstep RTS).
- Integer ticks make save files exact and diffs readable.
- Seconds are fine enough for social simulation (nobody needs to act at 09:00:00.25) and coarse enough that authoring stays human. Content authors write minutes; the content compiler multiplies by 60.

**Stepping is event-driven, not tick-driven.** The loop jumps to the next scheduled event and never iterates empty seconds. A quiet night costs zero work. A busy Tuesday morning costs the events that actually happen. The tick is the *unit of time*, not the *unit of work*.

A fixed-tick loop over a sim-day is 86,400 iterations; event scheduling over the same day is roughly 3,000. On a phone that difference is the difference between a simulation and a battery complaint.

**Continuous quantities are never event streams.** A resident walking from the hall to the shop is two events (`depart`, `arrive`) carrying `{from, to, t_start, t_end}`. Position at any time is a pure function of that record. Do not emit a position event per tick; that is the single fastest way to make the log unbounded. The renderer samples the function at frame rate and interpolates.

### 2.2 The queue and the ordering key

The queue is a binary min-heap. The sort key is a **four-part total order**:

```
(t, phase, priority, seq)
```

1. `t`: absolute tick, `int`.
2. `phase`: coarse stage within the tick (see 2.3), small enum, 0..3.
3. `priority`: per event type, authored, 0..100. Reserved bands, documented in the event network.
4. `seq`: a strictly increasing insertion counter. This is what makes the order total, and it is the only reason ties are never arbitrary.

The fourth key is not decoration. Ordering on time alone, or on a key whose comparison is not total, lets ties resolve by whatever the container happened to do, and then the run cannot reproduce itself. Every serious DES library carries a unique id as the final tie-break for exactly this reason (for example pydsol's `EventListHeap`, keyed `(time, -priority, id)`).

Ordering rules for content:

- If the order of two events at the same tick **matters to the outcome**, they must have different priorities and that difference must be deliberate, documented, and justified by fiction ("she sees the tray before he does, because she is standing at it").
- If the order **does not matter**, the simulation must produce the same result in either order. Do not rely on priority to paper over a race. Section 12 has a permutation test for this.

```gdscript
# res://sim/clock/sim_queue.gd
class_name SimQueue
extends RefCounted

enum Phase { PERCEIVE = 0, DECIDE = 1, ACT = 2, CONSEQUENCE = 3 }

# Structure-of-arrays heap. Index i in the heap refers to slot i in every array.
var _t: PackedInt64Array = PackedInt64Array()
var _phase: PackedInt32Array = PackedInt32Array()
var _pri: PackedInt32Array = PackedInt32Array()
var _seq: PackedInt64Array = PackedInt64Array()
var _payload: Array[SimEvent] = []
var _size: int = 0
var _next_seq: int = 0

func push(ev: SimEvent, t: int, phase: int, pri: int) -> void:
	_t.resize(_size + 1); _phase.resize(_size + 1)
	_pri.resize(_size + 1); _seq.resize(_size + 1)
	_t[_size] = t; _phase[_size] = phase
	_pri[_size] = pri; _seq[_size] = _next_seq
	_next_seq += 1
	_payload.resize(_size + 1)
	_payload[_size] = ev
	_size += 1
	_sift_up(_size - 1)

func peek_t() -> int:
	return _t[0] if _size > 0 else -1

func pop() -> SimEvent:
	var top: SimEvent = _payload[0]
	_size -= 1
	if _size > 0:
		_move(_size, 0)
		_sift_down(0)
	_payload.resize(_size)
	return top

func _less(a: int, b: int) -> bool:
	if _t[a] != _t[b]: return _t[a] < _t[b]
	if _phase[a] != _phase[b]: return _phase[a] < _phase[b]
	if _pri[a] != _pri[b]: return _pri[a] < _pri[b]
	return _seq[a] < _seq[b]

func _move(src: int, dst: int) -> void:
	_t[dst] = _t[src]; _phase[dst] = _phase[src]
	_pri[dst] = _pri[src]; _seq[dst] = _seq[src]
	_payload[dst] = _payload[src]

func _sift_up(i: int) -> void:
	while i > 0:
		var p: int = (i - 1) >> 1
		if not _less(i, p): break
		_swap(i, p); i = p

func _sift_down(i: int) -> void:
	while true:
		var l: int = i * 2 + 1
		var r: int = l + 1
		var m: int = i
		if l < _size and _less(l, m): m = l
		if r < _size and _less(r, m): m = r
		if m == i: break
		_swap(i, m); i = m

func _swap(a: int, b: int) -> void:
	var ti: int = _t[a]; _t[a] = _t[b]; _t[b] = ti
	var tp: int = _phase[a]; _phase[a] = _phase[b]; _phase[b] = tp
	var tr: int = _pri[a]; _pri[a] = _pri[b]; _pri[b] = tr
	var ts: int = _seq[a]; _seq[a] = _seq[b]; _seq[b] = ts
	var te: SimEvent = _payload[a]; _payload[a] = _payload[b]; _payload[b] = te
```

**Serialization of the queue is by `seq` order, not by heap layout.** Write every pending entry out in ascending `seq`, then on load `push` them back in that same order. The heap array layout is an implementation detail and must never be persisted, or a change to the sift functions silently invalidates every existing save.

### 2.3 Phases and the settle pass

Within one tick, events run in four phases. This is the three-phase worldview of DES practice (Pidd; Pidd's three phases are A: advance time, B: unconditional bound activities, C: conditional activities scanned until quiescent) adapted to a social simulation where the interesting collision is "several people reacting at once".

| Phase | Name | What runs | Why it is separate |
|---|---|---|---|
| 0 | PERCEIVE | Belief updates caused by events already committed this tick | Everyone perceives the same tick's outcomes before anyone decides on them, so a resident cannot act on something they have not yet seen |
| 1 | DECIDE | Utility scoring and GOAP planning | Decisions read a consistent perceived world |
| 2 | ACT | Actions execute, world state mutates, events commit | The only phase allowed to write world state |
| 3 | CONSEQUENCE | Reactions, follow-up scheduling, expectation deadlines | Lets one tick settle without immediately re-entering decision-making |

After the tick's queue drains, the engine runs a **settle pass**: conditional rules that fire while their condition holds (Pidd's C phase). This is where "the shop closes early, so the queue outside disperses" resolves without scheduling a cascade by hand.

The settle pass needs a hard iteration cap. Cyclic rules ("A makes B angry, B's anger makes A defensive, A's defensiveness makes B angrier") are a real and desirable content pattern, and without a cap they hang the phone.

```gdscript
const SETTLE_MAX_ITER := 32

func _settle(t: int) -> void:
	for i in SETTLE_MAX_ITER:
		var fired: int = _run_conditional_rules(t)
		if fired == 0:
			return
		if _event_budget_exhausted():
			return
	# Quiescence not reached. Do not spin: log it, then force quiescence for this tick.
	_causal.warn_unsettled(t)
	_force_quiesce(t)
```

`warn_unsettled` writes a diagnostic event with `notability = 255`. In development this is a bug signal. In release it is a safety valve. Either way it must be visible, because a silently truncated settle pass is exactly the kind of nondeterminism that only shows up on a tester's device.

### 2.4 The step API, which is the player's five time controls

GDD §12 asks for pause, advance one step, advance to the next notable event, run faster, and review a recent window. Those are five different loops over the same engine.

```gdscript
# res://sim/clock/sim.gd
class_name Sim
extends RefCounted

signal event_committed(id: int)
signal tick_advanced(t: int)

var tick: int = 0
var _q: SimQueue = SimQueue.new()
var _causal: CausalLog = CausalLog.new()
var _rng: SimRng = SimRng.new()
var _budget: int = 0

## Pause is a flag on the sim, not on the scene tree. The presentation layer
## keeps animating while the sim is paused; the sim never reads Engine.time_scale.
var paused: bool = false

## Advance exactly one event. Returns the tick reached, or -1 if the queue is empty.
func step_event() -> int:
	if paused: return tick
	if _q.is_empty(): return -1
	var ev: SimEvent = _q.pop()
	tick = ev.t
	_execute(ev)
	return tick

## Advance until the current tick's queue and settle pass are both done.
func step_tick() -> int:
	if paused: return tick
	if _q.is_empty(): return -1
	var target: int = _q.peek_t()
	while not _q.is_empty() and _q.peek_t() == target:
		_execute(_q.pop())
	_settle(target)
	tick = target
	tick_advanced.emit(tick)
	return tick

## Advance to the next event whose notability crosses the player's threshold.
## This is GDD §12's "advance to the next notable event", and it is the control
## the player will use most, so its definition must be authored, not guessed.
func advance_to_notable(threshold: int = 115) -> int:
	while not _q.is_empty():
		var ev: SimEvent = _q.pop()
		tick = ev.t
		_execute(ev)
		if _causal.notability_of(ev.id) >= threshold:
			_settle(ev.t)
			tick_advanced.emit(tick)
			return tick
	return -1

## Fast-forward. Budgeted in EVENTS, never in wall-clock.
func advance_events(max_events: int) -> int:
	var n: int = 0
	while n < max_events and not _q.is_empty():
		step_tick()
		n += _last_tick_events
	return tick
```

The budget rule in `advance_events` is worth stating on its own because it is the most common way a deterministic sim stops being deterministic:

> **Truncate by event count, never by wall-clock.** Use wall-clock only to decide how many frames to spread the work across. If you cut a fast-forward because 8 ms elapsed, the resulting state depends on the device, and then the save file is device-dependent and the explanation system is lying.

The frame loop therefore does:

```gdscript
func _process(_delta: float) -> void:
	if sim.paused or not playing: return
	var started: int = Time.get_ticks_usec()
	# Deterministic slice: a fixed number of events per frame.
	sim.advance_events(EVENTS_PER_FRAME)   # 400
	var spent: int = Time.get_ticks_usec() - started
	# Wall-clock only tunes presentation: drop the playback rate if we are behind.
	if spent > FRAME_BUDGET_US:             # 6000
		_playback_rate = maxf(_playback_rate * 0.5, 0.25)
```

`EVENTS_PER_FRAME` is a constant. It is the same on an iPhone 11 and an iPhone 15. The faster phone simply finishes a sim-day sooner in real time, which is what "faster simulation speed" means to a player anyway.

**Review a recent window** (GDD §12) is not a rewind of live state. It is a replay from the nearest checkpoint at or before the window start, rendered read-only. Section 6.

### 2.5 The determinism contract

Everything above is in service of one sentence:

> A world state is a pure function of `(content_version, world_seed, intervention_ledger)`.

If that holds, four expensive problems collapse into one cheap one:

- Saves can be a state snapshot plus a checkpoint, and can be verified by replay.
- Bug reports are a seed and a ledger, not a screen recording.
- Counterfactual explanation is free: re-run with one ledger entry removed (section 4.4).
- "Different outcomes" becomes testable: same seed, different ledger, compare the beat sequences.

The contract has five clauses, and each one is a place where a normal Godot project would quietly break it.

1. **No simulation work outside the step.** The sim never reads `_delta`, `Engine.time_scale`, `Time.get_ticks_usec()`, `randf()`, `randi()`, `Time.get_unix_time_from_system()`, or the scene tree. It is a `RefCounted` advanced by explicit calls. This is also what makes GDD §22.1's "testable without loading the full game scene" true rather than aspirational.
2. **No RNG draws outside an event handler.** Section 2.6.
3. **No iteration over unordered containers where order matters.** Godot's `Dictionary` preserves insertion order, which is better than a hash map but is still a fact about *how the dictionary was built*. Anything that schedules events or resolves collisions iterates over an array sorted by stable id. `Object.get_instance_id()` must never enter a decision.
4. **Load-bearing comparisons are integer or fixed-point.** Section 2.7.
5. **One canonical serialization for the state hash.** Section 2.9.

### 2.6 Randomness

Godot's `RandomNumberGenerator` is PCG32 and exposes both `seed` and `state` as integers, so a generator can be saved and restored exactly. The docs are explicit that `state` should only ever be set to a value that came from `state`, and that `seed` has no avalanche effect, so external seeds should be hashed first. Both facts matter here.

The rule: **named streams, not one global generator.**

```gdscript
# res://sim/clock/sim_rng.gd
class_name SimRng
extends RefCounted

var _world_seed: int = 0
var _streams: Dictionary = {}   # StringName -> RandomNumberGenerator

func configure(world_seed: int) -> void:
	_world_seed = world_seed
	_streams.clear()

## Deterministic stream identity: (world seed, purpose, entity).
## Two residents flipping a coin never consume each other's numbers, so adding a
## new resident cannot change an existing resident's behaviour.
func stream(purpose: StringName, entity_id: int = 0) -> RandomNumberGenerator:
	var key: StringName = StringName("%s:%d" % [purpose, entity_id])
	var rng: RandomNumberGenerator = _streams.get(key)
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.seed = hash("%d|%s|%d" % [_world_seed, purpose, entity_id])
		_streams[key] = rng
	return rng

func save_state() -> Dictionary:
	var out: Dictionary = {"world_seed": _world_seed, "streams": {}}
	for key: StringName in _streams:
		out["streams"][String(key)] = _streams[key].state
	return out

func load_state(d: Dictionary) -> void:
	_world_seed = int(d["world_seed"])
	_streams.clear()
	var raw: Dictionary = d["streams"]
	for key: String in raw:
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = hash("%d|%s|0" % [_world_seed, key])  # seed must be set before state
		rng.state = int(raw[key])
		_streams[StringName(key)] = rng
```

Note the ordering constraint in `load_state`: setting `seed` mutates `state`, so `seed` must be assigned before `state`, which is exactly what the Godot docs warn about.

The presentation layer gets its own stream (`&"fx"`) that is never saved, never replayed, and never read by the sim. Particle jitter must not be able to change the story. Keeping the two generators separate is cheaper than auditing for it later.

### 2.7 Floats

GDScript `float` is 64-bit; `Vector2`/`Vector3` are 32-bit in the standard build. Basic arithmetic on doubles is reproducible across the platforms Echo targets (same engine version, same wasm/arm backends), but transcendental functions (`sin`, `cos`, `exp`, `pow`, `log`) are not guaranteed to be, because they route through platform libm.

The rule follows directly:

- **Anything that gates a discrete outcome is integer or fixed-point.** Needs, relationship values, utility scores, confidence. Store as milli-units (`int`, value × 1000) and compare integers. This is not premature optimization; it is the difference between a save that reproduces and one that almost does.
- **Floats are for display and for weights that get quantized before they matter.** A utility curve can be evaluated in float as long as the final comparison is `int(round(score * 1000))`.
- **Never compare floats for equality in sim code.** `is_equal_approx` is a display helper, not a decision rule.

The web build and the iOS build must agree, because a save made in Safari on the phone should open in the iOS build later. If they ever disagree, the first suspect is a transcendental in a load-bearing path, and the fix is a lookup table or a polynomial with integer coefficients.

### 2.8 Save and load of in-flight state

Two different things are called "save" and conflating them is a bug source:

- **A checkpoint** is an internal engine artifact: full sim state at a tick boundary, used for replay and counterfactual. Frequent, cheap, can be several.
- **A save** is the player's file: one checkpoint plus the ledger plus presentation preferences, written where the player asked.

What a checkpoint must contain, and why each part is easy to forget:

| Part | Why it must be there |
|---|---|
| World state (residents, locations, objects, beliefs, memories, relationships) | The schema agent's data model, serialized canonically |
| The event queue, in `seq` order | Forgetting this resumes a world where nobody has anything scheduled |
| Every RNG stream's `state` and the world seed | Forgetting this resumes a world that diverges on the next coin flip |
| Monotonic counters: `next_event_id`, `next_seq`, `next_entity_id`, `next_trace_id` | Forgetting this causes id collisions on load, which corrupt the causal record silently |
| In-flight activity state: current GOAP plan, plan step index, commitment deadline, remaining duration | A resident mid-errand must resume mid-errand, not restart it |
| Expectation deadlines (pending negative events, section 3.4) | Forgetting these loses every "she was still waiting" thread |
| Causal log: hot ring, tombstones, warm digests, cold beats, and the next-id watermark | Otherwise the investigation screen goes blank on load |
| `content_version` and `schema_version` | Migration, and refusing to load rather than loading wrong |
| State hash | Verification, and a refusal path instead of a plausible lie |

What a checkpoint must **not** contain:

- Derived indices (reverse edges, per-resident event index, per-location index). Rebuild on load. They are cheap and they are the most likely thing to go stale.
- Rendered strings. See section 6.
- Presentation state: camera, animation phase, particle state, audio fades. Saved separately as view preferences. Presentation must never feed back into sim state; the moment it does, replay breaks.

**Save only at quiescent points.** A save must happen at a tick boundary with the queue drained for that tick and no settle pass running. If the player saves mid-fast-forward, finish the current tick, then save. This one rule removes an entire class of bugs (partially applied events, half-open transactions) at the cost of a frame of latency that nobody will notice.

**Format.** A plain `Dictionary` of primitives, `store_var`'d into `FileAccess.open_compressed(..., FileAccess.COMPRESSION_ZSTD)`. Do not persist custom `Resource` objects: loading a resource instantiates scripts, which is both a security surface and a compatibility trap when a class is renamed (GDQuest's save guide makes the same point). `Dictionary` plus primitives plus an explicit `schema_version` is boring, fast, and survives refactors.

```gdscript
const SAVE_SCHEMA_VERSION := 1

func write_checkpoint(path: String) -> Error:
	var payload: Dictionary = {
		"schema_version": SAVE_SCHEMA_VERSION,
		"content_version": Content.VERSION,
		"engine_version": Engine.get_version_info()["string"],
		"tick": tick,
		"world_seed": _rng._world_seed,
		"world": _world.to_dict(),
		"queue": _q.to_dict_seq_order(),
		"rng": _rng.save_state(),
		"counters": _counters(),
		"inflight": _inflight_to_dict(),
		"expectations": _expectations_to_dict(),
		"causal": _causal.to_dict(),
		"state_hash": compute_state_hash(),
	}
	var f: FileAccess = FileAccess.open_compressed(path, FileAccess.WRITE,
			FileAccess.COMPRESSION_ZSTD)
	if f == null: return FileAccess.get_open_error()
	f.store_var(payload)
	f.close()
	return OK
```

**Migration.** `schema_version` is an integer and migrations are a chain of functions `v1_to_v2`, `v2_to_v3`, each with a fixture save checked into `tests/saves/`. A save whose version is newer than the build is refused with a readable message, not loaded optimistically. GDD §22.4 asks for "versioned save data and migration tests"; this is the shape of that.

### 2.9 Headless replay

Replay is the test harness for the whole contract, and it is also a shipped feature (bug reports, counterfactuals, review windows).

```gdscript
# res://tools/replay.gd  (run with: godot --headless --script res://tools/replay.gd -- --seed=7 --ledger=...)
extends SceneTree

func _init() -> void:
	var args: Dictionary = _parse_args(OS.get_cmdline_user_args())
	var sim: Sim = Sim.new()
	sim.boot(int(args["seed"]), Content.load_episode(args.get("episode", "missing_letter")))
	var ledger: Array = Ledger.load(args["ledger"])
	var until: int = int(args.get("until", 86400 * 3))
	sim.run_with_ledger(ledger, until)
	print("tick=%d hash=%s events=%d" % [sim.tick, sim.compute_state_hash(), sim.events_committed])
	quit()
```

The state hash is a SHA-256 over a **canonical serialization**: sorted keys, fixed-point numbers as integers, no dictionaries iterated in insertion order, no presentation state. Godot's `HashingContext` provides SHA-256.

```gdscript
func compute_state_hash() -> String:
	var ctx: HashingContext = HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(_canonical_bytes(_world.to_dict()))
	ctx.update(_canonical_bytes(_counters()))
	ctx.update(_canonical_bytes(_rng.save_state()))
	return ctx.finish().hex_encode()
```

Three uses of replay, in increasing ambition:

1. **Golden test in CI.** `seed + ledger + until` must produce a fixed hash. Run it on Linux headless *and* against the web export, because that is the pair that will disagree first.
2. **Bug reports.** Ship a "copy this world" action that writes `{seed, ledger, content_version, tick, state_hash}` as a short string. That is a complete reproduction, roughly 60 bytes.
3. **Counterfactual.** Replay the same seed and ledger with one entry removed. Section 4.4.

One honest caveat: replay reproduces the *engine*, not the *content*. If a designer edits a weight, the hash changes and every golden test fails. That is correct behavior, so `content_version` must be part of the golden fixture and a content change must be an explicit test update, not a silent pass.
---

## 3. The causal record

GDD §11 asks every meaningful action to produce an event record with: identifier, time and location, actor and target, preconditions, triggering event or decision, character knowledge used, result, consequences created, and confidence. That is a good start and it is one field short of being able to do its job.

### 3.1 The event record

```gdscript
# res://sim/causal/event_record.gd
class_name EventRecord
extends RefCounted

enum Provenance { OBSERVED = 0, INFERRED = 1, INTERPRETED = 2, INTERVENED = 3 }
enum Visibility { PUBLIC = 0, PRIVATE = 1, HIDDEN = 2 }   # who may know it happened

var id: int                 # monotonic, never reused, never renumbered
var t: int                  # tick
var type: StringName        # a node in the authored event network
var actors: PackedInt32Array
var target_kind: int        # NONE | RESIDENT | OBJECT | LOCATION | FACT
var target_id: int
var location: int
var mechanism: StringName   # the rule that fired: "hala.deliver_round@v2"
var inputs: Dictionary      # what the mechanism READ, by name, from where
var outcome: Dictionary     # what CHANGED, by name, to what
var knowledge_used: PackedInt32Array   # belief ids the actor was acting on
var causes: Array[CauseEdge]           # inbound
var notability: int         # 0..255, see 3.7
var provenance: int         # Provenance
var visibility: int         # Visibility
var trace: int              # trace id, 0 if none, see 4.3
var seq: int                # queue insertion order, for replay
```

Three fields are not in the GDD's list and are the ones that make explanation work:

**`mechanism`.** Which rule produced this event, versioned. Without it you cannot answer "why did this happen" at the level of *how*, only *what*. It is also the join key for the debug tool (GDD §23: "why an action was selected", "why an intervention was rejected") and for the content lint that checks every mechanism has a render template.

**`inputs`.** The values the mechanism actually read, each with the id of the event or belief that supplied it. This is the provenance core. Section 3.2.

**`trace`.** Whether the event left physical or informational evidence, and which trace it is. GDD §10 asks each intervention to define "what evidence of the intervention remains" and "whether residents can discover or trace it". A trace is the implementation of that, and it has to be a first-class reference, not a boolean, because a trace can be found by different residents at different times and each finding is its own event.

### 3.2 Edges, and the read rule

```gdscript
class_name CauseEdge
extends RefCounted

enum Kind { DIRECT = 0, ENABLING = 1, CONTRIBUTING = 2, PREVENTING = 3, INTERPRETATION = 4 }
enum Verdict { UNTESTED = 0, NECESSARY = 1, INSUFFICIENT = 2, IRRELEVANT = 3, INCONCLUSIVE = 4 }

var from: int            # event id
var kind: int            # Kind
var weight: int          # 0..1000 fixed point, only meaningful for CONTRIBUTING
var via: StringName      # the input name through which this cause was read
var verdict: int         # Verdict, filled lazily by 3.5
```

**The read rule.** This is the single most important rule in this document, and the thing that separates a causal graph from an activity log:

> An edge `A -> B` exists if and only if B's mechanism read a value that A produced, and the read is recorded at the moment of the read.

Not "A happened before B". Not "A is the same kind of thing as B". Not "A and B share an actor". Read, recorded, at the point of read.

The implementation that makes this enforceable is to make the world state *unreadable* except through a context that records the read:

```gdscript
# res://sim/causal/cause_ctx.gd
class_name CauseCtx
extends RefCounted

var event: EventRecord
var _reader: WorldReader

## The only way a mechanism may read world state. Every read is recorded.
func read_fact(fact_id: int) -> Variant:
	var v: Variant = _reader.get_fact(fact_id)
	var src: int = _reader.fact_source_event(fact_id)
	if src != 0:
		_add_edge(src, CauseEdge.Kind.DIRECT, &"fact:%d" % fact_id)
	event.inputs[&"fact:%d" % fact_id] = v
	return v

## Explicit for values that came from the queue rather than the world:
## "this action happened because that event happened".
func caused_by(other_event_id: int, kind: int = CauseEdge.Kind.DIRECT,
		via: StringName = &"") -> void:
	_add_edge(other_event_id, kind, via)

func _add_edge(src: int, kind: int, via: StringName) -> void:
	# Guard 1: the event network must allow this edge type pair.
	assert(_network.allows(_reader.type_of(src), event.type, kind),
		"event network forbids %s -> %s" % [_reader.type_of(src), event.type])
	# Guard 2: fan-in cap, so no node becomes a hub.
	assert(event.causes.size() < MAX_CAUSES_PER_EVENT, "cause fan-in cap exceeded")
	# Guard 3: no duplicates, keep the strongest kind.
	for e: CauseEdge in event.causes:
		if e.from == src:
			if kind < e.kind: e.kind = kind
			return
	var edge: CauseEdge = CauseEdge.new()
	edge.from = src; edge.kind = kind; edge.via = via
	event.causes.append(edge)
```

Two guards, two different jobs. Guard 1 is a **content** check: the authored event network says what may cause what, so a mechanism that starts depending on something new fails loudly in CI instead of quietly widening the graph. Guard 2 is a **shape** check: `MAX_CAUSES_PER_EVENT` (8) is a hard ceiling on fan-in. A node with forty parents is not an explanation, it is a shrug, and the fan-in cap forces the designer to name the two or three that matter.

`WorldReader.fact_source_event` is the other half. Every mutable fact in the world carries the id of the event that last wrote it. That is one `int` per fact and it turns "where did this value come from" into a pointer dereference. Facts written at content-load time carry `0`, meaning "this is authored, not caused", which is honest.

Consequence: **you cannot build this graph after the fact.** Retrofitting provenance onto a simulation that already mutates state directly means auditing every write, and in practice nobody finishes that audit. The read rule has to be in from the first mechanism, which is why it belongs in the architecture doc and not in a later refactor.

### 3.3 Four epistemic levels, not two

GDD §11 names direct cause, contributing factor, character interpretation and player inference, then says "do not present uncertain interpretations as objective truth". That is four things, and a single event record cannot hold all four. The record keeps them apart by construction:

| Level | What it is | Where it lives | Who can see it |
|---|---|---|---|
| **World fact** | What actually happened | `EventRecord` with `provenance = OBSERVED` | Nobody until discovered; the engine always |
| **Resident belief** | What a resident thinks happened, and how sure | An `interpretation_formed` event whose `causes` include the evidence it read, with `kind = INTERPRETATION` | That resident; the player only if they have learned the resident's state |
| **Player knowledge** | What the Listener has observed or been shown | A knowledge mask over event ids, plus per-fact `known` flags | The player |
| **Player inference** | What the player concludes | Never stored. It is the player's, not the game's | The player |

The move that makes this work is that **an interpretation is itself an event**. When Mariam decides Yassin is avoiding her, that is a real occurrence in the world with a real cause (she waited, the letter did not come, her prior resentment), and it gets an id like any other. Then:

- The investigation view can draw the true chain and the believed chain as two branches of the same graph, which is the game's core pleasure.
- GDD §15.3's "separating confirmed facts from assumptions" becomes a filter, not a feature: hide `provenance = INTERPRETED` nodes the player has not learned about, and label the rest.
- A wrong belief is traceable to the evidence that produced it, which is exactly what the belief-and-memory doc asks for (see section 7).
- GDD §18's "characters cannot mention facts they have not learned" becomes checkable: dialogue assembly reads `knowledge_used`, and the lint fails if a line's required facts are not in the speaker's belief set.

The mask is a single `PackedByteArray` over the hot ring plus a `Dictionary` of older ids, because it is small and it is queried constantly by the UI.

### 3.4 Negative events: absences cause things

The GDD's own example chain (§11) is mostly caused by things that did *not* happen:

> 2. A resident does not receive a document before leaving home.

An event log that only records what happened cannot explain that. This is not a small gap; in a story about a missing letter, most of the causality is absence.

The structural-model answer is that an absence is a *variable taking a value*, not a hole. So the engine emits **negative events**: when an expectation with a deadline is not satisfied by its deadline, the engine commits `expectation_failed` at the deadline tick, carrying what was expected, by when, and what was actually observed instead.

```gdscript
class_name Expectation
extends RefCounted

var id: int
var who: int              # resident id, or LISTENER
var what: StringName      # &"letter_arrives", &"tarek_replies", &"shop_opens"
var subject: int          # object/event/fact id the expectation is about
var by_tick: int          # deadline
var on_met: StringName    # event type to emit if satisfied first
var confidence: int       # 0..1000, how sure the resident was it would happen
```

Rules:

- Every expectation is cancelled by a satisfying event (and cancellation is not itself an event; it is a queue removal, recorded as a field on the satisfying event).
- When the deadline arrives unsatisfied, `expectation_failed` commits with a DIRECT cause edge to the event that created the expectation, and its `outcome` names the absence.
- Expectations are part of the checkpoint (section 2.8). Losing them loses every "she was still waiting" thread in the world.
- `expectation_failed` is the highest-value event type in the game for readability, because it is the moment a person gives up, and giving up is what players find legible.

The same applies to `prevented`: when a mechanism's precondition fails *because a specific event happened* (the hall was locked, so the volunteer could not collect the post), record a `PREVENTING` edge from the locking event to the non-action. Prevention is a cause. Players understand "it didn't happen because the door was locked" immediately, and without a node there is nothing to show them.

### 3.5 What "cause" means: structure now, verdict later

There is a real philosophical trap here and it is worth naming, because a shipped game that gets it wrong feels arbitrary exactly where it most needs to feel fair.

Halpern and Pearl (2005, Part I) define an actual cause with structural equations and counterfactuals: roughly, X is a cause of Y if, in the actual context, setting X to a different value (holding the rest of the model fixed) makes Y not happen, and there is a suitable contingency where this holds. Their key point is that ancestry in a causal graph is not the same as causation. A node can be an ancestor of Y and not be a cause of it, because the world had another route to the same outcome.

Echo can do better than most games here, because it is deterministic and cheap to re-run. So the design splits the work in two tiers:

**Tier A, always on, cheap: structure.** The edges from section 3.2, built at commit time from recorded reads. This is why-provenance in the sense of Green, Karvounarakis and Tannen (2007, *Provenance semirings*): it records *which inputs* produced an output and *through which operation*. It is exact about mechanism and silent about necessity.

**Tier B, on demand, expensive: verdict.** When the player opens an event and asks why, the engine tests the candidate causes by replay. For candidate cause A of effect E:

1. Find the latest checkpoint at or before `A.t`.
2. Replay from it with A suppressed (or, more precisely, with A's mechanism input overridden to a neutral value), same seed, same ledger.
3. Did E still occur with the same outcome signature?
   - No, and E does not occur at all: A is `NECESSARY`.
   - No, but E occurs later or differently: A is `NECESSARY` with a note ("it would have happened at 13:20 anyway").
   - Yes: A is `INSUFFICIENT` alone. Try the pair with the next candidate; if the pair removes E, report the pair.
   - E occurs identically: A is `IRRELEVANT`, and it must not be shown as a cause even though there is an edge.

Two things follow, and both are product decisions with a technical basis:

- **The edge set and the cause set are different.** An edge says "this value was read". A cause says "remove it and the outcome changes". The UI must show causes; the debug tool shows edges. Conflating them is how games end up telling the player that something irrelevant was the reason.
- **Single-cause explanations are usually wrong.** The honest unit is a *minimal sufficient set*: often two or three things had to be true together (the letter was delayed **and** Mariel had already changed her plans). GDD §26 asks whether testers can "identify which event caused the outcome"; the answer the game should support is "these two, together".

Cost and safety:

```gdscript
const CF_BUDGET_PER_QUERY := 6
const CF_MAX_SPAN_EVENTS := 4000

func but_for(effect_id: int, cause_id: int) -> int:
	# Refuse to explain rather than invent: the actual run must reproduce first.
	if not _replay_matches_to(effect_id):
		return CauseEdge.Verdict.INCONCLUSIVE
	var cp: Checkpoint = _checkpoints.nearest_at_or_before(_causal.t_of(cause_id))
	if cp == null or _span_events(cp.tick, effect_id) > CF_MAX_SPAN_EVENTS:
		return CauseEdge.Verdict.INCONCLUSIVE
	var alt: Sim = Sim.from_checkpoint(cp)
	alt._suppress_event(cause_id)
	alt.run_until(_causal.t_of(effect_id) + CF_GRACE_TICKS)   # 3600
	return _compare_outcome(alt, effect_id)
```

`_replay_matches_to` is the important line. If the engine cannot reproduce the actual world, it returns `INCONCLUSIVE` and the UI says "this happened, and I cannot fully account for it" rather than confidently attributing it. A game that admits uncertainty at the one moment it cannot verify is more trustworthy than one that always has an answer, and it is also the only way to catch determinism bugs before a player does.

Verdicts are cached per session keyed by `(effect_id, cause_id, content_version)` and never persisted, because they are derived (section 6).

### 3.6 The explanation query

The query the investigation screen runs, and its cost:

```gdscript
class_name Explanation
extends RefCounted

var effect_id: int
var lines: Array[ExplanationLine]     # ordered, deepest first
var root_intervention: int           # 0 if the chain has no player cause
var truncated: bool                  # true if a tombstone ended the walk

class ExplanationLine:
	var event_id: int
	var depth: int
	var kind: int                    # CauseEdge.Kind of the edge INTO this node
	var verdict: int                 # filled for depth <= 2 by 3.5
	var text_key: StringName         # render template, NOT a rendered string
	var args: Dictionary             # ids and values the template needs
```

The walk:

1. Start at the effect. BFS backwards over `causes`, ordering candidates by kind (DIRECT before ENABLING before CONTRIBUTING), then by notability, then by id.
2. Stop at depth 4 by default. If a node is a tombstone (section 5.3), stop, mark `truncated`, and use the tombstone's summary line as the final link.
3. If an `INTERVENED` node appears anywhere in the walk, it becomes `root_intervention` and the UI gets to say the sentence the whole game exists for.
4. Run Tier B verdicts for depth 1 and 2 only, in the background, and fill them in when ready.
5. Render: `text_key` plus `args` into a localized string at display time. Never store the string (section 6).

**Why depth 4.** A chain the player can hold in their head is three or four links. Past that, the honest move is to group: "that morning the hall's post went wrong" is one node at depth 4, and the player who wants more taps it and gets a new four. This also bounds the query cost and the UI's scroll. Depth is a parameter (`EXPLAIN_DEPTH_DEFAULT = 4`, `EXPLAIN_DEPTH_MAX = 8`) so it can be tuned against playtest data rather than argued about.

### 3.7 Notability

`notability` is a fixed-point 0..255 score computed at commit and stored, because the player's most-used control ("advance to the next notable event") depends on it and a subjective threshold computed at query time would make the button jumpy.

```
notability =
    clamp(
      3 * rel_delta          # relationship change magnitude, 0..10
    + 2 * goal_relevance     # does it touch an active goal, 0..10
    + 3 * intervention_flag  # is the Listener in the chain, 0 or 1
    + 2 * episode_flag       # is it on an authored critical path, 0..1
    + 1 * novelty            # first of its type today, 0 or 1
    + 1 * witness_count      # how many residents saw it, capped at 3
    , 0, 255)
```

Threshold for "notable" is 115. The weights are a starting point, not a truth; they belong in `data/tuning/notability.json` so a designer can change them without a code review, and the golden replay test will flag the change as a content change, which is correct.

---

## 4. Interventions as causes

GDD §10 gives eight intervention types, four of them in the MVP. The design question this section answers is: how does a thing the *player* did become a cause in a world that is supposed to run on its own?

### 4.1 The ledger

The ledger is the player's entire footprint, and it is the only input the simulation accepts:

```gdscript
class_name LedgerEntry
extends RefCounted

var t: int                # tick the intervention was issued
var type: StringName      # &"move_object", &"delay_message", &"create_meeting", &"plant_clue"
var params: Dictionary    # targets, destination, delay, source, recipient
var issued_seq: int       # order among same-tick interventions
var cost: int             # intervention budget spent, per episode rules
var discoverable: bool    # whether a trace was created
```

The ledger is small (tens of entries per episode), permanent, and never pruned. It is the thing that makes replay, bug reports, save files and counterfactual explanation all work. Everything else about the world is derived from it plus the seed.

### 4.2 Interventions are ordinary events with an extraordinary actor

An intervention is committed to the queue like anything else, with `actor = LISTENER` (a reserved id, `-1`), `provenance = INTERVENED`, and `visibility = HIDDEN` from residents.

What it may **not** do is reach into the world and set a value. "Move the letter to Mariam's building" does not set `letter.location`. It commits `object_moved` at tick t, with a cause edge to the ledger entry. From that point the letter is where the player put it, and the consequences are ordinary: whoever next looks at the shelf finds nothing, and their mechanism records an `ENABLING` edge from the move.

This matters for three reasons:

1. **The chain stays honest.** The player's action is a node in the graph, not a magic reset of state. Every downstream consequence traces back through ordinary mechanisms, so the explanation reads like a story rather than like a changelog.
2. **Interventions can fail.** If the hall is locked, `object_moved` fails its precondition and the player gets a rejection event with a reason (GDD §23's "why an intervention was rejected"). A world where the player's actions always succeed is a world with no texture.
3. **Interventions are counterfactually testable.** Because they are events with ids, section 3.5's but-for test applies to them exactly as it applies to a resident's decision. That is what makes the attribution in 4.4 possible.

The one exception worth allowing: **episode-scoped setup**. The authored initial state is not an intervention, it is content. Keep it in `data/`, not in the ledger, or the ledger stops being a record of the player.

### 4.3 Traces

GDD §10 asks each intervention to define what evidence remains and whether residents can trace it. That is not a flag, it is a small simulation.

A **trace** is a perceivable fact created by the intervention, with a difficulty and a discoverability class:

```gdscript
class_name Trace
extends RefCounted

enum Kind { PHYSICAL = 0, INFORMATIONAL = 1, ABSENCE = 2 }

var id: int
var kind: int
var subject: int          # object/place/fact
var location: int
var created_by: int       # intervention event id
var perceived_by: PackedInt32Array   # residents who have found it
var difficulty: int       # 0..1000, against a resident's attention and suspicion
var reads_as: StringName  # what a resident concludes when they find it: a template key
```

- **Physical**: the letter is not where it should be, the tray was touched. Found by looking.
- **Informational**: the note arrived late, with a smudge. Found by reading.
- **Absence**: the shop is shut when it should be open. This is the hardest and the best, and it is why traces are their own type rather than a field on an event. An absence is only a trace to someone who expected otherwise, so `ABSENCE` traces are attached to expectations (section 3.4) and become perceivable only to residents holding that expectation.

Discovery is a normal mechanism: a resident in the location runs `perceive`, which reads traces against their attention and suspicion, and on success commits `trace_found` with an `ENABLING` edge to the trace's `created_by`. The resident then forms an interpretation, which is an event (section 3.3), which may name the Listener or may name the wrong person. A resident who names the Listener is a story beat, not an error.

`reads_as` is a template key, so the same physical trace can read differently to different residents: the same moved tray is "carelessness" to Hala and "someone has been here" to Fathy, because their suspicion differs. That difference is the point.

### 4.4 Attribution: when the game may say "because of you"

The game's promise is "change one small thing, discover how far its consequences travel" (GDD §1). That promise is only honest if the game can tell the difference between "your change caused this" and "this was going to happen anyway", and it can, because section 3.5 gives it a but-for test.

The three verdicts, and the copy each one licenses:

| Verdict | Meaning | What the UI may say |
|---|---|---|
| `NECESSARY` | Remove the intervention and the outcome does not occur | "This happened because of what you changed at 08:05." |
| `INSUFFICIENT` alone, but part of a minimal sufficient set | The outcome needed your change and something else | "This happened because you delayed the post, and because Mariam had already changed her plans." |
| `IRRELEVANT` | The outcome happens without the intervention | "This would have happened anyway." (and then the game says *why* it happened, from the world's own causes) |

That third row is the one most games get wrong, by claiming credit for everything. Showing it is a deliberate act of honesty and it pays off directly in GDD §26's target that "players describe at least one unexpected outcome as fair in retrospect". A player who is told "this was not you, here is what it actually was" learns the world. A player who is told everything is their fault learns nothing and eventually stops believing the game.

Practical constraint: verdicts are computed lazily and off the critical path. On a phone, run them when the player opens a beat, show a brief "tracing" state, and cache. Compute the episode's key beats at episode end, when there is time.
---

## 5. Keeping the causal graph bounded

GDD §22.5 says "no unbounded growth in event history; archive or summarize old low-value events" and GDD §22.4 says to save "causality/event records". Those two requirements are in direct tension, and the resolution is not to save the log. It is to save the *ledger*, keep a *tiered* log, and treat the rest as derived (section 6).

### 5.1 Where the growth comes from

The dangerous growth is not residents' decisions. It is perception.

A naive implementation makes "A saw B" an event. With seven residents and a shared hall, that is quadratic, and worse on a busy morning. It also produces a graph where every node has dozens of parents, which is unreadable as well as unaffordable.

The rule that fixes it:

> **Record belief changes, not observations.** A resident perceiving an event updates a belief. That update is recorded as a field on the belief (`last_observed_event`), not as its own node. An event is committed only when the belief *changes enough to matter*: it crosses a confidence threshold, flips a decision, or contradicts an existing belief.

A resident who sees Hala walk past and thinks nothing of it produces zero events. A resident who sees Hala walk past *without the post* and revises her expectation produces one, and it is interesting.

With that rule, the volume for a seven-resident neighborhood is roughly:

| Source | Per sim-day |
|---|---|
| Decisions and actions (7 residents, ~1 decision per 10 waking minutes) | 650 to 800 |
| Consequences, state changes, expectations failed | 900 to 1,400 |
| Belief revisions that crossed a threshold | 400 to 700 |
| Interpretations, relationship changes, traces found | 200 to 400 |
| Authored beats and episode machinery | 50 to 150 |
| **Total** | **2,200 to 3,500** |

An episode is two to five sim-days. So one episode is 10,000 to 17,000 nodes, which is why the hot ring is sized at 20,000: a full episode fits, and pruning only starts to matter for observation mode or a long-running save.

### 5.2 Tiering

| Tier | Contents | Size | Lifetime | Why |
|---|---|---|---|---|
| **0 Ledger** | Interventions, episode beats, seed, content version | < 200 entries, < 20 KB | Forever | The only input; everything else is derived from it |
| **1 Hot ring** | Every event, full fidelity, struct-of-arrays | 20,000 nodes, ~1.4 MB | Rolling, ~6 sim-days | The live explanation window and the debug view |
| **2 Warm digests** | Per resident per sim-day: what happened to *them*, what they concluded, what they now believe | ~600 B per resident-day, ~4 KB per sim-day | Until the episode ends | This is the substrate the ACT-R memory system reads; it is what makes "she remembers being embarrassed" possible after the raw event is gone |
| **3 Cold beats** | The episode's notable events, full record, pinned | 40 to 120 per episode | Forever | The investigation timeline and the player's memory of the story |
| **Tombstones** | A 48-byte stub for any evicted node that something still references | ~200 to 800 per episode | Forever | Keeps old edges resolvable to a readable line |

Tier 1 is stored as parallel packed arrays, not as an array of `Dictionary`. This is a Godot-specific decision with a large payoff: a `Dictionary` per event costs on the order of 100 to 300 bytes of overhead before its contents, so 20,000 rich records is 6 to 10 MB, which is a real problem on an older iPhone with the browser tab also open. The same 20,000 records in struct-of-arrays is about 70 bytes each:

```gdscript
# res://sim/causal/causal_log.gd
class_name CausalLog
extends RefCounted

const HOT_CAP := 20_000

# Struct of arrays. ~70 bytes/node including edges.
var _id: PackedInt64Array = PackedInt64Array()
var _t: PackedInt64Array = PackedInt64Array()
var _type: PackedInt32Array = PackedInt32Array()       # index into _type_table
var _actor: PackedInt32Array = PackedInt32Array()
var _target_kind: PackedByteArray = PackedByteArray()
var _target_id: PackedInt32Array = PackedInt32Array()
var _location: PackedInt32Array = PackedInt32Array()
var _mechanism: PackedInt32Array = PackedInt32Array()  # index into _mech_table
var _notability: PackedByteArray = PackedByteArray()
var _provenance: PackedByteArray = PackedByteArray()
var _visibility: PackedByteArray = PackedByteArray()
var _trace: PackedInt32Array = PackedInt32Array()
var _cause_start: PackedInt32Array = PackedInt32Array()  # offset into edge arrays
var _cause_count: PackedByteArray = PackedByteArray()

var _edge_from: PackedInt64Array = PackedInt64Array()
var _edge_kind: PackedByteArray = PackedByteArray()
var _edge_weight: PackedByteArray = PackedByteArray()

# Rich fields only where they will be read: notability >= 128, or pinned.
var _rich: Dictionary = {}   # int id -> EventRecord

var _type_table: Array[StringName] = []
var _mech_table: Array[StringName] = []
var _tombs: Dictionary = {}  # int id -> PackedByteArray(48)
var _pins: Dictionary = {}   # int id -> int refcount
```

The rule for `_rich`: a record's `inputs` and `outcome` dictionaries are what make it expensive, and they are only needed for events someone will actually read. High-notability events, pinned events, and anything in a chain the player has opened get a rich record. The rest keep their packed fields, which is enough for filtering, counting, hashing and rendering a one-line summary from the template plus the type and the ids.

Eviction moves the packed fields out and, if anything still references the id, writes a tombstone.

### 5.3 Tombstones

A tombstone is the answer to "what happens to a four-deep explanation when link one is three days old".

```gdscript
class_name Tombstone
extends RefCounted

var id: int
var t: int
var type: StringName      # kept: needed to choose a render template
var actor: int            # kept: "Hala" is what makes the line readable
var location: int
var summary_key: StringName   # e.g. &"tomb.volunteer_left_hall"
```

48 bytes, and it renders as a real sentence: "That morning, earlier: the volunteer's round was moved to 10:30."

Two invariants, both testable:

1. **No dangling edges.** If an edge points at an evicted id, a tombstone exists for it. The prune test asserts this over a 10-sim-day soak.
2. **Every rendered chain is gap-free.** For every cold beat, the 4-deep walk must render with no "[unknown]" placeholder. This is the concrete, automatable form of GDD §29's "the player can inspect a chain of events and understand its logic". If a chain would produce a gap, the walk stops at the tombstone and says so (`truncated`), which is honest and readable, rather than showing a broken link.

Tombstones are only created on eviction of a *referenced* node, so their count is bounded by the number of edges that outlive their source, which in practice is a few hundred per episode.

### 5.4 Pins, salience, and what evicts first

Notability alone is the wrong retention signal. The player's attention is a better one, and a resident's memory is a stronger one still.

**Pins** are reference counts held by things that must not lose the moment:

- A resident's stored memory that cites an event pins it (this is the interface to the belief-and-memory system, section 7.2).
- A cold beat pins itself and its immediate causes.
- A chain the player has opened pins its nodes for the session.
- The episode's critical path pins its beats.

Pinned nodes are never evicted. This is the mechanism that makes "every wrong memory traces to a retrievable moment" true rather than best-effort: if a memory survives, the moment it cites survives, because the memory is holding it.

Eviction is otherwise FIFO with a protection window, and salience is computed once, at the moment of eviction, which keeps the cost amortized and avoids maintaining a priority queue over the hot ring:

```gdscript
const PROTECT_TICKS := 7200        # 2 sim-hours: never evict the recent past
const PROMOTE_THRESHOLD := 170     # promote to cold beats instead of tombstoning

func _evict_one() -> void:
	var i: int = _oldest_index()
	# 1. Protected: too recent, or pinned.
	if tick - _t[i] < PROTECT_TICKS or _pins.has(_id[i]):
		return
	# 2. Promote: worth keeping whole.
	if _salience(i) >= PROMOTE_THRESHOLD:
		_beats.append(_materialize(i))
	# 3. Referenced: leave a tombstone so old edges still resolve.
	elif _is_referenced(_id[i]):
		_tombs[_id[i]] = _make_tombstone(i)
	_drop(i)
```

`_salience` is the notability score plus the pin weight plus a small bonus for "the player has inspected this event or its neighbours", which is the cheapest possible proxy for what the player cares about and is worth far more than any authored weight.

### 5.5 Budgets, and what happens when one is exceeded

| Budget | Value | Behavior when exceeded |
|---|---|---|
| Hot ring nodes | 20,000 | Evict per 5.4, oldest first, protecting the window and pins |
| Cause fan-in per event | 8 | Assert in debug; keep the strongest 8 and log a warning in release |
| Cold beats per episode | 120 | Merge the two adjacent lowest-salience beats into one summary beat |
| Warm digest per resident-day | 1 | The summarizer is capped at N entries; it keeps the highest-salience, and the resident simply remembers less |
| Explanation depth | 4 default, 8 max | Stop and mark `truncated` |
| Counterfactual replays per query | 6 | Return `INCONCLUSIVE` for the rest, shown as "not checked" |
| Settle iterations per tick | 32 | `warn_unsettled`, force quiesce |
| Events per frame | 400 | Playback rate drops (presentation only, never truncates the sim) |

The rule across all of these: **degrade the explanation, never the world**. If the log runs out of room, the player sees a shorter chain. The simulation itself must behave identically whether the log is being kept or not, which is a testable property and one worth testing, because a log that feeds back into decisions is the sneakiest form of nondeterminism there is.

---

## 6. What to recompute rather than store

The determinism contract (section 2.5) says a world state is a function of `(content, seed, ledger)`. That makes a large part of the save file optional, and the choice of what to keep is a latency decision, not a correctness one.

| Thing | Store or recompute | Why |
|---|---|---|
| World state | **Store**, plus checkpoints | GDD §22.5 wants fast resume from background. Replaying a whole episode on launch is a 2-second stall on a phone |
| Ledger | **Store**, forever | It is the input; it cannot be recomputed |
| Event queue | **Store**, in `seq` order | Cheap, and reconstructing it means re-deriving every pending intent |
| RNG stream states | **Store** | Cannot be derived without replaying every draw |
| Counters | **Store** | Id reuse corrupts the record silently |
| Reverse edges (`effects`) | **Recompute** on load | O(edges), microseconds, and the most likely thing to go stale |
| Per-resident / per-location / per-tick indices | **Recompute** on load | Derived, cheap, and a stale index is a wrong filter in the UI |
| Rendered explanation strings | **Never store** | They are localization-dependent and they are 10x the size of the ids they describe. Store `text_key` + `args`, render at display |
| Counterfactual verdicts | **Recompute**, cache per session | Derived from a replay; persisting them means persisting a claim that can silently go stale when content changes |
| ACT-R activation values | **Recompute** from use timestamps | Activation is a function of use history and time; storing it invites drift from the history it claims to summarize |
| Warm digests | **Store** | They are summaries of events that will be pruned; they cannot be recomputed once the source is gone |
| Tombstones | **Store** | Same reason, and they are tiny |
| Position / animation of a walking resident | **Recompute** from `{from, to, t_start, t_end}` | This is the "continuous quantities are functions" rule again |
| Presentation state | **Store separately** as view prefs | Must never enter the sim hash |

Two consequences worth spelling out.

**Checkpoint interval is a latency dial, not a correctness dial.** A checkpoint every sim-hour (3,600 ticks, roughly 120 events) means a counterfactual replay costs about 120 events, which is a few milliseconds in GDScript. Every six sim-hours means a replay costs about 750 events, still fine, but the save is bigger. Start at one sim-hour, measure, adjust. Keep the last three checkpoints and drop older ones, so a counterfactual that needs to go back a couple of hours does not need a full re-sim.

**Recompute is only free if the content is frozen.** Replaying from a checkpoint assumes the mechanisms are the same code. That is true within a session and false across a content update. So checkpoints carry `content_version`, and a checkpoint from a different content version is discarded rather than replayed. A save file, by contrast, carries world state directly, so it survives a content update if the schema migrates. That asymmetry is why both exist.

---

## 7. Interfaces proposed to the schema agent

Proposed, not canonical. The schema agent owns the final shape.

### 7.1 Proposed event and network definitions

```gdscript
# PROPOSED. Do not treat as canonical.
class_name EventDef
extends Resource

@export var type: StringName
@export var phase: int                     # SimQueue.Phase
@export var priority: int                  # 0..100, documented bands
@export var causes_allowed: Array[int]     # CauseEdge.Kind values this type accepts
@export var inputs: Array[StringName]      # fact names this mechanism may read
@export var writes: Array[StringName]      # fact names this mechanism may write
@export var notability_base: int           # 0..255 before the modifiers in 3.7
@export var render_key: StringName         # explanation template
@export var tombstone_key: StringName      # one-line summary for 5.3
@export var trace_kind: int                # Trace.Kind, or -1 for none
```

```jsonc
// data/episodes/missing_letter/event_network.json  (excerpt; authored, static)
{
  "nodes": [
    {"type": "intervention.delay_message", "phase": 2, "priority": 10},
    {"type": "post_not_collected",         "phase": 2, "priority": 30},
    {"type": "expectation_failed",         "phase": 3, "priority": 20},
    {"type": "letter_taken",               "phase": 2, "priority": 40},
    {"type": "interpretation_formed",      "phase": 0, "priority": 50},
    {"type": "relationship_changed",       "phase": 3, "priority": 60}
  ],
  "edges": [
    {"from": "intervention.delay_message", "to": "post_not_collected", "kinds": ["ENABLING"]},
    {"from": "post_not_collected",         "to": "letter_taken",       "kinds": ["DIRECT", "ENABLING"]},
    {"from": "post_not_collected",         "to": "expectation_failed", "kinds": ["ENABLING"]},
    {"from": "expectation_failed",         "to": "interpretation_formed", "kinds": ["DIRECT"]},
    {"from": "interpretation_formed",      "to": "relationship_changed",  "kinds": ["DIRECT"]}
  ]
}
```

The value of authoring this by hand is that a designer can see, before running anything, that a delayed post tray can reach a relationship change in three links, and that nothing in the network can reach a relationship change without an interpretation in between. That second fact is a design rule ("people change how they feel because of what they think happened, never because of what happened") and the network is where it is enforced. Run a transitive-closure check in CI and fail the build if a content change creates a path that skips it.

### 7.2 Can the causal record carry the belief-and-memory system's provenance?

The belief-and-memory doc separates three things: world truth, per-resident belief, and a player case file, and it requires every wrong memory to trace to a retrievable moment. **Yes, with one change to this design and one real cost.** Explicitly:

**What already works.**

- World truth is `provenance = OBSERVED` events. Per-resident belief is `interpretation_formed` events plus the belief set, which is exactly the separation in section 3.3. The player case file is the knowledge mask. All three levels exist and are distinguishable by a filter.
- A wrong memory traces to its evidence because the interpretation event's `causes` include the evidence it read (section 3.2's read rule), and because `knowledge_used` names the belief ids the resident acted on. So "why does Mariam think Yassin is avoiding her" walks to the `expectation_failed` at 09:40 and to the prior resentment belief, and each of those has its own causes.
- The `INTERPRETATION` edge kind exists precisely so that "she concluded X from Y" is a different kind of link from "Y caused Z". The graph can carry belief and mechanism in the same structure without confusing them.

**What I had to add.** Section 5.4's **pins**. Without pinning, a resident's memory could outlive the event it cites, and the trace would resolve to a tombstone at best and a gap at worst. Pins invert the retention priority: the memory system, not the notability score, decides what survives. That is the right way round, and it is cheap (an `int` refcount per cited event, a few hundred pinned nodes per episode).

**What it costs, stated honestly.**

1. **Pinned nodes are never evicted, so the hot ring's effective capacity drops.** In practice a resident cites 20 to 60 moments over an episode, across seven residents, so 150 to 400 pinned nodes. That is 2 percent of the ring. Acceptable, but it must be counted, and the pin count should be asserted against a ceiling so a bug in the memory system cannot quietly pin the whole world.
2. **A belief formed from a warm digest, not from a moment, has a weaker trace.** The digest is a summary; its `source_events` list must be kept (8 bytes per cited id) or the chain ends at "that morning, in general". So the digest schema needs a `cites: PackedInt64Array`, and the memory system must be disciplined about only citing moments it can name. This is the one place where the two systems genuinely have to negotiate, and it belongs in the schema agent's data model, not in mine.
3. **Forgetting is not deletion.** When a resident forgets, the pin drops and the event becomes evictable. But the event may still be needed to explain a *later* belief formed while the memory was alive, or to explain another resident's chain. So pins are reference counts, and dropping to zero means "no longer protected", not "delete now". Getting this wrong produces a world where one resident forgetting makes another resident's explanation disappear, which is a fascinating bug and a terrible one.

If the memory system needs more than this, the place to spend it is a per-resident "citable moments" table that survives the episode, at about 40 bytes per memory. That is the cheapest honest way to keep a wrong memory explainable after its evidence is long gone.
---

## 8. Parameter table

Starting values, defensible but not sacred. Anything a designer would plausibly want to change belongs in `data/tuning/`, not in a constant.

### 8.1 Time engine

| Parameter | Start | Why this value | Where it lives |
|---|---|---|---|
| Tick | 1 sim second, `int` | Fine enough for social action, coarse enough to author, exact in saves | constant |
| Sim-day | 86,400 ticks | Definition | constant |
| Phases per tick | 4 (perceive, decide, act, consequence) | One more than needed for most events, one fewer than invites confusion | enum |
| Priority bands | 0-19 perception, 20-39 movement, 40-59 interaction, 60-79 social, 80-99 authored beats | Leaves room to insert without renumbering | content |
| `SETTLE_MAX_ITER` | 32 | Enough for realistic cascade depth, small enough to never hang | constant |
| `EVENTS_PER_FRAME` | 400 | Roughly 4 ms of GDScript per frame on an iPhone 11; measure and adjust | tuning |
| `FRAME_BUDGET_US` | 6,000 | Half a 60 fps frame for sim, half for everything else | tuning |
| Fast-forward hard cap | 200,000 events | Prevents a runaway loop from locking the app | constant |
| `PROTECT_TICKS` | 7,200 (2 sim-hours) | Nobody reads an explanation about the last few minutes and finds it pruned | tuning |

### 8.2 Determinism

| Parameter | Start | Why | Where |
|---|---|---|---|
| Fixed-point scale | 1,000 (milli-units) | Three decimals is more resolution than any authored value needs | constant |
| RNG | PCG32 via `RandomNumberGenerator`, named streams | Built in, savable `state` | constant |
| Stream key | `hash(world_seed, purpose, entity_id)` | Adding a resident must not change another's draws | code |
| State hash | SHA-256 over canonical bytes | Cheap, and collision risk is not a real concern here | constant |
| Hash cadence | Every sim-hour (debug), on save (release) | Enough to localize a divergence to an hour | tuning |
| Checkpoint interval | 3,600 ticks | ~120 events to replay: a few ms per counterfactual | tuning |
| Checkpoints retained | 3 | Covers a couple of hours of counterfactual reach | tuning |

### 8.3 Causal record

| Parameter | Start | Why | Where |
|---|---|---|---|
| `MAX_CAUSES_PER_EVENT` | 8 | Beyond this a node stops being an explanation | constant |
| `HOT_CAP` | 20,000 nodes | One episode's worth at ~3,000 events per sim-day | constant |
| Hot node size | ~70 bytes packed | Measured target; assert it in a test | test |
| Rich records | `notability >= 128` or pinned | Keeps `inputs`/`outcome` where they will be read | code |
| Tombstone size | 48 bytes | id, tick, type, actor, location, summary key | constant |
| `EXPLAIN_DEPTH_DEFAULT` | 4 | As deep as a person holds a chain without help | tuning |
| `EXPLAIN_DEPTH_MAX` | 8 | The point at which the UI should regroup instead | tuning |
| Notability threshold ("notable") | 115 / 255 | Tuned against playtests; this is the "next event" button | tuning |
| `PROMOTE_THRESHOLD` | 170 / 255 | Above this an event becomes a cold beat rather than a tombstone | tuning |
| `CF_BUDGET_PER_QUERY` | 6 replays | Keeps a tap under ~50 ms | tuning |
| `CF_GRACE_TICKS` | 3,600 (1 sim-hour) | How long after the effect to look for "it happened anyway, later" | tuning |
| `CF_MAX_SPAN_EVENTS` | 4,000 | Refuse rather than stall | tuning |
| Cold beats per episode cap | 120 | Beyond this the timeline stops being a timeline | tuning |

### 8.4 Content-facing

| Parameter | Start | Why |
|---|---|---|
| Residents in MVP | 7 | GDD §24 says 5 to 7 |
| Locations | 5 | GDD §24 says 4 to 5 |
| Objects | 12 | GDD §24 says 10 to 15 |
| Episode length | 3 sim-days | Long enough for a rumor to travel, short enough to finish in sessions |
| Intervention budget | 3 per episode | Enough for a plan, few enough to force a choice |
| Traces per intervention | 1 to 2 | One is invisible in play; three makes every intervention obvious |

---

## 9. Worked example: The Missing Letter

The cast is aligned to `docs/algorithms/belief-and-memory.md` so the three design docs describe one neighborhood. That document's §7.2 "truth" table is, deliberately, the **no-intervention** world of the chain below. That makes the counterfactual in 9.4 a comparison between the two documents rather than a third invented timeline. The schema agent still owns canon; the mechanism is what this section is demonstrating.

| Resident | Role | What drives them |
|---|---|---|
| Mariam | The letter is addressed to her | Has been waiting three weeks for her brother to explain himself |
| Yassin | Her brother, wrote the letter | Wrote an apology and told nobody |
| Hala | Volunteer at the community hall | Signed for the post and lost it; will not admit a mistake |
| Fathy | Owes Yassin money, lied to Mariam years ago | If the letter is read, his lie surfaces; assumes it is about him |
| Nour | Neighbour | Saw a man in a grey coat leave the hall; wants to be believed |
| Abu Khaled | Shopkeeper | Hears everything, repeats most of it, means no harm |

### 9.1 The intervention

The player has observed that Hala's delivery round passes Mariam's building at 09:00, and uses **Alter or delay a message** at 08:00 to push the round to 10:30. Cost: one intervention of three.

`ledger[0] = {t: 28800, type: "delay_message", params: {target: hala_round, until: 37800}}`

Note what this is not. It is not "the letter goes missing". The letter goes missing for reasons of its own, two minutes later, and the player has no idea.

### 9.2 The chain, as recorded

Fourteen committed events. The "cause" column is the recorded edge, with its kind and the input through which it was read.

| Tick | Clock | Event | Actor | Cause recorded | What changed |
|---|---|---|---|---|---|
| 27600 | 07:40 | `letter_arrives` | Hala | (authored beat) | Hala signs for the letter |
| 28200 | 07:50 | `object_moved` | Hala | `DIRECT` from 27600 | Letter into the tray on the hall desk |
| 28800 | 08:00 | `intervention.delay_message` | Listener | (ledger entry) | Hala's round retimed 09:00 → 10:30; trace `T1` (ABSENCE, Mariam's building, difficulty 200) |
| 29100 | 08:05 | `object_taken` | Fathy | `DIRECT` from 28200 via `fact:tray_contents`, `ENABLING` from his `letter.contents = threat` belief (weight 400) | Letter into Fathy's coat; trace `T2` (PHYSICAL, difficulty 550) |
| 29220 | 08:07 | `trace_created` (witness) | Nour | `DIRECT` from 29100 | Nour sees a man in a grey coat. No interpretation yet |
| 34800 | 09:40 | `expectation_failed` | Mariam | `ENABLING` from 28800 via `fact:round_time` | "Hala brings the letter by 09:30" fails |
| 34860 | 09:41 | `interpretation_formed` | Mariam | `DIRECT` from 34800, `CONTRIBUTING` from `yassin.cares` (weight 450) | Believes "he did not write, and Hala knows it"; confidence 620 |
| 35100 | 09:45 | `relationship_changed` | Mariam to Yassin | `DIRECT` from 34860 via `belief:bf_112` | trust −18, resentment +12 |
| 37800 | 10:30 | `expectation_failed` | Hala | `DIRECT` from 29100 via `fact:tray_contents` | "The letter is still in the tray" fails. She starts looking |
| 39600 | 11:00 | `place_found_empty` | Mariam | `ENABLING` from 28800 via `fact:hall_attended = false` | Comes to the hall, finds it shut, leaves without asking anyone |
| 40800 | 11:20 | `message_sent` | Mariam | `DIRECT` from 35100 via `fact:trust` | Note to Yassin via Abu Khaled's shop: lunch is off |
| 41700 | 11:35 | `interpretation_formed` | Yassin | `DIRECT` from 40800, `CONTRIBUTING` from `mariam.blames_me` (weight 450) | Believes "she is punishing me"; confidence 550 |
| 51000 | 14:10 | `conversation` | Yassin, Abu Khaled | `DIRECT` from 41700 | Yassin gives an incomplete account |
| 51600 | 14:20 | `interpretation_formed` | Fathy | `DIRECT` from 51000, `CONTRIBUTING` from `letter.contents = threat` (weight 700) | Believes "the letter is circulating and everyone knows"; confidence 400 |

Three things are doing the work here, and all three are things a log of "what happened" would miss.

- **Two of the fourteen nodes are `expectation_failed`.** Without them the chain has a hole exactly where the drama is: nobody gave up on anything, they just stopped.
- **One node is a causal dead end that looks like a cause.** `place_found_empty` at 11:00 is real and is recorded, and a naive log would draw an arrow from it to the note. It has an `ENABLING` edge to nothing downstream, because Mariam had already decided at 09:45. Section 3.5's but-for test will call it `IRRELEVANT`, and the UI must not show it as a reason.
- **The letter's disappearance is not downstream of the player at all.** Fathy took it for his own reasons, and the only thing the intervention changed is what Mariam concluded about it.

### 9.3 The chain a player reads

The player taps `message_sent` (11:20) in the timeline. Depth 4, rendered:

> **11:20. Mariam sent Yassin word through Abu Khaled's shop. Lunch was off.**
> ← At 09:45 she had already stopped trusting him.
> ← At 09:41 she had decided he never wrote, and that Hala knew it. She was 62% sure.
> ← At 09:40 she had been waiting, and Hala had not come with the letter.
> ← At 08:00 you moved Hala's round to 10:30.
>
> **That was you.** Hala would have come at 09:00, found the tray empty, and told Mariam herself. *(checked)*

One tap further, on "Hala had not come with the letter", and the player gets the branch that is the actual mystery:

> At 08:05 Fathy put something in his coat.
> ← At 07:50 the letter had been left in the tray.
>
> *(a physical trace is here. Nobody has found it.)*

That second branch appears only if the player has found trace `T2`, or has seen Fathy's nervousness, or has Nour's account. Otherwise the game shows the first branch and a marker that says something happened at 08:05 that the player has not seen. GDD §15.3's "separating confirmed facts from assumptions" is doing its job: the player is holding a wrong theory, and it is labelled as theirs.

### 9.4 The counterfactual, and the two honest answers

The player asks whether the cancelled lunch was their fault. The engine verifies the run reproduces to the stored `state_hash` at 11:20, finds the checkpoint at 07:00, and replays with `ledger[0]` removed, same seed, to 12:20.

Without the delay, Hala's round runs at 09:00, she finds the tray empty at 09:05, and she goes to Mariam's building and tells her. Mariam's expectation still fails, because the letter still does not arrive. But her interpretation is "something happened at the hall", confidence 350, and there is no trust change and no note. `message_sent` never occurs.

Verdict on the lunch: **`NECESSARY`**. The UI says what is true.

Now the player asks the harder question, about the letter itself, tapping `object_taken` at 08:05. Replay without `ledger[0]`: Fathy still takes the letter at 08:05. His opportunity is the unattended tray at 07:50, and his fear of the letter's contents predates anything the player did.

Verdict on the letter's loss: **`IRRELEVANT`**. And the game says so:

> **This would have happened anyway.** The letter was taken at 08:05 whether or not you acted.

Which licenses the sentence that is the whole point of the section:

> Your delay did not lose the letter. It changed what Mariam concluded about losing it, because nobody told her in time.

Two effects, two verdicts, one chain, and the game claims credit only for the one it earned. That sentence is the thing GDD §26 means by "surprising but fair in retrospect", and no author wrote it.

For contrast, a different intervention produces a different verdict on the same effect. Suppose the player had **moved the letter to Mariam's building** at 07:45 instead. Fathy finds an empty tray at 08:05, the theft never happens, `object_taken` does not occur at all, and the verdict on it becomes `NECESSARY`. Same node, opposite verdict, depending on what the player did. That is why verdicts are computed per effect and per cause and never cached across a session in the save file.

### 9.5 What this example proves about the design

- Every link is a recorded read, so nothing in the chain is inferred after the fact.
- The player's action is one node among fourteen, in the same graph, under the same edge rules, and it is not even the most important one.
- Two negative events carry the emotional weight, and the chain has no shape without them.
- Two interpretations are wrong, and both are labelled as interpretations rather than facts.
- A real cause with no effect on the outcome is present, and the but-for test catches it. A log would have shown it as a reason.
- The counterfactual answer is computed, it is willing to say "you did not cause this", and it is willing to say "you caused the part that mattered".
- The trace that would solve the mystery is a node the player can find, and finding it is an ordinary mechanism rather than a script.

## 10. Where the GDD is wrong or underspecified

### 10.1 §11 treats causality as one field. It is four, and one of them is not the game's to hold

The GDD's four categories (direct cause, contributing factor, character interpretation, player inference) are right in spirit and unbuildable as a single record. Player inference in particular is not data. Section 3.3 splits them into world fact, resident belief, player knowledge and player inference, with only the first three stored.

### 10.2 §11's example chain is caused by absences, and the GDD has no way to record one

"A resident does not receive a document before leaving home" is the second link of the GDD's own canonical example. An event log records what happened. Section 3.4 adds negative events and the expectation machinery they need. This is not a refinement, it is a missing system, and without it the first playable cannot explain its own headline episode.

### 10.3 §12's "deterministic where practical, with controlled variation" is a false choice

Determinism is not a nicety to be traded for variety. It is the precondition for save verification, bug reports, review windows, and counterfactual explanation, which is the mechanism behind the game's central promise. Controlled variation comes from the seed and from authored mechanisms, not from allowing the engine to be nondeterministic. Rewrite as: deterministic always; variety is authored and seeded.

### 10.4 §22.4 and §22.5 contradict each other

§22.4 says save "causality/event records". §22.5 says "no unbounded growth in event history". Both cannot hold if the record is what you save. The resolution in sections 5 and 6: save the ledger and a checkpoint, tier the log, pin what memory needs, and treat the rest as derived.

### 10.5 §12's time controls do not define "next notable event"

It is the control the player will press most, and "notable" is left undefined, which means the button's behavior will be whatever a programmer guessed. Section 3.7 makes it a stored, tuned, authored score. Without this the button is either a random number generator or a spoiler.

### 10.6 §10 lists "what evidence remains" and "whether residents can trace it" as intervention fields, then proposes no mechanism

These are the two most interesting properties of an intervention and they are left as flags. Section 4.3 makes traces objects with difficulty, discoverability class and per-resident perception, and makes tracing a mechanism that produces interpretations. A flag would make every intervention either always obvious or never discoverable.

### 10.7 §22.3's "emit an event, schedule resulting reactions" omits the one rule that makes the record causal

Nothing in the GDD says a mechanism must record what it read. Without that, the causal graph degrades into temporal correlation, which is precisely the failure mode GDD §26 is worried about ("if players describe outcomes as random, improve causal visibility"). Section 3.2's read rule, enforced by a context that is the only way to read state, is the fix, and it has to be in from the first mechanism.

### 10.8 §26 assumes a single cause, and §29 assumes single-cause explanations are enough

"Identify which event caused the outcome" is the wrong test. The honest answer is usually a small set: the delay **and** the changed plans. The acceptance criterion should be "the player can name the two or three things that had to be true", and the UI should present a minimal sufficient set rather than one highlighted node.

### 10.9 §29's "three meaningfully different outcomes" has no definition, so it cannot be tested

With a deterministic engine you can define it: an outcome is the episode's terminal classification plus a divergence measure over the sequence of notable beats (normalized edit distance over the cold-beat type sequence). Then "meaningfully different" is a number a test can assert, and content can be tuned against it. Without a definition, this acceptance criterion is a feeling.

### 10.10 §22.1 wants the simulation testable without the renderer, but §12's controls imply the opposite

If time controls live in the scene, the sim depends on the scene. Make the sim a `RefCounted` advanced by explicit calls, with pause as a sim flag rather than `get_tree().paused`, and `_process(delta)` allowed only to decide *how much* to advance, never *what* to advance. Otherwise the headless replay that everything else depends on does not exist.

### 10.11 §13 and §29 imply the player can review a recent window, but nothing says from where

"Review a recent time window" needs a state to review from. That is a checkpoint plus replay (section 6), and it is the same machinery as the counterfactual, which is a happy accident worth planning for rather than discovering.

---

## 11. Risks

Ranked by how badly they hurt if they happen.

### 11.1 Provenance discipline decays, and the failure is invisible

If one mechanism reads world state without going through `CauseCtx`, its edges vanish and the chain silently becomes "this happened, then that happened". Nothing breaks, no test fails, the game just gets less true. By the time a player notices, dozens of mechanisms are wrong.

Mitigations: make the world unreadable except through the context (private fields, no direct property access from mechanisms); a CI lint that fails when a mechanism writes state without a recorded cause; a property test that asserts every `inputs` key has a matching edge or a declared constant; and a review rule that a new mechanism without an event-network edge is rejected.

This is the top risk because it is the only one that degrades silently.

### 11.2 Determinism breaks across platforms, and the game then lies confidently

Float transcendentals, unordered dictionary iteration, a `randf()` in a presentation callback that reaches sim state, an `instance_id` in a sort. Any of these makes the replay diverge, and the counterfactual machinery will then produce a verdict from a world that is not the player's world.

Mitigations: integer or fixed-point for everything load-bearing; no RNG outside event handlers; sorted iteration everywhere; golden hash in CI on Linux headless and against the web build; and the `_replay_matches_to` refusal in section 3.5, so a broken engine says "I cannot account for this" instead of inventing a cause.

### 11.3 Counterfactual verdicts are confusing when they are correct

"Your change was necessary, but it would have happened anyway at 13:40" is true and reads as evasion. "The outcome needed two things, one of which you did" is true and reads as hedging. There is a real risk that the honest answer is less satisfying than a confident lie, and players will not reward the honesty unless the copy is very good.

Mitigations: treat the copy as a first-class deliverable with its own playtest; default to the simplest true statement and put the nuance one tap deeper; show "this would have happened anyway" only when the alternative is materially different in *story* terms, not just in tick; and measure it in the §26 test ("unexpected outcome described as fair in retrospect").

### 11.4 Lower risks worth naming

- **Pruning deletes the link the player is reading.** Pins and the two-hour protection window cover the common case; the prune-integrity test covers the rest.
- **Counterfactual cost on a phone.** Six replays of 120 events is fine; a player who scrubs a three-day chain is not. The span cap refuses rather than stalling, and the UI must make a refusal look deliberate.
- **Content authoring load.** A hand-authored event network per episode is real work. It is also the work that makes the explanations good, and it shrinks once a library of event types exists across episodes.
- **The log feeding back into decisions.** The moment any mechanism reads the causal log, determinism depends on log retention. Forbid it by construction: mechanisms read world facts only.
- **Settle loops.** Capped and logged, but a cap that fires in production means the world froze for a tick, and a player may see it as a stall.

---

## 12. Test plan

Each of these is automatable, and together they cover the acceptance criteria in GDD §29 that are about causality.

| Test | Asserts | Frequency |
|---|---|---|
| Golden replay | `seed + ledger + until` produces a fixed `state_hash` | Every commit, Linux headless and web |
| Cross-platform hash | Web build and Linux headless produce the same hash for the same fixture | Nightly |
| Permutation test | Shuffling same-tick insertion order does not change the outcome where order is declared irrelevant | Every commit |
| Log-independence | Running with the causal log disabled produces the same `state_hash` as running with it on | Every commit |
| Prune integrity | Over a 10-sim-day soak, no dangling edge; every referenced evicted node has a tombstone | Nightly |
| Explanation completeness | Every cold beat's 4-deep walk renders with no `[unknown]` placeholder | Nightly |
| Cause-write lint | No mechanism writes a world fact without a recorded cause | Every commit |
| Network conformance | Every committed edge's type pair exists in the authored event network | Every commit |
| Network design rules | No path in the event network skips a required intermediate type (e.g. interpretation before relationship change) | Every commit |
| Counterfactual sanity | For a fixture with a known answer, `but_for` returns `NECESSARY`; for a known-decoy cause it returns `IRRELEVANT` | Every commit |
| Save round-trip | Save at tick T, load, continue 1 sim-day: hash matches an uninterrupted run | Every commit |
| Migration | Every fixture save in `tests/saves/` migrates to the current schema and produces a stable hash | Every commit |
| Budget | Hot ring stays under `HOT_CAP`, pins under ceiling, per-frame time under budget on the reference device | Nightly on device |
| Outcome divergence | The episode's three intended outcomes differ by more than the divergence threshold | On content change |

The two that will find the most bugs are the log-independence test (it catches any coupling between the record and the simulation) and the explanation completeness test (it catches the failure the player would actually experience).

---

## 13. References

Causality and explanation:

- Halpern, J. Y., and Pearl, J. (2005). Causes and Explanations: A Structural-Model Approach. Part I: Causes. *The British Journal for the Philosophy of Science* 56(4), 843-887. https://doi.org/10.1093/bjps/axi147
- Halpern, J. Y., and Pearl, J. (2005). Causes and Explanations: A Structural-Model Approach. Part II: Explanations. *The British Journal for the Philosophy of Science* 56(4), 889-911. https://arxiv.org/abs/cs/0208034
- Halpern, J. Y. (2016). *Actual Causality*. MIT Press. https://mitpress.mit.edu/9780262035026/
- Pearl, J. (1995). Causal diagrams for empirical research. *Biometrika* 82(4), 669-688. https://doi.org/10.1093/biomet/82.4.669
- Green, T. J., Karvounarakis, G., and Tannen, V. (2007). Provenance Semirings. *PODS 2007*. https://www.cs.ucdavis.edu/~green/papers/pods07.pdf

Discrete event simulation:

- Schruben, L. W. (1983). Simulation modeling with event graphs. *Communications of the ACM* 26(11), 957-963. https://doi.org/10.1145/182.358460
- Pidd, M. *Computer Simulation in Management Science*, and the three-phase worldview as reviewed in: Simulation Worldviews, So What? *Proceedings of the 2004 Winter Simulation Conference*. https://informs-sim.org/wsc04papers/034.pdf
- pydsol-core, event list implementation (time, priority, unique id ordering). https://pydsol-core.readthedocs.io/en/latest/api/eventlist.html
- Discrete event simulation basics (next-event time advance). https://anrgusc.github.io/ncsim/concepts/simulation-model/

Determinism and replay in shipped games:

- Bettner, P., and Terrano, M. (2001). 1500 Archers on a 28.8: Network Programming in Age of Empires and Beyond. https://www.gamedeveloper.com/programming/1500-archers-on-a-28-8-network-programming-in-age-of-empires-and-beyond
- Fiedler, G. Floating Point Determinism. https://gafferongames.com/post/floating_point_determinism/

Log structure, snapshots and provenance in application systems:

- Fowler, M. (2005). Event Sourcing. https://www.martinfowler.com/eaaDev/EventSourcing.html
- Fowler, M. (2004). Snapshot. https://martinfowler.com/eaaDev/Snapshot.html

Godot 4.7 API used above:

- `RandomNumberGenerator` (PCG32, savable `seed` and `state`; set `seed` before `state`). https://docs.godotengine.org/en/stable/classes/class_randomnumbergenerator.html
- `HashingContext` (SHA-256). https://docs.godotengine.org/en/stable/classes/class_hashingcontext.html
- `FileAccess.open_compressed`, `store_var`, `get_var`. https://docs.godotengine.org/en/stable/classes/class_fileaccess.html
- Saving games (and why not to persist arbitrary resources). https://docs.godotengine.org/en/stable/tutorials/io/saving_games.html

GDD sections used: 1, 6, 8, 9.3, 10, 11, 12, 13, 15.3, 18, 22.1, 22.3, 22.4, 22.5, 23, 24, 26, 29, Appendix A, Appendix B.
