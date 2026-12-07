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
	for row in db.records("rule"):
		var id := String(row["id"])
		_rules_own(out, id, GuardParser.parse(String(row["when"]), id)["problems"])
		var block := EffectParser.parse(row["then"], id)
		_rules_own(out, id, block["problems"])
		for effect in block["effects"]:
			if String(effect["op"]) != "emit":
				continue
			var key := "%s:%s" % [effect["type"], effect["subject"]]
			if db.event_text(String(effect["type"]), String(effect["subject"])) == "":
				out.append({"file": "world/event_text.json", "line": 1, "path": key,
					"message": "%s emits %s, and no line renders it" % [id, key]})
	return out


static func _rules_own(out: Array, id: String, problems: Array) -> void:
	for problem in problems:
		out.append({"file": "world/rules.json", "line": 1, "path": id, "message": String(problem)})
