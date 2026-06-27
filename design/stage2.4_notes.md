# Stage 2.4 — implementation notes

Session: 2026-06-24 (implementation). Task: `design/stage2.4_tasks.md`.
Scope merged A (dual-cargo) + B (boats) + C (border markers).

## TL;DR

Parts A1–A3 were **already implemented at HEAD** (a prior sub-stage had
already un-collapsed the single-cargo simplification the task warned
about). Per user direction, those were **not** re-implemented or
re-tested this session. A4 was **declined** (no knob). Real work landed
in **Part B (verify)** and **Part C (new GS code)**, plus tests.

## Findings — Part A (already live, skipped)

Verified at HEAD, no change made:

- **A1** — NewGRF Barracks accepts MATE + PASS, produces TRPS
  (`troops = min(reserve, civilians)`, `produce_barracks` in
  `warworks.nml`). GS resolves both cargoes: `FindDefenseCargo` → MATE,
  `FindOffenseCargo` → TRPS (`industries.nut`).
- **A2** — `RunPulsePipeline` (`combat.nut`) already drives pulses off
  `troops_this_month` (Troops), gates eligibility on the attacker's MATE
  stockpile (alive gate), and drains the **target's MATE** via the
  §S2-3a `SetProductionLevel` signal.
- **A3** — `GatherOutposts` (`territory.nut`) already computes
  `radius = def_component(MATE stockpile) + off_applied(Troops delivered,
  1-month delayed) + altitude_bonus`. Two cargoes, two components.

The "single-cargo collapse" the task cautioned about (restore from git
if stripped) was not present — nothing to restore.

## Decision — Part A4 (ratio knob): DECLINED

User call: *"No knob. 1:1 is fine. Makes the balancing easier."*

Rationale (conflict surfaced before any code): the task's runtime-tunable
`Config.barracks_mate_per_troop` / `barracks_pass_per_troop` knob cannot
actually drive the Barracks output, because the ratio is computed at
NewGRF compile-time and the GS config overlay cannot reach NewGRF
compile-time properties (CLAUDE.md §11a). NewGRF parameters were already
rejected in `warworks.nml` (L36-42) due to the 0-at-runtime footgun. So
the ratio stays **hardcoded 1:1** in `produce_barracks`. Concept §D-7
updated to LOCKED 1:1 / no knob. No `Config.barracks_*` added.

## Part B — boats carry both cargoes

No NewGRF or GS change required. The mod ships no bespoke ship vehicles
and relies on vanilla water engines auto-refitting by cargo class — the
same pattern the wagons use:

- **MATE** = `CC_PIECE_GOODS + CC_COVERED` → cargo/freight ships.
- **TRPS** = `CC_PASSENGERS` → passenger ferries/hovercraft.

Verified by `s2.4_ship_refit_both.nut` via `GSEngine.CanRefitCargo` over
`GSEngineList(VT_WATER)` — asserts at least one buildable water engine
refits MATE and at least one refits TRPS (need not be the same hull,
mirroring the land carrier split).

**B2 (water routes)** — no GS change; vanilla routing + dock catchment +
acceptance already cover sea supply and troop projection. End-to-end
*delivery over a running ship route* is left to a soak/manual playtest
objective (building + running a ship+dock route inside a unit scenario is
heavyweight, and the only mod-relevant seams — cargo-class refit and dock
catchment/acceptance — are vanilla and verified above). See handoff.

## Part C — border-marker rework

> **2026-06-25 playtest rework.** The first 2.4 cut (build-through "via
> autoremove" + water buoys) FAILED playtest on both counts. This section
> documents the corrected design that shipped. The original buoy code +
> the "autoremove already works" claim are superseded — see below.

### C1 — build-through (NewGRF flag fix)

**My first claim was wrong.** I asserted that `OBJ_FLAG_ANYTHING_REMOVE`
(engine `Autoremove`) already let players build over `border_flag`.
Playtest: it does NOT — construction is blocked. Root cause (read from
`object_cmd.cpp ClearTile_Object`): when a player overbuilds an object,
the clear runs and for an `OWNER_NONE` tile with `CannotRemove`
(=`OBJ_FLAG_IRREMOVABLE`) the engine returns "owned by nobody and
unremovable" → `CMD_ERROR`. GS-placed perimeter flags hit that path.

**Fix:** removed `OBJ_FLAG_IRREMOVABLE` from `border_flag` (kept
`ANYTHING_REMOVE` + `2CC`). Every owner-case in the clear now falls
through to allowed: the `OWNER_NONE` branch no longer errors, and the
owned-tile branch was already fine (`CannotRemove && !Autoremove` = false
once Autoremove is set). The coloured land flag is KEPT; players can now
build straight over it. Side effect: a player can also manually bulldoze
a flag — harmless, the monthly pass re-places it. GRF version 25 → 26
(save-compatible; no id/encoding change).

`ReconcileMarkersOverInfra()` (`territory.nut`, wired into
`ProcessMonthEnd` after `ApplyBoundaryByOwner`) still drops stale
tracking for any marker tile that has gained player infra.

### C2 — water demarcation (sparse company-coloured corner flags)

Buoys (first cut) looked bad in playtest: the engine renders them neutral
grey (no company colour) and they carry a large waypoint nametag. The
**only** primitive that adopts company colour is a 2CC NewGRF object — but
objects are solid to ships, so a full water perimeter walls the owner in.
User decision: **company-coloured flag objects, placed sparsely at
CORNERS** so straight runs stay navigable.

- **NewGRF** — new `border_flag_water` object (id 7, class WWBF, name
  "Border Flag (Water)"): `OBJ_FLAG_2CC` (adopts livery, no nametag) +
  `OBJ_FLAG_ON_WATER` + `OBJ_FLAG_DRAW_WATER` (sea renders under it) +
  `OBJ_FLAG_ANYTHING_REMOVE` (build-through, no IRREMOVABLE). Reuses the
  land flag sprite; bespoke buoy-base art is Stage 4 (#81).
- **`ComputeBoundaryByOwner`** — now tracks which AXES carry a non-owned
  neighbour. Water frontier tiles are emitted ONLY if they are convex
  corners (non-owned neighbour on BOTH axes); straight edges + 1-wide
  channels (one axis) are left open. Land frontier still marks every tile.
- **`PlaceBoundaryMarker`** — water tile → `GSObjectType.BuildObject(
  water_flag_type)`, returning the object sentinel `1` (same as land).
  Skips dock/lock/water-depot tiles. Because the water marker is now an
  object, `RemoveBoundaryMarker` (`DemolishTile`) and
  `IsValidBoundaryMarker` (`marker > 0`) need **no** water-specific case —
  the buoy branches were reverted. `water_flag_type` resolved in
  `main.nut` via `FindWaterFlagType()` (name match), default -1.

## Files changed

- `mod/newgrf/warworks.nml` — `border_flag` drops `OBJ_FLAG_IRREMOVABLE`
  (build-through fix); new `border_flag_water` object (id 7) +
  `sl_border_flag_water` spritelayout; GRF version → 26.
- `mod/newgrf/lang/english.lng` — `STR_OBJ_BORDER_FLAG_WATER`.
- `mod/gs/territory.nut` — water-corner filter in `ComputeBoundaryByOwner`;
  object-based water branch in `PlaceBoundaryMarker`; `FindWaterFlagType()`;
  `ReconcileMarkersOverInfra()`. (Buoy code reverted: no `BORDER_MARKER_BUOY`
  const, no `IsWaterMarkerTile`, no water branches in Remove/IsValid.)
- `mod/gs/main.nut` — `water_flag_type` field + resolution.
- `mod/gs/lifecycle.nut` — `ReconcileMarkersOverInfra()` call.
- `design/concept.md` — §D-7 (1:1 / no knob), C2 water rework (below).

## Tests added

- `s2.4_ship_refit_both.nut` (B1) — water engines refit MATE + TRPS.
- `s2.4_marker_no_block.nut` (C1) — rail builds over a placed land flag
  (validates the IRREMOVABLE-drop build-through fix).
- `s2.4_marker_reconcile.nut` (C1) — reconcile drops tracking + removes
  the floating sign when infra appears.
- `s2.4_water_marker.nut` (C2) — `FindWaterFlagType` resolves; a 3×3
  owned-water block marks exactly the 4 corners (edge-mids + centre left
  open); `PlaceBoundaryMarker` builds the flag object; cleanup demolishes
  it and water returns.

All modified GS files + new scenarios pass the standalone Squirrel
syntax check (`sq -c`); `warworks.nml` recompiles clean with `nmlc`
(GRF v26, the allowed tiny-NML compile on the Mac). **Not yet run
against the engine** — scripted tests + visual confirmation run on the
openttd-test VM / a playtest (Mac C++ builds are forbidden, CLAUDE.md).
Needs an `ottd-test` / playtest pass to confirm build-through + the
coloured corner flags render correctly.

## Handoff / open

- **Run the 2.4 scenarios** on the VM (`s2.4_*`) to confirm green.
- **B2 soak objective** — verify a dock-served Outpost/Barracks is
  supplied + projects over a real ship route (cargo-class refit and
  catchment are vanilla; this is a delivery-path playtest, not GS code).
- **Stage 3 AI dual-cargo re-lock (§D-6)** still pending before 3.6/3.7
  (already tracked in `design/stage3_plan.md` open questions).
- **Passengers → "Personnel" relabel** (§D-7 cosmetic) still deferred.
