class_name BoroughStreet
extends RefCounted
## The five locations of Haret el-Sabr as one street of flat-geometry facades.
## Which building is which, and which signature element it carries, comes from
## presentation.json. This file draws a mass, a sign, a door, windows and five
## named signature elements, so no location is special-cased here.

const DEPTH := 1.8
const PAVE := 1.9
const KERB_W := 0.24
const ROAD := 6.0


static func build(iso: IsoBuilder, layer: Node2D, specs: Array) -> void:
	_ground(iso, layer)
	for s in specs:
		_facade(iso, layer, s)
		_signature(iso, layer, s)


static func _ground(iso: IsoBuilder, layer: Node2D) -> void:
	iso.add_poly(iso.quad(iso.pt(-60, PAVE + KERB_W, 0), iso.pt(60, PAVE + KERB_W, 0),
		iso.pt(60, ROAD, 0), iso.pt(-60, ROAD, 0)), ArtPalette.STONE.darkened(0.4), layer)
	iso.add_poly(iso.quad(iso.pt(-60, PAVE, 0), iso.pt(60, PAVE, 0),
		iso.pt(60, PAVE + KERB_W, 0), iso.pt(-60, PAVE + KERB_W, 0)), ArtPalette.KERB, layer)
	# the ground is pushed darker than any facade, so the frame has a floor
	iso.add_poly(iso.quad(iso.pt(-60, 0, 0), iso.pt(60, 0, 0),
		iso.pt(60, PAVE, 0), iso.pt(-60, PAVE, 0)), ArtPalette.STONE.darkened(0.16), layer)
	var x := -24.0
	while x < 24.0:
		iso.add_line(PackedVector2Array([iso.pt(x, 0.0, 0), iso.pt(x, PAVE, 0)]), ArtPalette.KERB, 2.0, layer)
		x += 1.2


static func _facade(iso: IsoBuilder, layer: Node2D, s: Dictionary) -> void:
	var x0 := float(s["x0"])
	var x1 := float(s["x1"])
	var h := float(s["height"])
	var wall := BoroughTint.named(str(s["wall"]))
	var roof := BoroughTint.named(str(s["roof"]))
	iso.add_box(x0, -DEPTH, 0.0, x1, 0.0, h, wall, true, roof)
	iso.add_box(x0 - 0.06, -DEPTH - 0.06, h, x1 + 0.06, 0.1, h + 0.18, wall, true, roof)
	# name board with a word on it
	iso.add_poly(iso.wall_y(-0.03, x0 + 0.3, x1 - 0.3, 3.0, 3.5), ArtPalette.JOINERY)
	var lx := x0 + 0.55
	while lx < x1 - 0.65:
		iso.add_poly(iso.wall_y(-0.04, lx, lx + 0.22, 3.12, 3.4), ArtPalette.TRIM)
		lx += 0.36
	# framed door
	var dx := float(s["door_x"])
	iso.add_poly(iso.wall_y(-0.02, dx - 0.3, dx + 0.3, 0.0, 2.1), ArtPalette.DOOR)
	iso.add_poly(iso.wall_y(-0.03, dx - 0.24, dx + 0.24, 0.06, 2.0), ArtPalette.WINDOW_WARM)
	iso.add_box(dx - 0.38, 0.0, 0.0, dx - 0.3, 0.12, 2.2, ArtPalette.TRIM)
	iso.add_box(dx + 0.3, 0.0, 0.0, dx + 0.38, 0.12, 2.2, ArtPalette.TRIM)
	iso.add_box(dx - 0.4, 0.0, 2.14, dx + 0.4, 0.14, 2.26, ArtPalette.TRIM)
	# upper windows
	var fz := 3.8
	var row := 0
	while fz < h - 1.1:
		var wx := x0 + 0.35
		var col := 0
		while wx < x1 - 0.55:
			iso.add_poly(iso.wall_y(-0.02, wx, wx + 0.45, fz, fz + 0.7), ArtPalette.GLASS)
			if (col + row) % 3 == 0:
				iso.add_poly(iso.wall_y(-0.03, wx + 0.05, wx + 0.4, fz + 0.06, fz + 0.64), ArtPalette.WINDOW_WARM)
			wx += 1.05
			col += 1
		fz += 1.35
		row += 1


static func _signature(iso: IsoBuilder, layer: Node2D, s: Dictionary) -> void:
	var x0 := float(s["x0"])
	var x1 := float(s["x1"])
	var h := float(s["height"])
	var dx := float(s["door_x"])
	match str(s["signature"]):
		"noticeboard":
			iso.add_poly(iso.wall_y(-0.03, x0 + 0.45, x0 + 2.0, 1.05, 2.25), ArtPalette.BRICK_SHADE)
			var i := 0
			while i < 5:
				var pz := 1.2 + fmod(float(i) * 0.31, 0.6)
				iso.add_poly(iso.wall_y(-0.04, x0 + 0.6 + float(i) * 0.27,
					x0 + 0.82 + float(i) * 0.27, pz, pz + 0.4), ArtPalette.TRIM)
				i += 1
			# chairs stacked in fours, each one a seat plane and a back
			var sx := x0 + 0.3
			var sz := 0.0
			var n := 0
			while n < 4:
				iso.add_box(sx, 0.85, sz, sx + 0.42, 1.2, sz + 0.05, ArtPalette.TRIM)
				iso.add_box(sx, 1.14, sz + 0.05, sx + 0.42, 1.2, sz + 0.34, ArtPalette.TRIM)
				sz += 0.09
				n += 1
		"washing":
			var pole := x0 + 2.7
			iso.add_line(PackedVector2Array([iso.pt(pole, 0.95, 0), iso.pt(pole, 0.95, 2.9)]), ArtPalette.JOINERY, 4.0, layer)
			var z := 2.55
			var k := 0
			while z > 1.7:
				iso.add_line(PackedVector2Array([iso.pt(x0 + 0.3, 0.9, z), iso.pt(pole, 0.95, z)]), ArtPalette.TRIM, 2.0, layer)
				var cloth := ArtPalette.CLOTH_RUST if k == 0 else (ArtPalette.TRIM if k == 1 else ArtPalette.AWNING_TEAL)
				var a := x0 + 0.9 + float(k) * 0.55
				iso.add_poly(iso.quad(iso.pt(a, 0.92, z), iso.pt(a + 0.38, 0.93, z),
					iso.pt(a + 0.38, 0.93, z - 0.5), iso.pt(a, 0.92, z - 0.5)), cloth, layer)
				z -= 0.42
				k += 1
			iso.add_box(x1 - 0.6, 0.55, 0.0, x1 - 0.25, 0.85, 1.0, ArtPalette.BRICK_SHADE)
			# rim and slat line, so it is a crate and not a plain cube
			iso.add_box(x1 - 0.64, 0.51, 1.0, x1 - 0.21, 0.89, 1.06, ArtPalette.BRICK)
			iso.add_box(x1 - 0.62, 0.53, 0.44, x1 - 0.23, 0.87, 0.49, ArtPalette.BRICK)
		"awning_crates":
			var inner := PackedVector2Array([iso.pt(x0 + 0.1, 0.0, 2.95), iso.pt(x1 - 0.1, 0.0, 2.95)])
			var outer := PackedVector2Array([iso.pt(x1 - 0.1, 0.75, 2.5), iso.pt(x0 + 0.1, 0.75, 2.5)])
			iso.add_poly(inner + outer, ArtPalette.AWNING, layer)
			iso.add_poly(iso.quad(iso.pt(x0 + 0.1, 0.75, 2.5), iso.pt(x1 - 0.1, 0.75, 2.5),
				iso.pt(x1 - 0.1, 0.75, 2.34), iso.pt(x0 + 0.1, 0.75, 2.34)), ArtPalette.AWNING_DARK, layer)
			var cx := x0 + 0.15
			while cx < x1 - 0.45:
				iso.add_box(cx, 0.15, 0.0, cx + 0.55, 0.62, 0.42, ArtPalette.BRICK_SHADE)
				iso.add_box(cx - 0.03, 0.12, 0.42, cx + 0.58, 0.65, 0.47, ArtPalette.BRICK)
				iso.add_box(cx - 0.01, 0.14, 0.16, cx + 0.56, 0.63, 0.20, ArtPalette.BRICK)
				# a heap, not a row: two layers, offset, three colours
				iso.disc(iso.pt(cx + 0.13, 0.3, 0.5), 0.105 * iso.unit, ArtPalette.PRODUCE_ORANGE, 12, layer)
				iso.disc(iso.pt(cx + 0.3, 0.28, 0.5), 0.105 * iso.unit, ArtPalette.PRODUCE_RED, 12, layer)
				iso.disc(iso.pt(cx + 0.46, 0.31, 0.5), 0.105 * iso.unit, ArtPalette.PRODUCE_GREEN, 12, layer)
				iso.disc(iso.pt(cx + 0.21, 0.33, 0.585), 0.105 * iso.unit, ArtPalette.PRODUCE_RED, 12, layer)
				iso.disc(iso.pt(cx + 0.39, 0.3, 0.585), 0.105 * iso.unit, ArtPalette.PRODUCE_ORANGE, 12, layer)
				cx += 0.75
		"terrace":
			var tx := x0 + 0.75
			while tx < x1 - 0.5:
				# top and legs in one material, top with thickness and an overhang
				iso.add_box(tx - 0.36, 1.02, 0.66, tx + 0.36, 1.66, 0.75, ArtPalette.BRICK)
				for lx in [-0.24, 0.24]:
					for ly in [1.12, 1.56]:
						iso.add_box(tx + lx - 0.045, ly - 0.045, 0.0,
							tx + lx + 0.045, ly + 0.045, 0.66, ArtPalette.BRICK_SHADE)
				_chair(iso, layer, tx + 0.72, 1.34, 0.42, ArtPalette.JOINERY)
				_chair(iso, layer, tx - 0.72, 1.34, 0.46, ArtPalette.JOINERY)
				tx += 1.75
		"queue":
			# separate chairs with gaps and two seat heights, not one white run
			var qx := x0 + 0.4
			var qi := 0
			while qx < x1 - 0.4:
				var seat := 0.42 if qi % 2 == 0 else 0.47
				_chair(iso, layer, qx + 0.19, 1.16, seat, ArtPalette.JOINERY)
				qx += 0.62
				qi += 1
			iso.add_box(dx - 0.55, 0.02, 2.34, dx + 0.55, 0.1, 2.44, ArtPalette.WARM_LIGHT)
			iso.add_poly(iso.wall_y(-0.03, x1 - 1.1, x1 - 0.55, 1.3, 2.1), ArtPalette.TRIM)
			iso.add_poly(iso.wall_y(-0.04, x1 - 1.02, x1 - 0.63, 1.55, 1.95), ArtPalette.BRICK_SHADE)


## One chair: a seat plane with thickness, a back, and two legs. Shared by the
## cafe terrace, the clinic queue and the hall's stack, so a chair is a chair.
static func _chair(iso: IsoBuilder, layer: Node2D, cx: float, cy: float, seat: float, color: Color) -> void:
	iso.add_box(cx - 0.18, cy - 0.18, seat, cx + 0.18, cy + 0.18, seat + 0.06, color)
	iso.add_box(cx - 0.18, cy + 0.13, seat + 0.06, cx + 0.18, cy + 0.19, seat + 0.42, color)
	iso.add_box(cx - 0.16, cy - 0.17, 0.0, cx - 0.1, cy - 0.11, seat, color)
	iso.add_box(cx + 0.1, cy - 0.17, 0.0, cx + 0.16, cy - 0.11, seat, color)
