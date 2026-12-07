class_name CornerBuildings
extends RefCounted
## The three masses of the corner: the brick apartment on the left street, the
## corner shop, and the cafe on the right street. Every face is a polygon;
## windows, awnings and railings are geometry, not textures.

const APT_X0 := -7.2
const APT_X1 := -2.6
const APT_H := 9.0
const BACK_Y := -5.0
const SHOP_Y0 := -2.2
const SHOP_H := 4.2
const CAFE_H := 4.8


static func build(iso: IsoBuilder, layer: Node2D, night: bool) -> void:
	iso.root = layer
	_apartment(iso, layer, night)
	_cafe(iso, layer, night)
	_shop(iso, layer, night)


static func _apartment(iso: IsoBuilder, layer: Node2D, night: bool) -> void:
	iso.add_box(APT_X0, BACK_Y, 0.0, APT_X1, 0.0, APT_H, ArtPalette.BRICK, true, ArtPalette.ROOF_TAR)
	iso.add_box(APT_X0 - 0.14, BACK_Y - 0.14, APT_H, APT_X1, 0.14, APT_H + 0.4, ArtPalette.BRICK, false, ArtPalette.ROOF_TAR)
	var z := 0.35
	while z < APT_H - 0.2:
		iso.add_line(PackedVector2Array([iso.pt(APT_X0, 0.02, z), iso.pt(APT_X1, 0.02, z)]), ArtPalette.BRICK_JOINT, 1.6, layer)
		z += 0.42
	# doorway and steps on the left street
	iso.add_poly(iso.wall_y(0.0, -5.4, -4.5, 0.0, 2.3), ArtPalette.DOOR)
	iso.add_poly(iso.wall_y(-0.01, -5.3, -4.6, 0.0, 2.1), ArtPalette.TRIM)
	iso.add_poly(iso.wall_y(-0.02, -5.25, -4.65, 0.0, 2.0), ArtPalette.DOOR)
	iso.add_box(-5.45, 0.0, 0.0, -4.45, 0.55, 0.13, ArtPalette.TRIM)
	iso.add_box(-5.35, 0.0, 0.13, -4.55, 0.3, 0.24, ArtPalette.TRIM)
	_window_y(iso, layer, -6.75, -5.9, 0.7, 2.2, false)
	_window_y(iso, layer, -3.9, -3.0, 0.7, 2.2, night)
	for floor_z in [2.7, 5.0, 7.3]:
		for x in [-6.7, -5.7, -4.7, -3.7]:
			var lit: bool = night and floor_z > 6.0 and x < -4.0
			_window_y(iso, layer, x, x + 0.85, floor_z, floor_z + 1.4, lit)
		iso.add_box(APT_X0, 0.0, floor_z - 0.18, APT_X1, 0.14, floor_z - 0.05, ArtPalette.TRIM)
	# flank above the cafe roof, so the party wall reads as a facade
	for floor_z in [5.2, 7.3]:
		for y in [-4.8, -4.0, -3.2, -2.4]:
			var lit2: bool = night and floor_z > 6.0
			_window_x(iso, layer, y, y + 0.65, floor_z, floor_z + 1.3, lit2)
	# fire escape on the near corner
	for pz in [2.95, 5.25]:
		iso.add_box(-7.1, 0.0, pz, -6.0, 0.95, pz + 0.09, ArtPalette.DOOR)
		var rx := -7.08
		while rx < -6.0:
			iso.add_line(PackedVector2Array([iso.pt(rx, 0.93, pz), iso.pt(rx, 0.93, pz + 0.8)]), ArtPalette.DOOR, 2.4, layer)
			rx += 0.22
		iso.add_line(PackedVector2Array([iso.pt(-7.08, 0.93, pz + 0.8), iso.pt(-6.02, 0.93, pz + 0.8)]), ArtPalette.DOOR, 2.4, layer)
	iso.add_line(PackedVector2Array([iso.pt(-6.5, 0.9, 5.25), iso.pt(-7.0, 0.9, 3.04)]), ArtPalette.DOOR, 3.0, layer)
	iso.add_line(PackedVector2Array([iso.pt(-6.15, 0.9, 3.04), iso.pt(-6.65, 0.9, 5.25)]), ArtPalette.DOOR, 3.0, layer)
	iso.add_box(-6.0, -3.6, APT_H + 0.4, -4.6, -2.4, APT_H + 1.0, ArtPalette.BRICK)
	iso.add_box(-3.9, -4.0, APT_H + 0.4, -3.1, -3.4, APT_H + 0.85, ArtPalette.BRICK)


static func _shop(iso: IsoBuilder, layer: Node2D, night: bool) -> void:
	iso.add_box(APT_X1, SHOP_Y0, 0.0, 0.0, 0.0, SHOP_H, ArtPalette.SHOP_WALL, true, ArtPalette.ROOF_SHOP)
	iso.add_box(APT_X1 - 0.1, SHOP_Y0 - 0.1, SHOP_H, 0.1, 0.1, SHOP_H + 0.3, ArtPalette.SHOP_DARK, false, ArtPalette.ROOF_SHOP)
	iso.add_poly(iso.wall_y(-0.01, -2.5, -1.7, 0.5, 2.4), ArtPalette.GLASS)
	iso.add_poly(iso.wall_y(-0.02, -2.45, -1.75, 0.6, 2.3), ArtPalette.WINDOW_WARM)
	iso.add_poly(iso.wall_y(-0.01, -1.15, -0.3, 0.0, 2.4), ArtPalette.DOOR)
	iso.add_poly(iso.wall_y(-0.02, -1.05, -0.4, 0.1, 2.2), ArtPalette.WINDOW_WARM)
	iso.add_line(PackedVector2Array([iso.pt(-2.1, -0.03, 0.5), iso.pt(-2.1, -0.03, 2.4)]), ArtPalette.TRIM, 3.0, layer)
	iso.add_box(-2.6, 0.0, 2.5, 0.05, 0.12, 2.7, ArtPalette.TRIM)
	iso.add_poly(iso.wall_x(-0.01, -2.55, -1.7, 0.5, 2.3), ArtPalette.GLASS)
	iso.add_poly(iso.wall_x(-0.02, -2.45, -1.8, 0.6, 2.2), ArtPalette.WINDOW_WARM)
	_awning(iso, layer, 0.0, -2.62, 0.05, 3.55, 1.05, 3.0, ArtPalette.AWNING, ArtPalette.AWNING_DARK, true)
	_awning(iso, layer, 0.0, -2.75, 0.05, 3.55, 1.05, 3.0, ArtPalette.AWNING, ArtPalette.AWNING_DARK, false)


static func _cafe(iso: IsoBuilder, layer: Node2D, night: bool) -> void:
	iso.add_box(APT_X1, BACK_Y, 0.0, 0.0, SHOP_Y0, CAFE_H, ArtPalette.CAFE_WALL, true, ArtPalette.ROOF_CAFE)
	iso.add_box(APT_X1 - 0.1, BACK_Y - 0.1, CAFE_H, 0.1, SHOP_Y0, CAFE_H + 0.32, ArtPalette.CAFE_WALL, false, ArtPalette.ROOF_CAFE)
	iso.add_poly(iso.wall_x(-0.01, -4.85, -2.4, 0.7, 2.9), ArtPalette.GLASS)
	iso.add_poly(iso.wall_x(-0.02, -4.75, -2.5, 0.85, 2.75), ArtPalette.WINDOW_WARM)
	if night:
		iso.disc(iso.pt(0.0, -3.6, 1.9), 1.6 * iso.unit, Color(1.0, 0.83, 0.5, 0.12), 26, layer)
	var y := -4.65
	while y < -2.5:
		iso.add_line(PackedVector2Array([iso.pt(-0.03, y, 0.75), iso.pt(-0.03, y, 2.85)]), ArtPalette.TRIM, 3.2, layer)
		y += 0.5
	iso.add_box(APT_X1, BACK_Y, 0.35, 0.06, SHOP_Y0, 0.55, ArtPalette.TRIM)
	_awning(iso, layer, 0.0, -4.95, -2.25, 3.55, 1.15, 3.0, ArtPalette.CAFE_AWNING, ArtPalette.CAFE_AWNING_DARK, false)


static func _window_y(iso: IsoBuilder, layer: Node2D, x0: float, x1: float, z0: float, z1: float, lit: bool) -> void:
	iso.add_poly(iso.wall_y(-0.01, x0 - 0.12, x1 + 0.12, z0 - 0.14, z1 + 0.14), ArtPalette.TRIM)
	iso.add_poly(iso.wall_y(-0.02, x0, x1, z0, z1), ArtPalette.WINDOW_WARM if lit else ArtPalette.GLASS)
	iso.add_box(x0 - 0.16, 0.0, z0 - 0.26, x1 + 0.16, 0.2, z0 - 0.1, ArtPalette.TRIM)


static func _window_x(iso: IsoBuilder, layer: Node2D, y0: float, y1: float, z0: float, z1: float, lit: bool) -> void:
	iso.add_poly(iso.wall_x(APT_X1 + 0.01, y0 - 0.12, y1 + 0.12, z0 - 0.14, z1 + 0.14), ArtPalette.TRIM)
	iso.add_poly(iso.wall_x(APT_X1 + 0.02, y0, y1, z0, z1), ArtPalette.WINDOW_WARM if lit else ArtPalette.GLASS)
	iso.add_box(APT_X1, y0 - 0.16, z0 - 0.26, APT_X1 + 0.2, y1 + 0.16, z0 - 0.1, ArtPalette.TRIM)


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
		lower.append(outer[j] + Vector2(0.0, 0.3 * iso.unit))
		j -= 1
	iso.add_poly(outer + lower, dark, layer)
	var k := 0
	while k < 7:
		var t2: float = (float(k) + 0.5) / 7.0
		var a2: float = lerp(a0, a1, t2)
		var base: Vector2 = iso.pt(a2, wall + out, z_out) if along_x else iso.pt(wall + out, a2, z_out)
		iso.disc(base + Vector2(0.0, 0.28 * iso.unit), 0.12 * iso.unit, dark, 12, layer)
		k += 1
