class_name EventNetwork
extends RefCounted
## The authored event network, read for the one number the engine needs from it: the
## notability a rule event of each type carries.
##
## It is the only authored per-type number the content has, so it is the only place a rule
## event's notability can come from without inventing one. A type with no node is a refusal
## rather than a default, and the answer for a missing type is -1 rather than 0, because 0 is
## a real notability: a node marked `perception: none` carries 0 on purpose.
##
## It lives in its own file because ContentDb sits at the 300-line ceiling and because a
## network is a different document from the world records: nodes and edges, not rows.

const SUFFIX := ".event_network.json"
const PREFIX := "episodes/"

var _bases: Dictionary = {}
var _roots: Array = []


## Reads the one network file in the content source. Returns the problems it found in the
## loader's own shape, so a bad node reads like every other content refusal.
func read(text: Dictionary) -> Array:
	_bases = {}
	var found := ""
	for rel in text.keys():
		if String(rel).begins_with(PREFIX) and String(rel).ends_with(SUFFIX):
			found = String(rel)
			break
	if found == "":
		return [_problem(PREFIX, "", "no event network found, and a rule event's notability comes from it")]
	var json := JSON.new()
	if json.parse(String(text[found])) != OK:
		return [_problem(found, "", "invalid JSON: %s" % json.get_error_message())]
	if not (json.data is Dictionary):
		return [_problem(found, "", "top level must be an object")]
	# Godot hands back a double for every JSON number, so an integral one becomes an int here
	# rather than arriving as a notability no snapshot could hold.
	# The network names which types may stand as roots, with the note "an empty cause.direct is
	# honest for these and a fake cause is not". A rule event may be a root only if its type is
	# on this list, which is how the seed rule's authored event is allowed to have no parent.
	var roots: Variant = ((json.data as Dictionary).get("_roots", {}) as Dictionary).get("types", [])
	_roots = []
	if roots is Array:
		for type in roots:
			_roots.append(String(type))
	var nodes: Variant = JsonNumbers.integral((json.data as Dictionary).get("nodes", null))
	if not (nodes is Array):
		return [_problem(found, "nodes", "the network's nodes must be an array")]
	var problems: Array = []
	for node in nodes:
		var type := String((node as Dictionary).get("type", ""))
		var base: Variant = (node as Dictionary).get("notability_base", null)
		if type == "" or typeof(base) != TYPE_INT:
			problems.append(_problem(found, type,
				"a network node needs a type and an integer notability_base"))
			continue
		_bases[type] = int(base)
	return problems


## The notability a rule event of this type carries, or -1 when the network has no node for
## it. -1 is outside the domain, which is what makes a miss distinguishable from a zero.
func notability_base(event_type: String) -> int:
	return int(_bases.get(event_type, -1))


## The types the network allows to be roots, in the order it names them.
func roots() -> Array:
	return _roots.duplicate()


func types() -> Array:
	var out: Array = _bases.keys()
	out.sort()
	return out


static func _problem(file: String, path: String, message: String) -> Dictionary:
	return {"file": file, "line": 1, "path": path, "message": message}
