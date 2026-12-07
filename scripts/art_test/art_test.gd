extends Control
## Art capability test. Builds the same corner three ways over one set of
## geometry and switches treatment with a shader, so the look is a material
## change and not a redraw. No simulation, no gameplay, no data files.

const IsoBuilderScript := preload("res://scripts/art_test/iso_builder.gd")
const GroundScript := preload("res://scripts/art_test/corner_ground.gd")
const BuildingsScript := preload("res://scripts/art_test/corner_buildings.gd")
const PropsScript := preload("res://scripts/art_test/corner_props.gd")
const ResidentsScript := preload("res://scripts/art_test/residents.gd")
const HudScript := preload("res://scripts/art_test/art_test_hud.gd")
const TreatmentShader := preload("res://scripts/art_test/treatment.gdshader")
const SkyShader := preload("res://scripts/art_test/sky.gdshader")

const UNIT := 160.0
const WORLD_POS := Vector2(432.0, 1360.0)

var _view: SubViewport
var _world: Node2D
var _mat: ShaderMaterial
var _hud: Control
var _figures: Array = []
var _treatment := 0
var _night := false
var _phase := 0.0


func _ready() -> void:
	_build_stage()
	_build_world()
	_build_hud()
	_push_uniforms()
	if OS.has_feature("web"):
		var q := str(JavaScriptBridge.eval(
				"window.location.search.indexOf('silhouette') >= 0"))
		print("silhouette query: ", q)
		if q == "true" or q == "1":
			_silhouette()


func _build_stage() -> void:
	var container := SubViewportContainer.new()
	container.name = "Stage"
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_mat = ShaderMaterial.new()
	_mat.shader = TreatmentShader
	container.material = _mat
	add_child(container)
	_view = SubViewport.new()
	_view.name = "Corner"
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.transparent_bg = false
	_view.size = Vector2i(720, 1558)
	container.add_child(_view)


func _build_world() -> void:
	if _world != null:
		_world.queue_free()
	_world = Node2D.new()
	_world.name = "World"
	_world.position = WORLD_POS
	_view.add_child(_world)
	var sky := ColorRect.new()
	sky.name = "Sky"
	sky.size = Vector2(_view.size)
	var sky_mat := ShaderMaterial.new()
	sky_mat.shader = SkyShader
	sky.material = sky_mat
	_view.add_child(sky)
	_view.move_child(sky, 0)
	var ground := _layer("Ground")
	var shadows := _layer("Shadows")
	var build := _layer("Buildings")
	var props := _layer("Props")
	var people := _layer("Residents")
	var iso = IsoBuilderScript.new(_world, UNIT, shadows)
	GroundScript.build(iso, ground)
	BuildingsScript.build(iso, build, _night)
	PropsScript.build(iso, props, _night)
	_figures = ResidentsScript.build(iso, people)


func _layer(layer_name: String) -> Node2D:
	var node := Node2D.new()
	node.name = layer_name
	_world.add_child(node)
	return node


func _build_hud() -> void:
	var canvas := CanvasLayer.new()
	canvas.name = "Hud"
	canvas.layer = 5
	add_child(canvas)
	_hud = HudScript.new()
	_hud.name = "Controls"
	canvas.add_child(_hud)
	_hud.option_chosen.connect(_on_option)


func _on_option(id: String) -> void:
	if id == "night":
		_night = not _night
		_build_world()
	else:
		_treatment = int(id)
	_push_uniforms()
	_hud.set_state(_treatment, _night)


func _push_uniforms() -> void:
	_mat.set_shader_parameter("treatment", _treatment)
	_mat.set_shader_parameter("night", 1.0 if _night else 0.0)


func _process(delta: float) -> void:
	_phase += delta
	if _figures.size() > 0:
		# 12 fps stepped: six keys over half a second, no interpolation
		_figures[0].walk_key(int(_phase * 12.0) % 6)


var _silhouette_on := false


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_D:
			_silhouette_on = not _silhouette_on
			_paint_silhouette(_silhouette_on)


## The art doc's distinctness test: fill every resident shape flat black and
## look at the outlines. Debug view only, behind a URL flag.
func _silhouette() -> void:
	_silhouette_on = true
	_paint_silhouette(true)


func _paint_silhouette(on: bool) -> void:
	for fig in _figures:
		_paint_black(fig, on)


func _paint_black(node: Node, on: bool) -> void:
	if node is Polygon2D:
		var poly := node as Polygon2D
		if not poly.has_meta("orig_color"):
			poly.set_meta("orig_color", poly.color)
		poly.color = Color(0, 0, 0) if on else poly.get_meta("orig_color")
	elif node is Line2D:
		var line := node as Line2D
		if not line.has_meta("orig_color"):
			line.set_meta("orig_color", line.default_color)
		line.default_color = Color(0, 0, 0) if on else line.get_meta("orig_color")
	for child in node.get_children():
		_paint_black(child, on)
