extends RefCounted
## A rule the engine cannot read, or whose event has no line to render, refuses the
## world at load. Not at fire: a rule that does not fire leaves a diagnostic nobody
## reads, and the day then runs with fewer rules than the data has.

const ContentFilesScript := preload("res://scripts/content_files.gd")

const SEED_RULE := "rule_abdo_moves_tray"


func run(h: TestHarness) -> void:
	_the_shipped_content(h)
	_a_missing_line(h)
	_an_unreadable_guard(h)
	_an_unreadable_op(h)


func _config() -> Dictionary:
	var files := ContentFilesScript.read_all()
	return {"content": files, "schema": String(files["schema/echo.schema.json"])}


func _texts(config: Dictionary) -> Array:
	return JSON.parse_string(String(config["content"]["world/event_text.json"]))["payload"]


func _put_texts(config: Dictionary, rows: Array) -> void:
	var file: Dictionary = JSON.parse_string(String(config["content"]["world/event_text.json"]))
	file["payload"] = rows
	config["content"]["world/event_text.json"] = JSON.stringify(file)


func _the_shipped_content(h: TestHarness) -> void:
	h.suite("rule load: the shipped content has every line its rules emit")
	var sim := EchoSim.create(&"the_missing_letter", 20261207, _config())
	h.equal(String(sim.q_episode()["status"]), "running",
		"a rule whose event has no line would have refused this world")


func _a_missing_line(h: TestHarness) -> void:
	h.suite("rule load: a rule event with no line refuses the world, naming it")
	var config := _config()
	var kept: Array = []
	for row in _texts(config):
		if String(row["event"]) == "object.moved" and String(row["key"]) == "obj_tray":
			continue
		kept.append(row)
	_put_texts(config, kept)
	var sim := EchoSim.create(&"the_missing_letter", 20261207, config)
	h.equal(String(sim.q_episode()["status"]), "refused", "the world does not start")
	var issues: Array = sim.q_episode()["issues"]
	var found := {}
	for issue in issues:
		found[String(issue["path"])] = String(issue["message"])
	h.expect(found.has("object.moved:obj_tray"), "the refusal names the line that is missing")
	h.expect(String(found.get("object.moved:obj_tray", "")).contains(SEED_RULE),
		"and the rule that would have emitted it")


func _an_unreadable_guard(h: TestHarness) -> void:
	h.suite("rule load: a guard the parser cannot read refuses the world, naming the token")
	var config := _config()
	config["content"]["world/rules.json"] = String(config["content"]["world/rules.json"]).replace(
		"t >= 161 and not state.episode.rasha_awake", "t >= 161 and rasha.glances at obj_letter")
	var sim := EchoSim.create(&"the_missing_letter", 20261207, config)
	h.equal(String(sim.q_episode()["status"]), "refused", "the world does not start")
	var issues: Array = sim.q_episode()["issues"]
	var text := JSON.stringify(issues)
	h.expect(text.contains("rule_rasha_is_awake"), "the refusal names the rule")
	h.expect(text.contains("glances"), "and the token it could not read")


func _an_unreadable_op(h: TestHarness) -> void:
	h.suite("rule load: a then line the parser cannot read refuses the world")
	var config := _config()
	config["content"]["world/rules.json"] = String(config["content"]["world/rules.json"]).replace(
		"state.episode.rasha_awake = true", "state.episode.rasha_awake = maybe")
	var sim := EchoSim.create(&"the_missing_letter", 20261207, config)
	h.equal(String(sim.q_episode()["status"]), "refused", "the world does not start")
	h.expect(JSON.stringify(sim.q_episode()["issues"]).contains("rasha_awake"),
		"and the refusal names the line")
