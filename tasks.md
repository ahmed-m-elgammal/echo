# Echo Worlds — Task List

End-to-end build plan for the consequence-simulation game described in the GDD (v0.1, 7 Dec 2026).

**Repo:** `github.com/ahmed-m-elgammal/echo`. As of 7 Dec 2026 it holds the Godot 4.7.2 pipeline, the Pages deploy workflow and the first algorithm design docs; this file is the plan, not a record of finished work. Task status lives in the checkboxes here and nowhere else.

**How to read this file**

- Task IDs are stable. Never renumber; add `M4-17a` if something appears late.
- One line per task: ID, checkbox, the outcome it produces, its dependencies.
- `FP` marks a task that is required for the §29 **first playable**. Everything unmarked comes after it.
- Dependencies name task IDs. A task with no `deps` can start immediately once its milestone opens.
- Sizing is rough and assumes one engineer plus a part-time artist/designer. It is not a schedule commitment.

---

## Milestone index

| # | Milestone | Rough sizing | First playable? |
|---|---|---|---|
| M0 | Repo, engine, and a live preview build | 2–3 days | yes (all) |
| M1 | Canonical model: world data, event record, algorithm interfaces | 4–6 days | yes (most) |
| M2 | Simulation core: time engine, residents, beliefs, memory, causality | 2–3 weeks | yes (all) |
| M3 | First playable: screens and §29 acceptance | 2–3 weeks | yes (all) |
| M4 | Vertical slice: locked art direction, one episode at final quality | 4–6 weeks | no |
| M5 | MVP production: content, tuning, iPad depth, modes | 6–8 weeks | no |
| M6 | Release readiness: accessibility, devices, iOS build, store | 3–4 weeks | no |
| M7 | Launch | 1 week | no |
| M8 | Post-release | ongoing | no |

**First playable = every `FP` task in M0–M3.** That is the small target inside the large one: inspect residents, schedules that run themselves, four interventions, causal chains a player can read, three outcomes, save and load, usable on iPhone and iPad. Everything from M4 on is content, finish, and shipping.

**Rough total to launch:** 4–5 months of the above at the stated team size. The single biggest unknown is art throughput in M4–M5; the plan is built so art runs in parallel with M5 systems work.

---

## M0 — Repo, engine, and a live preview build

Goal: a Godot 4.7.2 project that builds, runs, and is visible to Ali on a phone.

- [ ] **M0-01** — Write access to `ahmed-m-elgammal/echo` working from the build sandbox (fine-grained token scoped to that repo, Contents RW + Workflows RW, delivered via vault, never in chat) · deps: none · **FP**
  - Note: blocked today. HTTPS push fails with no credential present; SSH has no host key. This is the only hard blocker in M0 and it gates every repo task below.
- [ ] **M0-02** — Godot 4.7.2 project committed, opens cleanly, runs · deps: M0-01 · **FP**
  - Note: GDD §22.1 leaves the engine decision open until after a prototype. That decision is already made — Godot 4.7.2 — so this task is pinning the version and the export templates, not choosing an engine. Record the reversal in M1-08.
- [ ] **M0-03** — One scene that proves the platform at once: renders, takes a touch, shows text, holds state across a pause · deps: M0-02 · **FP**
- [ ] **M0-04** — GitHub Actions workflow: web export on push to main, deployed to Pages · deps: M0-02 · **FP**
  - Note: Pages exists so Ali can watch progress; iOS is the shipping platform. GDD §22.1 does not mention a web target at all, so treat web as a build-inspection channel, not a supported product.
- [ ] **M0-05** — Preview URL loaded and interacted with at a 390px viewport, confirmed working · deps: M0-04 · **FP**
- [ ] **M0-06** — Skills package `gamedev-skills/awesome-gamedev-agent-skills` installed, inventoried, and a keep/discard call made per skill · deps: M0-02 · **FP**
- [ ] **M0-07** — README: run locally, how export and deploy work, the one command that reproduces the deploy · deps: M0-04 · **FP**
- [ ] **M0-08** — Web-export constraints spike written down: threading/WebGL limits, audio autoplay, touch mapping, single-thread build, load size · deps: M0-03 · **FP**
- [ ] **M0-09** — Headless test harness in CI (gdUnit4 or GUT) running on every push · deps: M0-02 · **FP**
  - Note: GDD §22.1 asks for simulation logic testable without the full scene but never says how. This is that, plus the enforcement.
- [ ] **M0-10** — Repo hygiene: `.gitignore` for `.godot/`, branch convention, CI required before merge · deps: M0-01

**Definition of done:** Ali opens a URL on his phone and sees the current build; a push to main produces that build without manual steps; tests run headless in CI; a second person could clone the repo and run it from the README alone.

---

## M1 — Canonical model: world data, event record, algorithm interfaces

Goal: the contract everything else is built against. No game logic yet.

- [ ] **M1-01** — World data schema, concrete: residents, traits, needs, goals, relationships, locations, objects, schedules, knowledge, episode definition, each with a worked example · deps: M0-02 · **FP**
- [ ] **M1-02** — MVP data populated: 5–7 named residents with histories, 4–5 locations, 10–15 objects, schedules · deps: M1-01 · **FP**
- [ ] **M1-03** — Event record schema, including the four causal kinds the GDD demands: direct cause, contributing factor, character interpretation, player inference · deps: M1-01 · **FP**
- [ ] **M1-04** — Event log bounding policy: what is kept verbatim, what is summarized, what is dropped, and the size ceiling per session · deps: M1-03 · **FP**
  - Note: GDD §22.5 says do not let history grow unbounded but gives no mechanism. Compression of low-value events while keeping every causal ancestor of a "major" event is the rule this task settles.
- [ ] **M1-05** — Interface spec for all five algorithms: what each owns, reads, writes, and must never do; the honest minimal version for each · deps: M1-01 · **FP**
- [ ] **M1-06** — Data validation: every data file checked against the schema in CI, with readable errors · deps: M1-01 · **FP**
- [ ] **M1-07** — Reconcile the three algorithm design docs (`utility-ai-goap`, `belief-and-memory`, `causality-and-time`) into the canonical interfaces; record where a proposal beats the schema · deps: M1-05 · **FP**
- [ ] **M1-08** — ADR log started: engine choice, 2.5D vs 3D, schema shape, determinism policy · deps: none · **FP**
- [ ] **M1-09** — Resolve the §28 open questions that block architecture: intervention limit model (resource vs opportunity vs episode rule), how much causal graph is visible, explicit objective vs discovered, offline simulation, persistent neighborhood vs curated resets, 2.5D vs 3D, dialogue authoring ratio · deps: none · **FP**
  - Note: the GDD explicitly defers these to prototyping. Each one changes the schema, so they cannot all wait for M4. The Listener-fiction question can wait; the rest cannot.
- [ ] **M1-10** — Debug inspector spec (§23): world state, character knowledge, decision candidates and scores, scheduled events, causal links, why an action was chosen, why an intervention was rejected · deps: M1-03 · **FP**

**Definition of done:** every data file validates in CI; the event record can express a four-link cause chain and the four causal kinds; the five interfaces are written down with explicit signatures and a "must never do" line each; the §28 blocking questions have written answers.

---

## M2 — Simulation core

Goal: a world that runs itself, on its own information, with a record of why.

**Time engine**

- [ ] **M2-01** — Discrete event queue: stable ordering, documented tie-break rule, seeded variation · deps: M1-03 · **FP**
- [ ] **M2-02** — Clock: pause, step one event, run to next notable event, faster speeds, bounded catch-up · deps: M2-01 · **FP**
- [ ] **M2-03** — Headless replay: seed plus intervention log reproduces an identical event stream · deps: M2-01 · **FP**
  - Note: GDD §12 asks for determinism "where practical". Treat it as strict — a causal chain that cannot be replayed cannot be debugged or trusted.
- [ ] **M2-04** — Save and load of in-flight simulation state: queue, RNG state, in-progress plans, mid-action residents · deps: M2-01, M2-03 · **FP**

**Residents and decisions**

- [ ] **M2-05** — Resident entity assembled from data: needs, goals, traits, relationship values · deps: M1-02 · **FP**
- [ ] **M2-06** — Utility scoring: axes, response curves, normalization, inertia/commitment so residents stop dithering between ticks · deps: M2-05 · **FP**
- [ ] **M2-07** — GOAP planner: goal decomposition, precondition validation, replanning when the world changes underneath a plan · deps: M2-06 · **FP**
- [ ] **M2-08** — Action execution: state mutation, event emission, resulting reactions scheduled · deps: M2-07, M2-01 · **FP**
- [ ] **M2-09** — Schedules and routines, including interruption and resumption · deps: M2-08 · **FP**
- [ ] **M2-10** — Residents occupy locations over time and move between them; background residents run simplified routines · deps: M2-09 · **FP**
- [ ] **M2-11** — Perception filter: only witnessed or heard events enter a resident's knowledge, with source and confidence · deps: M2-08 · **FP**
  - Note: GDD §9.2 demands this in one sentence; it is the single most load-bearing rule in the simulation and needs its own test suite. Wrong knowledge must be reachable, impossible knowledge must not be.

**Beliefs**

- [ ] **M2-12** — Knowledge store per resident: fact, source, confidence, timestamp, decay · deps: M2-11 · **FP**
- [ ] **M2-13** — Bayesian belief updating on evidence: priors, likelihoods, confidence thresholds, so a resident can be wrong without being absurd · deps: M2-12 · **FP**
- [ ] **M2-14** — Belief divergence test: a resident holds a false belief, acts on it, and the outcome is legible rather than a bug · deps: M2-13 · **FP**

**Memory**

- [ ] **M2-15** — ACT-R activation: base-level from use history, decay, spreading from context, noise, retrieval threshold, retrieval latency · deps: M2-12 · **FP**
- [ ] **M2-16** — Memory write policy: what becomes a memory versus what is recomputed · deps: M2-15 · **FP**
- [ ] **M2-17** — Forgetting and misremembering produce readable story: a remembered event degrades in a way the player can see and reason about · deps: M2-16 · **FP**

**Causality**

- [ ] **M2-18** — Every event records its parents and contributing factors as it is emitted · deps: M2-08, M1-03 · **FP**
- [ ] **M2-19** — Causal query: walk a chain forward and backward N links, return it in a form a screen can render · deps: M2-18 · **FP**
- [ ] **M2-20** — Causal graph stays bounded over a long session without orphaning a live chain · deps: M2-18, M1-04 · **FP**

**Interventions**

- [ ] **M2-21** — Intervention manager: validate, apply, record as a cause, leave evidence of itself · deps: M2-08 · **FP**
- [ ] **M2-22** — Four MVP interventions working: move object, alter or delay a message, create a meeting opportunity, reveal or plant a clue · deps: M2-21 · **FP**
- [ ] **M2-23** — Intervention constraints: object must exist and be reachable, messages need a plausible sender and route, rumors need source and recipient, per-phase limits, traces and suspicion · deps: M2-22 · **FP**
  - Note: GDD §10 rejects a generic energy meter and offers three alternatives without choosing. M1-09 settles it; this task implements the answer.

**Episode**

- [ ] **M2-24** — Narrative director: episode state, beats, escalation points, outcome evaluation, unresolved threads · deps: M2-18 · **FP**
- [ ] **M2-25** — *The Missing Letter* playable in the simulation with at least three meaningfully different reachable outcomes · deps: M2-24, M2-22 · **FP**

**Definition of done:** a headless run of *The Missing Letter* for seven in-game days with no player input produces a plausible, event-logged sequence; two runs from the same seed match exactly; three different intervention choices produce three different logged outcomes; no resident ever acts on a fact it could not have known.

---

## M3 — First playable: screens and §29 acceptance

Goal: the small target. Grey-box art, real systems, and the §29 criteria actually tested.

- [ ] **M3-01** — World view: grey-box neighborhood, pan, zoom, tap a location, a resident, or an object · deps: M2-10 · **FP**
- [ ] **M3-02** — Resident profile screen: location and current activity, personality, goals, relationships, recent memories, discovered versus uncertain · deps: M2-12 · **FP**
- [ ] **M3-03** — Investigation view: timeline, filter by resident/location/time, open an event, follow the chain both directions, confirmed facts separated from assumptions · deps: M2-19 · **FP**
  - Note: this is the screen the whole game stands or falls on and the GDD gives it four bullets. Expect two or three passes; budget for it.
- [ ] **M3-04** — Intervention UI: contextual actions on the selected object, resident, or location; preview of known risks; no full consequence reveal · deps: M2-22 · **FP**
- [ ] **M3-05** — Time controls reachable by thumb, with the current speed always visible · deps: M2-02 · **FP**
- [ ] **M3-06** — Save/load UI plus autosave, with the save visible and restorable from the menu · deps: M2-04 · **FP**
- [ ] **M3-07** — iPhone portrait layout: bottom sheets for profiles and actions, readable without zooming · deps: M3-01 · **FP**
- [ ] **M3-08** — iPad layout: side panel, world and timeline visible together, precise object selection · deps: M3-07 · **FP**
  - Note: GDD §15.6 says do not stretch the iPhone interface but does not say what the iPad actually adds. Answer it here, cheaply, before M5 refines it.
- [ ] **M3-09** — Debug overlay: candidates and scores, rejected interventions and why, scheduled events, per-resident knowledge · deps: M2-19 · **FP**
- [ ] **M3-10** — Grey-box art pass: silhouettes that read at 390px, placeholder residents distinguishable at a glance, stub palette · deps: M3-01 · **FP**
- [ ] **M3-11** — §29 acceptance script: all ten criteria written as pass/fail checks and run end to end on an iPhone and an iPad · deps: M3-01…M3-10 · **FP**
- [ ] **M3-12** — Five-to-ten-minute session test: a first-time player completes observe → intervene → investigate without developer help · deps: M3-11 · **FP**
- [ ] **M3-13** — Local session telemetry for tuning: decisions, outcomes, dead time, no network calls · deps: M3-09 · **FP**
- [ ] **M3-14** — First informal playtest, 3–5 people, notes against the §26 questions · deps: M3-11

**Definition of done:** every §29 criterion has a written pass with the evidence that produced it; a stranger can play one full loop unaided; the investigation view explains a four-link chain in words without a developer present. This is the go/no-go for M4 spending.

---

## M4 — Vertical slice

Goal: one episode at final quality, art direction locked, so the rest is repetition rather than discovery.

- [ ] **M4-01** — Art direction chosen from the three style frames (cut paper/gouache, matte clay, flat vector) · deps: art frames delivered
  - Note: GDD §16 names a tactile miniature diorama and rules out glossy mobile rendering; the frames exist to pick a production cost, not a genre.
- [ ] **M4-02** — Art pipeline: 2.5D authoring rules, import settings, texture budget, one palette file everyone draws from · deps: M4-01
- [ ] **M4-03** — Final-quality environment for the neighborhood's 4–5 locations · deps: M4-02
- [ ] **M4-04** — Character art: 5–7 residents readable at 390px, with expression states · deps: M4-02
- [ ] **M4-05** — Animation set: walking, hesitation, looking toward or avoiding, picking up/hiding/exchanging, group conversation, emotional reaction · deps: M4-04
  - Note: GDD §16 requires animation to communicate simulation state. That means animation must be driven by decision and belief data, not played as decoration — a technical task, not only an art one.
- [ ] **M4-06** — Day/night and warm light treatment · deps: M4-03
- [ ] **M4-07** — Camera: smooth pan/zoom, contextual close-up when inspecting · deps: M4-03
- [ ] **M4-08** — Audio: ambient neighborhood bed, per-location beds, object interactions, music that shifts with tension · deps: M4-03
- [ ] **M4-09** — Character voice: restrained vocalizations or dialogue performance, fully subtitled · deps: M4-04
- [ ] **M4-10** — Dialogue system: authored variants bound to what the speaker knows, relationship context, and prior events · deps: M2-12
- [ ] **M4-11** — Dialogue content for *The Missing Letter* at slice quality · deps: M4-10
- [ ] **M4-12** — UI visual design pass across every screen, in the chosen art language · deps: M3-07
- [ ] **M4-13** — Onboarding: teach observe, intervene, investigate without explaining the systems · deps: M4-12
  - Note: GDD §27 names "players do not know what to do" as a risk and §5 asks for approachability without simulation vocabulary, but no section says how the player learns the intervention vocabulary. This is that gap.
- [ ] **M4-14** — Touch feel and haptics pass · deps: M3-07
- [ ] **M4-15** — Performance profile on the oldest supported iPhone: 30 FPS floor, no stall during time advance, memory ceiling · deps: M4-03
- [ ] **M4-16** — Vertical slice playtest, 10–15 testers, scored against §26 indicators · deps: M4-11
- [ ] **M4-17** — Fun audit against §26: if testers call outcomes random, stop adding content and fix causal visibility · deps: M4-16

**Definition of done:** one episode that looks and sounds final on an iPhone; §26 indicators met or the specific failure written down; a second episode could be produced by a designer without touching simulation code.

---

## M5 — MVP production

Goal: a complete small game, not one good episode.

- [ ] **M5-01** — Content pipeline: episodes authored and tested as data, without modifying core simulation code · deps: M1-06
- [ ] **M5-02** — Episode 2 authored and tuned · deps: M5-01
- [ ] **M5-03** — Episode 3 authored and tuned · deps: M5-02
- [ ] **M5-04** — Episode 4 authored, reusing residents and locations so the neighborhood compounds · deps: M5-03
- [ ] **M5-05** — Remaining intervention types: spread a rumor, block access, interrupt a routine · deps: M2-23
  - Note: GDD §10 lists eight intervention types and §24 cuts the MVP to four. The other four are post-first-playable content, and each needs its own trace and suspicion rules.
- [ ] **M5-06** — Relationship model: several axes plus an interaction history, surfaced through behavior and summary rather than one visible number · deps: M2-05
- [ ] **M5-07** — Long-run stability: seven in-game days with no divergence, no stall, no unbounded memory growth · deps: M2-20
- [ ] **M5-08** — Tuning pass using the debug overlay and session telemetry · deps: M5-07
- [ ] **M5-09** — Versioned saves with migration and migration tests · deps: M2-04
- [ ] **M5-10** — Observation mode: watch and inspect, no objective · deps: M5-01
- [ ] **M5-11** — Challenge scenario framework plus two scenarios · deps: M5-01
- [ ] **M5-12** — Progression: episode unlock chain, the continuing world mystery, a record of completed episodes and their consequences · deps: M5-02
- [ ] **M5-13** — iPad depth pass: the iPad layout earns its screen rather than enlarging the phone · deps: M3-08
- [ ] **M5-14** — Content QA: automated audit that no character ever references a fact it has not learned · deps: M4-10
- [ ] **M5-15** — String tables and no hardcoded text, so translation is possible later · deps: M4-12
  - Note: the GDD never mentions localization. It is cheap now and expensive in M6.
- [ ] **M5-16** — Crash and error reporting, opt-in, privacy-respecting · deps: M5-07
  - Note: GDD §22.2 lists analytics vaguely and §6 says nothing about crash data. Shipping without it means shipping blind.

**Definition of done:** four episodes, all eight intervention types, three modes, a stable seven-day run, saves that survive a version bump, and a build a stranger can play start to finish.

---

## M6 — Release readiness

Goal: everything between "complete" and "submittable".

- [ ] **M6-01** — Accessibility implementation: adjustable text size, high-contrast interaction indicators, color-independent status, reduced motion, subtitles, pause anywhere, adjustable speed, undo for uncommitted placement, haptics toggle, left-handed layout · deps: M5-13
- [ ] **M6-02** — Accessibility audit with assistive technology, VoiceOver at minimum, every screen · deps: M6-01
  - Note: GDD §21 lists features but no test procedure and no screen-reader requirement. A visual game still has to be playable by someone who cannot see the world view; that means a text route through the same information.
- [ ] **M6-03** — Device matrix: oldest supported iPhone, current iPhone, both iPads — memory, resume from background, thermal · deps: M5-15
- [ ] **M6-04** — iOS/iPadOS export in Godot 4.7.2: signing, provisioning profiles, TestFlight distribution · deps: M5-07
- [ ] **M6-05** — App Store assets: icon, screenshots per device class, preview video · deps: M4-12
- [ ] **M6-06** — Store listing, privacy policy, age rating, data-collection disclosure · deps: M6-03
- [ ] **M6-07** — Pricing research and a price decision with the evidence behind it · deps: M4-16
  - Note: GDD §20 says validate the price through research and prototype testing, and §26 gives no method. This task owns the method.
- [ ] **M6-08** — Full-game playtest, 20+ testers, telemetry review, fun audit against §26 · deps: M5-08
- [ ] **M6-09** — Bug bash and fix window, with a triage rule for what ships broken and what does not · deps: M6-08
- [ ] **M6-10** — Release candidate plus a regression checklist run on the candidate · deps: M6-09
- [ ] **M6-11** — Update and rollback plan: what happens if a save-breaking bug ships · deps: M6-10

**Definition of done:** a release candidate that passes the regression checklist on every supported device, a store listing ready to submit, and a written answer for what happens if the first build is bad.

---

## M7 — Launch

- [ ] **M7-01** — App Store submission · deps: M6-10
- [ ] **M7-02** — Review response and rejection triage · deps: M7-01
- [ ] **M7-03** — Launch build live, day-one monitoring of crashes and first-session drop-off · deps: M7-02
- [ ] **M7-04** — Launch comms: press kit, trailer, store and social assets · deps: M6-05

**Definition of done:** the game is purchasable and someone has bought it and played an episode without help.

---

## M8 — Post-release

- [ ] **M8-01** — Hotfix cadence with a named owner and a turnaround target · deps: M7-03
- [ ] **M8-02** — First patch driven by launch telemetry and reviews · deps: M7-03
- [ ] **M8-03** — Expansion episode pack, per the §20 model · deps: M7-03
- [ ] **M8-04** — Second neighborhood or district, reusing the systems, not the content · deps: M8-03
- [ ] **M8-05** — Bounded generative dialogue, only if M5-14's knowledge audit makes it safe · deps: M5-14
  - Note: GDD §18 permits this later only under verified knowledge, authored facts, tone rules, and review. §24 rules it out of MVP entirely. This task exists so the door is not closed by accident, not because it should be walked through.
- [ ] **M8-06** — Feedback loop: review reading, community channel, public roadmap · deps: M7-03
- [ ] **M8-07** — Designer handoff doc: how to author an episode, how to read the debug overlay, how to tune · deps: M5-01

**Definition of done:** the game is maintainable by someone who did not build it.

---

## Notes on gaps in the GDD

Things this plan adds because the document is silent or wrong. Each one is also noted at its task.

1. **Engine (§22.1).** The GDD defers the engine decision to after a prototype. It is already decided: Godot 4.7.2. Recorded in M0-02 and M1-08.
2. **Web build.** Not mentioned anywhere. Pages is a progress channel for Ali, not a platform. M0-04, M0-08.
3. **Determinism (§12).** "Where practical" is too weak for a game whose promise is a readable cause chain. Made strict in M2-03.
4. **Testability (§22.1).** Asked for, never specified. M0-09.
5. **Perception (§9.2).** One sentence carries the game's honesty. It gets its own suite in M2-11.
6. **Intervention constraints (§10).** Three alternatives offered, none chosen. M1-09 chooses, M2-23 implements.
7. **Open questions (§28).** Deferred to prototyping, but several change the schema and cannot wait. M1-09 splits blocking from non-blocking.
8. **Onboarding.** Named as a risk in §27 with no task anywhere. M4-13.
9. **Localization.** Absent. M5-15.
10. **Crash reporting.** Absent. M5-16.
11. **Screen readers (§21).** The accessibility list has no assistive-technology requirement and no test procedure. M6-02.
12. **Pricing method (§20, §26).** The intent is stated, the method is not. M6-07.
13. **Store release and post-release.** No section covers submission, review, hotfixing, or maintenance. M7 and M8.
14. **iPad (§15.6).** "Do not stretch the phone UI" without saying what the iPad adds. M3-08 answers cheaply, M5-13 refines.
