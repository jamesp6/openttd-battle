# Stage 1.9 — implementation notes

Carry-over from Stage 1.8 + worldgen reliability pass. Work landed in
this stage is grouped by phase below. Items still open at the bottom.

---

## Phase 0 — sprite-acquisition route (effectively moot, 2026-05-30)

The Stage 1.8 final pass landed the chroma-key screenshot pipeline
(`scripts/chroma-extract.py` + `scripts/regen-auz-spritesets.py`) and
already used it to ship the Outpost tower, hut/shed, Barracks visual
composition, and border flag. The Stage 1.9 task-doc Phase 0 matrix
(A: NFO parser, B: chroma-key, C: bespoke procedural) is therefore
**resolved in favour of B** by precedent — no fresh decision needed.

---

## Phase 4 — MATE wagon cargo-class drop + soft-dep docs (landed)

- `mod/newgrf/warworks.nml` cargo class for MATE is now
  `bitmask(CC_PIECE_GOODS)` only — dropped `CC_COVERED`. Open
  flatbeds, gondolas and hoppers from Iron Horse / Road Hog refit
  cleanly. The per-engine `cargo_allow_refit` override on the
  vanilla Steel Wagon stays as a fallback when neither soft-dep
  pack is installed; consequence is that vanilla Goods Vans no
  longer auto-refit MATE, which is the intended Stage 1.8 Phase 7
  "load visible on the vehicle" outcome.
- `mod/newgrf/LICENSES.md` gained dedicated entries for
  **Iron Horse** (`andythenorth/iron-horse`) and **Road Hog**
  (`andythenorth/road-hog`) under the runtime-dependencies section,
  both GPLv2-verified 2026-05-30. No sprite is consumed from either
  pack at compile time; the dependency is pure refit play (player
  installs pack → its wagons take MATE).
- `mod/README.md` install table picks up both packs with a fallback
  note pointing at the vanilla Steel Wagon path.
- NML compiles clean (`nmlc 0.9.0`, 40 sprites, no new warnings beyond
  the two pre-existing ones on `sw_no_cargo_suffix` and the Auz guard
  tower animation pixels).

**Verification deferred** to a soak run with Iron Horse + Road Hog
installed on the VM. The change is mechanical and has no save-format
impact.

---

## Phase 5 — Raw-output pinning (#79) (landed)

The Stage 1.5 attempt to override vanilla raw industries via the
NewGRF `produce_256_ticks` callback was confirmed IGNORED at the
time. The engine does not let an external GRF override vanilla
production. The GS-side clamp via `GSIndustry.SetProductionLevel`
is the only path the engine supports.

What landed:

- `mod/gs/config.nut` adds two knobs:
  - `raw_production_pin` (bool, default `true`) — master kill switch.
  - `raw_production_level` (4–128, default `16` = 100% of vanilla) —
    the engine production multiplier the GS clamps every monthly raw
    producer to.
- `mod/gs/main.nut` gains `MainGS::PinRawProduction()` which:
  - resolves the raw cargo-id set from `Config.munitions_raw_labels`,
  - builds the set of industry types producing any of those cargoes
    (single pass over `GSIndustryTypeList`),
  - iterates `GSIndustryList()` and calls `SetProductionLevel(iid,
    Config.raw_production_level, false, null)` on every match.
  - `show_news = false` prevents the per-industry news spam that
    monthly re-pinning would otherwise generate.
- Wiring: called once at the end of `RunPostGenSetup` so the first
  month's logs reflect the post-pin reality, and again at the top of
  every `ProcessMonthEnd` to re-pin against the engine's monthly
  random walk between snaps. The walk still happens between our pins
  but the long-term mean is anchored.
- Verbose log line `[raw-pin] Re-pinned N raw industries to level L
  (~P% of vanilla)` appears when `verbose_logging` is on (default
  true in 1.x).

**Limitations:**

- Engine `prod_level` minimum is 4 (= 25%) and maximum is 128
  (= 800%). The backlog title "~200 units/month" is below 25% on
  Coal Mine etc., so genuinely capping to 200/month is not possible
  via this API alone — we hit the 25% floor first. The realistic
  goal is "predictable" not "low" — 100% with no random-walk drift
  is the default.
- Snap-on-pin is immediate (no easing). With monthly cadence the
  level moves in 1-month steps which is fine for a slow-build
  strategy game; if it shows up as feeling jumpy in playtest, drop
  `raw_production_level` to a fixed lower value (e.g. 8 = 50%) so
  the snap is always to the same value.

---

## Phase 6 — Deterministic corner founding (#80) (landed)

`MainGS::EnsureResourceCoverage` previously used `GSBase.RandRange`
inside its 4-attempt placement retry loop, so the per-corner industry
layout varied run-to-run on the same map seed. Replaced with a fixed
deterministic retry sequence:

1. Attempt 1 — original anchor, full `resource_radius` scan
   (the corner-square scan that already worked in the success path).
2. Attempts 2-5 — anchor shifted by ±`resource_radius` along each
   cardinal axis, each with the same `resource_radius` scan. Total
   reachable area is now ≈ 3 × radius square centred on the anchor,
   covering the neighbouring squares the original scan couldn't
   reach.
3. Attempt 6 — last-ditch: same anchor, doubled radius
   (`2 * resource_radius`). Covers the wide-area fallback case.

`RandomTileNear` is no longer called from this path (left in place;
not used elsewhere). All offsets are pure function of `anchor` +
`Config.resource_radius`, so the placement sequence is identical for
identical (map seed, corner index, raw label) tuples.

Per-attempt log line `[postgen] attempt N/6 @ tile (dx=...,dy=...)
-> placed T | fail` records the deterministic path for replay
analysis.

**Verification deferred** to the same soak run as Phase 4: 5 fixed
seeds, observe the per-corner industry coverage logged by
`RunPostGenSetup`, confirm identical placement across re-runs of the
same seed.

---

## Phase 3 tail — Barracks Materiel-storage display (landed)

Barracks footprint reorganised. The composition went from "huts /
parade / huts" to "sheds / huts / parade":

```
y=0  shed shed shed shed   (Materiel storage, state-driven)
y=1  hut  hut  hut  hut    (brick barracks, doors facing south)
y=2  par  par  par  par    (parade ground with marching column)
```

What changed in `mod/newgrf/warworks.nml`:

- New spritelayouts `sl_barracks_shed_empty`,
  `sl_barracks_shed_full_crates`, `sl_barracks_shed_full_materiel`
  reusing the existing Auz shed sprites the Outpost perimeter
  already uses. Same vocabulary for "Materiel storage" across both
  industries.
- New switch chain `sw_barracks_shed_rank` → `sw_barracks_shed_state`
  → `sw_barracks_shed_full_pick`. The rank switch stores
  `relative_x + 1` (so the four back-row tiles get ranks 1..4) in
  temp register 0x43; the state switch then gates on
  `incoming_cargo_waiting("MATE") >= LOAD_TEMP(0x43) * 200` in
  PARENT scope. Sprite ladder lines up with the user spec:
  MATE = 0/200/400/600/800/1000 ⇒ 0/1/2/3/4/4 sheds full.
- The full-variant pick alternates `crates`/`materiel` by
  `relative_x % 2` for visual variety along the row.
- New industry-tile item `barracks_shed`. The old `barracks_hut_b`
  item + `sl_barracks_hut_b` spritelayout were removed; the front-
  row tiles now use `barracks_parade` (which was the middle row).
- The middle row uses `barracks_hut_a` (Auz brick barracks, door
  facing south → toward the new front-row parade).
- `tilelayout barracks_layout` rewritten to match the new
  composition.
- Accepted cargoes and the `produce_cargo_arrival` callback are
  unchanged. The Materiel cap stays at 1000.

NML compiles clean. Industry-tile count went from 9 to 10
(added `barracks_shed`); spritegroup count went from 15 to 16. The
spritesets `spr_auz_barracks_house_right` and
`spr_auz_barracks_tent_right` are now orphaned but harmless — kept
in the GRF in case we want them back later.

---

## Phase 4b — Outpost storage display redesign (landed)

The Stage 1.8 4-way random-rotation perimeter (crates / pallets /
hut / shed with random per-Outpost rotation) is gone. Replaced
with a deterministic position-driven layout:

```
(0,0) shed   (1,0) shed   (2,0) shed     — north edge, MATE
(0,1) crates (1,1) tower  (2,1) pallets  — middle row (MATE except centre)
(0,2) troops (1,2) troops (2,2) troops   — SW edge, TRPS cascade
```

### MATE zones

Five MATE-display tiles share one rank scheme: `MATE >= rank * 200`
against the 1000-unit cap. Ranks 1..5 are assigned by position
back-to-front so the compound visually drains from the front as
Materiel is consumed:

| Position | Rank | Sprite |
|---|---|---|
| (0,0) NW shed | 1 (full ≥ 200) | Auz shed, crates or materiel by tile parity |
| (1,0) N shed  | 2 (full ≥ 400) | Auz shed |
| (2,0) NE shed | 3 (full ≥ 600) | Auz shed |
| (0,1) W ground | 4 (full ≥ 800) | procedural `spr_crates` |
| (2,1) E ground | 5 (full ≥ 1000) | procedural `spr_pallets` |

Three north sheds use Auz `auz_shed_*` sprites (same vocabulary as
the Barracks back row). The two flanks use procedural
`spr_crates` / `spr_pallets` for visual contrast (covered vs
uncovered storage).

### TRPS cascade on the SW edge

Three tiles (0,2)(1,2)(2,2) share a 4-level sprite ladder
(`spr_auz_troops_lvl1..4`, extracted from the new Auz captures).
Sprites are transparent and layer over `GROUNDSPRITE_CLEARED`.

Per-tile cascade share:

```
share_tile_x = max(0, TRPS_waiting - 400 * relative_x)
level_tile_x = clamp(share_tile_x / 100, 0, 4)
```

So tile (0,2) fills first across the 0..400 TRPS band, tile (1,2)
across 400..800, tile (2,2) across 800..1200. At 1200 TRPS waiting
the entire SW edge is at lvl4 and stays saturated through 1600+.

The capture pipeline extracted the source PNGs at 1× game zoom
(NOT 4× — they were pre-cropped); the spritesets use
`scripts/regen-auz-spritesets.py`'s canonical anchor formula
(`xrel = -(w//2) - 1`, `yrel = -(h - 32) - 1`).

### Switch chain

Replaces the Stage 1.8 chain entirely. New chain:

```
sw_supply_build_gate (SELF, construction_state)
  └─ sw_perimeter_dispatch (SELF, relative_y)
        ├ y=0 → sw_north_shed_rank   (SELF)  stores rank 1..3 in 0x43
        │         └─ sw_shed_state   (PARENT) MATE >= rank*200
        │              └─ sl_shed_empty / sw_shed_full_pick → sl_shed_full_{crates,materiel}
        ├ y=1 → sw_middle_ground_rank (SELF)  stores rank 4 or 5 in 0x43
        │         └─ sw_ground_state (PARENT) MATE >= rank*200
        │              └─ sl_supply_empty / sw_ground_full_pick → sl_ground_{crates,pallets}
        └ y=2 → sw_troops_idx        (SELF)  stores tile_idx 0..2 in 0x46
                  └─ sw_troops_level (PARENT) computes level 0..4 in 0x47
                       └─ sw_troops_pick → sl_troops_{empty,lvl1..lvl4}
```

Temp register layout for the perimeter chain:
- 0x40 — tower CC palette (kept, used by tower tile only)
- 0x43 — MATE rank 1..5 (sheds + ground)
- 0x46 — Troops cascade tile_idx 0..2
- 0x47 — Troops sprite-ladder level 0..4

### Removed (no longer needed)

The Stage 1.8 random-rotation machinery — `sw_load_industry_rotation`,
`sw_load_tile_rank_rotation`, `sw_compute_perimeter_index`,
`sw_compute_tile_rank`, `sw_pick_supply_by_pos`, `sw_crates_state`,
`sw_pallets_state`, `sw_hut_state`, `sl_supply_crates`,
`sl_supply_pallets`, `sl_supply_hut_full`, `sl_supply_hut_empty` —
are all removed. The 4-way rotation seed used random_bits; the new
chain is fully deterministic by position, so the perimeter look is
identical run-to-run for the same Outpost.

NML compiles clean (44 sprites, 5 newly encoded = the 4 troop
levels + 1 from the previous Barracks shed pass; spritegroups
unchanged at 16/256).

### New sprites in the GRF

- `mod/newgrf/sprites/auz_troops_lvl1.png` (76×73)
- `mod/newgrf/sprites/auz_troops_lvl2.png` (70×73)
- `mod/newgrf/sprites/auz_troops_lvl3.png` (74×73)
- `mod/newgrf/sprites/auz_troops_lvl4.png` (68×73)

Sourced from `\\192.168.178.101\documents\3D Models\Warworks\
_Troops_lvl{1..4}.png` (Auz Military captures, GPLv2 — same
attribution path as the existing `auz_*` sprites). Staged through
`captures/troops_lvl{1..4}.png` then run through
`chroma-extract.py --scale 1` (the source PNGs were already at
1× game zoom and already alpha-transparent, so the script just
quantised them to the DOS palette).

---

## Phase 4c — Half-length passenger coach (landed, v1)

### What landed

- `mod/newgrf/sprites/ih_passenger_gen2c.png` — Iron Horse
  `passenger_car_pony_gen_2C.png` (chassis
  `6_axle_solid_express_32px` = 32 px = half-tile wide), GPLv2.
  Vendored as DOS-paletted 8bpp via the new
  `scripts/ih-prep.py` script (blue chroma → palette index 0,
  no cropping; NML indexes sub-rectangles).
- New `ww_passenger_coach` train item in `warworks.nml`:
  - `length: 4` (half-tile, in 1/8-tile units — matches the user
    spec "0.5 units or integer multiple").
  - `default_cargo_type: PASS`, `cargo_allow_refit: [PASS, TRPS]`.
    Both are PASSENGERS-class so the refit is genuine.
  - `introduction_date: 1900-01-01`, capacity 20, 120 km/h,
    8 ton — placeholder stats from a rough Iron Horse-style
    early steam-era coach.
- New `sw_passenger_loaded_pick` switch reads NML variable
  `cargo_count` (action-2-var 0xBC) and picks between the empty
  and loaded spritesets:
  - `cargo_count == 0` → `spr_ih_passenger_empty` (sub-row 1)
  - `cargo_count > 0`  → `spr_ih_passenger_loaded` (sub-row 2)
  The condition is **persistent** (matches the player's mental
  model: doors stay closed while laden, regardless of whether
  the wagon is at a station or in transit), not the engine's
  transient loading-state visual which only fires during a
  cargo transfer at a station.
- `mod/newgrf/LICENSES.md` records the in-tree sprite
  attribution under a new entry — separate from the existing
  runtime soft-dep on Iron Horse (which is "the player owns
  Iron Horse wagons that refit MATE"; this is "we vendor one
  Iron Horse PNG into our own GRF").
- `mod/newgrf/lang/english.lng` adds `STR_VEH_PASSENGER_COACH`.

### v1 limitation — broadside-only

Iron Horse's spritesheet has variable per-cell heights (broadside
cells 16 px, 3/4-view cells 24 px, N/S end-view cells 29 px but
all-blue for symmetric vehicles per the "LEAVE BLANK FOR
SYMMETRIC VEHICLES" convention). A clean 8-direction extraction
needs per-cell crops + a symmetric-mirror table. v1 ducks both
by duplicating the E broadside cell into all 8 directional slots
of each spriteset — the coach always renders facing east
regardless of travel direction.

Visually wrong but the (un)laden door switch mechanic ships
working. Polish path is straightforward: replace each direction
in the two spritesets with the right (x, y, w, h) sub-rectangle
from the IH sheet, mirroring NE→SW / E→W / SE→NW as needed.
Per-cell coordinates documented in the long comment block above
the spritesets.

### New tooling

`scripts/ih-prep.py` — converts an Iron Horse RGB source PNG with
blue chroma `(0,0,255)` into an NML-ready 8-bit DOS-paletted PNG
(blue → palette index 0 = transparent; no cropping). Counterpart
to `scripts/chroma-extract.py` which keys magenta + crops to
bbox. Reusable for any future Iron Horse / Road Hog sprite
imports.

### Compile state

- NML compiles clean (61 sprites total, 5 train items, no new
  warnings).
- 16 orphaned + 17 duplicates reported by nmlc reflect the
  duplicate broadside cell across the 16 directional slots
  (8 empty + 8 loaded) — expected for the v1 broadside-only
  hack; will disappear once unique per-direction sprites land.

### Verification deferred

(Un)laden switch needs in-game verification on the VM: build the
coach in a depot empty (should show "doors open" sprite), couple
to a locomotive and load passengers (should switch to "doors
closed" sprite), confirm the visual persists while in transit
and while parked at a station with cargo on board.

---

## Phase 7 — handoff (closures landed; tag pending verification)

### Backlog items marked complete via API (2026-05-30)

All seven items from the task-doc Phase 7 closure list are now
`status = completed` on the backlog service. Detailed notes
attached to each item record the work + cross-reference the
relevant section of this file.

| ID | Title | Status |
|---|---|---|
| #60 | Outpost hut swap | **completed** — Stage 1.8 final pass (Auz shed sprites). |
| #61 | MATE wagon visuals | **completed** — Stage 1.9 Phase 4 (`CC_COVERED` drop + Iron Horse / Road Hog soft-dep docs). |
| #62 | Outpost tower swap | **completed** — Stage 1.8 final pass (Auz Guards Towers sprite). |
| #66 | Hut wrong-sprite bug | **completed (MOOT)** — Stage 1.8 final pass replaced the buggy chain; Stage 1.9 Phase 4b removed the rest of the perimeter rotation. The reproducer no longer exists. |
| #78 | Troops + Civilians wagons | **completed (v1)** — Stage 1.9 Phase 4c half-length passenger coach with `cargo_count`-driven (un)laden door switch. v1 broadside-only; per-direction polish noted as carry-over. |
| #79 | Raw-output pinning | **completed** — Stage 1.9 Phase 5 (`PinRawProduction()` GS clamp). |
| #80 | Deterministic corner founding | **completed** — Stage 1.9 Phase 6 (cardinal-shift retry sequence). |

### Tag `stage-1.9-prototype` — pending playtest verification

Tag not applied yet. Playtest comes later per user direction;
tagging before in-game verification of the (un)laden switch,
the perimeter rewrite, and the raw-output pinning would freeze
a build that hasn't been confirmed to work. Tag command to run
after verification:

```bash
git tag -a stage-1.9-prototype \
  -m "Stage 1.9 prototype: Outpost storage redesign, raw-output pin, deterministic corners, half-length passenger coach"
```

### Verification checklist for playtest

What to confirm before tagging:

1. **Phase 4 (#61 MATE wagons)** — install Iron Horse + Road Hog,
   build a flatbed/hopper, refit to Materiel, verify cargo is
   visible on the wagon body and that the GRF load order is clean.
2. **Phase 4b (Outpost perimeter)** — build an Outpost, confirm
   the visual zoning: 3 sheds along the north edge fill
   left-to-right as Materiel is stocked; 2 ground stockpiles on
   W/E flanks fill last (ranks 4/5 at MATE ≥ 800/1000); 3 SW-edge
   tiles show cascading Troops sprites as TRPS waiting rises
   through 100/200/.../1200. Two Outposts on the same map should
   look identical (no random per-Outpost rotation any more).
3. **Phase 3 tail (Barracks)** — build a Barracks, confirm the
   four back-row shed tiles fill left-to-right as MATE rises
   through 200/400/600/800.
4. **Phase 4c (#78 passenger coach)** — build the "Passenger
   Coach" in a depot. Empty wagon → "doors open" sprite. Load
   passengers/troops → "doors closed" sprite. Verify the visual
   persists while parked and in transit (not just during the
   station loading animation).
5. **Phase 5 (#79 raw-output pinning)** — start a new game,
   observe `[raw-pin] Re-pinned N raw industries to level L`
   log lines monthly. Vanilla raws should sit at ≈100% production
   indefinitely.
6. **Phase 6 (#80 deterministic corner founding)** — start two
   new games with the same map seed. Per-corner industry layouts
   must be identical between the two runs. Check the
   `[postgen] attempt N/6 …` log lines record the same placement
   tiles.

### Carry-overs out of Stage 1.9 scope

These survive into a later stage (Stage 2.0+ unless picked up
sooner):

- **Phase 4c polish** — replace the broadside-only passenger
  coach spritesets with proper per-direction cells from the
  Iron Horse sheet (NE/E/SE unique, SW/W/NW mirrored, N/S left
  as the IH-empty convention or filled from an alternate
  source). Coordinates already discovered: NE/SE/SW/NW cells at
  `x ∈ {73, 143, 193, 263}` with `w=26, h=24`; broadside cells
  `x ∈ {104, 224}` with `w=33, h=16`; N/S end-views
  `x ∈ {60, 180}` with `w=8` (blank for symmetric vehicles in
  gen_2C).
- **Euclidean-circle radius (#69)** — explicit out-of-scope per
  the Stage 1.9 task doc.
- **Engine-string edits (#74)** — needs C++ fork (Tier D); out
  of mod-only scope.
- **Anything multiplayer / enemy (Stage 2.x).**
