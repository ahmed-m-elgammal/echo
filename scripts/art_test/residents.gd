class_name Residents
extends RefCounted
## The three residents of the corner: a woman walking with a paper bag, the
## shopkeeper in his doorway, and a person sitting at a cafe table with a phone.
## Each one is a rig, so the same figure can be posed or animated later.

static func build(iso: IsoBuilder, layer: Node2D) -> Array:
	var u := iso.unit
	var out: Array = []
	var woman := _woman(u)
	woman.scale = Vector2(1.0, 1.0)
	woman.position = iso.pt(-1.0, 1.0, 0.0)
	layer.add_child(woman)
	iso.add_box_shadow(-1.2, 0.8, 0.0, -0.8, 1.2, 1.75)
	out.append(woman)
	var keeper := _keeper(u)
	keeper.scale = Vector2(1.0, 1.0)
	keeper.position = iso.pt(-0.4, 0.1, 0.0)
	layer.add_child(keeper)
	iso.add_box_shadow(-0.6, -0.1, 0.0, -0.2, 0.3, 1.7)
	out.append(keeper)
	var sitter := _sitter(u)
	sitter.scale = Vector2(1.0, 1.0)
	sitter.position = iso.pt(0.57, -0.73, 0.0)
	layer.add_child(sitter)
	iso.add_box_shadow(0.37, -0.93, 0.0, 0.77, -0.53, 1.2)
	out.append(sitter)
	return out


static func _woman(u: float) -> ResidentFigure:
	var f := ResidentFigure.new(u)
	var leg_l := f.pivot(f, Vector2(-0.07 * u, -0.52 * u))
	var leg_r := f.pivot(f, Vector2(0.07 * u, -0.52 * u))
	for leg in [leg_l, leg_r]:
		f.shape(leg, PackedVector2Array([
			Vector2(-0.06 * u, 0.0), Vector2(0.06 * u, 0.0),
			Vector2(0.055 * u, 0.5 * u), Vector2(-0.055 * u, 0.5 * u),
		]), ArtPalette.JEANS)
		f.shape(leg, PackedVector2Array([
			Vector2(-0.07 * u, 0.46 * u), Vector2(0.1 * u, 0.46 * u),
			Vector2(0.12 * u, 0.55 * u), Vector2(-0.08 * u, 0.55 * u),
		]), ArtPalette.SHOE)
	f.legs = [leg_l, leg_r]
	f.shape(f.torso, PackedVector2Array([
		Vector2(-0.2 * u, -1.42 * u), Vector2(0.21 * u, -1.42 * u),
		Vector2(0.24 * u, -0.8 * u), Vector2(0.3 * u, -0.52 * u),
		Vector2(-0.28 * u, -0.52 * u), Vector2(-0.24 * u, -0.8 * u),
	]), ArtPalette.COAT)
	_rim(f, [Vector2(-0.2 * u, -1.42 * u), Vector2(-0.24 * u, -0.8 * u), Vector2(-0.28 * u, -0.52 * u)], u)
	f.shape(f.torso, PackedVector2Array([
		Vector2(-0.06 * u, -1.44 * u), Vector2(0.08 * u, -1.44 * u),
		Vector2(0.09 * u, -1.3 * u), Vector2(-0.05 * u, -1.3 * u),
	]), ArtPalette.SKIN)
	var arm := f.pivot(f.torso, Vector2(0.17 * u, -1.34 * u))
	f.shape(arm, PackedVector2Array([
		Vector2(-0.05 * u, 0.0), Vector2(0.05 * u, 0.0),
		Vector2(0.045 * u, 0.4 * u), Vector2(-0.045 * u, 0.4 * u),
	]), ArtPalette.COAT)
	f.disc_part(arm, Vector2(0.0, 0.42 * u), 0.05 * u, ArtPalette.SKIN, 12)
	f.arms = [arm]
	f.box_part(f.torso, Vector2(0.27 * u, -0.86 * u), 0.24 * u, 0.3 * u, ArtPalette.BAG)
	f.disc_part(f.torso, Vector2(0.21 * u, -1.02 * u), 0.06 * u, ArtPalette.PRODUCE_GREEN, 10)
	f.disc_part(f.torso, Vector2(0.32 * u, -1.02 * u), 0.06 * u, ArtPalette.LEAF, 10)
	f.disc_part(f.torso, Vector2(0.04 * u, -1.6 * u), 0.135 * u, ArtPalette.SKIN, 20)
	f.disc_part(f.torso, Vector2(-0.03 * u, -1.64 * u), 0.145 * u, ArtPalette.HAIR, 20)
	f.disc_part(f.torso, Vector2(-0.14 * u, -1.5 * u), 0.09 * u, ArtPalette.HAIR, 14)
	f.shape(f.torso, PackedVector2Array([
		Vector2(-0.02 * u, -1.42 * u), Vector2(0.12 * u, -1.44 * u),
		Vector2(0.1 * u, -1.52 * u), Vector2(-0.06 * u, -1.5 * u),
	]), ArtPalette.HAIR)
	return f


static func _keeper(u: float) -> ResidentFigure:
	var f := ResidentFigure.new(u)
	for x in [-0.09, 0.09]:
		f.shape(f.torso, PackedVector2Array([
			Vector2((x - 0.055) * u, -0.72 * u), Vector2((x + 0.055) * u, -0.72 * u),
			Vector2((x + 0.05) * u, 0.0), Vector2((x - 0.05) * u, 0.0),
		]), ArtPalette.SHIRT)
	f.shape(f.torso, PackedVector2Array([
		Vector2(-0.19 * u, -1.4 * u), Vector2(0.19 * u, -1.4 * u),
		Vector2(0.22 * u, -0.7 * u), Vector2(-0.22 * u, -0.7 * u),
	]), ArtPalette.SHIRT)
	_rim(f, [Vector2(-0.19 * u, -1.4 * u), Vector2(-0.22 * u, -0.7 * u)], u)
	f.shape(f.torso, PackedVector2Array([
		Vector2(-0.13 * u, -1.24 * u), Vector2(0.13 * u, -1.24 * u),
		Vector2(0.17 * u, -0.55 * u), Vector2(-0.17 * u, -0.55 * u),
	]), ArtPalette.APRON)
	f.shape(f.torso, PackedVector2Array([
		Vector2(0.1 * u, -1.32 * u), Vector2(0.34 * u, -1.02 * u),
		Vector2(0.28 * u, -0.94 * u), Vector2(0.04 * u, -1.24 * u),
	]), ArtPalette.SHIRT)
	f.disc_part(f.torso, Vector2(0.3 * u, -1.0 * u), 0.05 * u, ArtPalette.SKIN, 12)
	f.disc_part(f.torso, Vector2(0.0, -1.55 * u), 0.13 * u, ArtPalette.SKIN, 20)
	f.disc_part(f.torso, Vector2(-0.02 * u, -1.6 * u), 0.14 * u, ArtPalette.HAIR_GREY, 20)
	f.box_part(f.torso, Vector2(0.02 * u, -1.66 * u), 0.3 * u, 0.06 * u, ArtPalette.HAIR_GREY)
	f.box_part(f.torso, Vector2(0.42 * u, -0.92 * u), 0.28 * u, 0.05 * u, ArtPalette.TABLE)
	f.disc_part(f.torso, Vector2(0.44 * u, -0.95 * u), 0.06 * u, ArtPalette.TRIM, 12)
	return f


static func _sitter(u: float) -> ResidentFigure:
	var f := ResidentFigure.new(u)
	f.shape(f.torso, PackedVector2Array([
		Vector2(-0.02 * u, -0.5 * u), Vector2(0.36 * u, -0.52 * u),
		Vector2(0.36 * u, -0.38 * u), Vector2(-0.02 * u, -0.36 * u),
	]), ArtPalette.JEANS)
	f.shape(f.torso, PackedVector2Array([
		Vector2(0.24 * u, -0.5 * u), Vector2(0.38 * u, -0.5 * u),
		Vector2(0.38 * u, 0.0), Vector2(0.24 * u, 0.0),
	]), ArtPalette.JEANS)
	f.box_part(f.torso, Vector2(0.34 * u, -0.02 * u), 0.2 * u, 0.08 * u, ArtPalette.SHOE)
	_rim(f, [Vector2(-0.06 * u, -1.06 * u), Vector2(-0.14 * u, -0.5 * u)], u)
	f.shape(f.torso, PackedVector2Array([
		Vector2(-0.14 * u, -0.5 * u), Vector2(0.16 * u, -0.5 * u),
		Vector2(0.2 * u, -1.02 * u), Vector2(-0.06 * u, -1.06 * u),
	]), ArtPalette.JACKET)
	f.shape(f.torso, PackedVector2Array([
		Vector2(0.12 * u, -0.96 * u), Vector2(0.3 * u, -0.9 * u),
		Vector2(0.32 * u, -0.78 * u), Vector2(0.14 * u, -0.84 * u),
	]), ArtPalette.JACKET)
	f.disc_part(f.torso, Vector2(0.24 * u, -0.78 * u), 0.05 * u, ArtPalette.SKIN, 12)
	f.box_part(f.torso, Vector2(0.3 * u, -0.8 * u), 0.11 * u, 0.16 * u, ArtPalette.DOOR)
	# A narrow neck under a lifted head: the notch is what keeps the head from
	# merging into the shoulder line in silhouette.
	f.box_part(f.torso, Vector2(0.08 * u, -1.16 * u), 0.08 * u, 0.3 * u, ArtPalette.SKIN)
	f.disc_part(f.torso, Vector2(0.1 * u, -1.44 * u), 0.11 * u, ArtPalette.SKIN, 20)
	f.disc_part(f.torso, Vector2(0.06 * u, -1.49 * u), 0.12 * u, ArtPalette.HAIR, 20)
	return f


## A 2 pt warm edge on the side of a figure that faces the dark shop interior,
## so the outline does not dissolve into it.
static func _rim(f: ResidentFigure, points: Array, u: float) -> void:
	var line := Line2D.new()
	line.width = 0.024 * u
	line.default_color = ArtPalette.WARM_LIGHT
	line.antialiased = false
	var pts := PackedVector2Array()
	for p in points:
		pts.append(p)
	line.points = pts
	f.torso.add_child(line)
