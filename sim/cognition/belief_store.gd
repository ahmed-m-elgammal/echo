class_name BeliefStore
extends RefCounted
## Every resident's beliefs, and the one path that changes one (docs/03 section 2).
##
## The store never reads the world. Truth reaches a belief only as evidence a
## mechanism hands in, and trust arrives as a number for the same reason: the wall
## docs/04 and AGENTS.md section 4 draw is that a resident who has not perceived a
## fact does not gain it because the fact is true.
##
## `believe` is the single update path. observe, tell and contradict all end there,
## so there is one place to debug and one place where evidence can be counted twice.

var _cells: Dictionary = {}
var _t: Dictionary
var _canonical: Dictionary


## `canonical` is each fact's authored value, so a question's answer set can hold
## both what the world says and what a resident was told instead.
func _init(tuning: Dictionary, canonical: Dictionary) -> void:
	_t = tuning.duplicate(true)
	_canonical = canonical.duplicate(true)


## An authored belief. A seed is content asserting a resident is sure of something,
## so it carries no evidence trail and no decay: what it knows from before the
## episode is not something this morning can erode.
func seed(row: Dictionary) -> bool:
	var who := String(row.get("resident", ""))
	var fact_id := String(row.get("fact", ""))
	if who == "" or fact_id == "" or not _canonical.has(fact_id):
		return false
	var answer := _answer_set(row.get("value"), _canonical[fact_id])
	var cell := BeliefCell.make(who, fact_id, answer, _uniform(answer.size()), row.get("value"),
		int(row.get("confidence_milli", 500)), String(row.get("source", "authored")),
		int(row.get("acquired_t", 0)), bool(row.get("distorted", false)))
	cell.evidence_words = _strings(row.get("evidence", []))
	_cells[_key(who, fact_id)] = cell
	return true


func belief(actor: String, fact_id: String) -> BeliefCell:
	return _cells.get(_key(actor, fact_id), null)


## A resident's own sight of something: kappa is the clarity, and the likelihood
## table is the clarity standing in for the authored perception table until
## perception lands (M2-11), which is why the table arrives as an argument.
func observe(actor: String, fact_id: String, value: Variant, clarity_milli: int,
		event_id: String, t: int) -> Dictionary:
	var cell := _ensure(actor, fact_id, value)
	if cell == null:
		return _refused("no such fact: %s" % fact_id)
	# kappa is 1000 because they saw it; the clarity shapes the likelihood table,
	# standing in for the authored perception table until M2-11 lands.
	return believe(actor, fact_id, value, 1000, _likelihoods(cell, value, clarity_milli),
		"witnessed", event_id, "witnessed:%s" % event_id, t)


## Testimony. kappa is trust times the speaker's own certainty times the channel
## (docs/algorithms 3.3), so a speaker who is guessing passes on a weak claim, and
## the origin is the root event the claim traces to, not the speaker.
func tell(speaker: String, listener: String, fact_id: String, trust_milli: int,
		channel_milli: int, t: int) -> Dictionary:
	var said := belief(speaker, fact_id)
	if said == null:
		return _refused("the speaker believes nothing to pass on")
	var origin := said.root_origin()
	if origin == "":
		return _refused("the speaker has no evidence to pass on")
	var confidence := said.confidence_milli()
	var value: Variant = said.value()
	var kappa := clampi(trust_milli, 0, 1000) * confidence / 1000
	kappa = kappa * clampi(channel_milli, 0, 1000) / 1000
	var heard := _ensure(listener, fact_id, value)
	if heard == null:
		return _refused("no such fact: %s" % fact_id)
	return believe(listener, fact_id, value, kappa, _likelihoods(heard, value, confidence),
		"told", origin, "told:%s" % speaker, t)


## The player or an event proving the resident wrong about the answer they hold.
## Only an answer the resident actually holds can be contradicted: contradicting an
## answer they never considered is not a correction, it is a new question.
func contradict(actor: String, fact_id: String, value: Variant, origin: String, t: int) -> Dictionary:
	var cell := belief(actor, fact_id)
	if cell == null:
		return _refused("nothing held to contradict")
	var idx := BeliefCell.index_of(cell.values, value)
	if idx < 0 or idx != cell.winning_index():
		return _refused("the resident does not hold that answer")
	var likelihoods: Array = []
	for i in cell.values.size():
		likelihoods.append(0 if i == idx else 1000)
	return believe(actor, fact_id, value, 1000, likelihoods, "contradicted", origin,
		"contradicted:%s" % origin, t)


## The one update path. Every mechanism above arrives here, and nothing else writes
## a weight.
func believe(actor: String, fact_id: String, value: Variant, kappa_milli: int,
		likelihoods: Array, kind: String, origin: String, source: String, t: int) -> Dictionary:
	var cell := _ensure(actor, fact_id, value)
	if cell == null:
		return _refused("no such fact: %s" % fact_id)
	if BeliefCell.index_of(cell.values, value) < 0:
		return _refused("'%s' is not one of the answers this question has" % str(value))
	var delta := cell.apply(likelihoods, kappa_milli, origin, kind, t, _int("evidence_cap"))
	if bool(delta["applied"]) and source != "":
		cell.source = source
	return delta


## The answer the world holds for a fact, which is the value a gained belief takes: the
## content's gain line names a fact and a confidence and no answer, so an answer here would
## be a second way to write belief.revise.
func canonical(fact_id: String) -> Variant:
	return _canonical.get(fact_id, null)


## A belief with no speaker and no sight of its own: a rule concluded it. kappa is the
## confidence the content authored, the likelihood table is that confidence concentrated on
## the answer, and the origin is the rule, so a rule that concludes the same thing twice is
## one piece of evidence rather than two.
func infer(actor: String, fact_id: String, value: Variant, confidence_milli: int,
		origin: String, source: String, t: int) -> Dictionary:
	var cell := _ensure(actor, fact_id, value)
	if cell == null:
		return _refused("no such fact: %s" % fact_id)
	var kappa := clampi(confidence_milli, 1, 1000)
	return believe(actor, fact_id, value, kappa, _likelihoods(cell, value, kappa), "inferred",
		origin, source, t)


## One ageing step, applied by the pass that owns the cadence. Cells with no trail
## are skipped: an authored belief is not evidence that can fade.
func decay_step(shift_milli: int, threshold_milli: int) -> Array:
	return decay_slice(shift_milli, threshold_milli, 0, 0)["lines"]


## One slice of an ageing step: cells from `from_index` in sorted key order, `take` of
## them, or all of them when take is 0. Returns the lines and the index to carry on from,
## or -1 when the pass is finished. The order is the key order and the cursor is the
## caller's state, so two runs slice the same way.
func decay_slice(shift_milli: int, threshold_milli: int, from_index: int, take: int) -> Dictionary:
	var keys: Array = _cells.keys()
	keys.sort()
	var start := maxi(0, from_index)
	var end := keys.size() if take <= 0 else mini(keys.size(), start + take)
	var out: Array = []
	for i in range(start, end):
		var cell: BeliefCell = _cells[keys[i]]
		if cell.trail.is_empty():
			continue
		var delta := cell.decay(shift_milli)
		# The event that last moved this belief travels with the line, so the decay can name
		# what it followed from. The row's origin stays the rule, because the evidence is
		# deduplicated by origin and a rule that concludes the same thing twice is one piece
		# of evidence; the source is the event, which is what a cause edge can cite.
		delta["source"] = cell.source
		if int(delta["drift_milli"]) < threshold_milli:
			continue
		cell.mark_logged()
		out.append(delta)
	return {"lines": out, "next": -1 if end >= keys.size() else end}


func posterior(actor: String, fact_id: String) -> Dictionary:
	var cell := belief(actor, fact_id)
	if cell == null:
		return {}
	return {"fact": fact_id, "values": cell.values.duplicate(),
		"milli": cell.posterior_milli(), "value": cell.value(),
		"confidence_milli": cell.confidence_milli()}


## The facts this resident holds as true, firmly enough to act on. A fact they
## believe false is not something that puts its subject in front of them: Abdo holds
## that the tray label is important at 700 while believing it is not, and that is the
## difference between walking past the tray and thinking about it.
func held_facts(actor: String, threshold_milli: int) -> Array:
	var out: Array = []
	var keys: Array = _cells.keys()
	keys.sort()
	for key in keys:
		var cell: BeliefCell = _cells[key]
		if cell.resident != actor:
			continue
		if cell.confidence_milli() >= threshold_milli and cell.value() == true:
			out.append(cell.fact)
	return out


func row(actor: String, fact_id: String) -> Dictionary:
	var cell := belief(actor, fact_id)
	return {} if cell == null else cell.to_row()


func rows(actor: String) -> Array:
	var out: Array = []
	for cell in _sorted_cells():
		if cell.resident == actor:
			out.append(cell.to_row())
	return out


func count() -> int:
	return _cells.size()


func to_rows() -> Array:
	var out: Array = []
	for cell in _sorted_cells():
		out.append(cell.to_row())
	return out


## A row whose resident is not in this cast is dropped: the cast is content, and a
## save outlives one edit of it.
func from_rows(rows: Array, resident_ids: Array) -> void:
	_cells = {}
	for row in rows:
		if not (row is Dictionary):
			continue
		var who := String(row.get("resident", ""))
		if not resident_ids.has(who):
			continue
		var cell := BeliefCell.from_row(row)
		if cell.fact == "":
			continue
		_cells[_key(who, cell.fact)] = cell


func _sorted_cells() -> Array:
	var keys: Array = _cells.keys()
	keys.sort()
	var out: Array = []
	for key in keys:
		out.append(_cells[key])
	return out


func _ensure(actor: String, fact_id: String, value: Variant) -> BeliefCell:
	var key := _key(actor, fact_id)
	if _cells.has(key):
		return _cells[key]
	if not _canonical.has(fact_id):
		return null
	var answer := _answer_set(value, _canonical[fact_id])
	var cell := BeliefCell.make(actor, fact_id, answer, _uniform(answer.size()), value, 500, "", 0)
	_cells[key] = cell
	return cell


## The closed answer set for a question: the value in hand, the world's own answer
## when it differs, and for a binary fact the other side of the question.
func _answer_set(value: Variant, canonical: Variant) -> Array:
	var out: Array = [value]
	if canonical != null and not (typeof(canonical) == typeof(value) and canonical == value):
		out.append(canonical)
	if out.size() < 2:
		out.append(not bool(value))
	return out


func _likelihoods(cell: BeliefCell, value: Variant, strength_milli: int) -> Array:
	var idx := BeliefCell.index_of(cell.values, value)
	var strong := clampi(strength_milli, 0, 1000)
	var others := maxi(1, cell.values.size() - 1)
	var weak := (1000 - strong) / others
	var out: Array = []
	for i in cell.values.size():
		out.append(strong if i == idx else weak)
	return out


func _uniform(n: int) -> Array:
	var out: Array = []
	for i in n:
		out.append(0)
	return out


func _key(actor: String, fact_id: String) -> String:
	return "%s|%s" % [actor, fact_id]


func _refused(reason: String) -> Dictionary:
	return {"applied": false, "reason": reason, "before": 0, "after": 0, "moved_milli": 0,
		"value": null, "held_before": null, "resident": "", "fact": "", "origin": ""}


func _strings(values: Array) -> Array:
	var out: Array = []
	for value in values:
		out.append(str(value))
	return out


func _int(key: String) -> int:
	return int(_t.get(key, 0))
