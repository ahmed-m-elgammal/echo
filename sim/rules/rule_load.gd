class_name RuleLoad
extends RefCounted
## What the world must refuse before it starts, about its rules. The engine refuses
## what the validator refuses, at load rather than at fire: a rule whose guard or then
## block cannot be read, or whose emitted event has no line to render it, would
## otherwise not fire and leave a diagnostic nobody reads. A world with fewer rules
## than the data has is a world that did not happen.
##
## Issues come back in the loader's own shape ({file, line, path, message}) so the
## refusal reads like every other content refusal and names the rule, the token and
## the missing line.


static func issues(db: ContentDb) -> Array:
	var out: Array = []
	var vocabulary := _vocabulary(db)
	for row in db.records("rule"):
		var id := String(row["id"])
		_rules_own(out, id, GuardParser.parse(String(row["when"]), id, vocabulary)["problems"])
		var block := EffectParser.parse(row["then"], id)
		_rules_own(out, id, block["problems"])
		for effect in block["effects"]:
			if String(effect["op"]) == "move":
				var names := {"objects": db.ids("object"), "residents": db.ids("resident"),
					"spaces": db.ids("space")}
				_rules_own(out, id, move_issues(id, effect, names))
			if String(effect["op"]) != "emit":
				continue
			var type := String(effect["type"])
			if db.network().notability_base(type) < 0:
				out.append({"file": "world/rules.json", "line": 1, "path": id,
					"message": "%s emits %s, and the event network has no node for that type, so the event has no notability" % [id, type]})
			var key := "%s:%s" % [effect["type"], effect["subject"]]
			if db.event_text(String(effect["type"]), String(effect["subject"])) == "":
				out.append({"file": "world/event_text.json", "line": 1, "path": key,
					"message": "%s emits %s, and no line renders it" % [id, key]})
	return out


static func _rules_own(out: Array, id: String, problems: Array) -> void:
	for problem in problems:
		out.append({"file": "world/rules.json", "line": 1, "path": id, "message": String(problem)})


## The two closed lists a guard's names have to come from. The parser refuses a name
## outside them, so a has_trait naming a modifier, or a modifier naming a trait id, is
## refused at load rather than evaluated as a term that can never be true.
static func _vocabulary(db: ContentDb) -> Dictionary:
	var traits: Array = []
	var modifiers: Array = []
	for row in db.records("trait"):
		traits.append(String(row["id"]))
		for name in (row.get("modifiers", {}) as Dictionary).keys():
			if not modifiers.has(String(name)):
				modifiers.append(String(name))
	return {"traits": traits, "modifiers": modifiers}


## The names a move writes have to exist in the world the content declares, or the rule
## cannot fire for the reason the Hoda flag rule could not: nothing can make it true. The
## applier refuses an unknown name at fire, which is a dead rule with a good excuse; this
## refuses it before the world starts. Takes the three name lists rather than the database
## so both answers can be tested without building a world.
static func move_issues(rule_id: String, effect: Dictionary, names: Dictionary) -> Array:
	var out: Array = []
	var object_id := String(effect.get("object", ""))
	if not (names.get("objects", []) as Array).has(object_id):
		out.append("%s moves '%s', and no object has that id" % [rule_id, object_id])
	var to := String(effect.get("to", ""))
	if to.ends_with(".inventory"):
		var who := to.substr(0, to.length() - ".inventory".length())
		if not (names.get("residents", []) as Array).has(who):
			out.append("%s moves an object to '%s', and no resident has that id" % [rule_id, to])
	elif not (names.get("spaces", []) as Array).has(to):
		out.append("%s moves an object to '%s', which is neither a resident's inventory nor a space" % [rule_id, to])
	return out
