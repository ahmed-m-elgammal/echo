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


## Rows in, ordered rules out. A rule keeps its own parsed terms and effects; the
## evaluator and the applier are separate because they are the parts that change when the
## language grows.
func load_rules(rows: Array) -> void:
	_rules = []
	_by_id = {}
	for row in rows:
		var id := String(row["id"])
		var terms := GuardParser.parse(String(row["when"]), id)
		var block := EffectParser.parse(row["then"], id)
		if not terms["problems"].is_empty() or not block["problems"].is_empty():
			continue
		var rule := {
			"id": id,
			"priority": int(row.get("priority", 0)),
			"seed": bool(row.get("episode_seed", false)),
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
