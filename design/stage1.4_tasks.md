# Stage 1.4 — Troops mechanic + altitude multipliers

> Add **Troops** as a second front-line cargo. Outposts accept both
> Materiel and Troops. Troops is consumed each month (excess wasted)
> and extends the Outpost's territory radius via the sqrt-curve
> formula from §11. Land the two altitude multipliers — Materiel
> absorption ×(1 + 0.05 × altitude_level) and Troops pulse
> ×(1 + 0.10 × altitude_level) — alongside, both gated on
> stockpile > 0. Update the industry-window display to show the
> full radius formula including the altitude term wired in 1.2.
>
> **No enemy exists yet at this stage** — pressure projection (the
> Troops → enemy Materiel draining) is Stage 2.x work. At Stage 1.4
> the player can still see Troops's effect because it extends their
> own Outpost's radius, letting them "deploy forward" into neutral
> territory. The two multipliers land here as live functions but stay
> dormant until S2 wires the inputs (pressure for the Materiel
> multiplier, enemy-targeted pulses for the Troops multiplier).
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §11 — "Two front-line cargoes," "Outpost
>   territory radius — dynamic," "Altitude bonus" entries (with
>   particular attention to `defense_multiplier`, `offense_multiplier`,
>   `radius_bonus`, `alive_threshold`)
> - `design/concept.compressed.md` — `cargoes.offense`,
>   `offensive_component`, `altitude_bonus.defense_multiplier`,
>   `altitude_bonus.offense_multiplier`, `radius_formula.with_altitude`
> - `design/stage1.3_notes.md`
>
> **Stage 1.4 scope:**
> - Define Troops cargo in NewGRF
> - Outpost accepts both Materiel and Troops
> - Production callback drains Troops to 0 at month-end (excess
>   wasted)
> - GS reads month's Troops delivery and computes
>   `offensive_component = k × sqrt(delivered)`
> - Altitude radius-bonus term from 1.2 stays in (no change needed);
>   the full radius formula is now
>   `defensive_component + offensive_component + (altitude_level if stockpile > 0 else 0)`
> - Materiel absorption multiplier `1 + 0.05 × altitude_level` —
>   stockpile-gated; lands as live code, applied dormant (no
>   pressure inputs until S2)
> - Troops pulse multiplier `1 + 0.10 × altitude_level` —
>   stockpile-gated; lands as live code, applied dormant (no
>   enemy targeting until S2)
> - Industry window shows defensive component, offensive component,
>   altitude bonus, predicted next-month total, plus the dormant
>   multiplier values for diagnostic clarity
>
> Single company. No enemy. No pressure projection.

---

## Phase 0 — Prerequisites

- [ ] Stage 1.3 complete and tagged. Vanilla fund flow works,
      flat-3×3 slope check is in, terraform budget configured,
      voluntary demolish wired.
- [ ] Confirm the production callback path in
      `src/newgrf_industries.cpp` handles per-cargo
      `subtract_input` values independently. Sanity check before
      relying on it for the wasted-excess rule.
- [ ] Re-read concept §11 `altitude_bonus.alive_threshold` — the
      gate is **stockpile strictly > 0**. One unit unlocks the
      full altitude bonus (radius +N + pulse multiplier); on/off
      cliff, no P×cap gate, no fractional ramp. This is different
      from the `defensive_component` plateau which scales linearly
      0→20 across stockpile 0→P×cap.

## Phase 1 — Troops cargo definition

- [ ] In `warworks.nml`, define a new cargo `TRPS`. Distinct
      colour from Materiel (recommend a yellow / orange). Same
      class decisions as Materiel.
- [ ] Add TRPS to the Outpost's accepted-cargo list. Compile
      and verify Outposts now accept both cargoes.
- [ ] Provide a placeholder Troops source (same pragmatism as
      Stage 1.2 used for Materiel — recolour a vanilla industry or
      use a refit hack). Real Troops source (Barracks) lands in
      Stage 1.5.

## Phase 2 — End-of-month draining (Troops)

The rule: whatever Troops was delivered during month N is
consumed at month-end. Excess is wasted (nothing carries over).

- [ ] In `warworks.nml`, set the production callback's
      `subtract_input[TRPS]` to equal the current `waiting`
      for TRPS — i.e. drain to zero each monthly tick. Verify
      in-game that after a monthly tick the Troops stockpile
      shows zero regardless of how much was delivered.
- [ ] In `mod/gs/main.nut`, BEFORE the drain fires, read the
      month's Troops via `GetStockpiledCargo(industry, TRPS)`.
      Cache this per-Outpost as `last_month_offense`. This is the
      value the radius formula will use NEXT month.
- [ ] Confirm the cap-less Troops behaviour from §11
      (`cargoes.offense.per_outpost_monthly_cap: NONE`): no
      maximum monthly delivery, no clamp, no waste-at-cap
      mid-month. The drain fires once at month-end and resets to
      zero.

## Phase 3 — Offensive component of radius

- [ ] Add knob `radius_offense_k` in the GS, default 0.1 (current tuning; explicit playtest knob — important lever but must not be overpowered).
- [ ] In the monthly radius recomputation, extend the formula
      from Stage 1.2's `defensive_component + altitude_term`:
  - `defensive_component = 20 × min(1, stockpile_defense / (P × cap))` (from 1.2)
  - `offensive_component = floor(k × sqrt(last_month_offense))`
  - `altitude_term = altitude_level if stockpile_defense > 0 else 0` (from 1.2)
  - `radius = defensive_component + offensive_component + altitude_term`
- [ ] Apply the timing rule: Troops delivered in month N affects
      radius in month N+1. Materiel affects radius immediately
      (already the case from Stage 1.2). Altitude bonus refreshes
      monthly from current stockpile state (gated on
      stockpile > 0; from 1.2).
- [ ] Test by delivering varying amounts of Troops to a single
      Outpost over several months. Confirm the radius grows the
      month AFTER the delivery.

## Phase 4 — Altitude multipliers (dormant code)

Both multipliers land here as live GS functions. They are applied
to game state that arrives in Stage 2.x (Materiel absorption
against pressure; Troops pulse magnitude against enemy targets).
At Stage 1.4 the inputs are zero — no pressure, no enemy pulse —
so the multipliers compute correctly but multiply zero. Implement
them now so 1.4 freezes the formulas; S2 wires the inputs.

- [ ] Add helper `DefenseAbsorptionMultiplier(outpost)`:
      - If `stockpile_defense <= 0`: return 1.0 (no bonus).
      - Else: return `1.0 + 0.05 × altitude_level`.
      - Example: altitude 5 with positive stockpile → 1.25.
      - Example: altitude 15 → 1.75 (per §11 worked example,
        cap 1000 × 1.75 → "effective resilience" 1750).
      - Knob: the 0.05 coefficient is the `defense_alt_coef`
        knob, default 0.05.
- [ ] Add helper `OffensePulseMultiplier(outpost)`:
      - If `stockpile_defense <= 0`: return 1.0 (no bonus — the
        gate is Materiel stockpile, not Troops delivery, per §11
        `alive_threshold`).
      - Else: return `1.0 + 0.10 × altitude_level`.
      - Example: altitude 5 stocked → 1.5.
      - Example: altitude 5 starved → 1.0.
      - Knob: the 0.10 coefficient is the `offense_alt_coef`
        knob, default 0.10.
- [ ] Annotate both helpers with comments noting that they are
      called dormant in 1.4 — the inputs they scale are zero in
      single-player. Stage 2.x will plug pressure into Materiel
      absorption and enemy-targeted pulse magnitude into Troops
      pulse, at which point these helpers light up.
- [ ] No new in-game test for Phase 4 beyond verifying the
      helpers return correct values from a throwaway test fixture
      (e.g., compute against a manually-staged Outpost at
      altitude 5 with stockpile 1).

## Phase 5 — Industry-window display update

The Outpost's industry window must show the full radius formula.
At Stage 1.4 that means defensive component, offensive component,
altitude bonus, predicted next-month total, plus the two
multiplier values (even though they're dormant — they're useful
diagnostic clarity for the player on hilltop Outposts).

- [ ] Update `CBID_INDUSTRY_WINDOW_MORE_TEXT` to show:
      - Materiel stockpile: X / Y (Z%)
      - Materiel radius component: D tiles
      - Troops delivered this month: O units
      - Predicted Troops radius next month: floor(k × sqrt(O)) tiles
      - Altitude: A (footprint corner height H)
      - Altitude radius bonus: +A tiles (active iff stockpile > 0)
      - Total predicted radius next month: D + floor(k × sqrt(O)) + A
      - Current radius (effective this month): the value
        computed from this month's defensive component + LAST
        month's offensive component + altitude term
      - Materiel absorption multiplier: 1 + 0.05 × A
        = M_def (dormant until S2)
      - Troops pulse multiplier: 1 + 0.10 × A = M_off
        (dormant until S2)
- [ ] At minimum, the player must be able to read:
      - what they delivered this month,
      - what they're projected to get for it next month,
      - whether the altitude bonus is active (stockpile > 0),
      - the multiplier values for the hilltop they chose.
- [ ] Stage 1.2's text-builder helper should be extended cleanly
      — no string surgery, just additional lines.

## Phase 6 — Playtest the curve

- [ ] Sandbox: starter Outpost with full Materiel at altitude 0.
      Deliver different amounts of Troops over a few months.
      Watch the radius grow per the sqrt curve.
- [ ] Specifically check:
  - Does k=0.1 feel right? At 100 Troops → +1 tile. At 400 →
    +2. At 900 → +3, 2500 → +5. Does the curve reward investment
    proportionally to player effort?
  - Is the one-month delay readable? Players who deliver
    Troops expecting immediate effect will be confused. Watch
    the UX.
  - Test the edge: deliver 0 Troops for a month. Radius drops
    back to the defensive component + altitude term only. Is
    that visible enough as feedback?
- [ ] Re-test the altitude radius bonus from 1.2 now that
      Troops is in the mix:
  - Build a high-altitude Outpost (post-Stage-1.3 the player
    can terraform to height 5+ and fund there). Confirm
    `radius = defensive + offensive + altitude` when stocked.
  - Drain Materiel to zero. Confirm `radius = offensive` only
    (the altitude term drops out per the stockpile gate, even
    though the Outpost building remains).
  - Re-deliver one unit of Materiel. Confirm the altitude term
    re-appears immediately on the next monthly tick (the
    `alive_threshold` cliff at stockpile > 0).
- [ ] Note findings in `design/stage1.4_notes.md`.

## Phase 7 — Hand-off prep

- [ ] Tag the build (`stage-1.4-prototype`).
- [ ] Surface anything that suggests the formula should change
      (e.g., sqrt feels too flat, linear would feel better — but
      we deliberately picked sqrt; reconsider only with strong
      evidence).
- [ ] Surface anything about the dormant multipliers that needs
      to be flagged for S2 — especially if Phase 4's annotations
      need clarification.

---

## Reference index

| Doc / file | Why |
|---|---|
| `design/concept.md` §11 | Radius formula (with altitude), Troops semantics, altitude multipliers |
| `design/concept.compressed.md` | `cargoes.offense`, `offensive_component`, `altitude_bonus` keys |
| `design/stage1.2_tasks.md` | Materiel component + altitude radius-bonus prototype |
| `design/stage1.3_tasks.md` | Vanilla fund flow, flat-3×3 slope check (precondition for altitude play) |
| `src/newgrf_industries.cpp` | Production callback per-cargo `subtract_input` |
| `src/script/api/script_industry.hpp` | Cargo getters |
| `src/script/api/script_tile.hpp` | `GetCornerHeight` for altitude (reuse 1.2's helper) |

## Out of scope for Stage 1.4

- Troops → enemy Materiel pressure projection (Stage 2.x — wires
  the Materiel absorption multiplier from Phase 4)
- Enemy-targeted pulse magnitude (Stage 2.x — wires the Troops
  pulse multiplier from Phase 4)
- Targeting modes (Stage 2.3)
- Sign labels with targeting display (Stage 2.3)
- Real Troops production chain — Barracks (Stage 1.5)
- Anything that depends on a second company (Stage 2.x)
