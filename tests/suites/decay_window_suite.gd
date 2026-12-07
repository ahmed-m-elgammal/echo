extends RefCounted
## The ageing pass may spread across `decay_window_ticks` so it never lands whole in one
## tick (docs/03 section 2, the contract at 0968c4f). The cursor is state, so a save taken
## mid-window restores the same place in the same order, and 0 is an atomic pass with a
## test of its own rather than a path nobody exercises.

const ContentFilesScript := preload("res://scripts/content_files.gd")
const RouterScript := preload("res://sim/cognition/belief_router.gd")

var _files: Dictionary = {}
var _schema := ""


func run(h: TestHarness) -> void:
	_files = ContentFilesScript.read_all()
	_schema = String(_files["schema/echo.schema.json"])
	_atomic(h)
	_sliced(h)
	_the_day_survives_a_save_mid_window(h)
	_the_cursor_is_queued(h)


func _router(window: int) -> RefCounted:
	var content := _files.duplicate(true)
	content["world/tuning.json"] = String(content["world/tuning.json"]).replace(
		"\"decay_window_ticks\": 60", "\"decay_window_ticks\": %d" % window)
	var db := ContentDb.new()
	var loaded := db.load_from(content, _schema)
	if not bool(loaded["ok"]):
		return null
	var names := {}
	for row in db.records("resident"):
		names[String(row["id"])] = String(row["name"])
	return RouterScript.new(db, names)


func _filled(router: RefCounted) -> void:
	var store: RefCounted = router.store()
	var facts := ["f_tray_moved", "f_letter_missing", "f_sami_took"]
	for i in facts.size():
		store.observe("abdo", String(facts[i]), true, 700, "ev:%06d" % (10 + i), 100)


## The whole pass, following the cursor the window hands back.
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


func _atomic(h: TestHarness) -> void:
	h.suite("decay: a window of zero is an atomic pass, and it is a real path")
	var router := _router(0)
	h.expect(router != null, "tuning with decay_window_ticks 0 loads")
	_filled(router)
	var first: Dictionary = router.decay_pass(21600, 0)
	h.equal(int(first["next"]), -1, "one call finishes the pass")
	h.expect((first["lines"] as Array).size() > 0, "and it did the work in that call")


func _sliced(h: TestHarness) -> void:
	h.suite("decay: a window spreads the same work, and the lines come out the same")
	var atomic := _router(0)
	var sliced := _router(60)
	_filled(atomic)
	_filled(sliced)
	var whole := _pass(atomic, 21600)
	var first: Dictionary = sliced.decay_pass(21600, 0)
	h.expect((first["lines"] as Array).size() < whole.size(), "the first tick does part of the work")
	h.expect(int(first["next"]) >= 0, "and hands back a cursor to carry on from")
	var spread := _pass(sliced, 21600)
	h.equal(spread.size(), whole.size(), "the spread pass emits the same number of lines")
	var same := true
	for i in mini(spread.size(), whole.size()):
		if String(spread[i]["target"]) != String(whole[i]["target"]):
			same = false
	h.expect(same, "in the same order, because the order is the key order")


func _the_day_survives_a_save_mid_window(h: TestHarness) -> void:
	h.suite("decay: a save taken mid-window restores the same place")
	var config := {"content": _files, "schema": _schema}
	var plain := EchoSim.create(&"the_missing_letter", 77, config)
	plain.advance_to(21605)
	var saved: Dictionary = plain.snapshot()
	saved["log"] = plain.q_events({})
	var restored := EchoSim.create(&"the_missing_letter", 77, config)
	restored.restore(saved)
	plain.advance_to(50400)
	restored.advance_to(50400)
	h.equal(restored.digest(), plain.digest(), "the cursor is state, so the day continues the same")
	h.equal(restored.q_events({}).size(), plain.q_events({}).size(), "and the log holds the same records")


func _the_cursor_is_queued(h: TestHarness) -> void:
	h.suite("decay: the continuation is in the queue, not in a counter on the side")
	var sim := EchoSim.create(&"the_missing_letter", 78, {"content": _files, "schema": _schema})
	sim.advance_to(21600)
	var held := false
	for item in sim.snapshot()["queue"]:
		var payload: Dictionary = item.get("payload", {})
		if String(payload.get("kind", "")) == "belief_decay" and int(payload.get("cursor", 0)) > 0:
			held = true
	h.expect(held, "the queue holds the slice that has not run yet, with its cursor")
