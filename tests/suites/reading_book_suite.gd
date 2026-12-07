extends RefCounted
## The performance gate's reading book: what a recorded reading means, and what the gate
## makes of a run.
##
## The two questions the book answers are different, and the night this was written the
## difference was a false alarm: a ceiling judged against the best day a machine ever had
## looks loose the moment that machine gets faster. So the drift check asks about the
## machine's best and the ceiling check asks about the slowest worst, and these tests hold
## each of those to its own referent.

const BookScript := preload("res://tests/perf/reading_book.gd")


func run(h: TestHarness) -> void:
	_a_new_machine_records_itself(h)
	_a_better_day_moves_only_the_best(h)
	_a_worse_day_moves_only_the_worst(h)
	_a_regression_is_not_a_reading(h)
	_the_ceiling_asks_about_the_worst_day(h)
	_the_two_referents_disagree_on_purpose(h)
	_recording_is_a_decision(h)


## A book that adopts what it measures, which is what the gate gets when it was run with
## --adopt-reading. The default is the other way round and is held below.
func _book(rows: Dictionary, adopt := true) -> RefCounted:
	var book: RefCounted = BookScript.new({"x": 1.0})
	book.readings = rows
	book.adopting = adopt
	return book


func _seeded(best: float, worst: float) -> Dictionary:
	var here := BookScript.new({}).machine()
	return {"x": {here: {"best": best, "worst": worst, "best_date": "2026-12-07", "worst_date": "2026-12-07"}}}


func _a_new_machine_records_itself(h: TestHarness) -> void:
	h.suite("readings: a machine with no reading records one and says so")
	var book := _book({})
	book.watch("metric", 42.0, "x", "42.0 us", "us", 200.0, "200.0 us")
	h.equal(book.warnings.size(), 1, "the first run on a machine warns once")
	h.expect(String(book.warnings[0]).contains("first reading"), "and says it recorded the first reading")
	var row: Dictionary = book.readings["x"][book.machine()]
	h.equal(float(row["best"]), 42.0, "the run is the machine's best")
	h.equal(float(row["worst"]), 42.0, "and its worst, because it is the only reading there is")


func _a_better_day_moves_only_the_best(h: TestHarness) -> void:
	h.suite("readings: a better day moves the best and leaves the worst")
	var book := _book(_seeded(100.0, 120.0))
	book.watch("metric", 80.0, "x", "80.0 us", "us", 480.0, "480.0 us")
	var row: Dictionary = book.readings["x"][book.machine()]
	h.equal(float(row["best"]), 80.0, "the best is the new reading")
	h.equal(float(row["worst"]), 120.0, "the worst is untouched, because a good day does not erase a bad one")
	h.expect(book.warnings.is_empty(), "and nothing is raised about it")


func _a_worse_day_moves_only_the_worst(h: TestHarness) -> void:
	h.suite("readings: a worse day moves the worst and leaves the best")
	var book := _book(_seeded(100.0, 120.0))
	book.watch("metric", 130.0, "x", "130.0 us", "us", 5000.0, "5000.0 us")
	var row: Dictionary = book.readings["x"][book.machine()]
	h.equal(float(row["best"]), 100.0, "the best is kept, so a slow day cannot rewrite it")
	h.equal(float(row["worst"]), 130.0, "the worst is the new reading")
	var said := false
	for line in book.lines:
		if String(line).contains("worst on the"):
			said = true
	h.expect(said, "and the run says the worst moved, in one line")


func _a_regression_is_not_a_reading(h: TestHarness) -> void:
	h.suite("readings: a run far above the machine's best is a regression")
	var book := _book(_seeded(100.0, 100.0))
	book.watch("metric", 350.0, "x", "350.0 us", "us", 1000.0, "1000.0 us")
	var warned := false
	for line in book.warnings:
		if String(line).contains("regression"):
			warned = true
	h.expect(warned, "three and a half times the best is called a regression")
	h.equal(float(book.readings["x"][book.machine()]["best"]), 100.0, "and the best is not replaced by it")


func _the_ceiling_asks_about_the_worst_day(h: TestHarness) -> void:
	h.suite("readings: the ceiling is judged against the worst day")
	var loose := _book(_seeded(10.0, 10.0))
	loose.watch("metric", 10.0, "x", "10.0 us", "us", 1000.0, "1000.0 us")
	var said := false
	for line in loose.warnings:
		if String(line).contains("drifted"):
			said = true
	h.expect(said, "a ceiling a hundred times the worst day has drifted and says so")
	var fair := _book(_seeded(10.0, 10.0))
	fair.watch("metric", 10.0, "x", "10.0 us", "us", 40.0, "40.0 us")
	h.expect(fair.warnings.is_empty(), "a ceiling four times it does not")


## The false alarm that wrote this: a machine whose best improves while its worst barely
## moves must not make its ceiling look loose.
func _the_two_referents_disagree_on_purpose(h: TestHarness) -> void:
	h.suite("readings: a faster best does not make the ceiling loose")
	var book := _book(_seeded(10.0, 100.0))
	book.watch("metric", 10.0, "x", "10.0 us", "us", 600.0, "600.0 us")
	h.expect(book.warnings.is_empty(),
		"a ceiling sixty times the best but six times the worst is quiet, because the ceiling answers to the worst")


## The gate used to write a new worst into budgets.json the moment a run measured one, which
## let the thing being measured move its own goalposts and left no way to tell a re-record
## someone decided from a run that happened. A run without the flag now reports and writes
## nothing, and the line it prints names the flag that would adopt the reading.
func _recording_is_a_decision(h: TestHarness) -> void:
	h.suite("readings: without the flag a run reports what it would record and writes nothing")
	var book := _book(_seeded(100.0, 120.0), false)
	book.watch("metric", 200.0, "x", "200.0 us", "us", 5000.0, "5000.0 us")
	var row: Dictionary = book.readings["x"][book.machine()]
	h.equal(float(row["worst"]), 120.0, "a worse day leaves the baseline where it was")
	h.equal(float(row["best"]), 100.0, "and the best with it")
	var named := false
	for line in book.lines:
		if String(line).contains("--adopt-reading"):
			named = true
	h.expect(named, "and the line it prints says the reading was not written and names the flag")
	var fresh := _book({}, false)
	fresh.watch("metric", 42.0, "x", "42.0 us", "us", 200.0, "200.0 us")
	h.expect(fresh.readings.is_empty(), "a machine with no reading records none without the flag")
	h.equal(fresh.warnings.size(), 1, "and is told once that it has no reading")
	h.expect(String(fresh.warnings[0]).contains("--adopt-reading"),
		"in words that name the flag rather than a recording that did not happen")
