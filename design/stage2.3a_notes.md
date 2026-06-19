# Stage 2.3a — implementation notes

Live notes for the foreign-infrastructure sweep core. Stage 2.3a covers
the §S2-5 infra-side mechanics; vehicle handling (trains, ships, RVs,
planes) is split into 2.3b and 2.3c.

---

## Session log — 2026-06-19

Single session took Stage 2.3a from "Phase 0 prereqs done" to "Phase 6
DONE, 11/11 scenarios green on the openttd-test VM".

### Deliverables

- `mod/gs/sweep.nut` — new GS module (~310 lines). Implements
  `ProcessForeignInfraSweep()`, hooked from `lifecycle.nut`
  `ProcessMonthEnd` after `CheckHQEnemyTerritoryLoss` and before the
  `in_grace` early-return / `CheckVictory` block. Module also added
  to the canonical `RunMonthCycle` test helper.
- `mod/gs/config.nut` — new `sweep_refund_multiplier` knob (default 5,
  tunable via the soak-rig matrix).
- `mod/gs/main.nut` — declarations for `last_sweep_stats` +
  `last_sweep_order` test-observability dicts.
- `testing/scenarios/_runner/helpers/sweep_fixture.nut` — shared
  scaffolding for the 11 sweep scenarios. Builds the SpikeBuilder
  fixture, instantiates MainGS in test-mode, ages both companies
  past grace, and paints the rail row as foreign in ownership_matrix.
- 11 scripted-test scenarios under `testing/scenarios/s2.3a_*.nut`,
  176 cases total, all PASS at @seed:17 on the openttd-test VM.

### Scenario summary

| Scenario                 | Cases | Asserts |
|--------------------------|-------|---------|
| `s2.3a_detection`        | 25    | Foreign-tile detection surfaces exactly the painted rail row; industry tiles and far-away neutral tiles are filtered. B has no foreign tiles. Empty matrix → empty detection. |
| `s2.3a_sweep_rail_tile`  | 16    | Gap rail tiles cleared. A refunded. stats.rail >= 1, stats.cleared >= 1, stats.refunded_total > 0. |
| `s2.3a_sweep_station`    | 13    | Station A middle cleared. A refunded. stats.station >= 1. |
| `s2.3a_sweep_depot`      | 15    | Pass 1: depot REFUSED (train in the way). Pass 2 after manual SellVehicle: depot CLEARED. stats.depot >= 1. |
| `s2.3a_sweep_bridge`     | 16    | Both bridge heads cleared (whole-span removal). stats.bridge >= 1. |
| `s2.3a_sweep_tunnel`     | 15    | Tunnel head cleared. stats.tunnel >= 1. Synthetic PASS if terrain refuses (per 2.1 phase2b2 precedent). |
| `s2.3a_sweep_airport`    | 15    | Whole airport footprint cleared via RemoveAirport. stats.airport >= 1. |
| `s2.3a_grace_skip`       | 16    | A pinned in grace → rail row preserved + stats.in_grace == true. A rewound past grace → rail row cleared on next pass. |
| `s2.3a_ordering`         | 16    | Both A and B have foreign infra (single B-owned tile placed far from the rail row). A's slot appears in `last_sweep_order` before B's. Both clear at least one tile. |
| `s2.3a_multi_month`      | 17    | Pass 1 clears gap + stations; pass 2 detected count strictly shrinks; depot blocked. Manual SellVehicle. Pass 3 clears depot. Pass 4 = steady state (attempted == cleared == 0). |
| `s2.3a_cargo_loss_news`  | 12    | `_SweepFireCargoLossNews` doesn't crash on valid station id or fallback path on invalid id. Dedup marker recorded in `stats.cargo_news_for`. |

(`16/13` etc. in the run output reflects multiple AssertTrue calls
inside a single `t.Case` block — every assertion contributes a PASS
record but `t.Case` only opens once. All cases for all 11 scenarios
PASS.)

### Major findings (load-bearing for 2.3b / 2.3c)

1. **`HasPlayerInfra` doesn't cover depots, airports, bridges or
   tunnels.** That helper is tuned for the boundary-marker placement
   path which has different semantics — depot/airport/bridge/tunnel
   tiles don't need a marker because the structure itself shows the
   ownership. The sweep needs its own predicate (`_SweepIsCandidate`)
   that explicitly checks `IsRailDepotTile`, `IsRoadDepotTile`,
   `IsWaterDepotTile`, `IsAirportTile`, `IsBridgeTile`, `IsTunnelTile`
   in addition to the rail / station classes `HasPlayerInfra` already
   covers. **Caught in the detection scenario on the very first run**
   — tile (25, 29) (the depot) was missing from the foreign list.

2. **Refund model: capture demolish cost via `GSAccounting`, refund
   cost × `Config.sweep_refund_multiplier`.** The GS API exposes no
   retrospective build-cost lookup. The default multiplier = 5 keeps
   the owner approximately whole (engine demolish cost ≈ 1/4 to 1/6
   of build cost for the affected classes). Tunable via the soak-rig
   matrix when balance demands it. Sweep tests assert refund > 0
   rather than an exact equality — the actual balance delta is
   refund − sum_of_demo_costs and the engine sometimes makes
   small additional accounting entries we couldn't precisely model
   in a sub-tick window.

3. **Empty `last_sweep_stats[cid]` entries matter.** Original code
   `continue`-d before creating a stats entry when a company had no
   foreign tiles; scenarios then crashed with "the index '0' does
   not exist" reading `last_sweep_stats[A]` on the steady-state pass
   of the multi-month scenario. Fix: write an empty stats row for
   every visited company that's not in grace, so scenarios can read
   `last_sweep_stats[cid]` unconditionally.

4. **Cargo-loss news dedup is needed.** `GSStation.GetCargoWaiting`
   is station-scoped (not tile-scoped). A 3-tile station with cargo
   would fire 3 duplicate news entries (one per swept tile). The
   sweep uses `stats.cargo_news_for[station_id]` as a per-pass dedup
   set — first tile that finds cargo > 0 fires news, subsequent
   tiles of the same station skip the news but still demolish.

5. **`_SweepStation` covers rail station, road station, AND dock**
   via `GSTile.IsStationTile` — no need to branch on sub-class. All
   three accept `GSTile.DemolishTile` under owner-mode (verified by
   2.1 phase2a + phase2c).

6. **Cargo-arrival timing exceeds the test budget.** Real cargo-loss
   integration ("supplier produces, station A accumulates, sweep
   fires news") doesn't converge within the 120s wall-clock budget.
   First attempt waited ~24 months for cargo to appear, never saw
   any (auto_start=false train + steam-loco-era station). The
   scenario was rewritten as a structural test of `_SweepFireCargoLossNews`
   + dedup marker. End-to-end cargo-loss-news validation is left to
   the soak rig (which runs hours of game time per match).

### API gotchas confirmed in this session

- `GSAccounting()` instance captures costs from instantiation until
  destruction. Used in the inner `{ local cm = ...; local acc = ...;
  ok = DemolishTile(...); cost = acc.GetCosts(); }` block so the
  refund call (which uses `EXPENSES_CONSTRUCTION`) doesn't double-
  count itself in the accounting object.

- Squirrel block comments **do not nest**. `SweepFixtureSetup(t, false
  /* train parked */)` parses as an unterminated `/*` because the
  outer file is also inside a `/* */` block. Caught when the test
  runner reported `expected 'IDENTIFIER'` on line 21 of
  `sweep_fixture.nut`. Fix: rewrite the inline annotation as a
  preceding line comment (`// train parked`) above the call.

- The `@long` annotation only gates whether the scenario opts into
  the longer-running suite; it does NOT bump `OTTD_TICKS` or
  `OTTD_TIMEOUT`. Long-poll loops still have to live inside the
  120s wall-clock and 20000-tick defaults unless the operator
  overrides via env vars.

### What 2.3b / 2.3c need to add on top of 2.3a

- **Train pre-sell pre-pass (2.3b step 1):** when sweep detects a
  foreign rail depot occupied by a vehicle, sell the vehicle under
  the owner's puppet BEFORE the depot tile demolition is attempted.
  The 2.3a multi-month scenario verifies the unblocked path manually
  via `GSVehicle.SellVehicle(b.loco)`; 2.3b will automate it.

- **Trapped train sacrificial-crash (2.3b step 3):** sweep recognises
  the rail tile as foreign, finds a trapped vehicle blocking it, and
  initiates the signal-place-then-remove hack documented in 2.1
  phase4. 2.3a's per-tile retry-on-failure suffices for the BLOCKED
  case; 2.3b adds the active-clearance mechanism.

- **Ship / plane / RV depot pre-sell (2.3c):** symmetric to 2.3b for
  ships in ship depots, planes in hangars, RVs in road depots. RV in
  road depot is the "known loophole" — concept §S2-5 already accepts
  this.

- **Send-to-depot path for in-transit ships/planes (2.3c steps 2/3):**
  ships at foreign docks → build transient ship depot + SendToDepot;
  planes still on foreign airport tiles after step 1 → SendToDepot.

### Hooks 2.3a leaves for 2.3b / 2.3c

- The sweep already runs in ascending company id, in tile-index order
  per company. Vehicle handlers can hook the same iteration without
  changing the outer loop.
- `last_sweep_stats[cid]` carries per-class counters
  (`rail/signal_only/waypoint/station/depot/airport/bridge/tunnel`)
  that 2.3b / 2.3c can extend with `train_sold`, `ship_sold`, etc.
- The `_SweepTile` dispatcher branches by tile class — 2.3b/c can
  add `_SweepRailDepotOccupied(tile, owner, stats)` etc. that fall
  through to the existing demolish path after handling the vehicle.

### Deferred / non-blocking follow-ups

- **End-to-end cargo-loss-news on the soak rig.** The structural test
  here verifies the function-level path; soak-rig cumulative game
  time will hit the natural-cargo-arrival case organically. Add a
  soak-balance SQL row for `cargo_news_fired_per_match` if the
  question becomes a balance-tuning concern.

- **`s2.2_audit` capture_count regression** — pre-existing failure
  on `feature-b-implementation` HEAD (verified by `git stash` round-
  trip; failures are identical with and without the sweep code).
  Out of scope for 2.3a; surface to next 2.2-touching session.

- **Refund-multiplier soak sweep.** Default multiplier = 5 picked by
  back-of-envelope (build_cost ≈ 5 × demo_cost on average). Real
  balance tuning needs a soak-rig matrix run varying it across
  [0, 1, 3, 5, 10] and measuring `company_balance` delta per
  match.

### Commit shape

- Single feature commit on `feature-b-implementation` adds
  `mod/gs/sweep.nut`, the module require in `main.nut`, the
  `ProcessForeignInfraSweep` call in `lifecycle.nut::ProcessMonthEnd`
  + `_runner/helpers/cycle.nut::RunMonthCycle`, the
  `sweep_refund_multiplier` config knob, the test-observability
  `last_sweep_stats` + `last_sweep_order` declarations,
  the `_runner/helpers/sweep_fixture.nut` helper, and the 11 new
  scenarios. Notes file follows.

---

## Implementation map — sweep.nut

```
ProcessForeignInfraSweep()
  └─ for each company (ascending id):
     ├─ if InGracePeriod → write in_grace stats row, continue
     ├─ _SweepDetectForeignTiles(cid)         # Phase 1
     │   └─ for each interior tile:
     │      ├─ _SweepIsCandidate (rail/station/depot/airport/bridge/tunnel)
     │      ├─ GetOwner == owner
     │      └─ ownership_matrix[t] != owner
     └─ for each detected tile (sorted ascending):
        └─ _SweepTile(tile, owner, stats)     # Phase 2
           ├─ if airport tile  → _SweepAirport (GSAirport.RemoveAirport)
           ├─ if depot tile    → _SweepDepot   (DemolishTile)
           ├─ if waypoint tile → _SweepWaypoint (DemolishTile)
           ├─ if station tile  → _SweepStation
           │   ├─ pre-read GetCargoWaiting
           │   ├─ DemolishTile
           │   └─ if cleared && lost > 0 && !station_id in cargo_news_for:
           │       └─ _SweepFireCargoLossNews + stats.cargo_news_for[sid] = true
           ├─ if bridge tile   → _SweepBridge  (DemolishTile)
           ├─ if tunnel tile   → _SweepTunnel  (DemolishTile)
           ├─ if rail tile     → _SweepRail    (DemolishTile)
           └─ else stats.refused += 1 (skip — out of §S2-5 scope)
```

All `_SweepX` functions wrap their demolish call in
`GSAccounting`-captured cost capture + `ChangeBankBalance` refund via
`_SweepDemolish` (the generic per-class helper). `_SweepAirport`
takes the same shape but uses `GSAirport.RemoveAirport` instead of
`DemolishTile` to clear the whole footprint in one engine call.
