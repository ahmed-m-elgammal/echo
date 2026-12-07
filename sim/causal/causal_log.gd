class_name CausalLog
extends RefCounted
## The event log and the edges between events. It is the only writer of the
## record the investigation screen reads, and the simulation never reads it to
## decide anything: that rule is what makes compaction and replay safe (docs/02).
##
## Append is O(1), an id lookup is O(1), and the reverse index means a forward
## chain never scans the log. Nothing here is quadratic at realistic event
## counts, which is the property tests/causal_suite.gd asserts.

var _records: Array = []
var _index: Dictionary = {}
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
	record["id"] = id
	_next_id += 1
	_index[id] = _records.size()
	_records.append(record)
	var direct: Array = record["cause"]["direct"]
	for edge in direct:
		var parent := String(edge["event"])
		var children: Array = _children.get(parent, [])
		children.append(id)
		_children[parent] = children
	return id


func size() -> int:
	return _records.size()


func head() -> String:
	return "" if _records.is_empty() else String(_records[-1]["id"])


func rejected() -> Array:
	return _rejected


func get_event(event_id: String) -> Dictionary:
	if not _index.has(event_id):
		return {}
	return _records[int(_index[event_id])]


func all_records() -> Array:
	return _records


## A copy, so a query can never be used to write into the log.
func records_matching(filter: Dictionary) -> Array:
	var out: Array = []
	var limit := int(filter.get("limit", 0))
	for record in _records:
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
				for edge in record["cause"]["direct"]:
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
						for edge in child_record["cause"]["direct"]:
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
	return _records


func from_records(records: Array) -> void:
	_records = []
	_index = {}
	_children = {}
	_next_id = 1
	for record in records:
		commit(record)
	_next_id = _records.size() + 1


func _add_edge(edges: Array, seen: Dictionary, from_id: String, to_id: String, kind: String) -> void:
	var key := "%s>%s" % [from_id, to_id]
	if seen.has(key):
		return
	seen[key] = true
	edges.append({"from": from_id, "to": to_id, "kind": kind})


func _matches(record: Dictionary, filter: Dictionary) -> bool:
	if filter.has("type") and String(record["type"]) != String(filter["type"]):
		return false
	if filter.has("actor") and String(record.get("actor", "")) != String(filter["actor"]):
		return false
	if filter.has("space"):
		var spaces: Array = record.get("spaces", [])
		if not spaces.has(String(filter["space"])):
			return false
	if filter.has("from_t") and int(record["t"]) < int(filter["from_t"]):
		return false
	if filter.has("to_t") and int(record["t"]) > int(filter["to_t"]):
		return false
	if filter.has("min_notability") and int(record["notability"]) < int(filter["min_notability"]):
		return false
	if filter.has("provenance") and String(record.get("provenance", "")) != String(filter["provenance"]):
		return false
	if filter.has("visibility") and String(record.get("visibility", "")) != String(filter["visibility"]):
		return false
	return true
