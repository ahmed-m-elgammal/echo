# Twelve decisions

The one-screen version. The reasoning for each is in `docs/07-interface-divergences.md`.

| The decision | Who won | Why, in one line |
| --- | --- | --- |
| Time moves in seconds, not minutes | theirs | A minute cannot order two things inside itself. Seconds can, and it costs nothing. |
| Residents think on a heartbeat, not every second | theirs | Checking a plan every ten seconds is a habit, not a clock. |
| A wish is a product of factors, not a sum | theirs | One factor at zero cancels the wish. A sum cannot do that without fake huge numbers. |
| Beliefs are stored per fact, in whole numbers | mine | "Where did this come from" must answer instantly, and decimals drift between a phone and a browser. |
| The record of an event gains six fields | theirs | Which rule fired, what it read, what evidence it left, who may know. Without them you cannot show why. |
| Each episode declares what may cause what, and a test enforces it | theirs | "People change how they feel because of what they think happened" becomes a build failure, not a hope. |
| Things that did not happen are recorded | theirs | The letter not arriving is the whole story. It has to be in the log. |
| The game can prove "this would have happened anyway" | theirs | It re-runs the morning without your change. That is what makes credit for your change believable. |
| A memory keeps the moment it came from alive | both | Three documents and the data model arrived at the same answer on their own. |
| The seven residents in the data are the cast | mine | A worked example in a document is an example. The data is the world. |
| Fifteen objects, not twelve | mine | The brief allows ten to fifteen, and the episode uses all fifteen. |
| Everything you do is one list, and the list is the only input | theirs | Save, replay, undo and "why" all come out of that one list. |

## Settled, not reopening

- Three separate records: what happened, what one resident thinks happened, what you think happened.
- Same seed and same choices give the same morning, on any device.
- The truth wall: residents act on what they believe, never on what is true.

## Still open

- The numbers behind what a resident wants came from the old model. Playing it is what settles them.
- Spreading a rumour is designed but not in the first episode. Costing it is what settles it.
- Two design documents still use their own made-up names in their examples. An hour of editing, no decisions.

## What a yes means

Implementation starts, PR #1 merges, and the first playable is built against these contracts.
