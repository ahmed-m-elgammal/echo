class_name ArtPalette
extends RefCounted
## The palette from docs/art-direction.md section 1, and nothing else. Every
## colour the art test draws comes from here, so a palette change is one file.

const SKY_HIGH := Color("9FB0B8")
const SKY_LOW := Color("F3E5CB")
const WARM_LIGHT := Color("FFC98A")
const STUCCO := Color("E6D6B6")
const STONE := Color("CFC2A9")
const KERB := Color("B3A48B")
const BRICK := Color("A65A42")
const BRICK_SHADE := Color("7E4230")
const JOINERY := Color("33453A")
const AWNING_TEAL := Color("4C7A74")
const AWNING_SHADE := Color("355B57")
const FOLIAGE := Color("93A468")
const FOLIAGE_DEEP := Color("5F7040")
const PRODUCE_ORANGE := Color("D98A2E")
const PRODUCE_RED := Color("B4402F")
const PRODUCE_GREEN := Color("7C9B4F")
const INTERIOR := Color("2A211B")
const SHADOW_TINT := Color("46323C")
const SKIN := Color("C98E6A")
const CLOTH_RUST := Color("B4573A")
const CLOTH_APRON := Color("EADFC8")
const CLOTH_JACKET := Color("3E5A46")

# Role aliases, so the builders read as architecture rather than as hex.
const ROAD := INTERIOR
const ROAD_MARK := STONE
const SIDEWALK := STONE
const SIDEWALK_JOINT := KERB
const CURB := KERB
const BRICK_JOINT := BRICK_SHADE
const TRIM := STUCCO
const GLASS := INTERIOR
const DOOR := JOINERY
const SHOP_WALL := JOINERY
const SHOP_DARK := INTERIOR
const AWNING := AWNING_TEAL
const AWNING_DARK := AWNING_SHADE
const CAFE_WALL := STUCCO
const CAFE_AWNING := PRODUCE_RED
const CAFE_AWNING_DARK := BRICK_SHADE
const WINDOW_WARM := WARM_LIGHT
const CAFE_GLOW := WARM_LIGHT
const ROOF_TAR := BRICK_SHADE
const ROOF_SHOP := JOINERY
const ROOF_CAFE := KERB
const WOOD := KERB
const CRATE := KERB
const CRATE_DARK := BRICK_SHADE
const LEAF := FOLIAGE
const LEAF_DARK := FOLIAGE_DEEP
const LEAF_LIGHT := FOLIAGE
const TRUNK := BRICK_SHADE
const LAMP_POST := JOINERY
const LAMP_GLOW := WARM_LIGHT
const TABLE := STUCCO
const CHAIR := BRICK_SHADE
const HAIR := INTERIOR
const HAIR_GREY := CLOTH_APRON
const COAT := CLOTH_RUST
const JEANS := CLOTH_JACKET
const APRON := CLOTH_APRON
const SHIRT := JOINERY
const SHOE := INTERIOR
const BAG := STUCCO
const JACKET := CLOTH_JACKET
