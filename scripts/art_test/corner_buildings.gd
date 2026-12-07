class_name CornerBuildings
extends RefCounted
## The three masses of the corner: the brick apartment on the left street, the
## corner shop, and the cafe on the right street. Every face is a polygon;
## windows, awnings and railings are geometry, not textures. Sized so the
## camera in art_test.gd frames the kerb at 90% and cuts the apartment.

const APT_X0 := -3.6
const APT_X1 := -1.5
const APT_H := 7.6
const BACK_Y := -3.2
const SHOP_Y0 := -1.7
const SHOP_H := 3.7
const CAFE_H := 4.2


static func build(iso: IsoBuilder, layer: Node2D, night: bool) -> void:
	iso.root = layer
	_apartment(iso, layer, night)
	_cafe(iso, layer, night)
	_shop(iso, layer, night)


static func _apartment(iso: IsoBuilder, layer: Node2D, night: bool) -> void:
	iso.add_box(APT_X0, BACK_Y, 0.0, APT_X1, 0.0, APT_H, ArtPalette.BRICK, true, ArtPalette.ROOF_TAR)
	iso.add_box(APT_X0 - 0.1, BACK_Y - 0.1, APT_H, APT_X1, 0.1, APT_H + 0.3, ArtPalette.BRICK, false, ArtPalette.ROOF_TAR)
	var z := 0.3
	while z < APT_H - 0.2:
		iso.add_line(PackedVector2Array([iso.pt(APT_X0, 0.02, z), iso.pt(APT_X1, 0.02, z)]), ArtPalette.BRICK_JOINT, 2.6, layer)
		z += 0.36
	# doorway and steps on the left street
	iso.add_poly(iso.wall_y(0.0, -3.45, -2.75, 0.0, 2.05), ArtPalette.DOOR)
	iso.add_poly(iso.wall_y(-0.01, -3.38, -2.82, 0.0, 1.9), ArtPalette.TRIM)
	iso.add_poly(iso.wall_y(-0.02, -3.33, -2.87, 0.0, 1.8), ArtPalette.DOOR)
	iso.add_box(-3.5, 0.0, 0.0, -2.7, 0.45, 0.12, ArtPalette.TRIM)
	_window_y(iso, layer, -2.5, -1.9, 0.55, 1.85, night)
	for floor_z in [2.25, 4.25, 6.05]:
		for x in [-3.5, -2.9, -2.3]:
			var lit: bool = night and floor_z > 5.0 and x < -3.0
			_window_y(iso, layer, x, x + 0.5, floor_z, floor_z + 1.05, lit)
		iso.add_box(APT_X0, 0.0, floor_z - 0.16, APT_X1, 0.12, floor_z - 0.04, ArtPalette.TRIM)
	# flank above the cafe roof
	for floor_z in [4.5, 6.1]:
		for y in [-3.0, -2.4, -1.85]:
			_window_x(iso, layer, y, y + 0.4, floor_z, floor_z + 0.9, night and floor_z > 5.0)
	# fire escape on the near corner
	for pz in [2.15, 4.15]:
		iso.add_box(-3.55, 0.0, pz, -2.95, 0.7, pz + 0.07, ArtPalette.DOOR)
		var rx := -3.53
		while rx < -2.96:
			iso.add_line(PackedVector2Array([iso.pt(rx, 0.68, pz), iso.pt(rx, 0.68, pz + 0.6)]), ArtPalette.DOOR, 3.4, layer)
			rx += 0.16
		iso.add_line(PackedVector2Array([iso.pt(-3.53, 0.68, pz + 0.6), iso.pt(-2.97, 0.68, pz + 0.6)]), ArtPalette.DOOR, 3.4, layer)
	iso.add_line(PackedVector2Array([iso.pt(-3.2, 0.66, 4.15), iso.pt(-3.5, 0.66, 2.22)]), ArtPalette.DOOR, 4.0, layer)
	iso.add_line(PackedVector2Array([iso.pt(-3.0, 0.66, 2.22), iso.pt(-3.3, 0.66, 4.15)]), ArtPalette.DOOR, 4.0, layer)


static func _shop(iso: IsoBuilder, layer: Node2D, night: bool) -> void:
	iso.add_box(APT_X1, SHOP_Y0, 0.0, 0.0, 0.0, SHOP_H, ArtPalette.SHOP_WALL, true, ArtPalette.ROOF_SHOP)
	iso.add_box(APT_X1 - 0.08, SHOP_Y0 - 0.08, SHOP_H, 0.08, 0.08, SHOP_H + 0.24, ArtPalette.SHOP_WALL, false, ArtPalette.ROOF_SHOP)
	# The shop roof is the largest single plane in the frame, so it gets an edge
	# and something standing on it. Structure, not noise.
	iso.add_box(-1.5, -0.12, SHOP_H, 0.06, 0.06, SHOP_H + 0.2, ArtPalette.BRICK_SHADE)
	iso.add_box(-0.12, SHOP_Y0, SHOP_H, 0.06, 0.06, SHOP_H + 0.2, ArtPalette.BRICK_SHADE)
	iso.add_box(-1.06, -1.26, SHOP_H, -0.62, -0.84, SHOP_H + 0.36, ArtPalette.TRIM, true, ArtPalette.JOINERY)
	iso.add_box(-1.36, -0.66, SHOP_H, -1.14, -0.44, SHOP_H + 0.52, ArtPalette.BRICK)
	iso.add_poly(iso.wall_y(-0.01, -1.44, -0.78, 0.45, 2.25), ArtPalette.GLASS)
	iso.add_poly(iso.wall_y(-0.02, -1.4, -0.82, 0.55, 2.15), ArtPalette.WINDOW_WARM)
	iso.add_poly(iso.wall_y(-0.01, -0.66, -0.12, 0.0, 2.3), ArtPalette.DOOR)
	iso.add_poly(iso.wall_y(-0.02, -0.6, -0.18, 0.08, 2.1), ArtPalette.WINDOW_WARM)
	iso.add_line(PackedVector2Array([iso.pt(-1.11, -0.03, 0.45), iso.pt(-1.11, -0.03, 2.25)]), ArtPalette.TRIM, 4.0, layer)
	iso.add_box(-1.5, 0.0, 2.35, 0.05, 0.1, 2.55, ArtPalette.TRIM)
	iso.add_poly(iso.wall_x(-0.01, -1.6, -0.9, 0.45, 2.2), ArtPalette.GLASS)
	iso.add_poly(iso.wall_x(-0.02, -1.55, -0.95, 0.55, 2.1), ArtPalette.WINDOW_WARM)
	_awning(iso, layer, 0.0, -1.52, 0.04, 3.12, 0.72, 2.78, ArtPalette.AWNING, ArtPalette.AWNING_DARK, true)
	_awning(iso, layer, 0.0, -1.62, 0.04, 3.12, 0.72, 2.78, ArtPalette.AWNING, ArtPalette.AWNING_DARK, false)
	# Structure on the shop front. The wall above the awning was one flat green
	# face and it made the whole scene read flat: a shadow line where the awning
	# meets the wall, a painted fascia with a word on it, a cornice, and a door
	# frame standing proud so the doorway reads as recessed.
	var under := iso.shade(ArtPalette.JOINERY, 0.62)
	iso.add_poly(iso.wall_y(-0.03, -1.5, 0.0, 2.74, 3.02), under)
	iso.add_poly(iso.wall_x(-0.03, -1.7, 0.0, 2.74, 3.02), under)
	# a poster panel on the side wall, so the right face is not one green plane
	iso.add_poly(iso.wall_x(-0.035, -1.56, -1.22, 1.2, 2.05), ArtPalette.TRIM)
	iso.add_poly(iso.wall_x(-0.04, -1.52, -1.26, 1.7, 1.94), ArtPalette.JOINERY)
	iso.add_poly(iso.wall_x(-0.04, -1.5, -1.28, 1.28, 1.6), ArtPalette.BRICK_SHADE)
	iso.add_poly(iso.wall_y(-0.035, -1.44, -0.06, 3.08, 3.56), ArtPalette.TRIM)
	var lx := -1.32
	while lx < -0.2:
		iso.add_poly(iso.wall_y(-0.04, lx, lx + 0.1, 3.18, 3.44), ArtPalette.JOINERY)
		lx += 0.19
	iso.add_box(-1.5, 0.0, 3.56, 0.04, 0.12, 3.66, ArtPalette.TRIM)
	iso.add_box(-0.76, 0.0, 0.0, -0.66, 0.14, 2.4, ArtPalette.TRIM)
	iso.add_box(-0.12, 0.0, 0.0, -0.02, 0.14, 2.4, ArtPalette.TRIM)
	iso.add_box(-0.8, 0.0, 2.3, 0.02, 0.16, 2.46, ArtPalette.TRIM)
	iso.add_box(-0.78, 0.0, 0.0, 0.0, 0.26, 0.07, ArtPalette.STONE)
	# a produce stall against the base, so the ground floor has something to read
	iso.add_box(-1.46, 0.0, 0.0, -0.94, 0.34, 0.7, ArtPalette.BRICK_SHADE)
	iso.add_box(-1.5, 0.0, 0.66, -0.9, 0.4, 0.74, ArtPalette.BRICK)
	iso.add_line(PackedVector2Array([iso.pt(-1.5, 0.4, 0.74), iso.pt(-0.9, 0.4, 0.74)]), ArtPalette.TRIM, 4.0, layer)
	iso.disc(iso.pt(-1.34, 0.18, 0.88), 0.095 * iso.unit, ArtPalette.PRODUCE_ORANGE, 12, layer)
	iso.disc(iso.pt(-1.17, 0.18, 0.88), 0.095 * iso.unit, ArtPalette.PRODUCE_RED, 12, layer)
	iso.disc(iso.pt(-1.0, 0.2, 0.88), 0.095 * iso.unit, ArtPalette.PRODUCE_GREEN, 12, layer)


static func _cafe(iso: IsoBuilder, layer: Node2D, night: bool) -> void:
	iso.add_box(APT_X1, BACK_Y, 0.0, 0.0, SHOP_Y0, CAFE_H, ArtPalette.CAFE_WALL, true, ArtPalette.ROOF_CAFE)
	iso.add_box(APT_X1 - 0.08, BACK_Y - 0.08, CAFE_H, 0.08, SHOP_Y0, CAFE_H + 0.26, ArtPalette.CAFE_WALL, false, ArtPalette.ROOF_CAFE)
	iso.add_poly(iso.wall_x(-0.01, -3.1, -1.85, 0.6, 2.6), ArtPalette.GLASS)
	iso.add_poly(iso.wall_x(-0.02, -3.0, -1.95, 0.72, 2.45), ArtPalette.CAFE_GLOW)
	if night:
		iso.disc(iso.pt(0.0, -2.4, 1.7), 1.5 * iso.unit, Color(1.0, 0.79, 0.54, 0.13), 26, layer)
	var y := -2.9
	while y < -1.95:
		iso.add_line(PackedVector2Array([iso.pt(-0.03, y, 0.65), iso.pt(-0.03, y, 2.55)]), ArtPalette.TRIM, 4.0, layer)
		y += 0.48
	iso.add_box(APT_X1, BACK_Y, 0.3, 0.05, SHOP_Y0, 0.45, ArtPalette.TRIM)
	_awning(iso, layer, 0.0, -3.15, -1.75, 3.3, 0.8, 2.95, ArtPalette.CAFE_AWNING, ArtPalette.CAFE_AWNING_DARK, false)


static func _window_y(iso: IsoBuilder, layer: Node2D, x0: float, x1: float, z0: float, z1: float, lit: bool) -> void:
	iso.add_poly(iso.wall_y(-0.01, x0 - 0.09, x1 + 0.09, z0 - 0.1, z1 + 0.1), ArtPalette.TRIM)
	iso.add_poly(iso.wall_y(-0.02, x0, x1, z0, z1), ArtPalette.WINDOW_WARM if lit else ArtPalette.GLASS)
	iso.add_box(x0 - 0.12, 0.0, z0 - 0.2, x1 + 0.12, 0.16, z0 - 0.08, ArtPalette.TRIM)


static func _window_x(iso: IsoBuilder, layer: Node2D, y0: float, y1: float, z0: float, z1: float, lit: bool) -> void:
	iso.add_poly(iso.wall_x(APT_X1 + 0.01, y0 - 0.09, y1 + 0.09, z0 - 0.1, z1 + 0.1), ArtPalette.TRIM)
	iso.add_poly(iso.wall_x(APT_X1 + 0.02, y0, y1, z0, z1), ArtPalette.WINDOW_WARM if lit else ArtPalette.GLASS)
	iso.add_box(APT_X1, y0 - 0.12, z0 - 0.2, APT_X1 + 0.16, y1 + 0.12, z0 - 0.08, ArtPalette.TRIM)


## A slanted awning. On the y = const wall it runs along x; on the x = const
## wall it runs along y. The hem is scalloped so the silhouette reads as cloth.
static func _awning(iso: IsoBuilder, layer: Node2D, wall: float, a0: float, a1: float,
		z_in: float, out: float, z_out: float, color: Color, dark: Color, along_x: bool) -> void:
	var inner := PackedVector2Array()
	var outer := PackedVector2Array()
	var i := 0
	while i <= 8:
		var t: float = float(i) / 8.0
		var a: float = lerp(a0, a1, t)
		if along_x:
			inner.append(iso.pt(a, wall, z_in))
			outer.append(iso.pt(a, wall + out, z_out))
		else:
			inner.append(iso.pt(wall, a, z_in))
			outer.append(iso.pt(wall + out, a, z_out))
		i += 1
	var top := PackedVector2Array()
	for p in inner:
		top.append(p)
	var j := outer.size() - 1
	while j >= 0:
		top.append(outer[j])
		j -= 1
	iso.add_poly(top, color, layer)
	var lower := PackedVector2Array()
	j = outer.size() - 1
	while j >= 0:
		lower.append(outer[j] + Vector2(0.0, 0.34 * iso.unit))
		j -= 1
	iso.add_poly(outer + lower, dark, layer)
	var k := 0
	while k < 7:
		var t2: float = (float(k) + 0.5) / 7.0
		var a2: float = lerp(a0, a1, t2)
		var base: Vector2 = iso.pt(a2, wall + out, z_out) if along_x else iso.pt(wall + out, a2, z_out)
		iso.disc(base + Vector2(0.0, 0.3 * iso.unit), 0.13 * iso.unit, dark, 12, layer)
		k += 1
