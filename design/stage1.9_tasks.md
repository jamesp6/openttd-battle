# Stage 1.9 — Carry-over art + worldgen reliability

> Stage 1.8 ("art pass") shipped a partial set of visual swaps
> under a scoped-down brief (license + docs + Phase 4 Munitions
> Works + Phase 6 border fence + Phase 7 wagon decision). The
> outstanding building swaps (Outpost tower, hut, Barracks) and
> the wagon implementation carry over to **Stage 1.9**.
>
> Stage 1.9 also picks up the worldgen + supply-reliability work
> the original Stage 1.7 doc deferred: backlog #79 (raw-output
> pinning) and #80 (deterministic corner founding).
>
> Locked decisions from Stage 1.8 are captured in
> `design/art_notes.md` and the matrix in
> `design/stage1.8_notes.md` Phase 7. This task file picks them
> up unchanged — concept is not re-litigated here.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/art_notes.md` — locked Phase 4 / 6 / 7 decisions
> - `design/stage1.8_notes.md` — survey + carry-over rationale
> - `design/concept.md` §11 — locked design parameters
> - Backlog #62 (Outpost tower), #60 (hut), #66 (hut bug —
>   moot or fix), #61 (MATE wagon), #78 (Troops/Civilians —
>   #78 re-opened with Iron Horse Autocoach pattern), #79, #80
>
> **Stage 1.9 scope:**
> - Auz Guards Towers swap for Outpost tower (#62, super #62)
> - Auz hut swap for Outpost perimeter hut (#60, mooting #66)
> - Auz Barracks / tents composition for Barracks (Phase 5)
> - Iron Horse + Road Hog soft-dep for MATE wagons (#61)
> - Troops + Civilians wagon visuals via Iron Horse Autocoach
>   pattern (#78, re-opened) — condition switched from engine
>   "loading" state to **(un)laden** (persistent, cargo-amount-driven)
> - Outpost storage display redesign — south-edge Troops tiles +
>   sprite ladder (Phase 4b); design + impl both land in 1.9
> - Worldgen: #79 raw-output pinning, #80 deterministic corner
>   founding
>
> Single company. No enemy.

---

## Phase 0 — Prerequisites

- [ ] Stage 1.8 complete and tagged (`stage-1.8-partial` is the
      acceptable end-state; full `stage-1.8-prototype` is not
      blocking).
- [ ] Pick the sprite-acquisition route for Auz buildings
      (Phases 1-3). One concept-locked decision before any code:

      | Option | Cost | Quality |
      |---|---|---|
      | A. Finish `auz_extract.py` action-02 walker | half-day eng | highest — clean spritesets, full orientations, 2CC where Auz supports it |
      | B. GUI-mode-Xvfb chroma-key screenshot route | medium | loses 2CC, RGB-only sprites |
      | C. Bespoke procedural via `build_sprites.py` | low | lowest — geometric placeholder quality, but full control |

      Default starting position: A. Falls through to C if the
      parser proves intractable a second time.

## Phase 1 — Outpost tower swap (#62, supersedes Auz tower)

- [ ] Per Phase 0 decision (A / B / C), produce
      `mod/newgrf/sprites/auz_tower.png` (option A or B) or
      regenerate `outpost.png` tower region via
      `build_sprites.py` (option C).
- [ ] Add or replace `spr_tower` in `warworks.nml` to point at
      the new asset.
- [ ] Verify on flat ground + every slope variant the Outpost
      can sit on (Stage 1.3 flat-3×3 slope check bounds the
      footprint).
- [ ] Confirm 2CC tinting behaviour. If option B (chroma-key),
      accept the loss of 2CC and update `art_notes.md` to
      document the regression.
- [ ] Test: build an Outpost, confirm tower reads cleanly at
      all zoom levels and slopes.

## Phase 2 — Outpost hut swap (#60, moots #66 if procedural chain removed)

- [ ] Per Phase 0 decision, produce
      `mod/newgrf/sprites/auz_hut_*.png` (one or more variants)
      OR regenerate the procedural hut region.
- [ ] **Decision (record in `art_notes.md`):** does the Auz hut
      ship full / empty stockpile variants, or just one?
      - If single sprite → drop the per-tile stockpile-state
        switch chain entirely (it is the suspected source of
        #66 — see `design/stage1.8_notes.md` "Bug #66" section).
      - If full / empty variants → keep the chain but rewrite
        `sw_compute_tile_rank` so registers `0x43` and `0x45`
        are written in **PARENT scope** before the
        PARENT-scope `sw_*_state` reads them. The current
        SELF-only path is the strongest hypothesis for #66.
- [ ] Test: build + stock + drain an Outpost. Verify the #66
      reproducer ("one hut perimeter tile shows wrong sprite
      when stocked") does NOT recur. If the procedural chain
      was removed, this is automatic; if the chain stays, this
      is the regression test that confirms the PARENT-scope
      rewrite worked.

## Phase 3 — Barracks swap (Phase 5 of original 1.8)

- [ ] Per Phase 0 decision, produce Auz barracks / tent assets
      OR regenerate procedural Barracks composition.
- [ ] Preserve `MATE + PASS → TRPS` production rules untouched
      (Stage 1.5 Phase 3). Visual only.
- [ ] Test: build a Barracks, confirm visual reads as barracks
      and Troops production unchanged.
- [ ] **Materiel-storage visual on Barracks tiles** (carried over
      from Stage 1.8 playtest, 2026-05-30). The Outpost perimeter
      rotation now splits 2 MATE + 2 TRPS state-driven tiles per
      compound (Stage 1.8 #24). Mirror the same pattern on the
      Barracks: pick a subset of the 3×4 footprint (e.g. the
      parade-edge tiles or a dedicated depot row) and gate their
      visuals on `incoming_cargo_waiting("MATE") >= <threshold>`.
      Use the same `sw_*_state` switch idiom from
      `mod/newgrf/warworks.nml` (sl_supply_crates / sl_shed_state).
      Goal: player sees Barracks reserves at a glance without
      opening the industry window.

## Phase 4 — MATE wagon implementation (#61; Phase 8 of original 1.8)

Phase 7 of Stage 1.8 produced the survey decision; this phase
implements it.

- [ ] Adjust the MATE cargo class bits in `warworks.nml`: keep
      `CC_PIECE_GOODS`, drop `CC_COVERED` so open flatbeds
      refit. **Verify refit before flipping** against:
      - the default OpenGFX freight fleet,
      - the Iron Horse gen 1 + gen 2 flatbed and hopper stock,
      - the Road Hog `stakebeck_flat` / `rackwood_flat` /
        `chainburn_flat` / `windergill_flat` / `stancliffe_flat`
        pre-1950 truck stock.
- [ ] Declare both packs as soft runtime dependencies in
      `mod/newgrf/LICENSES.md` and `mod/README.md`, mirroring
      the Phase 6 Auz Fences pattern (graceful fallback when
      not installed).
- [ ] Test: build a MATE train and a MATE truck convoy. Verify
      load level is visible on the wagon / truck (the whole
      point of the Phase 7 constraint). Verify cargo throughput
      to the Outpost is unchanged.

## Phase 4b — Outpost storage display redesign (carry-over from 1.8)

Stage 1.8 shipped a 4-way perimeter rotation (crates / pallets /
hut / shed, 2 MATE + 2 TRPS tiles each — see Stage 1.8 task #24).
Playtest verdict: the supply-pickrotation is the right framework,
but the per-tile assignment needs reshaping per the design intent
recorded in `design/art_notes.md` "Outpost storage display":

- **Materiel** appears on a subset of perimeter tiles, either in
  Auz sheds (`auz_shed_*`) or as uncovered ground stockpiles
  (existing `spr_crates` / `spr_pallets`, possibly new
  "stacked-on-grass" Auz captures). Drain by per-tile rank against
  `incoming_cargo_waiting("MATE")` — keep the existing rank
  mechanism.
- **Troops** appear ONLY on three perimeter tiles along **one of
  the two southern edges** of the 3×3 compound (SW edge tiles
  `(0,2)(1,2)(2,2)` OR SE edge tiles `(2,0)(2,1)(2,2)` — pick
  one per Outpost, random or by founder colour). The other 5
  perimeter tiles never show troops.
- The 3 troop tiles use a **ladder of sprites** (multiple
  marching / sentry variants) mapped to `incoming_cargo_waiting
  ("TRPS")` thresholds — granular feedback on troop strength,
  not just full/empty.

Implementation steps:

- [ ] Lock the open design questions surfaced 2026-05-30:
      - which subset of tiles gets sheds vs uncovered stockpile,
      - which southern edge gets the troop tiles (and how the
        choice is made),
      - the exact TRPS thresholds for each rung of the sprite
        ladder.
- [ ] Capture missing troop sprites: small sentry / 1-2 soldiers,
      medium column, large formation, surplus. Follow the
      capture + chroma-extract flow.
- [ ] Replace `sw_pick_supply_by_pos` 4-way rotation with the
      new shed-or-ground + south-edge-troops dispatch in
      `mod/newgrf/warworks.nml`.
- [ ] Test: stock MATE only → only Materiel tiles show full;
      stock TRPS only → only the 3 southern troop tiles change
      sprite; the ladder steps through the visible cargo
      thresholds.

## Phase 4c — Troops + Civilians wagon visuals (#78, re-opened)

Re-opens #78. Stage 1.8 Phase 7 closed it on the premise "no NewGRF
visualises passenger fill level" — Iron Horse Autocoach contradicts
that (changelog v2.17.0: "sprites showing open doors when
loading/unloading"). 1.9 ships the visual but **changes the trigger
condition** from the engine's transient "loading" state to a
persistent **(un)laden** read of `cargo_amount`.

Why (un)laden, not loading-state: the engine's loading-state sprite
shows only while a cargo transfer is actually in progress at a
station. A wagon parked full at a depot, or in transit with cargo
on board, would show closed doors — but with the loading-state
condition it falls back to the default sprite. (Un)laden reads the
wagon's current cargo amount, so the door visual persists across
the whole journey and matches the player's mental model: "doors
open = empty / partially empty, doors closed = laden".

- [ ] Decide route (record in `art_notes.md`):
      - **(a) Soft-depend on Iron Horse** for Civilians (PASS class
        already refits Autocoach) + author a single Troops wagon
        bespoke matching the Autocoach door pattern.
      - **(b) Extract Autocoach sprites** from Iron Horse (GPLv2 +
        attribution) into `warworks.grf`, retool the door switch
        to `cargo_amount`, livery-swap for Troops.
      - **(c) Fully bespoke** Civilians + Troops via
        `build_sprites.py`.
- [ ] Implement the (un)laden door switch in `warworks.nml`:
      - Read `cargo_amount` via the standard vehicle-cargo
        variable (check `newgrf-specs.tt-wiki.net` vehicle
        variables for the cargo-amount register).
      - Two-stage minimum: `cargo_amount == 0` → doors open,
        `cargo_amount > 0` → doors closed. Optional 3-stage:
        empty / partial / full.
      - Apply to BOTH Civilians (PASS) and Troops (TRPS) wagons.
- [ ] Cargo class bits: Troops (TRPS) must keep PASSENGERS-class
      refit so the Autocoach pattern applies.
- [ ] Test: build a Troops train + a Civilians train. Empty
      wagon → doors open. Laden → doors closed. The visual must
      persist while parked / in transit, NOT just during the
      station loading animation.

## Phase 5 — Worldgen: raw-output pinning (#79)

Deferred from Stage 1.7. Raw industries (Coal Mine, Oil Wells,
Iron Ore Mine, Farm, Forest, Power Plant) currently fluctuate
their production over time, which under-supplies the Munitions
Works during slumps and over-supplies during peaks.

- [ ] Survey what the engine exposes: industry production set
      via `GSIndustry.SetProductionLevel` only modulates a
      monthly multiplier; the underlying random-walk is engine
      side. Confirm or refute via `src/industry_cmd.cpp`
      `ChangeIndustryProduction`.
- [ ] Decide route: NewGRF override (set production
      callback returning a constant) vs GS clamp (poll
      monthly, re-set if drift exceeds threshold).
- [ ] Implement + smoke-test.

## Phase 6 — Worldgen: deterministic corner founding (#80)

The Stage 1.5 corner-anchored post-gen setup (`RunPostGenSetup`
in `mod/gs/main.nut`) pre-places a Munitions Works + Barracks
near each map corner. Currently the choice of nearby raw
industries (which the GS funds in `EnsureResourceCoverage`)
depends on whatever the map gen happened to spawn — outcomes
vary run to run.

- [ ] Make the per-corner industry placement reproducible from
      the map seed. The GS already sees the seed via
      `GSGameSettings`; ensure all of `FoundCornerTown` →
      `EnsureResourceCoverage` → `BuildIndustryNear` use
      deterministic ordering and a seed-derived pick when
      multiple candidate tiles tie.
- [ ] Test: same seed → same starter layout. Verify across 5
      seeds.

## Phase 7 — Hand-off prep

- [ ] Tag the build (`stage-1.9-prototype`).
- [ ] Mark backlog items complete with notes:
      - #62 Outpost tower art
      - #60 hut sprite
      - #66 hut wrong-sprite — either MOOT (procedural chain
        removed) or FIXED (PARENT-scope rewrite verified)
      - #61 MATE wagon visuals
      - #78 Troops / Civilians wagons — landed via (un)laden
        door-state switch (Iron Horse Autocoach pattern,
        condition re-pointed at `cargo_amount`)
      - #79 raw-output pinning
      - #80 deterministic corner founding
- [ ] After 1.9 the prototype should be both visually complete
      and worldgen-reliable before Stage 2 multiplayer work.

---

## Reference index

| Doc / file | Why |
|---|---|
| `design/art_notes.md` | Locked Phase 4/6/7 decisions; Stage 1.9 building-swap option matrix |
| `design/stage1.8_notes.md` | Survey, Phase 7 matrix, #66 root-cause analysis |
| `design/concept.md` §11 | Cargo / radius / footprint locked params |
| `mod/newgrf/warworks.nml` | Cargo classes (MATE), tile layouts, sprite chain |
| `mod/newgrf/sprites/_auz_source/` | Decoded Auz PNG + NFO (gitignored) — input for Phase 0 option A |
| `mod/newgrf/sprites/_auz_source/auz_extract.py` | Partial parser — needs action-02 walker for Phase 0 option A |
| `mod/gs/main.nut` | Border placer (Phase 6 pattern to mirror in Phase 4 for wagons) |
| `mod/gs/config.nut` | `border_fence_*` knobs — template for wagon-pack knobs if we ever expose them |
| Iron Horse — github.com/andythenorth/iron-horse | MATE rail wagons (Phase 4) |
| Road Hog — github.com/andythenorth/road-hog | MATE road trucks (Phase 4) |
| AuzMilitaryObjects — BaNaNaS, GarryG | Tower / hut / barracks (Phases 1-3, option A or B) |

## Out of scope for Stage 1.9

- Euclidean-circle radius (#69) — deferred, separate later stage.
- Engine-string edits e.g. strip 'Requires:'/'waiting' (#74) —
  needs the C++ fork (Tier D), out of mod-only scope.
- Anything multiplayer / enemy (Stage 2.x).
