class_name SettlePass
extends RefCounted
## Fires conditional rules until nothing reacts, then stops. The cap is a safety
## net, not a licence: a rule that can fire forever inside one tick is a bug,
## and hitting the cap is recorded as a diagnostic rather than hidden (docs/03).
##
## A settler is a Callable(t: int) -> Array of committed event ids. An empty
## array means "nothing left to do". Allocation happens in the settler, which is
## the rule engine's business; this file allocates one result per pass.

var cap: int
var _diagnostics: Array = []


func _init(iteration_cap: int) -> void:
	cap = iteration_cap


func run(settlers: Array, t: int) -> Dictionary:
	var events: Array = []
	var iterations := 0
	var capped := false
	while true:
		iterations += 1
		var produced := false
		for settler in settlers:
			var fired: Array = settler.call(t)
			if fired.is_empty():
				continue
			produced = true
			for event_id in fired:
				events.append(event_id)
		if not produced:
			break
		if iterations >= cap:
			capped = true
			_diagnostics.append("settle pass hit its %d-iteration cap at t=%d" % [cap, t])
			break
	return {"iterations": iterations, "capped": capped, "events": events, "diagnostics": _diagnostics.duplicate()}
