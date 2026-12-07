extends RefCounted
## Belief: one row per resident per fact, the one update path, the caps, and the
## wall that keeps truth out of it (docs/03 section 2, docs/07 D4).
##
## The store is built by hand here because the questions are about the mechanism: what a
## rumour does when two tellers share a source, what a contradiction does to a held belief,
## and what happens at the fourth piece of evidence. Seeding from content is in sim_suite.

const StoreScript := preload("res://sim/cognition/belief_store.gd")
const RouterScript := preload("res://sim/cognition/belief_router.gd")
const ContentFilesScript := preload("res://scripts/content_files.gd")

const TUNING := {
	"decay_interval": 21600, "decay_shift_milli": 150, "event_threshold_milli": 100,
	"evidence_cap": 4, "cue_confidence_milli": 600, "decay_window_ticks": 60,
}
const CANONICAL := {
	"f_letter_arrived": true, "f_tray_moved": true, "f_sami_took": true,
	"f_letter_content": true, "f_rasha_saw": true,
}


func run(h: TestHarness) -> void:
	_happy_path(h)
	_document_test(h)
	_edges(h)
	_caps(h)
	_save_and_restore(h)
	_seed_is_a_flag(h)
	_block_is_required(h)
	_invariant(h)
	_decay(h)
	_ageing_is_an_event(h)


func _store() -> RefCounted:
	return StoreScript.new(TUNING, CANONICAL)


func _seed(store: RefCounted, who: String, fact: String, value: Variant, confidence: int,
		source: String = "authored", at_t: int = 0, distorted: bool = false) -> void:
	store.seed({"resident": who, "fact": fact, "value": value, "confidence_milli": confidence,
		"acquired_t": at_t, "source": source, "distorted": distorted})


func _happy_path(h: TestHarness) -> void:
	h.suite("belief: a resident's answer to a closed question")
	var store := _store()
	_seed(store, "yusra", "f_letter_arrived", true, 950, "authored", -880)
	var row: Dictionary = store.row("yusra", "f_letter_arrived")
	h.equal(row["value"], true, "an authored row keeps the value content gave it")
	h.equal(int(row["confidence_milli"]), 950, "and the confidence")
	h.equal(int(row["acquired_t"]), -880, "and the second it was acquired")
	h.equal(String(row["source"]), "authored", "and where it came from")

	var seen: Dictionary = store.observe("abdo", "f_tray_moved", true, 900, "ev:000010", 100)
	h.expect(bool(seen["applied"]), "his own sight updates a fact he held nothing about")
	var held: Dictionary = store.row("abdo", "f_tray_moved")
	h.equal(held["value"], true, "he now holds it")
	h.equal(int(held["confidence_milli"]), 900, "one sighting at clarity 900 leaves him at 900")
	h.equal(int(held["last_update_t"]), 100, "and the row carries the second it moved")
	h.expect(String(held["source"]).begins_with("witnessed:ev:"), "the source names the event")
	var post: Dictionary = store.posterior("abdo", "f_tray_moved")
	var sum := 0
	for share in post["milli"]:
		sum += int(share)
	h.equal(sum, 1000, "the posterior is a distribution, not two numbers that look like one")
	h.equal((post["values"] as Array).size(), 2, "a binary fact has two answers")
	var second: Dictionary = store.observe("abdo", "f_tray_moved", true, 900, "ev:000011", 140)
	h.expect(int(second["after"]) > 900, "a second sighting raises it")
	h.expect(int(second["after"]) <= 1000, "and never past certainty")


## docs/03 section 2's own test: Nabil hears the same rumour from two people who both
## had it from Rasha. His confidence rises once, and the trace names the shared source.
func _document_test(h: TestHarness) -> void:
	h.suite("belief: the document's test, a shared source counted once")
	var store := _store()
	store.observe("rasha", "f_sami_took", true, 1000, "ev:000042", 60)
	var from_rasha: Dictionary = store.tell("rasha", "nabil", "f_sami_took", 800, 1000, 120)
	h.expect(bool(from_rasha["applied"]), "Nabil believes it when Rasha tells him")
	h.equal(String(from_rasha["origin"]), "ev:000042", "and the trace names the moment it came from")
	var once := int(store.row("nabil", "f_sami_took")["confidence_milli"])
	store.tell("rasha", "sami", "f_sami_took", 900, 1000, 130)
	var from_sami: Dictionary = store.tell("sami", "nabil", "f_sami_took", 900, 1000, 180)
	h.expect(not bool(from_sami["applied"]), "Sami telling the same story does not count twice")
	h.equal(String(from_sami["reason"]), "already counted", "the refusal says why")
	h.equal(String(from_sami["origin"]), "ev:000042", "and names the source the two of them share")
	h.equal(int(store.row("nabil", "f_sami_took")["confidence_milli"]), once, "his confidence did not move")

	store.observe("hoda", "f_sami_took", true, 1000, "ev:000099", 200)
	var independent: Dictionary = store.tell("hoda", "nabil", "f_sami_took", 800, 1000, 240)
	h.expect(bool(independent["applied"]), "a second witness who saw it herself does count")
	# His reported confidence is already at the secondhand cap, so the rise shows in
	# the posterior behind it: the cap is what he may assert, not what he believes.
	var behind: Dictionary = store.posterior("nabil", "f_sami_took")
	var share := 0
	for milli in behind["milli"]:
		share = maxi(share, int(milli))
	h.expect(share > once, "and the belief behind the cap rises")
	h.equal(int(store.row("nabil", "f_sami_took")["confidence_milli"]), once, "while what he may assert stays at the secondhand cap")


func _edges(h: TestHarness) -> void:
	h.suite("belief: empty, single, contradictory and impossible")
	var empty := _store()
	h.equal(empty.row("abdo", "f_tray_moved"), {}, "a fact a resident never met has no row")
	h.equal(empty.rows("abdo"), [], "and a resident with nothing answers with nothing")
	h.equal(empty.posterior("abdo", "f_tray_moved"), {}, "and has no posterior to show")
	h.expect(not empty.seed({"resident": "abdo", "fact": "f_not_a_fact", "value": true, "confidence_milli": 900}), "a seed naming a fact the content does not have is refused")
	h.equal(empty.count(), 0, "and it leaves no row behind")

	var one := _store()
	h.equal(String(one.tell("rasha", "nabil", "f_tray_moved", 800, 1000, 10)["reason"]), "the speaker believes nothing to pass on", "a resident cannot pass on what they do not believe")
	_seed(one, "rasha", "f_tray_moved", true, 900)
	h.equal(String(one.tell("rasha", "nabil", "f_tray_moved", 800, 1000, 10)["reason"]), "the speaker has no evidence to pass on", "and an authored belief carries no origin to hand on")
	one.observe("abdo", "f_tray_moved", true, 900, "ev:000001", 20)
	var strange: Dictionary = one.believe("abdo", "f_tray_moved", "maybe", 900, [900, 100], "witnessed", "ev:000002", "", 30)
	h.expect(not bool(strange["applied"]), "an answer the question does not have is refused")
	h.equal(String(strange["reason"]), "'maybe' is not one of the answers this question has", "and the refusal says which")
	var deaf: Dictionary = one.tell("abdo", "nabil", "f_tray_moved", 0, 1000, 40)
	h.expect(not bool(deaf["applied"]), "zero trust is zero evidence")
	h.equal(String(deaf["reason"]), "no weight in it", "and it does not spend an evidence slot")

	var wrong := _store()
	_seed(wrong, "mariam", "f_sami_took", true, 700)
	var flip: Dictionary = wrong.contradict("mariam", "f_sami_took", true, "ev:000500", 300)
	h.expect(bool(flip["applied"]), "being shown she is wrong moves her")
	h.equal(wrong.row("mariam", "f_sami_took")["value"], false, "and the answer flips")
	h.expect(int(wrong.row("mariam", "f_sami_took")["confidence_milli"]) >= 700, "as firmly as she held the wrong one")
	h.equal(String(wrong.contradict("mariam", "f_sami_took", true, "ev:000501", 400)["reason"]), "the resident does not hold that answer", "contradicting an answer she has dropped is refused")


func _caps(h: TestHarness) -> void:
	h.suite("belief: the caps, at their boundary")
	var store := _store()
	for i in 8:
		store.observe("abdo", "f_tray_moved", true, 1000, "ev:00010%d" % i, 100 + i)
	var row: Dictionary = store.row("abdo", "f_tray_moved")
	h.expect(int(row["confidence_milli"]) <= 1000, "eight sightings cannot pass certainty")
	h.expect(int(row["confidence_milli"]) >= 950, "and the clamp stops well short of leaving room to doubt what he saw")
	h.equal((row["_weights"] as Array).size(), 2, "the weights are per answer")
	var capped := 0
	for w in row["_weights"]:
		capped = maxi(capped, absi(int(w)))
	h.equal(capped, 3000, "the weight sits at the clamp, so no later evidence can run away")

	var told := _store()
	for i in 5:
		told.observe("w%d" % i, "f_tray_moved", true, 1000, "ev:0002%d" % i, 10 + i)
		told.tell("w%d" % i, "hoda", "f_tray_moved", 950, 1000, 50 + i)
	h.expect(int(told.row("hoda", "f_tray_moved")["confidence_milli"]) <= 850, "secondhand never passes 850, however many tell her")
	h.expect(int(told.row("hoda", "f_tray_moved")["confidence_milli"]) > 600, "and hearsay still adds up")

	var inferred := _store()
	inferred.believe("nabil", "f_rasha_saw", true, 900, [900, 100], "inferred", "ev:000300", "", 10)
	h.expect(int(inferred.row("nabil", "f_rasha_saw")["confidence_milli"]) <= 700, "inference stops at 700")

	var full := _store()
	for i in 4:
		full.observe("abdo", "f_tray_moved", true, 600, "ev:0004%d" % i, 10 + i)
	h.expect(full.row("abdo", "f_tray_moved")["_trail"].size() == 4, "four independent pieces are held")
	var fifth: Dictionary = full.observe("abdo", "f_tray_moved", true, 600, "ev:000499", 20)
	h.expect(not bool(fifth["applied"]), "a fifth is refused")
	h.equal(String(fifth["reason"]), "evidence cap", "with the cap named")


func _save_and_restore(h: TestHarness) -> void:
	h.suite("belief: the posterior survives a save, mid-update")
	var store := _store()
	_seed(store, "mariam", "f_letter_content", "a claim on the shop", 600, "inferred:why_now", 0, true)
	store.observe("abdo", "f_tray_moved", true, 800, "ev:000010", 100)
	store.tell("abdo", "hoda", "f_tray_moved", 700, 900, 160)
	var rows: Array = store.to_rows()
	var copy := _store()
	copy.from_rows(rows.duplicate(true), ["mariam", "abdo", "hoda"])
	h.equal(copy.to_rows(), rows, "every row comes back the same, posterior and trail included")
	var before: Dictionary = store.observe("abdo", "f_tray_moved", true, 700, "ev:000020", 300)
	var after: Dictionary = copy.observe("abdo", "f_tray_moved", true, 700, "ev:000020", 300)
	h.equal(int(after["after"]), int(before["after"]), "and the next update lands on the same number")
	var pruned := _store()
	pruned.from_rows(rows.duplicate(true), ["mariam"])
	h.equal(pruned.rows("abdo"), [], "a row whose resident left the cast is dropped")
	pruned.from_rows([], ["mariam", "abdo"])
	h.equal(pruned.count(), 0, "a restore replaces what the store held, so an old world's beliefs do not survive")


## A seeded cell reports its seed until evidence arrives, and "there is a seed" is a
## flag: confidence is a number in 0..1000, so no value of it can mean "no seed".
func _seed_is_a_flag(h: TestHarness) -> void:
	h.suite("belief: a seed survives the row, and a seedless cell says so")
	var store := _store()
	_seed(store, "abdo", "f_tray_moved", true, 700, "authored", 0)
	var seeded: Dictionary = store.row("abdo", "f_tray_moved")
	h.equal(int(seeded["confidence_milli"]), 700, "the seed reads back as authored")
	var copy := _store()
	copy.from_rows(store.to_rows().duplicate(true), ["abdo"])
	h.equal(int(copy.row("abdo", "f_tray_moved")["confidence_milli"]), 700,
		"a seeded cell restored from its row still reports the seed")
	store.observe("abdo", "f_tray_moved", true, 800, "ev:000010", 100)
	var moved: Dictionary = store.row("abdo", "f_tray_moved")
	h.expect(int(moved["confidence_milli"]) != 700, "the first evidence replaces the seed")
	var back := _store()
	back.from_rows(store.to_rows().duplicate(true), ["abdo"])
	h.equal(int(back.row("abdo", "f_tray_moved")["confidence_milli"]),
		int(moved["confidence_milli"]), "and a cell with a trail comes back from its weights, not a seed")


## The loader refuses a block missing a key by name; the router says so too, so a schema
## that stopped requiring one would still not read it as zero.
func _block_is_required(h: TestHarness) -> void:
	h.suite("belief: the tuning block is required, key by key")
	var problems: Array = RouterScript.check_block({"decay_interval": 21600})
	h.equal(problems.size(), 5, "every missing key is named, not just the first")
	h.expect(", ".join(problems).contains("'decay_window_ticks'"), "the refusal names the key")
	h.equal(RouterScript.check_block(TUNING), [], "the shipped block is complete")
	h.equal(_router().problems(), [], "so the shipped router is not refused")


func _invariant(h: TestHarness) -> void:
	h.suite("belief: the wall, and the once-per-event rule")
	var store := _store()
	_seed(store, "yusra", "f_letter_arrived", true, 950)
	# f_sami_took is true in the world; nobody told Abdo, and the store has no world.
	h.equal(store.row("abdo", "f_sami_took"), {}, "a fact that is true is not a fact a resident knows")
	var first: Dictionary = store.observe("abdo", "f_tray_moved", true, 900, "ev:000077", 50)
	h.expect(bool(first["applied"]), "one event updates once")
	var again: Dictionary = store.observe("abdo", "f_tray_moved", true, 900, "ev:000077", 50)
	h.expect(not bool(again["applied"]), "and the same event never updates twice")
	h.equal(String(again["reason"]), "already counted", "double-counting is refused by the origin, not by the caller")
	h.equal(store.row("abdo", "f_tray_moved")["_trail"].size(), 1, "so the trail holds one entry, not two")


## docs/03 section 2: a belief that fades is an event, so the investigation screen can
## show when someone became unsure. The pass returns records; the caller commits them.
func _ageing_is_an_event(h: TestHarness) -> void:
	h.suite("belief: ageing that moves enough to see is an event")
	var router := _router()
	router.store().observe("abdo", "f_tray_moved", true, 700, "ev:000010", 100)
	h.equal(_pass(router, 21600).size(), 0,
		"one pass moves a belief less than a hundred milli, so the log stays quiet")
	var fields: Array = []
	for pass_number in 6:
		fields = _pass(router, 21600)
		if fields.size() > 0:
			break
	h.equal(fields.size(), 1, "once it has drifted a hundred milli, the fade is worth a line")
	h.equal(String(fields[0]["type"]), "belief.updated", "the type is the one docs/02 names")
	h.equal(EventRecord.check(fields[0]), "", "and the record is committable")
	h.expect(String(fields[0]["text"]).contains("Abdo"), "the line names the resident")
	h.expect(not String(fields[0]["text"]).contains("{"), "and no placeholder survives it")
	var direct: Array = fields[0]["cause"]["direct"]
	h.equal(String(direct[0]["event"]), "ev:000010", "with an edge back to the moment it came from")
	h.equal(int(fields[0]["notability"]), 300, "and the notability comes from tuning")

	var quiet := _router()
	quiet.store().observe("abdo", "f_tray_moved", true, 520, "ev:000011", 100)
	var lines: Array = []
	for pass_number in 6:
		lines = _pass(quiet, 21600)
	h.equal(lines.size(), 0, "a belief that barely moved is state, not a line")


## A whole ageing pass, following the cursor: ignoring it stops after one slice.
func _pass(router: RefCounted, t: int) -> Array:
	var out: Array = []
	var cursor := 0
	for slice in 4096:
		var part: Dictionary = router.decay_pass(t, cursor)
		out.append_array(part["lines"])
		cursor = int(part["next"])
		if cursor < 0:
			break
	return out


func _router() -> RefCounted:
	var files := ContentFilesScript.read_all()
	var db := ContentDb.new()
	db.load_from(files, String(files["schema/echo.schema.json"]))
	var names := {}
	for row in db.records("resident"):
		names[String(row["id"])] = String(row["name"])
	return RouterScript.new(db, names)


func _decay(h: TestHarness) -> void:
	h.suite("belief: ageing pulls a belief back toward its prior")
	var store := _store()
	store.observe("abdo", "f_tray_moved", true, 1000, "ev:000010", 100)
	var fresh := int(store.row("abdo", "f_tray_moved")["confidence_milli"])
	var moved: Array = store.decay_step(TUNING["decay_shift_milli"], TUNING["event_threshold_milli"])
	h.equal(moved.size(), 1, "one cell had evidence and aged")
	h.expect(int(moved[0]["after"]) < fresh, "and it is less sure than it was")
	h.expect(int(moved[0]["after"]) > 500, "without forgetting what it saw")
	h.equal(int(store.row("abdo", "f_tray_moved")["last_update_t"]), 100, "ageing is not learning, so the second it last learned does not move")
	_seed(store, "yusra", "f_letter_arrived", true, 950)
	var seeded_before := int(store.row("yusra", "f_letter_arrived")["confidence_milli"])
	store.decay_step(TUNING["decay_shift_milli"], TUNING["event_threshold_milli"])
	h.equal(int(store.row("yusra", "f_letter_arrived")["confidence_milli"]), seeded_before, "an authored belief is not evidence and does not fade")
