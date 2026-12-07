class_name EffectParser
extends RefCounted
## The other half of the rule language: what a rule does when its guard holds. Each
## line is one op, in the spelling the content uses, turned into a dictionary the
## engine applies in order.
##
## An unknown op is a refusal naming the rule and the line, for the same reason an
## unknown guard term is: a rule that fires and applies half of its then block puts an
## event in the log and a digest on a world that did not happen. Nothing here skips a
## line it does not recognise.
##
## The set is closed and small: a state write, a belief, a need, a relationship, a
## move, a memory, an emitted event, and a queued reaction. Anything else the data
## grows is a new op here and a new branch in the engine, in one commit.

## The ops this parser emits, spelled the way the applier receives them. It said "state" and
## emitted "state.set" and "state.if", so the parser's own list named an op nothing produced
## and left out the two it did: a list that describes the reader rather than the writer.
const OPS := ["state.set", "state.if", "belief.gain", "need.delta", "rel.delta", "move",
	"memory.encode", "memory.retrieve", "emit", "queue"]


## Returns {"effects": [...], "problems": [...]}; every problem names the rule and the
## line, and a block with any problem yields no effects at all.
static func parse(lines: Array, rule_id: String) -> Dictionary:
	var effects: Array = []
	var problems: Array = []
	for line in lines:
		var effect := _one(String(line), rule_id, problems)
		if not effect.is_empty():
			effects.append(effect)
	if not problems.is_empty():
		return {"effects": [], "problems": problems}
	return {"effects": effects, "problems": problems}


static func _one(text: String, rule_id: String, problems: Array) -> Dictionary:
	var line := text.strip_edges()
	var effect := _parse(line, rule_id)
	if effect.is_empty():
		problems.append("%s: unknown effect '%s'" % [rule_id, line])
		return {}
	effect["text"] = line
	return effect


static func _parse(line: String, rule_id: String) -> Dictionary:
	if line.begins_with("state.episode."):
		return _state(line, rule_id)
	if line.begins_with("emit "):
		return _emit(line)
	var words := line.split(" ")
	match String(words[0]):
		"belief.gain":
			if words.size() == 4 and String(words[3]).is_valid_int():
				return {"op": "belief.gain", "who": String(words[1]),
					"fact": String(words[2]), "confidence_milli": String(words[3]).to_int()}
		"need.delta":
			if words.size() == 4 and String(words[3]).is_valid_int():
				return {"op": "need.delta", "who": String(words[1]),
					"need": String(words[2]), "delta": String(words[3]).to_int()}
		"rel.delta":
			if words.size() == 5 and String(words[4]).is_valid_int():
				return {"op": "rel.delta", "from": String(words[1]), "to": String(words[2]),
					"axis": String(words[3]), "delta": String(words[4]).to_int()}
		"move":
			return _move(words)
		"memory.encode":
			if words.size() == 4 and String(words[2]) == "salience" and String(words[3]).is_valid_int():
				return {"op": "memory.encode", "who": String(words[1]),
					"salience": String(words[3]).to_int()}
		"memory.retrieve":
			return _retrieve(words)
		"queue":
			if words.size() == 3 and String(words[1]).is_valid_int():
				return {"op": "queue", "after_ticks": String(words[1]).to_int(),
					"rule": String(words[2])}
	return {}


## `state.episode.<path> = true`, `= 'text'`, or the one conditional the content
## writes: `= 'approved' if <guard> else 'deferred'`.
static func _state(line: String, rule_id: String) -> Dictionary:
	var at := line.find(" = ")
	if at < 0:
		return {}
	var path := line.substr("state.episode.".length(), at - "state.episode.".length())
	var value := line.substr(at + 3).strip_edges()
	if path == "" or value == "":
		return {}
	var split := value.find(" if ")
	if split > 0:
		var rest := value.substr(split + 4)
		var otherwise := rest.find(" else ")
		if otherwise < 0:
			return {}
		# The conditional's guard is a guard, so it is parsed here rather than at fire: a
		# guard the parser cannot read is a write that never happens, and the loader has to
		# see it before the world starts. Its terms are the same shape a rule's when has.
		var guard := GuardParser.parse(rest.substr(0, otherwise).strip_edges(), rule_id)
		if not guard["problems"].is_empty():
			return {}
		return {"op": "state.if", "path": path,
			"then": _literal(value.substr(0, split).strip_edges()),
			"terms": guard["terms"],
			"else": _literal(rest.substr(otherwise + 6).strip_edges())}
	var literal: Variant = _literal(value)
	if literal == null:
		return {}
	return {"op": "state.set", "path": path, "value": literal}


## A literal in the data: `true`, `false`, an integer, or a single-quoted string.
## A null answer means the text is not one of those, and the caller refuses it.
static func _literal(text: String) -> Variant:
	if text == "true":
		return true
	if text == "false":
		return false
	if text.is_valid_int():
		return text.to_int()
	if text.length() >= 2 and text.begins_with("'") and text.ends_with("'"):
		return text.substr(1, text.length() - 2)
	return null


## `move obj_letter to sami.inventory`, or `move obj_letter to shop_back {container: crates}`.
static func _move(words: Array) -> Dictionary:
	if words.size() < 4 or String(words[2]) != "to":
		return {}
	var target := String(words[3])
	var container := ""
	var joined := " ".join(words.slice(3))
	var brace := joined.find("{")
	if brace >= 0:
		target = joined.substr(0, brace).strip_edges()
		var open := brace
		var close := joined.find("}")
		if open < 0 or close < open:
			return {}
		var inner := joined.substr(open + 1, close - open - 1).strip_edges()
		var pair := inner.split(":")
		if pair.size() != 2 or String(pair[0]).strip_edges() != "container":
			return {}
		container = String(pair[1]).strip_edges()
	if target == "":
		return {}
	return {"op": "move", "object": String(words[1]), "to": target, "container": container}


## `memory.retrieve abdo tags [tray, store_room]`.
static func _retrieve(words: Array) -> Dictionary:
	if words.size() < 5 or String(words[2]) != "tags":
		return {}
	var joined := " ".join(words.slice(3))
	if not joined.begins_with("[") or not joined.ends_with("]"):
		return {}
	var tags: Array = []
	for tag in joined.substr(1, joined.length() - 2).split(","):
		var clean := String(tag).strip_edges()
		if clean != "":
			tags.append(clean)
	return {"op": "memory.retrieve", "who": String(words[1]), "tags": tags}


## `emit object.moved {obj: obj_tray, to: obj_cupboard}`. The subject is the first
## key the event names, because that is the token the text table is keyed on.
static func _emit(line: String) -> Dictionary:
	var open := line.find("{")
	if open < 0 or not line.ends_with("}"):
		return {}
	var kind := line.substr(5, open - 5).strip_edges()
	if kind == "":
		return {}
	var fields := {}
	for pair in line.substr(open + 1, line.length() - open - 2).split(","):
		var bits := String(pair).split(":")
		if bits.size() != 2:
			return {}
		fields[String(bits[0]).strip_edges()] = String(bits[1]).strip_edges()
	if fields.is_empty():
		return {}
	# The subject token is the first field's value, because that is what the text
	# table is keyed on: `emit object.moved {obj: obj_tray}` renders as obj_tray.
	return {"op": "emit", "type": kind, "fields": fields,
		"subject": String(fields[fields.keys()[0]])}
