# AGENTS.md — rules for building Echo Worlds

Echo Worlds is a consequence simulation for iPhone and iPad, built in Godot 4.7.2
(GDScript, GL Compatibility renderer). This file is the working agreement for every
agent and human in this repo. It is rules, not design; the design lives in the docs in
section 10.

**Precedence.** For data, event, causality and algorithm shapes the simulation docs
(`docs/01`-`docs/07`) win. For game design the GDD wins. For process this file wins. If
two authoritative docs disagree, stop and report the conflict; do not pick a side
quietly.

**The gate was passed on 7 December 2026.** Ali approved the art direction at 18:44 (flat
geometry as the base, the paper shader as the target, painted pieces later) and the twelve
interface decisions in `DECISIONS.md` at 18:45 with "all good". The contracts in
`docs/01`-`docs/07` are therefore binding on implementation, and implementation is running.
A later change to one of the twelve decisions goes through `docs/07-interface-divergences.md`
first, then `DECISIONS.md`, then the code.

**Current state (7 Dec 2026).** `main` holds the pipeline proof (project, the scene, the
art test scene, headless tests, web export, Pages workflow), `tasks.md`, the three
algorithm docs under `docs/algorithms/`, the simulation model (`docs/README.md`,
`docs/01`-`docs/07`, `DECISIONS.md`, `docs/art-direction.md`) and the whole `data/` tree,
merged as PR #1 at 90b1412. There is no gameplay code: `sim/` holds only the pipeline
proof's `world_state.gd`. Implementation has started against these contracts (see
the precedence block above).

---

## 1. Non-negotiables

1. **Content is data.** Names, dialogue, facts, episodes, tuning numbers: data files.
   Code that special-cases a resident or an episode is a bug.
2. **The simulation is a library.** It runs headless: no scene, no renderer, no audio
   server, no OS clock (`docs/04`).
3. **The presentation layer calls only the seventeen entry points** in `docs/04`. If a
   screen needs an eighteenth, the contract changes first.
4. **Residents act on belief, never on truth.** Decision and cognition code receives
   belief and memory handles, never the world state.
5. **Interventions write world state and information availability only** — never a
   belief, goal or plan. Effects reach residents through perception
   (`utility-ai-goap.md` §5, `docs/07` D12).
6. **Mechanisms read the world only through the recorded-read context**, so every causal
   edge is a read that happened, not a guess made afterwards (`docs/02`,
   `causality-and-time.md` §3.2).
7. **No floats in simulation state or in a snapshot.** Continuous values are integers in
   thousandths (`docs/04` invariant 1).
8. **Determinism is strict.** A world state is a pure function of
   `(content_version, world_seed, intervention_ledger)`, and `digest()` is a function of
   state, not history.
9. **An interface change goes through the doc first.** `docs/01`-`docs/04` own the data,
   event, causality and headless contracts.

## 2. Repository layout

```
data/                 authored content and tuning. No code except the validators.
  schema/echo.schema.json        the machine contract, 23 definitions
  world/                         traits, needs, goals, plans, actions, rules, facts,
                                 residents, relationships, locations, spaces, objects,
                                 schedules
  episodes/<episode>.json        cast, beats, clues, interventions, outcome families
  episodes/<episode>.event_network.json   authored, static, type-level causal network
  validate_data.py  validate_network.py   run both after any edit
sim/                  the headless simulation. No Node, no scene, no OS.
  echo_sim.gd         the only public surface: the seventeen entry points of docs/04
  world/              world state, fact ids, fact provenance, spaces
  clock/              Clock, SimQueue, RNG streams: ticks, phases, settle pass
  causal/             event records, cause edges, notability, tiers, chain queries
  model/              typed loaders for data/ and the validators' Godot-side mirror
  content/            ContentDb: the only loader for data/
  perception/         truth -> evidence, attention rolls, trace discovery
  cognition/          belief store, memory store, Listener case file
  decision/           scoring, planner, action execution, decision context
  interventions/      ledger, legality, application, traces
  narrative/          episode state, beats, outcome evaluation
  save/               snapshot, restore, version, migration
scripts/  scenes/     presentation only: Godot nodes, UI, camera, input forwarding
tests/                headless tests, run by CI
tools/                headless replay and static checks, run by CI
docs/                 the authoritative design (section 10)
```

Module directories follow the class names and paths the docs already use (`sim/clock/`
for `Clock` and `SimQueue`, `sim/causal/` for the event record). Do not move files
between modules as a tidy-up; a move is a design change.

## 3. Data-driven rules

**Format.** Simulation content is JSON under `data/`, validated against
`data/schema/echo.schema.json`. That is settled, and it is the same rule as "content is
data with a schema": the schema is a JSON Schema file, so the content is JSON. Typed
GDScript classes exist to load and hold it (`sim/model/`), not to be authored.

**Where `.tres` is allowed.** Engine-side presentation assets only: scenes, materials,
themes, audio buses, import settings. Never simulation content, never a goal, a fact, a
resident or an episode. A `.tres` that a system reads as game content is a review
failure.

**Loading.** `sim/content/content_db.gd` is the only code that reads `data/`. It loads
once, validates, and hands typed objects to systems. Nothing else calls `load()` or
`preload()` on a data file, and no system takes a path. Inside the simulation, data
arrives as dictionaries through `EchoSim.create(episode_id, seed, config)`.

**Tuning lives in `data/`.** Every number a designer might change: decay half-life,
retrieval threshold, commitment multiplier, planner node cap, settle iteration cap, axis
weights, band cutoffs, notability bases, priority bands. A behaviour-changing number
written in a `.gd` file is a review failure. The values that are still open are named in
`docs/README.md`.

**Validation is code, and it runs first.** `python3 data/validate_data.py` checks that
every id resolves, that schedules cover the clock without gaps, that every resident holds
at least one wrong belief, and that the content counts match GDD §24.
`python3 data/validate_network.py` checks the event network, including the closure rule
that no path reaches a relationship change without an interpretation in it. Both run in
CI and before any content commit.

**Banned outright, no exceptions:**

- A resident name, dialogue line, episode fact or tuning number written in a `.gd` file.
- `if resident_id == &"..."`, or any branch on a specific content id.
- `Node`, `get_node`, `get_tree`, `SceneTree`, `Input`, `OS`, `Time`, `FileAccess` inside
  `sim/`.
- A `float` in simulation state or in a snapshot. Integers in thousandths.
- `randi()`, `randf()`, or an unseeded `RandomNumberGenerator`. Randomness comes only
  from the named streams (`sim/clock/`), and only inside an event handler.
- Iterating an unordered container where order affects scheduling or tie-breaks. Order is
  `(t, phase, priority, seq)`; never let `Object.get_instance_id()` reach a decision.
- A reaction that re-queues into its own tick, or a rule that can fire unbounded inside
  the settle pass. Queue at least one tick later; the 32-iteration cap is a safety net,
  not a licence.
- Budgeting simulation work in milliseconds. Bound it in events, nodes and steps: 500 due
  items per tick, then yield with `more_pending`.
- A new system without a schema entry, a data file, a contract test and a debug view.
- An autoload referenced from `sim/`. Autoloads are presentation plumbing.

## 4. Modularity

Inside the simulation, each module owns its state and exposes one facade; modules call
the facade or subscribe to committed events. Outside the simulation there is exactly one
surface: `EchoSim`.

**The headless contract (`docs/04`).** Eight calls (`create`, `tick`, `advance_to`,
`advance_to_next_notable`, `intervene`, `snapshot`, `restore`, `digest`) and nine pure
queries (`q_event`, `q_events`, `q_chain`, `q_belief`, `q_beliefs`, `q_legality`,
`q_decision`, `q_episode`, `q_contents`). Screens read through the queries and act
through `intervene`. A screen that needs different data almost always needs one of these
with a different filter, not a new back door.

| Module | Owns | Must never |
| --- | --- | --- |
| `sim/world` | truth: residents, objects, spaces, facts, fact provenance | know about beliefs, decisions or UI |
| `sim/clock` | `t`, queue, phases, settle pass, RNG streams, advance API | decide anything for a resident |
| `sim/causal` | event records, cause edges, notability, tiers, chain queries | interpret; interpretation belongs to belief |
| `sim/model` | typed loading of `data/`, mirrored validation | contain behaviour |
| `sim/content` | reading `data/` once and handing it over | mutate content at runtime |
| `sim/perception` | truth -> evidence, attention, trace discovery | decide for a resident |
| `sim/cognition` | belief rows, memory chunks, the Listener case file | read truth; write truth |
| `sim/decision` | scoring, planning, action choice, decision context | read truth; mutate the world |
| `sim/interventions` | ledger, legality, application, traces | write beliefs, goals or plans |
| `sim/narrative` | episode state, beats, outcome evaluation | script individual residents |
| `sim/save` | snapshot, restore, version, migration | invent state owned elsewhere |
| `scripts/`, `scenes/` | rendering, input, layout, camera | hold rules, or read truth to decide what the player knows |

**Dependency direction.** `presentation -> EchoSim -> modules`. Inside the simulation:

```
world, model  <-  clock, causal, content, perception, cognition  <-  decision,
                  interventions, narrative  <-  save
```

Nothing depends upward; no module depends on `save`. Save depends on everyone's
snapshot contribution. A cross-module call pointing the wrong way is a design change:
write it down before writing it.

**How modules talk.**

1. **Facade calls** for synchronous questions inside the sim.
2. **Committed events** for "something happened": systems commit to the clock, subscribers
   react. The clock is a `RefCounted` owned by the session and passed by constructor. No
   global singleton inside `sim/`.
3. **The recorded-read context** for every read a mechanism makes of world state, so the
   edge is written at the moment of the read (`docs/02`).
4. **The decision context** for the decision layer: one read-only snapshot per think,
   built by perception from belief and memory, never from truth (`utility-ai-goap.md` §6).

**One tick, four phases.** 0 perceive, 1 decide, 2 act, 3 consequence, then a settle pass
capped at 32 iterations that forces quiescence and logs a diagnostic if it hits the cap.
Only ACT writes world state. A module that writes world state outside ACT is a bug.

**The unit of time is one simulated second, stored as `int`** (`docs/03` §5, `docs/07`
D1). Day 1 00:00:00 is tick 0. Content is authored in minutes and compiled by ×60. The
utility doc's ten-second tick is not a clock: it is a decision heartbeat event scheduled
in the queue, and the five-minute heartbeat is the plan-staleness floor (`docs/07` D2).

**The truth wall.** Perception reads truth and produces evidence. Cognition consumes
evidence. Decision consumes belief and memory. The renderer reads truth to draw where
people and objects physically are, and reads the Listener case file to decide what the
player may know. Those are the only crossings; a new one needs a written reason.

**Proof, not promise.** The wall is enforced by the omniscience test: randomise truth
under fixed perception and RNG, assert identical decisions. The causal read rule is
enforced by the recorded-read context being the only world reader a mechanism gets. Both
are contract tests in `docs/04`.

## 5. Code shape: no god files

A file is one responsibility and one type. That is enforced, not advised.

**The ceiling: 300 physical lines per `.gd` file**, comments and blank lines included.
One line of justification: the largest class sketch in `docs/algorithms/` is about sixty
lines, so 300 is five times what the design asks for and about what a reviewer reads in
one pass before scrolling starts costing attention.

- **One type per file, named after it.** A file declares at most one `class_name`, and the
  filename is that class in snake_case: `class_name SimQueue` lives in `sim_queue.gd`. An
  inner `class` counts as a second type and is a violation. Enums and constants do not
  count.
- **One responsibility per file.** If the doc comment needs "and" to describe the file, it
  is two files. A scene script (`extends Control`, no `class_name`) is one screen or one
  widget, named after its scene.
- **CI fails the build over the ceiling.** `tools/check_code_rules.sh` fails on any `.gd`
  above 300 lines, on a second `class_name`, on a filename that does not match its class,
  and on the banned patterns in section 3. It runs with the headless tests, before the
  export.
- **The escape hatch is a split, never a waiver.** No waiver comments, no `# noqa`, no
  allowlist, no "temporary". A file that goes over is split in the same commit that took
  it over, and a reviewer who finds a waiver comment treats it as a failing check.
- **Data files are exempt.** `data/**/*.json` is content, not code: it is bounded by
  `data/schema/echo.schema.json` and the validators, and splitting a schedule table to
  satisfy a line count would be vandalism. Generated files are the only other exemption: a
  "generated, do not edit" header plus the committed generator. Nothing else.

**What a split looks like here**, since `sim/` has obvious candidates:

- `sim/echo_sim.gd` is a facade. If it passes the ceiling, the nine `q_` queries move to
  `sim/echo_sim_queries.gd` and the facade keeps the eight calls. Never a longer facade.
- `sim/clock/` is already `clock.gd`, `sim_queue.gd`, `sim_rng.gd`. If `clock.gd` grows,
  the settle pass becomes `settle_pass.gd`.
- `sim/causal/` is `event_record.gd`, `cause_edge.gd`, `causal_log.gd`; chain traversal
  becomes `chain_query.gd` the day the log starts doing it.
- `sim/decision/` is four files by design: scoring, planner, action execution, decision
  context.
- `sim/model/` is one loader per entity family (residents, schedules, facts), never one
  `data_loader.gd`.
- `sim/narrative/` splits episode state from outcome evaluation.
- `scripts/`: one screen per file. A `main.gd` that draws the world, the profile and the
  timeline is three files and a scene that parents them.

## 6. Canonical interfaces

The **simulation model docs own the contracts**: `docs/01` the world data schema,
`docs/02` the event and causality record, `docs/03` the five algorithms as interfaces,
`docs/04` the headless contract and its contract tests, `docs/07` the interface
divergences and which side wins.

- Those docs are canonical and on `main`. They are contracts for planning, review and
  data; implementation still waits for Ali's sign-off (precedence, above).
- Code follows them. A field or entry point the docs lack is added to the doc first, in
  its own commit; the code change follows.
- The three `docs/algorithms/` documents are proposals for shape and decisions for
  behaviour. `docs/07` records where they lost to the model and where the model was
  amended. Where a shape disagrees, `docs/01`-`docs/04` win; where behaviour disagrees,
  the algorithm doc wins until it is amended.
- Each algorithm owner owns their module's parameters and reports conflicts rather than
  editing another owner's doc.
- Renaming an interface touches the doc, the code and the tests in one commit.
- Do not edit PR #1's branch from another task. Report what needs changing.

## 7. How to add a feature

In order. Steps 1-3 are doc and data; no gameplay code before step 4.

1. **Read** the GDD section, the owning doc, and `tasks.md` for the task ID. If no task
   covers it, add one; never renumber existing IDs.
2. **Write the decision down** if it changes a shape, a rule or saved state: the owning
   doc or an ADR in `docs/adr/`. Snapshot-shape changes bump the save version here.
3. **Define the data**: schema entry, JSON file under `data/`, validator rule. Run
   `python3 data/validate_data.py` and `python3 data/validate_network.py`.
4. **Build the system** in its module behind its facade: no content literals, no truth
   reads outside perception, no global RNG, world writes only in ACT, integers only. One
   algorithm at a time, with its validation and its tests, before the next one starts.
5. **Test it headless**: the behaviour, determinism (same seed twice), snapshot round
   trip, digest equality, and, if it touches decisions, the omniscience test.
6. **Expose it in the debug view** (GDD §23): state, inputs, scores, rejections, and the
   chain it produced. A system a designer cannot see is a system nobody can tune.
7. **Wire the presentation** through the seventeen entry points only.
8. **Check the phone**: 390x844, readable without zooming, screenshot attached to the
   report. iPad at 1024x1366 for layout work, never instead of the phone.
9. **Update the docs** you invalidated, then commit. One change, one commit, message says
   what changed and why.

## 8. Definition of done

CI enforces the first six; a reviewer enforces the rest.

- `godot --headless --path . --import` succeeds with no new errors. Run it before the
  tests after a pull: a script run without it can load a stale class cache, and a commit
  that adds a `class_name` then reports fewer suites with no failures instead of an error.
- `godot --headless --path . --script res://tests/run_tests.gd` exits 0 with the new
  tests included.
- `python3 data/validate_data.py`, `python3 data/validate_network.py` and
  `python3 data/validate_guards.py` pass. The last one checks that every rule guard term
  has something that can produce it, because a guard nothing writes is a rule that can
  never fire while the day still runs green.
- `tools/check_code_rules.sh` passes: no `.gd` over 300 lines, one type per file named
  after it, and the banned patterns (no floats, no wall clock, no OS calls, no content
  literals in `sim/`).
- The web export builds (CI's smoke test that the project still loads).
- Replay matches: same seed and ledger reproduces the same event log and the same digest.
- New behaviour has a test that fails without the change.
- **An algorithm lands as one unit: implementation, its own validation, and its tests, in
  one commit.** Tests cover the happy path and the edge cases that actually exist for that
  algorithm: empty input, a single element, contradictory or missing inputs, a value sitting
  exactly on its boundary, eviction or capacity pressure, and a snapshot taken
  mid-operation. The invariant that algorithm must never break is asserted in a test, not
  described in prose: decision never reads truth, the clock never loses its order, belief
  never leaves its bands, retrieval respects its hard slots, a causal edge only ever comes
  from a recorded read. The happy path alone is not done. Algorithms go in one at a time,
  each finished and tested before the next starts.
- **An algorithm passes an independent review, by someone who did not write it, hunting
  logic errors and performance defects.** The review looks for the failures this codebase
  will actually produce: ordering that is not deterministic, float drift where integers are
  the contract, unbounded growth in the log or in memory, allocation inside a tick,
  quadratic behaviour that only shows up at realistic event counts, and code that
  contradicts `docs/01`-`docs/07`. When the review finds something the tests missed, the
  missing test is written before the fix, and it fails first.
- Determinism: two runs from the same seed match, and still match after snapshot and
  restore.
- Omniscience: no resident decision changes when truth is randomised under fixed
  perception.
- No resident ever acts on a fact outside its belief set, asserted over a long run.
- Debug view shows the new state.
- Phone-width check at 390x844 with a screenshot.
- Snapshot-shape changes carry a version bump and a migration test.
- Docs updated: owning doc, ADR, and `tasks.md` checkboxes for what actually shipped.

## 9. Working in this repo

- `main` is the trunk. Small commits, real messages, no force pushes, no history rewrite.
- Push with the vault login named `GitHub push token - delivery repo`: copy it with
  `vault write-file`, use a temporary credential store file, delete it afterwards, never
  print the secret. `git remote add` is blocked in the build sandbox, so pass the URL on
  the command line.
- Never commit secrets, `build/`, `.godot/`, or a second copy of `.agents/skills/`.
- Never edit another agent's doc to win an argument. Report the conflict.
- Never claim a task is done because code exists. Checkboxes follow green CI and a
  screenshot, not intent.
- The web build is an inspection channel for the owner, not a supported platform
  (`tasks.md` M0-04). No web-only features, no web-only code paths.

## 10. Where the design lives

| Doc | Owns |
| --- | --- |
| GDD v0.1 (7 Dec 2026) | the game: pillars, loop, screens, scope, §29 acceptance |
| `tasks.md` | the work: milestones, task IDs, dependencies, first-playable marking |
| `docs/README.md` | the model's reading order, the data inventory, what is settled and what is open |
| `docs/01-world-data-schema.md` | every entity, the conventions, the predicate and effect language |
| `docs/02-event-and-causality.md` | the event record, how a cause is written, log bounding, what the investigation screen reads |
| `docs/03-five-algorithms.md` | utility AI, beliefs, memory, causal models and the clock: what each owns, reads, writes, must never do |
| `docs/04-headless-contract.md` | the seventeen entry points, the invariants, the snapshot, the contract tests |
| `docs/05-the-missing-letter.md` | the first episode: what happened, who knows what, the four interventions, four outcome families |
| `docs/06-where-the-gdd-is-wrong.md` | ten places the GDD contradicts itself or will not work, and the fix |
| `docs/07-interface-divergences.md` | every conflict between the algorithm docs and the model, which side won, and why |
| `DECISIONS.md` | the twelve interface decisions on one screen, what is settled, what is still open, and what a yes means |
| `docs/art-direction.md` | palette, shape rules at 390px, framing, per-treatment reachability, asset list, grey-box acceptance |
| `docs/algorithms/belief-and-memory.md` | belief cells, evidence and credibility, decay and bands, memory activation, the three-layer split |
| `docs/algorithms/utility-ai-goap.md` | decision loop, axis vocabulary, curves, inertia, goals and plans, the handoff, intervention-to-axis mapping |
| `docs/algorithms/causality-and-time.md` | tick and queue, phases and settle pass, determinism and RNG streams, the read rule, epistemic levels, traces, the ledger, tiering and pins |
| `README.md` | how to run, export, test and deploy |
| `AGENTS.md` | this file: process, boundaries, gates |

All of the above are on `main` as of 90b1412. A decision that is not in one of these is
not decided. Put it in the right doc,
not in a code comment.

## 11. Open questions

Unresolved as of 7 Dec 2026. Do not guess an answer in code: ask, or write the answer
here first.

1. **The GDD is not in the repo, and stays out by default.** This repo is public, so the
   GDD is not committed unless Ali says he wants it published. Agents receive it as an
   attachment instead. If it is ever committed, it goes to `docs/gdd.md` and that copy
   replaces the attachment as the version of record.
2. **Tuning constants are open by design.** `docs/README.md` names three model questions
   still open (does the planner search or only validate authored templates; does the
   posterior run for every fact or only the four that are the mystery; the value of every
   tuning constant). Each is one integer or one flag, and each is named where it appears.
   They stay open until playtesting, so do not harden a guess into a rule.
3. **Localization timing.** "No hardcoded text" applies from day one, but whether string
   tables exist in the MVP or only stable ids until `tasks.md` M5-15 is not settled.
4. **Does a red Pages deploy block a merge?** It currently fails at its last step until
   Pages is enabled in repo settings. Decide whether that is a gate or a report.
