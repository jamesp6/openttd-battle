# Licenses + attribution — warworks.grf

`warworks.grf` is distributed under **GNU GPL v2 or later**.

The mod consumes sprites from external NewGRFs in two ways:

1. **Soft runtime dependencies** — packs we don't bundle; the player
   installs them via BaNaNaS. The mod's behaviour depends on the
   pack being loaded at runtime.
2. **Bundled sprites** — third-party sprite assets copied into
   `mod/newgrf/.../sprites/` and shipped inside `warworks.grf` as a
   derivative work. Only GPLv2-compatible sources are eligible.

All consumed packs (both kinds) are GPLv2-compatible.

## Bundled sprites (derivative-work sources)

### 2cc TrainsInNML — UP 4000 'Big Boy' (USA)

- **Author:** Transportman + the 2cc TrainsInNML contributors.
- **Source:** <https://github.com/Transportman/2ccts>
- **Upstream BaNaNaS:** in-game Content Downloader, search "2cc
  TrainsInNML" (unique-id `544d0101`).
- **License:** GPL v2 (repository `docs/license.txt`, verified
  2026-06-14).
- **File bundled:** `mod/newgrf/artillery_train/sprites/big_boy_loco.png`
  — verbatim copy of `gfx/Steam/USA_UP_4000_Big_Boy.png` from the
  2ccts repo. 412×498 8-bit palette PNG.
- **Why bundled:** placeholder donor sprite for the artillery train
  locomotive. Big Boy is the longest steam locomotive (1941, UP
  4-8-8-4, ~40m) — visually anchors the "long heavy artillery
  train" silhouette. See `design/concept.artillerytrain.md` §12.1.
- **Modifications planned:** none for first pass. The sprite is
  consumed as-is. Future work tracked in backlog #109 may add
  recolour, palette swap, or compositing overlays — any such
  derivative remains GPL v2 or later.
- **Attribution requirement:** the GRF credits string must name
  the 2cc TrainsInNML upstream when this sprite is in use.

### FIRS — Pyrite Smelter industry sprites

- **Author:** Andy "andythenorth" + the FIRS contributors.
- **Source:** <https://github.com/andythenorth/firs>
  (`src/graphics/industries/pyrite_smelter.png`, retrieved 2026-06-15).
- **License:** GPL v2 (FIRS-wide, `license.pt` in the repo root).
- **File bundled:** `mod/newgrf/artillery_train/sprites/shell_factory.png`
  — verbatim copy of FIRS's pyrite_smelter.png.  800×311 8-bit
  palette PNG, 9 component sprites at known offsets (greeble,
  roaster ×2, chimney, acid plant ×2, metal ×2, office).
- **Why bundled:** placeholder donor sprite for the Shell Foundry
  industry in the artillery train mod.  The Pyrite Smelter
  silhouette (chimney + roasters + acid plant) reads as a heavy
  munitions plant.  See concept.artillerytrain.md §4
  ("Shell Foundry industry — LOCKED option A").
- **Modifications planned:** none for first pass.  Future work
  (backlog #109) may recolour and/or replace specific components
  (e.g. swap acid-plant tanks for shell stockpiles); any
  derivative remains GPL v2 or later.
- **Attribution requirement:** as above.

### Finnish Trainset — GBL covered wagon

- **Author:** juzza1, kyosuke1989 (Finnish Trainset); fork by jfkuayue.
- **Source:** <https://github.com/jfkuayue/Finnish-Trainset-Fix>
  (`gfx/gbl_1.png` = default/closed state, retrieved 2026-06-19).
  Upstream project: <https://dev.openttdcoop.org/projects/finnishtrainset/>.
- **Upstream BaNaNaS:** `4a560101` (Finnish Trainset).
- **License:** GPL v2 (repository `LICENSE`).
- **File bundled:** `mod/newgrf/artillery_train/sprites/shell_boxcar.png`
  — verbatim copy of GBL closed-state PNG.  300×80 8-bit palette PNG;
  8 directions in top 40px row (Finnish `template11` layout).  Used as
  both the cosmetic-wagon donor and the body layer of the numbered
  magazine composites.
- **Derivative work:** the 41 `numbered_wagon_NN.png` composites combine
  this GBL body (lower layer) with the locally-generated numeral overlay
  (upper layer, CC palette index 1 = near-black so it reads on any
  background — NOT company-recoloured).  Composites produced by
  `sprites/_build_numbered_wagons.py`; stay GPL v2 or later.
- **Why bundled:** user-chosen dark covered-wagon body.  Reads as a
  munitions magazine; darker/less colourful than the prior 2cc boxcar.
- **Era note:** GBL introduced 1970 in source; Big Boy is 1941.  Era
  mismatch accepted for the dev GRF; revisit at polish.
- **Modifications planned:** none for the donor body itself.
- **Attribution requirement:** GRF credits string names the Finnish
  Trainset upstream when this sprite is in use.

### 2cc TrainsInNML — Gen2 Flat Wagon (crates load)

- **Author:** Transportman + the 2cc TrainsInNML contributors.
- **Source:** <https://github.com/Transportman/2ccts>
- **Upstream BaNaNaS:** `544d0101` (same package as Big Boy).
- **License:** GPL v2 (same as Big Boy entry above).
- **File bundled:** `mod/newgrf/artillery_train/sprites/shell_wagon.png`
  — verbatim copy of `gfx/Wagons/Gen2/Gen2_Flat_Wagon_Crates.png`
  from the 2ccts repo. 714×257 8-bit palette PNG. Contains 3 rows
  × 8 angles of fill-state variants (light/medium/heavy load),
  ready for `cargo_count` sprite selection.
- **Why bundled:** placeholder donor sprite for the shell wagon
  part of the artillery train consist. Steel-bodied flatbed with
  visible boxed cargo, era-matched to the Big Boy locomotive
  (Gen2 = 1930s+).
- **Modifications planned:** none for first pass. Future work
  (backlog #109) may repaint crates as artillery shells; any
  derivative remains GPL v2 or later.
- **Attribution requirement:** as above.

### Iron Horse — Pegasus loco + cosmetic wagons

- **Author:** Andy "andythenorth" + the Iron Horse contributors.
- **Source:** <https://github.com/andythenorth/iron-horse> (Iron Horse 4).
  Sprites extracted from the locally-built `generated/graphics/iron-horse/`
  PNGs (run `make graphics nml`); spriteset cell geometry + per-direction
  offsets copied verbatim from the generated `iron-horse.nml` templates
  (`spriteset_template_asymmetric_*`, `spriteset_template_symmetric_*`).
- **Upstream BaNaNaS:** `43411223` (Iron Horse 4).
- **License:** GPL v2 (repository `license.pt`).
- **Files bundled** (`mod/newgrf/artillery_train/sprites/`):
  - `pegasus.png` — 2-8-2 Pegasus (LNER P1/P2), FREIGHT_BLACK livery
    body row (y=70).  Used as the permanent towing locomotive at the
    head of the artillery consist.
  - `ih/sliding_wall_car_type_{1,2,3}_pony_gen_{4B,4C,5B,5C,5D}.png` —
    sliding wall vans (15 variants).
- **Use:** Pegasus = artillery tug (STREAM A), STOCK_STANDARD livery
  (body row y=40) for company-colour pixels.  The 15 sliding wall
  vans are standalone numbered buyable vehicles for design review
  (STREAM B), no intro/end dates.  Only the body sprite row (y=10) is
  taken; IH's sprite-stack overlay layers (tail lights etc) are not
  replicated.
- **Modifications:** none to the sprites themselves.
- **Attribution requirement:** GRF credits string names Iron Horse
  upstream when these sprites are in use.

## External NewGRFs consumed (soft runtime dependencies)

### AuzObjects Military — `47475001-AuzObjects_Military`

- **Author:** GarryG (Auz Project Releases)
- **Source:** <https://www.tt-forums.net/viewtopic.php?t=75657>
- **BaNaNaS:** in-game Content Downloader, search "AuzObjects
  Military"
- **License:** GPL v2 or later (verified 2026-05-29 against the
  package's bundled `license.txt` and INFO block declaration:
  `License:GPLv2 or higher.`)
- **Consumed objects:** Guards Towers, Barracks variants, Military
  Tents, Communication Towers, Parade Ground (planned; see
  `design/stage1.8_notes.md` for the current state of integration).

### AuzObjects Fences — `47477002-AuzObjects_Fences`

- **Author:** GarryG (Auz Project Releases)
- **Source:** <https://www.tt-forums.net/viewtopic.php?t=75657>
- **BaNaNaS:** in-game Content Downloader, search "AuzObjects
  Fences"
- **License:** GPL v2 or later (verified 2026-05-29 against the
  package's bundled `license.txt`).
- **Consumed objects:** the perimeter-marker fence used by the GS
  border placer (`mod/gs/main.nut`).

### Iron Horse — `andythenorth/iron-horse`

- **Author:** Andy "andythenorth" + the Iron Horse contributors.
- **Source:** <https://github.com/andythenorth/iron-horse>
- **BaNaNaS:** in-game Content Downloader, search "Iron Horse".
- **License:** GPL v2 (repository `license.txt`, verified
  2026-05-30).
- **Why we depend on it:** Iron Horse's pre-1950 Gen 1 / Gen 2
  flatbed and hopper stock refit to MATE (we dropped `CC_COVERED`
  from the MATE cargo class in Stage 1.9 Phase 4, see
  `mod/newgrf/warworks.nml`). The `GestaltGraphicsPrecomposited-
  Cargo` pipeline composites cargo crates onto the wagon body —
  Stage 1.8 Phase 7 required "load visible on the vehicle". No
  sprite consumption from this pack; the dependency is purely
  "the player owns wagons that refit our cargo".
- **Fallback:** if Iron Horse is not installed, the per-engine
  `cargo_allow_refit` override on the vanilla Steel Wagon keeps a
  carrier available. The wagon does not visualise fill level.

### Road Hog — `andythenorth/road-hog`

- **Author:** Andy "andythenorth" + the Road Hog contributors.
- **Source:** <https://github.com/andythenorth/road-hog>
- **BaNaNaS:** in-game Content Downloader, search "Road Hog".
- **License:** GPL v2 (repository `license.txt`, verified
  2026-05-30).
- **Why we depend on it:** road counterpart to Iron Horse. Pre-1950
  flatbed trucks (`stakebeck_flat` 1860, `rackwood_flat` 1900,
  `chainburn_flat` 1910, `windergill_flat` 1939, `stancliffe_flat`
  1940) refit MATE with the same precomposited-cargo pipeline. As
  with Iron Horse, no sprite consumption — pure refit play.
- **Fallback:** vanilla road vehicles refit MATE without the
  on-vehicle cargo visual.

## In-tree assets — third-party

### FIRS Body Plant sprites — `sprites/firs_bodyplant.png` + `_snow.png`

- **Author:** Andy "andythenorth" and the FIRS contributors.
- **Source:** <https://github.com/andythenorth/firs>
  (paths `src/graphics/industries/body_plant.png` and
  `_snow.png`, retrieved 2026-05-29). FIRS-wide license file:
  <https://github.com/andythenorth/firs/blob/main/license.pt>.
- **License:** GPL v2 (verbatim GNU GPLv2 text in the FIRS
  `license.pt` file, despite the misleading `.pt` extension).
- **Used in:** the 2×2 Munitions Works industry-tile sprite
  layout (`mod/newgrf/warworks.nml`, Stage 1.8 Phase 4 / #76).
  Four sub-regions of each master PNG are referenced as
  `spr_firs_bp_{low_a,low_b,tall_a,tall_b}` (snow variant
  appends `_snow`). FIRS authors both sheets at the same
  coordinates, so a per-tile `terrain_type == TILETYPE_SNOW`
  switch picks between them. The asphalt ground spriteset is
  NOT used — we keep the engine's `GROUNDSPRITE_CLEARED`
  (non-snow) and `GROUNDSPRITE_SNOW` (snow).

## In-tree assets — first-party

- `sprites/_source/gustav/` — artillery gun source mesh by
  Milo Schnack, **CC-BY 4.0**. The render pipeline lives here
  but the Artillery Train no longer ships in `warworks.grf`
  (Stage 1.9 removal); the standalone development GRF at
  `mod/newgrf/artillery_train/` consumes the render output.
  The raw mesh stays out of git per `.gitignore`.

## Build tooling

- `nmlc` (NewGRF Meta Language compiler) — GPL v2.
- `build_sprites.py` — first-party, GPL v2 with the rest of the mod.
- `grfcodec` / `nforenum` — used during Stage 1.8 for license
  inspection only; not invoked at build time. GPL v2.

## How to add a new soft dependency

1. Verify the source pack is GPLv2-compatible (read the bundled
   `license.txt` or the package's INFO block declaration). Record
   the verification date.
2. Add an entry above naming the pack uid, BaNaNaS search string,
   author, and link.
3. Document which warworks.grf objects consume it (sprite IDs / GS
   calls) so future maintainers can trace the dependency.
4. Surface the dependency to the user via the README install
   instructions.
