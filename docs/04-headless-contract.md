# The headless contract

The simulation must run with no scene, no renderer, no audio server and no OS clock.
This is the whole interface. Anything the Godot layer needs that is not here should be
added here first, not worked around in the layer.

## What the layer may call

Eight calls. Nothing else is public.

```gdscript
class_name EchoSim

func create(episode_id: StringName, seed: int, config: Dictionary) -> EchoSim
func tick() -> Dictionary
func advance_to(t_max: int) -> Dictionary
func advance_to_next_notable(min_notability: int) -> Dictionary
func intervene(req: Dictionary) -> Dictionary
func snapshot() -> Dictionary        # a copy, and log_head only: the log is not in it
func restore(snap: Dictionary) -> void
func digest() -> String
```

Nine read-only queries, which never change state and never advance time:

```gdscript
func q_event(event_id: String) -> Dictionary
func q_events(filter: Dictionary) -> Array[Dictionary]
func q_chain(event_id: String, direction: StringName, depth: int) -> Dictionary
func q_belief(resident: StringName, fact: StringName) -> Dictionary
func q_beliefs(resident: StringName) -> Array[Dictionary]
func q_legality(req: Dictionary) -> Dictionary
func q_decision(decision_id: String) -> Dictionary
func q_episode() -> Dictionary
func q_contents(space_id: StringName) -> Array[Dictionary]
```

Seventeen entry points. If a screen needs an eighteenth, it is almost always one of
these with a different filter.

## Return shapes

`tick()` and the advance calls return the same object:

```
{ "t": 161,
  "events": ["ev:000411", "ev:000412"],
  "notable": true,
  "episode_closed": false,
  "more_pending": false }
```

`intervene()` returns:

```
{ "accepted": false,
  "reason_code": "unseen_dest",
  "reason": "You have not seen that place.",
  "event_id": null,
  "tokens_left": 3 }
```

A rejected intervention is not an error. It is a normal return with `accepted: false`
and a code the UI turns into a sentence. The codes are the keys of the intervention's
`failure_reasons` in the episode file, so the words come from the content, not the code.

`q_legality()` returns the same shape as a rejection, with `accepted: true` when the
intervention would work right now. The intervention UI calls it on every target so it
can grey out what cannot be done and explain why, without ever applying anything.

## Invariants the layer may rely on

1. **No floats in state, and none in a comparison that gates behaviour.** All continuous
   values are integers in thousandths, and `Snapshot.contains_float` refuses a snapshot
   that holds one. This is not pedantry: float rounding differs between the web export,
   iOS and the desktop test runner, and the moment one float enters state, replay and
   digest stop matching across platforms. A pure function may compute in float as long as
   it quantizes to an integer before the value is compared, stored or emitted; the goal
   product in docs/03 section 1 is the one place that does, and it is why the rule is
   written this way rather than as a blanket ban. The residue is a value that lands exactly
   on a quantization boundary on one platform and one milli-unit off on another. No
   invariant can prevent that; the decision suite's determinism test is what catches it,
   and a decision that depends on it is a content bug worth finding.
2. **No wall clock.** `t` only moves when the layer asks it to.
3. **No OS calls.** No file IO, no `Time`, no `OS`, no `Input`. The sim reads its data
   from dictionaries the layer hands it in `create`, and emits dictionaries.
4. **Time is monotone.** `t` never decreases, and `tick()` never returns events with a
   time before the previous step's.
5. **Ids are stable and never reused.** An event id refers to the same event forever,
   including after compaction, which is why tombstones exist.
6. **Queries are pure.** Calling any `q_` function a thousand times changes nothing,
   including the RNG streams.
7. **A snapshot is complete.** `restore(snapshot())` at any step produces a simulation
   that emits the same subsequent events as the original, and the same `digest()`.
8. **`digest()` is a function of state, not of history.** Two paths that reach the same
   state have the same digest. This is the test that catches accidental history
   dependence, which is the most common way a simulation stops being deterministic.
9. **The snapshot is a copy and does not contain the log.** `snapshot()` returns state
   plus `log_head`, never the log records, and every part of it is a deep copy, so a
   caller that edits or clears a field in it cannot change the simulation. This invariant
   is here because the opposite shipped for a while: `snapshot()` handed out the live log
   array, so a caller doing `snapshot["log"].clear()` emptied the simulation's own log and
   the investigation screen went blank for the rest of the run. The log is append-only and
   is written by the save layer, outside the simulation, through the log's own entry
   points; a snapshot is how state crosses the boundary and the log file is how history
   does.

10. **The run reaches the declared horizon.** `advance_to(clock_end_t)` leaves the clock
   inside the declared day's final minute and the log holding events from every quarter of
   it. The episode declares the day; the queue serves it. A run that ends at the last item
   that happened to be queued is a defect even when every authored block and beat is
   plausible, because the hours after that item contribute nothing to state, to memory or
   to the digest. The test advances a full day with no interventions and asserts both.

## The snapshot

```
{ "v": 1,
  "episode": "the_missing_letter",
  "seed": 20261207,
  "t": 161, "seq": 412,
  "streams": { "rule_sami_takes_letter": 3, "decide:sami": 17 },
  "residents": { ... },      // needs with last_update_t, space, held objects, plan
  "beliefs": [ ... ],
  "memories": [ ... ],
  "objects": { ... },        // space, container, holder, version
  "spaces": { ... },         // locked, blocked
  "relationships": [ ... ],
  "queue": [ ... ],          // (t, phase, priority, seq, payload)
  "log_head": "ev:000412",   // the log itself lives in its own append-only file
  "episode_state": { ... },  // beats fired, objective, tokens, outcome partials
  "interventions": [ ... ] }
```

`residents[].plan` is the chosen plan as the resident holds it: the goal it serves, the
plan template id, the remaining steps, and the second it was chosen. Its writer is named so
it has one: the decision system emits the plan inside the `resident.decided` event's
`effects`, and the world state manager applies it, which is the only path that writes a
resident's row (docs/03 rule 2). It is bounded by `plan_depth_cap`, so a plan cannot grow
past the depth the search was allowed to walk.

`streams` holds the counter per named RNG stream. That is what makes a restore exact:
the stream position is state, and forgetting it is the classic desync.

**Decision traces live beside the log, not in it and not in the snapshot.** A trace explains
one decision: the goals scored, the candidates, the terms that produced each score. That is
history in the same sense the log is, so it goes in the same append-only store, bounded by
the same retention tiers, and `explain(id)` returns an empty trace with a stated reason once
the tier that held it has been compacted away rather than returning a trace that looks like a
decision nobody scored. Traces are never in the snapshot and never in the digest: the digest
covers state, and the log and its head are already outside it (invariant 8, and the review
suite asserts that a changed head hashes the same). Putting traces in state would make every
decision a save-state change and every trace an entry in the hash, which is the same failure
as putting the log in the snapshot.

`log_head` rather than the log itself, and that is a rule rather than a size decision.
The log is append-only, it is the largest thing in the process, and it is the one part of
the world the simulation never reads back: mechanisms read world facts, never the log, so
a decision cannot depend on what has been retained. The save layer owns the log file: it
writes the snapshot, appends the log segment since the last save, and on load checks the
two against each other, where a mismatch is recoverable by replaying the segment.

Two consequences worth stating, because both were learned the hard way. A snapshot must be
a deep copy, not a view: the first version returned the live log array and a caller
clearing it emptied the simulation's log. And `log_head` is a watermark, the last id
written, not a count of records retained, because eviction and compaction leave gaps and a
gap is information (docs/02, event ids).

## Version and migration

`v` is the snapshot version. Bump it on any change to the shape, and keep a migration
per version in `sim/migrations.gd`. The GDD asks for versioned save data and migration
tests in 22.4; the test is: load the fixture save for each past version, assert the
digest after migration matches the recorded digest for that fixture.

## The contract tests

Seventeen checks any implementation can run headlessly. They are the definition of done
for the simulation, and they map onto section 29's acceptance criteria.

| # | Test | Passes when |
|---|---|---|
| 1 | determinism | two runs, same seed, no interventions: identical digest at every beat |
| 2 | restore | snapshot at t=18000 (five hours in), restore, run both to 50400: identical digest and event ids |
| 3 | intervention determinism | same seed plus the same intervention list, in order: identical digest |
| 4 | order independence | two interventions at different times produce the same digest regardless of the order the layer submits them, when their targets are disjoint |
| 5 | schedules run | with no interventions, every resident's space at each minute matches their schedule block |
| 6 | knowledge gating | no resident ever acts on a fact absent from their belief store; assert by scanning every event's `knowledge_used` against the belief snapshot at that step |
| 7 | belief gating | a resident who was not a perceiver and was not told never gains a belief about an event |
| 8 | chain completeness | every event with a non-null `cause.rule` has at least one `cause.direct` entry or comes from a rule marked `episode_seed: true`, which only a rule firing before the clock start may be |
| 9 | chain resolution | `q_chain` from any event returns a graph with no dangling ids, before and after compaction |
| 10 | compaction safety | run 30 sim-days, force compaction at every step boundary: digest unchanged versus no compaction |
| 11 | log bound | after 30 sim-days, retained records under the cap, and the pin set is non-empty |
| 12 | four interventions | each of the four player-facing types changes at least one outcome predicate versus the no-intervention run |
| 13 | three families | at least three outcome families are reachable by some intervention sequence, and none is reachable only by one specific sequence |
| 14 | save round trip | save, quit, load, and the next step emits the same event ids as the run without the save |
| 15 | pre-clock pass | with the episode's `pre_clock` block the `episode_seed` rule fires at that second and its presence and state are in the world at t=0; with the block removed the day starts clean at 0; and a block whose `at_t` disagrees with the seed rule, a seed rule with no block, a block with no seed rule, and a seed rule with `p_permille` below 1000 are each refused at load |
| 16 | content dump | `tests/dump_guards.gd` loads the content with no world and prints one row per guard term with the parser's own kind and fields; the dump exits non-zero when any guard fails to parse, and `data/validate_guards.py` refuses a dump that is stale, that names a rule the file does not have, that leaves a rule without a term, or that carries a kind no store can answer |
| 17 | referents | every name a rule uses resolves at load, and a name with no row is refused with the field and the value rather than the rule alone: a move's object, space and container; the resident and the fact in a belief; the resident and the need in a `need.delta`; both ends and the axis of a `rel.delta`; the rule a `queue` names; and in a guard every resident, space, object, fact, need, trait and relationship axis. `data/validate_data.py` is the content-side twin and reads the same fields |

## The content dump

A headless mode that loads the content and prints the compiled contract, with no world and no
window. It exists because the guard language has exactly one reader that decides what a term
means, and anything else that reads the same text is guessing at it: four guards sat for a week
reading a need id in attribute position, compiled to trait tests on attributes no resident has,
and passed every text check in the repository while three rules of the spine could never fire.

    godot --headless --path . --script res://tests/dump_guards.gd | tail -1 > build/guards.json

`tests/dump_guards.gd` builds the object with `GuardDump.of` and prints it, and that is the file CI
runs, not a sketch of it. `tail -1` is there because Godot writes its own startup lines; the script
prints the JSON and nothing else, and exits 1 when a guard does not parse, because a dump of a
guard nobody could read is worse than no dump. `build/` is ignored by git, so a committed dump
cannot go stale behind the content.

Shape. One row per term, and the fields are the parser's own, unmodified, so a `kind` here is the
kind the evaluator will see:

```json
{
  "rules": 26,
  "terms": [
    {"rule": "rule_rasha_is_awake", "index": 0, "kind": "time", "op": "==", "value": 30600,
     "authored_minutes": 510, "text": "t == 510"},
    {"rule": "rule_rasha_is_awake", "index": 1, "kind": "space", "who": "rasha",
     "space": "rasha_flat", "text": "rasha.space == 'rasha_flat'"}
  ],
  "problems": [],
  "kinds": ["space", "time"]
}
```

`rules` is how many rules were read, not a list of them; a rule's terms are the rows that name it.
`index` is the term's position in its guard, so a report can say which term it means. A negated
term carries its inner term under `term`, at the same depth the parser built it. `text` is the
words the author wrote, kept so a report can quote the guard instead of reconstructing it. `kinds`
is every distinct kind in the dump, added by the dump script so a validator can name a kind no
store can answer without walking the terms itself.

`data/validate_guards.py` reads `build/guards.json` and treats it as the authority on what each
term is; its own regular expressions are a pre-parse lint that catches a malformed file before the
parser sees it, and they say so in their own docstring.

A missing dump has two behaviours, because the two readers want opposite things from it. In CI, or
under `--require-dump`, a missing dump is an error: the authority is absent and a green run would
be a claim nobody checked. Locally it prints that the checks below are text-level only and exits
on what it did check, so a developer without a Godot build is not blocked by the absence. The
override is `CONTRACT_DUMP=<path>` for a dump written somewhere else.

## Where a guard string is read

Four readers today, and each is a place where one sentence is interpreted. The bug that started
this was two of them disagreeing while both passed.

| Reader | Reads | Decides |
|---|---|---|
| `sim/rules/guard_parser.gd` | the whole guard | the term the evaluator sees. The authority, and the dump is its output |
| `data/validate_guards.py` | guard and effect text, with regular expressions of its own |
| `data/validate_data.py` | `t == -N`, in two places | whether a rule is a pre-clock seed rule |
| `sim/content/reference_check.gd` | the same `t == -N` pattern, as a constant | whether the engine treats the rule as firing before the clock |

The direction is one reader: anything that needs to know what a term means asks the dump, and
anything that reads the text is a lint that cannot be the authority. The two `t == -N` readers and
the patterns in the validator are the queue. The validator carries no count of its own patterns:
that number changes with every edit and would be stale by the next one.

The sharp edge is the unit. The parser's time term is in seconds, so `t == -740` comes back as
`value: -44400` with `authored_minutes: -740` beside it. The other three readers see `-740`, the
number the author wrote. A test written from a validator's reading would encode minutes as the
truth and then disagree with the engine it was written to pin, so a test that touches a time term
reads the dump rather than the sentence.
