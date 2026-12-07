# Art direction — the spec the build has to hit

**Status:** proposal for Ali's sign-off. AGENTS.md gates implementation on that sign-off;
this doc is what the gate is being asked to approve. It is not a style guide for a
finished game, it is the minimum a grey-box scene must satisfy before content is authored
against it.

**Scope.** The world view only (GDD §15.1, §16). UI visual design is M4-12 and is not
covered here.

**Reference.** Three style frames were produced as a comparison of the same corner:
cut paper and gouache, matte clay miniature, flat vector miniature. They are reference
for palette, composition and silhouette only. They were generated approximations, not
authored art: the generator would not produce true layered paper, so the paper frame
under-states the treatment it represents. Do not treat any frame as an asset.

**Decision.** Cut paper and gouache, with matte clay as the fallback if painted assets
cannot be produced at the rate the schedule needs. Reasoning is in §6.

---

## 1. Palette

One palette file, one source of truth, drawn from by every asset. Hex values are sRGB,
authored as `Color("#rrggbb")`. Nothing outside this list ships without an amendment to
this doc.

| Hex | Role | Use | Never |
|---|---|---|---|
| `#F3E5CB` | sky | backdrop, the paper base showing through | as a wall colour; walls must separate from sky |
| `#FFC98A` | warm light | interior lamp glow, sunlit edges, rim light | as a fill; it is light, not paint |
| `#E6D6B6` | stucco | upper storeys, pale facades | on the ground plane; it merges with pavement |
| `#CFC2A9` | stone pavement | pavements, steps | as a shadow tone |
| `#B3A48B` | kerb and trim | kerbs, sills, lintels, coping | on anything at resident height |
| `#A65A42` | brick | the apartment's lower storeys | as the shop's colour; shop must read darker |
| `#7E4230` | brick shade | brick in shadow, reveals, recesses | as a standalone wall |
| `#33453A` | shop joinery | shopfront frames, doors, dark trim | as a resident's clothing base |
| `#4C7A74` | awning teal | the one saturated accent; shop awning | a second object; it is the accent, not a theme |
| `#355B57` | awning shade | awning underside, folds | as a wall |
| `#93A468` | foliage sage | tree canopy light side, window boxes | ground cover |
| `#5F7040` | foliage deep | canopy shadow side, hedges | as a shadow tint |
| `#D98A2E` | produce orange | crates, citrus, cafe lampshade | clothing |
| `#B4402F` | produce red | tomatoes, apples, one awning variant | as a shadow |
| `#7C9B4F` | produce green | greens, leeks | foliage substitute |
| `#2A211B` | interior dark | the inside of a shop seen through glass | as a wall exterior |
| `#46323C` | shadow tint | every cast shadow, multiplied at 35–45% | as a fill at full opacity |
| `#C98E6A` | skin | all residents, one tone, with per-resident value offset | as a highlight |

Resident clothing is drawn from the same palette, never from new hues: rust `#B4573A`,
apron cream `#EADFC8`, jacket green `#3E5A46`. A resident may be re-coloured, but only
within this list.

**Rule.** Six families maximum on screen at once: sky, stone, brick, joinery, foliage,
one accent. If a frame shows more than six families, something is off-palette.

---

## 2. Shape rules for 390px

The phone viewport is 390x844 logical points. Every rule below is written in points at
that size, because that is the size the game is judged at.

**Scale.** One figure unit (FU) is one resident's height. The camera shows 5.2 FU
vertically, so:

- 1 FU = 162 pt on a 390-wide screen (19% of frame height)
- 1 pt = 0.0062 FU

**Minimum feature size.**

- 4 pt (0.025 FU) is the floor for a deliberate detail: a window mullion, a produce
  crate slat, a bicycle spoke.
- 2 pt (0.012 FU) is the absolute floor for a separation line, and only where it
  separates two different palette values.
- Below 2 pt, merge the shapes. Sub-2pt detail does not read as detail at phone size, it
  reads as dirt, and it aliases badly on a 3x display.

**Silhouette first.** A resident is identifiable as a solid black shape at 1 FU tall, at
390 pt wide, with no colour and no interior detail. The outline carries identity:

- maximum 6 shapes per resident at phone zoom: head, hair or hat, torso, arms, legs,
  carried prop;
- every resident needs a distinct outline, not a distinct colour: shoulder width, coat
  length, hair volume, posture, and what they carry;
- no protrusions thinner than 4 pt (fingers, glasses arms, loose straps) — they dissolve;
- interior detail is limited to one value change per garment. Two tones on a coat is a
  close-up detail, not a phone detail.

**Recorded deviation (art test, December 2026).** The residents in
`scenes/art_test.tscn` carry 9 to 13 polygon parts each, over this budget, on purpose.
The budget was written before the figures existed at 390 pt wide. At the framing this
doc asks for, a resident is about 19% of frame height, and at that size the apron, bag,
tray and hair are what make the figures legible and their three silhouettes distinct.
Legibility at phone width wins over the part count. Do not cut these back to six parts
without looking at the exported build first.

**Distinctness test.** Fill all residents with one colour, screenshot at 390x844, look at
it for three seconds. If any two are confusable, change an outline, not a colour.

**Edge contrast against a dark interior.** The shop and cafe interiors sit at `#2A211B`,
about L* 12. A resident standing in a doorway needs **at least 3:1 contrast at the
silhouette edge** (roughly ΔL* 25, or relative luminance ratio 3.0) against whatever is
directly behind them.

- A mid-tone resident (L* ≈ 45) passes against the interior.
- A dark-clothed resident does not, and is invisible in a doorway.
- The fix is structural, not a colour change: a 2 pt rim light at `#FFC98A` on the edge
  facing the interior, or a lit floor band 0.15 FU deep where interiors meet the street.
  Rim light is the cheaper of the two and is already part of the light direction.

**Outlines.** Characters carry a 1.5–2 pt contour on the side away from the light.
Buildings carry none: their edges are value changes, not lines. A building with an
outline reads as a cardboard box.

---

## 3. Framing

The problem with the reference frames: the bottom fifth is empty road in all three. On a
390x844 screen that is 160 pt of asphalt, and it is a framing error, not a style one.

**Target composition, checked at 390x844:**

- the kerb line crosses the frame at 88–92% of frame height, not 78%;
- the top of the frame cuts the apartment building at the third floor — the building
  runs off the top edge, so there is no empty sky band;
- the three residents stand between 55% and 88% of frame height, so their feet are never
  in the bottom 10%;
- the corner itself sits at 60% width, leaving the cafe and the apartment to balance.

**Camera parameters** (presentation only, `scripts/`, never `sim/`):

```gdscript
# scripts/world_camera.gd
extends Camera3D

const TILT_DEG := 32.0        # elevation. 45 is a plan view, 25 is flat; 32 reads as elevated three-quarter
const YAW_DEG := 30.0         # avoids the 45-degree grid look of true isometric
const ORTHO_SIZE_FU := 5.2    # vertical extent, in figure units
const TARGET := Vector3(0.0, 1.75, 0.0)  # the corner, mid-building; raise to push road off the bottom
const DISTANCE_FU := 12.0     # irrelevant to scale in orthographic; must exceed the near plane and the tallest building

func _ready() -> void:
    projection = Camera3D.PROJECTION_ORTHOGONAL
    size = ORTHO_SIZE_FU
    keep_aspect = Camera3D.KEEP_HEIGHT
    var t := deg_to_rad(TILT_DEG)
    var y := deg_to_rad(YAW_DEG)
    position = TARGET + Vector3(cos(t) * sin(y), sin(t), cos(t) * cos(y)) * DISTANCE_FU
    look_at(TARGET, Vector3.UP)
```

Two knobs do the framing work: `ORTHO_SIZE_FU` sets how much world fits, `TARGET.y` slides
the composition vertically. Start at the values above, then screenshot at 390x844 and move
`TARGET.y` until the kerb sits at 90%. Do not add a second camera offset; one number is
easier to keep honest.

**Orthographic, not perspective.** A perspective camera makes the far corner of a small
diorama shrink and the near residents loom. The miniature read depends on parallel edges.

**Zoom.** Pinch zoom is a change of `size` between 3.4 FU (inspect) and 7.0 FU (overview),
clamped. At 3.4 FU a resident is 248 pt and facial expression states become visible; that
is the only zoom level where close-up detail is worth authoring.

---

## 4. Per-treatment reachability

What code can do from a shader alone, and what has to be painted by a person. This is the
honest split, and it is the reason for the recommendation in §6.

| | Shader can produce | Needs a painted asset | Verdict |
|---|---|---|---|
| **Cut paper / gouache** | flat fills from the palette, hard alpha silhouettes, a drop shadow as an offset copy, layer parallax by depth, grain as a noise multiply, a deckled edge as 1-D noise on the alpha, palette quantisation | real gouache brush texture, paper fibre, genuinely irregular cut lines, the pale paper core along an edge | ~55% code, 45% painted. The 45% is the whole medium: a shader that fakes paper edges reads as a bevel, not as paper |
| **Matte clay** | wrap-lambert matte shading, soft normals, SDF-style edge smoothing, baked AO, stepped 12 fps timing, gentle grazing sheen | sculpted forms with real thumb and tool marks; a normal map alone reads as plastic, and a clay shader on a smooth mesh reads as a render | ~40% code, 60% modelled. Highest asset cost per resident of the three |
| **Flat vector** | everything: flat fills, palette swap, hard shadow shapes, geometric construction, silhouette variation by parameter | essentially nothing beyond the shape design itself | ~95% code. The cost is art direction, not production |

The pipeline agent's shader-switchable scene is the right way to prove this: it shows
immediately which of the three survives without painted assets. Expect flat vector to look
finished and the other two to look like placeholders until assets land — that is the
honest result, not a failure of the shader.

---

## 5. Asset list

Counts are the MVP scope (GDD §24). The tally is written in one place, the file map in
`docs/README.md`; this section sizes its work from it and does not restate it.

**Residents — 7, all painted.** Cast is fixed by `docs/05`; this doc does not name them.
Per resident: 10 cut pieces (head, hair, torso, upper arm L/R, forearm L/R, thigh L/R,
shin L/R, plus one carried prop), 3 head variants for expression, 1 shared walk cycle.
Painted, because a resident is the thing the player looks at and the cut edge is what
makes the cast feel handmade. Nothing about a resident is procedural.

**Locations — 5, mixed.** Apartment building, corner shop, cafe, plus two from GDD §8
(the final five are set by `docs/01`, not here).

| Location | Painted | Procedural |
|---|---|---|
| Apartment building | facade pieces, fire escape, window boxes, entrance | window grid layout, brick shading, shadow shapes |
| Corner shop | awning, produce crates, doorway | crate placement, goods colour variation, awning folds |
| Cafe | tables, chairs, glass, interior lamps | table layout, chair arrangement, interior depth layers |
| Clinic | facade, door, signage plate | window and trim repetition |
| Public square | bench, tree, paving pattern | paving layout, tree canopy variation, bench placement |

**Objects — 15, mostly procedural at phone zoom, painted where the object carries a story.**

| Object | Treatment | Why |
|---|---|---|
| Lamp post | procedural | a silhouette primitive; the glow is a shader |
| Street tree | painted canopy, procedural placement | the canopy edge is the only part that reads |
| Planter | procedural | a box with a fill |
| Produce crates | painted | the one place small detail earns its keep |
| Cardboard boxes | procedural | flat shapes with a value change |
| Bicycle | painted | thin, complex, and it has to read at 4 pt |
| Cafe tables | procedural | circle plus leg |
| Cafe chairs | painted | the back curve is the read |
| Shop awning | painted | the medium's showcase; folds and edge |
| Doorways | procedural | a recess and a value change |
| Letterbox / mail slot | painted | it is the episode's object; it must be unmistakable |
| Noticeboard | painted | small text-like marks that must not become text |
| Bench | procedural | a simple silhouette |
| Bins | procedural | a cylinder |
| Phone (carried) | painted | a 4 pt object that has to be identifiable |

**Rig plan, walk cycle.** Cut-out 2D rig, `Skeleton2D` + `Bone2D` + `Polygon2D` pieces, one
`AnimationPlayer`.

- One shared `walk` animation resource for the whole cast, 6 keys at 12 fps over 0.5 s.
  Per-resident difference is two numbers — stride length and bob height — applied to the
  root, not a new animation.
- 12 fps stepped keys, not tweened, for the stop-motion feel. It is also cheaper: fewer
  keys, no interpolation artefacts on cut edges.
- `idle` is 3 keys, breathing only. `carry` is `walk` with the forearm bone pinned to the
  prop by IK. `sit` and `stand` are 2-key transitions.
- Expression is a head piece swap, not a redraw. Three heads per resident covers the
  first playable; the GDD asks animation to communicate simulation state, and a head swap
  at a decision beat does that more legibly than a body performance at 19% of frame
  height.
- Nothing is drawn frame by frame. If a walk cycle has to be hand-drawn to work, the
  treatment has failed at this budget.

---

## 6. Recommendation

**Cut paper and gouache.**

- It is the only treatment that stays authored at 390 pt and stays cheap per resident: a
  resident is 10 flat pieces on a shared rig, so the eighth resident costs hours, not a
  sculpt.
- It survives the palette discipline in §1, because flat pieces take flat colour honestly.
- It matches the GDD's stated intent (§16: tactile miniature, handcrafted materials,
  controlled palette, strong silhouettes, no glossy mobile rendering) more closely than
  the other two.
- Its weakness is known and priced: at 390 pt the paper read degrades toward flat vector
  unless the layers are pushed hard — thicker visible edges, bigger shadow offsets, fewer
  and bolder shapes. That is a style constraint on every asset, not an optional flourish.

**Matte clay** is the warmest frame and the safest at phone size — chunky silhouettes hold
when everything else softens. It is the fallback if painted throughput becomes the
schedule risk, because a clay-look scene can be built from procedural meshes plus one
painted normal map, at the cost of it looking like a render rather than a model.

**Flat vector** is the cheapest and the most legible and would ship fastest. It is not
recommended as the identity, because it gives up the small details that reward zooming in
(GDD §16) and a systems game with a small cast needs the world to look like somewhere
specific.

---

## 7. What breaks first if the cast grows to 20

In order, and the first one is not a performance problem:

1. **Silhouette distinctness.** At 1 FU tall with 6 shapes, roughly 7–10 residents can be
   told apart by outline alone. Twenty cannot, and the failure is invisible in the editor
   and obvious on a phone: residents become palette swaps of each other. Adding colour
   variants does not fix it. The fix is a silhouette budget per location — no more than
   four residents share a screen — and that is a design constraint, not an art one.
2. **Authoring throughput.** At this quality one resident is roughly a day and a half of
   an artist's time (pieces, three heads, palette pass, rig tuning). Seven is two weeks;
   twenty is a month of work that has to land before content is authored against it.
3. **Atlas and batching.** Twenty residents at 10 pieces and 3 heads is about 600 sprites.
   At 256 pt that no longer fits one 4096 atlas, so the cast splits across atlases and
   loses batching. This is third because it is the cheapest to fix — pack the three most
   common residents together, or move expression heads to a separate page.
4. **Rig variants.** Twenty residents sharing one walk cycle is fine; twenty residents
   each needing their own gait is not, and that pressure appears around resident ten.

Memory and framerate do not break first at this scale. Do not optimise for them.

---

## 8. Acceptance for the grey-box scene

The scene is right when all of these hold at 390x844, checked by screenshot, not by intent:

1. The kerb line sits at 88–92% of frame height; the apartment runs off the top edge.
2. Three residents are identifiable by outline alone, filled solid black.
3. Each resident clears 3:1 edge contrast against whatever is behind them, including a
   doorway.
4. No feature smaller than 4 pt carries meaning.
5. The palette shows no more than six families.
6. Switching the treatment shader changes the surface, not the composition: same camera,
   same three residents, same layout in all three.
7. The same scene holds at 1024x1366 for iPad without stretching the phone layout.
