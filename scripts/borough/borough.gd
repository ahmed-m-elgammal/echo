extends Control
## The borough street: the five locations and the seven residents of Haret
## el-Sabr, drawn as flat geometry. Presentation only. Which id is which
## building, and how a resident is dressed, comes from presentation.json and
## from data/world; this scene holds no name of its own.

const PRESENTATION := "res://scripts/borough/presentation.json"
const RESIDENTS := "res://data/world/residents.json"
const LOCATIONS := "res://data/world/locations.json"
const UNIT := 160.0
const VIEW := Vector2i(720, 1558)
const KERB_PX := 1330.0
const PAVE := 2.4
const UY := 0.6248693519093275
const UX := 0.8660254037844386

var _view: SubViewport
var _world: Node2D
var _hud: Control
var _buttons: Array = []
var _locations: Array = []
var _figures: Array = []
var _current := ""
var _silhouette := false


func _ready() -> void:
	var pres := _load(PRESENTATION)
	var loc_pres: Dictionary = pres.get("locations", {})
	var res_pres: Dictionary = pres.get("residents", {})
	var cast_specs: Array = []
	for row in _load(LOCATIONS).get("payload", []):
		var id := str(row["id"])
		if loc_pres.has(id):
			_locations.append({"id": id, "name": str(row["name"]), "spec": loc_pres[id]})
	for row in _load(RESIDENTS).get("payload", []):
		var rid := str(row["id"])
		if res_pres.has(rid):
			cast_specs.append(res_pres[rid])
	_build_stage()
	_build_world(cast_specs)
	_build_hud()
	if not _locations.is_empty():
		_focus(str(_locations[0]["id"]))


func _load(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("borough: cannot open %s" % path)
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


func _build_stage() -> void:
	var container := SubViewportContainer.new()
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(container)
	_view = SubViewport.new()
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.size = VIEW
	container.add_child(_view)
	var sky := ColorRect.new()
	sky.color = ArtPalette.SKY_LOW
	sky.size = Vector2(VIEW)
	sky.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_view.add_child(sky)


func _build_world(cast_specs: Array) -> void:
	_world = Node2D.new()
	_view.add_child(_world)
	var layer := Node2D.new()
	_world.add_child(layer)
	var iso := IsoBuilder.new(layer, UNIT)
	var street: Array = []
	for l in _locations:
		street.append(l["spec"])
	BoroughStreet.build(iso, layer, street)
	# shadows first, so every figure stands on top of its own
	for spec in cast_specs:
		iso.disc(iso.pt(float(spec["x"]), float(spec["y"]) + 0.08, 0.01), 0.22 * UNIT,
			Color(0.275, 0.196, 0.235, 0.3), 14, layer)
	var cast := BoroughCast.new(UNIT)
	for spec in cast_specs:
		var fig := cast.build(spec)
		fig.position = iso.pt(float(spec["x"]), float(spec["y"]), 0.0)
		layer.add_child(fig)
		_figures.append(fig)


func _build_hud() -> void:
	_hud = Control.new()
	_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hud)
	var n := _locations.size()
	var margin := 16.0
	var gap := 8.0
	var bar := 112.0
	var bw := (float(VIEW.x) - margin * 2.0 - gap * float(n - 1)) / float(n)
	var y0 := float(VIEW.y) - margin - bar
	for i in n:
		var rect := Rect2(margin + float(i) * (bw + gap), y0, bw, bar)
		var panel := Panel.new()
		panel.position = rect.position
		panel.size = rect.size
		panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hud.add_child(panel)
		var label := Label.new()
		label.text = str(_locations[i]["id"]).to_upper()
		label.add_theme_font_size_override("font_size", 24)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		panel.add_child(label)
		_buttons.append({"id": str(_locations[i]["id"]), "rect": rect, "panel": panel, "label": label})
	_refresh_hud()


func _refresh_hud() -> void:
	for b in _buttons:
		var active: bool = b["id"] == _current
		var style := StyleBoxFlat.new()
		style.corner_radius_top_left = 18
		style.corner_radius_top_right = 18
		style.corner_radius_bottom_left = 18
		style.corner_radius_bottom_right = 18
		style.border_width_left = 3
		style.border_width_right = 3
		style.border_width_top = 3
		style.border_width_bottom = 3
		if active:
			style.bg_color = Color(0.96, 0.88, 0.66, 0.95)
			style.border_color = Color(0.99, 0.95, 0.85, 0.95)
		else:
			style.bg_color = Color(0.10, 0.09, 0.12, 0.72)
			style.border_color = Color(0.96, 0.88, 0.66, 0.45)
		b["panel"].add_theme_stylebox_override("panel", style)
		b["label"].add_theme_color_override("font_color",
			Color(0.13, 0.11, 0.1) if active else Color(0.96, 0.92, 0.84))


func _focus(id: String) -> void:
	_current = id
	for l in _locations:
		if str(l["id"]) == id:
			var spec: Dictionary = l["spec"]
			var cx := (float(spec["x0"]) + float(spec["x1"])) * 0.5
			# the street recedes, so the world's y is set per location to keep
			# the kerb at the same height on screen wherever the camera is
			var py := KERB_PX - (cx + PAVE) * UY * UNIT
			_world.position = Vector2(float(VIEW.x) * 0.5 - cx * UX * UNIT, py)
	_refresh_hud()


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
	for b in _buttons:
		if (b["rect"] as Rect2).has_point(at):
			_focus(str(b["id"]))
			get_viewport().set_input_as_handled()
			return


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_D:
			_silhouette = not _silhouette
			for fig in _figures:
				_paint(fig, _silhouette)


## The art doc's distinctness test: fill every resident black and read the
## outlines. Debug view only, behind the D key.
func _paint(node: Node, on: bool) -> void:
	if node is Polygon2D:
		var poly := node as Polygon2D
		if not poly.has_meta("orig"):
			poly.set_meta("orig", poly.color)
		poly.color = Color(0, 0, 0) if on else poly.get_meta("orig")
	for child in node.get_children():
		_paint(child, on)
