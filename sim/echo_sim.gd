class_name EchoSim
extends RefCounted
## The only public surface of the simulation: the eight calls and the nine
## queries of docs/04, and nothing else. The presentation layer reads through
## the queries and acts through intervene; a screen that needs different data
## needs one of these with a different filter, not a new back door.
##
## Determinism: a world is a pure function of (content, seed, intervention
## ledger). The digest is a function of state, not history, so two paths that
## reach the same world hash the same.

const SAVE_VERSION := 2
const UNSUPPORTED := "unsupported_intervention"

var _db := ContentDb.new()
var _world := WorldState.new()
var _log := CausalLog.new()
var _clock: Clock
var _rng: SimRng
var _expectations: Expectations
var _settle: SettlePass
var _settlers: Array = []
var _names: Dictionary = {}
var _seed := 0
var _episode_id := ""
var _refused := false
var _issues: Array = []
var _notices: Array = []
var _closed := false
var _ledger: Array = []
var _memory: MemoryRouter
var _tokens := 0
var _diagnostics: Array = []
var _notable_floor := 1


## config carries the content the layer read for it: {"content": {path: text},
## "schema": text}. The simulation never opens a file (docs/04 invariant 3).
static func create(episode_id: StringName, seed: int, config: Dictionary) -> EchoSim:
	var sim := EchoSim.new()
	sim._boot(String(episode_id), seed, config)
	return sim


func tick() -> Dictionary:
	if _refused:
		return _empty_result()
	var result := _clock.tick()
	_settle_now(int(result["t"]))
	return _step_result(result)


func advance_to(t_max: int) -> Dictionary:
	if _refused:
		return _empty_result()
	var result := _clock.advance_to(t_max)
	_settle_now(int(result["t"]))
	return _step_result(result)


func advance_to_next_notable(min_notability: int) -> Dictionary:
	if _refused:
		return _empty_result()
	var result := _clock.advance_to_next_notable(min_notability)
	_settle_now(int(result["t"]))
	var out := _step_result(result)
	out["notable"] = int(result["notability"]) >= min_notability
	return out


## M2-21 owns the four mechanics and their legality language. Until then the
## ledger is real and the answer is a refusal with a code, so the UI has
## something honest to grey out.
func intervene(req: Dictionary) -> Dictionary:
	_ledger.append({"t": _clock.now() if not _refused else 0, "request": req.duplicate(true), "accepted": false})
	return {
		"accepted": false,
		"reason_code": UNSUPPORTED,
		"reason": "Interventions are not implemented yet.",
		"event_id": null,
		"tokens_left": _tokens,
	}


func snapshot() -> Dictionary:
	if _refused:
		return {}
	var world := _world.to_dict()
	var snap := {
		"v": SAVE_VERSION,
		"episode": _episode_id,
		"seed": _seed,
		"t": _clock.now(),
		"seq": _clock.next_seq() - 1,
		"streams": _rng.counters(),
		"queue": _clock.queue_items(),
		"next_event_id": _log.next_event_id(),
		"log_head": _log.head(),
		"memories": _memory.to_rows(),
		"pins": _memory.pins().to_dict(),
		"episode_state": {"closed": _closed, "tokens": _tokens, "expectations": _expectations.to_dict()},
		"interventions": _ledger.duplicate(true),
	}
	for key in world.keys():
		snap[key] = world[key]
	return snap


func restore(snap: Dictionary) -> void:
	if _refused:
		return
	if not SaveMigrations.supported(int(snap.get("v", -1))):
		_diagnostics.append("restore refused: snapshot version %s" % str(snap.get("v", "missing")))
		return
	snap = SaveMigrations.migrate(snap)
	if String(snap.get("episode", "")) != _episode_id:
		_diagnostics.append("restore refused: snapshot is for '%s'" % str(snap.get("episode", "missing")))
		return
	var clean: Dictionary = JsonNumbers.integral(snap)
	if Snapshot.contains_float(clean):
		_diagnostics.append("restore refused: the snapshot carries a fractional value, which no state may hold")
		return
	_world.from_dict({
		"spaces": clean["spaces"],
		"objects": clean["objects"],
		"residents": clean["residents"],
		"relationships": clean["relationships"],
		"fact_writer": clean["fact_writer"],
	})
	_clock.restore(int(clean["t"]), int(clean["seq"]), clean["queue"])
	_rng.restore_counters(clean["streams"])
	# The log is history, not state (docs/04 invariant 9): a snapshot carries the
	# head and the counter, and the records arrive from the save layer when it has
	# them. A restore with no records is a world with no history, so whatever the
	# instance held before goes: the alternative leaves one run's events in front of
	# another run's state, with ids that still resolve.
	if clean.has("log"):
		_log.load(clean["log"])
	else:
		_log.clear()
	_log.set_next_event_id(int(clean.get("next_event_id", 1)))
	_memory.pins().from_dict(clean.get("pins", {}))
	_memory.restore(clean.get("memories", []), clean["residents"].keys())
	_expectations.from_dict(clean["episode_state"]["expectations"])
	_closed = bool(clean["episode_state"]["closed"])
	_tokens = int(clean["episode_state"]["tokens"])
	_ledger = clean["interventions"].duplicate(true)


func digest() -> String:
	if _refused:
		return ""
	return Snapshot.digest(snapshot())


func q_event(event_id: String) -> Dictionary:
	return _log.get_event(event_id).duplicate(true)


func q_events(filter: Dictionary) -> Array:
	return _log.records_matching(filter)


func q_chain(event_id: String, direction: StringName, depth: int) -> Dictionary:
	return _log.chain(event_id, String(direction), depth)


## The belief store is M2-12. An empty answer here means "not built", never
## "the resident believes nothing", and the debug view says so.
func q_belief(resident: StringName, fact: StringName) -> Dictionary:
	return {}


func q_beliefs(resident: StringName) -> Array:
	return []


func q_legality(req: Dictionary) -> Dictionary:
	return {
		"accepted": false,
		"reason_code": UNSUPPORTED,
		"reason": "Interventions are not implemented yet.",
		"event_id": null,
		"tokens_left": _tokens,
	}


func q_decision(decision_id: String) -> Dictionary:
	return {}


func q_episode() -> Dictionary:
	return {
		"id": _episode_id,
		"status": "refused" if _refused else "running",
		"t": 0 if _refused else _clock.now(),
		"clock_end_t": 0 if _refused else _db.clock_end_t(),
		"closed": _closed,
		"tokens_left": _tokens,
		"beats_fired": [],
		"outcome": {},
		"issues": _issues,
		"notices": _notices,
		"diagnostics": _diagnostics,
	}


func q_contents(space_id: StringName) -> Array:
	if _refused:
		return []
	return _world.objects_in(String(space_id))


func _boot(episode_id: String, seed: int, config: Dictionary) -> void:
	_episode_id = episode_id
	_seed = seed
	if not config.has("content") or not config.has("schema"):
		_refuse([{"file": "config", "line": 1, "path": "", "message": "create() needs config.content and config.schema"}])
		return
	var result := _db.load_from(config["content"], String(config["schema"]))
	_issues = result["errors"]
	_notices = result["notices"]
	if not result["ok"]:
		_refuse(_issues)
		return
	if _db.episode_id() != episode_id:
		_refuse([{"file": "episode", "line": 1, "path": "id", "message": "content has episode '%s', not '%s'" % [_db.episode_id(), episode_id]}])
		return
	var residents := ResidentLoader.load_all(_db.records("resident"))
	for resident_id in residents.keys():
		_names[resident_id] = residents[resident_id]["name"]
	_world.build(_db.records("space"), _db.records("object"), _db.records("relationship"), ScheduleLoader.load_all(_db.records("schedule")), residents)
	_rng = SimRng.new(seed)
	_clock = Clock.new(_db.tuning_int("tick_budget"))
	_clock.set_dispatcher(Callable(self, "_dispatch"))
	_settle = SettlePass.new(_db.tuning_int("settle_iteration_cap"))
	_expectations = Expectations.new(_db, _clock, _names)
	_notable_floor = _db.tuning_int("notable_floor")
	_memory = MemoryRouter.new(PinLedger.new(_db.tuning_int("pin_ceiling")), _db.tuning_block("memory"), _db.tuning_int("memory_participant_bonus"))
	for resident_id in residents.keys():
		_memory.add(String(resident_id))
	_tokens = int(_db.episode()["budget"]["tokens_start"])


func _refuse(issues: Array) -> void:
	_refused = true
	_issues = issues
	for issue in issues:
		push_error("content refused: %s" % _db.format_issue(issue))


func _dispatch(item: Dictionary) -> Dictionary:
	var payload: Dictionary = item["payload"]
	match String(payload.get("kind", "")):
		"expectation_deadline":
			return _fire_expectation(String(payload["expectation"]), item)
		_:
			_diagnostics.append("no handler for queue item kind '%s'" % payload.get("kind", ""))
			return {"events": [], "notability": 0}


func _fire_expectation(expectation_id: String, item: Dictionary) -> Dictionary:
	var fields := _expectations.fire(expectation_id, item)
	if fields.is_empty():
		return {"events": [], "notability": 0}
	var event_id := _log.commit(fields)
	if event_id == "":
		_diagnostics.append("expectation_failed record was rejected: %s" % _log.rejected()[-1])
		return {"events": [], "notability": 0}
	_expectations.note_event(_log.get_event(event_id))
	_memory.encode_event(_log.get_event(event_id))
	return {"events": [event_id], "notability": int(fields["notability"])}


## No rule engine yet, so the pass is quiescent in one iteration. The cap and
## the diagnostic are live and unit-tested with synthetic settlers.
func _settle_now(t: int) -> void:
	if _settlers.is_empty():
		return
	var settled := _settle.run(_settlers, t)
	for line in settled["diagnostics"]:
		_diagnostics.append(line)


func _step_result(result: Dictionary) -> Dictionary:
	var events: Array = result["events"].duplicate()
	for line in result["diagnostics"]:
		_diagnostics.append(line)
	return {
		"t": int(result["t"]),
		"events": events,
		"notable": int(result["notability"]) >= _notable_floor,
		"episode_closed": bool(result["episode_closed"]),
		"more_pending": bool(result["more_pending"]),
	}


func _empty_result() -> Dictionary:
	return {"t": 0, "events": [], "notable": false, "episode_closed": false, "more_pending": false}
