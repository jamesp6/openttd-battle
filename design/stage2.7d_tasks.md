# Stage 2.7d — AAAHogEx neuter pass + cargo focus + event-driven response

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
  - **"Neuter pass" in this stage's title refers to gating AAAHogEx's inherited Squirrel-code decision branches — NOT to modifying any binary.**
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> 2.7a-c add territorial decision LAYERS but don't stop the
> inherited profit-driven brain from fighting those decisions.
> This sub-stage neuters the conflicting code paths, forces
> MATE-first cargo selection at every decision point, and wires
> the `HandleBattleEvent` hooks left as stubs in 2.6.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §6, §S2-1..S2-7
> - `design/stage2.4_notes.md` — AAAHogEx seam map (locate
>   decision points to neuter)
> - `design/stage2.6_tasks.md` — `HandleBattleEvent` stub
> - `design/stage2.7a_tasks.md` — `UtilityScore` primitives
> - `design/stage2.7b_tasks.md` + `design/stage2.7c_tasks.md` —
>   mode-manager hook patterns
> - `ai/quartermaster-ai/` — current AI state after 2.7c
>
> **Stage 2.7d scope:**
> 1. Identify and gate AAAHogEx decision points that conflict
>    with territorial goals.
> 2. MATE-first cargo focus across every decision path.
> 3. Wire three event types in `HandleBattleEvent`:
>    own-stockpile-critical, own-Outpost-captured,
>    enemy-advance-detected.
> 4. Event-driven reaction code.
> 5. A/B soak vs 2.7c baseline.

---

## Locked decisions (carried)

- BattleStrategy stays the single decision authority.
- Inherited AAAHogEx logic GATED, not deleted — preserve fallback
  to vanilla behaviour when battle-active flag is off (useful for
  testing + for future polish stages that may re-enable profit
  modes).
- Targeting stays `nearest` (no AI mode write-back).

---

## Phase 0 — Prerequisites

- 2.7c complete; QMTR + battle layer integrated across all four
  modes.
- Soak baseline established at 2.7c level.

---

## Phase 1 — Identify decision points to neuter

- Walk AAAHogEx via 2.4 seam map. Locate:
  - **Cargo ranking:** `CargoValuator` or equivalent in
    `route.nut` / `main.nut`.
  - **Route selection:** per-mode `BuildNewRoute()` profit-pair
    picker.
  - **Vehicle sell:** `CheckRoutes()` / `_busline` pruning code
    that disposes unprofitable vehicles.
  - **Industry-discovery loops:** AAAHogEx may consider
    spawning new vanilla industries — disable for the MATE-
    only world.
  - **Cash-tier build gating:** `DoStep` build threshold checks.
- Output: `design/stage2.7d_notes.md` with file:line table of
  each gate point.

**Exit:** gate-point table committed.

---

## Phase 2 — `battle_active` flag

- New config knob `qmtr.battle_active = true` (default true; can
  be toggled off in soak cells for A/B vs vanilla).
- At each gate point identified in Phase 1, prefix the decision
  block with `if (Config.battle_active) { ... new behaviour ... }
  else { ... AAAHogEx vanilla ... }`.

**Tests:**
- With `battle_active = false`: assert QMTR behaviour ≈ vanilla
  AAAHogEx (regression check).

**Exit:** toggle works.

---

## Phase 3 — MATE-first cargo focus

- In every cargo-selection decision point:
  - `if Config.battle_active && cargo == MATE: prefer.`
  - For non-MATE: deprioritise (still allow if no MATE work
    available, but rank below MATE).
- In industry-discovery loops: skip non-Outpost industries when
  battle-active (Outposts + Outpost-suppliers only).

**Tests:**
- Soak A/B:
  - Cell A: 2.7c baseline.
  - Cell B: 2.7d MATE-first.
- Compare MATE-tonnage-moved per match; expect B > A.

**Exit:** cargo focus measurable.

---

## Phase 4 — Vehicle-sell suppression

- In `CheckRoutes` / `_busline` pruning:
  - For each vehicle scheduled for sale: if it serves a
    BattleStrategy-prioritised Outpost, REJECT the sale.
  - Leave AAAHogEx's natural unprofitable-route detection in
    place for non-territorial routes.

**Tests:**
- Soak fixture: AI builds a territorial route; route runs at a
  loss (deliberate); assert vehicle survives sale-check.

**Exit:** sell-suppression observable.

---

## Phase 5 — Cash-tier gating override for territorial builds

- AAAHogEx waits for cash thresholds before initiating builds.
- For BattleStrategy-prioritised Outpost builds:
  - Bypass the cash threshold; trigger build even at marginal
    cash (down to a hard floor — e.g. £10,000 reserve to avoid
    bankruptcy).
- Maintains vanilla gating for non-territorial builds.

**Tests:**
- Soak: enemy threatens own Outpost; AI's cash is low; assert AI
  still acts on territorial response.

**Exit:** cash override fires only for territorial builds.

---

## Phase 6 — Event types + dispatch

- Define three event tokens consumed by `BattleStrategy.HandleBattleEvent`:
  - `BE_OWN_STOCKPILE_CRITICAL` — own Outpost's stockpile < 10%
    of cap.
  - `BE_OWN_OUTPOST_CAPTURED` — M2 transition flipped one of
    own Outposts to enemy.
  - `BE_ENEMY_ADVANCE` — enemy radius now overlaps own
    territory tile that was previously safe.
- Source: GS-side, but events surface to AI via sign-channel
  refreshes (the AI reads `_outpost_view` deltas each scan).
- Event detection lives in AI (compare current scan to last
  scan); GS-side event emission is out of scope for 2.7d (would
  require AI-write-back).

**Tests:**
- Manufactured scenarios per event type; assert event fires once
  per occurrence.

**Exit:** event detection works.

---

## Phase 7 — Reaction code

- For each event type, implement reaction:
  - `BE_OWN_STOCKPILE_CRITICAL`: bump that Outpost in
    `PrioritiseTarget`; if no MATE route available, schedule
    one immediately (cash-override via Phase 5 path).
  - `BE_OWN_OUTPOST_CAPTURED`: pause all vehicles serving that
    Outpost (per 2.7a `ShouldGateVehicle` pause path).
    Optionally trigger a counter-attack-siting evaluation for
    a new Outpost near the loss.
  - `BE_ENEMY_ADVANCE`: trigger Outpost-siting (Phase 2.7b
    `PickNextOutpostTile`) on the affected border.

**Tests:**
- Per-event scripted scenarios; assert correct reaction observed
  in `BattleScan` log.

**Exit:** reactions land in soak observably.

---

## Phase 8 — A/B soak

- Ad-hoc batch:
  - Cell A: 2.7c QMTR (no neutering, no events).
  - Cell B: 2.7d QMTR (all of above).
  - 15 runs each, 30 months.
- Metrics:
  - Win rate.
  - Territory share.
  - MATE tonnage shipped.
  - Captured Outpost recovery rate.
  - Cash balance trajectory (B should run thinner cash on
    average).

**Exit:** B beats A on win rate (or visibly better territorial
behaviour even if win rate similar).

---

## Phase 9 — Concept doc updates + handoff

- Write `design/stage2.7d_notes.md` — gate-point inventory,
  before/after metrics, weight tuning.
- Hand off to 2.7e (endgame + cash + coordination).

---

## Reference index

- `ai/quartermaster-ai/main.nut`, `route.nut`, `road.nut`,
  `railbuilder.nut`, `trainroute.nut`, `water.nut`, `air.nut`,
  `battle.nut`.
- `design/stage2.4_notes.md` — seam map.
- Concept §6.

---

## Out of scope for 2.7d

- Endgame mode (push-aggression near 75%) — 2.7e.
- Multi-Outpost coordination (single-pass allocation) — 2.7e.
- AI mode write-back — Stage 3 polish.
- Per-Outpost mode change UX — Stage 3.
