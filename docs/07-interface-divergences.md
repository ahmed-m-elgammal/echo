# 07. Interface divergences, and which side wins

**Status:** decision record. Three algorithm documents on `main` and my `docs/` and
`data/` describe the same neighbourhood four different ways. This document names every
place they disagree, says which side wins, and why. Nothing here is averaged: where two
positions conflict, one of them is amended, and the amendment is listed at the end so it
lands in the file that owns it.

Read in full before writing this: `docs/algorithms/utility-ai-goap.md` (1144 lines),
`docs/algorithms/belief-and-memory.md` (943), `docs/algorithms/causality-and-time.md`
(1366). Where a document is better than my design, it says so below and my file changes.

## The short version

| # | Question | Theirs | Mine | Winner |
| --- | --- | --- | --- | --- |
| D1 | Unit of time | 1 sim-second `int` (causality); 10 s tick (utility); `float` + `TIME_SCALE` (belief) | 1 sim-minute `int` | **1 second, integer** |
| D2 | Stepping | event-stepped (causality); fixed 10 s tick (utility) | event-stepped | event-stepped; the 10 s tick becomes a scheduled heartbeat |
| D3 | Goal scoring | multiplicative axis product, MUST/WANT buckets, commitment bonus, hysteresis, tie band | additive integer terms | **theirs** |
| D4 | Belief identity | `subject.predicate` cells, `log_w: PackedFloat64Array` | `(resident, fact)` rows, integer log-odds, ±3000 | **mine on identity and arithmetic**, theirs on what a cell means |
| D5 | Event record | `mechanism`, `inputs`, `trace`, `provenance`, `visibility`, `notability` | `cause.kind`, `effects`, `salience`, `text` | theirs, plus my `cites` and `pin_refs` |
| D6 | Event network | authored, static, type-level, CI-checked | closed event-type vocabulary only | **theirs**, it is an artifact I do not have |
| D7 | Absences | `expectation_failed` with deadlines | none | **theirs**, a missing system |
| D8 | Explanation | structure always, but-for verdict on demand, depth 4 | bounded cause walk plus digests | **theirs** |
| D9 | Retention | pins are refcounts, 150-400 pinned nodes | pins are refcounts, ceiling asserted | same answer, three times |
| D10 | Cast | Sami / Nadia / Tarek / Huda (utility); Yassin / Hala / Fathy / Nour (causality) | 7 residents in `data/world/residents.json` | **data wins** |
| D11 | Objects | 12 (causality); 10-15 (GDD §24) | 15 | 15, inside the range |
| D12 | Intervention record | ledger entry, `LISTENER = -1`, interventions can fail | episode mechanics, write-only log | converges; ledger is the record |

## D1. One second, integer. My minute loses.

`causality-and-time.md` §2.1 argues for one simulated second stored as `int`, with the
loop event-driven so a quiet night costs nothing. My `docs/03` §5 chose one minute.

Their argument is better and my reason for minutes was wrong. I picked minutes because
content is authored in minutes and because a coarser unit is cheaper. But the loop never
visits every second, so a finer unit costs no work at all, and the content compiler can
multiply minutes by 60. What minutes cost is expressiveness exactly where this episode
lives: Hala's round passes at 09:00, she finds the tray empty at 09:05, Mariam gives up
at 09:40. Inside a minute, two events at 09:18:10 and 09:18:40 can only be ordered by
`seq`, which is insertion order and therefore arbitrary. A second is a real ordering that
a designer can reason about; `seq` is a fact about the queue.

So: **the unit is 1 simulated second, `int`**, day 1 00:00:00 is second 0. `docs/03` §5 and
`docs/02` are amended. Everything else in my discrete-event section stands: event-stepped,
`(t, phase, priority, seq)` total order, a per-step work budget, `advance_to_next_notable`.

## D2. The utility document's 10-second tick is not a clock, it is a cadence

`utility-ai-goap.md` §9 calls one tick 10 simulated seconds. That conflicts with D1 and
with the same document's own §4.4, which sets a 5-simulated-minute heartbeat. Two
cadences and a clock cannot all be called "the tick".

Resolution: there is one clock (D1). The 10-second tick becomes a **decision heartbeat
item** scheduled in the queue, and §4.4's 5-minute heartbeat stays as the plan-staleness
floor. Neither is an event, and the earlier wording here said both were, which would have
put a heartbeat that decided nothing into a closed vocabulary with no type that fits it
(`resident.decided` would assert a decision that did not happen). Replayability does not
need one: the queue is state, so a heartbeat item restores with the save, exactly as the
schedule boundary does (docs/02). A heartbeat that finds a choice worth changing commits
`resident.decided`; one that finds nothing commits nothing.

## D3. Multiplicative scoring with buckets wins. My additive terms lose.

My `docs/03` §1 scores a goal with additive integer terms from `goal.utility`, clamped.
The utility document scores a product of normalised, curved, exponent-weighted axes, with
a `MUST`/`WANT` bucket, a 1.15 commitment bonus, 1.10 switch hysteresis, and a 2 percent
tie band.

Theirs is the better model for one reason that matters to this game: **a product can
express a veto and a sum cannot.** `deliver_letter` with no reachable recipient must score
zero, not "high minus a large term". With additive scoring, every veto has to be faked by
making one term enormous, and then the numbers stop being readable in the debug view,
which is the thing the whole design is for. The buckets solve a second real problem: a
committee meeting at 10:30 has to outrank a mild want, and no additive weight expresses
"this one is not optional" without corrupting the scale.

My contribution that survives: **integers at the comparison.** The product is evaluated
in float and quantized to integer milli-units before any comparison, per
`causality-and-time.md` §2.7. The axes are read as integers from the belief, need and
relationship stores and normalised into integers before the curve.

Cost, stated: `goal.utility` in `data/world/goals.json` becomes `goal.considerations[]`
(axis, bookends, curve, weight, invert), and `data/schema` gains the curve and
consideration defs. That is a data migration of 14 goals, not a redesign.

## D4. Belief identity stays a fact id; the arithmetic stays integer

`belief-and-memory.md` stores beliefs as closed-question cells keyed `subject.predicate`
with a float log-odds array. Mine (`docs/03` §2) is one row per `(resident, fact)` with an
integer value, an integer confidence, and integer per-mille log-odds clamped to ±3000.

Mine wins on two points.

**Identity.** `causality-and-time.md` §3.2 makes the causal edge a recorded read, and the
mechanism that makes it affordable is `fact_source_event(fact_id)`: every mutable fact
carries the id of the event that last wrote it. A string key can carry that too, but only
through a lookup that has to be kept consistent, and the provenance pointer is the load-
bearing part. A fact id is a `PackedInt32Array` element; a `subject.predicate` string is
a dictionary probe in the hottest loop in the engine.

**Arithmetic.** Integer log-odds, because §2.7 forbids floats in anything that gates a
discrete outcome, and because a float array in a save file is a determinism claim I cannot
keep across a web build and an iOS build.

What I take from them: their *closed question* is the right definition of what a fact is,
and `data/world/facts.json` already enumerates facts as closed questions with a fixed
domain. Their finding that soft matching lifts the wrong chunk's retrieval from 17 to 61
percent is the reason retrieval has hard slots, and `docs/03` §2 and §3 already say so.

## D5. The event record: their fields, my retention fields, their name for the score

`causality-and-time.md` §3.1 carries `mechanism`, `inputs`, `trace`, `provenance`,
`visibility`, `notability`. Mine carries `cause.kind`, `effects`, `salience`, `text`.
I adopt all five of their additions:

- `mechanism`, because "which rule fired, versioned" is what makes a content lint possible
  and what lets the debug view say *how* as well as *what*.
- `inputs`, because it is the read rule's storage. Without it the graph is correlation.
- `trace`, because GDD §10 asks what evidence an intervention leaves, and a boolean cannot
  answer "who has found it".
- `provenance` and `visibility`, because world fact, resident belief and player knowledge
  have to be separable by a filter, not by convention.

I keep `cause.kind` (theirs has the same enum), `effects`, and `text`, and I add my
`cites` and `pin_refs` (D9).

**One rename, mine loses.** I called the 0-255 importance score `salience`. They call it
`notability`. `salience` is already a term in the memory layer for retrieval activation,
and one word for two quantities is exactly how the two systems will get confused. The
event field becomes `notability`; the memory layer keeps `salience`.

**The scale is mine, and it is 0 to 1000, not 0 to 255.** Adopting their name did not
mean adopting their range: `docs/02`'s worked example scores an event at 820,
`docs/03`'s threshold for "notable" is 600, and `data/world/tuning.json` authors the
notability of a failed expectation at 600. Content and tuning were already in 0..1000, so
the schema now says 0..1000 and the network's bases were rescaled to match. Two scales in
one engine is how a threshold quietly stops meaning anything.

## D6. The authored event network is a new artifact and I want it

I have a closed event-type vocabulary and 23 rules. I do not have a static, authored,
type-level network with `allows(from, to, kind)`, a transitive-closure check in CI, and
design rules encoded as forbidden paths.

That is the cheapest enforcement of a rule this project actually needs: *people change how
they feel because of what they think happened, never because of what happened.* In their
network that rule is an edge that cannot exist without an `interpretation_formed` in
between, checked at build time. In mine it is a sentence in a document.

Adopted as `data/episodes/<episode>/event_network.json`, with the node and edge shape from
their §7.1. It is content, so it is data, and it does not change code to add an episode.

## D7. Absences need to be events. This is a missing system, not a refinement.

The headline of this episode is a letter that does not arrive. My model records what
happened; it has no object for "what was expected by when and did not occur". Their
`expectation_failed` at the deadline, with a cause edge to whatever created the
expectation, is the fix, and it is the single highest-value event type in the game because
giving up is the most legible thing a person does.

Adopted: an `expectation` record (`who`, `what`, `subject`, `by_tick`, `confidence`,
`on_met`), part of the checkpoint, cancelled by a satisfying event, and committed as
`expectation_failed` when the deadline passes. `data/schema` gains the def;
`data/episodes/the_missing_letter.json` gains the expectations the episode depends on.

## D8. Structure always, verdict on demand

I bound the log and keep digests, and my investigation view walks causes to a depth. What
I do not have is their split: edges recorded at commit (Tier A, cheap, structural) versus
a but-for verdict computed by replay when the player asks (Tier B, expensive, cached per
session).

I want it, for a reason that is not about elegance. It is the only mechanism that lets the
game say **"this would have happened anyway"**, and that sentence is what makes the
player's agency credible instead of flattering. Their §9.4 shows the same intervention
being `NECESSARY` for one effect and `IRRELEVANT` for another in the same chain, computed
rather than authored.

Adopted, including the refusal: if the run cannot be reproduced to the stored hash, the
verdict is `INCONCLUSIVE` and the UI says so. A game that admits uncertainty at the one
moment it cannot verify is more trustworthy than one that always has an answer.

## D9. Pins: three documents and the schema agree

Their §7.2 asks for pins as reference counts, a `cites` field on digests, and a ceiling of
150-400 pinned nodes, and it calls the pin count a thing to assert. That is what the schema
settled before I read it: `eventRecord.pin_refs`, `eventRecord.cites`, retention owned by
the memory system, an assertable pin ceiling.

No conflict. Recorded here so nobody re-opens it: **pins are refcounts, forgetting drops
the count, zero means evictable and not deleted, and the ceiling is asserted.**

One addition to D9, recorded late because it arrived as a defect rather than as a
disagreement: **the snapshot carries `log_head` and never the log.** The log is
append-only, the save layer owns its file, and the simulation never reads it back, because
a mechanism that read the log would make determinism depend on retention. The first
implementation returned the live log array inside the snapshot, so a caller could empty
the simulation's log by editing the copy it was handed. docs/04 invariant 9 now states the
rule; docs/02 states what an id has to survive.

## D10. Three casts for one episode. Data wins.

The utility document's cast is Sami, Mariam, Nadia, Tarek, Abu Khaled, Huda. The causality
document's is Mariam, Yassin, Hala, Fathy, Nour, Abu Khaled. Mine is seven residents in
`data/world/residents.json`, and the episode is written against them.

`data/` wins, because content lives in data and a worked example in prose is an example.
Both documents' sections need re-casting against the data files; I am not re-casting the
data to match prose. This is the one place where I am not negotiating, and it is a
five-minute edit in their files rather than a schema change in mine.

Until that edit lands: the names in `docs/algorithms/utility-ai-goap.md` and
`docs/algorithms/causality-and-time.md` are **illustrative only**. They are not canonical
people, they do not appear in `data/`, and no episode, test or save may reference them.
The cast is `data/world/residents.json` and nothing else.

## D11. The object count

`causality-and-time.md` §8.4 says 12. GDD §24 says 10 to 15. The tally is written in one place,
the file map in `docs/README.md`, and `data/validate_data.py` checks it against the GDD range, so
no other prose restates it. It stands inside the binding range and the episode uses every object.

## D12. The ledger

Their §4.1 makes the intervention ledger the only input the simulation accepts, entries
committed as ordinary events with `actor = LISTENER`, and interventions allowed to fail
their preconditions. That is my write-only-log rule stated as a data structure, and my
episode already carries a 3-intervention budget.

Adopted. One clarification from my side: the episode's authored initial state is content,
not ledger, so a replay from an empty ledger is the no-intervention world.

## What converged, and should not be re-litigated

1. **Determinism is a precondition, not a preference.** All three documents reach it from
   different directions. `(content_version, world_seed, intervention_ledger)` is the whole
   input, and a state hash over a canonical serialization is the test.
2. **Three records, not one.** Event (what happened), belief (what one resident thinks),
   player case file. Their §3.3 names four epistemic levels and stores three, which is the
   same split.
3. **Hard slots select, soft matching biases.** The belief document proves it, the utility
   document assumes it for the confidence axis, and `docs/03` §2 settles it. Three
   independent arrivals at one answer.
4. **Named RNG streams keyed by `(world_seed, purpose, entity)`.** Adding a resident must
   not change an existing resident's draws.
5. **The log is write-only to the simulation.** Their §5.5 makes it a test: run with the
   log off and the state hash must match.
6. **Interventions never write a belief or a goal.** They write world state and information
   availability, and the resident has to perceive the difference.

## What I owe as a result

Ordered by what unblocks the most work. None of it is optional, and none of it is in this
commit unless the line is checked.

- [ ] `docs/02`: the event record gains `mechanism`, `inputs`, `trace`, `provenance`,
      `visibility`, `cites`, `pin_refs`; `salience` becomes `notability`.
- [ ] `docs/03` §5: the clock is integer seconds, event-stepped; the 10 s decision
      heartbeat and the 5-minute plan heartbeat are queue events.
- [ ] `docs/03` §1: scoring is the multiplicative form (D3); the additive section is
      replaced, not kept as an alternative.
- [x] `data/schema`: `expectation` def; `eventRecord` gains the five fields and the
      rename; `goal.considerations[]` and `curve` defs.
- [ ] `data/episodes/the_missing_letter.json`: `expectations[]`, and
      `event_network.json` beside it.
- [ ] `data/world/goals.json`: migrate 14 goals from additive terms to considerations.
      This is the one item left open, and it is a content migration, not a decision.
- [ ] Their two worked examples re-cast onto the cast in `data/world/residents.json` (D10).
