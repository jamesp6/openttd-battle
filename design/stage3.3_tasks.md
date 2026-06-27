# Stage 3.3 — AI decision primitives (utility, prioritise, gating)

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> Algorithm-side of the battle layer. Defines `UtilityScore`,
> `PrioritiseTarget`, `ShouldGateVehicle`. No mode-manager
> integration yet — that's 3.4. Unit-style verification only.
>
> **CONFORMS TO §6 AI locks (2026-06-18).** This doc was rewritten
> 2026-06-19 after the 14 §6 locks landed. The old composite-weight
> utility (C1–C4) is REPLACED by pure-territory-maximise (#1).
> Pure-pause gating REPLACED by hybrid pause-then-sell (#6) +
> any-priority-bump reactivation (#12).
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §6 "AI implementation approach" locks #1
>   (utility), #6 (gating), #12 (reactivation) — **immutable inputs**
> - `design/concept.md` §S2-1..S2-7
> - `design/stage3.0_notes.md` — AAAHogEx seam map
> - `design/stage3.2_tasks.md` — skeleton consumed here
>
> **Stage 3.3 scope:**
> 1. `UtilityScore` = projected own tile count (#1, pure territory).
> 2. `PrioritiseTarget(cargo)` for MATE.
> 3. `ShouldGateVehicle(vehicle)` — hybrid pause-then-sell (#6).
> 4. Paused-vehicle reactivation rule (#12).
> 5. Per-company `battle_paused` AIGroup + `paused_since_month`.
> 6. Persist gating state; unit-style tests.

---

## Locked decisions (from §6 2026-06-18 — immutable)

- **#1 Utility = pure territory-maximise.** Scalar score for any
  candidate action = *projected own tile count at next monthly
  tick*. NO explicit damage weight. Pulses instrumental: a pulse
  scores positive only if the resulting enemy-radius reduction
  frees tiles the AI's own claim ring will occupy that month.
  Out-of-reach pulse = score 0. Composite C1–C4 weights REMOVED.
- **#6 Gating = hybrid pause-then-sell.** Pause → `battle_paused`
  AIGroup + `StartStopVehicle`; record `paused_since_month`.
  Promote to sell when `current_month − paused_since_month ≥
  grace_pause_months` (default 3). Sell reuses AAAHogEx
  `sell_vehicles` + `SendVehicleToSellToDepot`.
- **#12 Reactivation = any priority bump.** If route's target
  Outpost is allocated MATE this BattleScan (any reason), reactivate
  regardless of pause age. If target `logical_owner != self`
  (captured per #11), sell immediately, bypass grace. Else stays
  paused; sell promotes at grace expiry.
- **`grace_pause_months`** knob default 3, in `ai/quartermaster-ai/config.nut`.
- BattleStrategy = single decision authority; drives mode managers.

---

## Phase 0 — Prerequisites

- 3.2 skeleton green; `BattleScan` logging coherent.
- 3.1 sign reader populating `_outpost_view` (note: 3.1 schema may
  bump to OUTPOST3 pending the §14 (a)–(e) concept session; this
  doc reads whatever `_outpost_view` exposes).
- AAAHogEx-conformant save data path established in 3.2.

---

## Phase 1 — `UtilityScore` = projected own tiles (#1)

- `UtilityScore(candidate_action)` returns *projected own tile
  count at next monthly tick* if the action is taken.
- Implementation: apply the action to a hypothetical state, run the
  M2 projection (claim rings → transitions) one month forward,
  count own tiles. No weighted components.
- **Pulse scoring rule:** a pulse action scores `projected_own_tiles`
  only counting tiles the AI's own claim ring will actually occupy
  after the enemy radius drops. Pulse that drains an out-of-reach
  stockpile → score equals do-nothing (i.e. 0 gain). Damage-only
  behaviour must score 0.

**Tests:**
- Unit: manufactured state; candidate that frees reachable tiles
  scores higher than do-nothing.
- Unit: pulse draining out-of-reach enemy → score == do-nothing.
- Unit: monotone — more reachable freed tiles → higher score.

**Exit:** score = projected own tiles; out-of-reach pulse scores 0.

---

## Phase 2 — `PrioritiseTarget(cargo)`

- For MATE: defer to the frontier-first allocator (#4, lands in
  3.7) for *which* Outpost. At 3.3, primitive returns the
  lowest-stockpile own Outpost among those the allocator would
  feed; full frontier-first ordering arrives in 3.7.
- For non-MATE: fall through to AAAHogEx profit-based `CargoValuator`.
- Tiebreak: lower Outpost iid.

**Tests:**
- Unit: varying-stockpile Outpost set; assert selection.
- Edge: all above threshold → fall back to profit logic.

**Exit:** prioritisation deterministic.

---

## Phase 3 — `ShouldGateVehicle` — hybrid pause-then-sell (#6)

- For each AI-owned vehicle, identify served Outpost(s) via orders.
- Mark route no-longer-worth-running when: target dropped from
  frontier, OR target at cap with no projected demand, OR target
  lost (captured per #11).
- **Pause:** get/create per-company `battle_paused` AIGroup
  (`AIGroup.CreateGroup`); `AIGroup.MoveVehicle`; `StartStopVehicle`.
  Record `paused_since_month`. AAAHogEx `CheckRoutes` must gate out
  members of this group (no sell/reroute by vanilla path).
- **Promote to sell:** when `current_month − paused_since_month ≥
  grace_pause_months`. Reuse AAAHogEx `sell_vehicles` +
  `SendVehicleToSellToDepot`. No new sell logic.

**Tests:**
- Unit: worthless route → vehicle paused, `paused_since_month` set.
- Unit: advance past grace → vehicle promoted to sell list.
- Unit: `CheckRoutes` skips `battle_paused` members.

**Exit:** pause + grace-expiry sell both fire.

---

## Phase 4 — Reactivation rule (#12)

At each `BattleScan`, for every `battle_paused` vehicle:
- Target Outpost allocated MATE this month (any reason) →
  reactivate: `StartStopVehicle` resume, `MoveVehicle` back to
  original AAAHogEx group, clear `paused_since_month`.
- Target `logical_owner != self` (captured) → promote to sell
  immediately, bypass grace.
- Else → stay paused; grace-expiry sell per #6.
- Oscillation: accept one `StartStopVehicle` + `MoveVehicle` per
  flip. Add 2-consecutive-month hysteresis ONLY if soak shows flap.

**Tests:**
- Unit: paused target re-allocated → reactivated, group restored.
- Unit: paused target captured → sold immediately.
- Unit: paused target neither → stays paused until grace.

**Exit:** all three reactivation branches verified.

---

## Phase 5 — Persistence

- Save: `battle_paused` group id per company + per-vehicle
  `paused_since_month` integer.
- Load: absent group/field = "not paused" (pre-existing-save
  migration no-op).

**Tests:**
- Save mid-paused, reload, assert paused state + age intact.

**Exit:** state survives save/load.

---

## Phase 6 — Concept doc updates + handoff

- Write `design/stage3.3_notes.md` — observed gating behaviour,
  grace tuning.
- Hand off to 3.4 (siting + truck-mode application).

---

## Reference index

- `ai/quartermaster-ai/battle.nut` — extended here.
- `ai/quartermaster-ai/config.nut` — `grace_pause_months`.
- `design/stage3.0_notes.md` — seam map.
- Concept §6 #1, #6, #12; §S2-1.

---

## Out of scope for 3.3

- Frontier-first allocator full ordering (#4) — 3.7.
- Outpost siting (#2) — 3.4.
- Per-mode manager hooks — 3.4 + 3.5.
- Cargo cash-gated hybrid (#5) — 3.6.
- A/B soak vs vanilla — 3.5.
- AI mode write-back — Stage 4 polish.
