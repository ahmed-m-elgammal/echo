class_name CausalChain
extends RefCounted
## The walk over the event log's causes, in one direction, as a renderable graph. It reads the
## log and writes nothing, so it is not on the log: the log owns ids, records and edges, and
## this is a query over them. It is also what keeps the log under the file ceiling without
## shaving a comment that carries a reason.
##
## Depth bounds the walk, and ids that are not in the log come back as missing rather than as
## a hole in the graph (docs/04 contract test 9).
static func walk(log: CausalLog, event_id: String, direction: String, depth: int) -> Dictionary:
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
			var record := log.get_event(node_id)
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
				for child in log.children_of(node_id):
					var child_record := log.get_event(String(child))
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

static func _add_edge(edges: Array, seen: Dictionary, from_id: String, to_id: String, kind: String) -> void:
	var key := "%s>%s" % [from_id, to_id]
	if seen.has(key):
		return
	seen[key] = true
	edges.append({"from": from_id, "to": to_id, "kind": kind})
