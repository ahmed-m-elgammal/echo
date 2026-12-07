extends RefCounted
## `state.episode`: the namespace rule effects write. The two things that matter here
## are that an undeclared path cannot be written and that a value in state is a bool,
## an int or a String. An undeclared write is a world change nothing reads and no
## validator sees, and it looks exactly like a rule that worked.

const ContentFilesScript := preload("res://scripts/content_files.gd")

const DECLARED := ["episode.weather.floor_wet", "episode.meeting.open", "episode.blame.yusra",
	"episode.meeting.roof_vote", "episode.meeting.count"]

var _config: Dictionary = {}


func run(h: TestHarness) -> void:
	_config = _content_config()
	_the_declaration(h)
	_the_refusals(h)
	_the_snapshot(h)
	_the_reference_episode(h)


func _content_config() -> Dictionary:
	var files := ContentFilesScript.read_all()
	return {"content": files, "schema": String(files["schema/echo.schema.json"])}


func _store() -> EpisodeState:
	return EpisodeState.new(DECLARED)


func _the_declaration(h: TestHarness) -> void:
	h.suite("state: a declared path is the only path that can be written")
	var state := _store()
	h.equal(state.set_value("meeting.open", true), "", "a declared path takes its value")
	h.equal(state.get_value("meeting.open"), true, "and reads back")
	h.equal(state.set_value("episode.meeting.open", false), "", "the episode's spelling of a path is the same path")
	h.equal(state.get_value("meeting.open"), false, "so a write under the prefix lands where the code reads")
	h.equal(state.get_value("weather.floor_wet"), null, "a declared path nobody wrote reads as nothing, not as false")
	h.expect(state.declared("blame.yusra"), "a dotted path is one key, not a nested object")
	h.equal(state.paths().size(), DECLARED.size(), "the store knows exactly what the episode declared")


func _the_refusals(h: TestHarness) -> void:
	h.suite("state: an undeclared path, and a value state cannot hold")
	var state := _store()
	var refused := state.set_value("meeting.nobody_declared_this", true)
	h.expect(refused.contains("meeting.nobody_declared_this"), "the refusal names the path: %s" % refused)
	h.expect(not state.has("meeting.nobody_declared_this"), "and nothing is stored")
	h.expect(state.set_value("meeting.open", 1.5) != "", "a fractional value is refused")
	h.expect(state.set_value("meeting.open", ["approved"]) != "", "so is an array")
	h.expect(not state.has("meeting.open"), "neither of them wrote anything")
	h.equal(state.set_value("meeting.roof_vote", "approved"), "", "a String is state")
	h.equal(state.set_value("meeting.count", 3), "", "an int is state")


func _the_snapshot(h: TestHarness) -> void:
	h.suite("state: the flags are in the snapshot, and the digest moves with them")
	var sim := EchoSim.create(&"the_missing_letter", 20261207, _config)
	var snap: Dictionary = sim.snapshot()
	h.expect(snap["episode_state"].has("flags"), "the snapshot carries the episode's flags")
	h.expect(snap["episode_state"]["flags"] is Dictionary, "as an object, so a restore is a copy")
	var moved: Dictionary = snap.duplicate(true)
	moved["episode_state"]["flags"] = {"meeting.open": true}
	h.expect(Snapshot.digest(moved) != Snapshot.digest(snap), "a flag that changes is a world that hashes differently")
	var back := EchoSim.create(&"the_missing_letter", 20261207, _config)
	back.restore(moved)
	h.equal(back.snapshot()["episode_state"]["flags"], {"meeting.open": true},
		"a save written with flags restores them, so the pass that wrote them is not lost")


func _the_reference_episode(h: TestHarness) -> void:
	h.suite("state: the reference episode declares the paths it writes before the clock")
	var files := ContentFilesScript.read_all()
	var episode: Dictionary = JSON.parse_string(String(files["data/episodes/the_missing_letter.json"]))
	if episode.has("payload"):
		episode = episode["payload"]
	var declared := EpisodeState.declared_from(episode)
	h.expect(declared.size() > 0, "the episode declares something")
	h.expect(declared.has("episode.weather.floor_wet") or declared.has("weather.floor_wet"),
		"including the path its pre-clock block writes")
