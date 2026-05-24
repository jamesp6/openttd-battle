# Stage 1.5 — Real production chain (§11 Munitions Works model)

> **Re-planned 2026-05-22** to match the LOCKED §11 design. The
> original task file was built on the §7 two-level
> Food/Petrol/Weps/Ammo → factories chain, which §11 explicitly
> **supersedes**. The §11 model is:
>
> - **Munitions Works** — single industry. Accepts many *vanilla*
>   cargoes and converts each, immediately on delivery, into
>   **Materiel (`MATE`)** at a per-cargo ratio. No intermediate
>   processors, no new Level-1 cargoes.
> - **Barracks** — accepts **Materiel + Civilians** (vanilla
>   Passengers, relabelled) → **Troops (`TRPS`)**. Both required.
> - All mod (NewGRF) industries are **hand-placed only**
>   (`prob_map_gen = 0`). Raw inputs are vanilla industries scattered
>   by world-gen; the GS guarantees coverage near each HQ.
>
> Conflicts found during re-plan and resolved into §11 (see concept
> doc): the §11 starting-layout subsection still referenced the old
> factories/processors/raws (fixed); ratios were described as both
> NewGRF callback and "GS knobs" — resolved to **NewGRF parameters**.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §11 — "Munitions Works — Materiel production
>   chain (LOCKED)", "Barracks — Troops production chain (LOCKED)",
>   the Civilians relabel, the starting-layout subsection (raw
>   guarantee 40 tiles, hand-placed-only lock, processing-facility
>   pre-placement)
> - `design/references.md` — FIRS / Wannaroo for multi-input industry
>   + production-callback patterns; NML industry example
> - `design/stage1.4_notes.md`
>
> **Locked parameters for this stage:**
> - Munitions Works inputs + ratios (Materiel out per input unit):
>   Coal, Oil, Iron Ore, Grain, Livestock, Lumber → ×1; Goods → ×2;
>   Steel → ×4. Ratios are **NewGRF parameters** `mate_ratio_raw` (1),
>   `mate_ratio_goods` (2), `mate_ratio_steel` (4), settable on the
>   NewGRF config screen.
> - Conversion is **immediate, per delivery, stateless** — no
>   time-window, no batching.
> - Barracks inputs: Materiel + Civilians, both required.
> - Civilians = vanilla Passengers (`PASS`) relabelled, no new cargo
>   class.
> - Raw-input guarantee radius: **40 tiles** of each HQ / corner
>   (knob `resource_radius`, default 40).
> - Pre-place near HQ: **1 Munitions Works + 1 Barracks** (loose
>   position). **No** processor pre-placement (none exist).
> - Mod industries never spawn at world-gen (`prob_map_gen = 0`).

Single company. NewGRF + GS stage.

> **STATUS 2026-05-22:** Phases 1–5 coded. NML compiles clean
> (`warworks.grf`); GS packages (`warworks_gs.tar`). Phase 5 anchors
> starter placement on the **four map corners** (not HQ — no HQ exists
> at match start; corner = "HQ in their corner"). All GS behaviour and
> in-game NewGRF behaviour is **pending remote-build validation** (the
> `.nut` files aren't locally compilable; in-game cargo/industry
> behaviour can't be checked by `nmlc`). Phases 6–7 (playtest + audit)
> require that build.

---

## Phase 0 — Prerequisites

- [x] Stage 1.4 complete and tagged (`stage-1.4-prototype`).
- [x] NewGRF file renamed `outpost.nml` → `warworks.nml` (+ grf / GS
      tar / orchestrate / deploy refs).
- [ ] FIRS / Wannaroo multi-input + production-callback patterns
      bookmarked.

## Phase 1 — Civilians cargo (Passengers relabel)

- [ ] In `warworks.nml`, add a `FEAT_CARGOS` item reusing the vanilla
      passenger label `PASS` so the relabel overrides the existing
      cargo rather than adding a new one. Override only the name
      strings → "Civilians"; keep `PASS` class, capacity, payment
      curve untouched (vanilla passenger coaches must still carry it).
- [ ] Add `PASS` to the `cargotable` if required for the override to
      bind.
- [ ] New `STR_CARGO_*` strings for Civilians in `lang/english.lng`.
- [ ] Verify vanilla town passenger generation is unaffected (still
      produced by towns; only the displayed name changes).

## Phase 2 — Munitions Works (evolve military_supplies_plant)

The existing `military_supplies_plant` already outputs `MATE`. Convert
it from a no-input world-gen producer into the §11 Munitions Works.

- [ ] Rename industry strings to "Munitions Works".
- [ ] Set `prob_map_gen = 0` (was 8) and keep `prob_in_game = 1` —
      hand-placed / player-funded only.
- [ ] Accept inputs: Coal, Oil, Iron Ore, Grain, Livestock, Lumber,
      Goods, Steel (vanilla cargo labels — confirm exact labels per
      the active base-cargo set: `COAL OIL_ IORE GRAI LVST WDPR? GOOD
      STEL` — verify against `bin/baseset` / a default game).
- [ ] Replace the periodic no-input production with a **per-delivery
      production callback**: on each cargo arrival, multiply the
      delivered amount by that cargo's ratio parameter and add to the
      `MATE` output waiting stockpile. Stateless; no `produce_256_ticks`
      MATE generation.
- [ ] Define three NewGRF parameters `mate_ratio_raw` (default 1),
      `mate_ratio_goods` (default 2), `mate_ratio_steel` (default 4)
      in the `grf { param { … } }` block; reference them in the
      production callback.
- [ ] Industry window: show per-input waiting stockpiles grouped
      Raw / Goods / Steel with each ratio (§11 "Industry window"
      clause). Reuse the `more_text` callback pattern from the
      Outpost.

## Phase 3 — Barracks (new industry)

- [ ] New `FEAT_INDUSTRIES` item "Barracks".
- [ ] Inputs: `MATE` + `PASS` (Civilians). Output: `TRPS`.
- [ ] Production gate: **both** inputs must be > 0 to emit `TRPS`
      (no Materiel → no Troops; no Civilians → no Troops).
- [ ] Conversion ratio: start with a single knob (NewGRF param
      `trps_ratio`, default TBD — flag as Open Question if unclear;
      §11 marks the Barracks ratio "TBD"). Default to a placeholder
      and note it for playtest.
- [ ] `prob_map_gen = 0`, `prob_in_game = 1` (hand-placed / fundable).
- [ ] **Sprite / layout (3×4 footprint, 12 tiles):** three lengthwise
      strips of 4 tiles. The two outer strips are each a row of 4
      **Nissen huts reused from the Outpost** (always the door-CLOSED
      / "full" variant). The **centre strip (4 tiles) is a parade
      ground on green grass** (flat grass ground sprite — NOT
      concrete). Huts face inward toward the parade: the row on one
      side has doors facing the parade, the row on the other side is
      mirrored so its doors also face the parade.
  - The Outpost hut sprite has a single fixed orientation (door on the
    front-left short end). To make both rows face inward, add a
    **horizontally-mirrored hut variant** generated in
    `build_sprites.py` (no new external source — flip the existing
    crop). One row uses the original, the opposite row the mirror.
    Door direction must point toward the central grass parade strip on
    both rows.
  - **Approved layout (top-down, 3 rows × 4 cols):**

    ```
    H H H H   row 1: huts, door on BOTTOM edge, facing ↓ into parade
    ░ ░ ░ ░   row 2: green-grass parade ground (4 tiles)
    H H H H   row 3: huts (mirrored), door on TOP edge, facing ↑
    ```
  - Industry-tile layout: define the 3×4 tile grid in the Barracks
    `item (FEAT_INDUSTRIES …) { layout … }`, mapping each tile to the
    correct hut-orientation or parade-ground tile. Reuse the Outpost's
    industry-tile + spriteset machinery where possible.
  - Real bespoke barracks art (beyond this hut-composite) stays a
    Stage 5 polish item.

## Phase 4 — Test scaffolding (backlog #64) — RETAINED for now

> Decision 2026-05-22: the `[TEST] Materiel/Troops Cheat Plant`
> industries are **kept** through Stage 1.5 laptop testing — they let
> the tester pump Materiel/Troops straight into an Outpost without
> wiring the full chain, which is useful while validating the new
> chain incrementally. Restored verbatim from `stage-1.4-prototype`.
> Backlog #64 stays OPEN: remove both cheat plants + their lang
> strings before any competitive build / Stage 2 hand-off.

- [x] Cheat plants present in `warworks.nml` (EXTRACTIVE, `prob_in_game=1`,
      `prob_map_gen=0`, free fund cost).
- [ ] Remove before ship (backlog #64).

## Phase 5 — GS post-gen pass

In `mod/gs/main.nut`, run once at match start:

- [ ] `EnsureResourceCoverage(company)` — for each company's HQ tile,
      scan within `resource_radius` (knob, default **40**) for each of
      the six vanilla raw inputs (Coal, Oil, Iron Ore, Grain,
      Livestock, Lumber). If any is missing, fund one at the nearest
      legal tile via `GSIndustry.BuildIndustry`.
- [ ] Pre-place starter processing facilities near the HQ:
      **one Munitions Works + one Barracks** (loose position — first
      convenient legal tile). No processor pre-placement.
- [ ] Add `resource_radius` to `mod/gs/config.nut` (default 40) with a
      comment.
- [ ] Starter Outpost placement unchanged from Stage 1.x (closest
      valid flat tile to HQ, pre-stocked to Materiel cap).

## Phase 6 — Playtest the chain

- [ ] Generate a 256×256 no-water map. Play one sandbox session from
      match start. Test specifically:
  - Can the player connect vanilla raws → Munitions Works → Materiel
    → starter Outpost before the starter's pre-stocked Materiel drains
    below `P × cap = 250` (where defensive radius starts shrinking)?
  - Do the ratios feel right? Is the Steel ×4 / Goods ×2 / raw ×1
    incentive readable (deeper logistics = more throughput)?
  - Barracks: is the Materiel + Civilians double-dependency a
    satisfying gate? Are towns close enough to source Civilians?
  - Tune the ratio params and `resource_radius` until the early game
    has texture without being unfair.
- [ ] Write findings to `design/stage1.5_notes.md`.

## Phase 7 — Hand-off + single-player feature-complete audit

Gate for Stage 2. Audit each §11 entry that does not require a second
company. Verify explicitly:

- [ ] Tag the build (`stage-1.5-prototype`).
- [ ] **Outpost build-cost toggle (Stage 1.3 audit):** production cost
      £100,000, testing cost £0, toggle works, testing flag **off** at
      hand-off.
- [ ] Continuous-radius behaviour (Stage 1.2, no cliff depletion).
- [ ] Altitude radius bonus (1.2) + dormant altitude multipliers (1.4).
- [ ] Flat-3×3 slope check (1.3).
- [ ] Terraform burst/regen (12 / ~12 per game month) (1.3).
- [ ] Defense cap 1000 for v1 Medium 3×3.
- [ ] Production chain (this stage): Munitions Works (8 vanilla inputs,
      ratio params, per-delivery conversion), Barracks (MATE +
      Civilians → TRPS), Civilians relabel, GS raw-coverage guarantee
      (40 tiles, 6 raws), starter Munitions Works + Barracks
      pre-placement, mod industries hand-placed only.
- [ ] Industry-window display covers all components (Outpost: Defense
      stockpile, components, altitude, predicted total; Munitions
      Works: per-input waiting + ratios).
- [ ] Flag any §11 item locked but not yet implemented in 1.x as 2.x
      carry-forward:
      - Stranded-vehicle order-clearing on territory loss (no enemy yet)
      - Time-limit win tiebreaker (lowest company ID)
      - GS↔AI sign channel format
      - HQ-engulfment loss trigger (stubbed in 1.6)
      - Barracks conversion ratio final value (if left placeholder)

---

## Reference index

| Doc / file | Why |
|---|---|
| `design/concept.md` §11 | Munitions Works + Barracks locks, Civilians relabel, starting layout, build-cost modes |
| `design/references.md` | FIRS, Wannaroo, NML industry example |
| `https://github.com/OpenTTD/nml/blob/master/examples/industry/example_industry.nml` | Canonical NML industry template |
| `mod/newgrf/warworks.nml` | `military_supplies_plant` (→ Munitions Works), cargotable, produce blocks |
| `src/script/api/script_industry.hpp` | `BuildIndustry` |
| `design/stage1.3_tasks.md` | Build-cost toggle to audit in Phase 7 |

## Out of scope for Stage 1.5

- Anything multiplayer (Stage 2.x)
- AI (Stage 2.5)
- Pressure projection (Stage 2.x)
- Real industry art / polish (deferred until chain mechanics proven)
- Dormant altitude multiplier wiring (Stage 2.x)
- Steel-mill / Goods chain authoring — these are vanilla; the player
  builds toward them. No mod industry needed.
