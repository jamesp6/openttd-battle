# Stage 3.4 — Outpost siting + truck-mode application

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> Siting algorithm + applies 3.3 primitives through one mode
> manager — truck (road), fastest iteration.
>
> **CONFORMS TO §6 AI locks (2026-06-18).** Rewritten 2026-06-19.
> The old "greedy UtilityScore delta over candidates" is REPLACED
> by the locked frontier-greedy proxy formula (#2) with hard
> contiguity gate, plus the NewGRF-spacing floor (#3).
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §6 locks #2 (siting score), #3 (spacing) —
>   **immutable inputs**
> - `design/stage3.3_tasks.md` — primitives consumed here
> - `design/stage3.0_notes.md` — seam map (truck-mode build loop)
> - `ai/quartermaster-ai/road.nut` — truck-mode manager
> - `mod/newgrf/warworks.nml` — `sw_outpost_location_ok` spacing check
>
> **Stage 3.4 scope:**
> 1. `PickNextOutpostTile` = frontier-greedy score (#2) + contiguity
>    gate + NewGRF spacing floor (#3).
> 2. Hook into truck-mode build manager.
> 3. Hook `ShouldGateVehicle` into truck-mode vehicle loop.
> 4. Manual playtest + soak vs vanilla AAAHogEx (truck-only).

---

## Locked decisions (from §6 2026-06-18 — immutable)

- **#2 Siting score:**
  ```
  score(T) = new_claim_tiles(T) − overlap_penalty(T)·α − logistics_cost(T)·β
  ```
  - `new_claim_tiles(T)` — neutral tiles inside hypothetical
    radius-20 ring at T (20 = defensive plateau steady-state).
  - `overlap_penalty(T)` — tiles in that ring already own.
  - `logistics_cost(T)` — straight-line tiles from T to nearest
    own MATE source.
  - `α = 1.0`, `β = 0.05` knobs in `config.nut`.
- **#2 Hard contiguity gate.** T is a candidate ONLY if its
  radius-20 ring overlaps ≥ 1 tile of existing own territory.
  First Outpost exempt — reference is HQ zone (§11 L2
  `first_outpost_max_distance`).
- **#3 Min spacing = inherit NewGRF floor.** Short-circuit any
  candidate within 10 Manhattan tiles of ANY known Outpost
  (owner-agnostic; replicate `industry_distance(outpost) >= 10`).
  Dynamic lookup, not hard-coded — inherits NewGRF retune for free.
- Altitude bonus + enemy-pulse threat NOT in v1 score (Stage 3).
- Targeting stays `nearest` (no AI mode write-back).

---

## Phase 0 — Prerequisites

- 3.3 primitives green + tested.

---

## Phase 1 — `PickNextOutpostTile` (#2 + #3)

- Generate candidate set: own territory tiles + own-territory-
  adjacent neutral tiles, bounded for cost.
- **Spacing short-circuit (#3):** drop any candidate within 10
  Manhattan of any known Outpost (any owner). Read the live NewGRF
  spacing value, don't hard-code.
- **Contiguity gate (#2):** drop any candidate whose radius-20 ring
  overlaps 0 own-territory tiles. First-Outpost exemption → HQ zone.
- Score survivors with the #2 formula. Pick max. Return null if no
  candidate scores > 0.
- Cost: cap candidate set; `new_claim_tiles`/`overlap` are ring
  scans — budget carefully.

**Tests:**
- Unit: map with one high-`new_claim` contiguous spot → picked.
- Unit: candidate within 10 Manhattan of existing Outpost → dropped
  before scoring.
- Unit: non-contiguous high-value tile → dropped by gate.
- Unit: first-Outpost case → HQ-zone contiguity reference used.

**Exit:** siting picks contiguous, well-spaced, high-score tile.

---

## Phase 2 — Truck-mode build hook

- In AAAHogEx road-mode `BuildNewRoute()` (per 3.0 seam map):
  before profit scan, call `PickNextOutpostTile()`.
- Tile returned → fund Outpost there via existing industry-fund path.
- null → fall through to vanilla profit logic.

**Tests:**
- Soak: battle layer on, truck-only; AI builds at high-score tiles.

**Exit:** build hook firing in soak logs.

---

## Phase 3 — Truck-mode vehicle hook

- In AAAHogEx road-mode vehicle-check loop: before profit disposal,
  call `ShouldGateVehicle(vid)` (3.3 hybrid pause-then-sell).
- Pause/sell per 3.3; else vanilla.

**Tests:**
- Soak: valuable + worthless route fixture; worthless RV paused.

**Exit:** gating hook firing.

---

## Phase 4 — Manual playtest

- Load Stage 2.2-complete savegame with QMTR (truck-only).
- Observe 30-month match. Note siting, routes, paused vehicles.

**Exit:** playtest report in `design/stage3.4_notes.md`.

---

## Phase 5 — Soak vs vanilla AAAHogEx (truck-only)

- A: vanilla AAAHogEx truck-only. B: QMTR battle layer truck-only.
- 10 runs each, 30 months. Compare win rate, territory share,
  MATE throughput.

**Exit:** QMTR not worse than vanilla; ideally better.

---

## Phase 6 — Concept doc updates + handoff

- Write `design/stage3.4_notes.md`.
- Hand off to 3.5 (propagation rail / ship / air).

---

## Reference index

- `ai/quartermaster-ai/battle.nut` — siting added.
- `ai/quartermaster-ai/road.nut` — truck-mode hooks.
- `ai/quartermaster-ai/config.nut` — `α`, `β`.
- `mod/newgrf/warworks.nml` — spacing check.
- Concept §6 #2, #3; §S2.

---

## Out of scope for 3.4

- Rail / ship / air hooks — 3.5.
- Frontier-first allocator (#4) — 3.7.
- Multi-mode targeting, size-tier siting — Stage 3.
