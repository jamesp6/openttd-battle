# Art notes

Locked visual decisions for the Outpost and related NewGRF assets.
Stage 1.1+ refers here before authoring sprites.

---

## Outpost — visual direction

**Style: walled compound of temporary structures + small guard
tower** (Stage 1.1 Phase 0 decision, 2026-05-15; centre-tile concept
revised 2026-05-15 after first playtest — see "Scale revision"
below).

3×3 compound. Centre tile is the **command compound**: a small
guard tower (anchoring company colour via its flat roof) alongside
one or two temporary structures (tents/sheds). Eight perimeter
tiles each hold a stack of wooden crates that shrink/disappear as
the stockpile is consumed. Outer edge of the 3×3 is enclosed by
a concrete wall with a gate on the south side.

### Scale revision

The Stage 1.1 Phase 1 vertical slice used a 7-height-level
free-standing guard tower (canvas 64×80, tower silhouette ~56 px
tall). Playtest verdict: too tall, breaks visual continuity with
the surrounding town/industry sprites. **Resolved: the centre-tile
silhouette must be no taller than the OpenGFX theater building.**
All other Outpost entities (crates, walls, gate, BorderPost) scale
to match this ceiling. Concretely:

- Guard tower: capped at ~4 height levels (≈32 px), making it the
  tallest element in the compound but visually compatible with
  vanilla houses.
- Temporary structures (tents/sheds): ~2 height levels (≈16 px).
- Crates: ~1–2 height levels (≈8–16 px), shorter than the tower.
- Concrete walls: ~1 height level (≈8 px), low — they read as a
  perimeter, not as a fortification that hides the contents.

Read: a fortified field supply depot. The tower silhouette + the
coloured roof identify the owner from any zoom; the crate density
gives stockpile state at a glance; the wall makes the 3×3 read as
a single coherent installation rather than nine random tiles.

Rejected alternatives (Phase 0 brainstorm):
- **Fort** (stone walls, corner towers) — too permanent-looking.
- **Command bunker** (concrete blockhouse) — too generic at zoom-out.
- **Sandbagged outpost** (Phase 0 lean before user input) — at
  OpenTTD's sprite scale, sandbag detail blurs into a featureless
  blob. Replaced with the guard-tower-and-walls design above.
- **Watchtower only** (no compound) — wastes the 3×3 canvas.

### Locked layout details

- **Centre tile (compound centre):** the AFB control tower sprite
  lifted from `adpro/openttd-military-grf` (Stage 1.1 Phase 1,
  2026-05-15). Replaces an earlier procedural "small guard tower +
  command tent" design that rendered too crude at sprite scale.
  The tower's roof corner markers + central antenna are remapped
  to CC1 palette indices so they recolour to the founding
  company's primary colour. Full source + licence attribution in
  `mod/newgrf/sprites/_source/README.md`.
- **Crates**: 8 perimeter tiles, one visible crate stack per tile.
  Stack height ≤ ~16 px so the tower remains the tallest element.
- **Walls**: low concrete, ~8 px high, along the outer edge of the
  3×3. Read as "perimeter marker", not "fortification".
- **Gate**: gap in the wall on the south side (one tile wide).
- **OpenTTD note**: OpenTTD has a single fixed view (no rotatable
  camera). Sprites only need to read from this one angle.

---

## Outpost — footprint

**Stage 1.1: 3×3 tiles.**

Single Outpost type at this stage. The 3×3 gives enough canvas to
read the four stockpile states clearly (crate piles, banner state,
tent occupancy) without dominating the map.

Future stages (NOT Stage 1.1) will introduce three Outpost size
tiers:

| Tier | Footprint | Intent |
|---|---|---|
| Small | 1×1 | Cheap, fast-build, low stockpile cap, small radius |
| Standard | 3×3 | Stage 1.1's only tier — middle of the road |
| Large | 5×5 | Expensive, high cap, large radius — anchor of a front |

Tier system is **deferred until all Stage 1.x mechanics
(stockpile cap, dynamic radius, cargo split, construction sites)
are demonstrated on the single 3×3 tier**. Don't add the size system
prematurely.

---

## Stockpile-state variants (Phase 2)

Four sprite variants per Outpost, chosen by stockpile-vs-cap ratio:

**Perimeter-tile sprites (Stage 1.1 Phase 1 decision,
2026-05-16):** each of the 8 perimeter tiles randomly picks one
of three visuals at Outpost construction time, giving each Outpost
a unique mix of supply structures:

| Pick | Source | Full state | Empty state |
|---|---|---|---|
| **A — crate pile** | FIRS `builders_yard.png` tile 1 | crates + I-beams visible | sprite hidden (just dirt) |
| **C — lumber pallets** | FIRS `timber_yard.png` row-2 stack | pallet stack visible | sprite hidden (just dirt) |
| **D — Nissen hut** | FIRS `supply_yard.png` tile 1 | hut visible, closed grey door | hut visible, door panel repainted near-black (reads as open doorway) |

Selection is per-tile via NML `random_switch` — seeded by the
tile's `random_bits`, fixed at construction time so the mix
persists across saves.

Full ↔ empty switching is keyed off the industry's stockpile vs
the hardcoded cap (240 GOOD). Stage 1.1 uses a single threshold
(stockpile > 0 = full, stockpile == 0 = empty) shared across all
8 tiles — they all switch together. Per-tile thresholds (so the
compound "depletes outward") arrive with the real stockpile cap
in Stage 1.2.

The tower tile is unaffected by stockpile state — it always shows
the tower at full silhouette with the company-coloured roof.

**Stage 1.1 caveat — hardcoded cap.** The real stockpile cap arrives
in Stage 1.2. For Stage 1.1, thresholds use a hardcoded reference
value of **240 GOOD** (≈30 months of consumption at the Stage 1.0
rate of ~8 GOOD/month). Stage 1.2 must refactor this to read the
real cap.

---

## Border markers (Phase 4)

**Placeholder: reuse OpenTTD's built-in rail-fence sprite** (Stage
1.1 Phase 4 decision, 2026-05-16). The original spec called for a
bespoke "concrete-wall fragment + 2CC banner" sprite that visually
echoes the Outpost compound's perimeter wall; this is deferred
until a later revision pass. For now, the border is marked with
the same wooden-fence sprite that vanilla OpenTTD draws beside
rail tracks, placed as a NewGRF object on each perimeter tile by
the Game Script.

Rationale: saves authoring effort and gets the "real border
visualisation" mechanic working at no art cost. The fence sprite
is universally recognisable as a perimeter / property line. Visual
upgrade (custom sprite + company-colour banner) is a follow-up
decision, not a blocker for the rest of Stage 1.1.

Implementation notes:
- The fence sprite is part of the OpenTTD base set (sprite IDs
  around 1314–1321, one per tile edge orientation). To use it on
  a non-rail tile we wrap it inside a NewGRF `FEAT_OBJECTS` item.
- The GS replaces its current `GSSign.BuildSign` / `RemoveSign`
  perimeter calls with `GSObject.BuildObject` / `DemolishObject`,
  keeping the existing perimeter-tile selection algorithm
  unchanged.
- No CC1 / company-colour zone yet — the fence is plain wood. The
  border is identifiable by its position relative to the Outposts;
  ownership colour will return when the custom sprite lands.

---

## Sprite production pipeline

**Programmatic pixel art via Python + Pillow** (Stage 1.1 Phase 1
decision, 2026-05-15).

All Outpost and BorderPost sprites are produced by a checked-in
Python script that draws geometric primitives (rectangles,
parallelograms, lines) directly into PNG files using the OpenTTD
DOS palette. State variants come from re-running the script with
different parameters.

- Script: `mod/newgrf/sprites/build_sprites.py`
- Output: PNG files under `mod/newgrf/sprites/`
- Palette: OpenTTD DOS palette (8bpp indexed)
- Run: `python3 mod/newgrf/sprites/build_sprites.py`
  (regenerates all sprites; idempotent)

Rationale: the locked design (guard tower, crate stacks, concrete
walls, gate) is geometric and blocky — well suited to scripted
drawing. Reproducible, fast to iterate (tweak a constant,
re-run), no external tool install, no manual click-through.
MagicaVoxel was the runner-up; revisit if a stage demands more
visual sophistication than scripted shapes can deliver.

---

## HQ Construction Site (Stage 1.6) — placeholder

The HQ-relocation construction object (`FEAT_OBJECTS`,
`hq_construction_site` in `warworks.nml`) ships with **placeholder
art** for Stage 1.6: a 2×2 object that reuses the Outpost guard-tower
sprite (`spr_tower`) on its building layer, company-tinted via
`OBJ_FLAG_2CC`. It reads as "a company-owned structure under
construction here" — enough to validate the relocation mechanic.

Footprint is 2×2 to match the vanilla company HQ.

**Deferred real art** (later polish pass): a distinct scaffolded-HQ
silhouette — ideally the player-HQ shape wrapped in scaffolding or
flying a "site" hoarding — so the destination of a relocation reads
differently from both a finished HQ and an Outpost. Same height
ceiling as the rest of the compound set (≤ OpenGFX theatre height,
per the Outpost scale revision above). Tracked for the Stage 1.7+ art
pass alongside the MATE wagon visuals.
