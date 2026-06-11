# Stage 2.7a — AI utility function + decision primitives

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> Algorithm-side of the AI battle layer. Defines `UtilityScore`,
> `PrioritiseTarget`, `ShouldGateVehicle`. No mode-manager
> integration yet — that's 2.7b. Unit-style verification only.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §6 Stage 2 prose, §S2-1..S2-7
> - `design/stage2_ai.md` §3 strategy-layer sketch
> - `design/stage2.4_notes.md` — AAAHogEx seam map
> - `design/stage2.6_tasks.md` — skeleton consumed here
>
> **Stage 2.7a scope:**
> 1. Define `UtilityScore(state)`.
> 2. Implement `PrioritiseTarget(cargo)` for MATE.
> 3. Implement `ShouldGateVehicle(vehicle)` — pause path (not sell).
> 4. Add per-company `battle_paused` AIGroup.
> 5. Persist gating state.
> 6. Unit-style scripted tests on manufactured states.

---

## Locked decisions (carried)

- Pause-not-sell for gating (cheaper to reverse when Outpost
  recovers).
- BattleStrategy is single decision authority; drives mode
  managers, doesn't replace them.
- Utility weights are config knobs (tuneable).

---

## Phase 0 — Prerequisites

- 2.6 skeleton green; `BattleScan` logging coherent.
- 2.5 sign reader populating `_outpost_view`.
- AAAHogEx-conformant save data path established in 2.6.

---

## Phase 1 — `UtilityScore(state)`

- `state = { own_outposts, enemy_outposts, ownership_matrix }`.
- Components:
  - C1: `own_claimed_tiles_count` (+w1).
  - C2: `own_stockpile_total / own_outpost_count` (+w2).
  - C3: `enemy_claimed_tiles_count` (-w3).
  - C4: `expected_one_month_delta` (+w4) — predicted change
    after pulses fire and M2 transitions resolve.
- Config knobs: `qmtr.w_claimed = 1.0`, `qmtr.w_stockpile = 0.2`,
  `qmtr.w_enemy_claimed = -0.5`, `qmtr.w_delta = 0.3`.

**Tests:**
- Unit-style scripted scenarios with manufactured state; assert
  score monotone in expected direction.

**Exit:** function deterministic + tuneable.

---

## Phase 2 — `PrioritiseTarget(cargo)`

- For MATE: scan own Outposts; pick lowest-stockpile one within
  reach of the network (rail / road via the cargo's mode manager).
- For non-MATE: fall through to AAAHogEx's existing profit-based
  `CargoValuator`.
- Tiebreak: lower Outpost iid wins.

**Tests:**
- Unit-style: manufactured Outpost set with varying stockpiles;
  assert lowest selected.
- Edge case: all Outposts above some-threshold; assert fall back
  to profit logic for routing (returns null or original target).

**Exit:** prioritisation deterministic + correct.

---

## Phase 3 — `ShouldGateVehicle(vehicle)` — pause path

- For each AI-owned vehicle:
  - Identify which Outpost(s) it serves via order list.
  - Read `UtilityScore` delta if we paused this vehicle.
  - If delta non-negative (i.e. paused is no worse): pause.
- Pause mechanism:
  - Get or create per-company `battle_paused` `AIGroup` via
    `AIGroup.CreateGroup`.
  - `AIGroup.MoveVehicle(battle_paused_group, vid)`.
  - `AIVehicle.StartStopVehicle(vid)` to stop.
- Reverse path: if a previously-paused vehicle's served Outpost
  becomes priority again, unpause via reverse move + start.

**Tests:**
- Unit-style: manufactured fixture with one valuable + one
  worthless route; assert worthless vehicle paused.
- Reversal: unstarve the worthless Outpost; assert unpause.

**Exit:** pause/unpause cycle works.

---

## Phase 4 — Persistence

- `battle_paused` group id + paused vehicle ids persisted in AI
  save data under main AAAHogEx Save() block.
- On load: restore group + paused state.

**Tests:**
- Manual: save mid-paused, reload, assert vehicles still paused.

**Exit:** state survives save/load.

---

## Phase 5 — Concept doc updates + handoff

- Write `design/stage2.7a_notes.md` — utility weights observed,
  pause behaviour findings.
- Hand off to 2.7b (Outpost siting + truck-mode application).

---

## Reference index

- `ai/quartermaster-ai/battle.nut` — extended here.
- `design/stage2.4_notes.md` — seam map.
- `design/stage2_ai.md` §3 — strategy-layer interface sketch.
- Concept §6, §S2-1.

---

## Out of scope for 2.7a

- Outpost siting — 2.7b.
- Per-mode manager hooks — 2.7b + 2.7c.
- A/B soak vs vanilla AAAHogEx — 2.7c.
- AI mode write-back — Stage 3 polish.
