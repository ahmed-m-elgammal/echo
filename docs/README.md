# Simulation model: data and interfaces

This folder is the canonical data layer for Echo Worlds. Everything else, the Godot
layer included, is built on top of it.

It is a proposal for review, not a settled architecture. Nothing here should be treated
as agreed until Ali has signed off on the five algorithms and the data model.

## Read in this order

| Document | What it settles |
|---|---|
| `01-world-data-schema.md` | every entity, the conventions, the predicate and effect language, one worked example each |
| `02-event-and-causality.md` | the event record, how a cause is written, how the log is bounded, what the investigation screen reads |
| `03-five-algorithms.md` | utility AI plus GOAP, Bayesian beliefs, ACT-R memory, causal models, the clock: what each owns, reads, writes, must never do, and the honest MVP version |
| `04-headless-contract.md` | the seventeen entry points, the invariants, the snapshot, fourteen contract tests |
| `05-the-missing-letter.md` | the first episode written out: what happened, who knows what, who is wrong, the four interventions, four outcome families |
| `06-where-the-gdd-is-wrong.md` | ten places the design document contradicts itself or will not work, and the fix |

## The data

```
data/schema/echo.schema.json        the machine contract, 23 definitions
data/world/traits.json              14 traits, each mapped to decision modifiers
data/world/needs.json               6 needs, 2 on the clock
data/world/goals.json               14 goals, 2 per resident
data/world/plans.json               14 plan templates, one per goal
data/world/actions.json             10 action primitives
data/world/rules.json               19 authored reaction rules
data/world/facts.json               29 facts, with who could learn each one
data/world/residents.json           7 residents
data/world/relationships.json       42 authored directed pairs
data/world/locations.json           5 locations
data/world/spaces.json              18 spaces
data/world/objects.json             15 objects
data/world/schedules.json           one Thursday, 58 contiguous blocks
data/episodes/the_missing_letter.json
data/validate_data.py               dependency-free structural check
```

Run `python3 data/validate_data.py` after any edit. It checks that every id resolves,
that schedules cover the clock without gaps, that every resident holds at least one
wrong belief, and that the MVP content counts match section 24.

## What is settled and what is open

Settled: the record shapes, the conventions, the seventeen entry points, the pinning
and retention rules, the four intervention mechanics, the three outcome families.

Open: whether the planner searches or only validates authored templates, whether the
posterior runs for every fact or only the four that are the mystery, and the values of
every tuning constant. Each of those is a single integer or a single flag, and each is
named where it appears.
