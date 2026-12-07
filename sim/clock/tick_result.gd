class_name TickResult
extends RefCounted
## The shape a tick reports to the caller (docs/04). Pure: no state, no clock, so
## the facade can hand back a result without knowing what a result is made of, and
## the shape has one writer instead of one per call site.


## `notable` is not the clock's opinion: the floor is tuning, and the tick reports
## the number while the caller decides what clears it.
static func of(result: Dictionary, notable_floor: int) -> Dictionary:
	return {
		"t": int(result["t"]),
		"events": (result["events"] as Array).duplicate(),
		"notable": int(result["notability"]) >= notable_floor,
		"episode_closed": bool(result["episode_closed"]),
		"more_pending": bool(result["more_pending"]),
	}


## A world that has not ticked, or a refused one: nothing happened, and it says so
## with the same fields so a caller never has to branch on which shape it got.
static func empty() -> Dictionary:
	return {"t": 0, "events": [], "notable": false, "episode_closed": false, "more_pending": false}
