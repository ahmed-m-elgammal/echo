# The event and causality record

This is the object the investigation screen reads. It has to satisfy two readers at
once: a player who wants to know why Mariam went to bed angry, and a system that needs
to answer that question without guessing.

The schema is `eventRecord` in `data/schema/echo.schema.json`. This document explains
what each field is for, what is deliberately not in it, and how it stays small.

## The one rule

**The log is write-only from the simulation's point of view.**

No rule, no decision, no memory retrieval may read the event log to decide anything. If
something in the simulation reads the log, then compaction changes behaviour, replay
stops being reproducible, and the counterfactual trick in `docs/03` breaks. The log is a
record of the simulation, not part of it. This single rule is what makes everything
else in this document safe.

## What an event is

An event is something that happened, at a time, to someone, in a place, because of
something. Not a state, not a belief, not a feeling.

The closed vocabulary for `type` at MVP, and nothing else:

| Family | Types |
|---|---|
| movement | `resident.moved`, `resident.arrived`, `resident.left` |
| objects | `object.moved`, `object.taken`, `object.placed`, `object.read`, `object.looked_at`, `object.missing`, `object.appeared`, `object.altered` |
| speech | `conversation.held`, `conversation.asked`, `conversation.confession`, `conversation.accused` |
| minds | `resident.decided`, `resident.recalled`, `belief.updated` |
| spaces | `space.locked`, `space.unlocked`, `space.blocked` |
| episodes | `meeting.opened`, `meeting.arranged`, `meeting.voted`, `episode.closed` |
| player | `intervention.applied`, `intervention.rejected` |
| housekeeping | `clock.advanced`, `log.compacted`, `log.span` |
| structure | `beat.fired` |
| added by docs/07 | `expectation.failed`, `interpretation.formed`, `relationship.changed` |

Thirty-two types. If a designer needs a thirty-third, the honest question is whether
it is a new kind of thing or a new *text* on an existing kind. Almost always it is the
latter, and Appendix B says the latter does not get a type.

The last row is the exception, and it earns its three types (docs/07 D7, D8). An absence
is a kind of thing that happened and the episode's headline is one, so `expectation.failed`
is a type. `interpretation.formed` is what a resident concluded, and it has to be its own
node because the authored event network in `data/episodes/the_missing_letter.event_network.json`
forbids any path from an event to `relationship.changed` that skips it. That rule is
checked in CI by `data/validate_network.py`.

`beat.fired` is the thirty-second and it is a different kind of thing from the other
thirty-one: the authored dramatic moment arriving. It has no actor, no perceivers and no
perception path, because no resident experiences a beat; a beat is narrative structure, and
a resident who "perceived" one would be perceiving the script. Its `mechanism` is the beat id
at a content version (`b_meeting@v1`) and its `inputs` carry the beat's `at_t` and the
episode id, so the log can say which authored moment a line belongs to without inventing a
cause for it. Its notability is **0**, and that is two rules in one number. Notability is what a person
would notice, and nothing perceives a beat, so a beat is logged because the day's structure
is real and is never notable because nobody notices structure. It also keeps a beat out of
`advance_to_next_notable`, which matters more than it looks: a beat has nothing behind it
until the rule engine lands, so a fast-forward that stopped at one would stop eight times a
day at nothing and teach the player to hold the button down. If a beat genuinely should stop
the clock because something happens at it, that something is an authored rule firing at the
same second, and the rule's own event is what stops it. Notability gates the fast-forward and
the memory threshold, not retention: a zero-notability event is still in the log.

The network checks the perception half rather than trusting it: a node marked
`perception: none` must have a notability base under the memory block's `encode_threshold`,
and 0 is under it by a margin.

That makes `beat.fired` a **root**: a node whose authority is authored content rather than
another event. Roots have always existed in the network and the network never said so, which
is exactly how a builder ends up inventing a fake cause to satisfy a requirement nobody
wrote. A root is recorded with an empty `cause.direct` and a `mechanism` that names the
authored thing, and `data/validate_network.py` checks both directions: every node with no
inbound edge is listed in the network's `_roots`, and every listed root really has no
inbound edge. `clock.advanced`, `intervention.applied`, `intervention.rejected`,
`log.compacted`, `log.span`, `resident.recalled` and `space.locked` were roots all along.

A beat carries no outbound edge either, and that is deliberate: the rules that fire in the
same minute as a beat are scheduled from the authored day, not caused by the beat, so an
edge from `beat.fired` to `meeting.opened` would assert a cause that does not exist. If a
future beat does cause something, the edge gets authored then, with the rule that proves it.

## Before the clock starts

The episode opens at Thursday 07:00 and the clock's first second is t=0, but the first link in
the chain happened the evening before: Abdo moved the mail tray into the cupboard on
Wednesday because the floor was wet, and the day is a consequence of that. The event cannot
be produced by the day, because nothing in the day precedes it.

So the episode carries a `pre_clock` block: the second, the presence, and the state the world
has at it.

```
"pre_clock": {
  "at_t": -740,
  "spaces": { "abdo": "hall_store" },
  "state": { "episode.weather.floor_wet": true }
}
```

The state lives under `state.episode`, the namespace rule effects write, so `pre_clock` is a
second writer of it rather than an exception to it: `episode.weather.floor_wet` is ordinary
world state from that second onward.

`at_t` is minutes before the clock starts, so it is negative: -740 is Wednesday 18:40. The
engine evaluates rules once at that second, and it evaluates only the rules marked
`episode_seed`. No ordinary rule runs there, however its guard reads. Then the clock starts
at 0 with whatever the seed left behind.

Five things about that pass are fixed rather than left to the implementation.

**One second, not a window.** A window would let a condition-only rule fire before the day, and
it would make the exemption in check 8 unbounded, because every rule that fired in it would
need a cause it cannot have.

**Nothing is reset at t=0.** `pre_clock` writes world state, and afterwards that is ordinary
state. The engine does not dry a floor or empty a space because the clock started. Presence
is no different: the placed space holds until the schedule's own first boundary replaces it
at t=0, and that boundary is authored in `schedules.json`, which is the only thing allowed to
move a person into the day.

**The block and the rule name the same second.** `pre_clock.at_t` has to equal the `t` in the
`episode_seed` rule's guard, and `validate_data.py` refuses a disagreement. The data carried
-720, which is 19:00, against a documented 18:40, and nothing noticed until the sweep that
found it. That is what the check is for.

**Both directions are required.** A seed rule with no `pre_clock` block has no second to fire at
at, and a `pre_clock` block with no seed rule is a world nothing runs in. Both fail the
build.

**The seed is certain.** A seed rule's `p_permille` must be 1000, and the validator refuses
any other value. The pre-clock pass has no random stream, and it must not need one: if a seed
could fire on a probability, the day's first draw would depend on whether a pre-clock rule
fired, which branches determinism before second 0. Every digest, every seeded test and every
recorded day would then depend on a coin flip that happened before the day started.

The seed event is the log's first record, at a negative t, with an empty `cause.direct` and an
authored `state` cause naming the wet floor. That is the exemption check 8 grants, and it is
the only one in this episode.

The wet floor then stays in state for the whole day, because nothing in the twenty-three reads
`episode.weather.floor_wet` after the seed. That is deliberate, and it is the honest shape: the floor
was wet on Wednesday, the state says so, and no rule consults it on Thursday. If a daytime
rule ever reads it, that rule's author owes a transition at the moment the floor dried, and
it has to be an authored rule pointing at a beat, not an engine convention.

## A schedule boundary is not an event

A resident's day is authored as blocks in `data/world/schedules.json`, and the boundary
between two blocks is derived by the scheduler: computed from the authored times, never
authored itself. The event network cannot hold it either, because its nodes are event
*types* and not instances, and the type a boundary would use, `resident.moved`, has exactly
one authored cause in this episode: `resident.decided`. A move logged at a boundary would be
an explanation the episode cannot produce, and the investigation screen would offer a why
with nothing behind it. `validate_network.py` holds that rule, `a_move_follows_a_decision`.

So a boundary does three things and no more. It is a queued maintenance item at its
`from_t`, so presence is correct at the second an event looks at. The last block's **end** is
queued as a boundary as well, and it moves nobody: no block starts there, so it changes no
presence. It exists so the clock reaches the declared horizon instead of stopping at the last
block that began, which is the difference between a day that ends because the episode says so
and a day that ends because the queue emptied (docs/04 invariant 10). A boundary that changes
nothing reports that it changed nothing rather than counting a move. It writes presence, `residents[].space`, which is state and therefore in the snapshot
and in the digest. It commits no event and no memory: nobody remembers that someone changed
rooms, and the log makes no causal claim the network cannot support.

A designer who wants a boundary visible in the timeline authors a beat, which is a queue
item that commits an event of its own type. That is the line: beats are authored and fire
events; boundaries are derived and move people.

## A real event, field by field

The moment Sami takes the envelope, at 09:41, is the best example in the MVP because it
has two parents, one belief-driven motive, and one witness.

```
{
  "id": "ev:000412",
  "t": 161, "seq": 7,
  "type": "object.taken",
  "actor": "sami", "target": null,
  "objects": ["obj_letter"],
  "spaces": ["hall_store"],
  "mechanism": "rule_sami_takes_letter@v1",
  "cause": {
    "direct": [
      {"event": "ev:000409", "kind": "enables"},
      {"event": "ev:000411", "kind": "trigger"}
    ],
    "contributing": [
      {"ref": "belief:sami:f_mariam_brother", "weight": 400, "note": "he knows the name on the envelope"},
      {"ref": "rel:sami:nabil.affection_milli", "weight": 300},
      {"ref": "state:space.hall_store.unlocked", "weight": 200},
      {"ref": "rng:rule_sami_takes_letter", "weight": 100}
    ],
    "decision": "dec:0088",
    "intervention": null
  },
  "inputs": {
    "obj_letter.space": {"value": "hall_store", "from_event": "ev:000409"},
    "space.hall_store.unlocked": {"value": true, "from_event": null},
    "belief:sami:f_mariam_brother": {"value": true, "from_event": "ev:000177"}
  },
  "trace": "tr:000031",
  "provenance": "observed",
  "visibility": "public",
  "knowledge_used": [
    {"resident": "sami", "fact": "f_mariam_brother", "value": true,
     "confidence_milli": 800, "source": "told:nabil", "stale": false}
  ],
  "effects": [
    {"op": "move", "path": "obj_letter", "from": "hall_store", "to": "sami.inventory"},
    {"op": "gain_belief", "path": "sami:f_sami_took", "to": true, "delta": 1000},
    {"op": "encode_memory", "path": "sami", "delta": 900}
  ],
  "perceivers": [
    {"resident": "rasha", "channel": "sight", "clarity_milli": 450,
     "note": "from her window, across the yard, half asleep"}
  ],
  "notability": 820,
  "text": "Sami took the envelope from the store-room shelf.",
  "cites": [],
  "pin_refs": 1,
  "pinned_reason": "memory:sami:chunk_0044 cites this moment"
}
```

One thing the chain does not say, and should not: the lie does not convict Yusra. The blame
rule's only term about her is that she has not confessed, and what puts the room on her is
the signature, the one hard piece of evidence in the episode. The lie costs her Mariam's
trust, which is a wound and not a mechanism, and a guard that claimed otherwise would be
asserting a cause the content does not carry.

Six things to notice in the record itself, because each is a design decision:

- **`seq`** exists so two events in the same second have a stable order. Replay depends
  on it; so does the tie-break in the clock, which is `(t, phase, priority, seq)` and
  nothing else (docs/07 D1).
- **`cause.direct`** holds only events without which this could not have happened at
  that moment. `enables` means a standing condition was satisfied by that event;
  `trigger` means it fired the rule. Two parents is normal and is the point.
- **`cause.contributing`** is the probability budget, not a mechanism, and it is not a
  causal edge either: a weight of 400 says the belief raised the chance, and only the
  but-for replay can say whether removing it changes the outcome (docs/07 D8). The four weights
  sum to 1000 because they are an authored share of the rule's own `p_permille`. The
  screen shows them as sentences: "he knew the name", "he is fond of his uncle", "the
  store room was open", "he happened to look".
- **`knowledge_used`** is the snapshot of what the actor believed when it decided. It
  is the field that lets the game answer the question players actually ask: how could
  he possibly have known that. Note it records a *belief*, with its confidence and its
  source, not a fact.
- **`perceivers`** is written by the emitter from the space's `visible_from` list and
  the witness's perception. It is what makes knowledge propagation derivable instead of
  authored per event, and it is why Rasha's certainty about the hour is 450 and not
  1000.
- **`text`** is written at emission, in the past tense, with no interpretation. "Sami
  took the envelope from the store-room shelf." Not "Sami stole the letter." The
  interpretation lives in beliefs, where it can be wrong.

Three more fields arrived with docs/07 D5, and each one closes a gap the six above leave:

- **`mechanism`** is the rule that fired, with its content version. It used to live inside
  `cause` as `rule`; it is promoted to the top level because two subsystems index it (the
  debug view and the content lint that checks every mechanism has a render template) and
  neither should have to walk into `cause` to find it. The version is load-bearing: a
  rule's behaviour can change between content versions, and a chain from last week's build
  should say which rule it meant.
- **`inputs`** is every value the mechanism read, with the id of the event that supplied
  it, or null for an authored constant. It overlaps `knowledge_used` deliberately, and the
  two answer different questions: `knowledge_used` is what the *actor believed*, which is
  what the dialogue lint reads to stop a resident mentioning something they never learned;
  `inputs` is what the *mechanism read*, which is what a causal edge is built from. The two
  sets are the same for a decision event and different for a rule that fires on world state
  with no actor, such as a door locking.
- **`trace`, `provenance`, `visibility`** decide who may know this happened. `provenance`
  separates a world fact from a resident's interpretation from the player's act, so the
  investigation screen hides and labels by filter instead of by convention. `visibility` is
  `public`, `private` or `hidden`, and a player intervention is always `hidden` from
  residents until a trace is found. `trace` names the perceivable evidence the event left,
  or null. It is a reference and not a boolean, because the same trace can be found by
  different residents at different times and each finding is its own event.

Two retention fields sit on the record rather than in the log, because the thing that
decides whether an event survives is a memory that cites it: **`cites`** lists the event
ids a digest summarises, and **`pin_refs`** is a reference count. Non-zero means the event
is never evicted; forgetting drops the count, and zero means evictable, not deleted.

## How a cause is recorded, and why not afterwards

The cause is written by the emitter, in the same call that emits the event, from
values it already had in hand: the rule it was executing, the decision that produced
it, the events it checked as preconditions, and the beliefs the actor used.

It is never reconstructed afterwards by looking at the world. Reconstruction looks
tempting and is always wrong: by the time you look, the world has moved, and you end
up asserting that a thing happened because of a condition that only became true later.
Every mystery game that has shipped with an incoherent explanation has shipped that
bug.

There are five kinds of edge, and the distinction is what makes a chain readable:

| Kind | Meaning | Where it lives |
|---|---|---|
| `trigger` | this event fired the rule that produced that one | `cause.direct` |
| `enables` | this event satisfied a standing precondition | `cause.direct` |
| `precondition` | a condition that had to hold, not an event | `cause.direct` |
| contributing factor | raised the probability, did not cause it | `cause.contributing` |
| interpretation | what a resident *believes* happened | not here, see below |

## Event ids

An id is assigned once, at commit, from a monotonic counter, and after that it is a name
and not a number. It is never reused, never renumbered, never recomputed, and a restore
preserves it.

This sounds like bookkeeping and is not. The builder used to re-derive ids by
re-committing records in order, which works exactly once: as soon as eviction or
compaction leaves a gap, every later event shifts down, and every cause edge that cited
`ev:000412` now points at a different moment. The chain still resolves, every id still
exists, and the explanation screen quietly attributes the wrong morning. Nothing throws.

So the rules, and each one is checkable:

- **The counter is state.** `next_event_id` is in the checkpoint next to the RNG stream
  positions. Without it a restore reissues an id that a tombstone still holds, and two
  different moments share one name.
- **A restore takes the id from the record.** It does not allocate a new one and it does
  not depend on the order records arrive in.
- **Gaps are allowed and meaningful.** Ids are not contiguous. A missing id says
  something used to be there, which is what a tombstone is for.
- **Compaction does not renumber.** A digest is a new record with its own id, and it
  points at the ids it summarises through `cites`. It never renumbers what it replaces.
- **A tombstone keeps five things and nothing else:** the id, the second, the type, the
  actor, and the location, plus a summary key that renders as a sentence. The id because
  that is what an edge cites; the type and the actor because they choose the sentence; the
  second and the place because a player needs to know when and where. It keeps no `inputs`,
  no `outcome`, no `causes` and no `text`. Those are precisely what a tombstone is the
  absence of, and a tombstone that kept them would be the record it replaced.

The contract test that guards this is docs/04's restore test: snapshot at a step, restore,
run both to the end, and require the same digest and the same event ids.

## Time is signed everywhere

Times inside the simulation are integer seconds from episode start, and they may be
negative: a belief acquired before the episode carries a negative `t` (schema
`conventions.time`). Nothing may assume time begins at zero. That holds for comparisons,
sorts, hash inputs and filter bounds alike.

- A comparison or sort on `t` uses the signed integer. A lag is computed with a floor, as
  `maxi(now - at, MIN_LAG)`, so it clamps instead of going negative under a square root.
- A filter that omits a bound uses a sentinel wider than any authored time, not `-1` and
  not `0`. A `from_t` defaulting to `-1` silently drops every event at or before it, which
  is the whole pre-episode range.
- A field meaning "has not happened yet" does not borrow a time value as its flag.
  "Never retrieved" and "retrieved at t = 0" are different states, so the flag is a
  separate boolean or a sentinel no real time can equal, and the code tests that exact
  value rather than a range.
- The digest is taken over canonical JSON, so an integer hashes as its decimal text and
  the sign is part of the hash. Two platforms that agree on the integer agree on the
  digest.

Where a field means "never", the schema says so in its description and the code tests
that value.

## What is deliberately not in the event

Section 11 of the GDD asks the event record to contain character interpretation and
player inference alongside the facts. That is the one place where following the
document would break the thing the document is trying to protect, because it mixes
three different epistemic statuses into one object and then asks the UI not to present
uncertainty as truth.

So there are three records, not one:

- **`EventRecord`**: what happened. Objective, append-only, written by the emitter.
- **`Belief`**: what one resident thinks happened, with a confidence and a source. It
  may contradict an event, and often does.
- **`PlayerHypothesis`**: what the player thinks, stored on the player's side only,
  never read by the simulation.

A belief carries the event that changed it, and that event is the immediate one: the
sighting, the sentence somebody heard, the rule that fired. It is not the root of the
chain. Walking to the root is following `cause.direct` back, which is what the chain query
does, and no field can do that walk's job. The decay pass is the reason it matters: it
commits `belief.updated` with the belief's own origin as a `cause.direct` trigger, so an
origin holding a distant root would make the chain cite an event two or three steps back
and skip the step that changed the belief, which is exactly the step a counterfactual walk
has to pass through. Two people told the same thing by one speaker are two tellings and so
two pieces of evidence, which is the more accurate count rather than the less. What the dedup
has to stop is one event applied twice to one belief, and the immediate origin still does
that.

The investigation screen joins them at render time. That is what lets it show a
confirmed fact and a character's assumption in the same timeline without lying about
which is which, which is acceptance criterion 29's "distinguish confirmed facts from
character assumptions" made structural rather than stylistic.

## Bounding the log

Section 22.5 forbids unbounded growth in event history. Section 11 wants every
meaningful action recorded, and section 29 wants the chain inspectable. Those three are
only compatible if compaction never breaks a chain and never changes behaviour.

Four mechanisms, in order of how much they save.

**Selective emission.** Most simulation work emits nothing. A resident working a shift
emits one `resident.worked` per block, not per minute. Needs decay without emitting,
because they are computed from time rather than mutated. Belief decay does emit, but a
cell is only logged once its drift since the last line passes the threshold, so a pass
adds a handful of lines rather than one per cell.

A full day here is 50,400 integer seconds, and its log holds two kinds of line that are
bounded differently. A **story** event is one something in the day did. A **structural**
event is the record of the machine running: the clock's own advance, a compaction span, a
settle pass writing down that it ran. Structural events are bounded by the day's length and
story events by what happens, so the figures below count story events only, and a structural
event never enters them.

As the day stands before the rule engine, a full run commits **17 story events, ten of them
the authored beats**: the director, the expectation deadlines and the belief passes, and
nothing else yet. The finished day is estimated at roughly 1,400 story events once the rules
and the decisions are in, and that figure is an estimate until a test or the bench counts it.
Either way the count is bounded by what happens rather than by how long the day is, which is
the whole point of selective emission, and this is the only place in the docs that carries
the numbers.

**Tiering by age.**

| Tier | Age | What is kept |
|---|---|---|
| hot | under 24 sim-hours | the whole record |
| warm | 1 to 7 sim-days | record minus `knowledge_used` and `contributing` |
| cold | over 7 sim-days | id, t, type, actor, text, salience, edges only |

**Pinning.** An event is pinned, and never compacted below tier hot, if any of these
hold: it is referenced by an open clue, it sits on a chain the player has opened in the
investigation screen, it supports a belief some resident still holds, it is an episode
beat, or it was caused by an intervention. Pinning is recomputed on every compaction
pass, so an event stops being pinned when the clue closes and the belief decays.

**Span summarisation.** Cold events with salience below 500 are replaced by one
`log.span` event covering a contiguous window in one space: time range, participants,
count, the three highest-salience events by reference, and one written line. The span
keeps its `cause.direct` pointing at whatever preceded it, and is itself a valid
parent, so a chain running through a compacted stretch still resolves.

**Tombstones.** Any event a surviving edge points at keeps a stub forever: id, time,
type, actor, one-line text. About 120 bytes. Chains never dangle. A player following a
thread four weeks back sees the shape of it and a line of text even where the detail is
gone, which is also how memory works.

**Budget and eviction.** Hard cap 20,000 retained records. Eviction order is unpinned
first, then lowest salience, then oldest. This episode never approaches the cap in a
single session; across a long sandbox session it evicts about 60 records per sim-day.

**Determinism of compaction.** Compaction is a pure function of the log and the pin
set, and it runs only at a step boundary. Two runs of the same seed compact
identically. That is only safe because of the write-only rule at the top.

## What the investigation screen reads

One query and one renderer. The query is `chain(event, back, depth)` plus the beliefs
that point at any event in it. The renderer has three jobs: order, label, and separate
what is known from what is believed.

The chain below is what a player sees after tapping the moment the letter is found
missing. Confirmed events are plain; a resident's belief is marked as theirs.

```
09:41  Sami took the envelope from the store-room shelf.          confirmed
       because  he was in the store room for the ladder          ev:000411
       because  he knew the name on it was Tarek Haddad           belief, Sami, 800
       and      the store room was unlocked                       ev:000409
       and      he is fond of his uncle                           42 of 100

08:10  Yusra found the tray empty.                                confirmed
       because  Abdo moved the tray into the cupboard             ev:000002
       and      the floor was wet on Wednesday                    state

Wednesday 18:40  Abdo moved the tray into the cupboard.           confirmed
       because  the floor had been mopped                         state
       and      he could not read the label on it                 belief, Abdo, 700

09:41  Rasha saw a young man leave the yard, carrying something.  confirmed, unclear
       her account of the hour                                    60 of 100
```

Two things make that legible rather than merely complete. Every line names the event,
not the rule that produced it, and the confidence on a belief is shown as a fraction
of 100 rather than a percentage, because a number a player can argue with reads as
evidence and a percentage reads as a stat.

## What the player never sees

The rule id, the RNG stream, the decision trace, the contributing weights as numbers.
Those exist for the debug tool in section 23 and for the tests. The investigation screen
shows the four or five links with the highest salience and collapses the rest into a
count, because a chain of nineteen links is a log and a chain of five is a story.

## Settled with the three algorithm documents

Three points the causality design raised, decided here because they change the record
rather than the mechanism.

**Digests cite what they summarise.** A span or digest record carries `cites`: the ids
of the events it stands in for. Without it, provenance breaks exactly where the log
becomes interesting, four links deep. A chain that walks into a span continues into the
events it cites, so `q_chain` never terminates on a summary.

**Pinned nodes have a ceiling.** A pin is a promise the record will survive, and
promises multiply. The ceiling is 400 pinned nodes, roughly two per cent of the hot ring.
When it is exceeded, the lowest-salience pinned node is released and a `log.evicted`
event records it, so an over-pinned episode fails a test instead of quietly growing.

**Pins are reference counts.** `pin_refs` is an integer. Two residents holding the same
event, or one resident and one open clue, means two refs. One forgetting decrements.
Only zero releases. A pin with a single owner is a bug waiting for a second reader.

---

## Amended by docs/07

`docs/07-interface-divergences.md` compares this document with the three algorithm
documents on `main` and decides each conflict. Four decisions change what this document
says, and the body above is not yet rewritten to match:

- the clock is **integer seconds**, not minutes, still event-stepped (D1);
- goal scoring is the **multiplicative** form with MUST/WANT buckets, not additive terms (D3);
- the event record's new fields are in the field-by-field section above (D5);
- **absences are events**: an expectation that passes its deadline commits
  `expectation_failed` (D7).

`data/schema/echo.schema.json` already carries all of this. The prose here is the next edit.
