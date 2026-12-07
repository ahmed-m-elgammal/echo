# The five algorithms, as interfaces

This is the contract the other four systems are written against. It is deliberately
narrower than the literature on each algorithm, because Appendix B forbids complexity
that does not reach the player.

Three rules apply to all five:

1. **One owner per fact.** Each algorithm owns exactly one kind of state. Nobody else
   writes it. If two systems can write the same field, the field has no owner.
2. **Writes go through events.** State changes are emitted as events with a cause,
   applied by the world state manager, and never mutated in place by a system that
   does not own the field.
3. **No floats, no wall clock, no global RNG.** Continuous values are integers in
   thousandths. Randomness comes from a named stream: `hash(seed, "<purpose>:<id>")`.
   Two runs of the same seed and the same intervention list produce the same log,
   byte for byte. That is what makes counterfactuals cheap and the investigation
   screen trustworthy.

| # | Algorithm | Owns | The player-visible thing it buys |
|---|---|---|---|
| 1 | Utility AI + GOAP | the choice of what a resident does next | residents who want something |
| 2 | Bayesian belief updating | what each resident thinks is true | wrong beliefs that are earned, not scripted |
| 3 | ACT-R memory retrieval | what a resident can bring to mind | a character who suddenly remembers |
| 4 | SCM + event graph | why anything happened | the investigation screen |
| 5 | Discrete event simulation | the clock and the order of everything | a world that runs without a frame loop |

---

## 1. Utility AI + GOAP

**Owns.** The decision record for one resident at one moment: which goal was active,
which plan was chosen, which candidates were scored and rejected. Nothing else.

**Reads.** Needs as deficits (computed lazily from `t`), the resident's derived trait
modifier vector, relationship scalars toward everyone present, belief confidence for
facts the plan requires, the current schedule block, and the set of actions whose
preconditions hold now.

**Writes.** A `DecisionTrace`, emitted as `resident.decided`, and the queued first
step of the chosen plan. It does not move the resident, change beliefs, or touch needs.

**Must never.**
- Read a fact the resident does not believe. If the planner needs to know where the
  letter is, it reads the resident's belief, not the world's answer. This is the most
  important line in this document: it is what makes section 22.3's "characters only
  act on information they plausibly know" true rather than aspirational.
- Score against a need it cannot feel. No global utility terms.
- Re-plan every step. A plan survives until invalidated or completed.
- Let a trait be an unnamed bonus. If a trait moves a decision, the trace says which
  term and by how much.

Two of those four are enforced by construction rather than by discipline, and the doc says
which, because a rule nobody can check is a wish.

The first is enforced by what the decision system is handed. Not a world handle and not the
belief store alone: a **perceived view**, built for one resident at one step, holding their
own row, the space they are in, the objects and residents in it, and the belief store. The
view has no field for a fact's value and no row for anything the resident cannot perceive,
so a planner that wants the letter's location has to ask the belief store for it, and
breaking the rule means adding a field to the view rather than forgetting a check. That is
also what makes the preconditions in `actions.json` safe: they are written against the view,
which is why `act_take` can test `obj.portable` (the object is in front of the actor) but
could not test where the letter is.

The fourth is enforced by the trace: `decisionTrace.candidates[].terms` carries the axis,
its normalised value, its weight and what it contributed, so a bonus with no line in the
trace is a field the debug view can show as missing.

**The MVP-honest version.** Utility picks the goal; a forward search picks the plan.
Two separate steps, and the second one is deliberately dumb.

- **Goal scoring.** Multiplicative, per docs/07 D3: `goal.considerations[]` are the axes,
  each normalised to `[0, 1000]` integers, run through a curve preset, then raised to an
  integer per-mille exponent, and the axes are multiplied. The product is evaluated in
  float and quantized to integer milli-units before any comparison, so nothing that gates
  a decision is a float. docs/04 invariant 1 says exactly where that float is allowed and
  where it is not. A zero axis is a veto, which is the reason for the change: with additive
  terms a veto had to be faked with an enormous term and the debug numbers stopped being
  readable.
- **Buckets and commitment.** A goal is `must` or `want`; if any `must` goal scores above
  zero the `want` goals are dropped entirely. The incumbent's score is multiplied by
  `commitment_bonus_milli` (1150) and a challenger must reach that boosted score times
  `switch_margin_milli` (1100), so the effective hurdle is exactly **1.265 times the
  incumbent's raw score**, and it is written here so nobody re-derives it. That composition
  is the only reading under which both numbers do work: applied to the raw score instead,
  the bonus already exceeds the margin and the margin is dead weight. Whether 1.265 is the
  right hurdle is a question for measurement and not for argument, and the test below says
  what to measure. Inside `tie_band_permille` (20, two percent) of each other, the tie is broken on
  the resident's own seeded stream, so a replay reproduces the coin flip.
- **Planning.** Forward A* over the actions in `data/world/actions.json`, depth cap
  `plan_depth_cap` (3), and a cost in integer milli-units: `action_cost_milli` (1000) per
  action plus `duration_cost_milli_per_minute` (100) per authored minute, so a ten-minute
  action costs 2000 and no division can produce a fraction. There is no measured cost per
  search yet, and this paragraph does not claim one: when the planner lands, its number
  goes in `tests/perf/budgets.json` beside the other two and this line points at it. If no
  plan exists the goal is marked `unplannable` and demoted for `unplannable_demote_t`
  (1800 seconds) rather than retried every step.

**Where a simpler approach beats it.** At MVP scale, with ten actions and two goals
per resident, a flat scored-action table would produce almost the same behaviour for a
tenth of the debugging surface: score every action directly, take the best, no
planning. GOAP earns its keep in exactly one place: plans where an intermediate step
has a precondition a flat table cannot express, such as "needs the keys before the
store room" or "needs to be in the yard before he can be seen from the window". My
recommendation is to keep the planner but hand-author the four plans that matter
(`plan_protect_uncle`, `plan_conceal`, `plan_ask_around`, `plan_prepare_meeting`) as
templates the planner validates instead of searches for. If Ali wants real planning,
the action library is already GOAP-shaped and the planner is a drop-in replacement.

**Targets, and what a precondition may read.** `decide` returns the trace id and the
trace is the only decision type, so the debug view and the event's `trace` field cannot
name two different things. The search binds each step's parameters (`act_take {obj: ...}`)
from what the actor can perceive or believes, never from the fact table: an object in the
actor's own space is a candidate, an object whose location the actor believes is a
candidate, and an object the actor has never perceived is not, however visible it is to the
engine. `requires_knowledge` names the facts a step needs before it may be considered, and
it is read from the actor's belief store. This is the same rule as the first must-never
above, at the point where it is easiest to break: `act_confess` already shows the shape,
because its precondition reads `actor.belief(f).confidence_milli` rather than the fact.

**What invalidates a plan, and what staleness does.** A plan ends in one of four ways, and
each has one trigger, so `invalidate(ev)` has something to compute rather than a judgement
to make.

- **Completed**: the goal's `satisfied_when` holds in the actor's beliefs after the event.
- **Blocked**: the next step's precondition is false in the new perceived view. This is the
  ordinary case, and it is the reason preconditions are written against the view: the
  planner does not have to reason about the future, only to notice that the next step no
  longer holds.
- **Abandoned**: `abandon_when` holds, or the goal's confidence axis falls below
  `abandon_confidence`, or the goal was demoted for `unplannable_demote_t` after no plan was
  found.
- **Stale**: the plan has run longer than `plan_stale_t` without completing. Staleness
  re-plans; it does not abandon, because the goal is still wanted and only the route is old.
  The heartbeat is what notices it, which is the whole reason the heartbeat exists.

An event invalidates a plan when it could change the answer to one of those four questions
for that resident: it happened inside their view, or it changed a belief they hold. Anything
else is not their problem, and asking every resident on every step is the cost this rule
exists to avoid.

**Failure mode to watch.** A resident who is deciding but visibly dithering: walking
toward the cafe, turning around, walking back. It reads as a bug even when every
individual decision is correct. Inertia plus a two-step minimum commitment is the fix.
If dithering survives that, the goal utilities are too close together and the problem
is content, not code.

**Interface.**

```gdscript
class_name DecisionSystem
func score_goals(actor: StringName, t: int) -> Array[GoalScore]     # sorted, stable
func plan(actor: StringName, goal: StringName, t: int) -> Plan       # may be empty
func decide(actor: StringName, t: int) -> String                     # trace id, "" if nothing changed
func invalidate(ev: StringName) -> Array[StringName]                 # plans now void
func explain(decision_id: String) -> DecisionTrace                   # for the debug tool
```

**Test.** Same seed, no interventions, two runs: identical `DecisionTrace` sequence.
Then give Mariam a belief that the letter is in the shop and confirm her plan changes
and nothing else does.

Two properties are measured rather than asserted, and both are reported with the seed count
beside them, the way the Abdo retrieval rate is.

The **switch rate**: over a realistic episode and a stated number of seeds, how often does a
resident change plan when a better option appears. Never means 1.265 is too sticky and the
two numbers move; constantly means they are too loose and the resident dithers, which the
failure mode below describes. Until that number exists, 1.265 is a starting position and
this paragraph says so rather than implying it is settled.

The **trace cap**: `knowledge_used` and `effects` are capped at 16 in the schema, and the
decision layer refuses a trace that would exceed either rather than truncating it, naming the
goal and the count. A schema cap alone would catch authored data and silently cut a runtime
trace, and a truncated trace is a lie on the investigation screen.

---

## 2. Bayesian belief updating

**Owns.** The belief store: one row per (resident, fact) with a value, a confidence, a
source and the evidence behind it. Nothing else in the simulation may write a belief.

**Reads.** Perception output (who could see or hear an event, and at what clarity),
told facts (a conversation event names speaker, listener and fact), and object reads.

**Writes.** Belief rows, plus a `belief.updated` event whenever confidence moves more
than 100 milli, so the investigation screen can show when someone changed their mind
and what changed it.

**Must never.**
- Set a belief from world state. A resident who has not perceived a fact does not gain
  it because the fact is true.
- Hold confidence 1000 unless the resident witnessed it themselves. Secondhand caps at
  850, inference at 700.
- Update more than once per fact per event. Double-counting evidence is the classic way
  a belief system produces absurd certainty.
- Forget silently. Decay is an event too.

**The MVP-honest version.** Not a Bayes net. Two mechanisms:

- **Binary and small-categorical facts** use log-odds updating with integer per-mille
  likelihoods, clamped to `[-3000, 3000]` and converted back to confidence. The
  likelihood table is authored per (evidence type, fact), never learned.
- **Value facts** (the letter's contents, who took it) use a small categorical
  posterior over 2-5 authored candidate values, updated by multiply-and-renormalise.
  Nabil holding "a claim on the shop" at 600 is a real posterior, not a flag.

Decay: every six sim-hours, confidence moves 15% of the way back toward the resident's
prior for that topic. A belief you have not thought about since breakfast is weaker by
dinner, which is how a witness becomes unsure without anyone lying to them.

The pass is a scheduled consequence, not a read-time adjustment: a belief that fades is an
event, so it is committed at the step it happens and not when someone looks at the cell.
It runs every `decay_interval` (six sim-hours) and may spread its work across at most
`decay_window_ticks` after that mark, so the oldest cell ages at the interval and the
newest at the interval plus the window. The window is in the contract because the budget
is per step: a pass over the whole store is one queue item, and one item can cost more
than `tick_budget`, which the item limit below does not prevent. A minute of window out of
six hours is nothing a player can see; a step that blows its budget is a hitch.

**Where a simpler approach beats it.** For 24 of the 29 facts, a three-valued belief
(unknown, true, false) with an integer confidence and a fixed per-channel cap is
indistinguishable to the player from a posterior, and far easier to debug. The
posterior is only worth its cost for the four hypotheses that are the actual mystery:
where the letter is, who moved it, what is in it, and what Nabil thinks is in it.
Recommendation: three-valued everywhere, posterior on those four. Do not build a
general Bayes net; no query in this game needs one.

**Failure mode to watch.** A resident becoming certain of something absurd because
three weak pieces of evidence multiplied. Cap independent evidence per fact at four,
and only count evidence from different source events.

**Interface.**

```gdscript
class_name BeliefStore
func get(actor: StringName, fact: StringName) -> Belief
func believe(actor: StringName, fact: StringName, value: Variant,
             channel: StringName, clarity_permille: int, source: String) -> BeliefDelta
func observe_event(actor: StringName, ev: StringName, clarity_permille: int) -> Array[BeliefDelta]
func tell(speaker: StringName, listener: StringName, fact: StringName) -> Array[BeliefDelta]
func decay(t: int) -> Array[BeliefDelta]
func contradict(actor: StringName, fact: StringName, value: Variant) -> BeliefDelta
func posterior(actor: StringName, fact: StringName) -> Dictionary
```

**Test.** Nabil hears the same rumour from two people who both had it from Rasha. His
confidence rises once, not twice, and the trace names the shared source.

---

## 3. ACT-R-inspired memory retrieval

**Owns.** The memory store: which events a resident encoded, with what strength, and
which of them can be recalled at a given moment. Nothing else decides what a resident
remembers.

**Reads.** Emitted events (for encoding), the encoding resident's salience for that
event, the current context tags (where they are, who is with them, what was just
said), and the time.

**Writes.** Memory rows, retrieval events (`memory.retrieved`) that name the cue and
the result, and reinforcement when a memory is used.

**Must never.**
- Retrieve a memory the resident never encoded. Perception gates encoding, not
  retrieval.
- Invent a detail at retrieval time. Distortion is authored at encode time, in the
  data, never generated when the memory comes back.
- Make retrieval deterministic for everyone. The noise is the feature: two residents
  with the same memory should sometimes recall it and sometimes not.
- Store a memory for every event. Selective encoding is the whole point.

**The MVP-honest version.** **Every number in this section is a key in
`data/world/tuning.json`, not a constant in code**, so tuning what a resident remembers is
a content edit and not a review of a `.gd` file. Everything is integer thousandths of an
activation unit, which is why ACT-R's `tau = -2.0` appears below as 2000.

Retrieval runs on the activation scale of `belief-and-memory.md`. For a chunk and a cue,
A = base level + salience offset + sum over matching cue tags of max(0, S - ln fan) + 40
per matching tag, minus a penalty per soft tag the chunk does not have. Recall when
A >= tau with tau = -2.0, so the store adds tau's magnitude and a non-negative score means
recalled. The fan term is clamped at zero: a tag shared by the whole cast is worth nothing,
never less than nothing, and it is never divided by the number of tags in the cue. At fan 1
a distinctive tag is worth the whole threshold, which is what makes a specific detail
retrieve a memory a familiar name cannot. The numbers live in `tuning.json`'s memory block;
the -900 in this section was the simpler no-spreading form and is superseded.

Every number in that paragraph is a key, and they hang together: the base level is ACT-R's
`1000 * ln(sum over retrievals of (t - t_j)^-0.5)`; the salience offset spans 0 to
`offset_span_milli` (2250) at notability 1000, linear between, and it starts below zero rather
than at it: the floor is `offset_floor_milli` (-300), so a memory that only just cleared the
encode threshold sits under the recall line on purpose, which is what makes the cue necessary
rather than decorative; `S` is `association_max_milli` (2000); the 40 per matching tag
is `overlap_bonus_milli`; the soft-tag penalty is `mismatch_penalty_milli` (1000); tau's
magnitude is `retrieval_threshold_milli` (2000), which is why a distinctive tag at fan 1 is
worth exactly the threshold and not more; and the attempt is perturbed by `+/- noise_milli`
(250) drawn once from the stream `memory:<resident>:<t>`. Retrieval returns the top `top_k`
(3) above the threshold, ordered by activation.

Encoding is selective and authored: an event is encoded only if its salience for that
resident clears `encode_threshold` (400), where salience is the event's base salience
adjusted by trait (`watchful` and `meticulous` add, `restless` subtracts) and by
`memory_participant_bonus` (100) when the resident was a participant rather than a
bystander. The store holds `live_cap` (120) chunks per resident and `cold_cap` (200)
summary lines.

**Where a simpler approach beats it.** For most of the cast, a plain salience-ranked
list with no activation function would look the same: the player cannot see the
difference between a memory that scored 3400 and one that scored 3100. The equation
earns its keep in two places, and only two: **recency weighting** (a thing said ten
minutes ago beats a thing said this morning, which a ranked list cannot express) and
**stochastic recall** (the same cue sometimes fails, which is what makes a witness
genuinely unsure rather than nominally unsure). If Ali wants to cut it, cut the
spreading-activation term and keep the base-level term and the noise. Cutting the
noise makes every character an oracle and the mystery collapses.

**The case that matters.** `rule_abdo_remembers_tray` is the episode's hinge. Abdo
encoded moving the tray on Wednesday at low salience, because to him it was furniture
maintenance. On Thursday he walks into the store room holding a new belief
(`f_tray_important`) whose tags overlap the memory's tags. The cue now clears the
threshold and he remembers: measured over seeds 1 to 40, with the room named he recalls on
40 of 40, and uncued at four hours on 0 of 40, scoring 347 milli below the line with 250 of
noise, 97 milli clear of the noise edge, so the memory is not a coin a noise draw flips. That sequence, belief then recall then
disclosure, is the clearest demonstration in the MVP that memory is doing work a flag could
not.

**Failure mode to watch.** Everyone remembering everything at the moment the plot
needs it, because the tag overlap is too generous. Keep the tag vocabulary small
(place, person, object, topic) and require an exact tag match to count toward overlap.

**Interface.**

```gdscript
class_name MemoryStore
func encode(actor: StringName, ev: StringName, salience: int,
            tags: Array[StringName], t: int) -> String
func activation(actor: StringName, memory: String, tags: Array[StringName], t: int) -> int
func retrieve(actor: StringName, tags: Array[StringName], t: int) -> Array[MemoryHit]
func reinforce(actor: StringName, memory: String, t: int) -> void
func forget(actor: StringName, policy: String) -> int
```

**Test.** Encode the same event for Abdo and for Rasha. Rasha recalls it hours later
without a cue; Abdo does not recall it until he is standing in the room holding the
belief. If both recall it equally, the salience model is wrong.

---

## 4. Structural causal models and the event graph

**Owns.** The event log and the edges between events. It is the only writer of the
record the investigation screen reads.

**Reads.** Every event every other system emits, with its declared cause. It never
reads world state to infer a cause afterwards; the cause is written by the emitter at
the moment of emission, because only the emitter knows which preconditions it actually
checked.

**Writes.** `EventRecord` rows (see `docs/02-event-and-causality.md`), forward and
backward edges, and compaction summaries.

**Must never.**
- Be read by the simulation to decide anything. The log is write-only from the
  simulation's point of view. The moment a rule reads the log, replay and compaction
  stop being safe.
- Record a cause it was not given. No post-hoc reconstruction of edges.
- Store a character's interpretation as fact. Beliefs are a separate store; the event
  log holds only what happened.
- Grow without bound. Section 22.5 is a hard requirement, not an aspiration.

**The MVP-honest version.** The structural causal model is a DAG of events with
authored rule provenance, not a system of equations. There is no do-calculus and no
algebraic counterfactual inference, and the game does not need them:

**Counterfactuals are answered by replay.** Because the simulation is deterministic from
a seed, asking what would have happened without one thing is exactly: load the save taken
before it, suppress that thing, re-run to the same horizon, diff the two logs.

The input is a **save and not a snapshot**. A snapshot carries state and `log_head` and
never the records (docs/04 invariant 9), so a replay from a snapshot alone has no history
to diff against. `ReplayDiff` is what the screen needs and nothing more: `only_in_baseline`
and `only_in_replay` as event ids, `first_divergence_t` as the second the two runs first
disagree, and `baseline_digest` and `replay_digest`, so a run that diverged and converged
again shows as such instead of as "no difference".

What is suppressed is a **mechanism**, named the way `eventRecord.mechanism` names it
(`rule_abdo_moves_tray@v1`), not an event id. An id is a name assigned at commit, and the
whole point of the replay is that the commits after the suppression differ, so an id is a
handle on the wrong thing while the authored mechanism is stable in both runs. The test
below suppresses a rule, which is the same statement.

The cost is a measurement and not a claim: `tests/perf/run_bench.gd` owns the day's budget,
a replay is one more day plus a diff, so it gets its own row there when the replay path
exists. The event graph gives the *explanation*; replay gives the *counterfactual*. Those
are different questions and play only asks the first one.

**Where a simpler approach beats it.** A plain flat log with a parent pointer per
event, and no graph at all, would cover almost all of the investigation screen: the
player follows one line back and one line forward. The graph earns its keep when a
cause has two parents (a letter that was both moved and forgotten) or when two chains
converge on one outcome, which is what the interesting episodes do. Keep the DAG, and
drop any thought of the weights being real probabilities: the weight on a contributing
factor is an authored share of that rule's own probability budget, there to be shown as
a sentence, never multiplied.

**Failure mode to watch.** A chain that is technically complete but unreadable: nine
links, five of them object bookkeeping. The fix is editorial. Every event carries a
`text` line written at emission, and the investigation screen shows the three or four
links with the highest salience plus a count of the rest.

**Interface.**

```gdscript
class_name CausalGraph
func record(ev: EventRecord) -> void
func chain(event: String, direction: StringName, depth: int) -> CausalChain
func between(from_t: int, to_t: int, filter: Dictionary) -> Array[String]
func counterfactual(snapshot: Dictionary, log: Array, suppress: String, horizon_t: int) -> ReplayDiff
func compact(policy: String) -> CompactResult
func explain_for_player(event: String) -> Array[ChainLine]
```

**Test.** Suppress `rule_abdo_moves_tray@v1` and confirm the letter is in the tray when
Yusra looks, that she never panics, and that the diff names exactly the events that
vanished, with `first_divergence_t` at the second the rule would have fired.

---

## 5. Discrete event simulation

**Two words, one thing each.** A **second** is the unit of simulated time: `t` counts them
and the day is 50,400 of them. A **step** is one advance of the clock to the next second
with something due, processing everything due there: a step is a moment the world moved, an
empty second is not one, and this day has 84 of them. `clock.advanced` is emitted once per
step, and it is structural, so it never counts as a story event (docs/02). The code's
identifiers still say tick where this doc says step, `tick()`, `tick_budget`, `TickResult`,
`decay_window_ticks`, and a name that says tick means a step.

**Owns.** The clock, the queue of scheduled things, and the order in which everything
happens. It is the only thing that advances time.

**Reads.** Scheduled activities from schedules, reactions queued by rules, plan steps
queued by the decision system, and the player's advance commands.

**Writes.** The current `t`, the event queue, and a `TickResult` naming what was
processed. It emits `clock.advanced` once per step, and that line is structural: it is the
clock recording that it ran, so it is bounded by the day's length and it never counts as a
story event. docs/02's bounding-the-log section defines the two kinds and carries the
numbers.

**Must never.**
- Iterate a frame loop. There is no per-frame update in the simulation, and the
  headless build has no frames at all.
- Mutate needs every step. Needs are a pure function of time and the last write, so
  decay is computed when a need is read, not when the clock moves. This is what keeps the
  day's story events bounded by what happens rather than by how long the day is; docs/02's
  bounding-the-log section carries the numbers and defines what a structural event is.
- Tie-break by insertion accident. Ordering is `(t, phase, priority, seq)`, a total
  order where `seq` is a monotonic counter, so two events at the same second always
  resolve the same way and a replay reproduces the order exactly.
- Let a step do unbounded work. A step processes at most 500 due items and then yields
  with `more_pending`, so the renderer never stalls. The item limit is not the work limit:
  one item that loops over the whole store can cost more than `tick_budget` on its own, so
  work that scales with state is sliced across steps inside its own window (section 2's
  decay pass) rather than done in one.

**The unit of time is one simulated second, stored as `int`** (docs/07 D1). Day 1
00:00:00 is second 0. Content is authored in minutes and the compiler multiplies by 60, so
a designer never types a large number, and a whole second cannot express the difference
between 09:18:10 and 09:18:40 without falling back on insertion order.

**The MVP-honest version.** A binary min-heap keyed on `(t, phase, priority, seq)`.
`phase` is the coarse stage inside a step: 0 perceive, 1 decide, 2 act, 3 consequence, so
everyone perceives a step's outcomes before anyone decides on them. `priority` is the
authored band inside the phase: 0 cancellation and invalidation, 1 scheduled activities,
2 reactions, 3 decay and maintenance. `tick()` pops everything due at the earliest time
and runs the settle pass, which fires conditional rules until quiescent, capped at 32
iterations, and forces quiescence with a logged diagnostic if it hits the cap.
`advance_to(t_max)` loops. `advance_to_next_notable(min_notability)` runs until an event
whose notability clears the threshold or an episode beat.

**Do not skip steps for speed.** The whole episode is 50,400 simulated seconds and costs about
2.7 ms, which is the measured 52.84 us per thousand simulated seconds: a per-second cost, not
a count of processed events, since the clock reaches the end of the day in 84 steps. A
fast-forward that stepped over a step the rules live on would buy a rounding error and lose the
day. Rules are evaluated at every step inside the loop, and the
settle pass runs on every second the clock processes, so a rule sees sixty opportunities where an
older design gave it one; the determinism suite in docs/04 is what proves sixty small advances end
at the same digest as one large one. `advance_to_next_notable` is for a viewer that wants to jump
between beats, never for running the day.

**Where a simpler approach beats it.** Nothing beats it here. The clock is the one
place where the named algorithm is load-bearing and must not be simplified: a
fixed-step update loop would make the world unrewindable, make counterfactuals
impossible, and cost a hundred times the work. If anything is cut for time, cut from
the other four.

**Failure mode to watch.** An event that schedules itself and re-queues in the same
second, producing an infinite loop the player experiences as a freeze. Every rule that
queues a reaction must queue it at least one step later, and the step budget is the
safety net.

**Second failure mode.** A queue that runs dry before the declared horizon. Nothing in
the data looks wrong: the schedules cover the day, the beats are plausible and every
reference resolves. But the clock stops at the last queued item, so the afternoon is
never simulated, no memory is encoded from it, the digest never covers it, and a test
that advances to the horizon passes while measuring a shorter day. The horizon is the
episode's; the queue serves it. docs/04 invariant 10 makes that testable, and
`validate_data.py` checks the authored half.

**Interface.**

```gdscript
class_name Clock
func schedule(at_t: int, phase: int, priority: int, payload: Dictionary) -> String
func cancel(schedule_id: String) -> bool
func now() -> int
func tick() -> TickResult
func advance_to(t_max: int) -> TickResult
func advance_to_next_notable(min_notability: int) -> TickResult
func pending_count() -> int
```

**Test.** Advance a full day with no interventions and assert the event count stays
under five thousand, the log ends at the same digest on two runs, and no single step
processed more than its budget.

---

## How the five compose in one step

This is the sequence the world state manager runs, and the only place all five meet.

1. The clock pops the due item. Time is now t.
2. World state applies the item effects, or asks the owning system to.
3. If the item was an action completion, the belief store works out who perceived it
   and updates them. Every confidence delta is an event.
4. The memory store encodes the event for participants and close bystanders whose
   salience clears the threshold.
5. The decision system is asked only about the residents whose plans this event
   invalidated, plus the actor. Not everyone. This is the whole performance story, and the
   set is computed by `invalidate(ev)` rather than guessed by the caller.
6. Rules fire from `data/world/rules.json` in priority order. Each queued reaction is
   scheduled in band 2, with a delay of at least one minute.
7. The causal graph already recorded every event in step 2, with the cause it was
   given, so it does no work here beyond indexing.
8. The episode director fires the beat that is due, commits `beat.fired`, checks outcome
   predicates, and may close the episode. Every authored beat is queued at its `at_t` when
   the episode opens, in the scheduled band. This is a queue item and not a poll: the clock is event-stepped,
   so a director that only checks on steps some other system caused will never notice the
   beats nobody else is around for, and the day ends when the queue runs dry.
   The scheduler also queues each block boundary, in the maintenance band. A boundary
   writes presence and commits nothing: it is derived from the authored day, so it has no
   cause the network can carry (docs/02).

The order is not arbitrary. Beliefs come before decisions, because a resident who
learns something this minute should be able to act on it this minute. Memory comes
after beliefs, because the thing worth remembering is usually the thing that just
changed a mind. The causal record is written at emission rather than reconstructed
afterwards, because only the emitter knows which preconditions it actually checked.

## The short version

If everything else in this document is lost, these five lines survive:

- **Decision** must read beliefs, never world state.
- **Belief** must never be written from world state.
- **Memory** must never retrieve what was not encoded, and must never invent a detail.
- **Causal record** must never be read by the simulation.
- **Clock** must never run a fixed step.

Three of the five can be simplified without the player noticing: the planner, the
posterior, and the activation equation. Two cannot: the clock and the causal record.
Those two are the game.

## Settled: retrieval cues, hard and soft

The belief document wants hard slot filtering on retrieval. The utility document accepts
that for the confidence axis but keeps soft matching for salience. They are not in
conflict, and averaging them would be wrong, so the interface supports both by role:

```gdscript
class_name MemoryStore
func retrieve(actor: StringName, cue: RetrievalCue, t: int) -> Array[MemoryHit]
class_name RetrievalCue
var hard: Array[StringName]   # filters candidates outright
var soft: Array[StringName]   # spreading activation, minus a mismatch penalty
```

A hard slot is a constraint the player or an authored line asserts as a detail, and it
must be decisive or the player cannot trust it. A soft slot is context the resident
supplies, and a near miss should still be able to win, because that is how
misattribution happens. The distinction is by who asserted the slot, not by weight,
which is why this is a resolution rather than a compromise. Keep hard slots to one or
two per cue or the filter becomes a lookup.

---

## Amended by docs/07

`docs/07-interface-divergences.md` compares this document with the three algorithm
documents on `main` and decides each conflict. Four decisions change what this document
says, and the body above is not yet rewritten to match:

- the clock is **integer seconds**, not minutes, still event-stepped (D1);
- goal scoring is the **multiplicative** form with MUST/WANT buckets, not additive terms (D3);
- the event record gains `mechanism`, `inputs`, `trace`, `provenance`, `visibility`, `cites`
  and `pin_refs`, and `salience` becomes `notability` (D5);
- **absences are events**: an expectation that passes its deadline commits
  `expectation_failed` (D7).

`data/schema/echo.schema.json` already carries all of this. The prose here is the next edit.
