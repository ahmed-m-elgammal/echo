class_name CornerProps
extends RefCounted
## Street furniture: the tree, the lamp post, produce crates, planters, cafe
## tables and chairs. All geometry; the night flag swaps a few emissive pieces.

const TREE := Vector2(0.35, -4.5)


static func build(iso: IsoBuilder, layer: Node2D, night: bool) -> void:
	iso.root = layer
	_tree(iso, layer)
	_lamp(iso, layer, night)
	_crates(iso, layer)
	_planters(iso, layer)
	_tables(iso, layer, night)


static func _tree(iso: IsoBuilder, layer: Node2D) -> void:
	var u := iso.unit
	var foot := iso.pt(TREE.x, TREE.y, 0.0)
	var top := foot + Vector2(0.2 * u, -4.4 * u)
	iso.add_poly(PackedVector2Array([
		foot + Vector2(-0.2 * u, 0.0), foot + Vector2(0.22 * u, 0.0),
		top + Vector2(0.12 * u, 0.5 * u), top + Vector2(-0.09 * u, 0.5 * u),
	]), ArtPalette.TRUNK, layer)
	iso.add_line(PackedVector2Array([top + Vector2(0.08 * u, 0.4 * u), top + Vector2(0.85 * u, -0.2 * u)]), ArtPalette.TRUNK, 0.11 * u, layer)
	iso.add_line(PackedVector2Array([top + Vector2(0.0, 0.3 * u), top + Vector2(-0.75 * u, -0.35 * u)]), ArtPalette.TRUNK, 0.09 * u, layer)
	var blobs := [
		[Vector2(-0.85, 0.1), 0.8, ArtPalette.LEAF_DARK],
		[Vector2(0.8, 0.0), 0.85, ArtPalette.LEAF_DARK],
		[Vector2(-0.1, -0.45), 1.0, ArtPalette.LEAF],
		[Vector2(-0.75, -0.8), 0.8, ArtPalette.LEAF],
		[Vector2(0.65, -0.85), 0.78, ArtPalette.LEAF],
		[Vector2(0.0, -1.2), 0.85, ArtPalette.LEAF_LIGHT],
		[Vector2(-0.8, -1.5), 0.62, ArtPalette.LEAF],
		[Vector2(0.7, -1.6), 0.6, ArtPalette.LEAF_LIGHT],
		[Vector2(-0.1, -1.95), 0.66, ArtPalette.LEAF_LIGHT],
	]
	for b in blobs:
		var c: Vector2 = top + Vector2(b[0].x * u, b[0].y * u)
		iso.disc(c, float(b[1]) * u, b[2], 22, layer)


static func _lamp(iso: IsoBuilder, layer: Node2D, night: bool) -> void:
	var u := iso.unit
	var foot := iso.pt(-5.2, 1.4, 0.0)
	iso.add_box(-5.4, 1.2, 0.0, -5.0, 1.6, 0.32, ArtPalette.LAMP_POST)
	var top := foot + Vector2(0.0, -3.5 * u)
	iso.add_line(PackedVector2Array([foot + Vector2(0.0, -0.3 * u), top]), ArtPalette.LAMP_POST, 0.17 * u, layer)
	iso.add_line(PackedVector2Array([top + Vector2(0.0, 0.5 * u), top + Vector2(0.42 * u, 0.62 * u)]), ArtPalette.LAMP_POST, 0.12 * u, layer)
	var head := top + Vector2(0.42 * u, 0.66 * u)
	iso.add_poly(PackedVector2Array([
		head + Vector2(-0.26 * u, 0.0), head + Vector2(0.26 * u, 0.0),
		head + Vector2(0.16 * u, 0.42 * u), head + Vector2(-0.16 * u, 0.42 * u),
	]), ArtPalette.LAMP_GLOW if night else ArtPalette.TRIM, layer)
	iso.add_line(PackedVector2Array([head + Vector2(-0.3 * u, 0.42 * u), head + Vector2(0.3 * u, 0.42 * u)]), ArtPalette.LAMP_POST, 0.1 * u, layer)
	if night:
		iso.disc(head + Vector2(0.0, 0.2 * u), 0.95 * u, Color(1.0, 0.85, 0.5, 0.16), 26, layer)
		iso.disc(head + Vector2(0.0, 0.2 * u), 0.55 * u, Color(1.0, 0.88, 0.58, 0.18), 24, layer)


static func _crates(iso: IsoBuilder, layer: Node2D) -> void:
	var crates := [
		[-2.45, 0.3, 0.0, 0.85, ArtPalette.PRODUCE_ORANGE],
		[-1.55, 0.3, 0.0, 0.85, ArtPalette.PRODUCE_RED],
		[-2.45, 1.35, 0.0, 0.8, ArtPalette.PRODUCE_GREEN],
		[-1.62, 0.45, 0.85, 0.7, ArtPalette.PRODUCE_ORANGE],
	]
	for c in crates:
		var x: float = c[0]
		var y: float = c[1]
		var z: float = c[2]
		var h: float = c[3]
		iso.add_box(x, y, z, x + 0.8, y + 0.6, z + h, ArtPalette.CRATE, true)
		iso.add_box(x + 0.04, y + 0.04, z + h, x + 0.76, y + 0.56, z + h + 0.1, ArtPalette.CRATE_DARK)
		var i := 0
		while i < 6:
			var fx := x + 0.12 + float(i % 3) * 0.28
			var fy := y + 0.14 + float(i / 3) * 0.3
			iso.ground_disc(fx, fy, 0.12, c[4], 14, layer)
			i += 1
	iso.ground_disc(-1.3, 1.55, 0.11, ArtPalette.PRODUCE_RED, 14, layer)


static func _planters(iso: IsoBuilder, layer: Node2D) -> void:
	for spot in [Vector2(-6.4, 0.5), Vector2(-4.0, 0.5), Vector2(-3.1, 0.55), Vector2(0.35, -2.6)]:
		var p: Vector2 = spot
		iso.add_box(p.x - 0.2, p.y - 0.2, 0.0, p.x + 0.2, p.y + 0.2, 0.45, ArtPalette.CRATE_DARK, true)
		iso.disc(iso.pt(p.x, p.y, 0.95), 0.42 * iso.unit, ArtPalette.LEAF, 16, layer)
		iso.disc(iso.pt(p.x, p.y, 0.75) + Vector2(-0.22, 0.1) * iso.unit, 0.3 * iso.unit, ArtPalette.LEAF_DARK, 14, layer)


static func _tables(iso: IsoBuilder, layer: Node2D, night: bool) -> void:
	for spot in [Vector2(1.0, -2.9), Vector2(1.5, -4.15)]:
		var p: Vector2 = spot
		iso.add_box(p.x - 0.06, p.y - 0.06, 0.0, p.x + 0.06, p.y + 0.06, 0.92, ArtPalette.CHAIR, true)
		_iso_disc(iso, layer, p, 0.94, 0.36, ArtPalette.CHAIR)
		_iso_disc(iso, layer, p, 0.99, 0.38, ArtPalette.TABLE)
		if night:
			iso.disc(iso.pt(p.x, p.y, 1.25), 0.16 * iso.unit, ArtPalette.CAFE_GLOW, 12, layer)
		else:
			iso.disc(iso.pt(p.x, p.y, 1.1), 0.1 * iso.unit, ArtPalette.TRIM, 12, layer)
		_chair(iso, layer, p + Vector2(-0.62, 0.0))
		_chair(iso, layer, p + Vector2(0.62, 0.15))


static func _chair(iso: IsoBuilder, layer: Node2D, p: Vector2) -> void:
	iso.add_box(p.x - 0.17, p.y - 0.17, 0.0, p.x + 0.17, p.y + 0.17, 0.45, ArtPalette.CHAIR, true)
	iso.add_box(p.x - 0.17, p.y - 0.17, 0.45, p.x + 0.17, p.y - 0.08, 0.95, ArtPalette.CHAIR)


static func _iso_disc(iso: IsoBuilder, layer: Node2D, p: Vector2, z: float, r: float, color: Color) -> void:
	var pts := PackedVector2Array()
	var i := 0
	while i < 22:
		var a := TAU * float(i) / 22.0
		pts.append(iso.pt(p.x + r * cos(a), p.y + r * sin(a), z))
		i += 1
	iso.add_poly(pts, color, layer)
