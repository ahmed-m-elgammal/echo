extends RefCounted
## Reachability, measured rather than scanned. A producer scan says a guard's terms could
## be true; only a run says the rule fires. A rule that never fires in the reference day
## is a rule the day does not have. Six guard terms with no producer had been read as
## having switched off the back half of the day, and the first run showed the truer thing:
## no rule fires at all, because nothing evaluates a when yet.
##
## A rule that legitimately waits goes in CONDITIONAL with the condition named, and an
## entry that fires anyway fails the run, so the list cannot quietly grow in either
## direction.
##
## WHAT THIS SUITE CANNOT SEE YET: while nothing evaluates a rule it skips, so it covers
## nothing at all. data/validate_guards.py is what covers the content's guards today, and
## the entry that was dropped from the list below was dropped on that validator's evidence
## rather than on a run. A check waiting for the engine is not yet a check.

const CONDITIONAL := {
	# Nothing here today. An entry is a rule the reference day cannot reach, with the
	# condition named; the stale check fails when one becomes reachable, so this list
	# emptying is the goal, not a tidy-up.
}

var _config: Dictionary = {}


func run(h: TestHarness) -> void:
	var files := preload("res://scripts/content_files.gd").read_all()
	_config = {"content": files, "schema": String(files["schema/echo.schema.json"])}
	h.suite("reachability: every rule the day has, fires in the reference day")
	var rules: Array = JSON.parse_string(String(files["world/rules.json"]))["payload"]
	var sim := h.sim(&"the_missing_letter", 20261207, _config)
	sim.advance_to(50400)
	var fired := _fired(sim, rules)
	var dead: Array = []
	var stale: Array = []
	for row in rules:
		var id := String(row["id"])
		if fired.has(id):
			if CONDITIONAL.has(id):
				stale.append(id)
			continue
		if not CONDITIONAL.has(id):
			dead.append(id)
	print("reachability: %d of %d rules fired in the reference day" % [fired.size(), rules.size()])
	if fired.is_empty():
		# Loud on purpose: the count comes from the data, so it cannot go stale, and a zero
		# that passes would be worse than a zero that skips. The skip disappears by itself
		# the moment any rule fires, because this branch stops being taken.
		h.expect(rules.size() > 0, "the data holds rules, so 'zero fired' means the engine is absent")
		h.skip("reachability: 0 of %d rules fired in the reference day" % rules.size(),
			"nothing evaluates a rule's when and applies its then yet, so reachability cannot be measured: unskip in the commit that lands the rule engine")
		return
	h.expect(dead.is_empty(), "%d rule(s) never fired and are not listed conditional: %s"
		% [dead.size(), ", ".join(dead)])
	h.expect(stale.is_empty(), "%d conditional rule(s) did fire, so the entry is stale: %s"
		% [stale.size(), ", ".join(stale)])


## A rule's event names the rule in its mechanism, so the log says which rules ran. Reading
## the whole log also counts a rule that fires before the clock starts, which the seed does.
func _fired(sim: EchoSim, rules: Array) -> Dictionary:
	var ids := {}
	for row in rules:
		ids[String(row["id"])] = true
	var out := {}
	for event in sim.q_events({}):
		var who := String(event.get("mechanism", "")).get_slice("@", 0)
		if ids.has(who):
			out[who] = true
	return out
