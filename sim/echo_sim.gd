class_name EchoSim
extends RefCounted
## The only public surface of the simulation: the eight calls and the nine queries of
## docs/04, and nothing else. The digest is a function of state, not history.

const SAVE_VERSION := 3
const UNSUPPORTED := "unsupported_intervention"

var _db := ContentDb.new()
var _world := WorldState.new()
var _log := CausalLog.new()
var _clock: Clock
var _rng: SimRng
var _expectations: Expectations
var _handlers: QueueHandlers
var _settle: SettlePass
var _settlers: Array = []
var _rule_day: RuleDay
var _names: Dictionary = {}
var _seed := 0
var _episode_id := ""
var _refused := false
var _issues: Array = []
var _notices: Array = []
var _closed := false
var _ledger: Array = []
var _memory: MemoryRouter
var _belief: BeliefRouter
var _director: Director
var _tokens := 0
var _diagnostics: Array = []
var _notable_floor := 1
var _state := EpisodeState.new([])


## config carries {"content": {path: text}, "schema": text}: the simulation never opens
## a file (docs/04 invariant 3).
static func create(episode_id: StringName, seed: int, config: Dictionary) -> EchoSim:
	var sim := EchoSim.new()
	sim._boot(String(episode_id), seed, config)
	return sim


func tick() -> Dictionary:
	if _refused:
		return TickResult.empty()
	var result := _clock.tick()
	_settle_now(int(result["t"]))
	return _step_result(result)


## One item at a time, so the settle pass runs on every second the clock processes rather than
## once at the end of a jump: DayLoop owns that loop, because the clock must not know rules exist
## and this file is at its ceiling. A rule asked once per jump instead of once per tick gets one
## opportunity instead of sixty.
func advance_to(t_max: int) -> Dictionary:
	if _refused:
		return TickResult.empty()
	var out := DayLoop.run(_clock, Callable(self, "_settle_now"), t_max, -1)
	out["t"] = _clock.now()
	return _step_result(out)


func advance_to_next_notable(min_notability: int) -> Dictionary:
	if _refused:
		return TickResult.empty()
	var out := DayLoop.run(_clock, Callable(self, "_settle_now"), -1, min_notability)
	out["t"] = _clock.now()
	var result := _step_result(out)
	result["notable"] = int(out["notability"]) >= min_notability
	return result


## M2-21 owns the mechanics and their legality language. Until then the ledger is
## real and the answer is a refusal with a code, so the UI can grey it out honestly.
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
		"beliefs": _belief.to_rows(),
		"pins": _memory.pins().to_dict(),
		"episode_state": {"closed": _closed, "tokens": _tokens, "expectations": _expectations.to_dict(),
			"flags": _state.to_dict()},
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
	# The log is history, not state (docs/04 invariant 9): a snapshot carries the head
	# and the counter, and the records arrive from the save layer. Whatever this
	# instance held before goes, or one run's events sit in front of another's state.
	if clean.has("log"):
		_log.load(clean["log"])
	else:
		_log.clear()
	_log.set_next_event_id(int(clean.get("next_event_id", 1)))
	_memory.pins().from_dict(clean.get("pins", {}))
	_memory.restore(clean.get("memories", []), clean["residents"].keys())
	_belief.restore(clean.get("beliefs", []), clean["residents"].keys())
	_expectations.from_dict(clean["episode_state"]["expectations"])
	_state.from_dict(clean["episode_state"].get("flags", {}))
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


## An empty answer means no row for that fact, not a row held at zero confidence.
func q_belief(resident: StringName, fact: StringName) -> Dictionary:
	if _refused:
		return {}
	return _belief.q_belief(String(resident), String(fact))


func q_beliefs(resident: StringName) -> Array:
	if _refused:
		return []
	return _belief.q_beliefs(String(resident))


func world() -> WorldState:
	return _world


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
		"beats_fired": _log.mechanisms("beat.fired"),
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
	var rule_issues := RuleLoad.issues(_db)
	if not rule_issues.is_empty():
		_refuse(rule_issues)
		return
	var residents := ResidentLoader.load_all(_db.records("resident"))
	for resident_id in residents.keys():
		_names[resident_id] = residents[resident_id]["name"]
	var schedules := ScheduleLoader.load_all(_db.records("schedule"))
	_world.build(_db.records("space"), _db.records("object"), _db.records("relationship"), schedules, residents)
	_state = EpisodeState.new(EpisodeState.declared_from(_db.episode()))
	_rng = SimRng.new(seed)
	_clock = Clock.new(_db.tuning_int("tick_budget"))
	_clock.set_dispatcher(Callable(self, "_dispatch"))
	_settle = SettlePass.new(_db.tuning_int("settle_iteration_cap"))
	_expectations = Expectations.new(_db, _clock, _names)
	_notable_floor = _db.tuning_int("notable_floor")
	_memory = MemoryRouter.new(PinLedger.new(_db.tuning_int("pin_ceiling")), _db.tuning_block("memory"), _db.tuning_int("memory_participant_bonus"))
	for resident_id in residents.keys():
		_memory.add(String(resident_id))
	_belief = BeliefRouter.new(_db, _names)
	if not _belief.problems().is_empty():
		_refuse([{"file": "world/tuning.json", "line": 1, "path": "belief",
		"message": String(_belief.problems()[0])}])
		return
	_belief.arm(_clock, _db.clock_end_t())
	_director = Director.new(_db, _clock, _names)
	_director.queue_boundaries(schedules)
	_handlers = QueueHandlers.new(_log, _clock, _db.clock_end_t(), _expectations, _memory, _belief,
		_director, _world)
	_tokens = int(_db.episode()["budget"]["tokens_start"])
	_rule_day = RuleDay.new(_db, _world, _state, _belief, _log, _rng, _settlers)


## The result shape is TickResult's; this adds the one thing only the facade can do
## with a tick, which is keep its diagnostics.
func _step_result(result: Dictionary) -> Dictionary:
	for line in result["diagnostics"]:
		_diagnostics.append(line)
	return TickResult.of(result, _notable_floor)


func _refuse(issues: Array) -> void:
	_refused = true
	_issues = issues
	var lines: Array = []
	for issue in issues:
		lines.append("content refused: %s" % _db.format_issue(issue))
	Refusals.note(lines)


func _dispatch(item: Dictionary) -> Dictionary:
	return _handlers.dispatch(item)


## No rule engine yet, so the pass is quiescent in one iteration; the cap is tested.
func _settle_now(t: int) -> void:
	if _settlers.is_empty():
		return
	var settled := _settle.run(_settlers, t)
	for line in settled["diagnostics"]:
		_diagnostics.append(line)
