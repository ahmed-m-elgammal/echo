class_name BeliefRouter
extends RefCounted
## EchoSim's handle on belief: the store, the authored seeds, the cue a held belief
## hands to memory, and the decay pass that commits `belief.updated`.
##
## Decay is a scheduled consequence rather than a read-time adjustment, because
## docs/03 section 2 says a belief that fades is an event: the investigation screen
## has to show when someone became unsure, not only what they ended up thinking.
##
## The cue bridge is the belief-to-memory crossing (docs/algorithms 5.1). A fact a
## resident holds firmly names what it is about, and that is the context their memory
## is retrieved with, so a resident who never learned that the tray mattered has no
## cue that reaches the morning he carried it.

const TAG_OBJECT := "object:"
const TAG_PERSON := "person:"

var _store: BeliefStore
var _t: Dictionary
var _facts: Dictionary
var _names: Dictionary
var _texts: Dictionary
var _notability := 0
var _problems: Array = []


## Every number the belief rules need. A block missing one is refused by name rather than
## read as zero: a zero interval arms nothing and a zero threshold logs nothing, and both
## look like a quiet day instead of a broken one.
const REQUIRED := ["decay_interval", "decay_shift_milli", "event_threshold_milli",
	"evidence_cap", "cue_confidence_milli", "decay_window_ticks"]


static func check_block(block: Dictionary) -> Array:
	var out: Array = []
	for key in REQUIRED:
		if not block.has(key):
			out.append("belief tuning is missing '%s'" % key)
	return out


func _init(db: ContentDb, names: Dictionary) -> void:
	_t = db.tuning_block("belief")
	_problems = check_block(_t)
	_notability = db.tuning_int("notability_belief_updated")
	_names = names
	_texts = db.event_texts()
	_facts = {}
	var canonical := {}
	for row in db.records("fact"):
		var fact_id := String(row["id"])
		canonical[fact_id] = row["value"]
		_facts[fact_id] = {"claim": String(row["claim"]), "about": String(row["about"])}
	_store = BeliefStore.new(_t, canonical)
	for row in db.episode().get("initial_beliefs", []):
		_store.seed(row)


func store() -> BeliefStore:
	return _store


func q_belief(resident: String, fact_id: String) -> Dictionary:
	return _store.row(resident, fact_id)


## What the resident currently answers, read without building a row. A guard asks this on
## every rule at every step and `row()` duplicates the cell's evidence trail to answer it, so
## the hot read is the cell's own value and the row stays for the investigation surface.
func belief_value(resident: String, fact_id: String) -> Variant:
	var cell := _store.belief(resident, fact_id)
	return null if cell == null else cell.value()


func q_beliefs(resident: String) -> Array:
	return _store.rows(resident)


func to_rows() -> Array:
	return _store.to_rows()


func restore(rows: Array, resident_ids: Array) -> void:
	_store.from_rows(rows, resident_ids)


## The soft slots a resident's own beliefs supply, limited to what is in front of
## them: `about` is the objects and people their decision context names, and only a
## fact they hold at or above the cue line turns one of those into a tag. An
## episode-scoped fact yields no tag, and a cue built from everything they know
## would cost every memory a mismatch penalty for each thing it is not about.
## A rule giving a resident a belief: `belief.gain <r> <f> <confidence>`. Every path that
## writes a belief names where it came from, and this one names the rule in the same
## vocabulary the seeded rows use ("authored", "told:<resident>"): `rule:<id>`.
##
## The event the rule commits carries this belief in its `inputs`; the belief does not carry
## the event, because a belief gained twice has two causes and one row, so the row is the
## wrong side to hold a single event id (docs/02).
##
## `already` says the rule concluded something the resident already held from that same rule.
## That is a real answer and not a failure: the evidence is deduplicated by origin, and a
## second identical conclusion is not a second piece of evidence.
func gain(resident: String, fact_id: String, confidence_milli: int, rule_id: String, t: int,
		event_id: String = "") -> Dictionary:
	if not _names.has(resident):
		return {"problem": "no such resident: %s" % resident, "confidence_milli": 0, "already": false}
	if not _facts.has(fact_id):
		return {"problem": "no such fact: %s" % fact_id, "confidence_milli": 0, "already": false}
	if rule_id == "":
		return {"problem": "a belief gained by a rule names the rule that gained it",
			"confidence_milli": 0, "already": false}
	if confidence_milli < 0 or confidence_milli > 1000:
		return {"problem": "confidence %d is outside 0..1000" % confidence_milli,
			"confidence_milli": 0, "already": false}
	var value: Variant = _store.canonical(fact_id)
	var origin := "rule:%s" % rule_id
	var delta: Dictionary = _store.infer(resident, fact_id, value, confidence_milli, origin,
		event_id if event_id != "" else origin, t)
	var reason := String(delta.get("reason", ""))
	if not bool(delta["applied"]) and reason != "already counted":
		return {"problem": "belief.gain %s %s: %s" % [resident, fact_id, reason],
			"confidence_milli": 0, "already": false}
	var cell := _store.belief(resident, fact_id)
	return {"problem": "", "confidence_milli": cell.confidence_milli() if cell != null else 0,
		"already": not bool(delta["applied"])}


func cue_tags(resident: String, about: Array = []) -> Array:
	var out: Array = []
	for fact_id in _store.held_facts(resident, _int("cue_confidence_milli")):
		var subject := String(_facts.get(fact_id, {}).get("about", ""))
		if not about.is_empty() and not about.has(subject):
			continue
		var tag := _tag_for(subject)
		if tag != "" and not out.has(tag):
			out.append(tag)
	return out


func _tag_for(about: String) -> String:
	if about.begins_with("obj_"):
		return TAG_OBJECT + about
	if _names.has(about):
		return TAG_PERSON + about
	return ""


## One ageing step, returning the records the caller commits. A belief that moved
## less than the event threshold is state that changed quietly: it is in the digest
## and not in the log, which is what keeps a fourteen-hour day from emitting a line
## per cell per pass.
func decay_pass(t: int, cursor: int = 0) -> Dictionary:
	if not _problems.is_empty():
		return {"lines": [], "next": -1}
	var window := _int("decay_window_ticks")
	var take := 0
	if window > 0:
		take = maxi(1, (_store.count() + window - 1) / window)
	var slice: Dictionary = _store.decay_slice(_int("decay_shift_milli"),
		_int("event_threshold_milli"), cursor, take)
	var out: Array = []
	for delta in slice["lines"]:
		out.append(_event_fields(delta, t))
	return {"lines": out, "next": int(slice["next"])}


## The next pass, or nothing when the day ends first. The queue is state, so a save
## taken between two passes restores the same cadence rather than re-deriving it.
func arm(clock: Clock, end_t: int) -> void:
	if not _problems.is_empty():
		return
	var interval := _int("decay_interval")
	if interval <= 0:
		return
	var at := clock.now() + interval
	if at > end_t:
		return
	clock.schedule(at, Clock.Phase.CONSEQUENCE, Clock.Band.MAINTENANCE,
		{"kind": "belief_decay", "cursor": 0, "mark": at})


func problems() -> Array:
	return _problems.duplicate()


func window_ticks() -> int:
	return maxi(0, _int("decay_window_ticks"))


func _event_fields(delta: Dictionary, t: int) -> Dictionary:
	var fact_id := String(delta["fact"])
	var who := String(delta["resident"])
	var claim := String(_facts.get(fact_id, {}).get("claim", fact_id))
	var text := String(_texts.get("belief.updated:changed", ""))
	text = text.replace("{who}", String(_names.get(who, who)))
	text = text.replace("{claim}", claim)
	var direct: Array = []
	var origin := String(delta["origin"])
	if EventRecord.is_event_id(origin):
		direct.append({"event": origin, "kind": "trigger"})
	else:
		# A rule's belief names the rule as its origin and the event the rule committed as its
		# source. The decay of that belief followed from that event, and an event with a
		# mechanism and no parent is an orphan the log exists to prevent.
		var source := String(delta.get("source", ""))
		if EventRecord.is_event_id(source):
			direct.append({"event": source, "kind": "trigger"})
	return {
		"t": t, "type": "belief.updated", "actor": who, "target": fact_id,
		"cause": {"direct": direct}, "effects": [], "notability": _notability, "text": text,
		"mechanism": "belief_decay@v1",
		"inputs": {
			"confidence_before": {"value": int(delta["before"]), "from_event": null},
			"confidence_after": {"value": int(delta["after"]), "from_event": null},
			"drift_since_last_line": {"value": int(delta["drift_milli"]), "from_event": null},
		},
		"provenance": "inferred", "visibility": "private",
	}


func _int(key: String) -> int:
	return int(_t.get(key, 0))
