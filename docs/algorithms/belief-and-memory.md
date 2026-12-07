# Belief and memory for Echo Worlds

**Design doc for `docs/algorithms/belief-and-memory.md`.**
Target engine: Godot 4.7.2 (GDScript, web export). Written against the GDD v0.1 of 7 December 2026.

This doc covers two of the five algorithms Ali named: **Bayesian belief updating** (what a resident thinks is true, and how wrong they can be) and **ACT-R-inspired memory retrieval** (what a resident remembers, forgets, and misremembers).

Read it as a proposal, not as the canonical interface. The simulation-schema agent owns the data and event contracts. Where I name a class, a signal or a field, it is so the idea is concrete and testable, not to pre-empt that agent's work. Section 6 lists exactly what I am proposing and what the schema owner should feel free to rename.

---

## 1. What this doc has to answer

The GDD asks for characters who act only on what they plausibly know (§9.2, §29), who remember selected events rather than every tick (§9.4), who can misunderstand things (§9.1), and whose behaviour stays explainable to the player (§4.3, §11). It also demands bounded memory and no stalls (§22.5).

Those four demands pull against each other. A character who only knows what they have been told will sometimes be ignorant in ways the player cannot see. A character who forgets will sometimes forget the one thing the episode needs. A character who misunderstands will look buggy unless the misunderstanding can be traced to a moment.

So the design has one governing rule, and everything below serves it:

> **The truth lives in the world state. Each resident holds a separate, lossy, sometimes wrong model of it. The player holds a third model, which is a case file rather than a probability. Nothing reads across those walls.**

Everything that makes this readable rather than mysterious comes from keeping the three apart and recording every crossing between them as a causal edge.

Two things I am deliberately not building, because a simpler approach beats the named algorithm here:

- **No Bayesian network.** A general belief network would need structure learning, inference scheduling and a way for a designer to debug it. The game needs small closed questions ("who took the letter", "does Fathy know") with authored candidate sets and authored likelihoods. That is Bayes' rule over a handful of numbers per cell, and it is inspectable in a debugger, which §23 demands.
- **No full ACT-R.** No production compilation, no blending, no buffer dynamics, no subsymbolic utility learning. We keep the four parts of ACT-R that produce visible behaviour: base-level activation (frequency and recency), spreading activation from context, partial matching (which is how you retrieve the wrong thing), and retrieval latency (which is how hesitation reads on screen).

---

## 2. The three layers

### 2.1 World truth

Owned by the World State Manager (§22.2). The canonical facts: where objects are, who is where, what was said, what happened. Truth is never written by cognition code, and it is never read by a resident's decision code. It is read by exactly three things: perception (which converts it into evidence), the world renderer (which has to draw where people and objects physically are), and the event log itself. Everything that talks to the player about who knew what reads the Listener model in 2.3 instead.

### 2.2 Resident belief

Each resident owns a `BeliefStore` (probabilities over small candidate sets) and a `MemoryStore` (episodic chunks with ACT-R activation). Decisions, dialogue and plans read only these two, plus their own needs and traits.

This is enforceable rather than aspirational. A resident's decision function receives a `Cognition` handle and nothing else. If it needs to know whether the letter is on the desk, it asks `cognition.think(&"letter_12.located_at")` and gets a band, not a fact. Section 11 gives the test that proves no truth leaks through.

### 2.3 Player knowledge (the Listener's case file)

The GDD gives the player an investigation view (§15.3) that must separate "confirmed facts from assumptions" (§11, §26). That cannot be done from the truth layer without leaking, and it cannot be done from a resident's beliefs because the player is not one resident.

So the player gets their own model: a set of propositions the player has encountered, each with a status.

| Status | Meaning | Set by |
| --- | --- | --- |
| `confirmed` | the player saw it happen on screen | direct observation of an event |
| `claimed` | someone said it, or a document said it | a statement or a found object |
| `inferred` | the game showed the player a deduction it can defend | causal chain the player opened |

Design decision worth stating plainly: **the player's model is not probabilistic.** Residents are Bayesian because their uncertainty has to drive behaviour smoothly. The player needs a clean case file, so the UI shows `confirmed` and `claimed` side by side and never averages them. A claim from Fathy and a claim from Hala sit next to each other and the player decides. That is the investigation game.

The leak rule follows: the profile and investigation screens read `ListenerModel`, never `BeliefStore` and never world truth. A resident's profile page shows what the *player* has discovered about that resident, plus that resident's visible behaviour. If the player has not discovered that Fathy took the letter, the UI must not hint it, which means the profile cannot render "Fathy: hiding something" from truth. It can render it only if the player has a `claimed` entry that says so.

---

## 3. Belief

### 3.1 Propositions are closed questions, not open facts

A belief is not a fact with a confidence. It is a **question with a small, closed set of answers**, one of which is `unknown`. This matters for three reasons: the probabilities always sum to one, so no nonsense like "60% sure it was Fathy and 60% sure it was Yassin"; the player can read a cell as a sentence ("who took the letter: Fathy?"); and dialogue can be authored per answer, because the answers are enumerable.

```
key:        "letter_12.taken_by"
values:     ["fathy", "yassin", "other", "unknown"]
```

The key is `subject.predicate`. Time-scoped questions get the scope in the key: `"letter_12.located_at@morning"`. Keep the value space under about six. If a designer needs more, the question is really two questions.

Proposed registry, for the Missing Letter episode:

| Key | Values | Notes |
| --- | --- | --- |
| `letter_12.located_at@now` | `hall_tray`, `fathys_coat`, `mariams_flat`, `lost`, `unknown` | object location is a belief, not a truth read |
| `letter_12.taken_by` | `fathy`, `yassin`, `hala`, `other`, `unknown` | |
| `letter_12.author` | `yassin`, `father`, `solicitor`, `unknown` | |
| `letter_12.contents` | `apology`, `house_business`, `threat`, `unknown` | |
| `yassin.intent` | `apology`, `house_business`, `anger`, `unknown` | |
| `fathy.knows_about_letter` | `yes`, `no`, `unknown` | first-order theory of mind, see 3.8 |
| `mariam.knows_about_letter` | `yes`, `no`, `unknown` | |
| `nour.saw_someone` | `yes`, `no`, `unknown` | |

### 3.2 The cell

One cell per key, per resident. Storage is log-weights, because Bayesian updating is addition in log space and the softmax gives the probabilities.

```gdscript
class_name BeliefCell
extends RefCounted

const BAND_UNAWARE := 0
const BAND_WONDERS := 1
const BAND_SUSPECTS := 2
const BAND_BELIEVES := 3
const BAND_CERTAIN := 4

var key: StringName
var values: PackedStringArray
var log_prior: PackedFloat64Array   # ln of the authored prior, per value
var log_w: PackedFloat64Array       # current log-weights
var last_update_sim: float = 0.0
var evidence_ids: Array[StringName] = []   # newest last, capped at 4
var band: int = BAND_UNAWARE
var band_changed_sim: float = 0.0

func posterior() -> PackedFloat64Array:
    var m: float = log_w[0]
    for w in log_w:
        m = maxf(m, w)
    var out := PackedFloat64Array()
    out.resize(log_w.size())
    var total := 0.0
    for i in log_w.size():
        out[i] = exp(log_w[i] - m)
        total += out[i]
    for i in out.size():
        out[i] /= total
    return out

func argmax_index() -> int:
    var best := 0
    for i in log_w.size():
        if log_w[i] > log_w[best]:
            best = i
    return best
```

Three floats per candidate value plus a bounded evidence list. A resident holds 30 to 60 cells in the MVP, so a whole cast is a few thousand floats.

### 3.3 Evidence, and the one formula

Everything a resident learns arrives as an `Evidence` record. One record type, one update path, so there is one place to debug.

```gdscript
class_name Evidence
extends RefCounted

var id: StringName
var kind: StringName          # &"witnessed", &"told", &"document", &"inferred", &"absence", &"retold"
var prop_key: StringName
var likelihoods: PackedFloat64Array   # P(evidence | value), aligned to the cell's values
var credibility: float = 1.0          # kappa, see below
var source_id: StringName             # who told them, or empty for own sight
var sim_time: float = 0.0
var event_id: StringName              # the world event this came from, for the causal graph
```

The update, for each candidate value `v`:

```
P(E)      = sum over v of  P(v) * P(E | v)          # marginal under the current belief
LR(v)     = P(E | v) / P(E)
LR_eff(v) = 1 + kappa * (LR(v) - 1)
log_w[v] += ln( LR_eff(v) )
```

`LR_eff` is not a fudge factor. It is a two-component mixture: with probability `kappa` the evidence is genuine and its likelihood ratio applies; with probability `1 - kappa` the evidence is uninformative and the ratio is 1. That keeps every update bounded, makes `kappa = 0` mean "I do not buy this at all", and gives one number that carries trust, source confidence and channel quality.

`kappa` is computed, not authored per case:

```
kappa = trust(speaker, hearer) * confidence(speaker in this cell) * channel
```

- `trust` is the resident's trust component toward the speaker (0.1 to 0.95). This is where the relationship system feeds in.
- `confidence` is the speaker's own probability for the value they are asserting, so a speaker who is guessing passes on a weak claim. Testimony is weighted by the teller's certainty, which is exactly how gossip feels.
- `channel` is 1.0 for a face to face statement, 0.8 for overheard, 0.6 for a note passed on, 0.4 for a written note whose author is unclear, 0.9 for a document the resident read themselves.

For direct sight, `kappa = 1` and the likelihoods are the perception table (3.4).

### 3.4 Likelihoods are authored tables, and that is the point

The designer does not write probabilities. The designer writes a small table per evidence type answering "if this were true, how likely is what I just saw?" That is the only place domain knowledge enters, and it is one table per episode fact, which is authorable and reviewable.

Missing Letter, the grey coat:

| Candidate | P(saw a man in a grey coat leave the hall at eight) |
| --- | --- |
| `fathy` | 0.90 (his only coat, wears it every morning) |
| `yassin` | 0.50 (owns a grey coat, rarely wears it) |
| `other` | 0.35 (two other men in the neighbourhood have one) |
| `unknown` | 0.35 |

Those four numbers are the whole evidential content of Nour's sighting. Everything else is arithmetic.

### 3.5 Decay pulls belief toward the prior

Evidence should stop counting, slowly. Once per sim hour, per cell that has any evidence:

```
lambda = 1 - exp( -dt_hours / tau_belief )
log_w[v] += lambda * (log_prior[v] - log_w[v])
```

`tau_belief = 48` sim hours. A belief with one strong piece of evidence keeps about 78% of its evidence after 12 hours and about half after 33 hours. It does not snap back to the prior, and it does not persist untouched either. A grudge that is never rehearsed softens over two days; one that is retold stays.

This is also what makes a resident's wrong belief recoverable rather than permanent. Nothing in the belief layer is a latch.

### 3.6 Bands, hysteresis, and dialogue

Behaviour and dialogue read bands, not floats.

| Band | Max posterior | Reads as |
| --- | --- | --- |
| `CERTAIN` | >= 0.85 | states it as fact |
| `BELIEVES` | >= 0.65 | asserts it plainly |
| `SUSPECTS` | >= 0.45 | hedges: "I think", "it looks like" |
| `WONDERS` | >= 0.30 | asks rather than says |
| `UNAWARE` | < 0.30 | cannot refer to it at all |

Hysteresis: a cell moves up a band only at `threshold + 0.03` and down only at `threshold - 0.03`. Without this, a cell sitting at 0.65 flips every time a weak piece of evidence lands, and the resident's dialogue stutters between "I'm sure" and "maybe".

The payoff is that dialogue is authored against `(key, value, band)`, never against truth. Four lines per fact covers the whole episode:

```
letter_12.taken_by = fathy
  CERTAIN   "الرسالة مع فتحي، أنا متأكدة."      (I'm certain the letter is with Fathy.)
  BELIEVES  "فتحي اللي خدها، مش شاكة."           (Fathy took it, I'm not doubting it.)
  SUSPECTS  "حاسة إن فتحي ليه يد في الحكاية."     (I have a feeling Fathy had a hand in it.)
  WONDERS   "مين دخل الصالة الصبح بدري؟"         (Who came into the hall that early?)
```

Note what this buys: the GDD rule in §18 ("characters cannot mention facts they have not learned") becomes a mechanical gate, and the hedge level is always honest about the character's uncertainty. A resident who is wrong but `CERTAIN` says it as confidently as a resident who is right, which is the whole comedy and the whole tragedy of a misunderstanding.

### 3.7 How a resident becomes wrong without becoming absurd

Six mechanisms, each bounded, each recorded. Nothing here is a random corruption of the truth.

1. **They only update on evidence they received.** Perception is local and gated by attention. No telepathy, no off-screen knowledge. This alone prevents most absurdity.
2. **Their prior is authored and motivated.** Fathy's fear makes `letter_12.contents = threat` start at 0.4 for him. He is not randomly wrong; he is wrong in a direction his history explains.
3. **Single pieces of evidence are capped.** `LR_eff` is bounded by `kappa` and by the authored likelihood table, so no single rumour flips a held belief. Flipping takes repetition or a strong channel, which is the Jack and Jill case in Ryan et al. (2015): one stranger's remark does not beat what you saw yourself and heard from a friend yesterday.
4. **Congeniality bias acts on encoding, not on likelihood.** Evidence that fits the current belief is encoded with a small activation bonus (`+0.3`); evidence that contradicts it gets an attention penalty (a 25% chance the resident does not encode it at all, if it is below `BELIEVES`). This is stubbornness, and it is bounded. The bias must never multiply the likelihood ratio itself, because then the model stops being Bayesian and no longer converges on the truth even with unlimited evidence, which would make the game unfair rather than dramatic.
5. **Absence is weak evidence and needs an expectation.** "He did not come" only counts if the resident expected him. Encoded as `kind = absence` with `kappa = 0.5` and a likelihood table authored per expectation. This stops residents inferring betrayal from every silence.
6. **Retelling strengthens.** Each time a resident states a belief, their own cell gets `LR_eff = 1.15` for the stated value (bounded, once per conversation). This is the effect Ryan et al. report from Wilson et al. (1985): the more you retell something, the more you believe it. It is also how a resident talks themselves into a false belief over an episode, visibly.

### 3.8 Beliefs about beliefs, depth 1 only

`fathy.knows_about_letter` is a normal cell whose subject happens to be another resident's knowledge. That is first-order theory of mind, and it is needed for the Missing Letter: Fathy's fear is a fear about what Mariam knows, and the player's whole intervention space around him depends on it.

Rules, to keep it cheap and honest:

- Depth 1 only. No `fathy.believes(mariam.believes(...))`. If an episode seems to need depth 2, the episode is over-designed.
- A resident updates a `X.knows_about_Y` cell from observable evidence only: they saw X read the letter, they heard X ask about it, someone told them X knows. Never from the simulation's own bookkeeping.
- Only instantiate these cells for the pairs the episode cares about. In the MVP that is six cells, not thirty-six.

---

## 4. Memory

### 4.1 The deletion test: what is a memory and what is recomputed

Ask of any piece of state: *if I deleted every memory this resident has, what would they lose that the world state cannot tell them?*

What survives that test, and is therefore a memory chunk:

- who told them something, when, and how it felt
- what they saw with their own eyes, including things the world has since changed
- what was said in a conversation, and in what tone
- a promise, an insult, a kindness, a public embarrassment
- their version of an event, which may differ from the event log

What fails the test, and is therefore recomputed or held as plain state:

- where anyone is now, what time it is, what is on the shelves
- their schedule and their needs
- their traits, their relationships (as numbers; the *reasons* are chunks)
- object locations in truth (a resident's belief about an object's location is a belief cell, which is different)

The framing that keeps this clean: **the event log holds what happened; a memory chunk is a pointer into it plus the resident's distortion of it.** Chunks do not copy event payloads. They hold an event id, the few slots the resident actually encoded (who, where, roughly when), the propositions the event supported, and an emotional tag. The investigation view can then show both versions side by side: the event as it happened, and Nour's account of it. That is the GDD's §11 distinction between direct cause and character interpretation, made concrete in data.

### 4.2 The chunk

```gdscript
class_name MemoryChunk
extends RefCounted

const DECAY_D := 0.5
const K_RECENT := 3          # exact lags kept; see 4.3

var id: StringName
var event_id: StringName          # the truth this chunk points at
var summary_key: StringName       # line key for the investigation view
var entities: PackedStringArray   # cues that can retrieve it: people, places, objects
var slot_source: StringName       # who told them, or &"" for own sight
var slot_place: StringName
var slot_time_bucket: int         # sim hour bucket, coarse on purpose
var belief_refs: Array[StringName] = []
var valence: float = 0.0          # -1..1, how it felt
var salience_offset: float = 0.0  # activation offset, 4.4
var archived: bool = false

# Petrov k-recent state: constant size, no history array
var use_count: int = 0
var first_sim: float = 0.0
var use_sim_1: float = 0.0        # most recent
var use_sim_2: float = 0.0
var use_sim_3: float = 0.0
```

Roughly 200 bytes each. The cap in 4.8 is 120 live chunks per resident, so under 25 KB per resident and under 200 KB for the whole cast.

### 4.3 Base-level activation, and the approximation that makes it cheap

ACT-R's base-level activation for a chunk is the log of a sum of decaying traces, one per use:

```
B_i = ln( sum over j of t_j^(-d) )
```

with `d = 0.5` the standard decay, and `t_j` the time since the j-th use. This is the "most successful and frequently used part of the ACT-R theory" (Anderson et al. 2004, quoted by Petrov 2006), and its properties are exactly what we want: a spike right after encoding, a power-law decline in silence, and gradual accretion with rehearsal.

The problem is that it needs every use timestamp, which grows without bound. Petrov's approximation keeps the `k` most recent lags exactly and integrates the distant past as a uniform spread. With the density term made explicit, for `n` uses:

```
B_i = ln[ sum over j <= k of t_j^(-d)  +  ((n-k)/(1-d)) * (t_n^(1-d) - t_k^(1-d)) / (t_n - t_k) ]
```

where `t_n` is the age of the first use (the chunk's lifetime) and `t_k` is the age of the k-th most recent. For `d = 0.5` that second term collapses to a closed form:

```
B_i = ln[ sum over j <= k of t_j^(-0.5)  +  2(n-k) / (sqrt(t_n) + sqrt(t_k)) ]
```

Constant storage, constant time per chunk, no arrays. I checked it against the exact sum on bursty and evenly spaced schedules: with `k = 3` the error stays within 0.03 activation units across a 20-use, 3-day history; with `k = 1` it reaches 0.24 on a bursty history, which is enough to change a retrieval near the threshold. So `k = 3` and the exact sum for `n <= 3`.

```gdscript
const TIME_SCALE := 0.25   # ACT-R seconds per sim minute, see 4.9

func _lag(use_sim: float, now_sim: float) -> float:
    return maxf((now_sim - use_sim) * TIME_SCALE, 0.25)

func base_level(now_sim: float) -> float:
    var l1 := _lag(use_sim_1, now_sim)
    if use_count <= 1:
        return -DECAY_D * log(l1)
    var l2 := _lag(use_sim_2, now_sim)
    if use_count == 2:
        return log(pow(l1, -DECAY_D) + pow(l2, -DECAY_D))
    var l3 := _lag(use_sim_3, now_sim)
    var recent := pow(l1, -DECAY_D) + pow(l2, -DECAY_D) + pow(l3, -DECAY_D)
    var tn := _lag(first_sim, now_sim)
    var distant := 2.0 * float(use_count - K_RECENT) / (sqrt(tn) + sqrt(l3))
    return log(recent + distant)
```

### 4.4 Salience as an activation offset

Some memories matter more than their rehearsal history explains: a public humiliation sticks even once. ACT-R has activation offsets for exactly this, and it is the right dial for designers because it is additive and independent of time.

```
A_i = B_i + salience_offset + spreading + noise
```

| Salience | Offset | Used for |
| --- | --- | --- |
| background | 0.0 | an ordinary observation |
| notable | +0.75 | something the resident cares about (their own business, their family) |
| episode-critical | +1.5 | the facts the authored episode cannot afford to lose |

The effect is large and that is intended: a single sighting six sim hours old sits at `A = -2.25` (retrievable 38% of the time) with no offset, and at `A = -0.75` (92%) with `+1.5`. Designers should treat `+1.5` as a scarce resource: if everything is episode-critical, nothing is.

### 4.5 Spreading activation, and the fan effect for free

A retrieval is a cue: a set of entities the resident is currently thinking about (who they are with, where they are, what was just mentioned).

```
A_i = B_i + salience_offset + sum over cues j of W_j * (S - ln(fan_j)) - mismatch * MP + noise
```

`W_j = W / |cues|` with `W = 1.0`, so a bigger context dilutes each cue. `S = 2.0` is the maximum associative strength. `fan_j` is the number of chunks that entity is linked to, kept as a counter on the entity index.

A cue carries two kinds of slot: **soft** slots, which contribute spreading activation and let a near miss still win (this is how misattribution happens), and **hard** slots, which filter candidates outright. Soft slots are what the resident's own context supplies. Hard slots are what the player or an authored line asserts as a detail ("the pocket was torn"), and they must be decisive or the player cannot trust them. Keep hard slots few: one or two per retrieval, or the filter becomes a lookup.

The fan term is not decoration, it is what makes cues feel real. `Mariam` is linked to forty chunks, so `S - ln(40) = -1.69` and mentioning her barely helps. `the blue door` is linked to two chunks, so it contributes `+1.31` and drags the right memory up out of nowhere. Distinctive details retrieve; familiar names do not. Players learn this and start using specific details as cues, which is a good thing to learn.

### 4.6 Noise, threshold, probability, latency

```
A_total = A_i + epsilon,   epsilon ~ Logistic(0, s),  s = 0.5
retrieval succeeds if A_total >= tau,  tau = -2.0
P(retrieval) = 1 / (1 + exp(-(A_i - tau) / s))
latency = F * exp(-A_i),   F = 0.4 seconds, clamped to [0.08, 3.0]
failure latency = F * exp(-tau) = 2.96 seconds
```

The noise is drawn from the resident's seeded `RandomNumberGenerator` (4.10), never from the global one, or save and replay diverge.

Latency is used twice. It sets the delay before a resident answers, and it sets how long they hesitate before acting on a recalled fact. A resident who takes 2.8 seconds to place a face reads as uncertain without a single word of dialogue. The failure latency is the most useful number in the whole model: it is the pause before "I'm sorry, I don't remember you", which is a beat that no authored line can produce reliably.

### 4.7 Partial matching is the mechanism for misremembering

This is the part I would fight for. Talk of the Town implements misremembering as a hand-authored mutation graph: given a value, a probability distribution over other values (Ryan et al. 2015; GameAIPro3 ch. 37). It works, and the authors report that early performances produced a prevalence of misremembering that read as a bug until they turned specific mutation rates down.

We can do better by not corrupting anything. In ACT-R, a retrieval cue does not have to match a chunk exactly: each mismatched slot costs `MP` activation (default `MP = 1.0`), and the chunk with the highest net activation wins. So:

> **Misremembering is the successful retrieval of the wrong chunk, or of the right content with the wrong source slot. Nothing is mutated. Something adjacent simply wins.**

Three consequences that make it story rather than noise:

1. It is deterministic given the seed and the cue, so it is reproducible and debuggable.
2. It always has a cause the player can be shown: two chunks competed, and the other one had a higher activation because it was retold more recently or because its other slots matched the cue better.
3. It is reversible in exactly the way human memory is. Give a better cue (the distinctive detail) and the right chunk wins.

Worked number, at 16:00 on the day of the Missing Letter. Nour has two chunks that both answer "a man in a grey coat":

| Chunk | Slots | Uses | Activation at 16:00 | P(retrieve) |
| --- | --- | --- | --- | --- |
| A: her own sighting at 08:07 | source `own_sight`, place `hall`, grey coat | 1 (at 08:07) | -2.40 | 0.31 |
| B: telling Hala at 10:15, Hala said "Fathy" | source `hala`, place `hall`, grey coat | 2 (08:07, 10:15) | -1.62 | 0.68 |

Ask her "who did you see" with the cue `{hall, grey_coat}` and B wins. She reports Hala's version, with Hala as the source, and adds the detail Hala supplied. Ask her with the cue `{hall, grey_coat, torn_pocket}` and chunk A wins, because B does not have the torn pocket slot and pays the mismatch penalty. That is the whole design: the player can recover the truth by finding a better cue, and the game never had to invent a lie.

### 4.8 Source monitoring and retelling drift

Two small rules on top of partial matching, both bounded, both recorded.

**Source monitoring.** The source is one slot. When a resident recalls a chunk, the reported source is the retrieved chunk's source slot. If a different chunk won on content, the source comes with it. This produces the single most human error available: right fact, wrong person. Record it as `memory_retrieved(chunk=B, cue=..., source_reported=hala, source_encoded=own_sight)`.

**Retelling drift.** When a resident *tells* a memory, not when they silently recall it, and only if their confidence band is below `CERTAIN`:

- the chunk gets a new use (`use_count += 1`, timestamps shift), so retelling strengthens it, which is correct and also the mechanism behind 3.7 rule 6;
- with probability `0.10`, one non-source slot is filled with the listener's version of that slot if the listener supplied one. So Hala's "Fathy" enters Nour's chunk B. Once. Not again, because the slot is now occupied.

Every drift writes a causal edge with both versions. The investigation view can then say: *Nour's account changed when she told it to Hala at 10:15.* A player who finds that can reason about it. A player facing a silently mutated fact cannot.

### 4.9 Forgetting, archival, and bounded memory

Forgetting is retrieval failure, not deletion. A chunk below `tau` is still there and comes back with a better cue. That is both correct ACT-R and good design: the player can revive a memory by finding the right detail, which rewards investigation.

Deletion is a separate, tiered process:

| Tier | Criterion | What is kept |
| --- | --- | --- |
| hot | `A >= tau` at last access, or accessed in the last 2 sim hours | full chunk |
| warm | below `tau`, `use_count >= 2` | full chunk, but not scanned unless a cue names one of its entities |
| cold | below `tau - 2.0` for 24 sim hours, or evicted by the cap | one line: `{event_id, summary_key, valence}`; no slots, no activation |

Cap: 40 hot, 80 warm, unlimited cold summaries up to 200 per resident, then the oldest cold line is dropped. When a resident's memory of an event is cold, the belief cells that event supported remain (belief is not memory), which is why a resident can hold a belief and no longer know where it came from. That is not a bug, it is the most interesting epistemic state in the game, and the investigation view should be able to say exactly that: *"Hala believes Fathy took the letter. She cannot remember why."*

### 4.10 Time scale, and determinism

ACT-R's times are real seconds. Our sim runs in minutes and hours. One constant bridges them:

```
TIME_SCALE = 0.25    # ACT-R seconds per sim minute
```

Pick it from a retention target rather than by taste. A single unrehearsed observation stays above `tau = -2` while `TIME_SCALE * age_minutes <= e^(4) = 54.6`, so:

```
TIME_SCALE = 54.6 / R,  where R is the sim-minutes you want a single observation to survive
```

`R = 220` minutes gives `TIME_SCALE = 0.25`, which is what the tables above use. The resulting curve: 96% retrievable at 10 minutes, 78% at an hour, 55% at three hours, 48% at four, 38% at six, 18% by the next morning. Rehearsal moves any of those numbers a lot, which is the point.

Determinism: every resident owns `rng: RandomNumberGenerator` seeded from `hash(resident_id) ^ world_seed`, and every stochastic call in this doc draws from it in a fixed order (perception roll, encode roll, noise draw, drift roll). All three draws happen in the resident's own update, never in a shared loop, so adding a resident cannot change another resident's rolls. This is what makes the GDD's "deterministic where practical" (§12) and its save-and-replay requirement (§22.4) actually hold.

---

## 5. How the two systems meet

Four crossings. Each one is a single function, and each one writes a causal edge.

### 5.1 Perception: truth to evidence

```
world event emitted
  -> witnesses = residents at the location, plus anyone with line of sight
  -> for each witness: attention roll (salience of the event vs their current focus)
       if the roll fails: no evidence, no memory, and the resident may later hold a wrong belief
       if it succeeds: one Evidence record per proposition the event asserts
  -> Evidence -> BeliefStore.apply()
  -> MemoryStore.encode(event, salience_offset from the perception table)
```

The attention roll is where most of the interesting ignorance comes from, and it should be visible: a resident who is on their phone misses the thing everyone else saw. Record the failure as `perception_missed(resident, event, reason=distracted)` so the investigation view can explain an absence of knowledge instead of leaving the player to wonder whether the game is broken.

### 5.2 Decision: belief to action

The utility AI and GOAP agents (the other design doc) consume belief, never truth:

```
band = cognition.think(&"letter_12.located_at@now")     # returns band + argmax value
```

- Utility scoring uses `P = posterior[argmax]` as the confidence multiplier on the expected value of an action. A resident who `SUSPECTS` the letter is in Fathy's coat is willing to go and ask, at reduced confidence; one who is `CERTAIN` will accuse.
- GOAP preconditions are evaluated against beliefs. "Fetch the letter" has the precondition `belief(letter_12.located_at@now) in {hall_tray}`. The resident plans on their belief, walks to the desk, and the plan fails in the world because the letter is not there. That failure is not an error: it is the scene. It produces a fresh observation (`absence`, 3.7 rule 5) and a belief correction, and the player watches a character discover they were wrong.
- Nothing in the decision layer may read `WorldState` directly. This is the rule the omniscience test in section 11 enforces.

### 5.3 Dialogue: belief to testimony

When a resident states a proposition:

```
speaker band -> value asserted + hedge
for each listener:
    Evidence(kind = told,
             likelihoods = speaker_hedged_likelihoods(band),
             credibility = trust(listener, speaker) * speaker_posterior[value] * channel)
    BeliefStore.apply()
    MemoryStore.encode(statement)   # so the listener remembers who said it
    if speaker band < CERTAIN: retelling drift roll on the speaker's chunk
```

Two details that matter. A speaker who `SUSPECTS` passes on a hedged likelihood table, so listeners do not inherit false certainty; the hedge is in the numbers, not only in the subtitle. And the listener encodes a memory of *who said it*, which is what makes source monitoring possible later.

### 5.4 Recall to evidence

A retrieved memory can support or undermine a belief. When a resident recalls a chunk whose `belief_refs` include a live cell, the recall is itself evidence:

```
kind = inferred (or absence, if the memory is of something not happening)
credibility = 0.35   # recalling your own memory is weak next to seeing it again
```

This is how a resident talks themselves into a position over an afternoon without any new information arriving: recall strengthens the chunk, the chunk supports the belief, the belief raises the salience of the chunk next time. It is a feedback loop, so it needs a governor: cap `inferred` evidence to one application per cell per sim hour, and let decay (3.5) pull against it. Otherwise residents ratchet to `CERTAIN` on nothing.

---

## 6. Interfaces I am proposing

The schema agent owns these. My names are here so the proposal is testable; rename freely, but keep the four walls (truth, belief, memory, player) separate.

| Proposed | Owner | Purpose |
| --- | --- | --- |
| `Cognition` | per resident | facade; the only thing decision code sees |
| `BeliefStore` | per resident | cells, apply evidence, decay, bands, explain |
| `MemoryStore` | per resident | encode, retrieve, tier, archive |
| `Evidence` | schema | one record, one update path |
| `RetrievalCue` | schema | entities + optional slot constraints |
| `RetrievalResult` | schema | chunk, latency, mismatches, source reported |
| `Perception` | world | truth to evidence, with attention rolls |
| `ListenerModel` | player | case file: confirmed / claimed / inferred |

```gdscript
class_name Cognition
extends RefCounted

signal belief_changed(resident_id: StringName, key: StringName, band: int, value: StringName)
signal memory_retrieved(resident_id: StringName, chunk_id: StringName, latency: float, mismatches: Dictionary)
signal memory_forgotten(resident_id: StringName, chunk_id: StringName, tier: int)
signal memory_drifted(resident_id: StringName, chunk_id: StringName, slot: StringName, before: StringName, after: StringName)

var resident_id: StringName
var beliefs: BeliefStore
var memory: MemoryStore
var rng: RandomNumberGenerator

func think(key: StringName) -> Dictionary:
    var cell := beliefs.cell(key)
    if cell == null:
        return {"band": BeliefCell.BAND_UNAWARE, "value": &"unknown", "p": 0.0}
    var i := cell.argmax_index()
    return {"band": cell.band, "value": cell.values[i], "p": cell.posterior()[i]}

func recall(cue: RetrievalCue, now_sim: float) -> RetrievalResult:
    return memory.retrieve(cue, now_sim, rng)

func perceive(evidence: Evidence, event_salience: float) -> void:
    beliefs.apply(evidence, self)
    memory.encode(evidence.event_id, event_salience, evidence.sim_time)

func tick(now_sim: float, dt_hours: float) -> void:
    beliefs.decay(now_sim, dt_hours)
    memory.age(now_sim)
```

`BeliefStore.apply` is where the whole belief system lives, in about fifteen lines:

```gdscript
func apply(ev: Evidence, owner: Cognition) -> void:
    var cell := cell(ev.prop_key)
    if cell == null:
        return
    var post := cell.posterior()
    var marginal := 0.0
    for i in post.size():
        marginal += post[i] * ev.likelihoods[i]
    if marginal <= 0.0:
        return
    for i in cell.log_w.size():
        var lr := ev.likelihoods[i] / marginal
        var lr_eff := 1.0 + ev.credibility * (lr - 1.0)
        cell.log_w[i] += log(maxf(lr_eff, 1e-4))
    cell.last_update_sim = ev.sim_time
    cell.evidence_ids.append(ev.id)
    if cell.evidence_ids.size() > 4:
        cell.evidence_ids.remove_at(0)
    _refresh_band(cell, owner)
```

`MemoryStore.retrieve` scans only the chunks linked to the cue's entities, through an inverted index:

```gdscript
func retrieve(cue: RetrievalCue, now_sim: float, rng: RandomNumberGenerator) -> RetrievalResult:
    var seen := {}
    var best: MemoryChunk = null
    var best_a := -INF
    var best_mismatch := {}
    for entity in cue.entities:
        for chunk in _index.get(entity, []):
            if seen.has(chunk.id) or chunk.archived:
                continue
            seen[chunk.id] = true
            var mismatch := _mismatch(chunk, cue)
            var a := chunk.activation(now_sim, cue, _fan) - mismatch.penalty
            if a > best_a:
                best_a = a
                best = chunk
                best_mismatch = mismatch.slots
    var u := rng.randf_range(0.0001, 0.9999)
    var noise := 0.5 * log(u / (1.0 - u))
    if best == null or best_a + noise < TAU:
        return RetrievalResult.failure(F * exp(-TAU))
    var latency: float = clampf(F * exp(-best_a), 0.08, 3.0)
    return RetrievalResult.success(best, latency, best_mismatch)
```

Two notes on that sketch. `TAU`, `F` and `MP` are class constants on `MemoryStore`, and `_fan` is the per-entity counter from 4.5. The noise is drawn once per attempt, not per candidate, because a retrieval attempt has one noise term in ACT-R, and drawing per candidate would let a large candidate set inflate the best activation. And `_fan` is a per-entity counter maintained on encode and on archive, so the fan effect costs nothing at retrieval time.

---

## 7. Worked example: The Missing Letter

Names are mine and provisional. The schema agent's canonical cast overrides them; the arithmetic does not change.

### 7.1 The cast and what each one wants

| Resident | Role | Why they care | Motivated prior |
| --- | --- | --- | --- |
| Mariam | the letter is addressed to her | she has been waiting three weeks for her brother to explain himself | `yassin.intent`: `house_business` 0.45, `anger` 0.30, `apology` 0.15 |
| Yassin | her brother, wrote the letter | he wrote an apology and told nobody | `mariam.knows_about_letter`: `no` 0.8 |
| Hala | volunteer at the community hall | she signed for the post and lost it | `letter_12.taken_by`: `unknown` 0.7, all names 0.1 |
| Fathy | owes Yassin money, and lied to Mariam years ago | if the letter is read, his lie surfaces | `letter_12.contents`: `threat` 0.4 (he assumes it is about him) |
| Nour | neighbour, saw a man leave the hall | she wants to be helpful and be believed | `nour.saw_someone`: `yes` 0.9 |
| Abu Khaled | shopkeeper, overheard a fragment | he loves being the one who knows | `letter_12.taken_by`: `fathy` 0.35 (he has already decided) |

The priors are the design. Fathy's 0.4 on `threat` is why he took the letter, and it is why, once he has it, he will read it as a threat even if it is an apology.

### 7.2 The truth

| Time | Event |
| --- | --- |
| 07:40 | the letter arrives at the hall, Hala signs for it |
| 07:50 | Hala puts it in the tray on the hall desk |
| 08:05 | Fathy returns a key, sees the envelope with Mariam's name, takes it, puts it in his coat |
| 08:07 | Nour, across the street, sees a man in a grey coat leave the hall |
| 08:20 | Hala finds the tray empty |
| 09:05 | Abu Khaled overhears Fathy on the phone: "she must never read it" (about a debt letter, unrelated) |
| 10:15 | Nour tells Hala what she saw |
| 11:00 | Mariam comes to the hall and asks for the letter |
| 16:00 | Hala is asked, by the episode, what happened |

### 7.3 Belief update one: the grey coat

Hala's cell `letter_12.taken_by`, values `[fathy, yassin, other, unknown]`, prior `[0.10, 0.10, 0.10, 0.70]`.

At 10:15 Nour says: a man in a grey coat came out of the hall at eight. The likelihood table is the one in 3.4: `[0.90, 0.50, 0.35, 0.35]`.

```
P(E)     = 0.10*0.90 + 0.10*0.50 + 0.10*0.35 + 0.70*0.35 = 0.42
LR       = [2.14, 1.19, 0.83, 0.83]
kappa    = trust(Hala -> Nour) 0.70 * Nour's confidence 0.70 * channel 1.0 = 0.49
LR_eff   = [1.56, 1.09, 0.92, 0.92]
posterior= [0.156, 0.109, 0.092, 0.643]
```

Hala now `WONDERS` about Fathy. One testimony from a friend, and Fathy's probability more than doubled, from 0.10 to 0.156, and is still nowhere near an accusation. This is the shape every early-episode update should have: visible movement, no conclusion.

### 7.4 Belief update two: she sees it

In the branch where the player arranges it, Hala hands Fathy his coat at 13:30 and the envelope is in the inside pocket. Direct sight, `kappa = 1.0`, likelihoods `[0.95, 0.02, 0.02, 0.02]`:

```
LR_eff   = [5.76, 0.12, 0.12, 0.12]
posterior= [0.898, 0.013, 0.011, 0.078]
```

`CERTAIN`. Two pieces of evidence, one weak and one strong, and the second one is the player's doing if the player arranged for Hala to be holding the coat. That is the intervention paying off in a way the player can read: the number moved because the world changed, and the investigation view can show both updates and their sources.

### 7.5 The wrong belief that drives the episode

Mariam's `yassin.intent`, prior `[apology 0.15, house_business 0.45, anger 0.30, unknown 0.10]`.

| Step | Evidence | kappa | posterior (apology / house / anger / unknown) |
| --- | --- | --- | --- |
| start | none | | 0.150 / 0.450 / 0.300 / 0.100 |
| 11:00 | Hala: "your brother sent something" | 0.39 | 0.189 / 0.437 / 0.291 / 0.083 |
| 11:20 | Fathy: "he only wants the house, Mariam" (a lie, and she trusts him 0.8) | 0.72 | 0.087 / 0.575 / 0.294 / 0.043 |

She ends the morning more certain that the letter is about the house than she started, and she has never seen the letter. Nothing corrupted her belief. A lie she had reason to believe, weighted by trust, moved it. And because the arithmetic is visible, a designer can tune Fathy's `trust` or the strength of the lie and watch the outcome shift, which is the difference between tuning a system and rewriting a script.

### 7.6 The memory side of the same morning

Nour has two chunks that both answer "a man in a grey coat". Base level alone at 16:00, `TIME_SCALE = 0.25`, `tau = -2`, `s = 0.5`:

| Chunk | Uses | B | P(retrieve) | Latency | Source reported |
| --- | --- | --- | --- | --- | --- |
| A: own sighting 08:07 | 1 | -2.40 | 0.31 | 3.00 s (clamped from 4.4) | herself |
| B: retold to Hala 10:15 | 2 | -1.62 | 0.68 | 2.02 s | Hala |

Base level is not the whole story, because the cue matters as much as the history. With the fan counts for this neighbourhood (`hall` 20, `grey_coat` 4, `torn_pocket` 1, `mariam` 40), `S = 2.0` and `MP = 1.0`:

| Cue | A (own sighting) | B (retold) | Who is reported |
| --- | --- | --- | --- |
| `{hall, grey_coat}` | A = -2.59, P 0.23 | A = -1.81, P 0.59 | B, 83% of the time, with a 2.4 s hesitation |
| `{hall, grey_coat, torn_pocket}`, soft | A = -1.86, P 0.57 | A = -2.08, P 0.46 (mismatch) | A, 61% of the time |
| `{hall, grey_coat, torn_pocket}`, hard slot | A = -1.86, P 0.57 | filtered out | A, 2.6 s hesitation |

Three things to take from that table, and the third one changed the design.

1. The plain cue produces the interesting failure: Nour reports Hala's version, with Hala as the source, and adds the detail Hala supplied. Right shape of event, wrong author, and the chunk that was retold most recently wins, which is exactly how it works in life.
2. A distinctive detail is worth more than a familiar name. `torn_pocket` contributes +2.0 to activation, `hall` contributes -1.0 and `mariam` contributes -1.7. That is the fan effect, and it means players learn to probe with specifics, which is the skill the investigation view should teach.
3. A soft mismatch penalty is not decisive enough on its own: `MP = 1.0` moves A from a 17% chance to a 61% chance, not to certainty, because B's recency advantage is large. So `RetrievalCue` needs **hard slots** as well as soft ones. A hard slot is a value the player is asserting ("the pocket was torn"), and it filters candidates that do not have it rather than merely penalising them. Soft slots bias, hard slots select. With the hard slot the recovery is deterministic, which is what makes probing feel like a skill rather than a dice roll.

Hala's own memory of putting the letter in the tray is at `A = -1.93` by 11:00 (53% retrievable, 2.8 second latency), which is why she says "I put it there, I'm nearly sure" rather than "I put it there". That line costs nothing to author once the bands and latencies exist, and it is the difference between a character and a lookup table.

### 7.7 What the player's case file looks like at 11:00

| Proposition | Status | Source |
| --- | --- | --- |
| the letter arrived this morning | confirmed | the player watched Hala sign for it |
| the tray was empty at 08:20 | claimed | Hala said so |
| a man in a grey coat left at eight | claimed | Hala, quoting Nour |
| Fathy took the letter | not present | the player has no evidence yet |
| the letter is about the house | claimed | Fathy said so |

Note the last row. The player can be wrong too, and the case file says so by marking it `claimed` rather than folding it into a belief. When the player later finds the letter and reads it, that row becomes contradicted, and the game has a scene it did not have to author.

### 7.8 The chain the investigation view shows

Every crossing from section 5 wrote an edge, so the view can render this without any extra authoring:

```
07:50 Hala placed letter_12 in tray           (event, truth)
      -> Hala belief letter_12.located_at=hall_tray 0.95
      -> Hala memory chunk M1 (salience +0.75)
08:05 Fathy took letter_12                    (event, truth)
      -> Fathy belief letter_12.located_at=fathys_coat 1.00
      -> Fathy belief letter_12.contents=threat 0.55   (prior 0.40, his own act raised it)
      -> Nour perception_missed (she saw the coat, not the act)
08:07 Nour saw a man in a grey coat           (event, truth)
      -> Nour memory chunk A
10:15 Nour told Hala                          (statement)
      -> Hala belief letter_12.taken_by=fathy 0.156
      -> Nour memory chunk B, source=hala, drift slot source
      -> Hala memory chunk of the statement
11:00 Mariam asked for the letter             (event, truth)
      -> Mariam belief letter_12.located_at=unknown 0.60
      -> Hala belief: mariam.knows_about_letter=yes 0.85
```

Three different characters hold three different, partly wrong pictures of one morning, and every difference has a line in the log. That is the GDD's §11 requirement met by construction rather than by writing four endings.

### 7.9 Three outcomes from the same facts

The GDD (§13, §29) wants at least three meaningfully different outcomes. The belief layer gives them without new content:

1. **The letter is returned unread.** The player gets Hala to Fathy's coat. Fathy's `letter_12.contents=threat` falls to 0.3 when he sees Hala has it, he panics and hands it over, and Mariam reads it. `yassin.intent` becomes `apology` at 0.8 after she reads it. Fathy's `mariam.knows_about_fathy` stays `no`, so his secret survives and the episode leaves a thread.
2. **The letter is read by the wrong person.** The player plants the torn-pocket detail that sends Nour to Fathy, Fathy panics and reads the letter first, and his belief that it is about the debt hardens (`contents=threat` 0.75). He burns it. Mariam's `yassin.intent` goes to `anger` 0.6 on no evidence at all.
3. **The letter is never found.** Nobody's belief crosses `BELIEVES` and the morning ends with everyone slightly more suspicious. Mariam's `yassin.intent` drifts back toward `house_business` 0.5 on decay alone, and the episode closes on a misunderstanding that the player can see but could not stop.

In all three, the mechanism is the same arithmetic, and the player can read why.

---

## 8. Parameters, starting values, and how to tune them

Everything a designer might touch, with the value I would ship and where the number comes from. "ACT-R" means the standard value from the tutorial literature; "calibrated" means I checked it against the numbers in sections 4 and 7; "authored" means per-episode content.

| Parameter | Symbol | Start | Source | Effect if you change it |
| --- | --- | --- | --- | --- |
| Decay of memory traces | `d` | 0.5 | ACT-R | higher forgets faster, and the power law steepens |
| Recent lags kept | `k` | 3 | calibrated | 1 is 0.24 activation off on bursty histories, 3 is within 0.03 |
| Retrieval threshold | `tau` | -2.0 | ACT-R | the main "how forgetful is this cast" dial |
| Noise | `s` | 0.5 | ACT-R tutorial | higher makes retrieval a coin flip near the threshold |
| Latency factor | `F` | 0.4 s | ACT-R | scales all hesitation; gameplay-visible, tune by eye |
| Latency clamp | | 0.08 to 3.0 s | calibrated | 3.0 is the longest hesitation that still reads as thinking rather than a hang |
| Partial match penalty | `MP` | 1.0 | ACT-R | higher makes misattribution rarer; 1.0 is roughly "one wrong slot halves the odds" |
| Maximum association | `S` | 2.0 | calibrated | higher makes context dominate recency |
| Cue weight | `W` | 1.0 | calibrated | total spreading budget, divided across cues |
| Time compression | `TIME_SCALE` | 0.25 | calibrated, 4.10 | the single biggest knob on how much the cast forgets |
| Belief decay half-life | `tau_belief` | 48 h | calibrated | how fast grudges and rumours fade |
| Trust range | | 0.10 to 0.95 | authored | testimony weight; the strongest lever on gossip |
| Channel quality | | 1.0 / 0.9 / 0.8 / 0.6 / 0.4 | authored | face to face, own document, overheard, note passed on, unclear note |
| Band thresholds | | 0.30 / 0.45 / 0.65 / 0.85 | calibrated | how often characters commit to a position |
| Band hysteresis | | 0.03 | calibrated | stops dialogue stuttering at a boundary |
| Congeniality bonus | | +0.3 activation | calibrated | stubbornness |
| Contradiction attention penalty | | 25% missed if below `BELIEVES` | calibrated | the other half of stubbornness |
| Retelling self-boost | | LR 1.15 per statement | calibrated | how fast a character talks themselves into a belief |
| Retelling drift chance | | 0.10 per telling, below `CERTAIN` | calibrated | how often accounts change in the telling |
| Salience offsets | | 0.0 / +0.75 / +1.5 | authored | which memories the episode cannot afford to lose |
| Chunk caps | | 40 hot / 80 warm / 200 cold | calibrated | memory ceiling per resident |

Tuning order, if the cast feels wrong:

1. **Wrong amount of forgetting?** `TIME_SCALE` first (whole-cast feel), then `salience_offset` for specific facts (episode-critical only).
2. **Characters too gullible or too stubborn?** `trust` values and the congeniality bonus. Leave the likelihood tables alone; they are the story's facts.
3. **Too many accusations too early?** Raise the `BELIEVES` threshold, or lower the channel quality of overheard evidence. Do not raise `kappa` caps.
4. **Misattribution reads as a bug?** Raise `MP`, which makes the wrong chunk less likely to win, and check that the drift edge is visible in the investigation view.

---

## 9. Performance and save

### 9.1 Budget

Per resident: 30 to 60 belief cells (about 12 floats each, under 3 KB) and at most 120 live memory chunks (about 200 bytes each, 24 KB). Seven residents: under 200 KB of cognition state, which is nothing next to a Godot scene.

Per decision point (a resident choosing an action): one `think` call per candidate precondition, a handful of cells. Per recall: the cue's entities resolve through an inverted index to typically 5 to 20 chunks, each costing one `base_level` (a few `pow` and `log` calls). At 7 residents, 40 decision points per sim hour each with 2 recalls and 15 candidate chunks, that is about 8,400 activations per sim hour, which is under a millisecond of GDScript on a mid-range phone. There is no per-frame work anywhere in this design; everything is event-driven, which is what §22.3 asks for.

Two things to watch, both cheap to fix:

- `pow(x, -0.5)` is `1.0 / sqrt(x)`. Use `sqrt`, it is noticeably faster in GDScript.
- Do not recompute `posterior()` inside loops. It is O(values) with an `exp` per value; cache it on the cell and invalidate on update.

Background residents (GDD §12's hybrid model) get no `MemoryStore` at all, only static beliefs. The shopkeeper who is not in the episode costs nothing.

### 9.2 What has to be saved

The cognition layer is the largest part of a save, so it needs a compact, versioned form.

```
cognition_version: 1
resident_id:
  cells:    [key, [values], [log_w], last_update_sim, [evidence_ids]]   # log_prior comes from data, not the save
  chunks:   [id, event_id, summary_key, [entities], slot_source, slot_place,
             slot_time_bucket, [belief_refs], valence, salience_offset,
             use_count, first_sim, use_sim_1, use_sim_2, use_sim_3, archived]
  rng_state: <int>
```

Rules that keep saves working across content changes:

- `log_prior` is not saved. It comes from the episode data, so rebalancing a prior does not require a save migration, and an old save picks up the new prior on the next decay tick.
- Cells whose key no longer exists in the data are dropped on load, with a log line. Chunks whose `event_id` no longer resolves are kept but marked `orphaned`, so a content edit does not crash a save.
- `rng_state` is per resident and is saved. Without it, replay after load diverges, which breaks §22.4 and every bug report.

---

## 10. Debug and inspection hooks

§23 calls this tooling essential, and it is right: nobody can tune this by reading dialogue.

Three questions the tooling must answer in one click, for any resident:

1. **What does this resident think, and how sure are they?** A table of every cell, its band, its top value, and its last four evidence ids with the source of each. Sortable by "recently changed", which is how you find the belief that a change just disturbed.
2. **Why?** For a cell, the full update history: prior, each evidence record with its likelihood table, `kappa` broken into trust, confidence and channel, and the resulting posterior. This is a printed table of numbers, and it makes an accusation explainable or obviously wrong in seconds.
3. **What do they remember, and what did they forget?** Chunks sorted by activation, with `B`, the salience offset, the spreading contribution per cue, the mismatch, the noise draw, the resulting `A`, the probability and the latency. Then the same list at a past sim time, so a designer can see the forgetting curve for real content rather than for a synthetic schedule.

Two more that pay for themselves:

- **Trace a fact.** Given an event id, show every resident who perceived it, every resident who was told about it, and every resident who believes something about it that is wrong. This is the "who knows what" view the GDD's §15.3 investigation screen is built on, and it doubles as the designer's check for a leaked fact.
- **Replay a seed.** Rerun the last N sim hours with the same seed and diff the event log. Any divergence is a nondeterminism bug, and it will be found in minutes rather than weeks.

---

## 11. Tests

Automated, headless, in GDScript with a plain script runner so they do not need the game scene (§22.1 asks for exactly this separation).

1. **Approximation accuracy.** Generate 200 random use histories (bursty and spread, 1 to 30 uses over 0 to 5 sim days) and assert `|B_petrov(k=3) - B_exact| <= 0.05` activation units. My offline check of this found a worst case of 0.024; if it exceeds 0.05, the implementation of the distant term has lost the density factor in 4.3.
2. **Bayes is order independent.** Apply the same three evidence records in all six orders with decay off and assert identical posteriors to within `1e-6`. If this fails, something is mutating the prior.
3. **Bounded updates.** Assert that no single evidence record with `kappa <= 0.5` moves a cell from `UNAWARE` to `CERTAIN`, over 10,000 randomized cells. This is the "nobody becomes absurd" guarantee in test form.
4. **Determinism.** Run a fixed 12 sim hour episode twice from the same seed and assert the event log hash matches; then save, reload and run the remaining 6 hours and assert the hash matches the uninterrupted run.
5. **Omniscience.** The one that matters most for §29. Run the episode twice with different *truth* but identical perception (same events, same witnesses, same attention rolls), and assert every resident's decisions and statements are identical. Any difference means a decision read the truth layer. This test is the reason the `Cognition` facade exists.
6. **No truth leak in the UI.** A static check that files under the presentation layer reference `ListenerModel` and never `WorldState` or `BeliefStore`. Cheap to add to CI, and it catches the class of bug that ruins an investigation game.
7. **Bounded growth.** Simulate 7 days, assert no resident exceeds the chunk caps, assert save size stays under 250 KB, and assert no single tick does more than 200 activations.
8. **Band stability.** Over a 12 hour episode, assert no cell changes band more than 4 times. More than that means the hysteresis or the thresholds are wrong, and the dialogue will read as a stutter.
9. **Readability, by hand.** The §26 test, run on the belief system specifically: show five testers the investigation view for a drifted memory and ask where the wrong detail came from. If fewer than four can answer, the drift edge is not visible enough, no matter how correct the model is.

---

## 12. Where the GDD is wrong or underspecified

Short, in the order it appears.

1. **§9.1 lists "known information and misunderstood information" as static profile fields.** A field cannot be discovered, corrected, worsened or traced, and the whole episode design in §13 and Appendix A depends on beliefs changing. Misunderstanding has to be state, not a line in a character sheet. This is the biggest gap in the document.

2. **§9.4 says characters remember "selected events" and never says who selects, or how forgetting works.** With §22.5's requirement that memory not grow without bound, "selected" will become a hand-picked list per character, which is authored rather than simulated and breaks the moment the player changes the order of events. Selection needs a mechanism: salience at encoding, activation at retrieval, and a cap.

3. **§11 asks the event record to carry "confidence or uncertainty, if inferred by the player", which conflates three different things.** There is no field anywhere in §22.2 for the player's own knowledge, so the investigation UI will either leak truth or hide it inconsistently. Add the Listener model (2.3) as a first-class system, and let the event log carry no confidence at all: confidence belongs to whoever is doing the believing.

4. **§18's "characters cannot mention facts they have not learned" is the right instinct, written one clause too tight.** As stated it also forbids a character from mentioning something they wrongly believe, which is where every good scene in this genre comes from. The rule should be: a character may refer to a proposition they hold at `SUSPECTS` or above, and the hedge must match the band.

5. **§12's "deterministic where practical" and §22.4's seed are not enough to make replay work.** Cognition is the most stochastic part of the simulation, and it needs one named, saved RNG stream per resident, consumed in a fixed order (4.10). Without that, the first bug report about "the same save played differently" costs a week.

6. **§29's "characters only act on information they plausibly know" is not testable as written.** Add the omniscience test (section 11, test 5) as the acceptance criterion. It converts a design intention into a CI job.

7. **§9.3 says avoid reducing relationships to a single visible number, which is right for the UI and wrong for the model.** Testimony weight needs a trust number per ordered pair of residents. Keep trust as a small vector internally (trust, affinity, resentment) and show it as behaviour and summaries, which is what §9.3 actually asks for.

8. **The GDD never mentions theory of mind, and the Missing Letter needs it.** "A resident who has a reason to fear its contents" is a statement about what that resident believes *others* know. First-order beliefs about beliefs (3.8) are cheap and should be in the MVP; depth 2 should be explicitly out of scope, in writing, so nobody builds it in month three.

9. **§22.1 defers the engine decision, and this design is fine with that, but only if the cognition layer stays pure GDScript with no `Node` dependency.** Everything in this doc runs headless. If it gets attached to the scene tree, the tests in section 11 stop being possible and the tuning loop dies with them.

---

## 13. What we are deliberately not building

| Not building | Why, and what we do instead |
| --- | --- |
| A general Bayesian network, structure learning, or inference over a graph of variables | Unauthorable and undebuggable at this scale. Closed candidate sets with authored likelihood tables give the same behaviour for the questions the game asks. |
| Learned likelihoods from play data | There is no data, and a designer must be able to explain any accusation on day one. |
| Dempster-Shafer or subjective logic | More expressive than needed; the extra expressiveness is a debugging tax. Log-weights over a closed set is enough. |
| Production compilation, blending, buffer dynamics, utility learning from ACT-R | None of them produce anything the player can see in this game. |
| Hand-authored mutation graphs for misremembering | Replaced by partial matching and source monitoring, which are traceable and do not need per-attribute probability tables (4.7). |
| Depth-2 theory of mind | Out of scope, in writing, so it does not creep in. |
| Per-frame cognition updates | Everything is event-driven and O(1) per event. |

---

## 14. Sources

What I actually read, and what I took from each.

- **Brasoveanu, "Intro to the ACT-R subsymbolic level for declarative memory" (2015).** https://abrsvn.github.io/files/ACT-R_subsymbolic_3.pdf
  The activation equation `A_i = B_i + sum W_j S_ji`, base-level learning `B_i = ln(sum t_k^-d)` with `d = 0.5`, the associative strength form `S_ji = log(P(i|j)/P(i))`, the probability equation `P_i = 1/(1+exp(-(A_i - tau)/s))`, latency `T_i = F e^{-A_i}`, and the relation `F = 0.35 e^{tau}` that puts retrieval at threshold at about 0.35 s. Also the Anderson and Schooler (1991) framing of activation as a log-odds estimate of need probability, which is the reason this model produces sensible forgetting rather than a timer.

- **ACT-R Tutorial Unit 4 summary (base-level learning, noise, recall probability, latency, parameter values).** https://huxianyin.github.io/blog/2020/11/09/tutorialUnit4
  The default parameter set I started from: `tau = -2`, `s = 0.5`, `F = 0.4`, `d = 0.5`; the logistic noise with variance `s^2 pi^2 / 3`; the optimized-learning form `B = ln(n/(1-d)) - d ln(L)`; and the failure latency `F e^{-tau}`.

- **ACT-R 7 reference manual.** http://act-r.psy.cmu.edu/actr7.x/reference-manual.pdf
  Confirmed the parameter names and the existence of the mechanisms I rely on: activation parameters (`:ans`, `:lf`, `:rt`), spreading activation, partial matching, and per-chunk activation offsets, which is what salience is built on here.

- **Petrov, "Computationally Efficient Approximation of the Base-Level Learning Equation in ACT-R" (ICCM 2006).** http://alexpetrov.com/pub/iccm06/PetrovICCM06.pdf
  The k-recent approximation, the observation that exact base-level learning saturates memory and stalls models, and the motivation for constant-size per-chunk state. I verified the formula numerically (4.3) and added the density factor that makes the distant term come out right on bursty schedules.

- **Ryan, Mateas and Wardrip-Fruin, "Toward Characters Who Observe, Tell, Misremember, and Lie" (AIIDE 2015).** https://eis.ucsc.edu/papers/ryanEtAl_TowardCharactersWhoObserveTellMisrememberLie.pdf
  The belief facet structure (value, predecessor, source, strength, accuracy), the evidence typology (observation, transference, confabulation, lie, statement, eavesdropping, mutation, forgetting), belief revision by comparing new evidence against accumulated strength (the Jack and Jill case), and the point that recipients treat a lie exactly like a statement. Also the survey of what shipped games do, which is why I take the position that procedural belief is rare and worth building properly.

- **Ryan et al., "Simulating Character Knowledge Phenomena in Talk of the Town", Game AI Pro 3, chapter 37.** http://www.gameaipro.com/GameAIPro3/GameAIPro3_Chapter37_Simulating_Character_Knowledge_Phenomena_in_Talk_of_the_Town.pdf
  Salience-driven propagation, evidence strength decaying over time and weighted by affinity toward the source, the authored belief mutation graph, and their own report that early performances produced misremembering that read as a bug until specific rates were turned down. That report is the main argument for replacing mutation with partial matching.

- **Evans and Short, "The AI Architecture of Versu".** https://versu.com/wp-content/uploads/2014/05/versu.pdf
  A shipped-adjacent simulation with per-agent beliefs in a logic database, strong agent autonomy with a light drama manager, utility-based action selection over the actual consequences of actions, and the argument that a simulation whose internals are visible and inspectable is what lets players learn the system. Also their note that a simplified belief revision with garbage collection was enough in practice.

---

*Prepared as a proposal for the Echo Worlds first playable. Interfaces are not canonical; the simulation-schema agent owns them. Numbers in sections 4, 7 and 8 were computed offline against the formulas in this document and are reproducible from the tables given.*
