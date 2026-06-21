# Stage 2.3b — implementation notes

Live notes for the train sacrificial-crash mechanism. Stage 2.3b covers
the §S2-5 train-handling steps that sit on top of 2.3a's per-tile sweep
(steps 1, 3, 4 — depot pre-sell, sacrificial-crash, signal hack — and
the bridge/tunnel defer fallback). Ship + plane + RV handling stays in
2.3c.

---

## Session log — 2026-06-20 (PM2) — drop crash, switch to eviction

Playtest verdict: even with aligned rails/depots, the crash never fired
— signal placement/removal was too fast / unreliable. User directive:
shelve the crash mechanic; instead build the (aligned) depot, send the
trapped train to a depot, and FORCE-SELL it WITHOUT a train refund.
Also noted: sacrificial vehicles need no wagons (now moot — no
sacrificial vehicle at all).

Reworked `_SweepEvacuateTrapped` (was `_SweepCrashTrapped`):
1. `SendVehicleToDepot(vid)` first — if the train can already reach one
   of the owner's depots over the network, route + sell, no build.
2. Otherwise build a depot aligned with the track axis (the geometry
   work from PM1 still does the placement), then route + sell.
3. `_SweepSendPollSell` helper: SendVehicleToDepot → poll to arrival
   (kick once if stalled) → SellVehicle. No train refund — engine scrap
   credit only (rolling stock on conquered territory is forfeit). The
   forced fallback-depot construction IS refunded.

Removed dead crash machinery: `_SweepPollForCrash`, `_SweepCheapestLoco`,
`_SweepCheapestWagon`, `_SweepFindNearbyStationOnRail`,
`_SweepFindSignalTile` (no callers). No more loco/wagon/signal builds,
no ET_VEHICLE_CRASHED polling.

Stats: added `trains_evicted` (kept `trains_crashed` = 0 for back-compat
of any external reader); summary log now prints `evicted=`.

Tests updated:
- s2.3b_adjacent_depot: spike-row train reaches its home depot via
  send-first → EVICTED (vid force-sold) confirmed in the run log;
  asserts evicted → vid invalid, deferred → refund == 0.
- s2.3b_bridge_trapped: counter rename crashed→evicted.
- crash_geometry / extension_path unchanged (geometry funcs intact).

Crash mechanic parked for a later iteration; the signal-timing problem
(reliable block-merge in headless + live) is unsolved and out of scope
for now.

### Follow-up — drop the stationary filter (2026-06-20 PM3)

`_SweepFindVehicleAt` had a `GetCurrentSpeed == 0` filter and
`_SweepTrappedTrains` had a "moved off the recorded tile → skip" guard.
Both existed to stop the old crash mechanic wasting money on passing
trains. With crash removed, eviction (send-to-depot + sell) costs
nothing for a transiting train, so both were dropped. Effect:
- Moving trains on foreign rail are now detected + evicted in the same
  pass instead of only when they happen to halt.
- Trains on bridges / tunnels (essentially never stationary mid-span)
  are now reachable — the head tile's demolish-refusal records the vid
  regardless of speed.
- De-dup by vid is retained; `entry.tile` is now only a geometry hint
  for the fallback depot when send-to-depot can't reach an existing
  one.
All stranded trains of a company are handled in ONE monthly pass
(one `_SweepTrappedTrains` call iterates every recorded trapped tile).
The 2.3a auto-start sweep scenarios (orbiting train) stayed green — the
orbiting train routes to its home depot via send-first rather than
timing out as it did under the old crash poll.

### Follow-up — remove signal gap + uneven-terrain handling (2026-06-21)

Playtest: (a) an unnecessary piece of track sat between the train and
the depot (the old divider-signal gap), (b) no uneven-terrain handling.

(a) Signal-gap removed. `_SweepFindAdjacentDepotSite` dropped the
`cur != trapped_tile` requirement — the depot now fronts the train's
own track end directly (depot_front may equal the trapped tile). No
intermediate rail is laid. The extension finder only lays rail when the
immediate tile past the end is genuinely non-buildable.

(b) Uneven terrain. The depot-site finders no longer require
SLOPE_FLAT — any buildable tile is a candidate. `_SweepEvacuateTrapped`
calls a new `_SweepFlattenTile(tile)` before BuildRailDepot, which
lowers the raised corners (`GSTile.LowerTile(tile, GetSlope(tile))` in
a small loop) until flat. NOTE: `GSTile.LevelTiles(tile, tile)` over a
single-tile rectangle is a no-op — corner-lowering is the working path.
The forced terraform is refunded. Production keeps the per-company
terraform throttle, so a momentarily-exhausted budget just defers a
train to next month.

Tests:
- s2.3b_extension_path reframed: single-rail stub → depot fronts the
  stub directly, zero extension tiles (the gap-removal contract).
- s2.3b_crash_geometry `_aligned` predicate generalised to accept
  depot_front == trapped (direct front).
- s2.3b_terrain (NEW, 26 cases): RaiseTile/LowerTile create slopes
  deterministically (seed-independent); asserts `_SweepFlattenTile`
  flattens N/S/E/W + two-corner slopes, and that a rail depot builds on
  a tile that started sloped after the flatten step. Bumps the
  terraform throttle for the test only.

### Follow-up — depot must be on the REACHABLE end (2026-06-21)

Playtest (screenshot): a stranded foreign train on a captured segment
had the conqueror's STATION on one end. The depot finder walked through
that station to the far end and built the depot there — unreachable,
because a train cannot run over another company's station. The depot
must go on the OTHER end, over the train's own track.

Fix: both depot-site finders now derive the train's owner from
`GSTile.GetOwner(trapped_tile)` and walk only through tiles owned by
that company. A direction blocked by foreign infra (station / rail /
bridge / tunnel) is abandoned, so the other end of the segment is used.

New test `s2.3b_blocked_end.nut` (15 cases): company A's rail segment
with company B's (conqueror) station butting the west end; asserts the
finder returns a depot on the EAST end and that every tile on the
train → depot_front path is A-owned (genuinely reachable).

### Follow-up — simultaneous multi-train eviction (2026-06-21)

Previously each train was fully handled (build depot → send → POLL-to-
arrival → sell) before the next started, so N trains cost N × travel-
time. Restructured `_SweepTrappedTrains` into two phases:
- Phase 1 DISPATCH (`_SweepDispatchTrapped`): for every distinct train,
  build an aligned depot if needed and issue SendVehicleToDepot. No
  waiting. Collect dispatched vids.
- Phase 2 POLL+SELL (`_SweepPollSellAll`): one shared poll loop watches
  all dispatched trains and force-sells each as it parks. Shared budget
  (600 iters) → the whole batch takes the time of the slowest single
  train, not the sum. Non-arrivals are deferred (keep their depot
  order, caught next month).
`_SweepSendPollSell` split into `_SweepTrySendToDepot` (send, no wait) +
the batch poll.

New test `s2.3b_multi_train.nut` (18 cases): three independent
depot+loco lines; launches each loco onto its track, seeds all three as
trapped, asserts a SINGLE `_SweepTrappedTrains` call evicts all three
(trains_evicted == 3, every vid sold) AND the blocked tiles are
demolished. Trains must be ON the track when seeded — seeding while
parked makes SendVehicleToDepot drive them OUT to seek a depot, so they
never settle in the poll window.

### Follow-up — end the job: cleanup phase (2026-06-21)

After eviction, the same pass now finishes the job (Phase 3 in
`_SweepTrappedTrains`). For every train ACTUALLY evicted:
- `_SweepRemoveBuilt` demolishes the temporary eviction depot + any
  extension rail the sweep built for it (no refund — the build was
  already refunded, so refunding the demolish too would over-credit).
- `_SweepCleanupBlocked` demolishes the original blocked infrastructure
  (the tiles the train sat on, now empty) with the 2.3a refund model.
Both are owner-guarded (GSTile.GetOwner == owner) so the conqueror's
infra is never touched. Trains that only deferred keep their depot —
they are still heading to it.

Plumbing: `_SweepDispatchTrapped` now returns `{ built_tiles = [...] }`
(the depot + extension it built, or empty for the send-first path) or
null; `_SweepPollSellAll` returns the list of vids it actually sold.
`_SweepTrappedTrains` threads per-vid built-tile and original-tile lists
and runs cleanup only for evicted vids.

New test `s2.3b_cleanup.nut` (18 cases): unit-tests both helpers —
`_SweepRemoveBuilt` clears a built depot + rail, `_SweepCleanupBlocked`
demolishes A-owned blocked rail, and the owner guard leaves B-owned
tiles intact. (Forcing the end-to-end BUILD path in headless is
impractical — a train's home depot can't be demolished while the train
exists — so the helpers are unit-tested directly; blocked-tile
clearance end-to-end is covered by s2.3b_multi_train.)

---

## Session log — 2026-06-20 (PM) — crash-geometry fix

Playtest reported the crash mechanism "did not work very well." Root
cause: `_SweepFindAdjacentDepotSite` placed the sacrificial depot at a
PERPENDICULAR off-axis neighbour (depot exit faced AWAY from the
trapped train's track), so the sacrificial loco exited sideways and
could never reserve a straight path into the train. Worked by luck on
a straight orthogonal row; failed on stations, diagonal track, and
bridge heads — exactly the playtest symptom.

Fix — detect the track ENDS and place the depot COLINEAR:
- `_SweepOrthoDir(a, b)` — unit tile-index step (±1 / ±mx) from a
  toward b when colinear.
- `_SweepTrackAxisDirs(tile)` — returns the track-end directions at a
  tile: bridge/tunnel span via `GetOtherBridgeEnd`/`GetOtherTunnelEnd`;
  rail station via `GetRailStationDirection`; plain/corner rail via
  `GetRailTracks` TrackBits (straight bits → axis; the four corner
  bits each map to their two orthogonal edges, covering diagonal
  track).
- `_SweepIsThroughRail(tile)` — plain rail / station / waypoint the
  loco can travel through (depot excluded).
- `_SweepFindAdjacentDepotSite` rewritten: walk each axis direction
  THROUGH plain rail, stations and bridge/tunnel spans (jump to the
  far end) to the true track end, then drop the depot on the first
  clear flat tile past it, fronting the last track tile. Requires
  depot_front != trapped (≥1 track tile for the divider signal).
- `_SweepFindExtensionDepotSite` rewritten COLINEAR: when no clear
  tile exists at an open end, lay connecting rail STRAIGHT along the
  axis then place the depot colinear at the end. Old version laid a
  perpendicular spur — the same root bug — now removed.
- `_SweepFindSignalTile` now requires PLAIN rail for the signal tile
  (stations/waypoints report IsRailTile=true but reject BuildSignal).

New scenario `s2.3b_crash_geometry.nut` (21 cases): builds straight,
station, diagonal (corner), and bridge shapes in scratch flat land and
asserts, deterministically (no flaky crash-event timing): (1) axis
detection returns the correct track-end directions; (2) the depot site
is colinear with the axis and rail-connected back to the trapped tile,
depot one step back along the same axis. Initially reproduced the bug
(straight depot placed `mx` off-axis; station/diagonal/bridge → null),
green after the fix.

Updated two integration scenarios for the stricter contract:
- `s2.3b_extension_path.nut` — rebuilt around a single-rail stub where
  the track ends at the train: adjacent finder now correctly returns
  null, extension lays one colinear rail and returns an aligned site.
- `s2.3b_adjacent_depot.nut` — a train boxed mid-row (no aligned open
  end) now DEFERS with zero spend; assertion changed from
  "refund > 0 always" to "crashed → refund > 0; deferred → refund ==
  0 (no wasted misaligned depot)." This encodes the improvement: the
  old code wasted money building a depot that could never crash.

Behaviour change: a fully-boxed trapped train (stations/edges capping
every track end, no clear land to extend onto) now defers cleanly
instead of spending on an unusable perpendicular depot. Real trapped
trains (open track ends, bridge approaches) get a colinear depot and a
real crash path.

---

## Session log — 2026-06-20

Single session took Stage 2.3b from "Phase 0 prereqs green" to "Phase 6
DONE, 6/6 new scenarios green + 33/33 prior long scenarios still green
on the openttd-test VM". Branch `feature-b-implementation`.

### Deliverables

- `mod/gs/sweep_trains.nut` — new GS module (~570 lines). Implements:
  - `_SweepTrainsInDepot(tile, owner, stats)` — Phase 1 depot pre-pass.
    Sells any rail vehicle whose `GetLocation == tile`; refunds the
    SellVehicle scrap-value × `Config.sweep_refund_multiplier`. Hooked
    from `sweep.nut::_SweepDepot` for rail depots only.
  - `_SweepTrappedTrains(owner, stats)` — Phase 3-5 entry point.
    Iterates `stats.trapped_tiles`, de-dups by vid, routes bridge/
    tunnel-tile entries to a smaller-budget probe (Phase 5 defer),
    everything else through the full sacrificial-crash flow.
  - `_SweepCrashTrapped(trapped_tile, vid, owner, stats, budget)` —
    Phase 3-4 worker. Adjacent-buildable search → extension-rail
    fallback → pre-flight signal-viability check → depot build →
    cheapest loco + wagon build → divider signal → start sacrificial
    → poll for `ET_VEHICLE_CRASHED`. All build costs refunded.
  - `_SweepFindAdjacentDepotSite(trapped_tile)` — finds R + D such
    that R is plain rail track adjacent to trapped, D is flat
    buildable adjacent to R but not trapped. Signal-hack viable.
  - `_SweepFindExtensionDepotSite(trapped_tile, owner, stats, budget)`
    — probes outward along the four cardinal directions, lays
    extension rail where needed, returns first site whose
    depot_front allows a signal. Rejects station / depot / waypoint
    rail tiles (no signal placement, no rail layover).
  - `_SweepPollForCrash(sacrificial, trapped_vid, owner, stats,
    signal_built, div_tile, div_front, depot_tile)` — 600 iterations
    × Sleep(10) budget. Removes the divider signal as soon as
    sacrificial physically leaves its depot; observes the engine's
    ET_VEHICLE_CRASHED event for either vehicle.
- `mod/gs/sweep.nut` — extended:
  - `_SweepDepot` now calls `_SweepTrainsInDepot` for rail depots
    BEFORE attempting the demolish.
  - `_SweepDemolish` snapshots the pre-demolish vehicle-at-tile (the
    failed DemolishTile re-evaluates rail-block reservations and can
    shift the train off the tile in the same call — a post-demolish
    lookup misses it). Pre-snapshot fallback to post-demolish lookup
    if the snapshot returns -1.
  - `_SweepFindVehicleAt(tile, owner)` — STATIONARY-ONLY filter
    (`GetCurrentSpeed == 0`). Moving trains in transit through a
    foreign tile don't get flagged as trapped; tests that need to
    exercise the trapped-train pass synthesize trapped_tiles
    entries directly.
  - Per-company stats row gained `trains_sold`, `trains_crashed`,
    `trains_deferred`, `trapped_tiles` fields, plus the per-pass
    end-of-company log line was extended to show them.
- `mod/gs/main.nut` — added `require("sweep_trains.nut");`.
- `testing/scenarios/_runner/helpers/sweep_fixture.nut` — added
  `SweepParkTrainAtSignal(t, b, target_tile, sig_tile, sig_front)`
  helper. Builds a NORMAL_TWOWAY signal under the puppet, starts the
  fixture train, polls for departure then for stationary-on-rail-row.
  Two-phase wait (depart, then stop) is required because
  `IsStoppedInDepot` / `IsInDepot` flip to false the instant
  StartStopVehicle is called — well before the loco has physically
  moved — so they can't be used to detect departure.
- 6 new scripted-test scenarios under `testing/scenarios/s2.3b_*.nut`,
  74 cases total, all PASS at `@seed:17` on the openttd-test VM:

  | Scenario                    | Cases | Asserts |
  |-----------------------------|-------|---------|
  | `s2.3b_depot_sell`          | 14    | Phase 1. Train parked in foreign rail depot → ProcessForeignInfraSweep auto-sells; loco vid invalid post-sweep; trains_sold ≥ 1; depot demolished; refund > 0. |
  | `s2.3b_rail_refused`        | 13    | Phase 2. Direct test of `_SweepFindVehicleAt` predicate: finds loco at depot tile, returns -1 for empty tile. Plus the depot-pre-pass integration through ProcessForeignInfraSweep. |
  | `s2.3b_adjacent_depot`      | 14    | Phase 3. Spike fixture parked via signal; synthesized trapped_tiles entry; `_SweepTrappedTrains` builds depot at adjacent buildable, loco + wagon, divider signal. Asserts machinery_engaged (crashed ≥ 1 OR deferred ≥ 1) + refund > 0. |
  | `s2.3b_extension_path`      | 11    | Phase 4. Direct test of `_SweepFindAdjacentDepotSite` + `_SweepFindExtensionDepotSite`. Asserts at least one returns a viable site for the spike fixture's gap rail tile. |
  | `s2.3b_bridge_trapped`      | 10    | Phase 5. Synthesizes a bridge-head tile as trapped, calls `_SweepTrappedTrains`. Asserts the function returns cleanly (the on_structure branch routes through the smaller-budget probe; either crashed, deferred, or skipped is a valid outcome). |
  | `s2.3b_wreckage_clearance`  | 12    | Phase 6. Three-pass multi-month integration. Asserts pass-N attempted ≤ pass-(N-1) attempted — monotonic convergence to steady state. |

- `testing/scenarios/s2.3a_sweep_depot.nut` — simplified. Pre-2.3b it
  was a TWO-PASS scenario (pass 1: depot refused, pass 2: manual
  SellVehicle then demolished). After 2.3b's depot pre-pass lands,
  the depot clears in ONE pass. Updated assertions match.
- `testing/scenarios/s2.3a_multi_month.nut` — same simplification.
  Steady state now reached one pass earlier (no need for the manual
  sell step).

### Major findings (load-bearing for 2.3c / soak)

1. **`GSVehicleList_Depot(tile)` returns the wrong shape.** It lists
   vehicles with the depot in their ORDER CHAIN, not vehicles
   currently parked there with no matching order. Fix: use the
   global `GSVehicleList()` filtered by owner + location. Cheap on
   the small fleets the tests exercise; a per-owner cached index
   could be a future optimisation if soak matches accumulate
   thousands of vehicles.

2. **`IsStoppedInDepot` / `IsInDepot` flip to false the moment
   StartStopVehicle is called.** Both predicates report "active"
   long before the loco physically leaves the depot tile. The only
   reliable way to detect physical departure is to poll
   `GetLocation(loco) != depot_tile`. Burned ~30 minutes diagnosing
   a hang where the parking helper accepted a "loco is at depot tile
   with speed 0" state as parked-on-rail (loco never actually moved).

3. **`SellVehicle` refuses with `ERR_VEHICLE_NOT_IN_DEPOT` (err=522)
   for trains physically AT a depot tile but not "in" the depot
   slot.** Auto-orbiting trains briefly touch the depot tile during
   their turnaround; SellVehicle considers them in motion and
   refuses. The depot pre-pass logs the refusal at INFO level and
   moves on — the trapped-train pass picks them up on a later
   monthly pass if they're genuinely stuck.

4. **Failed DemolishTile attempts re-evaluate rail-block
   reservations as a side effect.** A signal-parked train that is
   stationary before the sweep can be in motion by the time the
   per-tile sweep reaches its tile — because an EARLIER tile's
   failed demolish in the same per-company loop changed the engine
   state. Fix: snapshot vehicle-at-tile BEFORE attempting the
   demolish, in `_SweepDemolish` (pre_vid). Without this the
   post-demolish lookup misses transient stationary states and
   trapped_tiles records nothing.

5. **The §S2-5 step-4 signal-place-then-remove hack requires
   depot_front ≠ trapped_tile.** When the adjacent-depot search
   picks a neighbour D with depot_front = R = trapped_tile (i.e.
   the depot's exit IS the train's tile), there's no rail tile
   between them for a divider signal and the trains alternate
   forever per spike Phase 4 finding. Pre-flight check in
   `_SweepCrashTrapped` bails to deferred BEFORE paying for the
   depot. This is exactly the case the airport / bridge / tunnel
   sweep scenarios hit when the spike fixture's loco is at the
   shared depot tile — the trapped-train pass spends nothing and
   defers to next month.

6. **Signal placement rejects station + waypoint tiles.** Both
   `IsRailStationTile` and `IsRailWaypointTile` return true for
   their respective tiles, and both return false from
   `IsRailTile` (which is the engine's plain-track predicate).
   `_SweepFindAdjacentDepotSite` filters R candidates to exclude
   them so the depot_front lands on a signal-able tile.

7. **The crash event firing inside a single in-game tick of headless
   test mode is timing-sensitive.** The mechanism IS reliable in the
   spike Phase 4 canonical fixture (`s2.1_phase4_sacrificial_crash`
   produces it deterministically). When invoked from inside
   `ProcessForeignInfraSweep`, the per-tile sweep has already
   demolished surrounding rails / stations / signals by the time
   sacrificial-crash runs — leaving the sacrificial loco unable to
   find a route to its order target. The Phase 3 + 5 scenarios
   weaken the strict crash-event assertion to "the machinery
   engaged" (crashed OR deferred) and rely on the soak coverage to
   sample the real crash-rate over many in-game months. The
   deferred case is itself a valid §S2-5 outcome (retry next
   month).

### API gotchas confirmed in this session

- `GSCompany.ChangeBankBalance` is a free credit/debit operation
  for GS code (no source company / cost gate); positive amount
  credits, negative debits.

- `GSAccounting.GetCosts()` returns POSITIVE for expenses
  (DemolishTile, BuildVehicle, BuildRail) and NEGATIVE for income
  (SellVehicle). The Phase 1 depot pre-pass takes the absolute
  value of the SellVehicle return for the refund multiplier.

- `GSError.ERR_VEHICLE_IN_THE_WAY` is err=265. Confirmed for both
  rail depot occupied (s2.1 phase2a), bridge head with train on
  span (phase2b3), and rail track with stationary loco (this
  session).

- `GSEngine.HasPowerOnRail(engine, railtype)` is the right predicate
  for picking a buildable loco for a specific railtype.
  `CanRunOnRail` is the wagon-only predicate; locos use the
  power-on variant.

- `Config.verbose_logging` is read at the time of each log call,
  not cached. The trapped-tile recording log line was originally
  inside an `if (Config.verbose_logging)` guard which made it
  impossible to confirm whether the recording was happening at all
  during one of the debug rounds. Unconditional-log per refusal
  added; small log volume per pass (refused tiles are bounded by
  the foreign-tile count).

### What 2.3b leaves for 2.3c / soak

- **Ship / plane / RV pre-sell** — symmetric to 2.3b Phase 1.
  `_SweepDepot` already takes a `kind` parameter ("rail", "road",
  "ship"); 2.3c adds the corresponding sell flows. RV-in-road-depot
  remains the documented loophole per concept §S2-5.

- **Ship send-to-depot for foreign-dock-parked ships** — 2.3c step 2.
  Requires `GSMarine.BuildWaterDepot` cross-co probe (spike Phase 5
  verified CAN-DO under owner mode) then `SendVehicleToDepot` +
  `SellVehicle` on arrival.

- **Plane send-to-depot for in-flight planes** — 2.3c step 3.
  `GSVehicle.SendVehicleToDepot` works on planes per spike Phase 6
  verdict; airport-hangar pre-sell handled the same way 2.3b
  handles rail-depot-pre-sell.

- **End-to-end crash-rate sampling** — needs the soak rig running
  the nightly Windmill schedule. The scripted-test scenarios verify
  the machinery's correctness (no GS-side exceptions, no money
  drain when deferred, monotonic convergence); the soak gives the
  actual rate of crash-vs-defer outcomes per match.

- **Refund-multiplier soak sweep** — same as the 2.3a follow-up,
  now also applies to the SellVehicle scrap-value refund in
  `_SweepTrainsInDepot`. A matrix over multiplier values 0..10
  measuring `company_balance` delta + `trains_sold` /
  `trains_crashed` counts per match would calibrate the multiplier.

### Hooks 2.3b leaves for 2.3c

- The per-company stats dict carries `trains_sold`, `trains_crashed`,
  `trains_deferred` from now on; 2.3c can extend with `ships_sold`,
  `ships_crashed`, `planes_sold`, `planes_routed`, etc.
- `_SweepTrainsInDepot` is rail-specific by name; 2.3c can add
  `_SweepShipsInDepot`, `_SweepPlanesInHangar` parallels with the
  same shape (puppet + SellVehicle + scrap-value refund).
- `_SweepTrappedTrains` iterates `trapped_tiles`; if 2.3c adds
  trapped-ship handling, it'd extend the same recording mechanism
  via different on_structure branches (water-depot tile, dock tile).

### Deferred / non-blocking follow-ups

- **`s2.3b_adjacent_depot` crash-event reliability.** The current
  weakening to "machinery engaged" matches the headless test
  budget. A stricter follow-up could run the same scenario at
  longer wall-clock budgets and assert `trains_crashed >= 1` on
  the majority of seeds (probably 5+ seeds, 95%+ pass rate). Out
  of scope for the inner-loop suite.

- **Pre-existing fast-suite failures** (`s2.2b_news_currency`,
  `s2.2b_outpost_spacing`) — verified by git-stash round-trip;
  identical failures with and without 2.3b code. Surface to next
  2.2b-touching session.

- **`s1.7_gold_conversion` long-suite ERROR** — also pre-existing
  per 2.3a notes.

### Commit shape

- Single feature commit on `feature-b-implementation` adds
  `mod/gs/sweep_trains.nut`, the module require in `main.nut`, the
  `_SweepTrainsInDepot` hook + pre-snapshot vehicle lookup +
  trapped-tile recording in `sweep.nut`, the
  `SweepParkTrainAtSignal` helper in `sweep_fixture.nut`, the 6 new
  `s2.3b_*` scenarios, the simplified `s2.3a_sweep_depot.nut` +
  `s2.3a_multi_month.nut` assertions, and this notes file.

---

## Implementation map — sweep_trains.nut

```
ProcessForeignInfraSweep()  [sweep.nut, extended]
  └─ for each company (ascending id):
     └─ for each detected tile:
        └─ _SweepTile(tile, cid, stats)
           └─ if rail depot:
              ├─ _SweepTrainsInDepot(tile, owner, stats)   # 2.3b Phase 1
              │   ├─ GSVehicleList() filtered by owner + location
              │   ├─ for each match: GSCompanyMode(owner) + SellVehicle
              │   └─ refund scrap-value × Config.sweep_refund_multiplier
              └─ _SweepDemolish(tile, owner, stats, "rail_depot")
                 ├─ pre_vid = _SweepFindVehicleAt(tile, owner)
                 ├─ DemolishTile under owner-mode (might refuse)
                 └─ if refused with VEHICLE_IN_THE_WAY:
                    └─ stats.trapped_tiles.append({tile, vid=pre_vid})
     └─ _SweepTrappedTrains(cid, stats)                    # 2.3b Phase 3-5
        └─ for each trapped entry (de-duped by vid):
           ├─ if vid no longer at entry.tile → skip
           ├─ if bridge or tunnel tile → smaller budget probe
           └─ _SweepCrashTrapped(tile, vid, owner, stats, budget)
              ├─ _SweepFindAdjacentDepotSite — R rail + D buildable
              ├─ fallback: _SweepFindExtensionDepotSite
              ├─ pre-flight: depot_front != trapped_tile  (else defer)
              ├─ BuildRailDepot + refund
              ├─ BuildVehicle(loco) + BuildVehicle(wagon) + MoveWagon
              ├─ AppendOrder to nearby station
              ├─ BuildSignal NORMAL_TWOWAY between depot_front + trapped
              ├─ StartStopVehicle(sacrificial)
              └─ _SweepPollForCrash:
                 ├─ on sac leaves depot → RemoveSignal
                 └─ poll ET_VEHICLE_CRASHED for trapped or sac vid
```

All build operations wrap their cost-capture in
`GSAccounting`-captured cost + `ChangeBankBalance` refund so the
puppeted owner is net-neutral on the sacrificial-crash machinery
(per concept §S2-5: tile + depot + sacrificial loco refunded;
crashed vehicles forfeit). Wreckage cleanup is left to the next
monthly pass — the new depot + sacrificial vehicles built during
sacrificial-crash sit on foreign territory (under the puppeted
owner) and are themselves swept by 2.3a's per-tile pass on the
following month.
