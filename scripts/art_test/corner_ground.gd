class_name CornerGround
extends RefCounted
## The street corner floor: asphalt, the L-shaped sidewalk, the curb and the
## crosswalk. Ground is drawn first, so everything else layers over it.

const WALK := 2.3


static func build(iso: IsoBuilder, layer: Node2D) -> void:
	iso.root = layer
	iso.add_poly(PackedVector2Array([
		iso.pt(-18.0, -18.0), iso.pt(14.0, -18.0), iso.pt(14.0, 14.0), iso.pt(-18.0, 14.0),
	]), ArtPalette.ROAD)
	_add_crosswalk(iso, layer)
	_add_sidewalk(iso, layer)
	_add_joints(iso, layer)


static func _add_sidewalk(iso: IsoBuilder, layer: Node2D) -> void:
	iso.add_poly(PackedVector2Array([
		iso.pt(-6.8, 0.0), iso.pt(0.0, 0.0), iso.pt(0.0, -6.8),
		iso.pt(WALK, -6.8), iso.pt(WALK, WALK), iso.pt(-6.8, WALK),
	]), ArtPalette.SIDEWALK)
	# curb: a raised lip along both street edges, with its own lit top face
	iso.add_box(-6.8, WALK, 0.0, WALK, WALK + 0.22, 0.15, ArtPalette.CURB)
	iso.add_box(WALK, -6.8, 0.0, WALK + 0.22, WALK, 0.15, ArtPalette.CURB)
	# the corner of the kerb, chamfered so it does not read as a sharp cross
	iso.add_poly(PackedVector2Array([
		iso.pt(WALK + 0.22, WALK - 0.4, 0.15), iso.pt(WALK + 0.22, WALK, 0.15),
		iso.pt(WALK - 0.4, WALK + 0.22, 0.15), iso.pt(WALK, WALK + 0.22, 0.15),
	]), ArtPalette.CURB)


static func _add_joints(iso: IsoBuilder, layer: Node2D) -> void:
	var ink := Color(ArtPalette.SIDEWALK_JOINT.r, ArtPalette.SIDEWALK_JOINT.g, ArtPalette.SIDEWALK_JOINT.b, 0.85)
	var x := -6.6
	while x < WALK - 0.1:
		iso.add_line(PackedVector2Array([iso.pt(x, 0.06), iso.pt(x, WALK - 0.06)]), ink, 2.0, layer)
		x += 1.15
	var y := -6.6
	while y < WALK - 0.1:
		iso.add_line(PackedVector2Array([iso.pt(0.06, y), iso.pt(WALK - 0.06, y)]), ink, 2.0, layer)
		y += 1.15
	var z := 0.0
	while z < WALK - 0.1:
		iso.add_line(PackedVector2Array([iso.pt(-6.6, z), iso.pt(0.0, z)]), ink, 2.0, layer)
		z += 1.15


static func _add_crosswalk(iso: IsoBuilder, layer: Node2D) -> void:
	var i := 0
	while i < 6:
		var x0 := -6.2 + float(i) * 1.05
		iso.add_poly(PackedVector2Array([
			iso.pt(x0, WALK + 0.7), iso.pt(x0 + 0.6, WALK + 0.7),
			iso.pt(x0 + 0.6, WALK + 2.9), iso.pt(x0, WALK + 2.9),
		]), ArtPalette.ROAD_MARK)
		i += 1
