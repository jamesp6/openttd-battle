# Stage 2.3c — implementation notes

Live notes for ship + plane + road-vehicle handling. 2.3c sits on top of
2.3a's per-tile sweep and 2.3b's train handling, adding the three
non-train vehicle classes from concept §S2-5.

---

## Follow-up session — 2026-06-23 (playtest fixes #152–#155 + refactor)

Playtest surfaced four sweep defects; all fixed GS-only, 16 scenarios
green on the VM (4 new/updated + 12 regression).

- **#152 drive-through stop took the road.** `_SweepStation` used generic
  `DemolishTile`, clearing the stop AND the carriageway. Now any road
  station tile (`GSRoad.IsRoadStationTile`) is removed via
  `GSRoad.RemoveRoadStation` (`_SweepRemoveRoadStation`) — stop only, road
  survives for routing. Rail stations + docks still use `DemolishTile`.
  Test: `s2.3c_drivethrough_keep_road`.
- **#155 buoy swept inconsistently.** Buoys are `OWNER_NONE` shared nav
  aids (engine `waypoint_cmd.cpp`: `wp->owner = OWNER_NONE`; `RemoveBuoy`
  skips the ownership check for `OWNER_NONE`, so ANY company can remove
  ANY buoy). Per the 2026-06-23 design call ("can one player demolish
  another's buoy? yes → skip"), `_SweepIsCandidate` now excludes
  `GSMarine.IsBuoyTile` BEFORE the `IsStationTile` match. Fixes the
  canal-yes / sea-no inconsistency (a buoy on owned canal was swept and
  took the canal; a sea buoy was not) and never touches the waterway.
  Test: `s2.3c_buoy_skipped`.
- **#153 RV in a foreign road depot wasn't sold.** `_SweepDepot` only
  evacuated rail + ship depots. New `mod/gs/sweep_rv.nut`
  `_SweepRoadVehiclesInDepot` (mirror of the ship/train depot pre-pass:
  `SellVehicle` + full refund) hooked from `_SweepDepot` kind=="road",
  so the depot is no longer blocked. Supersedes the old "RV loophole"
  test. Test: `s2.3c_rv_blocking` (rewritten).
- **#154 RV on a foreign road wasn't handled.** New
  `_SweepTrappedRoadVehicles` post-pass (in `sweep_rv.nut`, called from
  `ProcessForeignInfraSweep` after the ship/plane post-passes): scans the
  owner's RVs, any standing on a tile inside another company's territory
  is `SendVehicleToDepot`'d to its own depot and force-sold + refunded
  (design call 2026-06-23: heavier "deny the vehicle", not the
  plane-style recall-and-keep). Counters `rvs_sold / rvs_evicted /
  rvs_deferred`.

  **End-to-end test — egress cracked + a production bug found.** Driving
  an RV out of a depot in the headless harness initially failed (the RV
  revved on the depot tile, never advancing — no prior repo test drives
  an RV). Three things were each silently required, found by isolating
  with an orderless probe:
    1. **Explicitly connect the depot to its front road** —
       `GSRoad.BuildRoad(depot_front, depot_tile)`. `BuildRoadDepot`'s
       auto-connect does NOT take in the scripted context, so the depot
       sat isolated and the RV could not even reach its own front tile.
    2. **Stop must match the engine class** — the first buildable RV is a
       TRUCK ("Balogh Armoured Truck"); a truck cannot service a BUS stop,
       so the order had no valid route → no egress. Build the stop from
       `GSRoad.GetRoadVehicleTypeForCargo(GSEngine.GetCargoType(engine))`.
    3. **Depot on a THROUGH (mid-row) tile** so the RV can turn out.
  With those, `s2.3c_rv_transit` now drives the RV onto a foreign road and
  asserts the full eviction (routed to depot + sold).

  Cracking it exposed a **real #154 production bug**: the RV post-pass was
  inside the `tiles.len() > 0` branch of `ProcessForeignInfraSweep`, so a
  company whose ONLY enemy-territory presence is RVs on co-optable roads
  (zero foreign infra tiles) was skipped entirely — its RVs never evicted.
  Fixed by running `_SweepTrappedRoadVehicles` for EVERY non-grace company
  (the scan keys on the RV's own location vs `ownership_matrix`, unlike the
  dock/airport-gated ship/plane passes). The soak would have caught this
  only intermittently; the deterministic test caught it immediately.

- **Refactor — `_NewSweepStats(in_grace, detected)` factory.** The
  per-company telemetry dict was triplicated across the three init sites
  in `ProcessForeignInfraSweep` (grace-skip / no-foreign / live); adding
  the `rvs_*` counters meant editing all three. Extracted to one factory
  — single source for the counter set, `sweep.nut` 751 → 713 lines, ~110
  lines of duplication removed.

Backlog: #152, #153, #154, #155 closed.

---

## Follow-up session 2 — 2026-06-23 (playtest round 2: #A–#D)

Second playtest pass; four more findings, all sweep-domain. Full s2.3a/b/c
suite (40+ scenarios) green on the VM after the changes.

- **#A (160) road bridge / aqueduct demolished — must persist.**
  `_SweepBridge`/`_SweepTunnel` + `_SweepIsCandidate` demolished any
  bridge/tunnel. Now in-scope ONLY when carrying RAIL
  (`GSTile.HasTransportType(tile, TRANSPORT_RAIL)`); road bridges/tunnels
  and aqueducts (canal/water bridges) are co-optable like plain road/water
  and persist. Test `s2.3c_road_bridge_persists`; rail-bridge/tunnel
  sweeps still green.
- **#B (161) drive-through stop must preserve/replace the road.** #152
  already keeps the road (`RemoveRoadStation`, test green) — the report was
  likely a pre-#152 build. Added a defensive belt-and-braces in
  `_SweepRemoveRoadStation`: record the road type + connected neighbours
  before removal, and if the carriageway is somehow dropped, rebuild it to
  the same type, re-link the neighbours, and refund the rebuild (net-zero).
- **#C (162) bus in a depot not sold.** Covered by #153
  (`_SweepRoadVehiclesInDepot` sells RVs in a foreign road depot before the
  demolish; test green) — most likely a pre-#153 build, or the depot was
  not in foreign territory. Left to verify on the next build; the depot
  pre-pass is the "keep per-type" infra-demolition path (occupant sold +
  refunded since the depot itself is destroyed).
- **#D (163) send ALL foreign-territory vehicles to depot.** Design call
  2026-06-23: **recall + KEEP** (no sale), **keep the per-type infra
  passes + add a unified catch-all**. New
  `sweep.nut::_SweepRecallForeignVehicles` runs for every non-grace
  company: any owner vehicle (any type) standing on a tile in another
  company's M2 territory gets `SendVehicleToDepot` and survives — fire-and-
  forget, no poll/sleep, no sale. Guards: skips depot-stopped vehicles
  (handled by the depot pre-passes) and vehicles whose current order is
  already goto-depot (re-issuing `SendVehicleToDepot` TOGGLES it off, so a
  vehicle still en route through foreign territory next month must not be
  re-recalled).

  This **superseded the #154 RV sell post-pass**: an RV merely driving on a
  co-optable road is now recalled + kept, not sold. `_SweepTrappedRoadVehicles`
  / `_SweepRoadVehiclePollSellAll` removed from `sweep_rv.nut` (which now
  holds only the #153 depot pre-pass). Stats: `rvs_evicted`/`rvs_deferred`
  → `recalled`/`recall_failed` (`rvs_sold` kept for the depot pre-pass).
  `s2.3c_rv_transit` rewritten to assert recall + keep (RV survives, current
  order is goto-depot).

  The catch-all is type-agnostic (scans `GSVehicleList`), so it covers
  trains transiting foreign rail, ships on foreign-claimed water, and
  over-flying planes — not just RVs. Per-type infra passes (depot occupants
  sold/forfeit, dock ships, airport planes) are unchanged. NOTE the
  resulting asymmetry by design: a vehicle ON infra being demolished is
  sold/forfeit per its per-type pass; a vehicle merely PRESENT in foreign
  territory is recalled + kept.

Backlog: #160, #161, #163 closed; #162 left open pending build verification.

---

## Follow-up session 3 — 2026-06-23 (round-3: the road-type-sensitivity bug)

Playtest reported #B (drive-through stop's road still destroyed) and #C
(bus in a foreign road depot still not sold) STILL broken — despite the
round-2 fixes and green tests. (#A water bridge + #D ship recall confirmed
working.) Root cause found by reading the engine API source:

**`GSRoad.IsRoadStationTile`, `IsRoadDepotTile`, `RemoveRoadStation`,
`RemoveRoadDepot` are SENSITIVE TO THE CURRENT ROAD TYPE** — they test
`GetPresentRoadTypes(tile).Test(GetCurrentRoadType())`. The live monthly
sweep never calls `SetCurrentRoadType`, so for a stop/depot whose road
type is not the stale "current" one:
  - a drive-through stop → `IsRoadStationTile` false → `_SweepStation`
    fell through to `DemolishTile` → **road destroyed** (#B);
  - a road depot → `IsRoadDepotTile` false in `_SweepIsCandidate` +
    dispatch → never detected → `_SweepRoadVehiclesInDepot` never ran →
    **bus never sold** (#C).

**Why the round-2 tests passed anyway:** they called `SetCurrentRoadType`
to the build type just before asserting, so the current type happened to
match — the exact thing the live sweep does NOT do. The tests validated a
condition that never occurs in the game.

Fix: `_SweepSyncRoadType(tile)` sets the current road type to one the tile
actually carries (via `_SweepRoadTypeOf`, which uses the parameterised —
current-agnostic — `HasRoadType`). Called:
  - in `_SweepIsCandidate` before the road-depot check (gated on the cheap
    `HasTransportType(TRANSPORT_ROAD)` so non-road tiles skip the scan), so
    road depots of any type are detected;
  - at the top of `_SweepTile` for road-carrying tiles, so the dispatch's
    `IsRoadDepotTile` and `_SweepStation`'s `IsRoadStationTile` +
    `RemoveRoadStation` all operate on the right type.

**Test fidelity fix (important):** `s2.3c_drivethrough_keep_road` and
`s2.3c_rv_blocking` now force a WRONG current road type before the sweep
(a different available type, else an unavailable one), assert the
mis-read is active (`repro_condition_active`), run the sweep, then restore
the type for the road-type-sensitive outcome asserts. The tests now fail
if the internal sync regresses — they genuinely reproduce the live
condition. Full s2.3 sweep suite green.

Lesson: any GSRoad `IsRoad*Tile` / `RemoveRoad*` call in non-interactive
code must `SetCurrentRoadType` first; and road-infra tests must run the
sweep under a deliberately mismatched current road type.

Backlog: #161 re-fixed (real root cause), #162 closed.

---

## Follow-up session 4 — 2026-06-23 (round-4: rescue depot for stranded RVs)

Round-3 fixes confirmed working in-game. New playtest finding: some buses
could not find a depot when recalled (the `recall_failed` case — the
company owned no reachable road depot).

Fix: `sweep_rv.nut::_SweepBuildRoadDepotForRV` — when the unified recall
catch-all's `SendVehicleToDepot` fails for a VT_ROAD vehicle, build a
PERMANENT road depot next to it and recall into that (recall + keep; the
bus lives there). `_SweepFindRoadDepotSite` searches rings out to 6 tiles
for an empty buildable tile adjacent to a reachable road of the RV's type,
preferring a depot tile on NON-foreign ground (so neither the depot nor
the parked RV is swept next month). Build cost is refunded.

Two gotchas, both found by the test:
  - **Front must not be the RV's own tile.** A bus sitting on its depot's
    entrance cannot maneuver in — `SendVehicleToDepot` returns err 517
    (`ERR_VEHICLE_CANNOT_SEND_TO_DEPOT`). The site finder skips
    `c == near_tile`, using an adjacent road tile as the front.
  - **Explicit depot<->front link** (`BuildRoad(front, depot_tile)`) and
    `SetCurrentRoadType(road_type)` first — same lessons as rounds 1 + 3.

New counter `depots_built`. Test `s2.3c_rv_depot_build` drives an RV onto
a road, demolishes its only depot to strand it, sweeps, and asserts a
rescue depot is built + the RV recalled and kept. Full sweep suite green.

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
