extends SceneTree
const ContentFilesScript := preload("res://scripts/content_files.gd")
## A run-local diagnostic, not a census: it runs whole days and counts what the rules did.
## It is not part of the gate and nothing asserts on its output; the census that refuses to
## report a fire count while a problem stands is a later, stricter thing.

const EPISODE := &"the_missing_letter"
const SEEDS := 10


func _init() -> void:
	var fired_total := 0
	var events_total := 0
	var fired_by_rule := {}
	var refused_by_op := {}
	var refused_by_rule := {}
	var ticks_total := 0
	var short_days := 0
	var refused_total := 0
	var problems := {}
	var pre_fired := {}
	var pre_refused := {}
	var pre_ran := 0
	for i in SEEDS:
		var seed_value := 1000 + i
		var files := ContentFilesScript.read_all()
		var cfg := {"content": files, "schema": String(files["schema/echo.schema.json"])}
		var sim = load("res://sim/echo_sim.gd").create(EPISODE, seed_value, cfg)
		var result: Dictionary = sim.advance_to(86400)
		var tray: Dictionary = sim.world().objects.get("obj_tray", {})
		print("  tray after the pre-clock pass: space=", tray.get("space", ""), " container=", tray.get("container", ""), " holder=", tray.get("holder", ""))
		ticks_total += int((sim._rule_day.report() as Dictionary)["steps"])
		if int(sim._clock.next_due()) != -1 or int(sim._clock.now()) != int(sim.q_episode()["clock_end_t"]):
			short_days += 1
		events_total += (result["events"] as Array).size()
		var report: Dictionary = sim._rule_day.report()
		var pre: Dictionary = report.get("pre_clock", {})
		if bool(pre.get("ran", false)):
			pre_ran += 1
		for entry in pre.get("refused", []):
			var pre_pair := "%s -> %s" % [String((entry as Dictionary)["rule"]),
				String((entry as Dictionary)["op"])]
			pre_refused[pre_pair] = int(pre_refused.get(pre_pair, 0)) + 1
		for rule_id in pre.get("fired", []):
			pre_fired[String(rule_id)] = int(pre_fired.get(String(rule_id), 0)) + 1
		fired_total += (report["fired"] as Array).size()
		for rule_id in report["fired"]:
			fired_by_rule[String(rule_id)] = int(fired_by_rule.get(String(rule_id), 0)) + 1
		for entry in report["refused"]:
			var op := String((entry as Dictionary)["op"])
			refused_by_op[op] = int(refused_by_op.get(op, 0)) + 1
			var pair := "%s -> %s" % [String((entry as Dictionary)["rule"]), op]
			refused_by_rule[pair] = int(refused_by_rule.get(pair, 0)) + 1
			refused_total += 1
		# The pre-clock pass is not a tick, so its refusals are not in the tick report; a day
		# whose seed refused is still a day that ran without its first link, and the counts
		# below are useless if it disappears here.
		var pre_clock: Dictionary = report["pre_clock"]
		for entry in (pre_clock.get("refused", []) as Array):
			print("  pre-clock refusal: ", String((entry as Dictionary)["problem"]))
			var op := String((entry as Dictionary)["op"])
			refused_by_op[op] = int(refused_by_op.get(op, 0)) + 1
			var pair := "%s -> %s (pre-clock)" % [String((entry as Dictionary)["rule"]), op]
			refused_by_rule[pair] = int(refused_by_rule.get(pair, 0)) + 1
			refused_total += 1
		for line in sim._rule_day.problems():
			problems[String(line)] = true
	print("seeds: %d, day length: 86400 s" % SEEDS)
	print("events committed: %d (%.1f per day)" % [events_total, float(events_total) / float(SEEDS)])
	print("day rule fires: %d (%.1f per day), over %d distinct rules" % [fired_total, float(fired_total) / float(SEEDS), fired_by_rule.size()])
	print("day refusals: %d, by op: %s" % [refused_total, refused_by_op])
	print("queue items processed: %d (%.1f per day); days that did not drain: %d" % [ticks_total, float(ticks_total) / float(SEEDS), short_days])
	print("problems: %d %s" % [problems.size(), problems.keys()])
	# The pre-clock pass runs before the day and its rules are not in the day's fired or
	# refused lists, so a census that reads only those two lines reports a day whose first
	# link never happened as a day that had nothing to say about it.
	print("pre-clock: ran %d/%d days; fired %d, refused %d" % [pre_ran, SEEDS,
		pre_fired.size(), pre_refused.size()])
	for pair in pre_refused.keys():
		print("  pre-clock %s refused %d/%d days" % [pair, int(pre_refused[pair]), SEEDS])
	for rule_id in pre_fired.keys():
		print("  pre-clock %s fired %d/%d days" % [rule_id, int(pre_fired[rule_id]), SEEDS])
	# Two lists under one heading read as one list: the refusers used to print under
	# "rules that fired", which is the wrong number to be wrong about in a census.
	print("rules refused: %d" % refused_by_rule.size())
	var refusers: Array = refused_by_rule.keys()
	refusers.sort()
	for pair in refusers:
		print("  %s refused %d/%d days" % [pair, int(refused_by_rule[pair]), SEEDS])
	print("rules that fired: %d" % fired_by_rule.size())
	var top: Array = fired_by_rule.keys()
	top.sort()
	for rule_id in top:
		print("  %s fired %d/%d days" % [rule_id, int(fired_by_rule[rule_id]), SEEDS])
	quit()
