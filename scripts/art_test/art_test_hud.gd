class_name ArtTestHud
extends Control
## The art test's only UI: three treatment buttons and a day/night toggle,
## sized for a thumb. It hit-tests touch itself so the project setting that
## emulates a mouse from touch can stay off.

signal option_chosen(id: String)

const MARGIN := 26.0
const BAR_H := 138.0
const NIGHT_H := 96.0
const GAP := 16.0
const IDS := ["0", "1", "2"]

var _slots: Array = []
var _current := 0
var _night := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	build()


func build() -> void:
	for child in get_children():
		child.queue_free()
	_slots.clear()
	var vs := get_viewport_rect().size
	var width := vs.x - MARGIN * 2.0
	var bw := (width - GAP * 2.0) / 3.0
	var y0 := vs.y - MARGIN - NIGHT_H - GAP - BAR_H
	var names := ["FLAT", "PAPER", "CLAY"]
	var i := 0
	while i < 3:
		_slot(IDS[i], Rect2(MARGIN + float(i) * (bw + GAP), y0, bw, BAR_H), names[i], 40)
		i += 1
	_slot("night", Rect2(MARGIN, y0 + BAR_H + GAP, width, NIGHT_H), "NIGHT", 36)
	_refresh()


func _slot(id: String, rect: Rect2, text: String, font_size: int) -> void:
	var panel := Panel.new()
	panel.position = rect.position
	panel.size = rect.size
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(label)
	_slots.append({"id": id, "rect": rect, "panel": panel, "label": label})


func set_state(treatment: int, night: bool) -> void:
	_current = treatment
	_night = night
	_refresh()


func _refresh() -> void:
	for slot in _slots:
		var active := false
		if slot.id == "night":
			active = _night
		else:
			active = int(slot.id) == _current and not _night
		var style := StyleBoxFlat.new()
		style.corner_radius_top_left = 22
		style.corner_radius_top_right = 22
		style.corner_radius_bottom_left = 22
		style.corner_radius_bottom_right = 22
		style.border_width_left = 3
		style.border_width_right = 3
		style.border_width_top = 3
		style.border_width_bottom = 3
		if active:
			style.bg_color = Color(0.96, 0.88, 0.66, 0.95)
			style.border_color = Color(0.99, 0.95, 0.85, 0.95)
		else:
			style.bg_color = Color(0.10, 0.09, 0.12, 0.74)
			style.border_color = Color(0.96, 0.88, 0.66, 0.45)
		slot.panel.add_theme_stylebox_override("panel", style)
		slot.label.add_theme_color_override("font_color", Color(0.13, 0.11, 0.1) if active else Color(0.96, 0.92, 0.84))


func _input(event: InputEvent) -> void:
	var at := Vector2.INF
	if event is InputEventScreenTouch:
		if not event.pressed:
			return
		at = event.position
	elif event is InputEventMouseButton:
		if not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
			return
		at = event.position
	else:
		return
	for slot in _slots:
		if slot.rect.has_point(at):
			option_chosen.emit(slot.id)
			get_viewport().set_input_as_handled()
			return
