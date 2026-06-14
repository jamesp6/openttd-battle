# Stage 2.1 — implementation notes

Live notes for the cross-company demolition spike. Updated as each
phase lands.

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

## Phase 2b2 — bridge + tunnel head probes (TODO)

Deferred. Bridges and tunnels require terrain topology not present
in the flat seed-17 fixture (bridges need a span across water /
varying elevation; tunnels need a hill). The scenario will either
extend the fixture with `GSTile.RaiseTile` / `GSTile.LowerTile` to
build a 1-tile hill near the rail row, or build a small parallel
fixture in a different map quadrant where terrain naturally permits.

## Phase 2c — demolition probes for non-rail infra (TODO)

Tile classes needing standalone builds: bus station, truck station,
road depot, dock station, ship depot, airport (with hangar/runway/
taxi sub-tile probes), HQ.

## Phase 4 — sacrificial-crash dry run (2026-06-14, PARTIAL / BLOCKED)

Scenario `testing/scenarios/s2.1_phase4_sacrificial_crash.nut` lands.
First 15 of 16 cases PASS — fixture builds, original train departs
depot, reaches station B, gets paused with its tail clear of station
A; the sacrificial loco builds successfully in the existing depot;
its order to station B is appended; `GSVehicle.StartStopVehicle`
returns true and immediately afterwards `IsStoppedInDepot` flips to
false. **But the sacrificial loco never moves**: its
`GSVehicle.GetLocation` stays pinned at the depot tile across 4000
polls (≈ 200 000 game ticks), and no `ET_VEHICLE_CRASHED` event ever
fires.

Hypotheses ruled out:
- Trapped train's tail blocking station A — paused with head at
  station B (bx+8), tail well clear at bx+3.
- Single loco insufficient — added a wagon, no change.
- Order DoCommand timing — added `Sleep(10)` between `BuildVehicle`,
  `AppendOrder` and `StartStopVehicle`, no change.
- Order target tile validity — same `b.station_b` the original
  train follows successfully.
- `IsStoppedInDepot` reporting flipped → false, so engine has
  "released" the loco, but physical tile never advances.

Outstanding hypotheses (next session):
- Engine selection — `HasPowerOnRail` may not equal "buildable, can
  pull this consist on this railtype". Try `CanRunOnRail` instead, or
  re-use the exact engine id the builder picked for the original loco.
- Path / autoreverse — depot exit ramp may be invisibly broken on a
  freshly-built single-vehicle loco; try `BuildVehicleWithRefit` and
  explicit non-stop intermediate order flags.

**Block-reservation deadlock — root cause identified
(2026-06-14, late-session):** removing the pause on the trapped
train DID release the sacrificial loco — both trains then physically
moved across the rail row (verified by polling). BUT they alternate
perfectly: while one is on the rail row, the other sits in the depot,
because the entire signal-free rail row is one block reserved
end-to-end by whichever train entered first. They never co-occupy any
tile, so head-on collision never happens. The §S2-5 step-3 spec
implicitly assumes block reservation can be bypassed.

Open question (raise with user, do not resolve in implementation):
- How is the §S2-5 sacrificial-crash supposed to defeat OpenTTD block
  reservation? Possibilities: a script API flag I'm unaware of
  ("ignore signals" was the playtest hint), a specific game setting
  via `GSGameSettings.SetValue`, or `SIGNALTYPE_*` placement that
  creates a guaranteed-collision boundary.
- If no pure-script path exists, §S2-5 step-3 may need redesign — the
  sweep would accept stranded trains as a known loophole.

The scenario stays in tree FAILing, so the next session picks up
exactly where this left off — diagnostic logging is already wired
(per-200-poll position + IsStoppedInDepot + IsValidVehicle for both
trains).

The Phase 4 exit criterion in `design/stage2.1_tasks.md` is unchanged
(captured `ET_VEHICLE_CRASHED` matching vehicle id). When the
movement issue is solved, the existing event-poll loop should
satisfy it without further code changes.
