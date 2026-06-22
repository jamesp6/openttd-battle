# Stage 2.3c — implementation notes

Live notes for ship + plane + road-vehicle handling. 2.3c sits on top of
2.3a's per-tile sweep and 2.3b's train handling, adding the three
non-train vehicle classes from concept §S2-5.

---

## Session log — 2026-06-22 (whole stage)

Single session took 2.3c from "2.3b green, 2.3c not started" to "all
seven phases implemented, 9 scenarios green on the openttd-test VM".
Branch `feature-b-implementation`. Mod-scope only — no engine fork, no
`src/*.cpp` edits, no local build (VM-only test runs per CLAUDE.md).

### Deliverables

- `mod/gs/sweep_ships.nut` (new) — ship half:
  - `_SweepShipsInDepot(tile, owner, stats)` — Phase 1 ship-depot
    pre-pass. Mirror of 2.3b `_SweepTrainsInDepot` for VT_WATER +
    `IsWaterDepotTile`. SellVehicle + full refund (scrap × multiplier).
    Hooked from `sweep.nut::_SweepDepot` kind=="ship".
  - `_SweepTrappedShips(owner, stats)` — Phase 2 post-pass. Consumes
    `stats.foreign_docks`; for each owner ship at a recorded foreign
    dock, builds a transient water depot nearby (refund),
    SendVehicleToDepot, batch poll-sell (full refund), then demolishes
    the transient depot.
  - `_SweepShipPollSellAll` — shared poll loop (900 iters) so N ships
    travel concurrently; force-sell each as it parks.
  - `_SweepFindShipDepotSite` / `_SweepIsPlainWater` /
    `_SweepSameWaterDepot` — geometry helpers.
- `mod/gs/sweep_planes.nut` (new) — plane half:
  - `_SweepPlanesInHangar(tile, station_id, owner, stats)` — Phase 3
    hangar pre-pass. VT_AIR + `IsStoppedInDepot` + hangar tile of this
    airport → SellVehicle + full refund. Hooked from
    `sweep.nut::_SweepAirport` BEFORE RemoveAirport.
  - `_SweepPlanesOnAirport(owner, stats)` — Phase 4 post-pass. Consumes
    `stats.foreign_airports`; for each owner plane physically on a
    recorded foreign airport tile (not in hangar, not airborne),
    SendVehicleToDepot to fly home (NO sale, NO refund). Refusal →
    `planes_deferred` (vanilla "lost", §S2-5 step 5).
- `mod/gs/sweep.nut` (extended):
  - `_SweepDepot` ship branch → `_SweepShipsInDepot`.
  - `_SweepStation` records foreign DOCK station_ids into
    `stats.foreign_docks`.
  - `_SweepAirport` calls `_SweepPlanesInHangar` before RemoveAirport;
    on RemoveAirport refusal records the airport into
    `stats.foreign_airports`.
  - `ProcessForeignInfraSweep` calls `_SweepTrappedShips` +
    `_SweepPlanesOnAirport` after `_SweepTrappedTrains`.
  - Per-company stats gained `ships_sold`, `ships_evicted`,
    `ships_deferred`, `planes_sold`, `planes_routed`, `planes_deferred`,
    `foreign_docks`, `foreign_airports`. Summary log extended.
- `mod/gs/main.nut` — `require("sweep_ships.nut")` +
  `require("sweep_planes.nut")`.
- `testing/scenarios/_runner/helpers/sweep_fixture.nut` — added
  `SweepFlat`, `SweepFindFlatRect`, `SweepBareGS`, `SweepMarkTileForeign`
  (scratch-fixture scaffolding; the 2.3a/b helpers all hang off
  SpikeBuilder's rail rig, 2.3c needs bespoke water/airport/road).
- 9 scenarios under `testing/scenarios/s2.3c_*.nut`, 152 cases total,
  all PASS at `@seed:17 @map:6` on the openttd-test VM:

  | Scenario                    | Cases | Asserts |
  |-----------------------------|-------|---------|
  | `s2.3c_ship_depot`          | 18 | Phase 1. Ship parked in foreign ship depot → sold, ships_sold≥1, depot cleared, refund>0. |
  | `s2.3c_ship_dock`           | 19 | Phase 2 (UNIT). `_SweepFindShipDepotSite` + predicates + `_SweepTrappedShips` no-op. Dock build needs sloped coast (spike-blocked headless); full integration soak-covered. |
  | `s2.3c_ship_transit`        | 16 | Phase 2. In-transit ship untouched (valid, ships_evicted/sold==0) even when the ship post-pass runs. |
  | `s2.3c_plane_hangar`        | 18 | Phase 3. Plane in foreign hangar → sold, planes_sold≥1, airport removed, refund>0. |
  | `s2.3c_plane_taxi`          | 15 | Phase 4 (best-effort). Plane on non-hangar airport tile → machinery engaged (routed/sold/recorded). Timing-sensitive. |
  | `s2.3c_plane_inflight`      | 18 | Phase 5. Airborne+bound plane → airport demolition DEFERS (refused, recorded), plane untouched, no GS action. |
  | `s2.3c_plane_no_own_hangar` | 13 | Phase 4 edge (UNIT). `_SweepPlanesOnAirport` no-op when no plane on recorded airport; deferred-counter wiring. Live "lost" soak-covered. |
  | `s2.3c_rv_blocking`         | 19 | Phase 6. RV in foreign road depot blocks demolition (refused); RV untouched; sell RV → next pass clears depot. |
  | `s2.3c_rv_transit`          | 16 | Phase 6. Foreign-marked plain road tile not a candidate (detected==0); RV + road untouched. |

  Regression: `s2.3a_sweep_depot/airport/station`, `s2.3b_depot_sell`,
  `s2.3b_multi_train` re-run green after the `sweep.nut` changes.

---

## Major findings (load-bearing)

1. **An airport cannot be removed while ANY aircraft is BOUND to it —
   even an airborne one.** `RemoveAirport` refuses with err=265
   `ERR_VEHICLE_IN_THE_WAY` for the whole footprint whenever a plane
   has the airport as its order destination / home base, regardless of
   whether the plane is physically on a tile. **This contradicts concept
   §S2-5 Phase 5** ("airport demolished mid-flight; vanilla lost-orders
   fires on arrival") — you cannot tear the airport down out from under
   a bound plane. Real behaviour: demolition DEFERS; the plane lands; the
   Phase 3 hangar pre-pass sells it (removing the binding); the next
   monthly pass then clears the now-unbound airport. The genuine vanilla
   "lost" state only arises when a plane's home airport is a DIFFERENT
   airport that an earlier pass already removed. **Concept §S2-5 Phase 5
   wording should be footnoted** (flagged in concept Open Questions).
   The implementation already handles this correctly (defer + retry +
   sell-on-landing); only the concept narrative was optimistic.

2. **Refund policy diverges from 2.3b trains — intentionally.** Concept
   §S2-5 says ships (steps 1-2) and planes (step 1) get a FULL refund.
   2.3b force-sells trapped trains with NO refund (a train-specific
   playtest decision: rolling stock on conquered rail is forfeit). 2.3c
   follows the concept as written: depot/hangar-parked ships & planes
   and dock-evicted ships are made whole (scrap × multiplier);
   airport-tile planes are NOT sold at all (they fly home intact, so
   nothing to refund). This asymmetry is deliberate, not an oversight —
   ships/planes use clean depot-route-and-sell with no sacrificial
   mechanic, so the forfeit rationale doesn't apply.

3. **`GSMarine.BuildShipDepot` does not exist — it is `BuildWaterDepot`.**
   The task file named `BuildShipDepot`; the real API is
   `GSMarine.BuildWaterDepot(tile, front)`. A water depot is **1×2**
   (the depot tile + the tile to its SOUTH, +Y / +mapsizeX), per the
   header note "built towards the south from 'tile', not necessarily
   towards 'front'". The site finder requires two connected open-water
   tiles `(c, c+mx)` and passes `front = c+mx`.

4. **Vehicle orders to a bare (non-station/depot) tile are rejected for
   RVs and planes.** Burned two test failures here: an RV ordered to a
   plain tile and a plane ordered to a far map tile both refused the
   order and idled in their depot/hangar. Fix: order RVs to a real road
   depot, planes to their airport's station tile (`airport_nw`). Ships
   accept a depot/dock tile order (verified 2.1 Phase 5). (Trains DO
   accept go-to-tile orders — that asymmetry is real.)

5. **Dock-at-foreign-dock cannot be built headless.** `GSMarine.BuildDock`
   needs a sloped natural coastline (spike Phase 5: flat-canal-adjacent
   land refuses err=266 ERR_SITE_UNSUITABLE). So Phase 2's full
   ship-at-dock integration is unit-tested (helpers + post-pass no-op)
   and the live end-to-end is left to the soak rig on natural-coast maps.
   The `_SweepStation` dock-recording + `_SweepTrappedShips` machinery is
   exercised; only the BuildDock fixture is the gap.

---

## API gotchas confirmed

- `GSTile.IsWaterTile(tile)` — the plain-water test (sea or canal).
  `_SweepIsPlainWater` further excludes depot/dock/buoy/lock/bridge.
- `GSMarine.AreWaterTilesConnected(a, b)` — true iff a ship can sail
  between two directly-neighbouring water tiles; good proxy that both
  are navigable for the 1×2 depot site.
- `GSVehicleList_Station(station_id, vehicle_type)` exists and is the
  right way to enumerate ships/planes bound to a dock/airport (lists
  vehicles with that station in their orders). The ship post-pass
  further filters by Manhattan distance ≤3 from the dock so in-transit
  ships routed THROUGH the dock aren't touched.
- `GSAirport.IsHangarTile(tile)` — footprint scan still the reliable
  hangar locator (`GetHangarOfAirport` unreliable, per 2.1 Phase 6).
- `IsStoppedInDepot` is the air-depot "parked in hangar" predicate and
  the water-depot "parked in ship depot" predicate — same as rail.

---

## RV loophole (Phase 6) — confirmed, no workaround

Per §S2-5, RVs get NO sweep-side eviction:
- An RV in a foreign road depot blocks demolition (err=265). It is
  recorded into `trapped_tiles` by the 2.3a demolish, then
  `_SweepTrappedTrains` skips it (filters `VT_RAIL`). No ship/plane-style
  eviction runs. The depot clears only once the player moves the RV.
- A plain road tile is not a sweep candidate (`_SweepIsCandidate`
  excludes it), so a foreign-marked road + the RV on it are untouched
  (roads co-optable per §S2-5).
Loophole present + documented; accepted at RV cost.

---

## What 2.3c leaves for soak / later

- **Live ship-at-dock eviction rate** — needs natural-coast maps; soak.
- **Live plane route-vs-lost rate** — Phase 4/5 are timing-sensitive in
  headless; soak samples the real distribution over many months.
- **Refund-multiplier sweep** — now also applies to ship/plane
  scrap-value refunds; same matrix as the 2.3a/b follow-up.
- **Concept §S2-5 Phase 5 footnote** — airport-can't-be-removed-while-
  bound finding (flagged in concept Open Questions).

---

## Stage 2.3 status

2.3a (sweep core) + 2.3b (trains) + 2.3c (ships/planes/RVs) complete.
Hand off to **2.3d** (overrun capture). After 2.3d, Stage 2 reaches its
human-playtest exit gate; then the 2→3 boundary (Quartermaster rename +
BaNaNaS) precedes Stage 3.0.
