# Stage 1.4 — implementation notes

Session date: 2026-05-21. Mod-only stage (no `src/` changes).

## Decisions locked this session

- **Cargo rename MILS → MATE (Materiel).** Closes backlog #70. Defense
  cargo label is now `MATE`. Breaks `stage-1.3-prototype` save
  compatibility (cargo lookup by label) — accepted, pre-release.
- **Offense cargo = TRPS (Troops).** Passenger-class, NOT stockpiled.
- **Manufacturing chain (concept §11, decided, implemented in Stage 1.5):**
  Munitions Works converts inputs → single `MILSUP`. Ratios coal/oil/
  iron/grain/livestock/lumber ×1, Goods ×2, Steel ×4 — all GS knobs,
  immediate per-delivery conversion, grouped Raw/Goods/Steel in window.
  NOT built in 1.4. Split of MILSUP→Defense/Offense remains a Stage-4
  open question (concept.md §Open Questions).
- **Troops tracking = GSCargoMonitor** (`GetIndustryDeliveryAmount`,
  keep_monitoring=true, polled once/month in `GatherOutposts`). NewGRF
  drains TRPS buffer to 0 on arrival; monitor still counts deliveries.
  Race-free, no overflow.
- **Display split (option A).** NewGRF industry window shows Materiel %,
  defensive radius, altitude bonus, both dormant altitude multipliers
  (all NewGRF-knowable). Troops-this-month + offensive radius are
  GS-only (cargo-monitor state) → appended to the Outpost **label sign**:
  `Red-3  T:120 ->+11t`.

## What landed

NewGRF (`outpost.nml`, `lang/english.lng`):
- `MATE` cargo (renamed from MILS) + new `TRPS` cargo (passenger class,
  orange, vanilla passenger icon placeholder).
- Outpost accepts both MATE and TRPS (tile `accepted_cargos` + industry
  `cargo_types`).
- `produce_outpost_arrival` drains all incoming TRPS to 0 each arrival.
- `[TEST] Troops Cheat Plant` (mirror of Materiel cheat plant; remove
  with #64).
- Steel-wagon refit now allows MATE + TRPS.
- `extra_text_industry` reworked to 9 registers (added two altitude-level
  pops for the dormant multiplier lines).
- GRF version 6 → 7.

GS (`main.nut`, `config.nut`, `info.nut`):
- `FindOffenseCargo` (TRPS); `FindDefenseCargo` now matches MATE.
- `_isqrt` integer sqrt helper (deterministic, no float/sandbox issue).
- `DefenseAbsorptionMultiplier` / `OffensePulseMultiplier` — live but
  DORMANT (scale zero inputs until Stage 2). Gate = Materiel stockpile>0.
- `GatherOutposts`: polls monitor, computes
  `offensive_component = floor(k * isqrt(troops))`, applies LAST month's
  component (one-month delay), stores this month's for next month.
  `radius = def_component + offensive_component + altitude_bonus`.
  Offense suppressed during grace.
- `BuildLabelText` appends troops/offense readout.
- `LogOutpostInventory` prints offense + multiplier diagnostics.
- New config knobs: `radius_offense_k=1.0`, `defense_alt_coef=0.05`,
  `offense_alt_coef=0.10`.
- Save/Load persist `outpost_offense_component` +
  `outpost_troops_last_month`.
- GS info version 5 → 6.

## Validation done

- `nmlc` compiles clean on the Mac (only pre-existing constant-return
  warnings). Cargo items 2/64, registers 25/127.
- Brace/paren/bracket balance OK on `main.nut`. No standalone Squirrel
  checker available — GS not runtime-tested yet.

## Pending / not done

- **Phase 6 playtest** — needs a VM build (no local OpenTTD build per
  CLAUDE.md). Verify: TRPS deliverable, radius grows month AFTER delivery
  per sqrt curve, label sign shows `T:n ->+r`, multipliers show dormant
  in the industry window, k=1.0 feel (100→+10, 400→+20, 900→+30),
  one-month-delay UX readability.
- **concept.md terminology** still says MILS / "Military Supplies" in
  ~15 places — flag for a concept session to rename to Materiel/MATE +
  record the TRPS=Troops Offense decision.
- Verify GSCargoMonitor window behaviour across save/load in playtest
  (engine-persisted; first post-load poll assumed to resume).

## Phase 6 playtest feedback — applied (2026-05-22)

Phases 1–5 passed. Phase 6 reworked the Outpost readout:

- **Full readout now lives in the Outpost industry window** (NewGRF
  more-text), not the label sign. Label sign reverted to bare
  `Colour-N`. Achieved by:
  - Troops NO LONGER drained on arrival — they accumulate in the
    incoming buffer = live monthly tally the window reads.
  - `produce_256_ticks` → new `sw_outpost_periodic` switch detects the
    calendar-month rollover via `current_month` + industry perm
    register 0x01, snapshots the ended month's Troops total into perm
    0x02 (one-month-delay source for the offensive component), and
    zeroes the Troops buffer.
  - Offensive component computed NewGRF-side from perm 0x02 via a
    sqrt-free threshold ladder = `floor(0.1*sqrt(troops))`
    (n at troops ≥ 100·n²), gated on Materiel > 0.
- **Offense coefficient k: 1.0 → 0.1** (`radius_offense_k`). 100 troops
  → +1 tile, 400 → +2, 900 → +3, 2500 → +5. Ladder in `outpost.nml`
  and `k` in `config.nut` MUST stay in sync (both edited).
- **Offense now requires Materiel stockpile > 0** — GS `off_applied`
  gate + NewGRF display gate.
- **Window layout** (final):
  `Materiel stored: X (Y%)` / `Troops ready for deployment: N` /
  blank / `Outpost radius of influence:` / `  Outpost is active:
  TRUE|FALSE` (= Materiel>0) / `  Defensive component: D / 20 tiles` /
  `  Offensive component: O tiles` / `  Altitude bonus: +A (level L)` /
  `  Total: T tiles` / blank / `Damage received last month: 0 tons of
  materiel` / `Damage dealt last month: 0 tons of materiel`.
- Materiel % is now of the **cap (1000)**, not the radius plateau.
- TWO string variants (`STR_OUTPOST_MORE_TEXT_ACTIVE/INACTIVE`) toggle
  the TRUE/FALSE line.
- Troops cargo unit string reworded to "N troops ready for deployment".
- **Dropped from the window:** the two dormant altitude-multiplier
  lines (helpers still live in GS, just not displayed).

### Caveats / known limits

- **Damage lines are static 0** — no combat until Stage 2. When damage
  lands it cannot reach the NewGRF window without an engine bridge
  (GS can't write industry perm storage); revisit at Stage 2.
- The engine's **own** cargo-acceptance line (separate from our panel)
  still shows raw "X tons of materiel" / "N troops…" — engine template,
  not NewGRF-rewordable. Verify in playtest whether the duplicate reads
  oddly.
- Offensive component is computed **twice** (NewGRF display ladder + GS
  authoritative `0.1*isqrt`). Same formula, but a tuning change must
  touch both files.
- NewGRF month-snapshot (first periodic fire after rollover) and GS
  GSCargoMonitor poll (month-end) may differ by a few ticks → cosmetic
  display-vs-radius skew at month boundaries only.

### Re-test after this rework

- [ ] Window shows the new layout; `Outpost is active` flips FALSE when
      Materiel hits 0.
- [ ] Troops tally climbs as you deliver, resets to 0 at month start.
- [ ] Offensive component appears the month AFTER delivery, follows
      0.1·√ ladder (100→+1, 400→+2, 900→+3), and drops to 0 when
      Materiel is 0.
- [ ] Total = Defensive + Offensive + Altitude.

## Final state — APPROVED (2026-05-22)

All re-test items above passed. Further window tweaks applied + approved:

- **Window layout (final):**
  ```
  Materiel stored: X (Y%)            <- Y = % of plateau (250); 1000 = 400%
  Troops ready for deployment: N     <- live in-month tally

  Outpost radius of influence:
      Outpost is active: TRUE        <- = Materiel > 0
      Defensive component: D / 20 tiles
      Offensive component: O tiles
      Altitude bonus: +A (level L)
      Total: T tiles

  Damage received last month: 0 tons of materiel
  Damage dealt last month: 0 tons of materiel
  ```
  Radius lines indented 4 spaces. When inactive the status line reads
  `Outpost is active: FALSE for N months` (N = consecutive inactive
  months, tracked in NewGRF perm register 0x03).
- **Offense coefficient k = 0.1** (was 1.0): 100 troops → +1 tile,
  400 → +2, 900 → +3, 2500 → +5.
- **"waiting" suppressed** (the engine cargo line, not mod-rewordable):
  cargo unit strings padded with 40 `{NBSP}` (pushes "waiting" off the
  clipped single-line `DrawString`, industry_gui.cpp:915) AND end with
  `{SILVER}` so any residual is low-contrast. Ellipsis on the cargo
  line is the expected side effect, accepted. "Requires:" can NOT be
  hidden mod-side (standalone engine `{BLACK}` line) → backlog #74,
  fork stage.

### Bug fixed during Phase 6 tweaks

- **Huge component numbers in the ACTIVE window variant.** Cause: the
  ACTIVE string used one `{SKIP}` to consume the inactive-months arg,
  but `{COMMA}` is a 4-byte stack value and `{SKIP}` advances only
  2 bytes → 2-byte misalignment → every later `{COMMA}` read garbage.
  Fix: `{SKIP}{SKIP}` (skip the full 4 bytes). GS radius math was
  always correct (border drew right); this was display-only.

### Two-place duplication to remember when tuning

- Offensive component is computed in BOTH the GS
  (`(radius_offense_k * _isqrt(troops)).tointeger()`) and the NewGRF
  window (threshold ladder `troops >= 100*n^2`). Change `k` →
  change the ladder.

### Scripted test

- `testing/scenarios/s1.4.nut` asserts the offense config knobs, the
  `floor(0.1*sqrt(troops))` ladder at its boundaries, and the
  Materiel-gated altitude multipliers. Pure-logic (no funded-Outpost
  fixture needed). The applied radius + monthly Troops reset remain
  manual-only until the fixture-savegame work (scripted-tests.md §6).
