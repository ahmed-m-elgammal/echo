class_name DayLoop
extends RefCounted
## The day's loop: one queue item at a time, with something run between two items.
##
## It lives here rather than inside the clock because the clock must not know that rules exist,
## and rather than inside the facade because the facade is at its line ceiling. The thing it
## exists for: the settle pass has to run on every second the clock processes, not once at the
## end of a jump. A rule asked once per jump instead of once per tick gets one opportunity
## instead of sixty and one draw instead of sixty, so the same day would come out different
## depending on whether the player watched it or fast-forwarded.
##
## The finer loop is not a cost worth skipping: the bench measures a thousand ticks at 52.84 us,
## so all 50400 seconds of the episode are about 2.7 milliseconds.


## Runs until the queue is empty, past `t_max` (or -1 for no limit), the episode closes, or a
## step's notability clears `notable_at` (or -1 for no threshold). Returns the merged steps in the
## clock's own result shape; `t` is the caller's to set, from the clock.
static func run(clock: Clock, between: Callable, t_max: int, notable_at: int) -> Dictionary:
	var out := {"t": clock.now(), "events": [], "notability": 0, "episode_closed": false,
		"more_pending": false, "diagnostics": []}
	while true:
		var due := clock.next_due()
		if due < 0:
			break
		if t_max >= 0 and due > t_max:
			break
		var step := clock.tick()
		out["events"].append_array(step["events"])
		out["notability"] = maxi(int(out["notability"]), int(step["notability"]))
		out["episode_closed"] = bool(out["episode_closed"]) or bool(step["episode_closed"])
		out["more_pending"] = bool(out["more_pending"]) or bool(step["more_pending"])
		out["diagnostics"].append_array(step["diagnostics"])
		between.call(int(step["t"]))
		if bool(step["episode_closed"]):
			break
		if notable_at >= 0 and int(step["notability"]) >= notable_at:
			break
	return out
