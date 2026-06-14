# Stage 2.1 — implementation notes

Live notes for the cross-company demolition spike. Updated as each
phase lands.

---

## Session log — 2026-06-14 (entire Stage 2.1 spike)

Single session took Stage 2.1 from "Phase 0 prereqs still pending"
to "Phase 7 DONE, handoff written". Branch
`feature-b-implementation`, 17 commits from `a662d5f18b` (Phase 0)
through `7cbaba7201` (Phase 7).

### Deliverables

- 10 scripted-test scenarios under `testing/scenarios/s2.1_*.nut`.
  203 cases total, all PASS at @seed:17 on the openttd-test VM.
- Reusable `SpikeBuilder` library under `testing/spike_gs/` —
  auto-locates a flat 12×7 (with relaxed fallback) anywhere near
  map centre, builds canonical 2-company fixture, scales between
  fixture-only / probe / Phase-4-style modes via constructor flags.
- Standalone GS package (`warworks_spike_gs.tar`) for the Windows
  playtest laptop. Probe-mode runs the Phase 2 verdict matrix and
  drops `GSSign.BuildSign` on each probed tile so the player
  watches verdicts land in real time.
- Concept doc (`design/concept.md`) §S2-8 rewritten with the
  resolved verdict matrix headlines + API gotchas; §S2-5 step-3
  amended with the signal-place-then-remove block-reservation
  defeat the spike discovered.
- Task file Phase 7 marked DONE with explicit handoff pseudocode
  for Stage 2.3 sweep implementation.

### Major findings (load-bearing for 2.3)

1. **Puppet=conqueror universally REFUSED** (err=261). Sweep must
   puppet the OWNER, not the conqueror.
2. **Industry + HQ universally REFUSED** under both puppets. HQ's
   own-puppet error differs (err=260 `ERR_AREA_NOT_CLEAR` vs
   foreign-puppet err=261) but both refuse → §S2-9 lock holds.
3. **Occupied-tile rule** (depot, bridge span, hangar, road depot)
   refuses with err=265 `ERR_VEHICLE_IN_THE_WAY` under owner mode.
   Retry next pass; route to sacrificial-crash on persistence.
4. **Sacrificial-crash mechanism requires the signal hack.**
   Without intervention, two trains in a signal-free block
   alternate perfectly. Signal placement splits the block, lets
   sacrificial commit into block A, then signal removal merges
   blocks → engine fires `ET_VEHICLE_CRASHED` for both. Single
   `GSEvent.ET_VEHICLE_CRASHED` poll loop satisfies the hardened
   exit criterion.

### Dead ends + diagnostic loops worth flagging for future sessions

- **Pause-then-probe (Phase 4):** pausing the trapped train kept
  sacrificial glued to depot for 4000+ polls. Removed the pause →
  both trains moved. Block-reservation deadlock was the next
  layer (alternation, not co-occupation).
- **All-at-once `RaiseTile(tile, SLOPE_N|S|W|E)` refuses** to
  raise a flat tile. Switch to per-corner sequence
  (`SLOPE_N`, then `SLOPE_E`, then `SLOPE_S`, then `SLOPE_W`).
  Some calls late in the sequence refuse with err=260, but the
  partial hill the loop accumulates is enough for `BuildTunnel`
  to accept the site.
- **`GSAirport.GetHangarOfAirport(station_id)` returns -1** on
  the just-built airport. Fallback: scan footprint via
  `GSAirport.IsHangarTile(tile)`.
- **`GSMarine.BuildDock` needs sloped coastline**, not flat-land-
  adjacent-to-flat-canal. Synthesising a proper coast via per-
  corner LowerTile is brittle; the §S2-5 ship sweep doesn't need
  dock construction anyway (only demolition); dock verdict
  inferred from ship-depot pattern, direct probe deferred.
- **Top-level Squirrel `local SLOPE_ALL = ...`** rejects with "the
  index 'SLOPE_ALL' does not exist" at run time. Wrap into a
  function (`function _slope_all()`) or inline the OR expression.
- **`GSVehicle.GetNumWagons(loco)` counts the loco part.** A "loco
  + N wagons" train reports `N+1`.

### Auto-locate refactor (mid-session)

Original geometry hard-coded supplier at (24, 34), Outpost at
(32, 34), etc — seed-17 only. Refactored `SpikeBuilder._ResolveBase`
to scan for a flat 12×7 region near map centre (strict pass), with
a partial-flat fallback (only the 20 industry / depot / station
tiles need to be flat — track gap tiles tolerate slopes). Verified
PASS across 16 swept seeds (1, 5, 7, 10, 13, 15, 17, 20, 21, 25,
30, 42, 99, 100, 4242, 9999). Scenarios stay seed-locked for
regression determinism; standalone GS floats.

### Open follow-ups (non-blocking; can land in 2.3 or later polish)

- Direct dock-tile demolition probe — needs sloped coastline
  setup (scan for natural coast or build slope via per-corner
  LowerTile).
- Direct tunnel-with-train probe — needs controlled hill width
  for deterministic tunnel exit + drive train through.
- Standalone GS visual demo extension for Phase 3-6 mechanics
  (sacrificial crash, ship lifecycle, plane lifecycle, RV
  depot probe) — current observable surface is Phase 1 fixture
  + Phase 2 verdict signs only.

### Commit list (chronological)

```
a662d5f Phase 0: ottd-test per-scenario seed/map/builder overrides
109c1df Phase 1: spike GS + canonical fixture (seed 17, 64x64)
e67258c Phase 2a: demolition probe matrix for fixture tile classes
31abb4b Phase 2b1: signal + waypoint demolition probes
0d41d9c auto-locate the spike fixture (seed-independent)
6cb9f73 Windows-laptop observation path for the spike GS
009e0ce spike GS: train departs depot + full rail-row sweep
46d6063 signal direction flip + Phase 4 sacrificial-crash WIP
ae189ff Phase 4: drop pause, identify block-reservation deadlock
f5ddb39 Phase 4: DONE — sacrificial-crash via signal-remove hack
b83c2d0 Phase 2c (road+HQ): non-rail demolition probe matrix
8afc3cc Phase 2b2: bridge + tunnel head demolition probes
8489e02 Phase 2b3: occupied bridge head demolition probes
9513a57 Phase 3: construction + vehicle-management probes
c26dd31 Phase 5: ship lifecycle dry run
7591852 Phase 6: plane + RV lifecycle dry run
7cbaba7 Phase 7: concept doc updates + handoff (Stage 2.1 DONE)
```

---

## Phase 0 — prerequisites (2026-06-14, DONE)

- `scripts/ottd-test` patched to honour three new scenario-header
  annotations: `@seed:N`, `@map:N`, `@requires-spike-builder`. Existing
  scenarios use none of them, so defaults are preserved.
- `~/scripts/sync-openttd-battle` extended to tar `testing/spike_gs/`
  → `mod/build/warworks_spike_gs.tar`; deploy that tar to
  `~/Documents/OpenTTD/game/`; rsync `testing/scenarios/_runner/idle-ai/`
  → `~/Documents/OpenTTD/ai/idle-ai/`; mirror `testing/saves/*.sav`
  → `~/Documents/OpenTTD/save/`. (Sync script lives outside the repo.)

Commit: `a662d5f18b Stage 2.1 Phase 0: ottd-test per-scenario
seed/map/builder overrides`.

---

## Phase 1 — fixture (2026-06-14, DONE)

### Files

- `testing/spike_gs/info.nut` — `SpikeGS` standalone-loadable GS package.
- `testing/spike_gs/main.nut` — `SpikeMain`: waits for first company,
  puppets it, calls `SpikeBuilder.BuildAll()`, idles forever. Used by
  the operator when probing from the GUI debug console.
- `testing/spike_gs/builder.nut` — `SpikeBuilder` library shared by both
  the standalone GS and the scripted-test scenario. Pipeline:
  `_TopUpCash → _ResolveTypes → _BuildSupplier → _BuildOutpost →
  _BuildRail → _BuildTrain → _WireOrders → _StartTrain`.
- `testing/scenarios/s2.1_spike_fixture.nut` — `@long`, asserts that the
  full pipeline greens AND the supplier shipped MATE within ≤30 game
  months (proof of orbit completion).

### Geometry locked

| Element | Tile (x,y) | Notes |
|---|---|---|
| Outpost industry | (32, 34) | 3×3, anchor |
| `[TEST] All Supplies` | (24, 34) | 2×2, 8 W of Outpost |
| Rail row | y=30 | — |
| Station A (load) | (24, 30) | 1 platform, 3 long, NE_SW |
| Station B (unload + no-load) | (32, 30) | 1 platform, 3 long, NE_SW |
| Track gap | x=27..31, y=30 | 5 straight tiles |
| Rail depot | (23, 30), front (24, 30) | west of station A |

Train: 1 engine + 5 MATE-refit wagons. Orders A=`OF_NONE`,
B=`OF_UNLOAD | OF_NO_LOAD`. Single-platform terminus at B forces vanilla
auto-reverse.

### Seed lock + auto-locate refactor

- **Original seed lock: 17, map 6 (64×64), temperate, smoothness=0,
  variety=0.** Sweep 1..30 on the openttd-test VM (2026-06-14) — only
  seed 17 (and later 24, 25, 27) reached `train_shape`; seed 17 was
  the first.
- **2026-06-14 auto-locate refactor: SpikeBuilder now floats the
  fixture on any seed.** `_ResolveBase` runs a two-pass scan from
  map centre — pass 1 looks for a fully-flat 12×7 region (works on
  most seeds); pass 2 relaxes the requirement to only the 20 tiles
  the fixture actually BUILDS on (industries + depot + station
  platforms), tolerating slopes on the 5 track gap tiles. Verified
  PASS across seeds 1, 5, 7, 10, 13, 15, 17, 20, 21, 25, 30, 42, 99,
  100, 4242, 9999.
- The headless scenarios keep `@seed:17` pinned for regression
  determinism. The standalone SpikeGS in `testing/spike_gs/main.nut`
  passes no anchor so the laptop operator can start a game with any
  seed and the fixture still materialises.

### Amendments to the task-file geometry

1. **HQ dropped from the shared fixture.** The locked "HQ 4 NW of
   Outpost" position (28, 30) collides with the rail row at y=30 — HQ
   is 2×2 and would occupy (28..29, 30..31), blocking track at x=28, 29.
   HQ is not a Phase 1 dependency (the canonical fixture is a
   delivery rig, not a territory anchor — Stage 2.1's spike probes
   demolition, not HQ semantics). Phase 2's HQ-refused probe builds
   an HQ on demand under whichever company it puppets. Task-file
   geometry block updated 2026-06-14.

2. **`GSVehicle.GetNumWagons` counts the loco.** The Phase 1 scenario
   asserts `GetNumWagons(loco) == 6` for a "loco + 5 wagons" train,
   not 5. Verified empirically on seed 17. Worth knowing for any
   2.3 sweep code that counts attached wagons.

### Sweep table (raw, 2026-06-14)

After Phase 0 + HQ-removed builder, seeds 1..30 swept (each ≈3s):

```
seed= 1..15  most fail supplier_built (slope at 24,34) or outpost_built (slope at 32,34)
seed=16,19,20,22       fail rail_built (slope on rail row x=27..31, y=30)
seed=17,24,25,27       reach train_shape — fixture builds cleanly
seed=17                first green; LOCKED
```

The remaining tile-class verdicts (Phase 2+) inherit seed 17.

---

## Design notes accumulated mid-implementation

- **Phase 4 must assert an actual crash event, not infer.** The
  scenario polls `GSEvent.ET_VEHICLE_CRASHED` via the event queue
  and PASSes only when an event arrives whose `GetVehicleID()` is
  the trapped train or the sacrificial loco. A silent `SellVehicle`
  fallback (or any cleanup that just removes the vehicle) would
  satisfy a naive "train no longer exists" check, so that weaker
  check is not used. Task-file exit criterion updated to match.
- **`GSVehicle.GetNumWagons` counts the loco** (verified on seed 17).
  Any 2.3 sweep code that counts attached wagons needs `- 1`.

---

## Phase 2a — demolition probe matrix, fixture tile classes (2026-06-14, DONE)

Scenario: `testing/scenarios/s2.1_phase2a_demolition_probes.nut`.
20/20 cases PASS at @seed:17, @map:6 on the openttd-test VM. Every
probe is `GSTile.DemolishTile(tile)` under `GSCompanyMode(puppet)`,
with the GSError captured. Two passes — conqueror runs first on the
intact fixture (so the same probe tiles get clean before/after
readings), then victim runs the §S2-5 sweep mechanic.

| tile class                 | puppet     | verdict | error                                  |
|----------------------------|------------|---------|----------------------------------------|
| rail track (gap)           | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| rail station A middle      | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| rail station B middle      | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| industry (supplier)        | conqueror  | REFUSED | err=1   ERR_UNKNOWN                    |
| industry (Outpost)         | conqueror  | REFUSED | err=1   ERR_UNKNOWN                    |
| rail depot (train inside)  | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| industry (supplier)        | victim     | REFUSED | err=1   ERR_UNKNOWN                    |
| industry (Outpost)         | victim     | REFUSED | err=1   ERR_UNKNOWN                    |
| rail depot (train inside)  | victim     | REFUSED | err=265 ERR_VEHICLE_IN_THE_WAY         |
| rail station A middle      | victim     | CAN-DO  | —                                      |
| rail station B middle      | victim     | CAN-DO  | —                                      |
| rail track (gap)           | victim     | CAN-DO  | —                                      |

### Findings for §S2-5

1. **The "puppet = conqueror" path is universally REFUSED**
   (`ERR_OWNED_BY_ANOTHER_COMPANY`). No pure-script direct-attack on
   foreign rail/station/depot exists. Any 2.3 sweep code that tries
   to puppet the conqueror against a foreign tile will silently fail
   on every tile. The sweep MUST puppet the foreign infrastructure
   OWNER (the victim of conquest) and use the GS's omniscient
   privilege to drive the cleanup.

2. **Puppet-the-victim works on rail / station tiles** as §S2-5
   assumed. Concrete confirmation: `c_rail_track` REFUSED then
   `v_rail_track` CAN-DO on the same tile (29, 30); same paired
   reading on station tiles (25, 30) and (33, 30).

3. **Industry tiles refuse under both puppets** with a curious
   `ERR_UNKNOWN` (err=1) — the engine doesn't expose a specific
   industry-protection error. The §S2-9 lock holds.

4. **Occupied rail depot refuses with `ERR_VEHICLE_IN_THE_WAY`
   (err=265) under the victim puppet** — distinct from the
   conqueror's universal `ERR_OWNED_BY_ANOTHER_COMPANY`. The §S2-5
   mechanism for trains-in-depot is `SellVehicle` first (works under
   victim puppet on own vehicle), THEN demolish the depot. Trains
   that survive the sell pass (e.g. depot inaccessible to sell call)
   need the sacrificial-crash path (Phase 4).

### Decision implication for 2.3

The 2.3 sweep code structure should be:

```
for each company A:
    for each A-owned tile that sits on B's territory:
        // GS puppets A — NOT B — under all script API calls below.
        with GSCompanyMode(A):
            attempt A's cleanup primitive (DemolishTile / SellVehicle / etc).
```

This is already what §S2-5 says ("Tile demolition under
`GSCompanyMode(A)`") but my first-pass scenario read step 4 of the
task file as "from second-company ownership context" — that step was
phrased ambiguously and the §S2-5 reading is the right one.

---

## Phase 2b1 — signal + waypoint probes (2026-06-14, DONE)

Scenario: `testing/scenarios/s2.1_phase2b1_signal_waypoint_probes.nut`.
13/13 cases PASS at @seed:17, @map:6 on the openttd-test VM. Extends
the Phase 1 fixture with a signal at (27,30) facing east and a
waypoint at (30,30) (replacing the plain rail there), both built
under the victim's mode.

| tile class    | puppet     | verdict | error                                  |
|---------------|------------|---------|----------------------------------------|
| rail signal   | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| rail waypoint | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| rail signal   | victim     | CAN-DO  | —                                      |
| rail waypoint | victim     | CAN-DO  | —                                      |

No surprises — both classes follow the same pattern as rail track:
puppet=victim under §S2-5 mechanic CAN-DO, puppet=conqueror universally
REFUSED. The §S2-5 sweep covers them with the existing recipe; no
mechanic redesign required.

## Phase 2b2 — bridge + tunnel head probes (2026-06-14, DONE)

Scenario: `testing/scenarios/s2.1_phase2b2_bridge_tunnel_probes.nut`.
18/18 cases PASS at @seed:17 on the openttd-test VM.

Constructs both topology pieces by hand under the victim:
- **Bridge:** flat 6×1 region south of the canonical Outpost
  (`b.base_y + 5`). Lower the two middle tiles via
  `GSTile.LowerTile(tile, SLOPE_N|SLOPE_S|SLOPE_W|SLOPE_E)` to create
  a 2-tile depression. Build the rail bridge with `GSBridge.BuildBridge`
  picking the first VT_RAIL bridge type from `GSBridgeList_Length(3)`.
- **Tunnel:** flat 5×1 region west of the canonical fixture. Raise
  three adjacent tiles east of the tunnel head per-corner
  (`SLOPE_N, SLOPE_E, SLOPE_S, SLOPE_W` in sequence) until the engine
  refuses further (terrain-mesh-continuity limit, err=260
  ERR_AREA_NOT_CLEAR). The partial hill that survives — slopes
  (14, 4, 0) on the three tiles — is enough for `GSTunnel.BuildTunnel`
  to accept the site. Per-corner strategy succeeded where the
  initial all-at-once `RaiseTile(tile, SLOPE_N|S|W|E)` returned false
  without raising anything.

| tile class             | puppet     | verdict | error                                  |
|------------------------|------------|---------|----------------------------------------|
| rail bridge head start | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| rail bridge head end   | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| rail tunnel head       | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| rail bridge head start | victim     | CAN-DO  | — (removes the whole bridge)           |
| rail tunnel head       | victim     | CAN-DO  | — (removes the whole tunnel)           |

No surprises versus the rail-track pattern from Phase 2a. The §S2-5
sweep mechanic covers both classes with the existing recipe; the
sweep code just needs to call `DemolishTile` on the head tile under
the owner's mode, the engine handles the rest of the span/bore
internally.

### Phase 2b3 — bridge with train on it (2026-06-14, DONE)

Scenario: `testing/scenarios/s2.1_phase2b3_occupied_bridge_probes.nut`.
21/21 cases PASS. Follow-up to a playtest question ("what happens
when there is a train on the bridge/tunnel?"). Builds a self-
contained 9×1 bridge segment (depot + 2-tile station A + bridge with
1-tile-each head + 2-tile-depression middle + station B), runs a
loco+wagon train across it, pauses on the bridge, probes both heads
under both puppets.

| tile class                       | puppet     | verdict | error                                  |
|----------------------------------|------------|---------|----------------------------------------|
| bridge head start, train on span | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| bridge head end, train on span   | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| bridge head start, train on span | victim     | REFUSED | err=265 ERR_VEHICLE_IN_THE_WAY         |
| bridge head end, train on span   | victim     | REFUSED | err=265 ERR_VEHICLE_IN_THE_WAY         |

**Identical rule to "rail depot occupied by train":** under victim
puppet, the sweep gets ERR_VEHICLE_IN_THE_WAY and must retry on the
next monthly pass. Trapped trains stuck on a bridge persist exactly
the same way as trapped trains parked in a depot; the Phase 4
sacrificial-crash mechanism applies if the next pass also fails.

Side note: `GSVehicle.GetLocation` for a train crossing a bridge
returns the bridge HEAD tile it's facing toward (or has just left)
— middle tiles of the bridge span are not regular tile entities
and never appear as a vehicle location. The scenario's
"is the loco on the bridge" check accepts either head OR the
nominal middle indices for robustness.

**Tunnel with train inside (INFERRED, not directly tested):** the
engine's "tile occupied by vehicle" rule is centralised in
`CmdLandscapeClear` / `CheckTileOwnership`; the same code path
handles bridge head + tunnel head + depot + rail track + station
tile. We can safely INFER that a tunnel head probe with a train in
the bore refuses with the same err=265 ERR_VEHICLE_IN_THE_WAY.
Direct verification would require a deterministic tunnel exit
position (depends on hill width); deferred. The §S2-5 sweep code
applies the same retry-then-sacrificial pattern regardless.

## Phase 2c — non-rail demolition probes, road + HQ (2026-06-14, DONE for road+HQ)

Scenario: `testing/scenarios/s2.1_phase2c_nonrail_demolition_probes.nut`.
25/25 cases PASS at @seed:17 on the openttd-test VM. Builds road
infrastructure in a flat 12×4 region north of the canonical fixture,
plus a 2×2 HQ for the victim, then runs the same paired
conqueror/victim demolition matrix.

| tile class      | puppet     | verdict | error                                  |
|-----------------|------------|---------|----------------------------------------|
| road depot      | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| bus station     | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| truck station   | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| road tile       | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| HQ tile         | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| road depot      | victim     | CAN-DO  | —                                      |
| bus station     | victim     | CAN-DO  | —                                      |
| truck station   | victim     | CAN-DO  | —                                      |
| road tile       | victim     | CAN-DO  | —                                      |
| HQ tile         | victim     | REFUSED | err=260 ERR_AREA_NOT_CLEAR             |

### Notable finding — HQ tile under own puppet refuses with a
**DIFFERENT error code** than the cross-company case: `err=260
ERR_AREA_NOT_CLEAR` for victim-on-own-HQ vs `err=261
ERR_OWNED_BY_ANOTHER_COMPANY` for conqueror-on-foreign. Engine
explicitly treats HQ as un-demolishable even by its own owner, not
just as foreign property. §S2-9 lock confirmed; the sweep cannot
remove HQ tiles under any puppet, matching the original §S2-5
"HQ stays put" exclusion.

### Not in this scenario (deferred)

- **Dock station, ship depot** — need water adjacency; covered in
  Phase 5 (ship build-depot-and-sell dry run).
- **Airport, with hangar/runway/taxi sub-tile probes** — separate
  scenario; airport footprint requires its own flat-region scan and
  the sub-tile probe matrix needs a different layout than the road
  infra batch.

## Phase 2b2 — bridge + tunnel head probes (TODO)

Deferred from Phase 2b1. Bridges and tunnels require terrain
topology (bridge needs a span, tunnel needs a hill). Either extend a
working area with `GSTile.RaiseTile` / `GSTile.LowerTile` to build a
1-tile hill, or build a small parallel fixture in a different map
quadrant where terrain naturally permits.

## Phase 3 — construction + vehicle-management probes (2026-06-14, DONE)

Scenario: `testing/scenarios/s2.1_phase3_construction_probes.nut`.
16/16 cases PASS at @seed:17. Verifies the rail-side primitives the
§S2-5 sweep depends on under the victim's `GSCompanyMode`:

| primitive                                       | verdict | notes                                                                 |
|-------------------------------------------------|---------|-----------------------------------------------------------------------|
| `GSVehicle.SendVehicleToDepot(loco)`            | CAN-DO  | running train autopilots to its home depot                            |
| `GSVehicle.SellVehicle(loco)` parked in depot   | CAN-DO  | sold loco_id immediately fails `IsValidVehicle`                       |
| `GSRail.BuildRailDepot(tile, front)` at remote (b.base_x + 18) | CAN-DO  | flat 2×1 area + 1 rail track tile under front → depot builds          |

Engine doesn't enforce mod-territory rules; the victim can build /
send / sell their own assets regardless of where the tile sits in
the §S2 ownership matrix. This validates §S2-5 steps 1 (sell trains
in foreign rail depots) and 3 (build adjacent depot for sacrificial
loco) at the API level. The actual sacrificial-crash mechanism is
Phase 4.

Implicitly verified elsewhere:
- `GSVehicle.BuildVehicle` — Phase 4 sacrificial loco build.
- `GSVehicle.StartStopVehicle` — Phase 1 fixture + Phase 4.
- `GSOrder.AppendOrder` — Phase 1 + Phase 4.
- `GSRail.BuildRailTrack` — Phase 1 + Phase 3 inline.

Out of scope for this scenario (covered later):
- `BuildShipDepot`, `BuildDock` — Phase 5 (water).
- Airport-related primitives — Phase 6 (planes + airports).
- Cross-co build under conqueror's mode targeting foreign tiles —
  established by Phase 2a as universally REFUSED for demolish; build
  follows the same ownership boundary, so by symmetry conqueror
  cannot build on the victim's existing infra tiles either. Not
  separately tested.

---

## Phase 6 — plane + RV lifecycle dry run (2026-06-14, DONE)

Scenario: `testing/scenarios/s2.1_phase6_plane_rv_lifecycle.nut`.
30/30 cases PASS at @seed:17. Covers both §S2-5 plane handling and
the RV-loophole verdict.

### Plane (§S2-5)

| API / probe                         | puppet     | verdict | error                                  |
|-------------------------------------|------------|---------|----------------------------------------|
| `BuildAirport(AT_SMALL)`            | victim     | CAN-DO  | —                                      |
| `BuildVehicle` VT_AIR in hangar     | victim     | CAN-DO  | —                                      |
| `SellVehicle` plane in hangar       | victim     | CAN-DO  | —                                      |
| `SendVehicleToDepot` plane in flight | victim    | CAN-DO  | — (plane autopilots back to hangar)    |
| `DemolishTile` airport hangar       | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| `DemolishTile` airport non-hangar   | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| `DemolishTile` airport hangar (plane parked inside) | victim | REFUSED | err=265 ERR_VEHICLE_IN_THE_WAY |

### RV (§S2-5 "known loophole")

| API / probe                                  | puppet     | verdict | error                                  |
|----------------------------------------------|------------|---------|----------------------------------------|
| `DemolishTile` road depot occupied by RV     | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| `DemolishTile` road depot occupied by RV     | victim     | REFUSED | err=265 ERR_VEHICLE_IN_THE_WAY         |

§S2-5 already documents this as accepted loophole: "parking an RV in
a foreign road depot blocks that tile until the RV is moved". Verdict
confirmed by direct probe.

### API gotcha for 2.3 sweep code

`GSAirport.GetHangarOfAirport(station_id)` returned -1 for the just-
built airport. Workaround used here: scan the airport footprint via
`GSAirport.IsHangarTile(tile)` until a hangar tile is found. Same
fallback recommended for the 2.3 sweep when locating hangars on
foreign airports.

`GSStation.GetStationID(tile)` on the NW corner of the airport also
returned the wrong (or invalid) id for non-station-marker tiles —
scan over the footprint and take the first non-`STATION_INVALID`
result.

---

## Phase 5 — ship lifecycle dry run (2026-06-14, DONE)

Scenario: `testing/scenarios/s2.1_phase5_ship_lifecycle.nut`.
23/23 cases PASS at @seed:17. Verifies the §S2-5 step-2 ship cleanup
mechanic end-to-end:

1. `GSMarine.BuildCanal` over 5×3 area — 15/15 tiles converted to
   water under victim.
2. `GSMarine.BuildWaterDepot` × 2 — two ship depots at opposite ends
   of the canal, both succeed.
3. `GSVehicle.BuildVehicle` with `VT_WATER` engine — ship builds in
   depot A.
4. `GSOrder.AppendOrder(ship, depot_b_tile, OF_NONE)` — destination
   set.
5. `GSVehicle.StartStopVehicle(ship)` — ship departs.
6. Poll until `IsStoppedInDepot == false`.
7. `GSVehicle.SendVehicleToDepot(ship)` under victim — autopilots
   back.
8. Poll until `IsStoppedInDepot == true`.
9. `GSVehicle.SellVehicle(ship)` — ship_id no longer valid.

Demolition verdicts:

| tile class  | puppet     | verdict | error                                  |
|-------------|------------|---------|----------------------------------------|
| ship depot  | conqueror  | REFUSED | err=261 ERR_OWNED_BY_ANOTHER_COMPANY   |
| ship depot  | victim     | CAN-DO  | —                                      |

### Dock build deferred

`GSMarine.BuildDock` refused with err=266 ERR_SITE_UNSUITABLE on a
flat land tile adjacent to flat canal water. A vanilla dock requires
the land tile to be a sloped coastline (engine looks for slope
descending toward the water). Synthesising one via per-corner
`LowerTile` on the land tile facing the canal is possible but
fragile across seeds. The dock demolition verdict (almost certainly
REFUSED for conqueror with err=261, CAN-DO for victim, identical to
the dock-station entry in the road-station family) is INFERRED from
the established pattern; direct verification deferred to a follow-on
session with explicit coastline construction.

The §S2-5 step-2 ship cleanup mechanic does NOT actually need dock
construction — the sweep PUPPETs the owner and uses
`BuildWaterDepot` + `SendVehicleToDepot` + `SellVehicle` on the
existing ship. Dock is a probe target, not a sweep primitive.

---

## Phase 4 — sacrificial-crash dry run (2026-06-14, DONE)

Scenario `testing/scenarios/s2.1_phase4_sacrificial_crash.nut`,
**17/17 cases PASS** including the hardened crash-event assertion.

### Working recipe

1. Build fixture with `auto_start = true`. Trapped train shuttles A ↔ B.
2. Wait until trapped train head reaches station B (bx+8) so its
   tail clears station A.
3. **Place a `SIGNALTYPE_NORMAL_TWOWAY` signal at (bx+3, by-4)
   facing east** under the victim. Splits the signal-free rail row
   into two blocks: block A (depot + station A + bx+3) and block B
   (bx+4..station B).
4. Build sacrificial loco + 1 wagon in the fixture depot under the
   victim. Append an order to `b.station_b`. Start.
5. Sacrificial advances from depot (bx-1) through station A (bx+0)
   — physically moves out of depot because block A is empty.
   Reaches the signal at bx+3, would wait there because block B is
   trapped's reserved territory.
6. **As soon as sacrificial's location passes bx+0 (= depot front),
   REMOVE the signal** via `GSRail.RemoveSignal(div_tile, div_front)`
   under the victim.
7. Blocks merge. Engine collision detection fires immediately:
   `ET_VEHICLE_CRASHED` events for BOTH vehicles (trapped + sacrificial).

### Why this works (and the previous attempts didn't)

Without signals, OpenTTD's rail-row block is reserved end-to-end by
whichever train entered first. Two trains can't co-occupy any tile.
Even letting both shuttle freely (no `StartStopVehicle` pause) they
alternated perfectly — one always in the depot waiting for the other
to clear.

The hack works by giving the engine a moment to reserve **separate**
blocks for the two trains (block A for sacrificial, block B for
trapped). Once sacrificial is physically committed to block A and
the boundary signal is removed, the engine sees ONE block with TWO
reservations — collision logic resolves by crashing both. Net result:
the §S2-5 step-3 mechanism IS achievable from pure-script via signal
placement + removal, not by raw block-reservation defeat (no such
script API exists; verified by exhaustive survey of GSOrder /
GSVehicle / GSGameSettings).

### Implication for 2.3 sweep

The 2.3 sweep should follow this exact recipe when it encounters a
trapped train that step-1 (SellVehicle in depot) and step-2 (rail
removal) cannot handle:

```
under GSCompanyMode(owner):
    1. Build SIGNALTYPE_NORMAL_TWOWAY signal at first gap tile.
    2. Build sacrificial loco (+ optional single wagon) in existing
       (or new adjacent) depot. Order to a station the loco can
       reach (existing fixture station works fine).
    3. StartStopVehicle to start it.
    4. Poll loco position; when it physically leaves the depot tile,
       call GSRail.RemoveSignal on the divider.
    5. Drain GSEventController; the next ET_VEHICLE_CRASHED with
       vid matching either train means cleanup succeeded. Refund
       only the SACRIFICIAL build cost per S2-5 step 5 ("crashed
       vehicles do not refund"). Trapped train's value is forfeit.
    6. Wreckage tiles cleared by next sweep pass per S2-5 step 6.
```

Concept §S2-5 step 3 stays as-written; the SIGNALTYPE_NORMAL_TWOWAY +
remove-once-moving hack is the implementation detail.

### Diagnostic trail that led to the working recipe

1. First attempt: pause trapped train via `StartStopVehicle`, build
   sacrificial in depot, order to station B, start. **Result:
   sacrificial glued to depot tile for 4000+ polls.** Tested loco-only
   vs loco+wagon, DoCommand-commit Sleep guards, multiple gap-wait
   conditions — all no movement.
2. Second attempt: leave trapped train running, build sacrificial
   under same conditions. **Result: both trains physically MOVED but
   alternated perfectly.** Block reservation forced one-train-at-a-time;
   no co-occupation, no crash.
3. Working recipe (above): split the rail row with a removable signal
   so the engine reserves separate blocks long enough for sacrificial
   to commit, then merge by removing the signal.
