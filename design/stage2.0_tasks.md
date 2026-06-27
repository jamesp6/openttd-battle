# Stage 2.0 — Combat-mechanic sandbox (single-cargo pulse model)

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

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
> 5. **NewGRF production callback for drain (§S2-3a mod-scope mechanism — `prod_level` signal + `subtract_input`).**
> 6. GS-side simultaneous damage application via `SetProductionLevel` signalling.
> 7. Same-month radius recompute → claim matrix → M2 transitions.
> 8. Scripted scenarios verify each step.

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
- **Drain mechanism** = §S2-3a (NewGRF production callback +
  `SetProductionLevel` signal). NOT a `SetCargoWaiting` engine
  patch.
- **Drain quantum** = `Config.drain_quantum_mate = 9` MATE per
  `prod_level` step.
- **Drain sleep window** = `Config.drain_sleep_ticks = 300` ticks
  (≥ 1 NewGRF production callback fires per defender).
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

## Phase 4 — NewGRF callback for drain (S2-3a mechanism)

**⚠️ Mod-scope mechanism — NOT an engine patch.** `GSIndustry` has no
setter for accepted-cargo waiting (Stage 1.10 outcomes:32-45). Damage
is applied indirectly via the Outpost NewGRF's production callback,
signalled by GS through `GSIndustry.SetProductionLevel`. See
concept §S2-3a for the full mechanism.

NewGRF work (`mod/newgrf/warworks.nml` Outpost industry definition):

- Add 1-byte persistent storage `last_drain_signal` (default 0).
- Extend the production callback (already exists for the Outpost
  per §11):
  ```
  on production_callback:
    cur = prod_level
    if cur == 4 OR cur == last_drain_signal:
      last_drain_signal = cur
      return                                   # no drain
    drain = (cur - 4) * DRAIN_QUANTUM       # DRAIN_QUANTUM = 9
    subtract_input(MATE) = min(drain, accepted_MATE_waiting)
    last_drain_signal = cur
  ```
- `DRAIN_QUANTUM = 9` MATE per `prod_level` step (must match
  `Config.drain_quantum_mate` GS-side).
- Rebuild GRF via `nmlc -o warworks.grf warworks.nml`.

**Tests:**
- `s2.0_drain_grf_unit.nut` — manually set Outpost stockpile to
  500 MATE via deliveries, GS calls `SetProductionLevel(iid, 14)`
  (encodes drain = 90 MATE), sleep ≥ 300 ticks, GS resets to 4;
  assert stockpile dropped by 90 ± quantum.
- `s2.0_drain_idempotent.nut` — same as above but sleep long enough
  for 3 production callbacks; assert drain only applied once.
- `s2.0_drain_clamp.nut` — stockpile 50, drain signal encodes 500;
  assert stockpile floored at 0 (not negative).

**Exit:** NewGRF drain mechanism observable in scripted tests.

---

## Phase 5 — Simultaneous damage application via S2-3a

GS-side wiring of the drain mechanism:

- In monthly tick, build `pending_damage[target_iid] += pulse_damage`
  table for every (attacker, target) pair against PRE-pulse
  stockpiles.
- After ALL pulses computed (no defender's stockpile mutated yet):
  - For each defender with `pending_damage[iid] > 0`:
    - `signal = 4 + min(124, ceil(pending_damage[iid] / Config.drain_quantum_mate))`
    - `GSIndustry.SetProductionLevel(iid, signal)`
- `GSController.Sleep(Config.drain_sleep_ticks)` — default 300.
- After sleep: for each defender that received damage this month:
  - `GSIndustry.SetProductionLevel(iid, 4)`

**Tests:**
- `s2.0_simultaneous.nut` — two Outposts A and B targeting each
  other with equal MATE deliveries; assert symmetric stockpile
  drain after the monthly tick. No first-mover advantage.
- `s2.0_clamp.nut` — drain exceeding stockpile leaves it at 0,
  not negative (engine-floored by `subtract_input`).
- `s2.0_multi_attacker.nut` — three attackers pulse same defender;
  assert defender drained by sum of all incoming.

**Exit:** simultaneity holds; multi-attacker sums correctly; clamp
verified.

---

## Phase 6 — Radius recompute + claim matrix + M2 transitions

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

## Phase 7 — End-to-end pulse pipeline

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

## Phase 8 — Soak rig matrix runs

- Submit ad-hoc batch with config matrix sweeping:
  - `pulse_constant_k` ∈ {5, 10, 15, 20}
  - `pulse_auto_range` ∈ {20, 40, 60}
  - Fixed seed; 5 matches per cell.
- Inspect `soak_balance` Postgres for desync, AI deadlock, runaway.
- Document playable ranges in `design/stage2.0_notes.md`.

**Exit:** matrix completes without desync; one or more (k, range)
cells deemed "playable" per qualitative review.

---

## Phase 9 — Concept doc updates + handoff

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
- Targeting mode UI — Stage 4 polish.
- Outpost size tiers — Stage 4 polish.
- Sign channel — 2.5.
