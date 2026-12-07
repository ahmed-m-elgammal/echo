class_name InspectionPanelModel
extends RefCounted
## The inspection panel's view model: what a resident believes, holds, where they
## are, what they need, and the last few events that touched them.
##
## It reads a live EchoSim and returns rows. It writes nothing, commits nothing,
## and holds no copy of state: every value here comes from the simulation at the
## moment it is asked, through q_beliefs, q_events, q_contents and the world the
## session owns. Nothing is computed that the simulation does not hold, and where
## the state has no answer the row says so instead of inventing one.
##
## The truth/belief split is the point of the panel, so the two never share a
## section kind: `truth` is the world's own record, `belief` is what the resident
## holds, and a fact's canonical value is in neither, because facts are authored
## content rather than live state. That gap is reported as a gap.

## How many events the panel shows. The log is bounded and this is a panel, not a
## history screen: the investigation screen owns the full chain.
const MAX_EVENTS := 5
const NEED_FULL := 1000


## The cast, in a stable order, taken from the live world rather than from content.
func resident_ids(sim: EchoSim) -> Array:
	var out: Array = []
	if sim == null:
		return out
	for resident_id in sim.world().residents.keys():
		out.append(String(resident_id))
	out.sort()
	return out


## Everything the panel draws for one resident, as data. The renderer decides how
## truth and belief look; this decides what is true of the simulation.
func view(sim: EchoSim, resident_id: String) -> Dictionary:
	if sim == null:
		return {"ok": false, "reason": "there is no simulation to inspect"}
	var world: WorldState = sim.world()
	if not world.residents.has(resident_id):
		return {"ok": false, "reason": "this world has no resident '%s'" % resident_id}
	var sections: Array = [
		_location(sim, world, resident_id),
		_holdings(world, resident_id),
		_needs(world, resident_id),
		_beliefs(sim, resident_id),
		_events(sim, resident_id),
	]
	return {
		"ok": true,
		"resident": resident_id,
		"sections": sections,
		"gaps": _gaps(),
	}


func _location(sim: EchoSim, world: WorldState, resident_id: String) -> Dictionary:
	var row: Dictionary = world.residents[resident_id]
	var space := String(row.get("space", ""))
	var here: Array = sim.q_contents(space) if space != "" else []
	var rows: Array = []
	if space == "":
		rows.append(_row("space", "none recorded", "the world holds no space for this resident"))
	else:
		rows.append(_row("space", space, ""))
		rows.append(_row("objects here", "%d" % here.size(), "from q_contents, not a count the panel keeps"))
	return _section("location", "truth", "Where they are", rows, "the world records no space for this resident")


func _holdings(world: WorldState, resident_id: String) -> Dictionary:
	var held: Array = []
	for object_id in world.objects.keys():
		if String(world.objects[object_id].get("holder", "")) == resident_id:
			held.append(String(object_id))
	held.sort()
	var rows: Array = []
	for object_id in held:
		rows.append(_row("holding", object_id, "version %d" % int(world.objects[object_id].get("version", 0))))
	return _section("holdings", "truth", "What they hold", rows, "holds nothing")


func _needs(world: WorldState, resident_id: String) -> Dictionary:
	var needs: Dictionary = world.residents[resident_id].get("needs", {})
	var kinds: Array = needs.keys()
	kinds.sort()
	var rows: Array = []
	for kind in kinds:
		var need: Dictionary = needs[kind]
		var moved := int(need.get("last_update_t", 0))
		rows.append(_row(String(kind), "%d / %d" % [int(need.get("value", 0)), NEED_FULL],
			"unchanged since the day began" if moved == 0 else "last moved at t=%d" % moved))
	return _section("needs", "truth", "What they need", rows, "the world records no needs for this resident")


func _beliefs(sim: EchoSim, resident_id: String) -> Dictionary:
	var rows: Array = []
	var at_load := 0
	var learned := 0
	for belief in sim.q_beliefs(resident_id):
		var note := "confidence %d%%" % int(round(float(belief.get("confidence_milli", 0)) / 10.0))
		var source := String(belief.get("source", ""))
		if source != "":
			note += " · from %s" % source
		if bool(belief.get("distorted", false)):
			note += " · the simulation marks this one distorted: it is not what happened"
		# A belief the cast was given at load and a belief a resident came to during the
		# day are different things to a player, so they are tagged rather than only
		# described: the second kind is what the day is for.
		var from_load := source == "authored"
		if from_load:
			at_load += 1
		else:
			learned += 1
		var row := _row(String(belief.get("fact", "")), _value_word(belief.get("value", null)), note)
		row["tag"] = "held at load" if from_load else "learned"
		rows.append(row)
	rows.sort_custom(func(a, b): return String(a["label"]) < String(b["label"]))
	var section := _section("beliefs", "belief", "What they believe", rows, "holds no beliefs yet")
	section["subtitle"] = "%d held at load, %d learned since the day began" % [at_load, learned]
	return section


func _events(sim: EchoSim, resident_id: String) -> Dictionary:
	var found: Array = sim.q_events({"actor": resident_id})
	var rows: Array = []
	var first := maxi(0, found.size() - MAX_EVENTS)
	for i in range(first, found.size()):
		var record: Dictionary = found[i]
		rows.append(_row("t=%d" % int(record.get("t", 0)), String(record.get("text", "")),
			String(record.get("type", ""))))
	return _section("events", "truth", "The last events that touched them", rows,
		"no event has touched this resident yet, so there is nothing to show rather than empty rows")


## What the panel cannot show, and why. Written as data so the screen prints it
## instead of a reader assuming a blank means zero.
func _gaps() -> Array:
	return [
		{"what": "what is actually true of a fact",
			"why": "a fact's canonical value is authored content, not live state, so this panel shows the resident's value and the simulation's own distorted flag rather than claiming the truth"},
		{"what": "a resident's display name",
			"why": "names come from content and are not carried in the world state, so the panel names residents by id"},
		{"what": "the decision behind an action",
			"why": "q_decision has no rows until the decision layer lands, so nothing here explains why a resident chose"},
	]


## `id` is what the section is, `kind` is which side of the wall it belongs to: the
## renderer styles by kind, a reader and a test find it by id.
func _section(id: String, kind: String, title: String, rows: Array, empty_note: String) -> Dictionary:
	return {"id": id, "kind": kind, "title": title, "subtitle": "", "rows": rows, "empty_note": empty_note}


func _row(label: String, value: String, note: String) -> Dictionary:
	return {"label": label, "value": value, "note": note, "tag": ""}


func _value_word(value: Variant) -> String:
	if typeof(value) == TYPE_BOOL:
		return "true" if value else "false"
	return str(value)
