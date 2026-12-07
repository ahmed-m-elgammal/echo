# The world data schema

`data/schema/echo.schema.json` is the machine contract. This document is the human one:
what each entity is for, what it is not for, and one worked example of each.

JSON is canonical. The Godot layer loads these files into typed Resources at startup
and never writes them back. A designer edits JSON, not a `.tres`, because JSON diffs,
validates, and can be checked by `data/validate_data.py` in CI without opening the
editor.

## Conventions that apply to everything

| Rule | Why |
|---|---|
| Time is `t`, an integer minute since the episode clock started | no timezones, no wall clock, no float seconds |
| Continuous values are integers in thousandths (`trust_milli`) | floats differ between web, iOS and desktop, and determinism dies with them |
| Probabilities are per-mille integers (`p_permille`) | same reason, plus they are easier to tune by hand |
| Ids are `snake_case` and never reused | a save that references an id must keep meaning the same thing |
| Anything is referenced by id, never embedded | one file owns each fact about a thing |
| Keys starting with `_` are notes and are ignored by the loader | documentation that cannot drift from the data |

## Load order

```
data/world/traits.json          vocabulary
data/world/needs.json           vocabulary
data/world/actions.json         vocabulary
data/world/facts.json           world truth
data/world/spaces.json          geography
data/world/locations.json       geography
data/world/objects.json         placement
data/world/residents.json       cast
data/world/goals.json           cast
data/world/relationships.json   cast
data/world/schedules.json       cast
data/world/plans.json           behaviour, as data
data/world/rules.json           behaviour
data/world/tuning.json          numbers that are not code
data/world/event_text.json      the words an event renders as
data/episodes/<episode>.json    the episode, which references all of the above
data/episodes/<episode>.event_network.json   what may cause what
```

Vocabulary first, then world truth, then geography, then cast, then behaviour, then
the episode. `validate_data.py` checks that every reference resolves, so a load that
would fail at runtime fails in CI instead.

Four validators run without Godot and are expected to be green before anything is pushed:
`validate_data.py` for references, MVP counts and the pre-clock block; `validate_schema.py`,
which checks every authored record against the same schema subset
`sim/content/schema_check.gd` implements, so a bound that would refuse a real record fails
here rather than in the engine; `validate_network.py` for the event network; and
`validate_guards.py`, which refuses a guard term nothing can produce, a flag nothing reads
and a belief nothing grants, then reports how many rules can fire from the authored start.

## tuning, event text and plans

Three files carry numbers and words rather than records, and each owns exactly one thing.

- **`data/world/tuning.json`** owns the behaviour-changing numbers that must not live in
  a `.gd` file: the step's event budget, the settle-pass iteration cap, the notability of a
  failed expectation, the notability floor at which a step flags an event as notable, the
  pin ceiling, and a closed `memory` block of eleven numbers for the ACT-R store. One object,
  `$defs.tuning`, seven keys, every one of them required and every one an integer. Adding a
  number here is a content change; adding one to code is a review failure.
- **`data/world/event_text.json`** owns the one legible line every event renders as, keyed
  by event type and then by the subject token the mechanism carries, `$defs.event_text`.
  It is the render-template lint docs/02 asks for, in file form: an authored expectation
  with no line here is a load error, not a blank line on screen.
- **`data/world/plans.json`** owns the fourteen authored plan templates, one per goal,
  `$defs.plan`. **Plans are data.** The planner expands and checks a template against the
  resident's perceived world; it does not invent one, and changing what a resident does
  next is an edit to this file rather than to code.

One scale for notability, 0 to 1000, shared by `eventRecord.notability`, the tuning value
and the network's `notability_base` (docs/07 D5).

## Who opens the files

Nothing under `sim/` opens a path. `ContentDb` is handed the text of every file by the
presentation layer and validates each record against this schema. That is how
"data-driven" and "no file IO in the simulation" are both literally true rather than
approximately true (docs/04 invariant 3).

## The predicate and effect language

Goals, rules and interventions carry strings like
`yusra.believes f_letter_missing and yusra.space == 'hall_main'`. Those strings are
data, and the evaluator that reads them is a fixed, closed grammar. This is the piece
that makes the data-driven requirement true rather than nominal: a designer adds a rule
or a goal without touching code, because the grammar already covers what they need.

**Predicates** (what `when`, `satisfied_when` and `legality` use):

| Form | Means |
|---|---|
| `r.space == 'id'` | resident is in that space |
| `r.believes f_id` | belief exists with confidence above 600 |
| `r.belief(f_id).confidence_milli >= n` | numeric belief test |
| `r.believes f_id == value` | belief holds a specific value |
| `has_trait(r, name)` | membership: the resident carries that trait id from traits.json |
| `modifier(r, name) <op> n` | the sum of that modifier over the resident's traits, from traits.json; the names are the modifier keys traits.json already holds |
| `object_in(a, b)` | object a is inside container b |
| `object_visible(r, o)` | the object is in the resident's own space, or the object's space is named in that space's `visible_from` list |
| `r.holds o` | the resident is carrying that object: it is in their inventory, which is not a space |
| `<space>.locked_by(o)` | the space named before the dot is locked by object o, as `hall_store.locked_by(obj_keys)` |
| `rel(a, b).trust_milli >= n` | relationship scalar test |
| `need(r, n) < v` | need below a threshold |
| `t == n`, `t >= n` | clock test |
| `count(r in cast where P) >= n` | counting over the cast |

`P` inside a count is a predicate from this same table with the bound variable standing for one
resident, `count(r in cast where r.space == 'hall_main') >= 2`. There is no second vocabulary for
the inside of a count, and no `where` field on a resident: a field after a resident's name is one of
`space`, `believes`, `belief()`, `holds` and `transition`, and anything else is a term that reads as
false for every resident without failing.
| `state.path == value` | episode state test |
| `and`, `or`, `not`, parentheses | composition |

**Effects** (what `then` and `effects` use):

| Form | Means |
|---|---|
| `emit <type> {k: v}` | emit an event of a type from the closed vocabulary |
| `move <obj> to <space>` | relocate an object. The edge is recorded on the event the rule's firing already writes; `move` does not emit an event of its own, so a rule that wants an `object.moved` line in the log says `emit object.moved {...}` beside it |
| `move <obj> to <r>.inventory` | put an object into a resident's hands, which is the only way a `holds` term becomes true |
| `move <obj> to <space> {container: <object id>}` | relocate into a container. The value is an object id like any other referent, not a name: a container the world has no row for is a dangling reference that the loader refuses once the referent check lands, and until then it is stored as written and the day still runs |
| `belief.gain <r> <f> <confidence>` | give a resident a belief, with a source |
| `belief.revise <r> <f> <value>` | contradict an existing belief |
| `rel.delta <a> <b> <field> <n>` | adjust one relationship scalar, clamped |
| `need.delta <r> <need> <n>` | move a need, clamped between 0 and 1000 |
| `memory.encode <r> <salience>` | encode the current event for a resident |
| `schedule.nudge <r> <window>` | slide a schedule block, if it has flex |
| `state.episode.<path> = <value>` | set an episode flag |

Two units and two constants need saying, because both have already been written wrong
once.

`n` in a clock test is authored in **minutes**, like every other authored time, and the
parser compiles it to the clock's seconds (docs/07 D1). So `t > 800` is 20:20 into the
episode, not 800 seconds into it. A predicate that compared a raw seconds literal would be
right for nobody reading the data.

`r.believes f_id` tests against `cue_confidence_milli` from the tuning `belief` block, not
against a literal 600. The number moves when the design moves, and a grammar that
hard-coded it would keep the old line after the tuning changed, which is the same defect as
a constant repeated in two files.

Every predicate and effect in the shipped data uses one of those forms. If a designer
needs a form that is not there, the honest question is whether the mechanic is new or
only the wording is. The grammar makes the first case visible instead of hiding it in
code.

## trait

A trait exists only if it moves a decision. Each carries a small set of integer
modifiers that sum into the resident's derived modifier vector, plus a
`readable_in_play` clause, which is the line the profile screen shows instead of the
adjective. Fourteen traits for the MVP, closed vocabulary.

```
{
  "id": "anxious",
  "name": "Anxious",
  "modifiers": {
    "risk_tolerance": -200,
    "credulity": 150,
    "conflict_avoid": 150,
    "perception": 100
  },
  "readable_in_play": "checks the same thing three times",
  "evidence": [
    "rehearses a sentence before saying it",
    "assumes the worst reading of silence"
  ]
}
```

Yusra is `earnest, anxious, meticulous, loyal`, which sums to high duty weight, low
risk tolerance, high conflict avoidance, high detail attention. That vector is why she
hides the letter instead of reporting it: the combination that makes her good at the
job is the combination that makes her lie about it.

## need

Six needs. Two run on the clock and decay; four move only when an event writes them.
Nothing else in the MVP is allowed to be a meter.

```
{
  "id": "security",
  "name": "Things as they should be",
  "kind": "event",
  "decay_per_hour_milli": 0,
  "baseline_milli": 500,
  "urgent_below_milli": 250,
  "satisfied_by": [
    "confirm",
    "fix"
  ],
  "goal_weight": 150
}
```

Clock needs are never mutated per step. A need's value at time `t` is computed from its
value at `last_update_t` and the elapsed minutes, which is why the day's event count is
bounded by what happens rather than by how long it lasts. docs/02's bounding-the-log section
carries the numbers, in one place, so this file does not repeat them.

## goal, plan and action

Three files, one idea: what a resident wants, the shape of how they get it, and the
primitives they can actually do. A goal is a pressure with a satisfaction predicate and
a utility sum. A plan is a named sequence of actions, in data. An action is one of ten
primitives with preconditions and effects in the DSL.

Splitting plan from goal is what lets a designer change behaviour without touching
either: rewrite `plan_conceal` and Yusra's lying becomes different lying, while her goal
and the actions stay put.

```
{
  "id": "plan_conceal",
  "goal": "g_yusra_avoid_blame",
  "steps": [
    "act_look {obj: obj_tray}",
    "act_wait",
    "act_talk {other: mariam, topic: the_post}"
  ],
  "summary": "looks again, says nothing, tells Mariam the post has not come",
  "replan_when": "any step precondition fails or the goal is invalidated"
}
```

## rule

A rule is the only thing in the data that reacts, and each one names the beat it exists for in
`beat_ref`. That reference has
to resolve to a beat in the episode, so a rule pointing at a beat that was renamed or cut
fails the load rather than sitting there looking alive. The check runs the other way too:
a beat no rule names fails the build, because a beat nothing reacts at is a moment on the
timeline with no mechanism behind it. That is Appendix B applied to the beats.

`beat_ref` names the beat a rule exists for. It does not constrain when the rule fires: a rule
fires at the first step its guard holds, which can be long after its beat and is sometimes a whole
scene later. Hoda's break names the meeting because it needs the blame to have landed there, and
the largest gap in the episode today is seventy-two minutes, on the two rules that wait for Abdo to
walk into the store room. The distribution of rules over beats is not written down here because it
drifts with every content change; `validate_data.py` checks the two halves that matter, a
`beat_ref` that does not resolve and a beat no rule names.

Which beat a rule serves is a judgement wherever the rule has no moment of its own, and
the judgement is recorded in `_authored_for_note`: why this beat and not the one next to
it. The note is never the only record of which beat a rule serves; `beat_ref` is, because
a sentence cannot be checked and a reference can.

```
{
  "id": "rule_sami_takes_letter",
  "summary": "sami takes the envelope because of the name on it",
  "when": "sami.space == 'hall_store' and object_visible(sami, obj_letter) and sami.believes f_mariam_brother",
  "then": [
    "move obj_letter to sami.inventory",
    "belief.gain sami f_sami_took 1000",
    "emit object.taken {obj: obj_letter}",
    "memory.encode sami 900"
  ],
  "p_permille": 1000,
  "priority": 850,
  "beat_ref": "b_take",
  "_authored_for_note": "the ten-second bad decision at 161 s, in the yard for the ladder."
}
```

`episode_seed` is true on the one rule that fires before the clock starts,
`rule_abdo_moves_tray` at t = -740 (Wednesday 18:40), which is why its event has no cause of
its own. The flag exists so that exemption is a fact the loader and the validator can check:
a rule that fires before the clock without the flag fails, and so does a rule that carries
the flag without firing before the clock. docs/04 check 8 is the check that needs it.

A seed rule also requires the episode's `pre_clock` block, and the block requires at least
one seed rule: neither is expressible alone. A seed rule's `p_permille` must be 1000, because
the pre-clock pass has no random stream to draw from. `pre_clock.at_t` has to name the same second as
the rule, which is checked, because a block twenty minutes away from the rule it exists for
reads as correct. docs/02 has the pass itself.

A guard may read a resident's `believes`, `space`, `holds` and `transition`, a trait and a
need, and nothing else about them. Everything else it needs is a flag under `state.episode`,
which is the only mutable namespace there is: effects write it and `pre_clock` writes it, and
no effect can write a resident attribute. That is why a guard reads
`state.episode.abdo_was_asked` and not `abdo.was_asked`. The distinction is not stylistic:
an attribute nothing can write is a guard that can never be true, and four of them once sat
in this file switching off most of the back half of the day while every check passed.
`validate_guards.py` refuses both halves of that: a term with no producer, and a flag with no
reader. A `holds` term is the object side of the same check, and it runs the same three
directions: a hand a guard reads needs a rule that moves the object into it, a move into a
hand needs a rule or an outcome predicate that reads it, and an object has to start in a
space or be moved into one.

A declared boolean that nothing has written reads as false, so `state.episode.x == false` is true
from the start and `not state.episode.x` is the same test. A rule that needs the opposite has to
have a writer, which is what the producer check above enforces; the engine's answer and the
check's assumption are the same answer, and both are written down here rather than inferred from
a null.

Every name in a rule resolves, and a name that resolves to nothing is refused rather than stored.
A move's object, space and container; the resident and the fact in a belief; the resident and the
need in a `need.delta`; both ends and the axis of a `rel.delta`; and in a guard every resident,
space, object, fact, need, trait and relationship axis. The failure is not hypothetical: the crates
were a container name with no row, `asker` and `room` were residents no file defines, and
`rel.delta ... trust` named a column `relationships.json` does not have. All three ran, because
nothing read them yet, which is the same shape as a guard term with no producer one layer out.
`validate_data.py` reads every field the grammar defines and names the field and the value, and
docs/04 check 17 makes the loader refuse the same names at load.

`p_permille` below 1000 draws once per opportunity, an opportunity being the step the guard becomes
true, from a stream named `rule:<id>`. Per rule and not per step: a rule whose guard persists does
not fire every step, and a stream that carried the step would make retuning one rule shift that
rule's later draws, so the number the author wrote would stop meaning what they meant. 1000 draws
nothing, and the outcome varies between seeds and is identical within one. That is the whole of
controlled variation: a designer tuning how often Yusra cracks is changing one integer.

### Known gap: no rule reads a relationship, a trait, or a modifier

Seven `rel.delta` effects move trust, affection and resentment across the day and not one guard
reads any of it back, so how two residents feel about each other cannot change what either of
them does. Traits reach the rules not at all: membership is authored on the resident, the modifier
numbers in traits.json are declared, and no guard asks about either. A resident's disposition is
a description rather than a cause, and the modifiers are the third dimension in the same state. That is the same class of defect as a flag nothing
reads, one level up, because it takes two dimensions of the cast out of the simulation and
leaves the look of them in the result.

Needs are the exception, and they were nearly lost with the other two. Four guards read a need
and all four wrote it as `yusra.security < 400`. The parser compiles `who.attribute <op> n` to a
trait test whatever the name is, and no resident has a trait called security, so the four rules
carrying the spine, the lie, the confrontation, the confidence broken and the confession, would
have been dead in a way every scan of the file passed. They read `need(yusra, security) < 400`
now, `validate_guards.py` refuses the attribute form, and the check that let them through was
the same mistake one level down: it looked the name up in the needs vocabulary instead of
asking what the parser makes of the term. A vocabulary is checked by parsing it, not by
searching the text for it.

Relationships and traits are one gap rather than two, because they are the same finding. Two
entries would invite two fixes at two different times, and the second would have no baseline
because the first moved it.

It is not that nothing in the design reads them. The planner scores goals on need pressure, on
relationship scalars toward everyone present and on trait modifiers (docs/03, algorithm 3), so
once it is built all three can move a resident between beats. What none of them can do is change
the story: every outcome flag is decided by the rules, and no rule reads a relationship or a
trait.

The fix is not to scatter those terms into guards now. A term added today would move the outcome
families before the engine has measured them, and a sweep taken across both changes at once
could not say which one moved the rate. The shape of it is to gate the three places where
feeling should decide whether someone does the thing: Nabil confronts Sami on his trust in him
rather than on his belief alone, Yusra confesses on what she thinks Mariam thinks of her, and
Rasha goes back for the envelope on her own nerve. Then a day with high trust between two of
them plays differently from a day with none. That is a content change to make with a measured
baseline in hand, as the first piece after the intervention set. The episode carries the same
gap as `_known_gaps`, so the data says it as well as the document.

Nothing about it is blocked on code: the guard parser already reads `rel(a, b).field <op> n`,
`need(r, name) <op> n`, `has_trait(r, name)` and `modifier(r, name) <op> n`, so the change is
data and a re-measurement, not a
language.

## resident

The largest record, and the one that decides whether the cast feels authored or
generated. Traits, needs and goals are the mechanism; `history`, `secrets`, `boundaries`
and `if_untouched` are the person. The simulation never writes any of them.

```
{
  "id": "abdo",
  "name": "Ustaz Abdel-Rahman Selim",
  "age": 66,
  "role": "retired schoolteacher; holds the hall keys",
  "home_space": "hall_back_room",
  "traits": [
    "pedantic",
    "kind",
    "proud"
  ],
  "needs": {
    "energy": 560,
    "hunger": 700,
    "belonging": 380,
    "security": 520,
    "esteem": 340,
    "duty": 820
  },
  "goals": [
    "g_abdo_keep_hall",
    "g_abdo_be_needed"
  ],
  "perception": {
    "acuity_permille": 380,
    "notices": [
      "a chair out of line",
      "a door left unlocked"
    ],
    "misses": [
      "anything written at arm's length",
      "a face across the yard"
    ]
  },
  "speech": {
    "register": "formal, corrects your grammar affectionately",
    "tells": [
      "says he will look into it when he cannot see it"
    ]
  },
  "secrets": [
    {
      "id": "sec_abdo_eyes",
      "text": "He cannot read at arm's length.",
      "reveals_fact": "f_abdo_eyes",
      "known_by": [
        "abdo",
        "hoda"
      ],
      "pressure_to_tell": 200
    }
  ],
  "if_untouched": "Unlocks at nine, sits in the back chair until one, chairs the meeting by habit, and never learns he moved the letter."
}
```

`perception.acuity_permille` of 380 is not flavour: it is what makes the tray label
invisible to him at arm's length and legible at reading distance, which is the whole
mechanism of the reveal intervention. A trait without a number like that is decoration.

## relationship

Section 9.3 lists seven axes. Seven correlated scalars are unreadable on a profile
screen and untunable in practice, so the MVP keeps four and derives the rest: suspicion
is a function of trust and of beliefs about that person, and dependency is a fact about
the world, not a feeling.

All 42 directed pairs are authored. A pair with all zeros is a pair that has never
mattered, which is itself information.

```
{
  "from": "rasha",
  "to": "nabil",
  "trust_milli": -400,
  "affection_milli": -300,
  "resentment_milli": 700,
  "respect_milli": -200,
  "history": [
    {
      "t": -1051200,
      "what": "he short-changed her mother on the credit book",
      "delta_trust": -500
    }
  ]
}
```

## location and space

A location is a place with a social meaning; a space is a room inside it. The split is
what makes locking a door and working out who could have seen something answerable
without pathfinding, and it keeps the map from becoming a flat list of props.

```
{
  "id": "hall_store",
  "location": "hall",
  "name": "Store room",
  "private": false,
  "locked_by": "obj_keys",
  "visible_from": [],
  "capacity": 2
}
```

The `visible_from` list earns the split. Empty means the store room has no witnesses,
which is why the letter can move there unseen. The yard lists the roof, the stairwell
and Rasha's window, which is why she is the only witness and why her account is worth
450 clarity rather than 950.

One term reads this list, and it names whose eyes it is using: `object_visible(who, o)` is true
when the object is in that resident's own space, or when the object's space appears in
`visible_from` for the resident's space. That single sentence makes Sami standing in the store
room and Rasha standing in the shop back the same test, and it is why an empty `visible_from` is a
fact about the day rather than a default.

## object

Every object is a row, and a container is always another row's id: the object file's
`container`, a move's `{container: ...}` and a guard's `object_in` all take the same id, so a
container is never a word in prose. A thing that holds other things and nobody carries is
therefore an object like any other, with `kind: container`. The fields that make an object a
mechanism rather than scenery are `readable`, `reveals_facts`, `conceals_facts`, `container` and
`versions`.

```
{
  "id": "obj_tray_label",
  "name": "The tray label",
  "kind": "sign",
  "space": "hall_store",
  "container": "obj_tray",
  "portable": true,
  "readable": true,
  "reveals_facts": [
    "f_tray_important"
  ],
  "conceals_facts": [],
  "versions": [
    {
      "v": 0,
      "text": "REGISTERED POST IN THIS TRAY. DO NOT CLEAR."
    }
  ]
}
```

`versions` is how the alter-message intervention stays honest. Version 0 is canonical;
every later version is an authored variant with the fact it replaces. The intervention
bumps the version and never rewrites, so the original stays in the record and a resident
who read version 0 now holds a belief that contradicts the object. That contradiction is
the clue.

## schedule

One day per resident, as contiguous blocks that cover the clock exactly. `flex_minutes`
is how far a block can slide when the player creates a meeting; zero means the resident
will not move and the intervention is refused with a reason. `interruptible` marks the
blocks the episode depends on.

Covering the clock exactly means from minute 0 to the episode's `clock_end_t`, with no
gap, no overlap, and the last block ending on the declared end. `validate_data.py`
checks that per resident and names the last authored minute beside the declared end,
because a schedule that stops at noon still looks finished: every block is plausible,
every reference resolves, and only the clock shows the missing afternoon. A resident who
genuinely does nothing for part of the day gets a block that says so, not a gap.

Crossing from one block to the next is derived by the scheduler, not authored, and it
commits no event: docs/02, "A schedule boundary is not an event", says why and what a
boundary is allowed to do. The last block's end is derived as a boundary too, at
`clock_end_t`, and it moves nobody: it is there so the clock reaches the declared horizon
rather than stopping at the last block that began.

Sami's ladder block is the one that matters: a ten-minute errand at 09:30 with ten
minutes of flex, and the only reason a nineteen-year-old is inside the hall yard when
the letter is one metre away. Remove that block and the episode cannot happen. No
validator catches that; a designer reading the schedule does.

## fact, belief, memory

Three records, kept apart on purpose.

A fact is world truth, with a learnable_by list naming who could come to know it and
through which channel. A belief is one resident's value for one fact, with a confidence
and a source; it may hold a different value from the fact, and that is what a wrong
belief is. A memory is what a resident encoded of an event, with a salience and a
retrieval history.

Nabil holds the fact about Tarek's share at 800 with the value false. The fact says
true. No code knows he is wrong; he has a different value for the same id, and the
investigation screen can show both without either one lying.

## intervention and episode

Interventions and the episode are data too. Four player-facing types, each with its
targets, legality predicates, a reason code and a sentence for every way it can fail, a
token cost, and a trace describing what residue it leaves and who could find it.

See the episode document for both.

The episode also carries `pre_clock`, the world at the second before the clock starts, which is
where an `episode_seed` rule fires. It is optional, and an episode whose first event happens
at t=0 has none.

```
"pre_clock": {
  "at_t": -740,
  "spaces": { "abdo": "hall_store" },
  "state": { "episode.weather.floor_wet": true }
}
```

`at_t` is negative minutes. `spaces` is presence at that second. `state` is a map from a dotted
state path to a scalar, applied as-is into world state so a guard reads it the way it reads
state a rule wrote; the paths live under `episode.`, which is the namespace rule effects
write, so `pre_clock` is a second writer of that namespace rather than a namespace of its
own, and a key outside it fails the build. Nothing is cleared when the clock starts; docs/02
states the pass.

### outcome predicates, families and objectives

The outcome layer is a third grammar and it is written in the episode, not in the world. A
predicate is an expression over five forms:

| Form | Means |
|---|---|
| `r.believes f_id` | that resident holds the fact |
| `r.held(o)` | that resident is holding the object; the outcome layer's spelling of the guard's `r.holds o` |
| `axis(a, b)` | the relationship between two residents, classified `repaired`, `unchanged` or `worsened` against its authored values. Both ends have to be residents and the row has to exist |
| `count(v in cast where P)` | how many of the cast satisfy P, with P written in the guard table above and `v` standing for one of them. The comparison sits inside the count, because the count is a value rather than a test |
| `state.episode.<path>` | a declared state path, from `state_paths` |

joined by `and`, `or` and `not`. A family's `signature` and an objective's `scores` name
predicates by id, and an objective may name one of the predicate's declared values after a colon,
as `+op_meeting_roof:approved` does. Every name resolves: a resident, a fact, an object, both ends
of an axis and the row between them, a state path declared in `state_paths`. A predicate naming
something the world does not have can never read anything, and a family scoring on it can never be
reached, which is why `axis(mariam, tarek)` became the belief it was standing in for: Tarek is not
a resident and has no relationship row, so nothing could have read it. Predicates nothing scores
are allowed and are counted, because a sub-state axis that varies inside a family is worth naming.
