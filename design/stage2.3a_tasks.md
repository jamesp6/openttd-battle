# Stage 2.3a — Foreign-infrastructure sweep core

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> Implements §S2-5 infra-side mechanics: foreign-tile detection,
> per-class demolition paths, refund, grace-period skip,
> ascending-id sweep order, wreckage cleanup, cargo-loss news.
> Vehicle handling is split into 2.3b (trains) and 2.3c (ship /
> RV / plane).
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §S2-5 sweep scope + mechanics
> - `design/stage2.1_notes.md` — per-tile-class verdicts from spike
> - `design/stage2.2_tasks.md` — multi-co ownership matrix
> - `mod/gs/territory.nut` — existing claim matrix
> - `mod/gs/lifecycle.nut` — monthly tick (`MaybeProcessMonth`,
>   `ProcessMonthEnd`)
> - (Module layout: see `design/stage2.0b_notes.md`.)
>
> **Stage 2.3a scope:**
> 1. Foreign-tile detection per company per month.
> 2. Per-class demolition (rail, signals, waypoints, rail
>    bridges/tunnels, depots, airports, rail/bus/truck/dock
>    stations).
> 3. Full refund of build cost via `ChangeBankBalance`.
> 4. Grace-period skip.
> 5. Ascending-company-id sweep order.
> 6. Wreckage cleanup across passes.
> 7. Cargo-loss news on swept stations.
>
> Vehicle handling (trains, ships, RVs, planes) deferred to 2.3b / 2.3c.

---

## Locked decisions (carried)

- Scope per §S2-5 in/out lists.
- Full sweep monthly; every foreign tile attempted.
- Full refund to original builder.
- HQ + industries + roads + waterways out of scope.
- Skip infra of in-grace companies.
- Ascending company id ordering.
- Cargo on swept stations: lost; news.

---

## Phase 0 — Prerequisites

- 2.1 spike findings published with per-class verdicts +
  fallbacks where required.
- 2.2 multi-co ownership matrix in place.

---

## Phase 1 — Foreign-tile detection

- New monthly pass after M2 transition:
  - For each map tile, if `engine_owner = A` AND
    `territory_owner = B` AND `B ≠ A` AND `B ≠ neutral`: mark.
- Skip via `HasPlayerInfra` shortcut where possible (Stage 1.8:529).
- Walk cost: O(map_area) per month — proven viable in Stage 1.8.

**Tests:**
- `s2.3a_detection.nut` — manufactured fixture with cross-co rail;
  assert detection finds the foreign tiles.

**Exit:** detection correct on fixture + soak.

---

## Phase 2 — Per-class demolition path

- Per-class `_SweepX(tile, owner)` functions:
  - `_SweepRail` — `GSRail.RemoveRailTrack` under `GSCompanyMode(owner)`.
  - `_SweepSignal` — `GSRail.RemoveSignal`.
  - `_SweepWaypoint` — `GSWaypoint.RemoveWaypoint` (or equivalent;
    verify per 2.1 verdict).
  - `_SweepStation` — verify exact API (`RemoveRailStationTileRect`
    / `Demolish`) per 2.1.
  - `_SweepDepot` — per-mode-class API.
  - `_SweepAirport` — `GSAirport.RemoveAirport` (one call clears
    whole airport).
  - `_SweepBridge`, `_SweepTunnel` — for rail-carriage type only.
- On success: `ChangeBankBalance(owner, +build_cost,
  EXPENSES_CONSTRUCTION, tile)`.

**Tests:**
- `s2.3a_sweep_rail_tile.nut`, `..._station.nut`, `..._depot.nut`,
  `..._bridge.nut`, `..._tunnel.nut`, `..._airport.nut`.

**Exit:** each class either works or has documented fallback
from 2.1 verdict matrix.

---

## Phase 3 — Grace-period skip + sweep ordering

- Outer loop iterates companies ascending id.
- For each: `if IsInGrace(c) continue;`.
- Then per-company foreign tiles processed in tile-index order
  (deterministic).

**Tests:**
- `s2.3a_grace_skip.nut` — A in grace, B not; A has rail on B's
  territory; assert untouched this pass; advance past grace;
  assert swept.
- `s2.3a_ordering.nut` — both A and B have foreign infra; assert
  A's sweep runs before B's sweep.

**Exit:** ordering + grace operational.

---

## Phase 4 — Wreckage cleanup across passes

- Sweep is idempotent — re-runs each month find newly-cleared
  tiles after previous month's actions.
- Crashed-vehicle wreckage (from 2.3b) auto-clears via vanilla
  delay; subsequent pass sees empty foreign tiles and removes.

**Tests:**
- `s2.3a_multi_month.nut` — fixture with cross-co rail + stations;
  60-tick run; assert fixture reaches steady state of zero
  foreign infra.

**Exit:** wreckage clears within 2-3 months.

---

## Phase 5 — Cargo-loss news

- On any successful station sweep:
  - Sum cargo waiting via `GSStation.GetCargoWaiting`.
  - If > 0: `GSNews.Create(owner, "N tons of MATE lost at <station>")`.

**Tests:**
- `s2.3a_cargo_loss_news.nut` — station with waiting cargo;
  sweep; assert news fires with tonnage.

**Exit:** news fires correctly.

---

## Phase 6 — Concept doc updates + handoff (2026-06-19, DONE)

- `design/stage2.3a_notes.md` written.
- Concept §S2-5 untouched — every per-class path works as the 2.1
  spike predicted; no mechanic divergence to record.
- Handoff to 2.3b: `last_sweep_stats[cid]` per-class counters +
  ascending-id iteration + tile-index ordering are stable hooks
  2.3b can extend. Train-pre-sell pre-pass + sacrificial-crash
  active path land there. See notes file §"What 2.3b / 2.3c need
  to add on top of 2.3a".

---

## Reference index

- `mod/gs/lifecycle.nut` — `MaybeProcessMonth`, `ProcessMonthEnd`.
- `mod/gs/territory.nut` — claim/ownership matrices.
- `mod/gs/config.nut` — knob conventions.
- `design/stage2.1_notes.md` — spike verdicts.
- Concept §S2-5, §S2-8, §S2-9.

---

## Out of scope for 2.3a

- Trains caught on rail during sweep — 2.3b.
- Ships at foreign docks, planes at foreign airports, RVs at
  foreign road depots — 2.3c.
- AI reaction to sweeps — 2.6+.
- Sign-channel updates from sweep — 2.5.
