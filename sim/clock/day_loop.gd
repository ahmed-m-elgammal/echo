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
## The loop's vocabulary, because two words were being used for one thing. A *second* is
## simulated time and the day has 50400 of them. A *step* is one advance of the clock to the
## next queued second, and the authored day has 84 of them carrying 96 queue items between
## them. clock.advanced is emitted once per step, not once per second: a step is the moment the
## world moved, and an empty second is not a moment.
##
## What a step costs, measured on the authored day at seed 4242 rather than recalled: the
## settle pass is 131-137 us of the day's 16.4 ms, so about seven tenths of it, and the pass is
## 28 rules asked once each. A guard term answers in 1.0 to 3.3 us depending on its kind (time
## 0.97, space 1.47, holds 1.62, believes 2.14, need 2.19, object_visible 3.26), may_fire costs
## 0.45 us and the draw 0.64 us. So the cost is the interpreter: every term allocates an answer
## dictionary, and there is no fan-out to remove. The copy the settler takes for all-or-nothing
## is 76 us a pair, but it is taken only when a rule actually applies, which is seven times a
## day, so it is not what this costs.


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
