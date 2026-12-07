extends SceneTree
func _init() -> void:
	var sim = load("res://sim/echo_sim.gd").new(&"the_missing_letter", 20261207, {})
	sim.start()
	print("queue: ", sim.q_episode()["queue"])
	print("next_due: ", sim._clock.next_due())
	var r: Dictionary = sim.advance_to(720)
	print("advanced t=", r["t"], " events=", (r["events"] as Array).size(), " diag=", (r["diagnostics"] as Array).slice(0,3))
	print("report fired=", (sim._rule_day.report()["fired"] as Array).size())
	quit()
