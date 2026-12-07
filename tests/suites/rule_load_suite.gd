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
	_a_move_to_a_name_nothing_has(h)
	_a_rule_event_has_a_notability(h)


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


## A move whose names do not exist is a rule that cannot fire, refused before the world
## starts. Both answers come from the same function, so the case that must pass is tested
## beside the case that must refuse.
func _a_move_to_a_name_nothing_has(h: TestHarness) -> void:
	h.suite("rule load: a move names an object and a place, or it is refused")
	var names := {"objects": ["obj_letter"], "residents": ["sami"], "spaces": ["hall_store"]}
	var good := {"op": "move", "object": "obj_letter", "to": "sami.inventory", "container": ""}
	h.equal(RuleLoad.move_issues("rule_x", good, names), [], "the move the world can do has no issue")
	var into_space := {"op": "move", "object": "obj_letter", "to": "hall_store", "container": ""}
	h.equal(RuleLoad.move_issues("rule_x", into_space, names), [], "and so does a move into a space")
	var ghost := {"op": "move", "object": "obj_nothing", "to": "sami.inventory", "container": ""}
	h.equal(RuleLoad.move_issues("rule_x", ghost, names).size(), 1, "an object no one has is one issue")
	h.expect(String(RuleLoad.move_issues("rule_x", ghost, names)[0]).contains("obj_nothing"),
		"and the issue names the object")
	var nowhere := {"op": "move", "object": "obj_letter", "to": "nowhere.inventory", "container": ""}
	h.expect(String(RuleLoad.move_issues("rule_x", nowhere, names)[0]).contains("nowhere"),
		"a hand nobody has is refused, naming the hand")
	var unplaced := {"op": "move", "object": "obj_letter", "to": "hall_nowhere", "container": ""}
	h.expect(String(RuleLoad.move_issues("rule_x", unplaced, names)[0]).contains("hall_nowhere"),
		"a place that is neither a hand nor a space is refused, naming the place")


## A rule event's notability is the network's per-type number, and there is no default: a type
## with no node refuses the world rather than carrying a number nobody authored. The miss is
## -1 rather than 0 because a node can mean 0, and a beat's does.
func _a_rule_event_has_a_notability(h: TestHarness) -> void:
	h.suite("rule load: a rule event takes its notability from the network, or the world refuses")
	var config := _config()
	var db := ContentDb.new()
	db.load_from(config["content"], String(config["schema"]))
	h.expect(db.ok(), "the shipped content loads")
	var net: Dictionary = JSON.parse_string(String(config["content"]["episodes/the_missing_letter.event_network.json"]))
	var expected := {}
	for node in net["nodes"]:
		expected[String(node["type"])] = int(node["notability_base"])
	h.equal(db.network().types().size(), expected.size(),
		"the network loaded every node the file has (%d)" % expected.size())
	var wrong: Array = []
	for type in expected.keys():
		if db.network().notability_base(String(type)) != int(expected[type]):
			wrong.append(String(type))
	h.equal(wrong, [], "and every type carries the number the file gives it")
	h.equal(db.network().notability_base("beat.fired"), 0, "a node that means zero answers zero")
	h.equal(db.network().notability_base("object.taken"), int(expected["object.taken"]),
		"a type the rules emit answers its own number")
	h.equal(db.network().notability_base("no.such.type"), -1,
		"and a type with no node answers a value outside the domain, not zero")
	var sim := EchoSim.create(&"the_missing_letter", 20261207, config)
	h.equal(String(sim.q_episode()["status"]), "running",
		"every type the 28 rules emit has a node, so the world starts")
