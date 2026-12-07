# AGENTS.md — rules for building Echo Worlds

Echo Worlds is a consequence simulation for iPhone and iPad, built in Godot 4.7.2
(GDScript, GL Compatibility renderer). This file is the working agreement for every
agent and human in this repo. It is rules, not design; the design lives in the docs in
section 9.

**Precedence.** For data, event and causality shapes the schema doc wins. For game
design the GDD wins. For process this file wins. If two authoritative docs disagree,
stop and report the conflict; do not pick a side quietly.

**Current state (7 Dec 2026).** The repo holds the pipeline proof (project, one scene,
headless tests, web export, Pages workflow), `tasks.md`, and all three algorithm docs.
There is no `data/` tree and no gameplay code. `tasks.md` is the work plan; this file is
how the work gets done. Do not restate task lists here, and do not tick a task because
code exists.

---

## 1. Non-negotiables

1. **Content is data.** Names, dialogue, facts, episodes, tuning numbers: data files.
   Code that special-cases a resident or an episode is a bug.
2. **The simulation is a library.** Everything under `sim/` runs headless: no `Node`, no
   scene tree, no window, no wall clock (GDD §22.1).
3. **Residents act on belief, never on truth.** Decision and cognition code receives a
   `Cognition` handle and a `DecisionContext`, never a `WorldState`.
4. **Interventions write world state and information availability only** — never a
   belief, goal or plan. Effects reach residents through perception
   (`utility-ai-goap.md` §5).
5. **Mechanisms read the world only through the recorded-read context**, so every causal
   edge is a read that happened, not a guess made afterwards (`causality-and-time.md`
   §3.2).
6. **Every meaningful event is recorded with its causes** before any screen reads it
   (GDD §11, §4.3).
7. **Determinism is strict.** A world state is a pure function of
   `(content_version, world_seed, intervention_ledger)` (`causality-and-time.md` §2.5).
8. **An interface change goes through the doc first.** Data, event and causality
   interfaces belong to the schema agent.

## 2. Repository layout

```
data/                 authored content and tuning. No code.
  residents/          one file per resident
  locations/  objects/  schedules/
  goals/  actions/    decision content: goal and action definitions
  episodes/           episode definitions, cast, beats, clues, outcomes, event network
  dialogue/           lines and variants keyed by speaker + proposition + band
  balance/            every tunable number, one file per subsystem
sim/                  pure simulation. No Node, no scene, no rendering.
  world/              WorldState (truth), fact ids, WorldReader
  clock/              Sim, SimQueue, SimRng: ticks, phases, settle pass, step API
  causal/             EventRecord, CauseEdge, CauseCtx, CausalLog, chain queries
  schema/             typed Resource classes for data and events, plus validators
  content/            ContentDb: the only loader for data/
  perception/         truth -> Evidence, attention rolls, trace discovery
  cognition/          Cognition facade, BeliefStore, MemoryStore, ListenerModel
  decision/           scoring, GOAP planner, action execution, DecisionContext
  interventions/      LedgerEntry, validation, application, traces
  narrative/          episode state, beats, outcome evaluation
  save/               serialisation, versioning, migration
scripts/  scenes/     presentation only: Godot nodes, UI, camera, input forwarding
tests/                headless tests, run by CI
tools/                headless validator, replay, static checks, run by CI
docs/                 the authoritative design (section 9)
```

Module directories follow the algorithm docs where they already name a path
(`sim/clock/`, `sim/causal/`, `sim/decision/`). Do not move files between modules as a
tidy-up; a move is a design change.

## 3. Data-driven rules

**Formats.** Typed Godot Resources (`.tres`) are the default for authored content,
because the algorithm docs already type goals, actions and event definitions as
`Resource` classes with `@export` fields. JSON is allowed only where a design doc
specifies it: the authored event network (`causality-and-time.md` §7.1) and save files.
No CSV, no YAML, no content embedded in a `.tscn`.

**Loading.** `sim/content/content_db.gd` is the only code that reads `data/`. It loads
once, validates, and hands typed objects to systems by constructor. Nothing else calls
`load()` or `preload()` on a data file. Systems never take a path.

**Resources are shared and therefore immutable at runtime.** Every resident that loads
the same goal `.tres` gets the same object. Runtime state (cooldowns, counters, last
chosen tick) lives in a sibling `RefCounted` owned by the resident
(`utility-ai-goap.md` §4.1).

**Tuning lives in `data/balance/`.** Every number a designer might change: decay
half-life, retrieval threshold, commitment multiplier, planner node cap, settle
iteration cap, axis weights, band cutoffs. A behaviour-changing number outside
`data/balance/` is a review failure. Event priorities and notability bases are authored
per event type, with the priority bands documented (`causality-and-time.md` §2.2, §3.7).

**Validation is code.** `tools/validate_data.gd` checks every data file against its
schema, and `tools/` also carries the event-network closure check (`causality-and-time.md`
§7.1) and the banned-pattern scan. All of it runs in CI and as headless tests.

**Banned outright, no exceptions:**

- A resident name, dialogue line, episode fact or balance number written in a `.gd` file.
- `if resident_id == &"..."`, or any branch on a specific content id.
- `Node`, `get_node`, `get_tree`, `SceneTree`, `Input` inside `sim/`.
- `Time.get_ticks_usec()`, `Time.get_unix_time_from_system()`, `Engine.time_scale`,
  `_delta`, or any wall-clock read inside `sim/`. Pause is a flag on the sim.
- `randi()`, `randf()`, or an unseeded `RandomNumberGenerator`. Randomness comes only
  from the named streams in `sim/clock/sim_rng.gd`, and only inside an event handler.
- Iterating an unordered container where order affects scheduling or tie-breaks. Sort by
  stable id; never let `Object.get_instance_id()` reach a decision.
- Comparing floats for equality in a rule that gates a discrete outcome. Gating values
  are integer milli-units (`causality-and-time.md` §2.7).
- Reading `user://`, `FileAccess` or `ConfigFile` outside `sim/save/` and `sim/content/`.
- An autoload referenced from `sim/`. Autoloads are presentation plumbing.
- Budgeting simulation work in milliseconds. Bound it in event, node and step counts.
- A new system without a schema entry, a data file, a test and a debug view.

## 4. Modularity

Each module owns its state and exposes one facade. Other modules call the facade or
subscribe to events. They do not read another module's fields or reach into its
collections.

| Module | Owns | Must never |
| --- | --- | --- |
| `sim/world` | truth: residents, objects, locations, facts, fact provenance | know about beliefs, decisions or UI |
| `sim/clock` | tick, event queue, phases, settle pass, RNG streams, step API | decide anything for a resident |
| `sim/causal` | event records, cause edges, notability, tiers, chain queries | interpret; interpretation belongs to belief |
| `sim/schema` | Resource classes, event and save shapes, validators | contain behaviour |
| `sim/content` | loading and validating `data/` | mutate content at runtime |
| `sim/perception` | truth -> Evidence, attention, trace discovery | decide for a resident |
| `sim/cognition` | belief cells, memory chunks, the Listener case file | read truth; write truth |
| `sim/decision` | scoring, planning, action choice, `DecisionContext` | read truth; mutate the world |
| `sim/interventions` | ledger, validation, application, traces | write beliefs, goals or plans |
| `sim/narrative` | episode state, beats, outcome evaluation | script individual residents |
| `sim/save` | serialise, version, migrate | invent state owned elsewhere |
| `scripts/`, `scenes/` | rendering, input, layout, camera | hold rules, or read truth to decide what the player knows |

**Dependency direction.** `presentation -> sim` only. Inside `sim`:

```
schema, world  <-  clock, causal, content, perception, cognition  <-  decision,
                   interventions, narrative  <-  save
```

Nothing depends upward; no module depends on `save`. Save depends on everyone's
`to_dict`/`from_dict`. A cross-module call pointing the wrong way is a design change:
write it down before writing it.

**How modules talk.**

1. **Facade calls** for synchronous questions: `cognition.think(key)`,
   `causal.chain(event_id, depth)`. One small facade class per module.
2. **Committed events** for "something happened": systems commit to `Sim`, subscribers
   react. `Sim` is a `RefCounted` owned by the game session and passed by constructor.
   No global singleton inside `sim/`.
3. **`CauseCtx`** for every read a mechanism makes of world state, so the edge is
   recorded at the moment of the read (`causality-and-time.md` §3.2).
4. **`DecisionContext`** for the decision layer: one read-only snapshot per think, built
   by perception from belief and memory, never from truth (`utility-ai-goap.md` §6).

**The truth wall.** Perception reads truth and produces `Evidence`. Cognition consumes
`Evidence`. Decision consumes `Cognition` and `DecisionContext`. The renderer reads truth
to draw where people and objects physically are, and reads `ListenerModel` to decide what
the player may know. Those are the only crossings; a new one needs a written reason.

**Proof, not promise.** The wall is enforced by the omniscience test: randomise truth,
hold perception and RNG fixed, assert identical decisions (`belief-and-memory.md` §11).
The causal read rule is enforced by `CauseCtx` being the only world reader a mechanism
receives.

**One tick, four phases.** PERCEIVE, DECIDE, ACT, CONSEQUENCE, then a capped settle pass.
Only ACT writes world state. A module that writes world state outside ACT is a bug, not a
shortcut (`causality-and-time.md` §2.3).

## 5. Canonical interfaces

The **simulation schema agent owns the data, event and causality interfaces**: the
Resource classes in `sim/schema/`, the event record, the cause edge, the intervention
ledger entry, the save envelope, and the validators. Its doc is authoritative for those
shapes (path: section 10).

- Code follows the schema doc. A field the schema lacks is added to the schema doc first,
  in its own commit; the code change follows.
- The algorithm docs are proposals for shapes and decisions for behaviour. Where a shape
  disagrees with the schema doc, the schema doc wins and the algorithm doc is corrected.
  Where behaviour disagrees with the algorithm doc, the doc wins until it is amended.
- Each algorithm owner owns their module's parameters and reports conflicts rather than
  editing another owner's doc.
- Renaming an interface touches the schema doc, the code and the tests in one commit.

## 6. How to add a feature

In order. Steps 1-3 are doc and data; no gameplay code before step 4.

1. **Read** the GDD section, the algorithm doc for the module, and `tasks.md` for the
   task ID. If no task covers it, add one; never renumber existing IDs.
2. **Write the decision down** if it changes a shape, a rule or saved state: the module
   doc or an ADR in `docs/adr/`. Save-shape changes bump the save version here.
3. **Define the data**: schema class, data file under `data/`, validator rule. Run
   `tools/validate_data.gd`.
4. **Build the system** in its module behind its facade: no content literals, no truth
   reads outside perception, no global RNG, world writes only in ACT.
5. **Test it headless**: the behaviour, determinism (same seed twice), save round trip,
   and, if it touches decisions, the omniscience test.
6. **Expose it in the debug view** (GDD §23): state, inputs, scores, rejections, and the
   chain it produced. A system a designer cannot see is a system nobody can tune.
7. **Wire the presentation**: scenes and scripts only, no rules.
8. **Check the phone**: 390x844, readable without zooming, screenshot attached to the
   report. iPad at 1024x1366 for layout work, never instead of the phone.
9. **Update the docs** you invalidated, then commit. One change, one commit, message says
   what changed and why.

## 7. Definition of done

CI enforces the first five; a reviewer enforces the rest.

- `godot --headless --path . --import` succeeds with no new errors.
- `godot --headless --path . --script res://tests/run_tests.gd` exits 0 with the new
  tests included.
- `tools/validate_data.gd` passes: schema, event-network closure, no banned pattern.
- The web export builds (CI's smoke test that the project still loads).
- Replay matches: `tools/replay.gd` from the same seed and ledger reproduces the event
  log.
- New behaviour has a test that fails without the change.
- Determinism: two runs from the same seed match, and still match after save and restore.
- Omniscience: no resident decision changes when truth is randomised under fixed
  perception.
- No resident ever acts on a fact outside its belief set, asserted over a long run.
- Debug view shows the new state.
- Phone-width check at 390x844 with a screenshot.
- Save-shape changes carry a version bump and a migration test.
- Docs updated: module doc, ADR, and `tasks.md` checkboxes for what actually shipped.

## 8. Working in this repo

- `main` is the trunk. Small commits, real messages, no force pushes, no history rewrite.
- Push with the vault login named `GitHub push token - delivery repo`: copy it with
  `vault write-file`, use a temporary credential store file, delete the file afterwards,
  never print the secret. `git remote add` is blocked in the build sandbox, so pass the
  URL on the command line.
- Never commit secrets, `build/`, `.godot/`, or a second copy of `.agents/skills/`.
- Never edit another agent's doc to win an argument. Report the conflict.
- Never claim a task is done because code exists. Checkboxes follow green CI and a
  screenshot, not intent.
- The web build is an inspection channel for the owner, not a supported platform
  (`tasks.md` M0-04). No web-only features, no web-only code paths.

## 9. Where the design lives

| Doc | Owns |
| --- | --- |
| GDD v0.1 (7 Dec 2026) | the game: pillars, loop, screens, scope, §29 acceptance |
| `tasks.md` | the work: milestones, task IDs, dependencies, first-playable marking |
| `docs/algorithms/belief-and-memory.md` | belief cells, evidence and credibility, decay and bands, memory chunks and activation, the three-layer split, the Listener case file |
| `docs/algorithms/utility-ai-goap.md` | decision loop, axis vocabulary, curves, inertia, goals and plans, the utility/planner handoff, intervention-to-axis mapping |
| `docs/algorithms/causality-and-time.md` | tick and queue, phases and settle pass, determinism and RNG streams, the event record, the read rule, epistemic levels, traces, the ledger, tiering and pins |
| the schema doc (section 10) | *not landed*: canonical data, event, causal and save interfaces |
| `README.md` | how to run, export, test and deploy |
| `AGENTS.md` | this file: process, boundaries, gates |

A decision that is not in one of these is not decided. Put it in the right doc, not in a
code comment.

## 10. Open questions

Unresolved as of 7 Dec 2026. Do not guess an answer in code: ask, or write the answer
here first.

1. **Tick length is stated two ways.** `causality-and-time.md` §2.1 says one tick is one
   simulated second (integer, 86,400 per day); `utility-ai-goap.md` §2 says one tick is
   10 simulated seconds. The clock is the causality doc's to define, so 1 second is the
   working answer, but the decision loop's cadence (heartbeat, one think per tick per
   resident) has to be restated against it before `sim/clock` is built.
2. **The GDD is not in the repo.** The most authoritative doc lives only in chat
   attachments. Does it go to `docs/gdd.md`, and does the versioned copy replace the
   attachment?
3. **The schema doc has not landed**, so its path is unknown. Section 5 names it as
   authoritative without a location; the schema agent's first commit should fix the path
   and name.
4. **`.tres` versus JSON.** `.tres` is the default here; the causality doc authors the
   event network as JSON. Confirm the split with the schema agent before the content
   loader is written, so there is one rule rather than two.
5. **Pins and digest citations need a schema home.** `causality-and-time.md` §7.2 asks
   for a `cites` field on memory digests and a pin count per resident. That shape belongs
   to the schema doc, not to the memory module, and both docs currently claim a piece of
   it.
6. **Where tuning numbers live: one `data/balance/` file per subsystem, or per
   resident?** Per subsystem is the default here; per resident risks the same parameter
   drifting in six places.
7. **Intervention limits are undecided** (GDD §28: resource, opportunity or episode
   rule). `tasks.md` M1-09 owns it; `sim/interventions` cannot be finished before then.
8. **Localization timing.** "No hardcoded text" applies from day one, but whether string
   tables exist in the MVP or only stable ids until M5-15 is not settled.
9. **Does a red Pages deploy block a merge?** It currently fails at its last step until
   Pages is enabled in repo settings. Decide whether that is a gate or a report.
