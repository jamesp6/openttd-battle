# Stage 2.7b — Outpost siting + truck-mode application

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> Implements siting algorithm and applies 2.7a primitives
> (`PrioritiseTarget`, `ShouldGateVehicle`) through one mode
> manager — truck (road). Truck first because pathfinding is
> simplest; iteration cycle is fastest.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/stage2.7a_tasks.md` — primitives consumed here
> - `design/stage2.4_notes.md` — seam map (locate truck-mode
>   build + vehicle loops)
> - `ai/quartermaster-ai/road.nut` — truck-mode manager file
> - Concept §6, §S2-1..S2-3
>
> **Stage 2.7b scope:**
> 1. Greedy Outpost-siting algorithm.
> 2. Hook `PrioritiseTarget` into truck-mode build manager.
> 3. Hook `ShouldGateVehicle` into truck-mode vehicle loop.
> 4. Manual playtest + soak vs vanilla AAAHogEx (truck-only mode).

---

## Locked decisions (carried)

- Siting uses greedy `UtilityScore` delta over candidate tiles.
- Truck-mode first; propagation to rail/ship/air deferred to 2.7c.
- Targeting stays `nearest` (no AI mode write-back).

---

## Phase 0 — Prerequisites

- 2.7a primitives green + tested.

---

## Phase 1 — Outpost-siting algorithm

- New `BattleStrategy.PickNextOutpostTile()`:
  - Generate candidate tile set: own territory tiles + own-
    territory-adjacent neutral tiles within Chebyshev radius
    of HQ (bounded for cost).
  - For each candidate: simulate "build Outpost here" by
    running the M2 transition pass on a hypothetical new
    radius-bearing Outpost; compute resulting `UtilityScore`.
  - Pick highest-delta tile. Return null if no candidate
    improves score over current state.
- Cost: O(candidates × per-tile-claim-recompute) — budget
  carefully; cap candidate set size.

**Tests:**
- Unit-style: manufactured map with one obviously valuable spot;
  assert algorithm picks it.

**Exit:** algorithm deterministic + correct on fixtures.

---

## Phase 2 — Truck-mode build hook

- In AAAHogEx's road-mode `BuildNewRoute()` or equivalent (per
  2.4 seam map): before scanning for profit-optimal routes,
  call `BattleStrategy.PickNextOutpostTile()`.
- If returns a tile: override target to fund an Outpost there
  via existing industry-fund path.
- If returns null: fall through to vanilla profit logic.

**Tests:**
- Soak: enable battle layer, truck-only mode (rail/ship/air
  manager disabled); assert AI builds Outposts at strategically
  valuable tiles.

**Exit:** build hook firing observable in soak logs.

---

## Phase 3 — Truck-mode vehicle hook

- In AAAHogEx's road-mode vehicle-check loop (per 2.4 seam map):
  before profit-driven vehicle disposal, call
  `BattleStrategy.ShouldGateVehicle(vid)`.
- If returns true: pause via 2.7a's path.
- Else: fall through to vanilla vehicle logic.

**Tests:**
- Soak: pre-set fixture with one valuable + one worthless route;
  assert worthless RV paused, valuable RV continues.

**Exit:** gating hook firing observable.

---

## Phase 4 — Manual playtest

- Load Stage 2.2-complete savegame with QMTR (truck-only).
- Observe a 30-month match.
- Note: AI's siting choices, route decisions, paused vehicles
  on overruns.

**Exit:** playtest report filed in `design/stage2.7b_notes.md`.

---

## Phase 5 — Soak vs vanilla AAAHogEx (truck-only)

- Ad-hoc batch:
  - Cell A: vanilla AAAHogEx, truck-only.
  - Cell B: QMTR + battle layer, truck-only.
  - 10 runs each, 30 months.
- Compare win rate, territory share, MATE throughput.

**Exit:** QMTR not strictly worse than vanilla on truck-only;
ideally better.

---

## Phase 6 — Concept doc updates + handoff

- Write `design/stage2.7b_notes.md`.
- Hand off to 2.7c (propagation to rail / ship / air).

---

## Reference index

- `ai/quartermaster-ai/battle.nut` — siting added.
- `ai/quartermaster-ai/road.nut` — truck-mode hooks.
- `design/stage2.4_notes.md` — seam map.
- Concept §6, §S2.

---

## Out of scope for 2.7b

- Rail / ship / air manager hooks — 2.7c.
- A/B soak across all four modes — 2.7c.
- Multi-mode targeting — Stage 3 polish.
- Outpost size tier siting — Stage 3.
