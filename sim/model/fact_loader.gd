class_name FactLoader
extends RefCounted
## World truth, one closed question per record, with who could come to know it.
## A belief is never built from this file: it is what perception compares
## evidence against, and what the truth wall keeps out of cognition.

const FAMILY := "fact"


static func load_all(rows: Array) -> Dictionary:
	var out := {}
	for row in rows:
		out[String(row["id"])] = one(row)
	return out


static func one(row: Dictionary) -> Dictionary:
	var learners := {}
	if row.has("learnable_by"):
		for entry in row["learnable_by"]:
			learners[String(entry["resident"])] = {
				"channel": String(entry["channel"]),
				"via": String(entry["via"]) if entry.has("via") else "",
				"confidence_milli": int(entry["confidence_milli"]),
			}
	return {
		"id": String(row["id"]),
		"about": String(row["about"]),
		"claim": String(row["claim"]),
		"value": row["value"],
		"is_true": bool(row["is_true"]),
		"importance": int(row["importance"]) if row.has("importance") else 0,
		"learners": learners,
	}
