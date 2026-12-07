class_name ScheduleLoader
extends RefCounted
## Compiles one authored day per resident from minutes into integer ticks.
## The content is authored in minutes and the clock counts seconds (docs/07
## D1), so this is the only place the multiplication happens.

const FAMILY := "schedule"
## Content is authored in minutes and the clock counts seconds (docs/07 D1).
const SECONDS_PER_MINUTE := 60


static func load_all(rows: Array) -> Dictionary:
	var out := {}
	for row in rows:
		out[String(row["resident"])] = _one(row)
	return out


## The block that covers tick t, or {} when the schedule has a gap there.
## A gap is a content bug, so callers get nothing rather than a guess.
static func block_at(schedule: Dictionary, t: int) -> Dictionary:
	var blocks: Array = schedule.get("blocks", [])
	for block in blocks:
		if t >= int(block["from_t"]) and t < int(block["to_t"]):
			return block
	return {}


static func _one(row: Dictionary) -> Dictionary:
	var blocks: Array = []
	for raw in row["blocks"]:
		blocks.append({
			"from_t": _ticks(int(raw["from"])),
			"to_t": _ticks(int(raw["to"])),
			"space": String(raw["space"]),
			"activity": String(raw["activity"]),
			"with": String(raw["with"]) if raw.has("with") and raw["with"] != null else "",
			"flex_t": _ticks(int(raw["flex_minutes"])),
			"interruptible": bool(raw["interruptible"]),
			"needs_served": raw.get("needs_served", []).duplicate(),
		})
	return {"resident": String(row["resident"]), "day": String(row["day"]), "blocks": blocks}


static func _ticks(minutes: int) -> int:
	return minutes * SECONDS_PER_MINUTE
