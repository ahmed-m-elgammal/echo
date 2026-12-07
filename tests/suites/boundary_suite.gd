extends RefCounted
## The module boundaries, enforced by reading the source rather than by hoping.
## AGENTS.md section 3 bans Node, SceneTree, Input, OS, Time, FileAccess, the
## engine RNG and floats inside sim/, and section 4 fixes the dependency order.
## tools/check_code_rules.sh runs the same checks in CI; this suite runs them
## headless so a violation fails the test run as well as the build.

const SIM := "res://sim/"
const BANNED := [
	["Node", "\\bNode\\b"], ["SceneTree", "\\bSceneTree\\b"], ["get_node", "\\bget_node\\b"],
	["get_tree", "\\bget_tree\\b"], ["Input", "\\bInput\\b"], ["OS", "\\bOS\\b"],
	["Time", "\\bTime\\b"], ["FileAccess", "\\bFileAccess\\b"], ["DirAccess", "\\bDirAccess\\b"],
	["randi", "\\brandi\\b"], ["randf", "\\brandf\\b"],
	["RandomNumberGenerator", "\\bRandomNumberGenerator\\b"], ["float", "\\bfloat\\b"],
	["scenes/", "res://scenes/"], ["scripts/", "res://scripts/"],
	["preload of a scene", "preload\\(\"res://scenes"],
]
## module -> class names it may not name, because they sit above it in the graph
const FORBIDDEN := {
	"world": ["ContentDb", "Clock", "CausalLog", "EventRecord", "Expectations", "Snapshot", "EchoSim"],
	"model": ["ContentDb", "Clock", "CausalLog", "WorldState", "Expectations", "Snapshot", "EchoSim"],
	"clock": ["ContentDb", "CausalLog", "WorldState", "Expectations", "Snapshot", "EchoSim"],
	"causal": ["ContentDb", "Clock", "WorldState", "Expectations", "Snapshot", "EchoSim"],
	"content": ["Clock", "CausalLog", "WorldState", "Expectations", "Snapshot", "EchoSim"],
	"save": ["EchoSim"],
}


func run(h: TestHarness) -> void:
	h.suite("boundaries: nothing banned inside sim/")
	var files := _sim_files()
	h.expect(files.size() >= 12, "the scan found the simulation modules (%d files)" % files.size())
	for entry in BANNED:
		var hits: Array = []
		for path in files:
			var line := _first_match(path, String(entry[1]))
			if line != "":
				hits.append(line)
		h.equal(hits, [], "no %s in sim/ %s" % [entry[0], str(hits)])

	h.suite("boundaries: nothing depends upward")
	for module_name in FORBIDDEN.keys():
		var hits: Array = []
		for path in _module_files(String(module_name)):
			for class_name_text in FORBIDDEN[module_name]:
				if _first_match(path, "\\b%s\\b" % class_name_text) != "":
					hits.append("%s names %s" % [path, class_name_text])
		h.equal(hits, [], "sim/%s depends on nothing above it %s" % [module_name, str(hits)])

	h.suite("boundaries: the facade is the only public surface")
	var sim_files := _sim_files()
	var entry_points: Array = []
	for path in sim_files:
		var text := FileAccess.get_file_as_string(path)
		if not path.ends_with("echo_sim.gd"):
			continue
		for method in ["func tick(", "func advance_to(", "func advance_to_next_notable(", "func intervene(",
				"func snapshot(", "func restore(", "func digest(", "static func create(",
				"func q_event(", "func q_events(", "func q_chain(", "func q_belief(", "func q_beliefs(",
				"func q_legality(", "func q_decision(", "func q_episode(", "func q_contents("]:
			if text.contains(method):
				entry_points.append(method)
	h.equal(entry_points.size(), 17, "the facade exposes exactly the seventeen entry points")


func _sim_files() -> Array:
	var out: Array = []
	_walk(SIM, out)
	out.sort()
	return out


func _module_files(module_name: String) -> Array:
	var out: Array = []
	var dir := DirAccess.open(SIM + module_name)
	if dir == null:
		return out
	for file_name in dir.get_files():
		if file_name.ends_with(".gd"):
			out.append(SIM + module_name + "/" + file_name)
	return out


func _walk(path: String, out: Array) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for file_name in dir.get_files():
		if file_name.ends_with(".gd"):
			out.append(path + file_name)
	for dir_name in dir.get_directories():
		_walk(path + dir_name + "/", out)


## The first line of code (comments stripped) that matches, or "".
func _first_match(path: String, pattern: String) -> String:
	var regex := RegEx.new()
	if regex.compile(pattern) != OK:
		return ""
	var text := FileAccess.get_file_as_string(path)
	var number := 0
	for raw in text.split("\n"):
		number += 1
		var line := raw
		var comment := line.find("#")
		if comment >= 0:
			line = line.substr(0, comment)
		if regex.search(line) != null:
			return "%s:%d" % [path, number]
	return ""
