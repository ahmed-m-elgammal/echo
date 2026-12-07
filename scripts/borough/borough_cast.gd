class_name BoroughCast
extends RefCounted
## A resident as flat geometry, built from one presentation spec. Everything
## that makes one recognisable at phone width, coat length, headwear, prop,
## posture, colours, is in presentation.json. This file is the drawing grammar
## and knows no names, so a new resident is a new row in the data, not a branch.

var u: float
var h: float
var shoulder := 1.0


func _init(p_unit: float) -> void:
	u = p_unit


func build(spec: Dictionary) -> Node2D:
	h = float(spec["height"])
	var fig := Node2D.new()
	var cloth := BoroughTint.named(str(spec["cloth"]))
	var accent := BoroughTint.named(str(spec["accent"]))
	var pose := str(spec.get("posture", "stand"))
	var coat := str(spec["coat"])
	shoulder = float(spec.get("shoulder", 1.0))
	if pose == "sit":
		_chair(fig, accent)
	_legs(fig, accent, pose)
	if coat == "long":
		_poly(fig, [p(-0.105, 0.5), p(0.105, 0.5), p(0.09, 0.24), p(-0.09, 0.24)], cloth)
	elif coat == "apron":
		_poly(fig, [p(-0.075, 0.46), p(0.075, 0.46), p(0.065, 0.2), p(-0.065, 0.2)], cloth)
	_torso(fig, cloth)
	_arms(fig, cloth, pose)
	_head(fig, str(spec["headwear"]), accent)
	_prop(fig, str(spec["prop"]), accent, pose)
	return fig


func p(x: float, z: float) -> Vector2:
	return Vector2(x * h, -z * h) * u


func _poly(fig: Node2D, pts: Array, color: Color) -> Polygon2D:
	var poly := Polygon2D.new()
	var packed := PackedVector2Array()
	for q in pts:
		packed.append(q)
	poly.polygon = packed
	poly.color = color
	fig.add_child(poly)
	return poly


func _disc(fig: Node2D, c: Vector2, r: float, color: Color, seg := 16) -> void:
	var pts: Array = []
	var i := 0
	while i < seg:
		var a := TAU * float(i) / float(seg)
		pts.append(c + Vector2(cos(a), sin(a)) * r)
		i += 1
	_poly(fig, pts, color)


func _arc(fig: Node2D, c: Vector2, r: float, a0: float, a1: float, seg: int, color: Color) -> void:
	var pts: Array = [c]
	var i := 0
	while i <= seg:
		var a := a0 + (a1 - a0) * float(i) / float(seg)
		pts.append(c + Vector2(cos(a), sin(a)) * r)
		i += 1
	_poly(fig, pts, color)


func _rect(fig: Node2D, c: Vector2, w: float, hh: float, color: Color) -> void:
	_poly(fig, [c + Vector2(-w * 0.5, -hh * 0.5), c + Vector2(w * 0.5, -hh * 0.5),
		c + Vector2(w * 0.5, hh * 0.5), c + Vector2(-w * 0.5, hh * 0.5)], color)


func _legs(fig: Node2D, accent: Color, pose: String) -> void:
	if pose == "sit":
		_poly(fig, [p(-0.055, 0.47), p(0.02, 0.47), p(0.16, 0.44), p(0.15, 0.36), p(0.02, 0.38), p(-0.06, 0.38)], accent)
		_poly(fig, [p(0.13, 0.42), p(0.19, 0.42), p(0.19, 0.06), p(0.13, 0.06)], accent)
		_rect(fig, p(0.16, 0.03), 0.14 * h * u, 0.05 * h * u, ArtPalette.JOINERY)
		return
	var spread := 0.0
	if pose == "lean":
		spread = 0.03
	elif pose == "wait":
		spread = 0.05
	_poly(fig, [p(-0.075, 0.47), p(-0.015, 0.47), p(-0.02 - spread, 0.03), p(-0.08 - spread, 0.03)], accent)
	_poly(fig, [p(0.015, 0.47), p(0.075, 0.47), p(0.08 + spread, 0.03), p(0.02 + spread, 0.03)], accent)
	_rect(fig, p(-0.05 - spread, 0.02), 0.1 * h * u, 0.04 * h * u, ArtPalette.JOINERY)
	_rect(fig, p(0.05 + spread, 0.02), 0.1 * h * u, 0.04 * h * u, ArtPalette.JOINERY)


func _torso(fig: Node2D, cloth: Color) -> void:
	var w := 0.085 * shoulder
	_poly(fig, [p(-w, 0.85), p(w, 0.85), p(w * 0.88, 0.44), p(-w * 0.88, 0.44)], cloth)


func _arms(fig: Node2D, cloth: Color, pose: String) -> void:
	var w := 0.085 * shoulder
	if pose == "wait":
		# hands together in front: someone waiting, not standing to attention
		_poly(fig, [p(-w - 0.012, 0.83), p(-w + 0.03, 0.83), p(-0.02, 0.55), p(-0.06, 0.53)], cloth)
		_poly(fig, [p(w - 0.03, 0.83), p(w + 0.012, 0.83), p(0.06, 0.53), p(0.02, 0.55)], cloth)
		return
	if pose == "carry":
		# both arms forward, holding what he is carrying
		_poly(fig, [p(-w, 0.83), p(-w + 0.045, 0.83), p(-0.02, 0.62), p(-0.06, 0.6)], cloth)
		_poly(fig, [p(w - 0.045, 0.83), p(w, 0.83), p(0.12, 0.62), p(0.08, 0.6)], cloth)
		return
	if pose == "text":
		# both hands in front of the chest: someone looking down at a phone
		_poly(fig, [p(-w, 0.83), p(-w + 0.045, 0.83), p(-0.005, 0.645), p(-0.05, 0.615)], cloth)
		_poly(fig, [p(w - 0.045, 0.83), p(w, 0.83), p(0.115, 0.645), p(0.07, 0.615)], cloth)
		return
	if pose == "hips":
		_poly(fig, [p(-0.08, 0.83), p(-0.16, 0.62), p(-0.1, 0.56), p(-0.06, 0.68)], cloth)
		_poly(fig, [p(0.08, 0.83), p(0.16, 0.62), p(0.1, 0.56), p(0.06, 0.68)], cloth)
		return
	_poly(fig, [p(-w - 0.01, 0.83), p(-w + 0.03, 0.83), p(-w + 0.025, 0.5), p(-w - 0.015, 0.5)], cloth)
	_poly(fig, [p(w - 0.03, 0.83), p(w + 0.01, 0.83), p(w + 0.015, 0.5), p(w - 0.025, 0.5)], cloth)


func _head(fig: Node2D, wear: String, accent: Color) -> void:
	_poly(fig, [p(-0.03, 0.88), p(0.03, 0.88), p(0.03, 0.85), p(-0.03, 0.85)], ArtPalette.SKIN)
	_disc(fig, p(0.0, 0.94), 0.072 * h * u, ArtPalette.SKIN, 18)
	match wear:
		"scarf":
			# a hood that frames the face, not a disc on top of the head
			_poly(fig, [p(-0.105, 0.83), p(-0.088, 0.96), p(-0.03, 1.025), p(0.03, 1.025),
				p(0.088, 0.96), p(0.105, 0.83), p(0.055, 0.795), p(-0.055, 0.795)], accent)
			_disc(fig, p(0.005, 0.93), 0.06 * h * u, ArtPalette.SKIN, 16)
			_poly(fig, [p(-0.11, 0.85), p(-0.05, 0.83), p(-0.055, 0.6), p(-0.115, 0.65)], accent)
		"cap":
			# a crown over the top of the head, not a disc instead of the head
			_arc(fig, p(0.0, 0.94), 0.077 * h * u, PI, TAU, 8, accent)
			_poly(fig, [p(-0.01, 0.947), p(0.15, 0.939), p(0.15, 0.916), p(-0.01, 0.911)], accent)
		"flatcap":
			# low crown and a short brim, both overlapping the head so nothing floats
			_arc(fig, p(0.0, 0.935), 0.079 * h * u, PI, TAU, 8, accent)
			_poly(fig, [p(-0.02, 0.945), p(0.155, 0.936), p(0.155, 0.914), p(-0.02, 0.906)], accent)
		"bun":
			_disc(fig, p(-0.005, 0.955), 0.078 * h * u, accent, 16)
			_disc(fig, p(-0.075, 0.99), 0.042 * h * u, accent, 12)
		"ponytail":
			_disc(fig, p(0.0, 0.955), 0.078 * h * u, accent, 16)
			_poly(fig, [p(-0.06, 0.95), p(-0.02, 0.95), p(-0.06, 0.7), p(-0.12, 0.74)], accent)
		_:
			_disc(fig, p(0.0, 0.955), 0.076 * h * u, accent, 16)


func _prop(fig: Node2D, kind: String, accent: Color, pose: String) -> void:
	match kind:
		"bolt":
			_rect(fig, p(0.17, 0.62), 0.2 * h * u, 0.075 * h * u, accent)
			_poly(fig, [p(0.06, 0.82), p(0.1, 0.82), p(0.2, 0.66), p(0.16, 0.63)], ArtPalette.SKIN)
		"clipboard":
			_rect(fig, p(0.13, 0.62), 0.12 * h * u, 0.15 * h * u, ArtPalette.TRIM)
			_poly(fig, [p(0.06, 0.82), p(0.1, 0.82), p(0.15, 0.68), p(0.11, 0.66)], ArtPalette.SKIN)
		"newspaper":
			_rect(fig, p(0.15, 0.6), 0.19 * h * u, 0.11 * h * u, ArtPalette.TRIM)
			_rect(fig, p(0.15, 0.63), 0.14 * h * u, 0.02 * h * u, ArtPalette.JOINERY)
			_poly(fig, [p(0.06, 0.82), p(0.1, 0.82), p(0.16, 0.72), p(0.12, 0.7)], ArtPalette.SKIN)
			_poly(fig, [p(0.02, 0.55), p(0.06, 0.55), p(0.09, 0.03), p(0.05, 0.03)], ArtPalette.JOINERY)
			# his chair beside him: the spot is his, not a failed attempt at sitting
			_rect(fig, p(-0.2, 0.24), 0.035 * h * u, 0.48 * h * u, ArtPalette.BRICK)
			_rect(fig, p(-0.26, 0.47), 0.15 * h * u, 0.035 * h * u, ArtPalette.BRICK)
			_rect(fig, p(-0.32, 0.24), 0.035 * h * u, 0.48 * h * u, ArtPalette.BRICK)
		"crate":
			_rect(fig, p(0.18, 0.5), 0.16 * h * u, 0.13 * h * u, ArtPalette.BRICK_SHADE)
			_disc(fig, p(0.15, 0.57), 0.03 * h * u, ArtPalette.PRODUCE_ORANGE, 10)
			_disc(fig, p(0.22, 0.57), 0.03 * h * u, ArtPalette.PRODUCE_RED, 10)
			_poly(fig, [p(0.06, 0.82), p(0.1, 0.82), p(0.16, 0.58), p(0.12, 0.56)], ArtPalette.SKIN)
		"folder":
			_rect(fig, p(0.14, 0.6), 0.13 * h * u, 0.16 * h * u, accent)
			_poly(fig, [p(0.06, 0.82), p(0.1, 0.82), p(0.16, 0.66), p(0.12, 0.64)], ArtPalette.SKIN)
			_poly(fig, [p(-0.04, 0.8), p(0.04, 0.8), p(0.03, 0.62), p(-0.03, 0.62)], ArtPalette.JOINERY)
		"phone":
			if pose == "text":
				# held in both hands at the chest: the phone is a shape against the
				# body, so the look reads even when the screen cannot
				_rect(fig, p(0.055, 0.655), 0.055 * h * u, 0.09 * h * u, ArtPalette.TRIM)
				_rect(fig, p(0.055, 0.662), 0.042 * h * u, 0.07 * h * u, ArtPalette.WARM_LIGHT)
				_disc(fig, p(-0.005, 0.615), 0.026 * h * u, ArtPalette.SKIN, 10)
				_disc(fig, p(0.115, 0.615), 0.026 * h * u, ArtPalette.SKIN, 10)
			else:
				# forearm up to the ear, for a resident who is not looking down
				_poly(fig, [p(0.06, 0.82), p(0.13, 0.83), p(0.115, 0.95), p(0.05, 0.93)], ArtPalette.SKIN)
				_rect(fig, p(0.1, 0.97), 0.042 * h * u, 0.075 * h * u, ArtPalette.JOINERY)
				_rect(fig, p(0.1, 0.975), 0.03 * h * u, 0.052 * h * u, ArtPalette.WARM_LIGHT)


func _chair(fig: Node2D, accent: Color) -> void:
	# a light chair, so a dark seated resident does not become one blob
	_rect(fig, p(-0.02, 0.2), 0.035 * h * u, 0.4 * h * u, accent)
	_rect(fig, p(0.05, 0.42), 0.2 * h * u, 0.035 * h * u, accent)
	_rect(fig, p(0.13, 0.2), 0.035 * h * u, 0.4 * h * u, accent)
