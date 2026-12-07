extends RefCounted
## The inspection panel: a read-only view of one resident.
##
## The panel is the first screen that shows a resident's beliefs beside the world's
## record, so the two things this suite guards are the ones that would make it a lie:
## a belief rendered as if it were the truth, and a blank where the state had nothing
## to say. Both are asserted against a live simulation rather than a fixture, because
## the panel's whole claim is that it reads the simulation and not a copy.

const ContentFilesScript := preload("res://scripts/content_files.gd")
const ModelScript := preload("res://scripts/inspection/inspection_panel_model.gd")

const EPISODE := "the_missing_letter"
const SEED := 4242


func run(h: TestHarness) -> void:
	var files := ContentFilesScript.read_all()
	if not files.has("schema/echo.schema.json"):
		h.skip("the inspection panel reads a live simulation",
			"data/ has no schema to build a world from, so the panel has nothing to read")
		return
	var config := {"content": files, "schema": String(files["schema/echo.schema.json"])}
	var sim := h.sim(StringName(EPISODE), SEED, config)
	var model: RefCounted = ModelScript.new()
	_a_false_belief_is_shown_as_a_belief(h, sim, model)
	_no_events_says_so(h, sim, model)
	_truth_is_read_live(h, sim, model)
	_nothing_is_written(h, sim, model)
	_edges(h, sim, model)
	_events_render_their_line(h, config, model)


## The resident whose belief the simulation itself marks as distorted: the panel must
## show the resident's value, in the belief section, marked as the resident's.
func _a_false_belief_is_shown_as_a_belief(h: TestHarness, sim: EchoSim, model: RefCounted) -> void:
	h.suite("inspection panel: a false belief is shown as a belief")
	var ids: Array = model.resident_ids(sim)
	h.expect(not ids.is_empty(), "the world names residents for the panel to list")
	var resident := ""
	var fact := ""
	var held_value: Variant = null
	for candidate in ids:
		for belief in sim.q_beliefs(String(candidate)):
			if bool(belief.get("distorted", false)):
				resident = String(candidate)
				fact = String(belief.get("fact", ""))
				held_value = belief.get("value", null)
				break
		if fact != "":
			break
	h.expect(fact != "", "the cast holds a belief the simulation marks distorted, so there is a false belief to show")
	if fact == "":
		return
	var view: Dictionary = model.view(sim, resident)
	h.expect(bool(view["ok"]), "the panel builds a view for %s" % resident)
	var beliefs := _section(view, "beliefs")
	h.expect(not beliefs.is_empty(), "the panel has a belief section")
	var row := _row_for(beliefs, fact)
	h.expect(not row.is_empty(), "the false belief about %s is on the panel" % fact)
	h.equal(String(row.get("value", "")), _word(held_value), "the panel shows the resident's value, not a default")
	h.expect(String(row.get("note", "")).contains("distorted"),
		"and says the simulation marks it as not what happened")
	var truth_row := _row_in_truth(view, fact)
	h.expect(truth_row.is_empty(), "the same fact does not appear in a truth section, where it would read as the world's record")
	var gaps: Array = view["gaps"]
	var gap_about_facts := false
	for gap in gaps:
		if String(gap["what"]).contains("fact"):
			gap_about_facts = String(gap["why"]).contains("authored content")
	h.expect(gap_about_facts, "the panel says out loud that a fact's canonical value is not in the live state")


## A resident nothing has touched yet: the panel must say so rather than draw an
## empty table, which reads as "no events worth showing" instead of "none happened".
func _no_events_says_so(h: TestHarness, sim: EchoSim, model: RefCounted) -> void:
	h.suite("inspection panel: a resident with no events")
	var quiet := ""
	for resident_id in model.resident_ids(sim):
		if sim.q_events({"actor": String(resident_id)}).is_empty():
			quiet = String(resident_id)
			break
	if quiet == "":
		h.skip("the panel says a resident has no events rather than drawing empty rows",
			"every resident has an event at this seed, so the empty case cannot be shown here")
		return
	var view: Dictionary = model.view(sim, quiet)
	var events := _section(view, "events")
	h.expect(not events.is_empty(), "the events section exists for %s" % quiet)
	h.expect((events.get("rows", []) as Array).is_empty(), "it holds no rows")
	h.expect(String(events.get("empty_note", "")).contains("no event has touched"),
		"and says no event has touched this resident yet")


## The panel reads the simulation, not a copy of it: the location it shows is the
## location the world holds at the moment it is asked.
func _truth_is_read_live(h: TestHarness, sim: EchoSim, model: RefCounted) -> void:
	h.suite("inspection panel: truth comes from the live state")
	var resident := String(model.resident_ids(sim)[0])
	var space := String(sim.world().residents[resident].get("space", ""))
	var row := _row_for(_section(model.view(sim, resident), "location"), "space")
	h.equal(String(row.get("value", "")), space, "the space on the panel is the space in the world")
	h.expect(not row.is_empty() and String(row.get("note", "")) == "",
		"a space the world holds is shown plainly, with no invented qualifier")


func _nothing_is_written(h: TestHarness, sim: EchoSim, model: RefCounted) -> void:
	h.suite("inspection panel: reading changes nothing")
	var before := sim.digest()
	var ids: Array = model.resident_ids(sim)
	for resident_id in ids:
		model.view(sim, String(resident_id))
	h.equal(sim.digest(), before, "the digest is identical after the panel read every resident")


func _edges(h: TestHarness, sim: EchoSim, model: RefCounted) -> void:
	h.suite("inspection panel: the cases with nothing to show")
	var unknown: Dictionary = model.view(sim, "nobody_here")
	h.expect(not bool(unknown["ok"]), "an unknown resident is refused rather than drawn empty")
	h.expect(String(unknown.get("reason", "")).contains("no resident"),
		"and the reason names the resident the world does not have")
	var none: Dictionary = model.view(null, "mariam")
	h.expect(not bool(none["ok"]), "no simulation is refused rather than drawn empty")
	h.expect(model.resident_ids(null).is_empty(), "and it lists no residents")


## The other half of the events section: a resident something did happen to gets the
## line the event renders as, and no more rows than the panel promises.
func _events_render_their_line(h: TestHarness, config: Dictionary, model: RefCounted) -> void:
	h.suite("inspection panel: an event shows the line it renders as")
	var day := h.sim(StringName(EPISODE), SEED, config)
	day.advance_to(21600)
	var resident := ""
	var records: Array = []
	for candidate in model.resident_ids(day):
		records = day.q_events({"actor": String(candidate)})
		if not records.is_empty():
			resident = String(candidate)
			break
	if resident == "":
		h.skip("the panel shows an event's own line",
			"no resident has an event six hours in at this seed, so there is no line to check")
		return
	var view: Dictionary = model.view(day, resident)
	var events := _section(view, "events")
	var rows: Array = events.get("rows", [])
	h.expect(not rows.is_empty(), "%s has events and the panel shows them" % resident)
	h.expect(rows.size() <= 5, "the panel shows at most the last five")
	var last: Dictionary = records[records.size() - 1]
	var shown: Dictionary = rows[rows.size() - 1]
	h.equal(String(shown["value"]), String(last.get("text", "")),
		"the newest row is the event's own text, not a paraphrase")
	h.equal(String(shown["note"]), String(last.get("type", "")), "and the row names the event's type")
	h.equal(String(shown["label"]), "t=%d" % int(last.get("t", 0)), "and the second it happened")
	# The query the panel reads through, against the same log: an actor filter must
	# return exactly that actor's records, including when the log also holds events
	# with no actor at all (beats and boundaries), which is the case that used to
	# raise inside the filter instead of answering.
	var every: Array = day.q_events({})
	var actorless := 0
	for record in every:
		if record.get("actor", null) == null:
			actorless += 1
	var wanted := 0
	for record in every:
		var actor: Variant = record.get("actor", null)
		if actor != null and String(actor) == resident:
			wanted += 1
	h.expect(actorless > 0, "the log holds events with no actor, so the filter is being asked the hard case")
	h.equal(records.size(), wanted, "an actor filter returns exactly that actor's events")
	h.expect(records.size() > 0 and records.size() < every.size(), "and it is a filter, not the whole log")


func _section(view: Dictionary, id: String) -> Dictionary:
	for section in view.get("sections", []):
		if String(section.get("id", "")) == id:
			return section
	return {}


## Every section that claims to be the world's own record, so a fact can be hunted
## across all of them rather than in the one the test happened to name.
func _row_in_truth(view: Dictionary, label: String) -> Dictionary:
	for section in view.get("sections", []):
		if String(section["kind"]) != "truth":
			continue
		var found := _row_for(section, label)
		if not found.is_empty():
			return found
	return {}


func _row_for(section: Dictionary, label: String) -> Dictionary:
	for row in section.get("rows", []):
		if String(row["label"]) == label:
			return row
	return {}


func _word(value: Variant) -> String:
	if typeof(value) == TYPE_BOOL:
		return "true" if value else "false"
	return str(value)
