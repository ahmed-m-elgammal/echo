class_name TestHarness
extends RefCounted
## Minimal headless test harness: no plugin, no scene, no frames. A check either
## passes, fails, or is skipped with the reason it cannot run yet, and the skip
## count is printed so a green run never hides work that is not built.

var checks := 0
var failures := 0
var skips := 0
var failures_list: Array = []
var skips_list: Array = []
var suites := 0
var _suite := ""
var _section_checks := 0
var _section_suite := ""


## The shortest skip reason that names what the skip is waiting for. A reason
## like "M2-21" tells a reader nothing about what is missing, so it is a failure
## rather than a skip: ten unreadable skips are ten silent holes.
const MIN_SKIP_REASON := 12


## A section is closed by the next one, and the close is a check: a section that recorded
## nothing is a section whose body never ran, and the run used to stay green over it while
## the only trace was a SCRIPT ERROR line during another suite. A section with no checks is
## now a failure that names it.
func suite(name: String) -> void:
	_close_section()
	suites += 1
	_suite = name
	_section_suite = name
	_section_checks = 0
	print("-- %s" % name)


func close() -> void:
	_close_section()


func _close_section() -> void:
	if _section_suite == "" or _section_checks > 0:
		return
	checks += 1
	failures += 1
	var bad := "section '%s' recorded no checks, so it never ran" % _section_suite
	failures_list.append(bad)
	printerr("   FAIL %s" % bad)
	_section_suite = ""


func expect(condition: bool, label: String) -> void:
	checks += 1
	_section_checks += 1
	if condition:
		print("   ok   %s" % label)
	else:
		failures += 1
		failures_list.append(label)
		printerr("   FAIL %s" % label)


func equal(actual: Variant, wanted: Variant, label: String) -> void:
	checks += 1
	_section_checks += 1
	if _same(actual, wanted):
		print("   ok   %s" % label)
	else:
		failures += 1
		failures_list.append("%s (got %s, wanted %s)" % [label, str(actual), str(wanted)])
		printerr("   FAIL %s: got %s, wanted %s" % [label, str(actual), str(wanted)])


## Not built yet. Never used to paper over a failure: the reason names the task
## that will make it runnable, in enough words that a reader knows what is
## missing without opening tasks.md.
func skip(label: String, reason: String) -> void:
	if reason.strip_edges().length() < MIN_SKIP_REASON:
		checks += 1
		failures += 1
		var bad := "%s: skip reason \"%s\" does not say what it is waiting for" % [label, reason]
		failures_list.append(bad)
		printerr("   FAIL %s" % bad)
		return
	skips += 1
	_section_checks += 1
	skips_list.append({"suite": _suite, "label": label, "reason": reason})
	print("   SKIP %s (%s)" % [label, reason])


## Printed at the end of the run, so a skip is never just a line that scrolled
## past in the middle of two hundred checks.
func skip_report() -> void:
	if skips_list.is_empty():
		print("")
		print("-- skips: none")
		return
	print("")
	print("-- skips: %d, each naming what it waits for" % skips_list.size())
	for row in skips_list:
		print("   %s | %s | waiting for: %s" % [row["suite"], row["label"], row["reason"]])


func _same(a: Variant, b: Variant) -> bool:
	if typeof(a) == TYPE_INT and typeof(b) == TYPE_FLOAT:
		return float(a) == b
	if typeof(a) == TYPE_FLOAT and typeof(b) == TYPE_INT:
		return a == float(b)
	return a == b

## Every suite that builds a world goes through here. A config that cannot construct
## otherwise returns empty results, and each check then compares an empty thing against
## an empty expectation and passes without doing any work; the review suites had a test
## that died on its first index into a refused world and was counted as green.
func sim(episode: StringName, seed: int, config: Dictionary) -> EchoSim:
	var made := EchoSim.create(episode, seed, config)
	expect(String(made.q_episode()["status"]) == "running",
		"the world under test constructed (seed %d)" % seed)
	expect(not made.snapshot().is_empty(), "and it has state to snapshot")
	return made
