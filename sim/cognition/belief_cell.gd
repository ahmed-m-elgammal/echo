class_name BeliefCell
extends RefCounted
## One resident's answer to one closed question (docs/03 section 2, docs/07 D4).
##
## The question is a fact id. The answers are the small set the resident has been
## offered: true and false for a binary fact, and the authored claim beside the
## world's own answer when content gave the row a value the world does not hold.
## Weights are log-probabilities in thousandths, each clamped to +/-3000, so the
## posterior is a softmax over integers and no decimal reaches state.
##
## Confidence is the winning answer's share, capped by how the resident came by it:
## their own sight reaches 1000, secondhand stops at 850, inference at 700 (docs/03
## section 2, "Must never"). The cap is a ceiling on what is reported, not a floor:
## a capped cell that later sees the thing itself can still climb.
##
## Evidence is deduplicated by origin and capped at four. An origin is the event
## that changed the belief: the sighting, the telling, the rule that fired. It is
## the immediate cause and not the root, which is reached by walking cause.direct
## back rather than by reading a field (docs/02). Two people told the same thing by
## one speaker are two tellings and so two pieces of evidence, which is the more
## accurate count; what the dedup stops is one event applied twice to one belief.

const CLAMP := 3000
const CAP_OWN := 1000
const CAP_TOLD := 850
const CAP_INFERRED := 700
const OWN_KINDS := ["witnessed", "read", "authored", "contradicted"]
const TOLD_KINDS := ["told", "retold", "overheard"]

var resident := ""
var fact := ""
var values: Array = []
var prior: Array = []
var weights: Array = []
var trail: Array = []
var acquired_t := 0
var last_update_t := 0
var source := ""
## A cell seeded from the authored data reports that seed until its first evidence
## arrives, so the seed needs a presence flag: confidence is a number in 0..1000 and
## no value of it can mean "there is no seed".
var has_seed := false
var seeded_milli := 0
## The confidence the log last heard about: a drift it never hears of is unexplained.
var logged_milli := 0
var evidence_words: Array = []
var distorted := false


static func make(who: String, fact_id: String, answer_set: Array, prior_weights: Array,
		value: Variant, confidence_milli: int, src: String, at_t: int,
		is_distorted: bool = false) -> BeliefCell:
	var cell := BeliefCell.new()
	cell.resident = who
	cell.fact = fact_id
	cell.values = answer_set.duplicate()
	cell.prior = prior_weights.duplicate()
	cell.weights = _weights_for(cell.values, value, confidence_milli)
	cell.acquired_t = at_t
	cell.last_update_t = at_t
	cell.source = src
	cell.distorted = is_distorted
	cell.has_seed = true
	cell.seeded_milli = confidence_milli
	cell.logged_milli = cell.confidence_milli()
	return cell


## Weights that read back as the authored confidence: the winner at log(p/(1-p)),
## the rest sharing the remaining mass evenly. A row that says 1000 is stored one
## milli short of certainty, because no update may claim certainty and a seed that
## could would make the cap unreadable.
static func _weights_for(answer_set: Array, value: Variant, confidence_milli: int) -> Array:
	var winner := index_of(answer_set, value)
	if winner < 0:
		winner = 0
	var n := maxi(2, answer_set.size())
	var lead := _logit(clampi(confidence_milli, 1, 999))
	# The lead is the difference between the winner and any other answer, so the
	# clamp bounds the ratio at 6000 milli and certainty at 997: half of it sits on
	# the winner and half comes off the others, which keeps a seeded 950 a 950
	# instead of doubling its odds.
	var out: Array = []
	for i in answer_set.size():
		var weight := roundi(lead * 1.0 * (n - 1) / n) if i == winner else roundi(-lead * 1.0 / n)
		out.append(clampi(weight, -CLAMP, CLAMP))
	return out


static func _logit(confidence_milli: int) -> int:
	return roundi(log(confidence_milli * 1.0 / (1000 - confidence_milli)) * 1000.0)


static func index_of(answer_set: Array, value: Variant) -> int:
	for i in answer_set.size():
		if typeof(answer_set[i]) == typeof(value) and answer_set[i] == value:
			return i
	return -1


## The share of each answer, in thousandths, summing to exactly 1000.
func posterior_milli() -> Array:
	var n := weights.size()
	var out: Array = []
	if n == 0:
		return out
	var top := int(weights[0])
	for w in weights:
		top = maxi(top, int(w))
	var total := 0
	var scaled: Array = []
	for w in weights:
		var e := maxi(1, roundi(exp((int(w) - top) / 1000.0) * 1000000.0))
		scaled.append(e)
		total += e
	var running := 0
	for i in n:
		if i == n - 1:
			out.append(1000 - running)
		else:
			var share := roundi(scaled[i] * 1000.0 / total)
			out.append(share)
			running += share
	return out


func winning_index() -> int:
	var post := posterior_milli()
	var best := 0
	for i in post.size():
		if int(post[i]) > int(post[best]):
			best = i
	return best


func value() -> Variant:
	if values.is_empty():
		return null
	return values[winning_index()]


func confidence_milli() -> int:
	if values.is_empty():
		return 0
	if trail.is_empty() and has_seed:
		return seeded_milli
	return int(snapshot_milli()["confidence"])


## The posterior, the winning value and the confidence from one softmax: a cell reporting
## its own movement used to compute that distribution five times.
func snapshot_milli() -> Dictionary:
	if values.is_empty():
		return {"post": [], "best": -1, "confidence": 0, "value": null}
	if trail.is_empty() and has_seed:
		var best_seed := winning_index()
		return {"post": [], "best": best_seed, "confidence": seeded_milli, "value": values[best_seed]}
	var post := posterior_milli()
	var best := 0
	for i in post.size():
		if int(post[i]) > int(post[best]):
			best = i
	return {"post": post, "best": best, "confidence": mini(int(post[best]), cap_milli()),
		"value": values[best]}


func cap_milli() -> int:
	if trail.is_empty():
		return CAP_OWN
	var cap := CAP_INFERRED
	for entry in trail:
		var kind := String(entry.get("kind", "inferred"))
		if OWN_KINDS.has(kind):
			return CAP_OWN
		if TOLD_KINDS.has(kind):
			cap = maxi(cap, CAP_TOLD)
	return cap


func root_origin() -> String:
	if trail.is_empty():
		return ""
	return String(trail[0].get("origin", ""))


func has_origin(origin: String) -> bool:
	for entry in trail:
		if String(entry.get("origin", "")) == origin:
			return true
	return false


## The one update path: for each answer, the likelihood ratio against the marginal
## under the current belief, softened by kappa, added in log space. kappa is a
## two-component mixture: with probability kappa the evidence is genuine and its
## ratio applies, otherwise it is uninformative and the ratio is 1, which is what
## keeps a single rumour from flipping a held belief.
func apply(likelihoods: Array, kappa_milli: int, origin: String, kind: String, t: int,
		evidence_cap: int) -> Dictionary:
	var before := confidence_milli()
	var held: Variant = value()
	if kappa_milli <= 0:
		return _delta(false, "no weight in it", before, held, origin)
	if likelihoods.size() != values.size():
		return _delta(false, "likelihoods do not fit the question", before, held, origin)
	if origin != "" and has_origin(origin):
		return _delta(false, "already counted", before, held, origin)
	if trail.size() >= evidence_cap:
		return _delta(false, "evidence cap", before, held, origin)
	var post := posterior_milli()
	var marginal := 0
	for i in values.size():
		marginal += int(post[i]) * int(likelihoods[i])
	if marginal <= 0:
		return _delta(false, "impossible under every answer", before, held, origin)
	var kappa := clampi(kappa_milli, 0, 1000)
	for i in values.size():
		var weight := int(likelihoods[i]) * 1000
		var num := 1000 * marginal + kappa * (weight - marginal)
		var den := 1000 * marginal
		var step := -CLAMP
		if num > 0:
			step = roundi(log(num * 1.0 / den) * 1000.0)
		weights[i] = clampi(int(weights[i]) + step, -CLAMP, CLAMP)
	if trail.is_empty():
		acquired_t = t
	trail.append({"origin": origin, "kind": kind, "t": t})
	last_update_t = t
	source = kind if origin == "" else "%s:%s" % [kind, origin]
	return _delta(true, "", before, held, origin)


## Ageing, not learning: the weights move a share of the way back to the prior and
## the second the resident last learned something does not move, because nothing was
## learned. A cell that has never been updated has no evidence to fade and is left
## alone, which is what keeps an authored belief from eroding.
func decay(shift_milli: int) -> Dictionary:
	var before := snapshot_milli()
	var after_confidence := 0
	for i in weights.size():
		var gap := int(prior[i]) - int(weights[i])
		weights[i] = clampi(int(weights[i]) + (gap * shift_milli) / 1000, -CLAMP, CLAMP)
	var after := snapshot_milli()
	after_confidence = int(after["confidence"])
	return {"applied": true, "reason": "", "before": int(before["confidence"]),
		"after": after_confidence, "moved_milli": absi(after_confidence - int(before["confidence"])),
		"drift_milli": absi(after_confidence - logged_milli),
		"value": after["value"], "held_before": before["value"],
		"resident": resident, "fact": fact, "origin": root_origin()}


func drift_milli() -> int:
	return absi(confidence_milli() - logged_milli)


func mark_logged() -> void:
	logged_milli = confidence_milli()


func _delta(applied: bool, reason: String, before: int, held: Variant, origin: String) -> Dictionary:
	return {"applied": applied, "reason": reason, "before": before, "after": confidence_milli(),
		"moved_milli": absi(confidence_milli() - before), "value": value(), "held_before": held,
		"resident": resident, "fact": fact, "origin": origin}


## The row the snapshot and the query carry: the schema's belief fields, plus the
## posterior that has to survive a save under the schema's reserved underscore
## prefix. `evidence` is the words the screen shows; `_trail` is the mechanism.
func to_row() -> Dictionary:
	return {
		"resident": resident, "fact": fact, "value": value(),
		"confidence_milli": confidence_milli(), "acquired_t": acquired_t,
		"source": source, "evidence": evidence_words.duplicate(), "distorted": distorted,
		"last_update_t": last_update_t, "_values": values.duplicate(),
		"_prior": prior.duplicate(), "_weights": weights.duplicate(),
		"_trail": trail.duplicate(true), "_logged_milli": logged_milli,
	}


static func from_row(row: Dictionary) -> BeliefCell:
	var cell := BeliefCell.new()
	cell.resident = String(row.get("resident", ""))
	cell.fact = String(row.get("fact", ""))
	cell.values = row.get("_values", [row.get("value", true)]).duplicate()
	cell.prior = row.get("_prior", []).duplicate()
	cell.weights = row.get("_weights", []).duplicate()
	cell.trail = row.get("_trail", []).duplicate(true)
	cell.acquired_t = int(row.get("acquired_t", 0))
	cell.last_update_t = int(row.get("last_update_t", cell.acquired_t))
	cell.source = String(row.get("source", ""))
	cell.evidence_words = row.get("evidence", []).duplicate()
	cell.distorted = bool(row.get("distorted", false))
	if cell.trail.is_empty():
		cell.has_seed = true
		cell.seeded_milli = int(row["confidence_milli"])
	cell.logged_milli = int(row.get("_logged_milli", cell.confidence_milli()))
	if cell.prior.size() != cell.values.size():
		cell.prior = []
		for i in cell.values.size():
			cell.prior.append(0)
	if cell.weights.size() != cell.values.size():
		cell.weights = _weights_for(cell.values, row.get("value", true), 500)
	return cell
