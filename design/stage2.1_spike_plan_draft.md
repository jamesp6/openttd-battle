# Stage 2.1 spike — implementation plan (DRAFT, not started)

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> **Status:** drafted in a 2026-06 planning session, reverted before
> implementation per user direction. Resume by re-reading this doc + the
> concept locks (§6 + §11) in a future implementation session.

## Purpose

Throwaway fixture for the Stage 2.1 cross-company demolition spike (concept
§6 "Critical spike"). Bit-for-bit reproducible 2-company starting state
so the player can probe pure-script demolition primitives against a known
AI-owned setup.

## Files to create

- `testing/spike_gs/info.nut` — `SpikeGS` metadata, API 1.11, name
  "Warworks Spike (2.1)", short `SPKE`.
- `testing/spike_gs/main.nut` — waits for a company, runs
  `SpikeBuilder.BuildAll()`, idles forever.
- `testing/spike_gs/builder.nut` — `class SpikeBuilder`. Steps:
  `_TopUpCash` → `_ResolveTypes` → `_BuildHQ` → `_BuildSupplier` →
  `_BuildOutpost` → `_BuildRail` → `_BuildTrain` → `_WireOrders` →
  `_StartTrain`. Each step logs its outcome; partial runs debuggable.
- `testing/scenarios/s2.1_spike_fixture.nut` — harness scenario with
  `@requires-grf @requires-company @requires-spike-builder @seed:4242
  @map:6`. Calls builder + asserts geometry, train shape, orders,
  MATE actually shipped (`GetLastMonthTransported > 0`).
- `testing/saves/stage2_spike.sav` — generated once via the laptop or
  the VM after the scenario greens.

## Geometry (canonical 64×64 fixture)

| Element | Tile (x,y) | Footprint | Notes |
|---|---|---|---|
| Outpost industry | (32, 34) | 3×3 | Anchor; everything within Chebyshev 10 of this |
| Supplier (`test_all_supplies`) | (24, 34) | 2×2 | 8 W of Outpost |
| HQ | (28, 30) approx | 2×2 | 4 NW of Outpost; `_FindFlatRect` from there |
| Rail row | y = 30 | — | North of both industries |
| Station A (load) | (24, 30) E-going 3 long | NE_SW orientation | Adjacent to supplier |
| Station B (unload) | (32, 30) E-going 3 long, terminus | NE_SW orientation | Adjacent to Outpost |
| Rail gap | x = 27..31, y = 30 | straight track | 5 tiles |
| Depot | (23, 30), front (24, 30) | — | West of station A |

Train: 1 engine + 5 wagons, refit to MATE. Orders: A = `OF_NONE` (load),
B = `OF_UNLOAD | OF_NO_LOAD`. Single-platform terminus at B forces auto-
reverse.

## Edits required

- `scripts/ottd-test` — parse `@seed:N` → `generation_seed = N` in cfg,
  `@map:N` → override `map_x` / `map_y`, `@requires-spike-builder` →
  stage `testing/spike_gs/builder.nut` next to `scenario.nut`.
- `~/scripts/sync-openttd-battle` — tar `testing/spike_gs/` →
  `~/Documents/OpenTTD/game/warworks_spike_gs.tar`; deploy
  `testing/scenarios/_runner/idle-ai/` →
  `~/Documents/OpenTTD/ai/idle-ai/`; mirror `testing/saves/*.sav` →
  `~/Documents/OpenTTD/save/`.

## Known-rough bits expected on first run

- `BuildRailDepot` + depot-to-station rail wiring may need extra
  connecting segment. Logged as `Warning` not `Error` so build
  continues.
- Engine/wagon selection picks first valid via `GSEngineList(VT_RAIL)`
  + `IsBuildable && !IsWagon` for loco; `IsWagon && CanRefitCargo(MATE)`
  for wagons. Vanilla 1950 temperate should yield steam loco + open
  wagon.
- `_BuildIndustryNear` uses ring 4 — may need bumping if anchor terrain
  contested.
- `LevelTiles` flattening best-effort. Slopes that won't level cheaply
  → station/rail failures, logged.
- Seed 4242 is placeholder. Iterate `@seed:N` until scenario greens,
  then lock the working seed in `concept.md §11`.

## API references verified

- `GSCompany.BuildCompanyHQ` ✓ (used in `s1.6_hq_multicompany.nut`)
- `GSRail.RAILTRACK_NE_SW` ✓ `script_rail.hpp:56`
- `GSRail.BuildRailStation(tile, dir, plats, len, station_id)` ✓
- `GSRail.BuildRailDepot(tile, front)` ✓
- `GSRail.BuildRail(from, on, to)` ✓
- `GSVehicle.BuildVehicleWithRefit` ✓
- `GSVehicle.MoveWagon` ✓
- `GSVehicle.GetNumWagons` ✓
- `GSOrder.OF_UNLOAD | OF_NO_LOAD` ✓ `script_order.hpp:54,65`
- `GSIndustry.GetLastMonthTransported` ✓
- `GSEngineList(VT_RAIL)` ✓
- `GSRailTypeList()` ✓

## Existing harness conventions to obey

- Runner deploys `mod/gs/main.nut` → `modgs.nut`. Spike scenario does
  NOT `require("modgs.nut")` — its build is independent of MainGS.
- `@requires-company:N` controls how many `IdleTestAI` slots are
  started via `game_start.scr`.
- Scenario `RunTests(t)` runs under `TestRunner extends GSController`
  per `testing/scenarios/_runner/main.nut`.
