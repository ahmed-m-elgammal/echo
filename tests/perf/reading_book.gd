class_name ReadingBook
extends RefCounted
## The recorded readings behind the performance gate: what each machine has measured,
## what the gate makes of this run, and the file they live in.
##
## Two readings per machine per metric, because a ceiling and a drift check ask
## different questions. `best` is what that machine does on a good day, and the drift
## check compares this run against it: has this box got slower than it usually is.
## `worst` is what it does on a bad day, and the ceiling check compares the ceiling
## against the slowest worst across all machines: can this ceiling still catch a bad day
## on the worst machine we run on. Comparing a ceiling against a best is what made a
## ceiling look 6.1 times loose the night the CI runner got faster, which was not
## looseness.
##
## A reading only ever improves `best` and only ever moves `worst`, so neither a good day
## nor a bad one can rewrite the other. A machine with no reading records its first run as
## both and says so, so a new box cannot inherit a baseline it never earned.
##
## CI discards the checkout, so a reading recorded there is announced in the log and only
## reaches the file when a person commits it. That is deliberate: a job that commits to
## main can commit a bad baseline with nobody reading it.

const BUDGETS_PATH := "res://tests/perf/budgets.json"
const CALIBRATION_RATIO := 4.0
## A ceiling this far above the worst day cannot catch a regression, and a green run says
## nothing about it. One and a half times the calibration ratio.
const DRIFT_ALERT_RATIO := CALIBRATION_RATIO * 1.5
## A metric this far above its own machine's best is a regression on the same box rather
## than a slower box, and the ceiling would only catch it later. Three rather than two
## because the day figure is a short run and moves with what else the machine is doing: the
## same commit read 25 us per thousand simulated seconds on an idle sandbox and 51 with
## other builds beside it, before the rules landed.
const REGRESSION_ALERT_RATIO := 3.0

var readings: Dictionary = {}
var lines: Array = []
var warnings: Array = []
var _budgets: Dictionary = {}
var _dirty := false


func _init(budgets: Dictionary) -> void:
	_budgets = budgets
	var stored: Variant = budgets.get("_readings", {})
	readings = stored if typeof(stored) == TYPE_DICTIONARY else {}


## What this run makes of one metric: a regression on this box, a ceiling that can no
## longer catch a bad day, or a reading worth recording. Prints go in `lines`, things a
## reader must be told go in `warnings`.
func watch(name: String, measured: float, key: String, shown: String, unit: String,
		budget: float, budget_shown: String) -> void:
	if measured <= 0.0:
		return
	var here := machine()
	var per_key: Dictionary = readings.get(key, {})
	var mine: Variant = per_key.get(here, null)
	if mine == null:
		_record(key, here, measured)
		warnings.append("%s: no reading was recorded for the %s, so this run recorded %s as its first reading, both best and worst, as of %s. From now on this machine is measured against itself." % [name, here, shown, _today()])
	else:
		var best := float(mine.get("best", 0.0))
		var worst := float(mine.get("worst", 0.0))
		if measured < best:
			_record(key, here, measured)
			lines.append("   best on the %s improved: %s was %s, now %s" % [here, name, _fmt(best, unit), shown])
		elif best > 0.0 and measured / best > REGRESSION_ALERT_RATIO:
			warnings.append("%s measured %s on the %s, %.1f times the best this machine has recorded (%s, %s): same box, so that is a regression rather than a slower machine. The best is kept, so a slow day cannot quietly rewrite it; look at what changed and then either fix it or re-record the reading with the date in the note." % [name, shown, here, measured / best, _fmt(best, unit), String(mine.get("best_date", "an earlier run"))])
		if measured > worst:
			_record(key, here, measured)
			lines.append("   worst on the %s is now %s, was %s: a slower day than this machine has had, recorded so the ceiling is judged against it" % [here, shown, _fmt(worst, unit)])
	var slowest := _slowest_worst(key)
	var slow_value := float(slowest.get("worst", 0.0))
	if slow_value > 0.0 and budget / slow_value > DRIFT_ALERT_RATIO:
		warnings.append("%s has a ceiling of %s, which is %.1f times the worst reading any machine has recorded for it (%s on the %s): every ceiling here is set at about %.0f times the slower machine, so this one has drifted and can no longer catch a regression. Tighten it in %s." % [name, budget_shown, budget / slow_value, _fmt(slow_value, unit), String(slowest.get("machine", "unknown")), CALIBRATION_RATIO, BUDGETS_PATH])


## Written back only when a reading is recorded, so a normal run leaves the file alone.
## Locally the change shows up as a diff, which is the point: a reading is a fact about a
## machine and it is committed deliberately.
func save() -> void:
	if not _dirty:
		return
	var file := FileAccess.open(BUDGETS_PATH, FileAccess.WRITE)
	if file == null:
		printerr("could not write %s, so the reading recorded this run is not saved" % BUDGETS_PATH)
		return
	file.store_string(JSON.stringify(_budgets, "  ") + "\n")
	file.close()
	lines.append("   recorded a reading in %s: commit it if this machine is new" % BUDGETS_PATH)


## Which machine this run is on, named the same way as _set_against in budgets.json.
func machine() -> String:
	return "CI runner" if OS.has_environment("GITHUB_ACTIONS") else "sandbox"


func _record(key: String, here: String, measured: float) -> void:
	var per_key: Dictionary = readings.get(key, {})
	var row: Dictionary = per_key.get(here, {"best": measured, "worst": measured,
		"best_date": _today(), "worst_date": _today()})
	if measured < float(row.get("best", measured)):
		row["best"] = measured
		row["best_date"] = _today()
	if measured > float(row.get("worst", measured)):
		row["worst"] = measured
		row["worst_date"] = _today()
	per_key[here] = row
	readings[key] = per_key
	_budgets["_readings"] = readings
	_dirty = true


func _slowest_worst(key: String) -> Dictionary:
	var slowest := {}
	var per_key: Dictionary = readings.get(key, {})
	for here in per_key.keys():
		var value := float(per_key[here].get("worst", 0.0))
		if value > float(slowest.get("worst", 0.0)):
			slowest = {"worst": value, "machine": String(here)}
	return slowest


func _fmt(value: float, unit: String) -> String:
	return ("%.3f %s" % [value, unit]) if unit == "ms" else ("%.1f %s" % [value, unit])


func _today() -> String:
	return Time.get_date_string_from_system()
