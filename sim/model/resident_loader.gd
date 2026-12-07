class_name ResidentLoader
extends RefCounted
## Builds the resident records the simulation runs on, from validated content.
## No behaviour and no defaults: every field read here is required by the
## schema, so a missing one fails the load instead of becoming a zero that
## nobody notices.

const FAMILY := "resident"


static func load_all(rows: Array) -> Dictionary:
	var out := {}
	for row in rows:
		out[String(row["id"])] = one(row)
	return out


static func one(row: Dictionary) -> Dictionary:
	var needs := {}
	for need_id in row["needs"].keys():
		needs[String(need_id)] = int(row["needs"][need_id])
	var goals: Array = []
	for goal_id in row["goals"]:
		goals.append(String(goal_id))
	var traits: Array = []
	for trait_id in row["traits"]:
		traits.append(String(trait_id))
	return {
		"id": String(row["id"]),
		"name": String(row["name"]),
		"home_space": String(row["home_space"]),
		"traits": traits,
		"needs": needs,
		"goals": goals,
		"acuity_permille": int(row["perception"]["acuity_permille"]),
	}
