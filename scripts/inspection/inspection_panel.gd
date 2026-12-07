extends Control
## The inspection panel: one resident, read only.
##
## It reads the live simulation through InspectionPanelModel and draws what it
## gets back. It writes nothing, commits nothing, and keeps no copy of state: a
## redraw asks the simulation again. The two things it draws are deliberately
## different kinds of fact, so they never share a style: what the world records is
## grey, what the resident believes is amber and prefixed with the resident's own
## name. A reader should be able to tell them apart at a glance, because the gap
## between them is the game.
##
## This scene is its own file, with its own script, so it can be added as an
## overlay from a scene it does not own. It does not edit scenes/borough.tscn.
##
## Run it alone for a look, at the phone width:
##   godot --path . --resolution 390x844 scenes/inspection_panel.tscn -- --shot

const ContentFilesScript := preload("res://scripts/content_files.gd")
const ModelScript := preload("res://scripts/inspection/inspection_panel_model.gd")

const EPISODE := "the_missing_letter"
const SEED := 4242
## Six hours in, so the day has events and the panel is not showing an empty log.
const START_T := 21600

const BG := Color(0.07, 0.08, 0.10)
const TRUTH_BG := Color(0.12, 0.13, 0.16)
const BELIEF_BG := Color(0.21, 0.16, 0.07)
const TRUTH := Color(0.80, 0.83, 0.87)
const BELIEF := Color(0.98, 0.76, 0.35)
const DIM := Color(0.52, 0.55, 0.60)
const LEARNED := Color(1.00, 0.87, 0.48)
const AT_LOAD := Color(0.66, 0.57, 0.38)
const HEAD := Color(0.92, 0.94, 0.97)

var _sim: EchoSim
var _model: InspectionPanelModel
var _current := ""
var _body: VBoxContainer
var _tabs: HFlowContainer
var _status: Label
var _scroll: ScrollContainer
var _belief_anchor: Control


func _ready() -> void:
	_build_frame()
	_sim = _make_sim()
	if _sim == null:
		_show_problem("the simulation refused to build, so there is no state to inspect")
		return
	_model = ModelScript.new()
	var ids := _model.resident_ids(_sim)
	if ids.is_empty():
		_show_problem("the world holds no residents, so there is nobody to inspect")
		return
	_current = _first_with_a_false_belief(ids)
	_build_tabs(ids)
	_render()
	if "--shot" in OS.get_cmdline_user_args():
		_take_shot()


## Content in, simulation out: the same path the game takes, so the panel is
## reading the state a player's session would hold and not a fixture.
func _make_sim() -> EchoSim:
	var content := ContentFilesScript.read_all()
	if not content.has("schema/echo.schema.json"):
		return null
	var sim := EchoSim.create(StringName(EPISODE), SEED,
		{"content": content, "schema": String(content["schema/echo.schema.json"])})
	# The panel is a window on a day in progress, not on t=0, so it runs the world up
	# to START_T before the first redraw. This is the simulation doing the work; the
	# panel still only reads what it finds.
	sim.advance_to(START_T)
	return sim


func _first_with_a_false_belief(ids: Array) -> String:
	for resident_id in ids:
		for belief in _sim.q_beliefs(String(resident_id)):
			if bool(belief.get("distorted", false)):
				return String(resident_id)
	return String(ids[0])


func _build_frame() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_%s" % side, 12)
	add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 8)
	margin.add_child(column)
	column.add_child(_label("Inspection", HEAD, 28))
	_status = _label("", DIM, 14)
	column.add_child(_status)
	column.add_child(_label("Grey is what the world records. Amber is what the resident believes. They are not the same kind of fact, and the panel never shows one as the other.", DIM, 14))
	_tabs = HFlowContainer.new()
	_tabs.add_theme_constant_override("h_separation", 6)
	_tabs.add_theme_constant_override("v_separation", 6)
	column.add_child(_tabs)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(_scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 10)
	_scroll.add_child(_body)


func _build_tabs(ids: Array) -> void:
	for resident_id in ids:
		var button := Button.new()
		button.text = String(resident_id)
		button.add_theme_font_size_override("font_size", 15)
		button.pressed.connect(_select.bind(String(resident_id)))
		_tabs.add_child(button)


func _select(resident_id: String) -> void:
	_current = resident_id
	_render()


## Every redraw asks the simulation again. Nothing is cached, so a value that
## changed in the world shows up here without the panel being told.
func _render() -> void:
	for child in _body.get_children():
		child.queue_free()
	var episode := _sim.q_episode()
	_status.text = "%s · t=%d of %d · %s · %d residents" % [
		String(episode.get("id", "")), int(episode.get("t", 0)), int(episode.get("clock_end_t", 0)),
		String(episode.get("status", "")), _model.resident_ids(_sim).size()]
	var view := _model.view(_sim, _current)
	if not bool(view.get("ok", false)):
		_show_problem(String(view.get("reason", "no state")))
		return
	for section in view["sections"]:
		var panel := _section_panel(section)
		_body.add_child(panel)
		if String(section["id"]) == "beliefs":
			_belief_anchor = panel
	var gaps: VBoxContainer = _gap_block(view["gaps"])
	_body.add_child(gaps)


func _section_panel(section: Dictionary) -> Control:
	var is_belief := String(section["kind"]) == "belief"
	var colour := BELIEF if is_belief else TRUTH
	var panel := PanelContainer.new()
	# The wall, made visible: a belief section is amber, tinted, and marked down its
	# left edge, so no reader can take one for the world's own record at a glance.
	var style := StyleBoxFlat.new()
	style.bg_color = BELIEF_BG if is_belief else TRUTH_BG
	style.border_color = colour if is_belief else Color(0.30, 0.33, 0.38)
	style.border_width_left = 3
	style.content_margin_left = 10
	style.content_margin_right = 8
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	style.corner_radius_top_right = 6
	style.corner_radius_bottom_right = 6
	panel.add_theme_stylebox_override("panel", style)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)
	var title := String(section["title"])
	box.add_child(_label(("%s believes" % _current) if is_belief else title, colour, 19))
	var subtitle := String(section.get("subtitle", ""))
	if subtitle != "":
		box.add_child(_label(subtitle, DIM, 13))
	var rows: Array = section["rows"]
	if rows.is_empty():
		box.add_child(_label(String(section["empty_note"]), DIM, 14))
		return panel
	for row in rows:
		box.add_child(_row_box(row, colour))
	return panel


## A row is three lines rather than two columns: at 390px a fixed label column
## clips the ids this panel exists to show, and a clipped id is worse than a
## longer row.
func _row_box(row: Dictionary, colour: Color) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 0)
	var label := _label(String(row["label"]), DIM, 15)
	# Off, not word-smart: an id is one token, and a wrapped id shows its tail while
	# its head goes missing, which is how "f_abdo_eyes" reads as "abdo_eyes".
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	box.add_child(label)
	# The tag is a second, visible axis: a belief the cast was given at load and one the
	# day taught them are different, so they are marked in the value line, not only in
	# a note a reader has to parse.
	var value_row := HBoxContainer.new()
	value_row.add_theme_constant_override("separation", 8)
	var tag := String(row.get("tag", ""))
	if tag != "":
		var chip := _label(tag.to_upper(), LEARNED if tag == "learned" else AT_LOAD, 12)
		# Off: a chip is one short line, and an autowrapping one in a tight row sets
		# itself one character per line.
		chip.autowrap_mode = TextServer.AUTOWRAP_OFF
		value_row.add_child(chip)
	var value := _label(String(row["value"]), colour, 17)
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value_row.add_child(value)
	box.add_child(value_row)
	var note := String(row["note"])
	if note != "":
		box.add_child(_label(note, DIM, 11))
	return box


func _gap_block(gaps: Array) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.add_child(_label("What this panel cannot show, and why", DIM, 15))
	for gap in gaps:
		box.add_child(_label("· %s: %s" % [String(gap["what"]), String(gap["why"])], DIM, 13))
	return box


func _show_problem(reason: String) -> void:
	for child in _body.get_children():
		child.queue_free()
	_body.add_child(_label(reason, BELIEF, 16))


func _label(text: String, colour: Color, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", colour)
	label.add_theme_font_size_override("font_size", size)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label


## Two frames: the first settles layout, the second draws it. A second shot scrolls to
## the belief section, because the split between the world's record and the resident's
## beliefs is the thing worth looking at and it does not fit above the fold at a size a
## person can read.
func _take_shot() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	if not _save_shot("inspection_panel.png"):
		return
	if _belief_anchor != null and _scroll != null:
		# ensure_control_visible, not a hand-computed offset: the offset is not laid out
		# yet at the moment the first frame is drawn.
		_scroll.ensure_control_visible(_belief_anchor)
		for i in 3:
			await get_tree().process_frame
		_save_shot("inspection_panel_beliefs.png")
	get_tree().quit(0)


func _save_shot(name: String) -> bool:
	var image := get_viewport().get_texture().get_image()
	if image == null:
		printerr("no viewport image: this build cannot render a screenshot")
		get_tree().quit(1)
		return false
	var path := OS.get_user_data_dir().path_join(name)
	image.save_png(path)
	print("shot: %s" % path)
	return true
