class_name ResidentFigure
extends Node2D
## A resident on a cut-out rig: flat polygon parts hanging off small Node2D
## pivots, so a limb is rotated and never redrawn. Origin is at the feet.

var unit: float
var torso: Node2D
var legs: Array = []
var arms: Array = []


func _init(p_unit: float) -> void:
	unit = p_unit
	torso = Node2D.new()
	add_child(torso)


func pivot(parent: Node2D, pos: Vector2) -> Node2D:
	var node := Node2D.new()
	node.position = pos
	parent.add_child(node)
	return node


func shape(parent: Node2D, points: PackedVector2Array, color: Color) -> Polygon2D:
	var poly := Polygon2D.new()
	poly.polygon = points
	poly.color = color
	parent.add_child(poly)
	return poly


func disc_part(parent: Node2D, center: Vector2, r: float, color: Color, seg := 18) -> Polygon2D:
	var pts := PackedVector2Array()
	var i := 0
	while i < seg:
		var a := TAU * float(i) / float(seg)
		pts.append(center + Vector2(cos(a), sin(a)) * r)
		i += 1
	return shape(parent, pts, color)


func box_part(parent: Node2D, center: Vector2, w: float, h: float, color: Color) -> Polygon2D:
	var hw := w * 0.5
	var hh := h * 0.5
	return shape(parent, PackedVector2Array([
		center + Vector2(-hw, -hh), center + Vector2(hw, -hh),
		center + Vector2(hw, hh), center + Vector2(-hw, hh),
	]), color)


## Six keys of a walk cycle, stepped: contact, down, passing, then the same
## three mirrored. Shared by the whole cast; a resident differs only by stride
## and bob, which are numbers, not a new animation.
const WALK_KEYS := [
	[-0.42, 0.42, -0.010],
	[-0.24, 0.24, -0.035],
	[0.0, 0.0, 0.0],
	[0.42, -0.42, -0.010],
	[0.24, -0.24, -0.035],
	[0.0, 0.0, 0.0],
]

var stride := 1.0
var bob := 1.0


func walk_key(frame: int) -> void:
	var key: Array = WALK_KEYS[frame % 6]
	if legs.size() >= 2:
		legs[0].rotation = float(key[0]) * stride
		legs[1].rotation = float(key[1]) * stride
	if arms.size() >= 1:
		arms[0].rotation = -float(key[0]) * 0.62 * stride
	if arms.size() >= 2:
		arms[1].rotation = -float(key[1]) * 0.62 * stride
	torso.position = Vector2(0.0, float(key[2]) * bob * unit)
