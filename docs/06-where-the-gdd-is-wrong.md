# Where the GDD is wrong

Eight places where following the document would break something the document is
trying to protect, and what I did instead. Nothing here is smoothed over.

## 1. The event record cannot hold interpretation

Section 11 asks the event record to contain character interpretation and player
inference, and four paragraphs later says not to present uncertain interpretations
as objective truth. One object cannot be both.

Fix: three records. An event is what happened. A belief is what one resident thinks,
with a confidence and a source. A player hypothesis lives on the player side and is
never read by the simulation. The screen joins them when it draws.

## 2. An event cannot know its consequences yet

Section 11 also lists consequences created as a field of the event. At the moment of
emission there are none; they happen later, if at all. An append-only record that
claims otherwise has to be rewritten, and a log you rewrite is not a record.

Fix: edges point backwards. The child names its causes. Consequences of an event are
a query, not a field.

## 3. Bounded history and full history are both required

The performance section forbids unbounded growth. The event section wants every
meaningful action recorded. The acceptance criteria want the chain inspectable. As
written, the third stops being possible once the first two are honoured by deleting
old events.

Fix: tiered retention with pinning, tombstones and span summaries, plus one hard
rule that makes it safe. The simulation never reads the log, so compaction can be a
pure function of the log and the pin set.

## 4. The document describes two different letters

One part says it vanishes on the morning it is meant to be read aloud. Another says
it is left at the hall and never reaches Mariam. Those are two different episodes.

Fix: it is addressed to Mariam, delivered to the hall because the postbox is broken,
and Tarek asks her to read it out at the meeting. Both readings become true.

## 5. Altering a message is two mechanics wearing one name

Change or delay, the table says. Changing what a note says needs either free text,
which the technical section rules out, or authored variants. Delaying needs a clock.

Fix: objects carry authored versions and the player picks one. The bump is recorded
as a version, so the original survives.

## 6. Eight interventions listed, four in scope, not a clean subset

Planting evidence and revealing a clue are merged in the scope list. The other
three each need machinery the scope section does not fund.

Fix: four player-facing types, with reveal and plant as two mechanic types behind
one button. The rest are named post-MVP alongside what would unlock them.

## 7. Seven relationship axes, but simple values in scope

Seven correlated scalars cannot be read on a phone screen and cannot be tuned.

Fix: four, namely trust, affection, resentment and respect. Suspicion is derived from
trust and beliefs, and dependency is a fact rather than a number.


## 8. Traits alone would give seven copies of one person

A short closed trait list, reused across a cast, buys variety in numbers and sameness in
behaviour.

Fix: every trait maps to decision modifiers, and each resident also carries authored
history and secrets that no trait can generate.

## 9. Deterministic where practical is too weak a promise

The technical section asks for determinism where practical and reproducibility good
enough for debugging. The acceptance criteria need a trustworthy investigation screen,
and the replay-based counterfactuals in the algorithm doc need exactness.

Fix: full determinism from a seed, integers only, named random streams. Anything less
and the game cannot prove its own explanations.

## 10. The playtest asks for one cause where the design has several

The validation plan asks testers to identify which event caused the outcome, singular.
The causality section defines contributing factors, so a correct answer often has two
parents.

Fix: ask for the strongest edge or for a chain, and record which the tester gave. If
testers reliably name one of two real parents, the causal display works. If they name
something unrelated, it does not, and no amount of extra content fixes that.
