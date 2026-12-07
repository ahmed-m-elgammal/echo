class_name IsoBuilder
extends RefCounted
## Isometric projection plus shape helpers for the art test. Build time only:
## it turns world boxes and walls into Polygon2D and Line2D children of one
## layer. Nothing here simulates anything; it is drawing.

const UX := 0.8660254037844386
const UY := 0.6248693519093275
const TOP_SHADE := 1.06
const SIDE_Y_SHADE := 1.0
const SIDE_X_SHADE := 0.72
const SHADOW_COLOR := Color(0.275, 0.196, 0.235, 0.40)
## Direction the late-afternoon sun travels, world space, z is up. Shadows fall
## down-screen to the right, matching the light on the lit facade.
const SUN := Vector3(0.55, -0.25, -1.25)

var unit: float
var root: Node2D
var shadow_root: Node2D


func _init(p_root: Node2D, p_unit: float, p_shadow_root: Node2D = null) -> void:
	root = p_root
	unit = p_unit
	shadow_root = p_shadow_root


func pt(x: float, y: float, z: float = 0.0) -> Vector2:
	return Vector2((x - y) * UX, (x + y) * UY - z) * unit


func shade(color: Color, k: float) -> Color:
	return Color(color.r * k, color.g * k, color.b * k, color.a)


func add_poly(points: PackedVector2Array, color: Color, layer: Node2D = null) -> Polygon2D:
	var poly := Polygon2D.new()
	poly.polygon = points
	poly.color = color
	var target := layer if layer != null else root
	target.add_child(poly)
	return poly


func add_line(points: PackedVector2Array, color: Color, width: float, layer: Node2D = null) -> Line2D:
	var line := Line2D.new()
	line.points = points
	line.default_color = color
	line.width = width
	line.joint_mode = Line2D.LINE_JOINT_ROUND
	line.begin_cap_mode = Line2D.LINE_CAP_ROUND
	line.end_cap_mode = Line2D.LINE_CAP_ROUND
	var target := layer if layer != null else root
	target.add_child(line)
	return line


func quad(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> PackedVector2Array:
	return PackedVector2Array([a, b, c, d])


## A flat rectangle on the y = const plane, facing the camera-left.
func wall_y(y: float, x0: float, x1: float, z0: float, z1: float) -> PackedVector2Array:
	return quad(pt(x0, y, z0), pt(x1, y, z0), pt(x1, y, z1), pt(x0, y, z1))


## A flat rectangle on the x = const plane, facing the camera-right.
func wall_x(x: float, y0: float, y1: float, z0: float, z1: float) -> PackedVector2Array:
	return quad(pt(x, y0, z0), pt(x, y1, z0), pt(x, y1, z1), pt(x, y0, z1))


func add_box(x0: float, y0: float, z0: float, x1: float, y1: float, z1: float, color: Color, shadow := false, roof := Color(0, 0, 0, 0)) -> void:
	add_poly(quad(pt(x1, y0, z0), pt(x1, y1, z0), pt(x1, y1, z1), pt(x1, y0, z1)), shade(color, SIDE_X_SHADE))
	add_poly(quad(pt(x0, y1, z0), pt(x1, y1, z0), pt(x1, y1, z1), pt(x0, y1, z1)), shade(color, SIDE_Y_SHADE))
	var top_color := roof if roof.a > 0.0 else shade(color, TOP_SHADE)
	add_poly(quad(pt(x0, y0, z1), pt(x1, y0, z1), pt(x1, y1, z1), pt(x0, y1, z1)), top_color)
	if shadow:
		add_box_shadow(x0, y0, z0, x1, y1, z1)


## Cast shadow of an axis-aligned box on the ground plane, from SUN.
func add_box_shadow(x0: float, y0: float, z0: float, x1: float, y1: float, z1: float, alpha := 1.0) -> void:
	if shadow_root == null:
		return
	var pts := PackedVector2Array()
	var k := 1.0 / -SUN.z
	for xs in [x0, x1]:
		for ys in [y0, y1]:
			for zs in [z0, z1]:
				var p := Vector3(xs, ys, zs)
				var q := p + SUN * (p.z * k)
				pts.append(pt(q.x, q.y, 0.0))
	var hull := convex_hull(pts)
	var c := SHADOW_COLOR
	c.a *= alpha
	add_poly(hull, c, shadow_root)


func convex_hull(points: PackedVector2Array) -> PackedVector2Array:
	var pts := Array(points)
	pts.sort_custom(func(a, b): return a.x < b.x or (a.x == b.x and a.y < b.y))
	var n := pts.size()
	if n < 3:
		return points
	var hull: Array = []
	for i in n:
		while hull.size() >= 2 and _cross(hull[-2], hull[-1], pts[i]) <= 0.0:
			hull.pop_back()
		hull.append(pts[i])
	var floor_size := hull.size() + 1
	for i in range(n - 2, -1, -1):
		while hull.size() >= floor_size and _cross(hull[-2], hull[-1], pts[i]) <= 0.0:
			hull.pop_back()
		hull.append(pts[i])
	hull.pop_back()
	var out := PackedVector2Array()
	for p in hull:
		out.append(p)
	return out


func _cross(o: Vector2, a: Vector2, b: Vector2) -> float:
	return (a - o).cross(b - o)


## A circle lying on the ground plane, so it projects to the iso ellipse.
func ground_disc(x: float, y: float, r: float, color: Color, segments := 20, layer: Node2D = null) -> Polygon2D:
	var pts := PackedVector2Array()
	for i in segments:
		var a := TAU * float(i) / float(segments)
		pts.append(pt(x + r * cos(a), y + r * sin(a), 0.0))
	return add_poly(pts, color, layer)


## A circle in screen space, for canopies and heads.
func disc(center: Vector2, r: float, color: Color, segments := 20, layer: Node2D = null) -> Polygon2D:
	var pts := PackedVector2Array()
	for i in segments:
		var a := TAU * float(i) / float(segments)
		pts.append(center + Vector2(cos(a), sin(a)) * r)
	return add_poly(pts, color, layer)


func rect(center: Vector2, w: float, h: float, color: Color, layer: Node2D = null) -> Polygon2D:
	var hw := w * 0.5
	var hh := h * 0.5
	return add_poly(quad(center + Vector2(-hw, -hh), center + Vector2(hw, -hh), center + Vector2(hw, hh), center + Vector2(-hw, hh)), color, layer)
