extends Node
## The inspection panel's toggle. This is the only thing the game has to know about
## the panel: an autoload line, and then the panel is there when a developer asks for
## it and gone when they do not.
##
## It is not always on top. A full-rect overlay that never leaves hides the street, and
## the street is where the game happens, so the panel is a thing you open, look at, and
## close: F1 on a desktop, three fingers held on a phone or an iPad.
##
## The panel is added to the tree root rather than to this node, because autoloads come
## before the main scene and a child of one would draw underneath it.

const PANEL := preload("res://scenes/inspection_panel.tscn")
const TOGGLE_KEY := KEY_F1
const TOGGLE_FINGERS := 3

var _panel: Control
var _touches := {}


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == TOGGLE_KEY:
		toggle()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventScreenTouch:
		# A phone has no F1, so three fingers held at once is the same request. Counting
		# down-touches rather than checking a gesture keeps it honest about what a player
		# is doing: the panel opens on the third finger and nothing else moves.
		if event.pressed:
			_touches[event.index] = true
			if _touches.size() >= TOGGLE_FINGERS:
				_touches.clear()
				toggle()
				get_viewport().set_input_as_handled()
		else:
			_touches.erase(event.index)


## Open or close the panel. Idempotent in both directions, so a double tap on the key
## does not stack two panels, each with its own simulation.
func toggle() -> void:
	if is_open():
		_panel.queue_free()
		_panel = null
		return
	_panel = PANEL.instantiate()
	get_tree().root.add_child(_panel)
	_panel.set_anchors_preset(Control.PRESET_FULL_RECT)


func is_open() -> bool:
	return _panel != null and is_instance_valid(_panel) and _panel.is_inside_tree()
