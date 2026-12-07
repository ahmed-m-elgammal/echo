class_name CausalLog
extends RefCounted
## The event log and the edges between events. It is the only writer of the
## record the investigation screen reads, and the simulation never reads it to
## decide anything: that rule is what makes compaction and replay safe (docs/02).
##
## An id is assigned once, at commit, from a counter that is state, and after
## that it is a name (docs/02 "Event ids"). Nothing here re-derives an id from a
## record's position, because the first eviction would renumber every later event
## and every cause edge citing one would point at a different morning, silently.
## Gaps are allowed; a tombstone holds an id and five facts and nothing else.
##
## Records are indexed by id and by the second they happened in, so a timeline
## query with a time window touches only that window instead of deep-copying the
## whole log (docs/04's investigation screen).

var _records: Array = []
var _by_id: Dictionary = {}
var _by_second: Dictionary = {}
var _seconds: Array = []
var _children: Dictionary = {}
var _next_id := 1
var _rejected: Array = []


## Takes ownership of the record, assigns its id and indexes its edges.
## Returns the event id, or "" when the record is not committable, in which case
## nothing is appended and the reason is kept for the diagnostic view.
func commit(record: Dictionary) -> String:
	var problem := EventRecord.check(record)
	if problem != "":
		_rejected.append(problem)
		return ""
	var id := "ev:%06d" % _next_id
	_next_id += 1
	record["id"] = id
	_append(record)
	return id


## A restore replaces the world, and a log that outlives it names moments that no
## longer happened here: ids that resolve, edges that cite the wrong morning, an
## investigation screen showing the previous run (docs/02 "Event ids").
func clear() -> void:
	_records.clear()
	_by_id.clear()
	_by_second.clear()
	_seconds.clear()
	_next_id = 1


func size() -> int:
	return _records.size()


func head() -> String:
	return "" if _records.is_empty() else String(_records[-1]["id"])


## The counter is checkpoint state (docs/02): without it a restore reissues an id
## a tombstone still holds, and two different moments share one name.
func next_event_id() -> int:
	return _next_id


## Never backwards. The counter is a promise that no live name is reused, and a
## snapshot that carries a lower number than the records already loaded (an older
## save, a hand-built checkpoint, a missing field) would otherwise reissue an id
## that a record or a tombstone still holds (docs/02 "Event ids").
func set_next_event_id(value: int) -> void:
	_next_id = maxi(_next_id, maxi(1, value))


func rejected() -> Array:
	return _rejected


func get_event(event_id: String) -> Dictionary:
	if not _by_id.has(event_id):
		return {}
	return _by_id[event_id]


func all_records() -> Array:
	return _records


## The mechanisms of every committed record of one type, in commit order. A query over
## the log for what ran, kept here so a caller does not walk the records itself and
## grow a second definition of "what fired".
func mechanisms(event_type: String) -> Array:
	var out: Array = []
	for record in _records:
		if String(record.get("type", "")) == event_type:
			out.append(String(record.get("mechanism", "")))
	return out


## A copy, so a query can never be used to write into the log. With a time
## window the second index picks the candidates and the limit stops the copying
## early, which is the difference between a timeline that opens and one that
## stutters.
func records_matching(filter: Dictionary) -> Array:
	var limit := int(filter.get("limit", 0))
	var out: Array = []
	for id in _candidate_ids(filter):
		var record: Dictionary = _by_id[id]
		if not _matches(record, filter):
			continue
		out.append(record.duplicate(true))
		if limit > 0 and out.size() >= limit:
			break
	return out


## Walks causes in one direction and returns a renderable graph. Depth bounds
## the walk, ids that are not in the log come back as missing rather than as a
## hole in the graph (docs/04 contract test 9).
func chain(event_id: String, direction: String, depth: int) -> Dictionary:
	var nodes: Array = []
	var edges: Array = []
	var missing: Array = []
	var seen := {}
	var seen_edges := {}
	# A node enters the frontier once. In a graph where two children share parents
	# the frontier would otherwise double every level, and depth is a query
	# argument a caller chooses.
	var queued := {event_id: true}
	var frontier: Array = [event_id]
	var step := 0
	if depth < 1:
		depth = 1
	while step < depth and not frontier.is_empty():
		var next_frontier: Array = []
		for node_id in frontier:
			var record := get_event(node_id)
			if record.is_empty():
				if not seen.has(node_id) and not missing.has(node_id):
					missing.append(node_id)
				continue
			if not seen.has(node_id):
				seen[node_id] = true
				nodes.append(node_id)
			if direction == "back" or direction == "both":
				for edge in record.get("cause", {}).get("direct", []):
					var parent := String(edge["event"])
					_add_edge(edges, seen_edges, parent, node_id, String(edge["kind"]))
					if not seen.has(parent) and not queued.has(parent):
						queued[parent] = true
						next_frontier.append(parent)
			if direction == "forward" or direction == "both":
				for child in _children.get(node_id, []):
					var child_record := get_event(String(child))
					var kind := "cause"
					if not child_record.is_empty():
						for edge in child_record.get("cause", {}).get("direct", []):
							if String(edge["event"]) == node_id:
								kind = String(edge["kind"])
								break
					_add_edge(edges, seen_edges, node_id, String(child), kind)
					if not seen.has(String(child)) and not queued.has(String(child)):
						queued[String(child)] = true
						next_frontier.append(String(child))
		frontier = next_frontier
		step += 1
	return {"root": event_id, "direction": direction, "depth": depth, "nodes": nodes, "edges": edges, "missing": missing}


func to_records() -> Array:
	return _records.duplicate(true)


## Restore. The id comes from the record, never from its position, and a record
## that is not in the log's own shape (a tombstone, which keeps only the id, the
## tick, the type, the actor, the place and a summary key) is kept as it is: it
## is what a citation points at.
func load(records: Array) -> void:
	_records = []
	_by_id = {}
	_by_second = {}
	_seconds = []
	_children = {}
	_next_id = 1
	for record in records:
		if not (record is Dictionary):
			continue
		var id := String(record.get("id", ""))
		if not EventRecord.is_event_id(id) or _by_id.has(id):
			continue
		var copy: Dictionary = record.duplicate(true)
		_append(copy)
		_next_id = maxi(_next_id, int(id.substr(3)) + 1)


func _append(record: Dictionary) -> void:
	var id := String(record["id"])
	_by_id[id] = record
	_records.append(record)
	_index_second(id, int(record["t"]))
	var cause: Dictionary = record.get("cause", {})
	for edge in cause.get("direct", []):
		var parent := String(edge["event"])
		var children: Array = _children.get(parent, [])
		children.append(id)
		_children[parent] = children


func _index_second(id: String, t: int) -> void:
	if not _by_second.has(t):
		_by_second[t] = []
		_insert_second(t)
	_by_second[t].append(id)


## `_seconds` stays sorted so a window is a contiguous slice of it.
func _insert_second(t: int) -> void:
	var low := 0
	var high := _seconds.size()
	while low < high:
		var mid := (low + high) / 2
		if int(_seconds[mid]) < t:
			low = mid + 1
		else:
			high = mid
	_seconds.insert(low, t)


func _candidate_ids(filter: Dictionary) -> Array:
	var ids: Array = []
	if not filter.has("from_t") and not filter.has("to_t"):
		for record in _records:
			ids.append(String(record["id"]))
		return ids
	# Below any authored time, matching the ceiling on the other side: a filter that
	# carries only to_t must still return the pre-episode range, which is legal.
	var from_t := int(filter.get("from_t", -(1 << 40)))
	var to_t := int(filter.get("to_t", 1 << 40))
	for t in _seconds:
		if int(t) < from_t:
			continue
		if int(t) > to_t:
			break
		for id in _by_second[t]:
			ids.append(String(id))
	return ids


func _add_edge(edges: Array, seen: Dictionary, from_id: String, to_id: String, kind: String) -> void:
	var key := "%s>%s" % [from_id, to_id]
	if seen.has(key):
		return
	seen[key] = true
	edges.append({"from": from_id, "to": to_id, "kind": kind})


## A text field read as text, with an absent or null field reading as empty. An event
## with no actor is a real record (a beat, a boundary), and a filter over actor must not
## trip on it: String(null) is an error, and an error inside a filter is a record that
## disappears from an answer with a line in the log that nobody reads.
func _text(record: Dictionary, key: String) -> String:
	var value: Variant = record.get(key, null)
	return "" if value == null else String(value)


func _matches(record: Dictionary, filter: Dictionary) -> bool:
	if filter.has("type") and _text(record, "type") != String(filter["type"]):
		return false
	if filter.has("actor") and _text(record, "actor") != String(filter["actor"]):
		return false
	if filter.has("space"):
		var spaces: Variant = record.get("spaces", null)
		if not (spaces is Array) or not (spaces as Array).has(String(filter["space"])):
			return false
	if filter.has("from_t") and int(record["t"]) < int(filter["from_t"]):
		return false
	if filter.has("to_t") and int(record["t"]) > int(filter["to_t"]):
		return false
	if filter.has("min_notability") and int(record.get("notability", 0)) < int(filter["min_notability"]):
		return false
	if filter.has("provenance") and _text(record, "provenance") != String(filter["provenance"]):
		return false
	if filter.has("visibility") and _text(record, "visibility") != String(filter["visibility"]):
		return false
	return true
