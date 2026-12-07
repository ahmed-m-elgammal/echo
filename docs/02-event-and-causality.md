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

Twenty-eight types. If a designer needs a twenty-ninth, the honest question is whether
it is a new kind of thing or a new *text* on an existing kind. Almost always it is the
latter, and Appendix B says the latter does not get a type.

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
    "rule": "rule_sami_takes_letter",
    "decision": "dec:0088",
    "intervention": null
  },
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
  "salience": 820,
  "text": "Sami took the envelope from the store-room shelf.",
  "pinned": false, "pinned_reason": null
}
```

Six things to notice, because each is a design decision:

- **`seq`** exists so two events in the same minute have a stable order. Replay depends
  on it; so does the tie-break in the clock.
- **`cause.direct`** holds only events without which this could not have happened at
  that moment. `enables` means a standing condition was satisfied by that event;
  `trigger` means it fired the rule. Two parents is normal and is the point.
- **`cause.contributing`** is the probability budget, not a mechanism. The four weights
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

The investigation screen joins them at render time. That is what lets it show a
confirmed fact and a character's assumption in the same timeline without lying about
which is which, which is acceptance criterion 29's "distinguish confirmed facts from
character assumptions" made structural rather than stylistic.
