class_name RuleEngine
extends RefCounted
## The rules as the engine holds them, and the one thing that stops a rule firing again
## while its guard keeps holding: a fired set keyed by rule and tick.
##
## The alternative answer is that the content is authored so every guard self-disables
## once its effect has run, and most of them are: a rule that sets a flag makes its own
## guard false. But that is a property of today's content, not of the engine, and a check
## that measures it is a green tick over whatever the author happened to write. A rule
## that emits on a condition which persists would fire on every tick, and nothing in the
## engine would say so. So the engine carries the guarantee itself: at most once per rule
## per tick, and a tick that has fired cannot fire again until it is cleared, which is a
## thing a caller does on purpose.
##
## The order is authored priority, descending, then id. Never queue insertion order: two
## rules in one tick resolve the way the meeting depends on (the loss becoming public at
## 950 before the break that reads the flag at 900), whatever order they arrived in.

const VERSION := "v1"

var _rules: Array = []
var _by_id: Dictionary = {}
var _fired: Dictionary = {}
## The guard's answer at the tick each rule was last asked. It is state, not a
## convenience: without it every tick is an opportunity and the authored p means nothing.
var _last_guard: Dictionary = {}
## Rules this engine could not read. A rule that is not in the engine is a rule that
## cannot fire, so the count is said out loud rather than left to arithmetic.
var _problems: Array = []


## Rows in, ordered rules out. A rule keeps its own parsed terms and effects; the
## evaluator and the applier are separate because they are the parts that change when the
## language grows.
func load_rules(rows: Array) -> void:
	_rules = []
	_by_id = {}
	_problems = []
	for row in rows:
		var id := String(row["id"])
		var terms := GuardParser.parse(String(row["when"]), id)
		var block := EffectParser.parse(row["then"], id)
		if not terms["problems"].is_empty() or not block["problems"].is_empty():
			_problems.append("%s: the engine cannot read it, so it is not in this engine" % id)
			continue
		if not row.has("p_permille"):
			_problems.append("%s: no p_permille, so no one can say how often it fires" % id)
			continue
		var rule := {
			"id": id,
			"priority": int(row.get("priority", 0)),
			"seed": bool(row.get("episode_seed", false)),
			"p_permille": int(row["p_permille"]),
			"terms": terms["terms"],
			"effects": block["effects"],
			"beat_ref": String(row.get("beat_ref", "")),
			"mechanism": "%s@%s" % [id, VERSION],
		}
		_rules.append(rule)
		_by_id[id] = rule
	_rules.sort_custom(_before)


## Higher priority first, and the id breaks a tie, so two rules in one band still have one
## order on every machine.
static func _before(a: Dictionary, b: Dictionary) -> bool:
	if int(a["priority"]) != int(b["priority"]):
		return int(a["priority"]) > int(b["priority"])
	return String(a["id"]) < String(b["id"])


func ordered() -> Array:
	return _rules


func size() -> int:
	return _rules.size()


func rule(id: String) -> Dictionary:
	return _by_id.get(id, {})


## The rules the pre-clock pass may evaluate: the ones that fire before the day, and only
## those, however their guards read.
func seeded() -> Array:
	var out: Array = []
	for row in _rules:
		if bool(row["seed"]):
			out.append(row)
	return out


## Whether the rule may fire at this tick. False means it already fired here, which is
## the engine's own answer rather than the content's.
func may_fire(id: String, t: int) -> bool:
	return not _fired.has("%s:%d" % [id, t])


func mark_fired(id: String, t: int) -> void:
	_fired["%s:%d" % [id, t]] = true


## A caller clearing a tick is a caller saying the world moved underneath the rule. It is
## not something the settle pass does on its own, and it exists so the guarantee is stated
## with its one exception rather than implied.
func clear_tick(t: int) -> void:
	for key in _fired.keys():
		if String(key).ends_with(":%d" % t):
			_fired.erase(key)


func fired_count() -> int:
	return _fired.size()


## Rules this engine could not read, each naming itself. Empty is the only good answer.
func problems() -> Array:
	return _problems


## The chance a rule gets at this tick, given what its guard answered. Returns
## {"opportunity": bool, "fire": bool, "problem": String}.
##
## An opportunity is the guard's rising edge: false at the tick before and true now, with
## the first tick counting as a rising edge. That is what makes the authored p a rate
## rather than decoration, because asked once per tick a p 400 rule reaches certainty
## within minutes. One draw per opportunity, from the rule's own stream, so retuning one
## rule's p shifts no other rule's draws and none of its own later ones: the number of
## draws a rule takes does not depend on p. A p of 1000 does not draw at all, and a p of 0
## is a rule switched off, which also takes no draw so switching it off cannot shift
## anyone else's.
func chance(id: String, guard_now: bool, rng: SimRng) -> Dictionary:
	var was := bool(_last_guard.get(id, false))
	_last_guard[id] = guard_now
	if not guard_now or was:
		return {"opportunity": false, "fire": false, "problem": ""}
	var row: Dictionary = _by_id.get(id, {})
	if row.is_empty():
		return {"opportunity": true, "fire": false,
			"problem": "chance: no rule '%s' in this engine" % id}
	var p := int(row["p_permille"])
	if p >= 1000:
		return {"opportunity": true, "fire": true, "problem": ""}
	if p <= 0:
		return {"opportunity": true, "fire": false, "problem": ""}
	if rng == null:
		return {"opportunity": true, "fire": false,
			"problem": "chance: '%s' has to draw and no stream was handed to it" % id}
	return {"opportunity": true, "fire": rng.draw("rule:" + id, 1000) < p, "problem": ""}


## The engine's state for the snapshot: the fired set and the guard's last answer per
## rule. A restore that forgets the second hands a rule an opportunity it has already had,
## and the day then differs from the day that was saved by one draw.
func to_dict() -> Dictionary:
	return {"version": VERSION, "fired": _fired.duplicate(), "last_guard": _last_guard.duplicate()}


## Returns "" when the save was read, or a problem naming what it could not read. A save
## without a key this engine needs is refused rather than filled in: a default here is a
## day that silently starts with a different history.
func from_dict(data: Dictionary) -> String:
	if String(data.get("version", "")) != VERSION:
		return "rules: snapshot version '%s' is not this engine's '%s'" % [
			str(data.get("version", "missing")), VERSION]
	for key in ["fired", "last_guard"]:
		if not data.has(key):
			return "rules: snapshot has no '%s', so the engine cannot be restored from it" % key
	_fired = (data["fired"] as Dictionary).duplicate()
	_last_guard = (data["last_guard"] as Dictionary).duplicate()
	return ""
