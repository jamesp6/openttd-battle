# Stage 2.0 — Combat-mechanic sandbox (single-cargo pulse model)

> 2.0 implements the §S2-3 pulse formula, §S2-4 monthly sequence,
> and §S2-2 M2 transition rules in the existing Stage 1 GS.
> No AI yet. Two-company harness uses scripted MATE deliveries to
> drive the system. Soak-rig matrix runs sweep `pulse_constant_k`
> and `pulse_auto_range` knobs.
>
> Single human company OR two scripted companies. AI work waits
> for 2.4+.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §S2-1..S2-9 (Stage 2 territory + combat
>   locks 2026-06-04)
> - `design/concept.md` §11 "Stage 2 scope reduction (2026-06-04)"
> - `design/stage1.10_tasks.md` — task-file template
> - `mod/gs/main.nut` — existing monthly tick, claim matrix
> - `mod/gs/config.nut` — knob conventions
>
> **Stage 2.0 scope:**
> 1. Pulse damage formula `min(int(MATE_delivered × 10 / d), MATE_delivered / 2)`.
> 2. Per-Outpost monthly `MATE_delivered` tally.
> 3. Pre-pulse eligibility filter (target stockpile > 0).
> 4. Auto-target = nearest eligible enemy Outpost within range 40.
> 5. Simultaneous damage application; stockpile clamp at 0.
> 6. Same-month radius recompute → claim matrix → M2 transitions.
> 7. Scripted scenarios verify each step.

---

## Locked decisions (carried from concept §S2)

- **Single cargo** = MATE. Same flow tops up stockpile AND fuels pulse.
- **Single targeting mode** = `nearest`. No mode-write storage in 2.0.
- **Range cap** = `Config.pulse_auto_range = 40` (Chebyshev).
- **Distance metric** = Chebyshev.
- **Constant** = `Config.pulse_constant_k = 10`.
- **Cap** = `T_alloc / 2`.
- **Eligibility** = enemy stockpile > 0 (pre-pulse).
- **Simultaneous damage**: compute all pulses against pre-pulse
  stockpiles; apply all damages after all computed.
- **Monthly sequence** per §S2-4 (steps 1–7).

---

## Phase 0 — Prerequisites

- Stage 1 GS + NewGRF currently shipping, soak-stable.
- Existing `MainGS` monthly tick + claim matrix wiring confirmed
  working (Stage 1.10 outcomes:34-43).
- `GSIndustry.GetLastMonthSupplyDelivered` (or equivalent — verify
  exact API; may need `GetLastMonthProductionWaiting` for input
  cargo accepted state) is the source for `MATE_delivered` per
  Outpost per month.
- Two-company harness available via `@requires-company:2` per
  `testing/scenarios/_runner/`.

---

## Phase 1 — `MATE_delivered` per-Outpost tally

- Add per-Outpost monthly-tally storage to GS state: `outpost_mate_in[iid] = X`.
- Reset to 0 at month start (or at month-end after consumption).
- Increment via `ScriptEventIndustryReceivedCargo` if available, else
  poll `GetLastMonthSupplyDelivered` at month-end.
- Save/load: per concept §S2 D-rule, rebuild on first post-load
  tick — no persistence needed.

**Tests:**
- `s2.0_mate_tally.nut` — deliver 200 MATE to an Outpost, assert
  `outpost_mate_in[iid] == 200` at month-end.

**Exit:** tally matches delivered tonnage within 1-tick rounding.

---

## Phase 2 — Auto-target = nearest eligible enemy

- Implement `FindNearestEligibleEnemy(outpost_iid)`:
  - Iterate all Outposts of all other companies.
  - Filter: `GSIndustry.GetStockpiledCargo(target_iid, MATE) > 0`.
  - Filter: Chebyshev distance ≤ `Config.pulse_auto_range`.
  - Return min-distance target (deterministic tie-break: lower
    industry id wins).

**Tests:**
- `s2.0_target_pick.nut` — two enemy Outposts, both stocked,
  one closer; assert closer wins.
- One enemy at d > 40; assert no target (returns -1).
- One enemy at d ≤ 40 with stockpile 0, one at d > 40 with
  stockpile > 0; assert no target.

**Exit:** all five edge cases pass.

---

## Phase 3 — Pulse formula

- Implement `ComputePulseDamage(t_alloc, d)`:
  - Return `min(int(t_alloc * Config.pulse_constant_k / d), t_alloc / 2)`.
  - Integer math; truncate toward zero.

**Tests:**
- `s2.0_formula.nut` — table-driven: (T=200, d=5) → 100; (T=200, d=20)
  → 100; (T=200, d=40) → 50; (T=200, d=100) → 20; (T=0, d=5) → 0.

**Exit:** formula matches all table rows.

---

## Phase 4 — Simultaneous damage application

- In monthly tick, after building `pending_damage[target_iid] += pulse`
  table for every (attacker, target) pair, apply ALL damages after
  all computations.
- For each defender: `new_stockpile = max(0, current_stockpile - sum_incoming_damage)`.
- Implement via `GSIndustry.SetCargoWaiting(...)` or whatever the
  current Stage 1 stockpile-write API uses (check `mod/gs/main.nut`).

**Tests:**
- `s2.0_simultaneous.nut` — two Outposts A and B targeting each
  other with equal Troops; assert symmetric stockpile drain. No
  first-mover advantage detectable.
- Stockpile clamp at 0: drain exceeding stockpile leaves it at 0,
  not negative.

**Exit:** simultaneity holds in scripted tests.

---

## Phase 5 — Radius recompute + claim matrix + M2 transitions

- After damage application: recompute every Outpost's radius via
  existing §11 formula (no formula change — just re-run on
  updated stockpile).
- Rebuild claim matrix from new radii (existing `BuildClaimMatrix`
  helper).
- Apply M2 transition rules per §S2-2 to update `ownership_matrix`:
  - Implement transition table as a single function.
  - Use seeded `GSBase.RandRange` for >1-claimant tiebreaks.

**Tests:**
- `s2.0_m2_neutral_to_owned.nut` — single Outpost radius covers
  fresh tile; assert tile owned by that player.
- `s2.0_m2_sticky.nut` — Outpost owned tile, then Outpost
  destroyed (stockpile 0 + no Troops → radius 0); assert tile
  STAYS owned by previous (no revert).
- `s2.0_m2_contest_random.nut` — two Outposts both claim tile;
  run two seeds, assert different winners → confirms tie-break
  uses RNG.

**Exit:** M2 sticky behaviour observable in scripted tests.

---

## Phase 6 — End-to-end pulse pipeline

- Wire phases 1-5 into the existing monthly-tick sequence per
  §S2-4:
  1. Sum MATE deliveries (already in Stage 1 from
     `GetLastMonthSupplyDelivered`).
  2. Compute pulses against pre-pulse state.
  3. Apply damages simultaneously.
  4. Recompute radii.
  5. Rebuild claim matrix.
  6. Apply M2 transitions.
  7. (foreign-infra sweep — implemented in 2.3, no-op stub here)
- Sequence is deterministic and replay-safe.

**Tests:**
- `s2.0_e2e_attack.nut` — two-company harness:
  - Company 0 Outpost A, well-stocked, receives 1000 MATE/month.
  - Company 1 Outpost B (defender), starting stockpile 1000.
  - After 1 month: assert B stockpile < 1000 (damaged).
  - After ~6 months continuous attack: assert B stockpile = 0
    AND B's claimed tiles still owned by B (sticky).
- `s2.0_e2e_symmetric.nut` — two Outposts trading pulses;
  assert symmetric drain.

**Exit:** end-to-end pulse pipeline green in `ottd-test`.

---

## Phase 7 — Soak rig matrix runs

- Submit ad-hoc batch with config matrix sweeping:
  - `pulse_constant_k` ∈ {5, 10, 15, 20}
  - `pulse_auto_range` ∈ {20, 40, 60}
  - Fixed seed; 5 matches per cell.
- Inspect `soak_balance` Postgres for desync, AI deadlock, runaway.
- Document playable ranges in `design/stage2.0_notes.md`.

**Exit:** matrix completes without desync; one or more (k, range)
cells deemed "playable" per qualitative review.

---

## Phase 8 — Concept doc updates + handoff

- Update `design/concept.md` §S2-3 if formula tuning suggests
  default change.
- Write `design/stage2.0_notes.md` with observed playable ranges,
  any formula refinements, soak findings.
- Hand off to 2.1 (spike) — 2.0 + 2.1 land in parallel sessions
  since they are independent.

---

## Reference index

- `mod/gs/main.nut` — `MainGS::MaybeProcessMonth` line ~2998.
- `mod/gs/config.nut` — new knobs `pulse_constant_k`,
  `pulse_auto_range` (+ keep `grace_months`, `victory_tile_ratio`).
- `testing/scenarios/_runner/` — harness for new s2.0_*.nut tests.
- `testing/soak-rig.md` — matrix submit pattern.
- Concept locks: §11 "Stage 2 territory + combat locks
  (2026-06-04)", §S2-3 formula, §S2-4 monthly sequence, §S2-2
  transitions.

---

## Out of scope for 2.0

- AI implementation — 2.4+.
- Foreign-infrastructure sweep — 2.3.
- Win condition wiring — 2.2.
- Targeting mode UI — Stage 3 polish.
- Outpost size tiers — Stage 3 polish.
- Sign channel — 2.5.
