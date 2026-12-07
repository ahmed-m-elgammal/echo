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

const UNIT := 68.0
const WORLD_POS := Vector2(370.0, 1080.0)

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
	_phase += delta * 3.2
	if _figures.size() > 0:
		_figures[0].walk(_phase)
