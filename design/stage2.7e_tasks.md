# Stage 2.7e — Endgame mode + cash-deficit override + multi-Outpost coordination

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> Final AI sub-stage. Adds two missing strategic dimensions:
> (1) endgame escalation when any player nears the 75% threshold,
> (2) cross-Outpost MATE-allocation coordination treating the AI's
> Outposts as a single optimisation rather than independent
> routes.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §6, §S2-1..S2-7
> - `design/stage2.7a_tasks.md` — primitives
> - `design/stage2.7d_tasks.md` — neuter + event response
> - `design/stage2_plan.md` — Stage 2 exit criteria
>
> **Stage 2.7e scope:**
> 1. Endgame detection.
> 2. Push-aggression policy at endgame.
> 3. Cash-deficit override for emergency territorial builds (refines
>    2.7d Phase 5 with a tighter bankruptcy floor).
> 4. Multi-Outpost coordination — single-pass MATE allocation.
> 5. Final A/B soak vs vanilla AAAHogEx (full QMTR stack: 2.5
>    + 2.6 + 2.7a + 2.7b + 2.7c + 2.7d + 2.7e).

---

## Locked decisions (carried)

- Win threshold = 75% (`Config.victory_tile_ratio`).
- BattleStrategy stays single decision authority.
- Targeting stays `nearest`.

---

## Phase 0 — Prerequisites

- 2.7d complete; event response observable in soak.

---

## Phase 1 — Endgame detection

- Per scan: compute `max_player_share = max(player.claimed_tiles
  / buildable_tiles)`.
- Endgame triggers:
  - `MAX_SHARE_NEAR`: any player at ≥ 0.60 of victory threshold
    (i.e. ≥ 45% of map).
  - `MAX_SHARE_CLOSE`: any player at ≥ 0.80 of victory threshold
    (i.e. ≥ 60% of map).
  - `PREDICTED_WIN_SOON`: linear extrapolation from
    last-3-month deltas yields ≥ 75% within 6 months.
- Set `qmtr.endgame_phase` ∈ {NORMAL, NEAR, CLOSE, IMMINENT}.

**Tests:**
- Manufactured states feed each threshold; assert phase
  transition.

**Exit:** detection deterministic.

---

## Phase 2 — Push-aggression policy

- For each endgame phase, scale BattleStrategy weights:
  - NORMAL: weights as 2.7c defaults.
  - NEAR: bump `w_claimed` × 1.5; bump `w_enemy_claimed` × 1.3
    (defence + offence equally).
  - CLOSE: bump `w_claimed` × 2.0; if AI is the leading player,
    bias toward consolidation (build inside own territory). If
    enemy is leading, bias toward disruption (target enemy
    high-stockpile Outposts via vehicle gating cascades).
  - IMMINENT: ignore most economic constraints; emergency builds
    via Phase 3 override.
- Recompute Outpost-siting candidate set with the bumped weights.

**Tests:**
- Soak: manufactured 50%-share state; assert AI behaviour shifts
  to NEAR/CLOSE-phase patterns.

**Exit:** policy escalation observable.

---

## Phase 3 — Cash-deficit override refinement

- 2.7d Phase 5 set a hard £10k floor on cash for territorial
  builds. Refine in endgame:
  - NEAR / CLOSE: floor stays £10k.
  - IMMINENT: allow taking the loan up to AAAHogEx's max-loan
    setting for emergency builds.
- Suppress AAAHogEx's normal loan-paydown logic during IMMINENT
  (don't pay down loan when match is about to end).

**Tests:**
- Soak fixture with IMMINENT phase; assert AI takes max loan +
  builds emergency Outpost.

**Exit:** loan override fires only in IMMINENT.

---

## Phase 4 — Multi-Outpost MATE-allocation coordination

- Replace independent per-route MATE allocation with a
  single-pass allocator:
  - Input: list of own Outposts with `{ stockpile, threat_level,
    radius_at_full_stockpile, current_radius }`.
  - Output: target MATE-tonnage allocation per Outpost.
- Allocation algorithm:
  - Compute `value_per_unit_MATE = ∂UtilityScore / ∂stockpile`
    at each Outpost (incremental utility per unit delivered).
  - Sort Outposts by `value_per_unit_MATE` desc.
  - Allocate available MATE supply (sum of train-route
    capacities) greedily from highest value down.
- Mode managers consume allocation as a soft target for route
  routing.

**Tests:**
- Manufactured fixture: three own Outposts with differing
  threats; assert highest-threat receives largest allocation.

**Exit:** allocation observably tracks threat.

---

## Phase 5 — Final A/B soak

- Ad-hoc batch:
  - Cell A: vanilla AAAHogEx (whole stack disabled via
    `Config.battle_active = false`).
  - Cell B: full QMTR stack (2.5+2.6+2.7a+2.7b+2.7c+2.7d+2.7e).
- 20 runs each, 30 months.
- Metrics:
  - Win rate (target: B wins ≥ 60% of matches).
  - Territory share at month 30.
  - Time-to-75% if AI wins.
  - Cash trajectory.
  - Pause-cycle counts.
  - Crash counts (sweep-induced).

**Exit:** B ≥ 60% win rate; territorial play visibly distinct
from vanilla in soak logs.

---

## Phase 6 — Weight tuning iteration

- If A/B suboptimal: iterate `qmtr.w_*` knobs and phase
  multipliers.
- Document chosen weights + endgame multipliers in
  `design/stage2.7e_notes.md`.

**Exit:** stable weight set.

---

## Phase 7 — Concept doc updates + handoff

- Update concept §6 if any locked AI assumption proves wrong.
- Update `design/stage2_ai.md` §3 — interface now complete.
- Write `design/stage2.7e_notes.md`.
- Hand off to 2.8 (exit + cleanup).

---

## Reference index

- `ai/quartermaster-ai/battle.nut` — extended with endgame +
  allocator.
- `ai/quartermaster-ai/main.nut` — endgame phase transitions
  hook.
- `design/stage2.4_notes.md` — seam map.
- Concept §6, §S2.

---

## Out of scope for 2.7e

- Stage 2 exit verification — 2.8.
- Multi-mode targeting per Outpost — Stage 3 polish.
- AI mode write-back — Stage 3.
- Co-op multiplayer AI (shared company) — out of project scope
  per concept §6.
