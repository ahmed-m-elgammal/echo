class_name BoroughTint
extends RefCounted
## Names from presentation.json to palette colours from docs/art-direction.md.
## One place, so a colour change is one line and no drawing file hard-codes one.


static func named(key: String) -> Color:
	match key:
		"stucco": return ArtPalette.STUCCO
		"stone": return ArtPalette.STONE
		"kerb": return ArtPalette.KERB
		"brick": return ArtPalette.BRICK
		"brick_shade": return ArtPalette.BRICK_SHADE
		"joinery": return ArtPalette.JOINERY
		"trim": return ArtPalette.TRIM
		"roof_tar": return ArtPalette.ROOF_TAR
		"roof_shop": return ArtPalette.ROOF_SHOP
		"roof_cafe": return ArtPalette.ROOF_CAFE
		"rust": return ArtPalette.CLOTH_RUST
		"apron": return ArtPalette.CLOTH_APRON
		"jacket": return ArtPalette.CLOTH_JACKET
		"dark": return ArtPalette.JOINERY
		"shirt": return ArtPalette.STONE
		"skin": return ArtPalette.SKIN
		_: return ArtPalette.STONE
