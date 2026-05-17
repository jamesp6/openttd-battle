# Stage 1.2 — Defense mechanic + continuous radius + altitude prototype

> Rename the placeholder cargo to **Defense**. Add a real stockpile
> cap of 1000 units for the v1 Medium 3×3 Outpost. Replace the fixed
> 20-tile radius with the continuous Defense-component formula from
> §11 of the concept doc. **No cliff rule** — stockpile and radius
> evolve continuously each monthly tick; no month-end depletion event.
> Add the altitude term to the radius formula so the system can be
> prototyped against placeholder cargo before the dual-cargo split
> arrives in Stage 1.4.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §11 — "Outpost territory radius — dynamic,"
>   "Defense cap per Outpost," "Supply-shortfall behaviour
>   (continuous)," and "Altitude bonus" entries
> - `design/concept.compressed.md` — `radius_formula`,
>   `defensive_component`, `defense_cap`, `supply_shortfall`,
>   `altitude_bonus` keys
> - `design/stage1.1_notes.md` if Stage 1.1 produced any sprite
>   refactor flags
>
> **Stage 1.2 scope:**
> - Cargo rename: GOODS placeholder → Defense (new NewGRF cargo)
> - Stockpile cap of 1000 units for the Medium 3×3 footprint
>   (knob: `defense_cap_units`, default 1000)
> - Continuous Defense-component radius formula
>   (`20 × min(1, stockpile / (P × cap))`) replacing the fixed
>   Stage 1 radius
> - **No cliff rule.** Stockpile drains continuously; radius
>   recomputes each tick; territory outside the new radius reverts
>   to neutral on the next tick; the Outpost building itself
>   persists at zero stockpile
> - Altitude radius-bonus prototype: `radius +altitude_level` when
>   stockpile > 0, where `altitude_level = max(0, tile_height - 1)`
>   from the Outpost's footprint corner height
> - Continuous-evolution playtest with the P knob (was the
>   "death-spiral" playtest in the pre-rewrite plan)
>
> Single company, single cargo (Defense only), no Outpost demolition
> mechanic yet (lands in 1.3), no Offense (lands in 1.4), no enemy
> (lands in 2.x).

---

## Phase 0 — Prerequisites

- [ ] Stage 1.1 complete and tagged. Sprites, signs, borders
      render properly.
- [ ] Skim `src/newgrf_industries.cpp` for the production callback
      path. Confirm the `ProdMultiHandling` flag and
      `subtract_input` mechanics from `CLAUDE.md` §13 Risk #2 are
      still as documented.
- [ ] Re-read concept §11 "Supply-shortfall behaviour" so the
      no-cliff behaviour is clear. The Outpost building always
      persists once placed; only the stockpile, radius, and
      territory derived from radius are dynamic.

## Phase 1 — Define Defense cargo

- [ ] In `outpost.nml`, define a new cargo `DEFENSE`. Choose a
      cargo class (PIECE GOODS or BULK), a colour (red / military
      khaki — tune later), and a cargo label suitable for industry
      window display.
- [ ] Replace the placeholder GOODS reference in the Outpost spec
      with DEFENSE. Confirm the Outpost still accepts cargo when
      deliveries arrive.
- [ ] At this stage, Defense is produced by some placeholder
      source. Use vanilla Goods-producing industry, refit
      deliveries via a dummy intermediate, OR simply set a vanilla
      Factory's output to DEFENSE in the NewGRF temporarily. The
      real production chain lands in Stage 1.5.

## Phase 2 — Stockpile cap

The Defense cap is the most important new constraint: deliveries
above 1000 units are wasted.

- [ ] In `outpost.nml`, set the **incoming cargo limit** for
      DEFENSE on the Outpost spec. Verify which NewGRF property
      controls the maximum `waiting` value (commonly cargo
      acceptance threshold or property 0x12). Cap at 1000 (knob).
- [ ] If the property cannot clamp `waiting` directly, use the
      production callback to drain excess: each monthly tick, set
      `subtract_input[DEFENSE] = max(0, waiting - cap)`. This
      eats excess immediately.
- [ ] Add a config knob in the GS: `defense_cap_units`, default
      1000. Allows playtesters to tune the cap without recompiling
      the NewGRF (the cap is read by the GS for radius computation
      even if the NewGRF enforces the absolute ceiling physically).
- [ ] Playtest: route a huge supply train to an Outpost, watch
      its stockpile climb to 1000 and stop. Excess deliveries
      should be wasted. Confirm the cargo doesn't bleed past the
      cap.

## Phase 3 — Continuous Defense-component radius

Replace the Stage 1 fixed 20-tile radius with the formula:
`defensive_component = 20 × min(1, stockpile / (P × cap))`. With the
altitude term from Phase 4, the full Stage 1.2 radius is
`defensive_component + (altitude_level if stockpile > 0 else 0)`.

- [ ] Add knob `radius_plateau_P` in the GS, default 0.25.
- [ ] In `mod/gs/main.nut`, refactor the radius computation:
  - For each owned Outpost each monthly tick, read
    `GSIndustry.GetStockpiledCargo(industry_id, DEFENSE)`.
  - Compute `defensive_component = floor(20 * min(1.0, stockpile / (P * cap)))`.
  - Use the result (plus the altitude term from Phase 4) as that
    Outpost's Chebyshev radius for the territory map.
- [ ] **No cliff event.** At empty stockpile, the defensive
      component is 0; with no Offense contribution and no altitude
      contribution the total radius is 0; the territory tiles
      previously claimed by this Outpost simply fall outside its
      new radius and revert to neutral on the next monthly tick.
      The Outpost building itself persists at zero stockpile,
      vulnerable but standing — it can be revived by a fresh
      Defense delivery at any later tick.
- [ ] Update the sprite-variant random_switch from Stage 1.1 to
      use real cap-relative thresholds now that the cap is a
      knob, not a hardcoded value.

## Phase 4 — Altitude radius-bonus prototype

Implement the altitude term of the §11 radius formula now, against
placeholder cargo, so the altitude system is testable before the
dual-cargo split. The full multipliers (Defense absorption ×1.05/lvl,
Offense pulse ×1.10/lvl) land in Stage 1.4 alongside Offense itself
— this stage only does the radius bonus.

- [ ] In `mod/gs/main.nut`, compute `altitude_level` per Outpost
      each monthly tick:
  - Read footprint corner height via `GSTile.GetCornerHeight` on
    the Outpost's anchor tile. (Confirm which corner the API
    treats as canonical for a multi-tile industry; standardise on
    one — likely the north corner.)
  - `altitude_level = max(0, tile_height - 1)` — sea level (0)
    and height 1 both map to `altitude_level = 0`.
- [ ] Gate the bonus on stockpile strictly > 0. A starved Outpost
      (stockpile = 0) gets no altitude bonus and no radius.
- [ ] Apply the bonus additively to the radius computed in Phase 3:
      `radius = defensive_component + (altitude_level if stockpile > 0 else 0)`.
      The Offense term lands in Stage 1.4.
- [ ] Verify the NewGRF tile-slope check prerequisite is not yet
      enforced (lands in 1.3). At Stage 1.2 the player has no
      control over Outpost placement — the starter Outpost is
      placed by the GS at match start on whatever terrain the
      vanilla flow finds. Altitude is therefore mostly
      uncontrolled here; the test is that the bonus formula
      computes correctly, not that the player can chase it.
- [ ] Sanity test: spawn a starter Outpost on a low tile (height
      ≤1) and another on a hill (height 5+) via throwaway GS
      script. Confirm the hill Outpost's radius exceeds the low
      one's by `altitude_level` tiles when both are stocked, and
      that both collapse to 0 when starved.

## Phase 5 — Continuous-evolution playtest

The continuous rule plus radius-driven infra demolition creates an
emergent death-spiral texture without any hard cliff. Playtest
deliberately to find the slope.

- [ ] Build a sandbox map with 4–5 Outposts spread out. Top up
      Defense on all of them. Confirm all show full radius
      (defensive component plateau at 20, plus any altitude
      bonus).
- [ ] Cut off supply to one Outpost. Track:
  - How fast does its radius shrink as Defense drains below
    `P × cap`?
  - Do its neighbours' supply lines get demolished as the border
    retreats? Does that cascade — does a neighbour's stockpile
    start falling because its rail is gone?
  - Time, in monthly ticks, from "first missed delivery" to
    "radius = 0"? (Not "Outpost demolished" — the building
    persists. Demolition mechanic lands in 1.3.)
- [ ] Try the same with P=0.10 and P=0.40 to feel the difference.
      Lower P = defenders reach full radius cheaper = more
      headroom before slope steepens. Higher P = wider panic zone.
- [ ] Note: the spiral is now emergent and continuous, not a
      hard month-end snapshot. Look for whether the slope feels
      readable or sudden — if sudden, the cause is likely the
      neighbour-rail cascade, not the formula itself.
- [ ] Pick a starting P value (likely 0.25 unless playtest screams
      otherwise). Record findings in `design/stage1.2_notes.md`.

## Phase 6 — Industry-window display

The Outpost's industry window should show current stockpile,
current radius components, and configured cap so the player can
read the state without inferring.

- [ ] Implement `CBID_INDUSTRY_WINDOW_MORE_TEXT` (0x3A) in
      `outpost.nml`. Return text such as:
      "Defense: 360 / 1000 (36%) — defensive component 14 tiles,
      altitude bonus +3, total radius 17 tiles".
- [ ] Test in-game by right-clicking the Outpost on tiles of
      varying altitude.
- [ ] Note for Stage 1.4: this display will gain an Offense
      component and a predicted-next-month total. Architect the
      text-builder helper so additions are clean.

## Phase 7 — Hand-off prep

- [ ] Tag the build (`stage-1.2-prototype`).
- [ ] Record any concept-doc-relevant tunings in
      `design/concept.md` under §11 (e.g., if P=0.20 felt better,
      update the locked knob default).
- [ ] Note any rules that interacted weirdly with the continuous
      radius for Stage 1.3+ to consider — especially any cases
      where the absence of a cliff event made an issue invisible
      that the old cliff rule would have surfaced loudly.

---

## Reference index

| Doc / file | Why |
|---|---|
| `CLAUDE.md` §13 | Risk #2 (variable consumption via `ProdMultiHandling`) |
| `design/concept.md` §11 | Defense cap (1000), continuous radius formula, plateau knob, altitude formula |
| `design/concept.compressed.md` | Quick-skim keys for the same |
| `design/stage1.1_tasks.md` | Sprite-variant logic to refactor |
| `src/newgrf_industries.cpp` | Production callback + subtract_input |
| `src/script/api/script_industry.hpp` | `GetStockpiledCargo` |
| `src/script/api/script_tile.hpp` | `GetCornerHeight` for altitude |

## Out of scope for Stage 1.2

- Cliff rule (DROPPED — replaced by continuous evolution)
- Offense cargo (Stage 1.4)
- Offensive component of radius (Stage 1.4)
- Altitude multipliers for Defense absorption / Offense pulse
  (Stage 1.4)
- Voluntary Outpost demolition (Stage 1.3, backlog #57)
- NewGRF tile-slope check at placement (Stage 1.3)
- Player-fundable Outposts via vanilla flow (Stage 1.3)
- Construction-site entity (DROPPED — vanilla industry build
  animation replaces it in Stage 1.3)
- Real industry chain (Stage 1.5)
- Pressure projection / enemy (Stage 2.x)
