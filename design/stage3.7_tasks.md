# Stage 3.7 — Frontier-first MATE allocator + surrender + tile-share halt

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> Final AI sub-stage. Frontier-first MATE allocator, surrender
> condition, tile-share halt. Then full-stack A/B soak.
>
> **CONFORMS TO §6 AI locks (2026-06-18). MAJOR REWRITE 2026-06-19.**
> Lock #9 (endgame phases = NONE) **deletes the entire phase system**
> this doc previously specified (NORMAL/NEAR/CLOSE/IMMINENT). Lock #9
> also makes the loan-override moot (no loans, §11). The old
> `value_per_unit_MATE` greedy allocator is REPLACED by frontier-first
> (#4). New content: surrender (#10), tile-share halt (#13).
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §6 locks #4 (allocator), #9 (no phases),
>   #10 (surrender), #12 (reactivation), #13 (tile-share halt) —
>   **immutable inputs**
> - `design/stage3.3_tasks.md` — primitives + reactivation
> - `design/stage3.6_tasks.md` — cargo + neuter
> - `design/stage3_plan.md` — Stage 3 exit criteria
>
> **Stage 3.7 scope:**
> 1. Frontier-first MATE allocator (#4) + pulse tile-conversion gate.
> 2. Surrender condition (#10).
> 3. Tile-share halt at 75% (#13).
> 4. Full-stack A/B soak vs vanilla AAAHogEx.
> 5. **NO endgame phases (#9). NO loan-override (moot).**

---

## Locked decisions (from §6 2026-06-18 — immutable)

- **#4 MATE allocator = frontier-first.** When monthly MATE
  production < total demand:
  1. **Frontier Outposts first** (any claim-ring tile Chebyshev-1
     adjacent to neutral/enemy). Fill to cap, ordered by
     `new_claim_tiles` projection (highest first).
  2. **Interior Outposts second** with leftover. Fill to cap,
     lowest-stockpile-first (distribute starvation).
  3. **Above-cap MATE wasted** at delivery — stop routing to
     at-cap Outposts.
  - **No defensive override.** Interior drained by pulses gets no
    bump — M2 sticky keeps its tiles until an enemy ring reaches
    them.
  - **Pulse tile-conversion gate.** Same allocator sources
    offensive-pulse MATE. A pulse earns frontier priority ONLY if
    own claim ring is adjacent to the projected enemy-radius-loss
    tile; else drop (don't allocate MATE for it).
- **#9 Endgame phases = NONE.** Static aggression profile whole
  match. Cash floor / grace / siting weights / allocator policy
  all constant. No "lunge in last N months". Loan-override deleted
  (no loans, §11).
- **#10 Surrender = cash floor + zero Outposts.**
  ```
  GetBankBalance(self) < surrender_cash_floor  AND  owned_outpost_count == 0
  ```
  - `surrender_cash_floor` knob default £0 in config.nut.
  - `owned_outpost_count` from OUTPOST2 feed filtered `owner==self`
    (logical_owner per #11 — reachable once 2.3d lands).
  - Calls the §11 voluntary-surrender path (disconnect-timeout path).
- **#13 Tile-share halt at 75%.** When `own_tile_share >=
  victory_tile_ratio` (0.75): halt siting loop; allocator drops
  frontier-expansion priority (interior fill only, hold at cap);
  lift cargo whitelist (#5) so AAAHogEx native loop resumes. GS
  triggers victory same tick — halt is a safeguard against wasted
  moves. No FFA/leader-denial; absolute 75%, not share-relative.
- **#12 reactivation** implemented in 3.3; allocator output here
  is the "allocated MATE this month" signal it reads.

---

## Phase 0 — Prerequisites

- 3.6 complete; cash-gated cargo + neuter in.

---

## Phase 1 — Frontier classification

- Each `BattleScan`: classify own Outposts frontier vs interior.
  Frontier = any claim-ring tile Chebyshev-1 to neutral/enemy.
- Compute `new_claim_tiles` projection per Outpost (recycle siting
  proxy from 3.4).

**Tests:**
- Unit: manufactured map; assert frontier/interior split correct.

**Exit:** classification deterministic.

---

## Phase 2 — Frontier-first allocator (#4)

- Monthly: total MATE production vs total demand.
- Allocate frontier-first (by `new_claim_tiles`), then interior
  (lowest-stockpile-first), stop at cap, never route to at-cap.
- No defensive override.

**Tests:**
- Unit: production < demand; frontier filled before interior.
- Unit: frontier ordered by `new_claim_tiles` desc.
- Unit: interior leftover lowest-stockpile-first.
- Unit: at-cap Outpost receives no allocation.

**Exit:** allocator matches #4 ordering.

---

## Phase 3 — Pulse tile-conversion gate

- Offensive-pulse MATE sourced from same allocator.
- Pulse earns frontier priority ONLY if own claim ring adjacent to
  projected enemy-radius-loss tile. Else dropped (no MATE allocated).

**Tests:**
- Unit: pulse with adjacent own ring → allocated.
- Unit: pulse draining out-of-reach enemy → dropped.

**Exit:** conversion gate verified.

---

## Phase 4 — Surrender (#10)

- Each `BattleScan`: if `GetBankBalance(self) < surrender_cash_floor`
  AND `owned_outpost_count == 0` → call §11 surrender path.
- `owned_outpost_count` from OUTPOST2 feed (logical_owner==self).

**Tests:**
- Unit: cash below floor + zero owned → surrender fires.
- Unit: cash below floor + ≥1 owned → no surrender.
- Note: zero-owned only reachable post-2.3d (capture transfers
  ownership away). Pre-2.3d this gate is effectively unreachable —
  test with a manufactured zero-owned state.

**Exit:** surrender fires on exact condition only.

---

## Phase 5 — Tile-share halt (#13)

- Each `BattleScan`: `own_tile_share >= victory_tile_ratio` →
  halt siting loop; allocator → interior-fill-only (hold at cap);
  lift cargo whitelist.

**Tests:**
- Unit: share ≥ 0.75 → siting halted, allocator interior-only,
  whitelist lifted.
- Unit: share < 0.75 → normal greedy.

**Exit:** halt behaviour verified.

---

## Phase 6 — Full-stack A/B soak

- A: vanilla AAAHogEx (`battle_active = false`).
- B: full QMTR stack (3.1+3.2+3.3+3.4+3.5+3.6+3.7).
- 20 runs each, 30 months.
- Metrics: win rate (target B ≥ 60%), territory share at month 30,
  time-to-75%, cash trajectory, pause-cycle counts, sweep-crash counts.

**Exit:** B ≥ 60% win rate; territorial play visibly distinct.

---

## Phase 7 — Knob tuning iteration

- A/B suboptimal → tune `α`, `β`, `cash_floor`, `grace_pause_months`,
  `surrender_cash_floor`. Re-run reduced-cell A/B.
- Document chosen knobs in `design/stage3.7_notes.md`.

**Exit:** stable knob set.

---

## Phase 8 — Concept doc updates + handoff

- Update concept §6 if any locked assumption proves wrong (surface,
  don't silently amend).
- Update `design/stage2_ai.md` §3 — interface complete.
- Write `design/stage3.7_notes.md`.
- Hand off to 3.8 (exit + cleanup).

---

## Reference index

- `ai/quartermaster-ai/battle.nut` — allocator + surrender + halt.
- `ai/quartermaster-ai/config.nut` — `surrender_cash_floor`, knobs.
- `design/stage3.0_notes.md` — seam map.
- Concept §6 #4, #9, #10, #12, #13; §S2-3.

---

## Out of scope for 3.7

- **Endgame phases — DELETED by #9. Do not implement.**
- **Loan-override — moot (no loans, §11). Do not implement.**
- Stage 3 exit verification — 3.8.
- Multi-mode targeting, AI mode write-back — Stage 3.
- Co-op multiplayer AI — out of project scope.
