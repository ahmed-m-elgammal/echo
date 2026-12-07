class_name EpisodeState
extends RefCounted
## `state.episode`: the namespace rule effects write, and the only state that is not
## a resident, an object or a relationship. Paths are dotted and flat
## (`meeting.roof_vote`), so a snapshot is a copy and a digest cannot depend on the
## order two nested dictionaries happened to be built in.
##
## Every path must be declared by the episode. An undeclared write is a world change
## nothing can read and no validator can see, and it looks exactly like a rule that
## worked; the refusal is the difference between a day that ran and a day that
## silently lost a rule. The declared set is the episode's own list, so the two
## cannot drift apart.
##
## Values are bool, int or String. No float: a float in state is a value that can
## differ between two machines on the same input (AGENTS.md section 5, invariant 1).

var _declared: Dictionary = {}
var _values: Dictionary = {}


func _init(declared: Array) -> void:
	for path in declared:
		_declared[_strip(String(path))] = true


## The episode's own list is the declaration: `state_paths` where the content has it,
## and otherwise the paths it already names, so a world cannot write a flag nothing
## declared and no validator can see.
static func declared_from(episode: Dictionary) -> Array:
	var out: Array = []
	if episode.has("state_paths"):
		out.append_array(episode["state_paths"])
	else:
		out.append_array(episode.get("outcome_state", []))
		var pre: Dictionary = episode.get("pre_clock", {})
		for path in (pre.get("state", {}) as Dictionary).keys():
			out.append(String(path))
	return out


## The episode declares paths with the namespace prefix, and the engine addresses them
## without it, so one spelling is accepted in data and the other in code.
## The path as the state stores it. Public because a guard compiled at load wants the
## stripped path once, rather than a begins_with, a substr and an allocation per read.
static func normalise(path: String) -> String:
	return _strip(path)


static func _strip(path: String) -> String:
	if path.begins_with("episode."):
		return path.substr("episode.".length())
	return path


func declared(path: String) -> bool:
	return _declared.has(_strip(path))


func paths() -> Array:
	var out: Array = _declared.keys()
	out.sort()
	return out


## "" when the write is legal, otherwise why not. A caller that ignores the answer
## cannot have written anything: the value is not stored.
func can_write(path: String, value: Variant) -> String:
	var key := _strip(path)
	if not _declared.has(key):
		return "state path '%s' is not declared by the episode" % key
	match typeof(value):
		TYPE_BOOL, TYPE_INT, TYPE_STRING:
			return ""
		TYPE_FLOAT:
			return "state path '%s' would take a fractional value, and state holds whole numbers" % key
	return "state path '%s' would take a %s, and state holds bool, int or String" % [key, type_string(typeof(value))]


func set_value(path: String, value: Variant) -> String:
	var problem := can_write(path, value)
	if problem != "":
		return problem
	_values[_strip(path)] = value
	return ""


## The value at a path, or the fallback when nothing has written it. A declared path
## with no writer reads as the fallback, which is why the declaration and the writer
## are checked separately: this function cannot tell the two apart.
func get_value(path: String, fallback: Variant = null) -> Variant:
	return _values.get(_strip(path), fallback)


func has(path: String) -> bool:
	return _values.has(_strip(path))


func to_dict() -> Dictionary:
	return _values.duplicate(true)


func from_dict(data: Dictionary) -> void:
	_values = data.duplicate(true)
