# Utility AI and GOAP in Echo Worlds

Status: implementation proposal, 7 December 2026.
Target: Godot 4.7.2, typed GDScript, web export first, iOS later.

## 0. What this document decides, and what it only proposes

It decides how a resident turns a situation into a decision: the scoring model, the
planning model, the boundary between them, and the numbers to start with. Those are
implementation choices, and the pipeline agent can build against them.

It only proposes the data shapes. The simulation-schema agent owns the canonical
resident, world, belief and event schemas; the types in section 6 are sketches of what
the decision system needs from those schemas, not definitions of them. Where a sketch
here disagrees with that agent's work, their schema wins and this document gets
corrected.

It does not touch the Godot project layout, autoloads or scene tree. Those belong to the
pipeline agent. Everything below is written as `res://sim/...` modules with no `Node`
dependency, because GDD §22.1 asks for a simulation that can be tested without loading
the game scene, and because that is the only way to unit-test a decision system at all.

Nothing here has been compiled. There is no Godot binary in the sandbox I wrote this in,
so the GDScript is a careful sketch, not verified code. Treat every listing as a
starting point for the pipeline agent, who should expect to fix syntax and API details.

## 1. Why this game needs both systems, and where one would do

Utility AI scores every option and picks a good one. It has no concept of a sequence:
it can tell you that Sami wants to deliver the letter more than he wants to finish his
paperwork, and it cannot tell you that delivering it means picking it up, walking
across the square, and finding Mariam at home. That is a plan.

GOAP plans a sequence of actions to satisfy a goal. It has no concept of desire: it
needs someone to hand it a goal and a cost function. In F.E.A.R. that someone was a
hand-authored goal set whose goals "compete for activation" by priority, and the
planner satisfies the highest one (Orkin, GDC 2006). That is fine for a soldier. It is
wrong for Echo Worlds, where the whole point is that the same event lands differently
on different people, and where the reasons have to be readable to a player who is
investigating them.

So the split is:

- The utility layer answers "what does this person want right now, and how much".
- The planning layer answers "what would it take to get it".
- The event log records both, in the player's language, because GDD §23 makes the
  decision tool load-bearing rather than a debug nicety.

Neither half of that split is exotic. Guild Wars 2: Heart of Thorns
scores every decision per think cycle with the Infinite Axis Utility System and takes
the best (Lewis, Game AI Pro 3, ch. 13). F.E.A.R. plans per goal and falls back down
the goal list when no plan exists (the rat that cannot attack keeps patrolling). Both
halves are shipped practice. What is less common is using utility to pick the goal and
GOAP to serve it, which is what this document proposes, and which I have not found
described as a named architecture in the sources I read. Treat that as the one
unproven structural choice here.

Where a simpler approach would beat the named one, plainly:

- For the four routine verbs in the MVP (walk somewhere, wait, use an object, talk to
  someone), one-step utility selection is enough. The Sims ships exactly that. Its
  lead AI programmer is quoted saying Sims "don't plan in any way", and that an earlier
  experiment with planning "caused confusion because players didn't know why their sim
  was doing what they were doing" (EA forums Q&A, unverified attribution, see
  references). That is a warning aimed straight at GDD §4.3.
- Keep the planner for goals that genuinely need two or more dependent steps: get the
  letter, get someone to a place, find out what happened. In the MVP that is roughly
  half the goals. Give each resident a flag so a background resident can run
  utility-only, which is also what GDD §12 asks for.
- If plans grow past six steps, Hierarchical Task Networks would fit authored routines
  better than GOAP, and Killzone 2 shipped one (Verweij, 2007). The reason to stay with
  GOAP is legibility: every plan step is an action with preconditions and effects, which
  is exactly the shape the investigation screen needs in order to draw an arrow between
  two events.

## 2. Where the loop runs

The GDD asks for event-driven updates and a simulation that can fast-forward (§12,
§22.3). That constrains the decision loop more than the algorithm choice does.

- One tick is 10 simulated seconds. Time only advances when the player advances it,
  steps it, or sets a speed. No wall-clock anywhere in the simulation.
- Residents think at decision points, not every tick:
  1. the current action completed or failed,
  2. a perception event touched a symbol the current plan depends on,
  3. a heartbeat fired (every 5 simulated minutes),
  4. an episode beat forced a re-evaluation,
  5. the player did something this resident could perceive.
- At most one think per resident per tick. Thinks go into a queue and are drained in a
  stable resident-id order, so two runs of the same seed produce the same order.
- The planner is bounded by node count, never by elapsed time. A time budget makes the
  simulation non-deterministic under load, which breaks save/replay and makes a bug
  that only appears on a slow phone impossible to reproduce. Node caps give a worst
  case that is the same on every device.
- Determinism in practice means: same seed plus same intervention order plus same build
  produces the same event log. It does not mean bit-identical floats across an iPhone
  and a browser; Godot does not promise that and chasing it would cost weeks for
  nothing. Save the seed, the intervention list, and the per-resident RNG state, and
  replay is close enough for debugging.

Per-resident randomness comes from `RandomNumberGenerator` seeded with
`hash(world_seed, resident_id, decision_index)`. It is used for tie-breaks and for
perception rolls, never inside scoring.

## 3. The scoring model

### 3.1 Axes

A goal's relevance is a product of a small set of axes, each normalised to [0, 1].
The axis vocabulary is fixed by the code, not authored per goal, so that the debug
screen can render any goal the same way and a designer cannot invent a ninth axis that
nothing else knows how to display.

Five axes are mandatory on every goal. Three are optional and used where they carry
meaning.

| axis | reads | why it exists | default curve |
| --- | --- | --- | --- |
| pressure | need level or drive strength, 0..100 inverted so urgency rises | the base "how much do I care" term | quadratic, k=2 |
| opportunity | whether the world now permits the goal at all | hard gate; keeps the resident from wanting the impossible | step at 0.5 |
| confidence | belief strength that the goal's preconditions hold | this is where the Bayesian layer plugs in; a resident acts on what they believe | linear |
| risk | perceived cost or danger, inverted | stops a resident from doing the bold thing every time | quadratic on the inverted value |
| social | relationship valence toward the goal's target | the axis that makes the same goal score differently for two people | linear |
| obligation (opt) | schedule or duty pressure, independent of needs | the volunteer's shift, the committee meeting, a promise | piecewise |
| salience (opt) | top memory activation for this goal | the ACT-R layer's output, normalised to 0..1 | quadratic, k=3 |
| suspicion (opt) | how much the resident noticed something off | lets a resident investigate the player's traces | logistic, k=8 |

Personality does not get its own axis. Traits change curve parameters instead: a
neurotic resident has a steeper risk curve and a lower pressure threshold, a dutiful one
has a steeper obligation curve. That keeps the axis count fixed while making two
residents with the same goal behave differently, and it means a trait is a number a
designer can tune against the debug view rather than a word in a profile.

### 3.2 Normalisation

Each axis reads one raw number from the decision context and maps it through bookends
to [0, 1]: `n = clamp((raw - min) / (max - min), 0, 1)`. Anything past the max scores 1,
which is the behaviour Lewis describes for distance bookends in Heart of Thorns.

Bookends are per consideration, not per axis, because "close" means 2 metres for a
doorway and 200 metres for the far side of the square. Defaults: needs use 0..100,
confidence and belief values 0..1, distance 0..40 metres, minutes-late 0..120.

Inversion is a flag, not a separate axis. `risk` reads perceived danger and inverts.

### 3.3 Response curves

Six presets, no arbitrary functions in data. Lewis argues for exactly this: the vast
majority of curves in Heart of Thorns came from a small palette, and arbitrary curves
should hide behind an advanced mode because they are intimidating and hard to reason
about. The formulas follow Graham (Game AI Pro, ch. 9, equations 9.2 to 9.4):

| preset | formula | use it when |
| --- | --- | --- |
| linear | `u = x` | the axis trades off evenly; the default for social and confidence |
| quad | `u = x^k`, k>1 | the axis should do nothing until it matters, then bite (needs, salience) |
| rotated quad | `u = x^k`, 0<k<1 | urgency is high at low values and flattens (hunger-style pressure) |
| logistic | `u = 1/(1+e^(-k(x-0.5)))` | a soft threshold with a real middle (suspicion) |
| logit | `u = 1/(1+e^(-k*ln(x/(1-x))))` | a harder shoulder than logistic, still continuous |
| piecewise | hand-placed points, linear between them | authored timing: obligation, lateness, deadlines |

The piecewise curve is the one that earns its place. Graham notes it is "exactly what
The Sims uses" for hunger, precisely because no simple formula gives designers the
threshold they want. Obligation in this game is the same shape: nothing for the first
twenty minutes, then a knee, then everything.

When choosing a curve, use Lewis's three questions: does it climb or fall (direction),
does it turn around (monotonicity), and what does it do at the endpoints. Endpoints
matter most here, because an endpoint of zero is a veto (section 3.4).

### 3.4 Combining axes

`score = product of curve_value ^ weight` for every consideration on the goal.

Three properties, all deliberate:

1. Zero is a veto. One axis at zero removes the goal, which is how "I cannot do this"
   and "I will not do this" are expressed without a separate rule system. IAUS and
   Heart of Thorns both work this way, and Lewis points out the same mechanism lets the
   system early-out of the remaining considerations, which is also the cheap
   optimisation.
2. Weight is an exponent, not a multiplier. `v^2` still maps 0 to 0 and 1 to 1, so a
   weighted axis cannot rescue a vetoed goal. A weighted product is a weighted
   geometric mean, which is a real quantity you can print in the debug view
   (`score^(1/sum(weights))`) and compare across goals of different axis counts.
3. No compensation between a veto and a preference. A resident with no access to the
   hall does not deliver the letter because they really like Mariam. That is the
   correct behaviour for a game whose pillar is "actions create consequences, not
   guaranteed solutions" (GDD §4.2).

The cost of the product is that many small values multiply down to noise. Seven
residents times five axes of 0.3 gives scores around 0.002, and a designer cannot tell
0.0021 from 0.0019 by eye. Two mitigations, both cheap: a score floor
(`score < 1e-6` counts as zero, so the goal is dropped rather than ranked), and a debug
view that prints each axis contribution as a percentage of the total rather than the raw
product.

One place where the product is wrong and a different rule is needed: comparing goals of
different kinds. A resident who must be at the meeting in two minutes should not be
outvoted by three mild social wants that happen to multiply to a larger number. Graham
describes the fix, bucketing (also called dual utility, after Dill): goals are grouped
into priority buckets, higher buckets are evaluated first, and lower buckets are only
considered if every higher bucket is empty. Echo Worlds needs two buckets:

- `MUST`: deadline and duty goals. The meeting, the shift, a promise made on screen.
- `WANT`: everything else, including curiosity, gossip and social goals.

Within a bucket the product ranks; across buckets the bucket decides. Two buckets, not
five, because every extra bucket is a rule the player has to learn before they can
predict anyone.

### 3.5 Inertia, so residents stop dithering

Two goals that score within a few percent of each other will trade places every think,
and the resident will look like a badly tuned machine. Graham calls this oscillation and
lists three fixes: weight the action you are already doing, use cooldowns, or do not
decide again until the current action finishes. Lewis adds the commitment bonus and
notes honestly that none of these eliminates oscillation, they only move where it
happens.

Echo Worlds uses four, layered, because each one covers a different failure:

| mechanism | rule | starting value |
| --- | --- | --- |
| commitment bonus | the current goal's score is multiplied before comparison | 1.15 |
| switch hysteresis | a challenger must beat the committed score by this margin | 1.10 |
| cooldown | after a goal is abandoned or fails, it scores zero for a while | 10 sim-min (retry), 20 sim-min (social) |
| runtime decay | repeating the same goal back to back decays its score | x0.5 on the third repeat, 0 on the fourth |
| do not interrupt | an action that is running to completion is not abandoned | 1 sim-min minimum dwell, except micro-actions |

Worked through with real numbers in section 8: Sami's `deliver_letter` scores 0.1140 and
`chat_with_nadia` scores 0.1120 at 09:12, a 1.8 percent gap. With the commitment bonus
applied to whichever he is already doing, the challenger needs 0.1442 to take over, so
he keeps going. Without the bonus the two would swap on any small change to either
score, several times a minute.

The runtime decay row is the one that stops a resident looping forever on a goal that
cannot succeed, which matters more in a game with no fail state: a resident stuck
asking the same question is worse than a resident who gives up.

### 3.6 Selection

Winner takes all, with the commitment and hysteresis rules above, and one tie-break: if
the top two scores are within 2 percent, pick between them with the resident's seeded
RNG weighted by score.

Why not the more common weighted random over the top few, which The Sims and most
needs-based AI use (Zubek; Graham §9.6)? Because GDD §26 says that if players describe
outcomes as random, the fix is causal visibility, and this game's whole promise is that
a consequence is surprising but explainable. A weighted random makes the same
intervention produce different outcomes for no reason the player can see. Keep variety
in the authored differences between residents, which is Appendix B's principle, and
keep the selection deterministic enough that "he went to file paperwork because it
scored 0.40 against 0.12" is a true sentence.

Observation Mode (GDD §19) can turn the tie band up to 10 percent and use weighted
random over the top three. That is a per-mode parameter, not a per-resident one.

## 4. Goals, plans, and the handoff

### 4.1 A goal

A goal is a predicate the resident wants true, plus the axes that say how much, plus an
authored line of language for the log. It carries no plan. This is Orkin's distinction
between a goal and an embedded plan, and it is the reason the same goal produces
different behaviour for different residents: the soldier, the assassin and the rat share
a goal set and differ in action sets.

```gdscript
# res://sim/decision/utility_goal.gd
@tool
class_name EchoUtilityGoal
extends Resource
## Data only. Never store runtime state here: Godot Resources are shared between
## every resident that loads the same .tres, so a cooldown written here would leak
## across the whole cast.

enum Bucket { MUST, WANT }

@export var id: StringName
@export var bucket: Bucket = Bucket.WANT
@export var desired: Dictionary = {}            ## {symbol: value}, the goal predicate
@export var considerations: Array[EchoConsideration] = []
@export var reason_template: String = ""        ## "the letter is still in the tray"
@export_range(0.0, 1.0, 0.01) var abandon_confidence: float = 0.2
@export_range(0.0, 600.0, 1.0) var cooldown_sim_s: float = 0.0   ## after abandon or failure
```

`abandon_confidence` is the goal's own give-up rule: if the resident's confidence in the
preconditions falls below it, the goal is dropped for this think without planning. That
is a cheaper and more legible version of "the plan failed" for the common case where the
world changed before the resident even started.

Per-resident goal state lives beside the resident, not in the resource:

```gdscript
# res://sim/decision/goal_runtime.gd
class_name EchoGoalRuntime
extends RefCounted

var last_chosen_sim_s: float = -1e9
var last_abandoned_sim_s: float = -1e9
var consecutive: int = 0
var last_score: float = 0.0
var last_plan_cost: float = 0.0     ## cheap tiebreak only, see 4.5
```

### 4.2 Actions

An action has preconditions, effects, a cost in seconds, and a duration. The symbol
table is small on purpose. The canonical one belongs to the schema agent; the shape the
planner needs is a flat dictionary of `StringName -> Variant` with one value per symbol,
which is Orkin's fixed-size world state array with a dictionary instead of an array. The
MVP needs about sixteen symbols for the whole neighbourhood, and that is the ceiling
worth defending.

```gdscript
# res://sim/decision/goap_action.gd
@tool
class_name EchoGoapAction
extends Resource

@export var id: StringName
@export var cost: float = 1.0                   ## abstract effort, not seconds
@export var duration_sim_s: float = 60.0
@export var preconditions: Dictionary = {}
@export var effects: Dictionary = {}
@export var target_kind: StringName = &""       ## "object", "person", "location", or empty
@export var reason_template: String = ""

## Procedural preconditions: checks too expensive to keep in the symbol table.
## Orkin's RunAway action searches for a path only when the planner asks.
func procedural_ok(_ctx: EchoDecisionContext, _target: Variant) -> bool:
	return true
```

Targets are bound outside the state. The planner expands an action once per candidate
target, each with its own cost bump for distance, so the state stays small and the
resident can reason about "the tray" without the tray being a symbol. That is the same
move IAUS makes when it scores "shoot Chuck" and "shoot Ralph" as separate decisions
rather than choosing a verb and then a target, and the same move F.E.A.R. makes with its
AtNode variable plus attention selection outside the planner.

### 4.3 Search

Forward A* over world states, with the number of unsatisfied goal symbols as the
heuristic, action cost as the edge weight, and a deterministic tie-break on insertion
order.

Backward chaining is what F.E.A.R. did and what GOAP usually means. Forward search is
what several later games switched to, and Jacopin notes the reason in one clause:
"forward search, which seems easier to debug". For this project debug is the product.
The investigation screen shows the player a plan, and a forward plan reads in the same
order the resident will live it.

Limits: 200 nodes, depth 6, dedupe on a state hash built from sorted keys. A failure
returns the last unmet precondition it saw, not just `null`, because that string is what
the debug tool shows and what the `no_plan` event records.

```gdscript
# res://sim/decision/goap_planner.gd
class_name EchoGoapPlanner
extends RefCounted

const MAX_NODES := 200
const MAX_DEPTH := 6

func plan(ctx: EchoDecisionContext, goal: EchoUtilityGoal) -> Dictionary:
	var open: Array[Dictionary] = [{
		"state": ctx.world.duplicate(),
		"g": 0.0,
		"h": _heuristic(ctx.world, goal.desired),
		"steps": [],
		"depth": 0,
		"seq": 0,
	}]
	var seen: Dictionary = {}
	var nodes: int = 0
	var blocked_by: String = ""
	var seq: int = 0

	while not open.is_empty():
		open.sort_custom(_ordered)
		var node: Dictionary = open.pop_front()
		nodes += 1
		if nodes > MAX_NODES:
			return _fail("node cap", blocked_by, nodes)

		var key: String = _state_key(node.state)
		if seen.has(key):
			continue
		seen[key] = true

		if _satisfies(node.state, goal.desired):
			return {"ok": true, "steps": node.steps, "cost": node.g, "nodes": nodes}

		if node.depth >= MAX_DEPTH:
			continue

		for bound in ctx.bindings():
			if not _preconditions_hold(bound, node.state):
				blocked_by = bound.describe_block(node.state)
				continue
			if not bound.action.procedural_ok(ctx, bound.target):
				continue
			var next: Dictionary = node.state.duplicate()
			for symbol in bound.effects():
				next[symbol] = bound.effects()[symbol]
			seq += 1
			open.append({
				"state": next,
				"g": node.g + bound.cost,
				"h": _heuristic(next, goal.desired),
				"steps": node.steps + [bound],
				"depth": node.depth + 1,
				"seq": seq,
			})

	return _fail("exhausted", blocked_by, nodes)

func _ordered(a: Dictionary, b: Dictionary) -> bool:
	var fa: float = a.g + a.h
	var fb: float = b.g + b.h
	if not is_equal_approx(fa, fb):
		return fa < fb
	return a.seq < b.seq          # insertion order, so replays match

func _heuristic(state: Dictionary, desired: Dictionary) -> float:
	var n: float = 0.0
	for symbol in desired:
		if state.get(symbol) != desired[symbol]:
			n += 1.0
	return n

func _fail(why: String, blocked_by: String, nodes: int) -> Dictionary:
	return {"ok": false, "why": why, "blocked_by": blocked_by, "nodes": nodes}
```

Two details that will matter and are easy to skip:

- `bindings()` is computed once per think by the context, from the resident's perceived
  affordances, not from the true world. A resident who does not know the letter is in
  the shop must not be able to plan around it.
- `procedural_ok` is where perception checks live. It is allowed to be a little
  expensive because the node cap bounds how often it runs.

### 4.4 Re-evaluating a plan

A plan is not a script. It is re-checked at three points.

1. Before each step starts: do the step's preconditions still hold in the resident's
   perceived world? If yes, run it. If no, and the step's effect is already true, skip
   the step (plan repair). If no and the effect is not true, replan.
2. When a watched symbol changes: the plan registers the symbols its remaining steps
   depend on, and the world's event bus notifies the resident when one of them is
   written. This is where the discrete event layer plugs in, and it is why the
   simulation does not need to re-score every resident every tick.
3. On the heartbeat, at 5 simulated minutes, as a floor. A plan that has been quietly
   invalid for a while without any watched symbol changing is a bug, and the heartbeat
   makes it a slow bug instead of a silent one.

Replan guards, because a resident that replans constantly is worse than one that is
slightly stale:

- at most one replan per resident per tick,
- at most three replans per simulated minute, then the resident enters a `BLOCKED`
  state with an idle action and a `blocked` event,
- keep the current step if the new plan's first step has the same action id and target,
  adopting only the tail. Killzone 2 does this with "continue current plan" nodes to
  stop twitchy behaviour while replanning at 5 Hz, and its planner also updates an
  in-flight task's parameters rather than restarting it.

### 4.5 The handoff, exactly

The boundary is a short protocol and one rule.

```
for each resident, at a decision point:
  1. score every goal            (utility layer, no planner calls, no world mutation)
  2. bucket: if any MUST goal scores above zero, drop the WANT goals
  3. rank with commitment, hysteresis, cooldowns, runtime decay
  4. for up to 3 goals in rank order:
       ask the planner for a plan
       if a plan comes back, commit to it and stop
       if not, record a no_plan event with the blocking precondition
  5. if nothing plans, fall back to the always-plannable idle goal
  6. write one decision event: chosen goal, its score and axis contributions,
     the rejected goals and their scores, the plan, the plan cost, the node count
```

The rule: utility never sequences, and the planner never chooses. Utility may not look
at a plan's cost while scoring, because that would mean planning once per goal before
choosing, which turns an O(goals) scoring pass into an O(goals × planning) one and makes
the score depend on the planner's node cap. The single exception is the cached
`last_plan_cost` from the previous successful plan for that goal, which may be used as a
tiebreak inside the 2 percent band. It is a number from the past, not a prediction, and
the doc says so because otherwise someone will add a "feasibility" axis and quietly
destroy the cost model.

Step 4's loop of at most three goals is the F.E.A.R. fallback, made explicit: when the
rat cannot plan `KillEnemy`, it patrols. In Echo Worlds the same case is Sami when the
letter is gone: `deliver_letter` cannot plan, so the brain tries the next goal rather
than standing still. That is also the moment the player sees their intervention worked,
so it has to be logged with the reason.

## 5. How the four interventions enter the loop

The invariant that makes indirect agency real: an intervention writes world state and
information availability. It never writes a belief, a goal, or a plan. Every effect on a
resident goes through perception, which means every effect has a discoverable cause and
a place in the log.

| intervention (GDD §24) | what it mutates | which axis moves, for whom | what the resident can perceive | trace it leaves |
| --- | --- | --- | --- | --- |
| Move an object | the object's location symbol, and whether it is visible from each room | opportunity collapses for whoever believed it was where it was; salience and suspicion rise for whoever looks for it | only if they are in the room, or go to the place they believe it is | the object is in the wrong place; the caretaker gets a suspicion bump when she next looks |
| Alter or delay a message | delivery time, recipient, or body of a note | obligation for the recipient, who now acts on a deadline that no longer matches; confidence for the sender, who believes it arrived | the recipient never perceives it, which is the point; the sender may later see a timestamp that does not fit | a second copy, or a note that arrives after the event it was about |
| Create or change a meeting | a resident's location at a time, or a location's open state | opportunity and social for both parties, and it can make a `meet(X)` action plannable that was not plannable before | both parties see each other; the meeting is itself an event | two people in one room who were not scheduled to be there |
| Reveal or plant a clue | adds or exposes an object with a knowledge payload | confidence for whoever finds it, and salience once it is found | only through a perception check: attention times visibility, rolled on the resident's seeded RNG | an object that did not exist before, or one that moved from hidden to visible |

Three consequences of that table worth stating as rules:

1. Moving the letter does not make anyone think it was stolen. The move changes where
   it is; "someone took it" is an interpretation, and interpretations belong to the
   belief layer. This is the difference between a consequence simulation and a script
   with four endings, and GDD Appendix A already asks for it.
2. A delay is only interesting if some goal has an obligation axis that reads the
   clock. That is why obligation is in the axis vocabulary even though it is optional
   per goal.
3. Every intervention should be able to move at least one axis for at least two
   residents, or it is not an intervention, it is a prop. If the design cannot name the
   second resident, cut it from the MVP.

## 6. The decision context

One snapshot per think, built from the resident's perception, never from the world.

```gdscript
# res://sim/decision/decision_context.gd
class_name EchoDecisionContext
extends RefCounted
## Built by the perception step, read-only afterwards. No Node, no autoload,
## so the whole decision system runs headless in a test.

var now_sim_s: float = 0.0
var self_id: StringName

var world: Dictionary = {}            ## symbol -> value, as this resident perceives it
var beliefs: Dictionary = {}          ## symbol -> confidence 0..1
var needs: Dictionary = {}            ## need id -> 0..100, higher is better
var relationships: Dictionary = {}    ## other id -> {trust, resentment, fear}, each 0..1
var memory: Dictionary = {}           ## goal id -> top activation 0..1
var noticed_oddity: float = 0.0       ## 0..1
var affordances: Dictionary = {}      ## action id -> Array of targets in reach

func read_axis(axis: int, goal: EchoUtilityGoal) -> float:
	match axis:
		EchoConsideration.Axis.PRESSURE:
			return _need_pressure(goal)
		EchoConsideration.Axis.OBLIGATION:
			return _obligation(goal)
		EchoConsideration.Axis.OPPORTUNITY:
			return 1.0 if _reachable(goal) else 0.0
		EchoConsideration.Axis.CONFIDENCE:
			return _confidence(goal)
		EchoConsideration.Axis.RISK:
			return _perceived_risk(goal)
		EchoConsideration.Axis.SOCIAL:
			return _social(goal)
		EchoConsideration.Axis.SALIENCE:
			return float(memory.get(goal.id, 0.0))
		EchoConsideration.Axis.SUSPICION:
			return noticed_oddity
	return 0.0
```

The context is the only place belief is consulted. If a resident has never seen the
shop counter, `world` does not contain the letter there, and no amount of planning can
route around it. That single property is what makes "characters only act on information
they plausibly know" (GDD §29) a structural guarantee rather than a review checklist.

### 6.1 What this model assumes about belief matching

Two axes read memory, and they must not read it the same way.

`confidence` is a claim about a fact ("the letter is in the tray"). It has to come from an
exact slot lookup: the belief stored under that symbol, for that resident, or nothing. A
soft best-match here means a resident acts on the wrong letter, the wrong person or the
wrong room, and because confidence is what keeps a goal alive, the error does not happen
once: it holds the goal in place, and the commitment rules in section 3.5 then make it
stickier rather than rarer.

So this document depends on the belief-and-memory design's finding in
`docs/algorithms/belief-and-memory.md`: a soft mismatch penalty (`MP = 1.0`) lifts the
right chunk from a 17 percent retrieval chance to 61 percent, which is a bias, not a
decision, so retrieval needs hard slots that filter candidates out. Their line is the
right one to build against, and it is the line this doc assumes: soft slots bias, hard
slots select, and confidence is a selecting read. Four times in ten is not a tuning
problem in a game whose pillar is traceable cause.

`salience` is a pull, not a claim ("this reminds me of something"). Soft activation is
correct there, and spreading activation is exactly what that axis wants. That is also
where misattribution is allowed to live, because a resident acting on a half-remembered
grievance is the game working, and a resident acting on the wrong letter is the game
breaking.

If the belief layer ends up with soft matching only, the honest fallback here is to drop
the confidence axis and gate goals on a boolean "believed" flag. That loses the ability
to model doubt, which is half of what makes a resident's mistake legible to a player, so
it is a fallback rather than a plan.

## 7. GDScript sketches for the scoring side

```gdscript
# res://sim/decision/response_curve.gd
@tool
class_name EchoCurve
extends Resource
## Presets only, per Lewis: a small palette beats arbitrary curves.

enum Kind { LINEAR, QUAD, LOGISTIC, LOGIT, STEP, PIECEWISE }

@export var kind: Kind = Kind.LINEAR
@export_range(0.05, 10.0, 0.05) var k: float = 2.0
@export_range(0.0, 1.0, 0.01) var threshold: float = 0.5
@export var points: PackedVector2Array = PackedVector2Array()   ## sorted by x

func evaluate(x: float) -> float:
	var v: float = clampf(x, 0.0, 1.0)
	match kind:
		Kind.LINEAR:
			return v
		Kind.QUAD:
			return pow(v, k)
		Kind.LOGISTIC:
			return 1.0 / (1.0 + exp(-k * (v - 0.5)))
		Kind.LOGIT:
			var p: float = clampf(v, 0.001, 0.999)
			return 1.0 / (1.0 + pow(p / (1.0 - p), -k))
		Kind.STEP:
			return 0.0 if v < threshold else 1.0
		Kind.PIECEWISE:
			return _piecewise(v)
	return v

func _piecewise(x: float) -> float:
	if points.size() < 2:
		return x
	if x <= points[0].x:
		return points[0].y
	for i in range(1, points.size()):
		if x <= points[i].x:
			var a: Vector2 = points[i - 1]
			var b: Vector2 = points[i]
			var span: float = b.x - a.x
			if is_zero_approx(span):
				return b.y
			return lerpf(a.y, b.y, (x - a.x) / span)
	return points[points.size() - 1].y
```

```gdscript
# res://sim/decision/consideration.gd
@tool
class_name EchoConsideration
extends Resource
## One axis of one goal: normalise, curve, weight as exponent.

enum Axis { PRESSURE, OBLIGATION, OPPORTUNITY, CONFIDENCE, RISK, SOCIAL, SALIENCE, SUSPICION }

@export var axis: Axis = Axis.PRESSURE
@export var bookend_min: float = 0.0
@export var bookend_max: float = 1.0
@export var curve: EchoCurve
@export_range(0.1, 4.0, 0.05) var weight: float = 1.0
@export var invert: bool = false

func normalised(ctx: EchoDecisionContext, goal: EchoUtilityGoal) -> float:
	var span: float = bookend_max - bookend_min
	var n: float = 0.0 if is_zero_approx(span) else (ctx.read_axis(axis, goal) - bookend_min) / span
	n = clampf(n, 0.0, 1.0)
	return 1.0 - n if invert else n

func evaluate(ctx: EchoDecisionContext, goal: EchoUtilityGoal) -> float:
	var n: float = normalised(ctx, goal)
	var c: float = curve.evaluate(n) if curve != null else n
	return pow(clampf(c, 0.0, 1.0), weight)
```

```gdscript
# res://sim/decision/utility_brain.gd
class_name EchoUtilityBrain
extends RefCounted

const COMMIT_BONUS := 1.15
const SWITCH_HYSTERESIS := 1.10
const TIE_BAND := 0.02
const SCORE_FLOOR := 0.000001
const MAX_GOALS_PLANNED := 3
const REPEAT_PENALTY := 0.5

var _rng := RandomNumberGenerator.new()

func score(goal: EchoUtilityGoal, ctx: EchoDecisionContext, rt: EchoGoalRuntime) -> Dictionary:
	var total: float = 1.0
	var parts: Array[Dictionary] = []
	for c in goal.considerations:
		var v: float = c.evaluate(ctx, goal)
		parts.append({"axis": c.axis, "value": v})
		total *= v
		if total <= SCORE_FLOOR:
			break

	# cooldown and runtime decay, applied after the axes so the parts stay honest
	if ctx.now_sim_s - rt.last_abandoned_sim_s < goal.cooldown_sim_s:
		total = 0.0
	if rt.consecutive >= 3:
		total *= REPEAT_PENALTY if rt.consecutive == 3 else 0.0

	return {"goal": goal, "score": total, "parts": parts}

func rank(scored: Array[Dictionary], current_id: StringName) -> Array[Dictionary]:
	var must: Array[Dictionary] = []
	var want: Array[Dictionary] = []
	for e in scored:
		if e.score <= SCORE_FLOOR:
			continue
		if e.goal.bucket == EchoUtilityGoal.Bucket.MUST:
			must.append(e)
		else:
			want.append(e)
	var pool: Array[Dictionary] = must if not must.is_empty() else want
	pool.sort_custom(_by_score_then_id)

	# commitment and hysteresis: an incumbent keeps the seat unless clearly beaten
	for e in pool:
		if e.goal.id == current_id:
			var committed: float = e.score * COMMIT_BONUS
			var challenger: Dictionary = pool[0]
			if challenger.goal.id == current_id:
				break
			if challenger.score < committed * SWITCH_HYSTERESIS:
				return [e] + pool.filter(func(x): return x.goal.id != current_id)
			break

	# tie band: deterministic pick, seeded per resident
	if pool.size() > 1 and pool[0].score > 0.0:
		var gap: float = (pool[0].score - pool[1].score) / pool[0].score
		if gap < TIE_BAND and _rng.randf() < 0.5:
			return [pool[1], pool[0]] + pool.slice(2)
	return pool

func _by_score_then_id(a: Dictionary, b: Dictionary) -> bool:
	if not is_equal_approx(a.score, b.score):
		return a.score > b.score
	return a.goal.id < b.goal.id          # StringName comparison keeps it stable
```

```gdscript
# res://sim/decision/resident_mind.gd
class_name EchoResidentMind
extends RefCounted
## The loop. One of these per resident, owned by the simulation, not by a Node.

enum State { IDLE, EXECUTING, BLOCKED }

var resident_id: StringName
var goals: Array[EchoUtilityGoal] = []

var _brain := EchoUtilityBrain.new()
var _planner := EchoGoapPlanner.new()
var _runtime: Dictionary = {}          ## goal id -> EchoGoalRuntime
var _state: State = State.IDLE
var _plan: Array = []
var _step: int = 0
var _current: StringName = &""
var _watched: Dictionary = {}          ## symbol -> true
var _replans: Array[float] = []        ## sim times of recent replans

func think(ctx: EchoDecisionContext) -> Dictionary:
	var scored: Array[Dictionary] = []
	for g in goals:
		scored.append(_brain.score(g, ctx, _runtime_for(g.id)))
	var ranked: Array[Dictionary] = _brain.rank(scored, _current)

	var tried: int = 0
	for entry in ranked:
		if tried >= EchoUtilityBrain.MAX_GOALS_PLANNED:
			break
		tried += 1
		if ctx.read_axis(EchoConsideration.Axis.CONFIDENCE, entry.goal) < entry.goal.abandon_confidence:
			continue
		var result: Dictionary = _planner.plan(ctx, entry.goal)
		if result.ok:
			return _commit(entry, result, ranked, ctx)
		_runtime_for(entry.goal.id).last_abandoned_sim_s = ctx.now_sim_s
		_log_no_plan(entry, result, ctx)

	return _fallback_idle(ctx, ranked)

func on_world_event(symbol: StringName, _value: Variant, ctx: EchoDecisionContext) -> void:
	if _watched.has(symbol):
		think(ctx)                      # guarded by the replan budget in the caller

func tick(_dt: float, ctx: EchoDecisionContext) -> void:
	if _state != State.EXECUTING:
		return
	if _step >= _plan.size():
		_state = State.IDLE
		_current = &""
		think(ctx)
		return
	var bound = _plan[_step]
	if not bound.preconditions_hold(ctx.world):
		if bound.effect_already_true(ctx.world):
			_step += 1                # repair: skip a step the world already did
		else:
			think(ctx)
		return
	if bound.finished:
		_step += 1
```

The `think` return value is the decision event the log writes. Keeping the log write
outside the mind means the same mind can run in a test harness with a stub logger.

## 8. Worked example: The Missing Letter

Cast, proposed and subject to the schema agent's naming: Sami (24, hall volunteer, has
the letter and a shift that ends at 10:00), Mariam (38, the letter's recipient, at home
with her afternoon plans already changed), Nadia (the hall caretaker, saw someone near
the tray), Tarek (Mariam's brother, has a reason to fear the letter's contents), Abu
Khaled (shopkeeper opposite the hall, heard part of a conversation), Huda (committee
elder, runs the 10:30 meeting).

Symbols used below: `letter_at`, `has_letter`, `sami_at`, `mariam_at`, `hall_open`,
`meeting_started`, `sami_shift_over`, `nadia_asked`, `tray_searched`.

### 8.1 Sami at 09:12, letter in the tray

| goal | axes (normalised, after curve) | score |
| --- | --- | --- |
| deliver_letter | obligation 0.250 (42 of 120 minutes late) x opportunity 1.0 x confidence 0.95 x risk 0.800 (perceived risk 0.20, inverted) x social 0.600 | 0.1140 |
| chat_with_nadia | pressure 0.280 x opportunity 1.0 x confidence 0.80 x social 0.500 | 0.1120 |
| finish_paperwork | pressure 0.040 (48 of 60 minutes of shift left, quadratic) x opportunity 1.0 x confidence 0.90 | 0.0360 |

He starts delivering, with a 1.8 percent margin over talking to Nadia. Those are the
numbers from the commitment example in section 3.5: the challenger would need 0.1442 to
take the seat, so he does not change his mind when Nadia's score drifts.

The plan for `deliver_letter`, from the forward search: `pick_up_letter` (0.5) then
`goto_mariam_flat` (2.0) then `hand_over_letter` (0.5), cost 3.0, 14 nodes expanded.
That node count is why the cap is 200 and not 20: a five-resident neighbourhood with
twelve actions and two bound targets per action will occasionally expand a hundred nodes
on a goal that turns out to be impossible, and the cap has to leave room for the honest
searches without letting a pathological one run.

The plan is valid when he makes it. Mariam is at home at 09:12. It stops being valid at
09:18: she leaves at 09:15 for the appointment she moved, which GDD Appendix A already
puts in the fiction ("Mariam has already changed her afternoon plans"), and
`hand_over_letter` requires `mariam_at == mariam_flat`. Sami arrives with the letter and
nobody is there. The step's preconditions fail, its effect is not already true, so he
replans, and from his perceived world no plan for `deliver_letter` exists, because the
only hand-over action needs a recipient. The log gets one `no_plan` record:
`deliver_letter blocked by hand_over_letter, needs mariam_at = mariam_flat`. He walks
back to the hall.

That is section 4.4 doing its job, and it is the case worth building first, because it
is the one every player will meet: a plan that was correct when it was made and is
wrong by the time it lands.

### 8.2 Sami at 09:40, back at the hall with the letter in his bag

| goal | axes | score |
| --- | --- | --- |
| finish_paperwork | pressure 0.444 (20 minutes of shift left) x opportunity 1.0 x confidence 0.90 | 0.4000 |
| deliver_letter | obligation 0.383 x opportunity 1.0 x confidence 0.95 x risk 0.550 (perceived risk 0.45) x social 0.600 | 0.1202 |
| chat_with_nadia | pressure 0.280 x opportunity 1.0 x confidence 0.80 x social 0.500 | 0.1120 |

The routine wins, three to one. Sami files paperwork and the letter waits. This is the
beat the whole design exists for: the player can see exactly why, and the reason is
legible in fiction (his shift is ending and rushing feels risky) as well as in numbers.
It also means the episode does not solve itself, which GDD §4.1 requires.

His score has moved a little (0.1140 to 0.1202, from the obligation and risk axes) but
his plan has got shorter: he now carries the letter, so the plan is two steps
(`goto_mariam_flat`, `hand_over_letter`, cost 2.5, no `pick_up_letter`). That is the
separation from section 4.5 showing its worth. The score says how much he wants it, the
plan says what it would take, and neither number contaminates the other. The player sees
a resident who wants something and still does not do it, which is the most human thing
the simulation can produce.

If the player does nothing, the obligation curve crosses 0.75 at about 09:52 and the
risk axis drops as the meeting approaches and Mariam is expected at the hall, so
`deliver_letter` comes back on top around 09:50. Whether that is enough time is the
episode's tension, and it is a single number to tune.

### 8.3 The player moves the letter to the shop counter at 09:12

The intervention writes `letter_at = shop_counter`. Sami's perceived world is unchanged:
he still believes it is in the tray, because he has not looked. What changes is what the
planner can find.

| goal | score | why |
| --- | --- | --- |
| search_for_letter | 0.1400 | pressure 0.350 x opportunity 1.0 x confidence 0.400 (he is not sure he lost it) |
| chat_with_nadia | 0.1120 | unchanged |
| finish_paperwork | 0.0360 | unchanged |
| deliver_letter | 0.0000 | opportunity 0: `pick_up_letter` cannot bind a target in a world where the tray is empty |

He searches, does not find it, and the search goal's confidence falls with each failure
until `abandon_confidence` drops it. At that point the next goal in rank order takes
over, and the log has a `no_plan` event that says `pick_up_letter blocked: letter_at is
not hall_tray`, which is the sentence the player reads in the investigation screen.

Note what did not happen: Sami did not conclude that someone stole it, did not become
suspicious of Nadia, and did not tell anyone. Those are belief changes, and belief
changes come from the belief layer interpreting a perception. The utility system's only
role is that suspicion, once it exists, is an axis some goal reads.

### 8.4 The other two interventions in the same scene

Delay the note that tells Mariam the letter is waiting: her `collect_letter` goal loses
obligation, because the expectation the note would have set arrives too late to act on,
and her confidence that the hall is the right place to look drops when it finally comes.
She leaves at 09:10 for the appointment she moved, so she is not home at 09:18 and
`hand_over_letter` has no recipient. One axis moved for one resident, and the consequence
lands eight minutes later inside a different resident's plan.

Run the same intervention the other way and the whole episode turns. If the note reaches
Mariam before 09:10 she waits at home instead of leaving, `hand_over_letter` keeps its
precondition, and the plan from 8.1 finishes at about 09:20. One write to one delivery
time is the difference between outcome one and outcome three in 8.5, and the player can
trace it in two steps.

Plant a clue (a torn envelope in the alley): Nadia's suspicion rises through a perception
check, which raises her `find_out_what_happened` goal above her routine, and she starts
asking questions that put her in the same room as Tarek at 10:15, which creates the
meeting the episode needs without any scripted trigger.

### 8.5 Three outcomes, and the one parameter each depends on

GDD §29 asks for at least three meaningfully different outcomes. These come out of the
model above without new systems, and each one has a tuning target:

| outcome | how it happens | the parameter it hinges on |
| --- | --- | --- |
| the letter arrives and is misread | Sami delivers before 09:50 because Mariam stayed home, and her confidence about who sent it comes from a rumour, not the letter | Mariam's obligation curve, which decides whether she is still home at 09:18 |
| Tarek gets to it first | Tarek's `avoid_letter_being_read` goal beats his routine because his fear axis is high and his opportunity opens when the tray is unattended | Tarek's social axis toward Mariam, which is the only thing that makes him hesitate |
| the letter stays missing and the meeting turns into an accusation | nobody finds it, Huda's MUST-bucket meeting goal forces the room together, suspicion spreads | the `MUST` bucket threshold and Huda's obligation curve |

## 9. Starting parameters

Every number here is a guess with a reason. None of them has been tuned against a
running build, and the debug view in GDD §23 is the tool that will change them.

| parameter | value | why this value | where it breaks |
| --- | --- | --- | --- |
| tick length | 10 sim-seconds | fine enough that a 5-minute scene has 30 steps, coarse enough that a fast-forward is cheap | if two events need ordering inside one tick, you need sub-ticks |
| heartbeat | 5 sim-minutes | a resident should notice a stale plan within a scene, not within a session | too fast and idle residents churn; watch the think counter |
| thinks per resident per tick | 1 | bounds the worst case to residents x 1 think | a busy scene with 7 residents and a cascade may queue |
| planner node cap | 200 | section 8.1 expanded 14 nodes for a 3-step plan; 200 leaves room for dead ends | raise only with a profile, since it is the worst-case frame cost |
| planner depth cap | 6 | deeper plans in this neighbourhood mean the goal is badly designed | a 7-step goal will silently fail; log it |
| goals tried per think | 3 | the F.E.A.R. fallback, bounded | a resident with 6 impossible goals wastes 3 plans per think |
| replans per sim-minute | 3 | Killzone 2 replanned at 5 Hz with anti-twitch rules; this game needs far less | too low and a resident walks into a locked door |
| commitment bonus | 1.15 | enough to hold a 1.8 percent lead, small enough to lose to a real change | higher makes residents stubborn |
| switch hysteresis | 1.10 | a challenger must be clearly better, not marginally | stack with the bonus and the resident ignores real events |
| tie band | 2 percent | below this the difference is noise in the authored numbers | widen for Observation Mode, never for episodes |
| repeat penalty | x0.5 on the 3rd, 0 on the 4th | stops a resident looping on an impossible goal | too aggressive and a resident gives up on a goal that would have worked |
| retry cooldown | 10 sim-minutes | roughly one scene beat | longer and the resident looks like they forgot |
| social cooldown | 20 sim-minutes | one conversation per scene is the authored cadence | shorter and the cast talks in circles |
| minimum dwell | 1 sim-minute, 0 for micro-actions | an action that finishes should finish | long dwell blocks reactions to interventions |
| score floor | 1e-6 | below this a product is noise, not a preference | with 8 axes of 0.1 you hit the floor honestly |
| axes per goal | 3 to 5 | more than five and nobody can tune it or read it | six axes is the point where the debug table stops helping |
| think cost target | under 0.3 ms per resident | 7 residents x 0.3 ms is 2 ms, inside a 30 fps frame | measure it, do not trust the estimate |

Two derived numbers worth keeping an eye on in the profiler: thinks per simulated hour
(should be under 60 per resident, i.e. heartbeat-dominated, not event-dominated), and
`no_plan` events per simulated hour (should be near zero in a healthy build; a spike
means an authored precondition is wrong, not that the planner is slow).

## 10. Where the GDD is wrong or underspecified

1. §22.3 describes a character decision as "gather state, generate candidates, score
   candidates against goals and constraints, select an action". There is no goal layer
   in that list. As written, a resident cannot express "I want the letter delivered"
   separately from "I will pick it up", so every goal would have to be an action and
   the cast would have no intentions to inspect. Section 4 of this document adds the
   missing tier.

2. §9.2 lists eight inputs to a decision (needs, goals, personality, relationships,
   opportunity, risk, belief, recent events) and no rule for combining them. Eight
   factors with no stated combination is how a simulation becomes untunable. Fix: the
   fixed axis vocabulary in section 3.1, with personality as curve parameters rather
   than a ninth input.

3. §9.1 gives every resident "personality traits" and never wires them to anything. A
   trait that does not change a curve or a bookend is decoration, and decoration in a
   simulation is worse than absence because it promises behaviour it does not produce.

4. §12 wants the simulation "deterministic where practical, with controlled variation",
   and §22.4 saves "a random seed or equivalent variation state". Those two sentences
   are in tension until you write down the rule: seeded per-resident RNG, node-capped
   planning, no wall-clock budgets, and a saved intervention order. Also worth saying
   out loud in the GDD that float determinism across devices is not on offer.

5. §11's event record has "character knowledge used" and "triggering event" but no
   field for what the character decided not to do. Investigating "why did Sami file
   paperwork instead of delivering the letter" is impossible without the losing
   candidates and their scores. Add `alternatives[]` to the decision event, or the
   investigation screen can only show what happened, never why.

6. §10 lists interventions as world edits and never states the constraint that makes
   the genre work: interventions may not write beliefs or goals directly. Without that
   rule stated, the first convenient implementation will set a flag on a resident and
   the game becomes a scripted adventure with extra steps. This should be a design
   pillar, not an implementation detail.

7. §9.3 warns against reducing relationships to one number, then §24 asks for "simple
   relationship values". Both are right at different layers: keep trust, resentment and
   fear as a vector in data, and collapse to one number only at the moment a goal is
   scored, with weights that belong to the goal. That also gives the cast their
   differences without a single "affinity" stat.

8. §24's four MVP interventions drop the most interesting one from §10: spreading a
   rumour. It is the only listed intervention that changes what a resident believes
   about another person, and the belief layer is being built anyway. If the MVP can
   afford one more, it should be that one, and it should reuse the message path.

9. §22.5 sets frame-rate and memory targets and says nothing about decision latency.
   The decision system is the thing most likely to stall a tick when a cascade fires,
   so it needs its own budget line, and the budget has to be in node counts as well as
   milliseconds because the millisecond one cannot be enforced deterministically.

10. §29's acceptance criterion "characters make autonomous decisions" has no failure
    mode. The real criterion is that a player can point at any resident at any moment
    and see why. Propose adding: the debug view shows the chosen goal, its score, the
    runner-up and the plan on one screen, and this is checked in every playtest, not
    just at the end.

## 11. Three biggest risks

1. The multiplicative model will produce a resident who refuses the obvious action
   because one axis is silently zero, and nobody will be able to see which one. This is
   the most likely first bug in the whole system. Mitigation: keep hard gates in a
   separate `gates` list so a veto is never mistaken for a low score, and make the
   debug view print axis contributions as percentages from day one, before any UI.

2. Two tiers double the failure modes. In the first build, "no plan" will fire
   constantly because an authored precondition is wrong, and each one is a visible beat
   of strange behaviour. Mitigation: a headless test that asserts, for every goal and
   every plausible starting state, that a plan exists or that the goal is intentionally
   impossible, and a `no_plan` counter on screen during development.

3. Legibility collapse. Six residents, three goals and five axes is ninety numbers per
   tick. If the decision event records numbers instead of sentences, the investigation
   screen becomes a spreadsheet and the game loses its promise. Mitigation: every goal
   and every action carries an authored `reason_template`, the log writes that line
   alongside the numbers, and a resident whose decision has no sentence is treated as a
   content bug.

## 12. Build order

1. Symbols, actions and the planner, headless, with the plan-exists test. No scoring
   yet. If the planner cannot produce a sane plan for `deliver_letter` from a plausible
   state, nothing above it matters.
2. One resident, three goals, the scoring pass and the debug table. Print the numbers
   from section 8.1 and check they match; if they do not, the model and the doc have
   diverged and the doc is wrong. A scratch Python model that reproduces every number in
   section 8 sits next to this document as `utility-ai-goap-numbers.py`. It is not
   shipped code; it exists so the doc's arithmetic can be checked without a Godot build.
3. The decision event and the `no_plan` event, written to the log before any UI reads
   them.
4. The other five residents, then the interventions, then the investigation screen.

## References

Read for this document. Page-level claims are cited inline by author and section.

- Orkin, J. "Three States and a Plan: The A.I. of F.E.A.R.", GDC 2006.
  https://www.gamedevs.org/uploads/three-states-plan-ai-of-fear.pdf
  Goal sets that compete for activation, A* for planning, cost per action, fixed
  world-state array, procedural preconditions and effects, replanning on invalidation,
  and the rat that falls back to a lower goal when it cannot plan an attack.
- Orkin, J. "Applying Goal-Oriented Action Planning to Games", AI Game Programming
  Wisdom 2, 2003.
  https://static.hlt.bme.hu/semantics/external/pages/GOAP/alumni.media.mit.edu/_jorkin/GOAP_draft_AIWisdom2_2003.pdf
  Goals calculate their own relevance and know when they are satisfied; ~25 goals per
  NOLF2 character; a plan runs to completion, invalidation, or a more relevant goal.
- Orkin, J. "Agent Architecture Considerations for Real-Time Planning in Games",
  AIIDE 2005.
  https://static.hlt.bme.hu/semantics/external/pages/GOAP/alumni.media.mit.edu/_jorkin/aiide05OrkinJ.pdf
  A* costs used to prefer specific actions over general ones; the door-kicking
  replanning walkthrough.
- Graham, D. "An Introduction to Utility Theory", Game AI Pro, ch. 9.
  http://www.gameaipro.com/GameAIPro/GameAIPro_Chapter09_An_Introduction_to_Utility_Theory.pdf
  Normalisation (9.2), quadratic curves (9.3), logistic (9.4), piecewise curves as used
  by The Sims (9.5.4), picking an action and bucketing / dual utility (9.6), inertia and
  the Sims Medieval queue rule (9.7).
- Lewis, M. "Choosing Effective Utility-Based Considerations", Game AI Pro 3, ch. 13.
  http://www.gameaipro.com/GameAIPro3/GameAIPro3_Chapter13_Choosing_Effective_Utility-Based_Considerations.pdf
  Bookends, zero-score early-out, runtime and cooldown considerations, the commitment
  bonus and its honest limits, response-curve checklist, small palette of presets.
- Mark, D. Infinite Axis Utility System manual, Intrinsic Algorithm.
  https://www.gameai.com/manuals/index.php/IAUS
  Behaviour x target contexts scored individually; considerations multiplied; behaviour
  types as the executable layer.
- Mark, D. "Architecture Tricks: Managing Behaviors in Time, Space, and Depth", GDC
  2013. https://www.gdcvault.com/play/1018040/Architecture-Tricks-Managing-Behaviors
  The talk where IAUS was presented.
- Dill, K. and Mark, D. "Improving AI Decision Modeling Through Utility Theory", GDC
  2010. https://gdcvault.com/play/1012747/Improving-AI-Decision-Modeling-Through
  Response curves, population distributions, weighted randoms as the origin of the
  approach.
- Jacopin, É. "Optimizing Practical Planning for Game AI", Game AI Pro 2, ch. 13.
  https://www.gameaipro.com/GameAIPro2/GameAIPro2_Chapter13_Optimizing_Practical_Planning_for_Game_AI.pdf
  GOAP lineage (F.E.A.R., Deus Ex 3, Tomb Raider), and the note that later games moved
  to forward search because it is easier to debug.
- Verweij, T. "A hierarchically-layered multiplayer bot system for a first-person
  shooter", VU Amsterdam, 2007 (Killzone 2).
  https://www.guerrilla-games.com/media/News/Files/VUA07_Verweij_Hierarchically-Layered_MP-Bot_System.pdf
  HTN planning, replanning at 5 Hz with local short plans, "continue current plan" to
  stop twitch, updating an in-flight task instead of restarting it.
- Zubek, R. "Needs-Based AI".
  https://robert.zubek.net/publications/Needs-based-AI-draft.pdf
  Advertisements, attenuated need scoring, weighted-random over the top few.
- Brown, M. "The Genius AI Behind The Sims", Game Maker's Toolkit.
  https://gmtk.substack.com/p/the-genius-ai-behind-the-sims
  Motive buckets, personality scaling of advertisements, and the choice among the top
  scoring interactions at random.
- EA Forums, "Q&A with Alleged Lead AI Programmer for Sims 4".
  https://forums.ea.com/discussions/the-sims-4-general-discussion-en/qa-with-alleged-lead-ai-programmer-for-sims-4/292168
  Claimed identity, so treat as weak evidence: the statement that Sims do not plan and
  that an earlier planning experiment confused players. Useful as a warning about
  legibility, not as fact.
- Cloderic, "AI Summit 2013 takeaway".
  https://www.cloderic.com/content/2013-04-24-ai-summit-2013-takeaway
  A practitioner's summary of the IAUS curve set (linear, sigmoid, logit) and a
  sceptical note about many-axis products that this document takes seriously in
  section 11.

Not read, and named so nobody assumes otherwise: the Dave Mark book Behavioral
Mathematics for Game AI, the Game AI Pro chapters on behavior trees and HTN beyond what
the above quote, and any Godot-specific AI plugin. The Godot API details in the listings
are from working knowledge of Godot 4.x and were not checked against 4.7.2 docs.
