extends Control
## Presentation only. It reads a world state, draws it, and forwards taps into
## it. No simulation rules live here.

const WorldStateScript := preload("res://sim/world_state.gd")
const SAVE_PATH := "user://echo_pipeline_state.json"

@onready var _bg: ColorRect = $Bg
@onready var _taps_label: Label = $Layout/Taps
@onready var _state_label: Label = $Layout/State
@onready var _storage_label: Label = $Layout/Storage

var _world: RefCounted
var _storage_note := "storage: fresh session"


func _ready() -> void:
	_world = WorldStateScript.new(1337)
	_load_state()
	_render()


func _input(event: InputEvent) -> void:
	var tapped := false
	if event is InputEventScreenTouch:
		tapped = event.pressed
	elif event is InputEventMouseButton:
		tapped = event.pressed and event.button_index == MOUSE_BUTTON_LEFT
	if not tapped:
		return
	_world.tap()
	_save_state()
	_render()


func _render() -> void:
	_taps_label.text = "taps: %d" % _world.taps
	_state_label.text = "tick %d   checksum %d   seed %d" % [
		_world.tick, _world.checksum, _world.world_seed,
	]
	_storage_label.text = _storage_note
	_bg.color = Color.from_hsv(fmod(float(_world.tick) * 0.07, 1.0), 0.45, 0.18)


func _save_state() -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		_storage_note = "storage: unavailable (%s)" % error_string(FileAccess.get_open_error())
		return
	file.store_string(JSON.stringify(_world.to_dict()))
	file.close()
	_storage_note = "storage: saved"


func _load_state() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		_storage_note = "storage: fresh session"
		return
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if file == null:
		_storage_note = "storage: unreadable (%s)" % error_string(FileAccess.get_open_error())
		return
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		_storage_note = "storage: save was not valid JSON"
		return
	if not _world.from_dict(parsed):
		_storage_note = "storage: save from another version, starting fresh"
		return
	_storage_note = "storage: restored from previous session"
