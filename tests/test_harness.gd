class_name TestHarness
extends RefCounted
## Minimal headless test harness: no plugin, no scene, no frames. A check either
## passes, fails, or is skipped with the reason it cannot run yet, and the skip
## count is printed so a green run never hides work that is not built.

var checks := 0
var failures := 0
var skips := 0
var failures_list: Array = []


func suite(name: String) -> void:
	print("-- %s" % name)


func expect(condition: bool, label: String) -> void:
	checks += 1
	if condition:
		print("   ok   %s" % label)
	else:
		failures += 1
		failures_list.append(label)
		printerr("   FAIL %s" % label)


func equal(actual: Variant, wanted: Variant, label: String) -> void:
	checks += 1
	if _same(actual, wanted):
		print("   ok   %s" % label)
	else:
		failures += 1
		failures_list.append("%s (got %s, wanted %s)" % [label, str(actual), str(wanted)])
		printerr("   FAIL %s: got %s, wanted %s" % [label, str(actual), str(wanted)])


## Not built yet. Never used to paper over a failure: the reason names the task
## that will make it runnable.
func skip(label: String, reason: String) -> void:
	skips += 1
	print("   SKIP %s (%s)" % [label, reason])


func _same(a: Variant, b: Variant) -> bool:
	if typeof(a) == TYPE_INT and typeof(b) == TYPE_FLOAT:
		return float(a) == b
	if typeof(a) == TYPE_FLOAT and typeof(b) == TYPE_INT:
		return a == float(b)
	return a == b
