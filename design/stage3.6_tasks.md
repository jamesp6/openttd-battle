# Stage 3.6 — AAAHogEx neuter pass + cash-gated cargo focus

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
  - **"Neuter pass" refers to gating AAAHogEx's inherited Squirrel-code decision branches — NOT modifying any binary.**
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> Neuters AAAHogEx's profit-driven brain where it fights territorial
> goals, and installs the cash-gated cargo whitelist.
>
> **CONFORMS TO §6 AI locks (2026-06-18). MAJOR REWRITE 2026-06-19.**
> Lock #8 (event taxonomy = NONE for v1) **deletes the entire event
> layer** this doc previously specified. `HandleBattleEvent` is NOT
> implemented at v1. Old Phases 6 (event types) + 7 (reaction code)
> are REMOVED. Sole reactive point = monthly `BattleScan` (already
> built in 3.2). Cargo focus upgraded from plain whitelist to the
> locked cash-gated hybrid (#5).
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §6 locks #5 (cargo cash-gated hybrid),
>   #7 (construction-site no-policy), #8 (no event layer) —
>   **immutable inputs**
> - `design/stage3.0_notes.md` — seam map (decision points to gate)
> - `design/stage3.3_tasks.md` — gating primitive
> - `ai/quartermaster-ai/` — state after 3.5
>
> **Stage 3.6 scope:**
> 1. Identify + gate AAAHogEx decision points that fight territory.
> 2. `battle_active` flag (A/B vs vanilla).
> 3. Cash-gated hybrid cargo focus (#5).
> 4. Vehicle-sell suppression on territorial routes.
> 5. Construction-site no-policy confirmation (#7).
> 6. A/B soak vs 3.5 baseline.
> 7. **NO event layer (#8).**

---

## Locked decisions (from §6 2026-06-18 — immutable)

- **#5 Cargo = cash-gated hybrid.** AAAHogEx native profit cargo
  selection suppressed (MATE-first + MunWorks raw inputs) *while*
  `GetBankBalance() > cash_floor`; below floor the native loop runs
  unmodified until cash recovers.
  - `cash_floor` knob default £200,000 in `ai/quartermaster-ai/config.nut`.
  - MATE-first regime (cash > floor): whitelist `{MATE, COAL, OIL,
    IORE, GRAI, LIVE, LOM, STEL, GOOD, VALU}`; MATE outranks all.
  - Cash-recovery regime (cash ≤ floor): whitelist drops; AAAHogEx
    picks any profitable cargo. Existing MATE routes keep running
    (not paused). AI stops *opening new* territorial routes.
  - Hysteresis: exit-low £200k, re-entry-high £220k (≥10% cross to
    switch regime; no per-tick flapping).
- **#7 Construction-site protection = none.** No bespoke
  reinforce/abandon/threat-siting. Frontier-first allocator (#4,
  3.7) + cargo whitelist + pause-then-sell handle it. Outposts
  indestructible (§11) — starved site sits inert.
- **#8 Event taxonomy = NONE v1.** `HandleBattleEvent` NOT
  implemented. `BE_OWN_STOCKPILE_CRITICAL` / `BE_OWN_OUTPOST_CAPTURED`
  / `BE_ENEMY_ADVANCE` NOT emitted, NOT handled. Sole reactive point
  = monthly `BattleScan`. Latency budget up to one month, accepted.
- **No loans** (§11) holds for AI. No loan-override anywhere.
- `battle_active` default true; toggle off for A/B-vs-vanilla.

---

## Phase 0 — Prerequisites

- 3.5 complete; battle layer integrated across all four modes.
- Soak baseline at 3.5 level.

---

## Phase 1 — Identify decision points to neuter

- Walk AAAHogEx via 3.0 seam map. Locate:
  - Cargo ranking (`CargoValuator` in `route.nut`/`main.nut`).
  - Route selection (per-mode `BuildNewRoute()` profit picker).
  - Vehicle sell (`CheckRoutes()`/`_busline` pruning).
  - Industry-discovery loops (vanilla industry spawn).
  - Cash-tier build gating (`DoStep` thresholds).
- Output: `design/stage3.6_notes.md` file:line gate-point table.

**Exit:** gate-point table committed.

---

## Phase 2 — `battle_active` flag

- Knob `qmtr.battle_active = true`. At each gate point:
  `if (Config.battle_active) { new } else { vanilla }`.

**Tests:**
- `battle_active = false` → QMTR ≈ vanilla AAAHogEx (regression).

**Exit:** toggle works.

---

## Phase 3 — Cash-gated hybrid cargo focus (#5)

- Implement the two-regime selector:
  - `cash > cash_floor` (with hysteresis re-entry £220k): publish
    MATE-first whitelist to mode managers; MATE outranks ties.
  - `cash ≤ cash_floor` (hysteresis exit £200k): drop whitelist;
    AAAHogEx picks any profitable cargo. Existing MATE routes keep
    running.
- Track current regime in AI state; switch only on ≥10% cross.
- Industry-discovery: skip non-Outpost industries while in
  MATE-first regime.

**Tests:**
- Soak A/B: cell A 3.5 baseline, cell B cash-gated. MATE tonnage
  B > A while solvent.
- Unit: cash drops below £200k → regime flips to recovery; rises
  above £220k → flips back. No flap at exactly £200k.

**Exit:** regime switching + hysteresis verified.

---

## Phase 4 — Vehicle-sell suppression

- In `CheckRoutes`/`_busline`: a vehicle serving a
  BattleStrategy-prioritised Outpost is NOT sold by the vanilla
  path (the battle layer's #6 gating owns that decision).
- Non-territorial routes keep vanilla unprofitable detection.

**Tests:**
- Soak: deliberately loss-making territorial route; vehicle
  survives vanilla sale-check.

**Exit:** sell-suppression observable.

---

## Phase 5 — Construction-site no-policy confirmation (#7)

- **No code to write** — confirm the existing layers cover it:
  frontier-first allocator stops feeding a site once projected
  next-month claim = 0; cargo whitelist keeps route serviceable
  meanwhile; pause-then-sell retires vehicles on grace; no demolish
  (Outposts indestructible).
- Document the fall-through in `stage3.6_notes.md`.

**Tests:**
- Soak: fund an Outpost pulsed faster than suppliable; assert no
  bespoke reinforce/abandon; route vehicles pause on grace; site
  sits inert.

**Exit:** no-policy behaviour confirmed in soak.

---

## Phase 6 — A/B soak

- A: 3.5 QMTR (battle_active false). B: 3.6 (cash-gated cargo +
  neuter). 15 runs each, 30 months.
- Metrics: win rate, territory share, MATE tonnage, cash trajectory.

**Exit:** B beats A on win rate or visibly better territorial play.

---

## Phase 7 — Concept doc updates + handoff

- Write `design/stage3.6_notes.md` — gate-point inventory,
  cash-floor + hysteresis tuning, before/after metrics.
- Hand off to 3.7 (frontier-first allocator + surrender + halt).

---

## Reference index

- `ai/quartermaster-ai/main.nut`, `route.nut`, `road.nut`,
  `railbuilder.nut`, `trainroute.nut`, `water.nut`, `air.nut`,
  `battle.nut`, `config.nut`.
- `design/stage3.0_notes.md` — seam map.
- Concept §6 #5, #7, #8.

---

## Out of scope for 3.6

- **Event layer — DELETED by #8. Do not implement.**
- Frontier-first MATE allocator (#4) — 3.7.
- Surrender (#10), tile-share halt (#13) — 3.7.
- AI mode write-back, per-Outpost mode UX — Stage 3.
