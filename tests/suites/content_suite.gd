extends RefCounted
## The content loader: the real data loads, and every way it can be wrong is
## refused with the file and the line rather than with a default.
##
## The negative cases print engine errors on purpose (push_error is how a
## refusal reaches the log), so stderr noise here is expected.

const ContentFilesScript := preload("res://scripts/content_files.gd")
const SchemaCheckScript := preload("res://sim/content/schema_check.gd")

var _base: Dictionary = {}
var _schema: String = ""


func run(h: TestHarness) -> void:
	_base = ContentFilesScript.read_all()
	_schema = String(_base["schema/echo.schema.json"])
	h.suite("content: the real data loads")
	var db := ContentDb.new()
	var result := db.load_from(_base, _schema)
	h.expect(bool(result["ok"]), "data/ validates against the schema")
	if not result["ok"]:
		for issue in result["errors"]:
			printerr("      " + db.format_issue(issue))
	h.equal(db.records("resident").size(), _authored("world/residents.json"), "every resident loads")
	h.equal(db.records("location").size(), _authored("world/locations.json"), "every location loads")
	h.equal(db.records("object").size(), _authored("world/objects.json"), "every object loads")
	h.equal(db.records("fact").size(), _authored("world/facts.json"), "every fact loads")
	h.equal(db.records("rule").size(), _authored("world/rules.json"), "every rule loads")
	h.equal(db.records("schedule").size(), _authored("world/schedules.json"), "every schedule loads")
	h.equal(db.records("relationship").size(), 42, "forty-two directed pairs")
	h.equal(db.episode_id(), "the_missing_letter", "the episode is the one authored")
	h.equal(db.clock_end_t(), 840 * 60, "a fourteen-hour day is 50400 integer seconds")
	h.equal(db.tuning_int("tick_budget"), 500, "tuning: tick budget")
	h.equal(db.tuning_int("settle_iteration_cap"), 32, "tuning: settle cap")
	h.equal(db.minutes_to_ticks(161), 9660, "content minutes compile to ticks")
	h.expect(not db.by_id("resident", "mariam").is_empty(), "a record is reachable by id")
	h.expect(db.by_id("resident", "nobody").is_empty(), "an unknown id resolves to nothing")
	h.expect(db.notices().is_empty(), "no notice: every content file has a schema definition")
	h.expect(db.event_text("expectation_failed", "letter_arrives") != "", "the event text lint found a template")
	_references(h)
	_beat_refs(h)

	h.suite("content: a bad value names the file and the line")
	var broken := _variant("world/residents.json", "\"age\": 41,", "\"age\": \"41\",")
	var db2 := ContentDb.new()
	var bad := db2.load_from(broken, _schema)
	h.expect(not bool(bad["ok"]), "a string where the schema wants an integer is refused")
	var issue := _first_issue(bad["errors"], "world/residents.json")
	h.equal(String(issue["file"]), "world/residents.json", "the issue names the file")
	h.equal(int(issue["line"]), _line_of(String(broken["world/residents.json"]), "\"age\": \"41\""), "the issue names the line")
	h.equal(db2.records("resident").size(), 0, "a refused database hands out no content")

	h.suite("content: the other ways a record is wrong")
	h.expect(not _loads(_variant("world/traits.json", "\"readable_in_play\"", "\"readable_in_play_typo\"")), "a field the schema does not allow is refused")
	h.expect(not _loads(_variant("world/traits.json", "\"id\": \"proud\"", "\"id\": \"Proud\"")), "an id that breaks the pattern is refused")
	h.expect(not _loads(_variant("world/needs.json", "\"kind\": \"clock\"", "\"kind\": \"sometimes\"")), "a value outside an enum is refused")
	h.expect(not _loads(_variant("world/needs.json", "", "")), "a missing file is refused")
	h.expect(not _loads(_variant("world/traits.json", "{", "{,", false)), "invalid JSON is refused with its line")
	var no_tuning := _variant("world/tuning.json", "\"tick_budget\": 500,", "")
	var db3 := ContentDb.new()
	var missing := db3.load_from(no_tuning, _schema)
	h.expect(not bool(missing["ok"]), "a missing tuning value is refused, not defaulted")
	# Every tuning key is required, including the memory block's own numbers: a store
	# that runs on a missing live_cap runs on zero, and zero is a ceiling, not a default.
	var no_cap := _variant("world/tuning.json", "\"live_cap\": 120,", "")
	var db4 := ContentDb.new()
	var no_ceiling := db4.load_from(no_cap, _schema)
	h.expect(not bool(no_ceiling["ok"]), "a missing memory number is refused, not defaulted")
	var cap_issue := _first_issue(no_ceiling["errors"], "world/tuning.json")
	h.equal(String(cap_issue["file"]), "world/tuning.json", "the refusal names the tuning file")
	h.expect(String(cap_issue["path"]).contains("live_cap"), "and the path names the missing key")
	for key in ["decay_interval", "decay_shift_milli", "event_threshold_milli", "evidence_cap", "cue_confidence_milli"]:
		var trimmed := _variant("world/tuning.json", "\"%s\":" % key, "\"%s_removed\":" % key)
		h.expect(not _loads(trimmed), "a missing belief number (%s) is refused, not defaulted" % key)
	h.expect(not _loads(_variant("world/tuning.json", "\"notability_belief_updated\": 300,", "")), "and a missing belief.updated notability is refused")
	var no_pin := _variant("world/tuning.json", "\"pin_ceiling\": 400,", "")
	h.expect(not _loads(no_pin), "a missing pin ceiling is refused too")
	var no_text := _variant("world/event_text.json", "\"key\": \"letter_arrives\"", "\"key\": \"letter_arrives_typo\"")
	h.expect(not _loads(no_text), "an expectation without an event text is refused")
	var no_belief_text := _variant("world/event_text.json", "\"event\": \"belief.updated\"", "\"event\": \"belief.updated_typo\"")
	var db5 := ContentDb.new()
	var textless := db5.load_from(no_belief_text, _schema)
	h.expect(not bool(textless["ok"]), "an engine-emitted event without a line is refused at load")
	h.expect(str(_first_issue(textless["errors"], "world/event_text.json")["path"]).contains("belief.updated"), "and the refusal names the missing line")

	h.suite("content: the schema checker itself")
	var check := SchemaCheckScript.new(JSON.parse_string(_schema))
	h.equal(check.validate_def("Id", "good_id").size(), 0, "a valid id passes")
	h.equal(check.validate_def("Id", "Bad").size(), 1, "an invalid id fails once")
	h.equal(check.validate_def("scheduleBlock", {}).size(), 6, "six missing required fields are six errors")
	h.expect(check.has_def("plan"), "the schema defines a plan, so plans.json is validated like the rest")
	h.equal(db.records("plan").size(), 14, "fourteen plan templates, validated")


## The engine must refuse what data/validate_data.py refuses: a reference that names
## nothing is a content bug, and a world that starts with one fails later and further
## from the line that made it. One pass over the ids, five references, five refusals.
func _references(h: TestHarness) -> void:
	h.suite("content: every cross-reference the validator resolves, the loader resolves too")
	var cases := [
		["world/schedules.json", "\"space\": \"building_yard\"", "\"space\": \"nowhere\"", "space", "nowhere"],
		["world/schedules.json", "\"resident\": \"mariam\"", "\"resident\": \"nobody\"", "resident", "nobody"],
		["world/goals.json", "\"plan_ref\": \"plan_ask_around\"", "\"plan_ref\": \"plan_nowhere\"", "plan", "plan_nowhere"],
		["world/plans.json", "\"goal\": \"g_mariam_hear_from_tarek\"", "\"goal\": \"g_nowhere\"", "goal", "g_nowhere"],
		["world/objects.json", "\"space\": \"hall_back_room\"", "\"space\": \"nowhere\"", "space", "nowhere"],
		["world/rules.json", "\"beat_ref\": \"b_aftermath\"", "\"beat_ref\": \"b_nowhere\"", "beat", "b_nowhere"],
	]
	for case in cases:
		var broken := _variant(String(case[0]), String(case[1]), String(case[2]))
		var db := ContentDb.new()
		var result := db.load_from(broken, _schema)
		h.expect(not bool(result["ok"]), "a %s reference to nothing is refused" % String(case[3]))
		var named := false
		for issue in result["errors"]:
			if String(issue["message"]).contains(String(case[4])):
				named = true
		h.expect(named, "and the refusal names the missing id")
		h.equal(db.records(String(case[3])).size(), 0, "a refused database hands out no %s content" % String(case[3]))


## The two conditions that ride with beat_ref, in both directions, and the beat nobody
## names: the same three the content validator checks, so one file cannot pass one gate
## and fail the other.
func _beat_refs(h: TestHarness) -> void:
	h.suite("content: a rule names a beat, and the seed exemption is justified")
	var unseeded := _variant("world/rules.json", "\"episode_seed\": true", "\"episode_seed\": false")
	h.expect(not _loads(unseeded), "a rule that fires before the clock starts must be marked")
	var wrongly := _variant("world/rules.json", "\"id\": \"rule_yusra_tray_empty\"",
		"\"id\": \"rule_yusra_tray_empty\", \"episode_seed\": true")
	var db := ContentDb.new()
	var refused := db.load_from(wrongly, _schema)
	h.expect(not bool(refused["ok"]), "and a rule inside the day cannot claim the exemption")
	var named := false
	for issue in refused["errors"]:
		if String(issue["message"]).contains("marked episode_seed"):
			named = true
	h.expect(named, "the refusal says which way round the flag is wrong")
	var unsure := _variant("world/rules.json", "\"episode_seed\": true",
		"\"episode_seed\": true, \"p_permille\": 900")
	var db3 := ContentDb.new()
	var coin := db3.load_from(unsure, _schema)
	h.expect(not bool(coin["ok"]), "a seed rule that is not certain is refused: the pre-clock pass has no stream")
	var inert := _variant("world/rules.json", "\"beat_ref\": \"b_aftermath\"", "\"beat_ref\": \"b_open\"")
	var db2 := ContentDb.new()
	var orphan := db2.load_from(inert, _schema)
	h.expect(not bool(orphan["ok"]), "a beat no rule names is refused")
	var beat_named := false
	for issue in orphan["errors"]:
		if String(issue["message"]).contains("beat 'b_aftermath'"):
			beat_named = true
	h.expect(beat_named, "and the refusal names the beat nothing reacts at")


func _authored(rel: String) -> int:
	var doc: Variant = JSON.parse_string(String(_base.get(rel, "")))
	if not (doc is Dictionary):
		return -1
	return ((doc as Dictionary).get("payload", []) as Array).size()


func _variant(file: String, from: String, to: String, replace: bool = true) -> Dictionary:
	var copy := _base.duplicate()
	if not copy.has(file):
		return copy
	var text := String(copy[file])
	if from == "":
		copy.erase(file)
		return copy
	copy[file] = text.replace(from, to) if replace else to
	return copy


func _loads(source: Dictionary) -> bool:
	var db := ContentDb.new()
	return bool(db.load_from(source, _schema)["ok"])


func _first_issue(issues: Array, file: String) -> Dictionary:
	for issue in issues:
		if String(issue["file"]) == file:
			return issue
	return {}


func _line_of(text: String, needle: String) -> int:
	var at := text.find(needle)
	if at < 0:
		return -1
	return text.substr(0, at).count("\n") + 1
