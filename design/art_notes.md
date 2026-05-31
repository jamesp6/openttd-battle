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

---

## Stage 1.8 — locked decisions (2026-05-29)

The Stage 1.8 "art pass" stage shipped a partial set of visual
swaps. The decisions below are LOCKED for Stage 1.9 continuation
unless playtest evidence flips them.

### Munitions Works visual (Phase 4, #76) — FIRS Body Plant sprites

- **Source:** `body_plant.png` from `andythenorth/firs`
  (`src/graphics/industries/body_plant.png`). GPLv2.
- **In-tree path:** `mod/newgrf/sprites/firs_bodyplant.png`.
- **Used sub-sprites:** four corners of the 2×2 Munitions Works
  tile layout get distinct buildings from FIRS spritesets 1/3/4/5
  via the `sw_muniworks_dispatch` switch keyed on
  `relative_y * 2 + relative_x`.
- **NOT used:** FIRS's `asphalt` ground spriteset. We keep the
  engine's `GROUNDSPRITE_CLEARED` so the Munitions Works ground
  reads the same as the rest of the Outpost compound.
- **Attribution:** `mod/newgrf/LICENSES.md`.

### Border markers (Phase 6, #59) — Auz Fences via GS

- **Source:** `AuzObjects Fences` pack (BaNaNaS / GarryG, GPLv2)
  loaded as a soft runtime dependency. Specific object: **Wire
  Mesh** (local id `0x24`, GRF id `0x47477002`).
- **Placement path:** Game Script. The GS resolves the in-game
  ObjectType via `GSObjectType.ResolveNewGRFID(grfid, local_id)`
  every tick until success, then calls
  `GSObjectType.BuildObject(type, view, tile)` for every tile on
  the territory perimeter. The Stage 1.1 dot-sign placer is kept
  as a fallback when the Auz pack isn't installed.
- **No 2CC tinting.** Auz Fences are not 2CC-ready. Per the
  task-doc fallback rule we accept the loss of company-coloured
  borders in exchange for the real-fence visual. The perimeter
  IS still identifiable by its position relative to each company's
  Outposts; this matches the situation the older procedural-fence
  branch already lived with.
- **Player infra skip:** boundary tiles that already carry a
  rail / road / station / industry are skipped (see
  `MainGS::HasPlayerInfra` in `mod/gs/main.nut`).

### MATE wagon visuals (Phase 7, #61, #78) — Iron Horse + Road Hog

Phase 7 was the survey only; Phase 8 (implementation) carries to
Stage 1.9. Locked candidates:

- **Rail (MATE):** `iron-horse` (andythenorth, GPLv2). Gen 1
  (~1850-1900) + Gen 2 (~1900-1950) flatbeds / hoppers cover the
  pre-1950 era. The `GestaltGraphicsPrecompositedCargo` pipeline
  shows staged fill levels — meeting the "load is visible on the
  vehicle" requirement.
- **Road (MATE):** `road-hog` (andythenorth, GPLv2). Pre-1950
  flatbed trucks: `stakebeck_flat` (1860), `rackwood_flat`
  (1900), `chainburn_flat` (1910), `windergill_flat` (1939),
  `stancliffe_flat` (1940). Same staged-fill pipeline.
- **Troops + Civilians wagons: DROPPED from scope.** No vehicle
  set meaningfully visualises a passenger fill level; we ride
  whatever passenger coach the player picks. Saves the entire
  bespoke-or-reuse branch for passenger stock.
- **Soft-dep pattern (mirrors Phase 6):** declare both packs in
  `LICENSES.md` + `mod/README.md`. Graceful fallback to OpenGFX
  default flatbeds when not installed.
- **One mechanic-adjacent change needed for Phase 8:** drop
  `CC_COVERED` from the MATE cargo class in `warworks.nml` so
  open flatbeds refit. Verify refit against the default OpenGFX
  fleet AND Iron Horse + Road Hog before flipping.
- **Backup if Iron Horse isn't Euro enough at playtest:** DB Set
  XL. Era purity stronger; fill-viz weaker. Survey doc:
  `design/stage1.8_notes.md`.

### Outpost tower / hut / Barracks (Phases 2/3/5) — deferred to 1.9

The original Stage 1.8 task doc planned all three swaps via the
`AuzObjects Military` pack. License gate passed (GPLv2) in
Phase 0 and the pack is acquired and decoded locally under
`mod/newgrf/sprites/_auz_source/` (gitignored). What blocked the
swaps:

- Auz GRFs use the **advanced varact-2 spritelayout chain** that
  our `auz_extract.py` parser only handles down to action-00 /
  action-04. Following the chain to sprite-id lookups would take
  another half-day of parser work.
- The chroma-key-screenshot workaround discussed in this session
  needs OpenTTD's GUI viewport to render. Dedicated mode under
  Xvfb (the soak rig's path) refuses with `Screenshot failed!`.
  GUI mode under Xvfb is plumbable but not trivial; the path is
  documented as a Stage 1.9 follow-up.
- Falling back to bespoke procedural (the original `art_notes.md`
  direction) is always available via `build_sprites.py`. Pure
  cost-of-time tradeoff against the Auz route's quality.

Decision for Stage 1.9: **pick ONE of**:
1. Finish the `auz_extract.py` action-02 walker, extract the
   target spritelayouts cleanly. Highest quality, highest cost.
2. GUI-mode-Xvfb chroma-key route. Loses 2CC tinting (acceptable
   for tower/hut, debatable for Barracks), medium cost.
3. Stay bespoke via `build_sprites.py`. Lowest cost, lowest
   quality ceiling.

No locked-in winner yet — Stage 1.9 planning session picks.

---

## Outpost storage display — design intent (locked 2026-05-30)

Replaces the current 4-way perimeter rotation (Stage 1.8 #24:
crates / pallets / hut / shed with 2 MATE + 2 TRPS tiles). The
user has specific plans for what the Outpost should communicate
visually about its Materiel and Troops stockpiles.

### Materiel display — multiple "in shed" + "on the ground" states

Materiel appears on a subset of perimeter tiles, shown either:
- **In sheds** — using the Auz shed sprites we already have:
  - `auz_shed_crates_right` (shed full of crates)
  - `auz_shed_materiel_right` (shed full of Materiel barrels)
  - `auz_shed_empty_right` (shed drained)
- **On the ground** — using uncovered cargo sprites:
  - existing procedural `spr_crates` / `spr_pallets`
  - or new Auz "stacked materiel on grass" if extracted later.

Drain state per tile via the per-tile rank mechanism we already
have (`sw_compute_tile_rank` → `incoming_cargo_waiting("MATE") >=
rank * 125`).

Open question for implementation: which subset of perimeter tiles
get sheds vs. uncovered ground stockpile? Random per-Outpost via
`random_bits`, or deterministic by perimeter index?

### Troops display — 3 tiles on a southern edge only

Troops appear ONLY on three perimeter tiles, on **one of the
southern edges** of the 3×3 compound (south-west or south-east —
designer's choice or per-Outpost flip; the other 5 perimeter
tiles never show troops, even if TRPS is full).

The three troop-display tiles cycle through **many different
sprites** to indicate troop count granularly — not just full /
empty. Likely sprite ladder (to be confirmed at implementation):

- 0 troops          → empty grass
- low count         → single sentry or 1-2 marchers
- medium count      → small column (e.g. `auz_army_grass_left`)
- high count        → larger marching formation
- at-cap / surplus  → maximum visible deployment

Sprites needed beyond what we have:
- Sentries / 1-2 soldiers (small group).
- Multiple marching column variants (different sizes).
- Possibly "stationary parade" vs "in formation" variants.

(Existing `auz_army_grass_left` + `_right` mirrored covers the
middle of the ladder; rest comes from future captures.)

### Compound fence ring (Stage 1.8) — coexists

The 8 GS-placed fence pieces on the 1-tile ring AROUND the 3×3
compound (PlaceCompoundFence in mod/gs/main.nut) sit OUTSIDE the
storage display and stay regardless. Storage display lives ON the
compound's perimeter tiles; fence lives OUTSIDE.

### Implementation hooks

Most of this is a Stage 1.9 task. Captured here so the design
intent doesn't get lost. See `design/stage1.9_tasks.md` Phase 1/2
for the touch points (Outpost spritelayout chain, perimeter
state-pick switches).
