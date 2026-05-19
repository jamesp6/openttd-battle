# Stage 1.2 — Implementation notes

What was built and what was learned. Companion to
`stage1.2_tasks.md`. Playtest findings get appended as phases land.

---

## Industry production-behaviour decisions (Phase 5 prep)

- **[TEST] MILS Cheat Plant** changed `IND_LIFE_TYPE_PROCESSING` →
  `IND_LIFE_TYPE_EXTRACTIVE`. Processing industries only produce
  when fed input; with no input the periodic production handler
  never adds output and `produce_256_ticks` has nothing to emit.
  EXTRACTIVE = coal-mine behaviour: engine self-produces from
  nothing on a timer. Steel Mill sprite/footprint unchanged
  (graphics come from `substitute`, independent of life_type).
- **Military Supplies Plant (Munitions Works)** deliberately
  STAYS `IND_LIFE_TYPE_PROCESSING` (user decision). It only
  produces when fed input. Real production chain lands Stage 1.5;
  not a defect to fix in 1.2.

---

## Phase 1 — Define Defense cargo (shipped)

### Cargo

New NewGRF cargo "Military Supplies":

- `cargo_label = "MILS"` (4-byte NewGRF identifier; how the GS and
  any future GRF look it up)
- User-visible name: "Military Supplies", abbreviation `MilSup`
- GRF-local slot 0, global cargo number 31 (unused vanilla slot)
- `cargo_classes = bitmask(CC_PIECE_GOODS, CC_COVERED)` — vanilla
  Goods Vans / boxcars refit cleanly. Wagon-visual pass (drop
  CC_COVERED so it rides flatbeds with visible crates) deferred to
  backlog #61 (Stage 1.7).
- Sprite reuses vanilla `SPR_CARGO_GOODS` (4302) as placeholder
  icon. Custom icon out of scope for 1.2.
- Numeric tunables (weight, payment curve, town growth effect)
  cribbed from vanilla Goods — close enough for Phase 5 playtest.
- Station/payment list colour: idx 88 (olive-khaki).

### Military Supplies Plant industry

Placeholder producer until the real industry chain lands in Stage
1.5.

- Substitutes vanilla Temperate Factory visual.
- Produces 8 MILS per `produce_256_ticks` fire (~64 MILS/month).
- `prob_map_gen: 8`, `prob_in_game: 4`. Decision was "map-gen only
  for initial placement"; GS-spawns-Plant-near-HQ filed as backlog
  #63 (do it if Phase 5 playtest shows nearest plant is too often
  out of rail-build range).
- `fund_cost_multiplier: 100` — cheap enough to fund extras during
  testing without burning budget.

### Game Script rename

- Class field `goods_cargo` → `defense_cargo`.
- `FindGoodsCargo()` → `FindDefenseCargo()` (matches label `"MILS"`).
- All references to `this.goods_cargo` and log strings updated.
- Stale GOOD references in code comments cleaned up.

### Config knobs added

In `mod/gs/config.nut`:

- `defense_cap_units = 1000` — stockpile cap. Must match the
  hardcoded `OUTPOST_DEFENSE_CAP` in `outpost.nml` (the GRF
  physically enforces; GS uses for radius formula).
- `radius_plateau_P = 0.25` — fraction of cap at which the defensive
  component of the radius reaches its max of 20. Per concept §11
  starting value.
- `starter_cash_bonus` raised £10M → £100M to absorb the longer
  supply chains of the Stage 1.2 prototype.

---

## Phase 2 — Stockpile cap (shipped)

### NewGRF property approach: rejected

No native NewGRF property clamps `incoming_cargo_waiting` directly
(confirmed via `src/newgrf_industries.cpp` read offloaded to
local `general-coder` LLM, and via NML `action0properties.py` for
FEAT_INDUSTRYTILES). Property 0x12 ("cargo acceptance threshold")
controls absorption rate, not a hard ceiling.

The only path is the production-callback drain pattern, exactly as
the Phase 2 task file anticipated.

### Production callback design: split into two

The single Stage 1.0/1.1 `produce_outpost` block was split:

- **`produce_outpost_arrival`** (wired to `produce_cargo_arrival`):
  drains `max(0, incoming_cargo_waiting("MILS") - 1000)` on every
  delivery. Excess above the cap is wasted on the spot.
- **`produce_outpost_periodic`** (wired to `produce_256_ticks`):
  drains `min(waiting, 10)` per fire. ~80 MILS/month natural
  consumption — placeholder for Stage 4's pressure-driven drain.

The split keeps natural drain decoupled from delivery frequency.
With a single callback handling both, a heavy delivery day would
amplify the natural drain rate by callback-firing more times. Two
separate produce blocks avoids this.

NML's modern `produce(name, [INP: expr;], [OUT: expr;], again)`
syntax accepts expressions (not just constants) for the
subtract/add amounts; they're pre-processed in industry scope and
can reference vars like `incoming_cargo_waiting()`. Authoritative
reference: `nml/ast/produce.py` class `Produce`.

### Drain rate sizing

Picked 10 MILS per periodic fire ≈ 80/month. Rationale:

- Cap is 1000, P is 0.25 → radius starts shrinking at stockpile
  below 250 (after 750 MILS consumed).
- At 80/month: ~9 months before first radius retreat, then ~3
  months of visible shrinkage to zero.
- Gives a feels-right playtest window without forcing players to
  hover over the supply chain every game month.

Marked tunable in the NML file comment block. Revisit in Phase 5.

### Config knob alignment

`Config.defense_cap_units` (GS) is the cap that the GS uses for the
radius formula. `OUTPOST_DEFENSE_CAP` constant inside `outpost.nml`
(currently hardcoded as the literal `1000` in the produce
expressions) is the physical ceiling. If you change one without
the other, the GS will compute radius against a different cap than
the GRF enforces — visible as the Outpost capping at a different
stockpile than the GS's "100% of cap" line. Comments in both files
flag this.

---

## Phase 3 — Continuous Defense-component radius (shipped)

### GS — continuous-radius mechanic (Chunk A)

- `GatherOutposts` rewritten. Now stamps each Outpost record with
  `stockpile`, `defensive_component`, and `radius` fields (plus a
  preserved `stocked = radius > 0` boolean for the existing news
  state machine to keep working unchanged).
- Per-Outpost radius is computed as
  `floor(max_radius × min(1, stockpile / (P × cap)))`, where
  `max_radius = Config.territory_radius`, `P =
  Config.radius_plateau_P`, `cap = Config.defense_cap_units`.
  During grace the formula is bypassed and radius pinned at
  max_radius (preserving Stage 1.0/1.1 grace behaviour).
- `BuildClaimMatrix` now loops with `r = op.radius` per-Outpost
  instead of a single global `Config.territory_radius`. Outposts
  with `radius == 0` are skipped (contribute nothing).
- `LogOutpostInventory` shows `stockpile/cap (pct%) def_component=X
  radius=Y` per Outpost — far more useful than the old binary
  STOCKED / EMPTY label for tuning P in playtest.
- File header docstring rewritten for Stage 1.2 algorithm.
- News state machine semantics: rekeyed (effectively) on
  `radius > 0` rather than `stockpile > 0`. Header comment updated;
  no code change to the machine itself.
- `Config.territory_radius` retained as the formula's max-radius
  constant; comment in `config.nut` reframes it as such.

### NewGRF — per-tile outside-in depletion (Chunk B)

Each perimeter tile now carries a deterministic "drain rank" 1..8
derived from `(perimeter_index + rotation) mod 8 + 1`, where:

- `perimeter_index` ∈ 0..7 is the tile's position in the 3×3
  flattened to a perimeter index (skipping the centre tower).
  Computed in SELF scope.
- `rotation` ∈ 0..7 is per-industry, taken from
  `(random_bits / 8) % 8`. Independent of the existing 0x42 rotation
  used for sprite-type pick, so the spatial drain pattern shuffles
  separately from the sprite-type pattern.

Each rank-step corresponds to 12.5% of the 1000-unit cap (rank R
flips to empty when `waiting < R * 125`). At full stockpile all 8
tiles full; at 0% all empty; intermediate stockpile shows a
proportional count of full tiles, with which tiles are full
varying per-Outpost.

The full switch chain (5 chained switches) flows:
`sw_load_industry_rotation → sw_load_tile_rank_rotation →
sw_compute_perimeter_index → sw_compute_tile_rank →
sw_pick_supply_by_pos → sw_{crates,pallets,hut}_state`.
The three `*_state` switches read both `incoming_cargo_waiting("MILS")`
(PARENT scope) and `LOAD_TEMP(0x43)` (rank from SELF scope) in their
switch expression — relying on action 2 temp registers persisting
across SELF↔PARENT scope changes within a single resolution chain
(empirically true under nmlc; will confirm in-game in Phase 5).

### Knobs alignment

The `* 125` constant in the NML state switches is `OUTPOST_DEFENSE_CAP / 8`.
Hardcoded against `cap = 1000` for now; if `Config.defense_cap_units`
is tuned in playtest, this constant must be updated alongside the
`max(0, waiting - 1000)` constant in the produce-arrival callback
to keep the GS, the physical cap, and the per-tile thresholds in
sync. Comment block above the produce callbacks flags the same.

---

## Phase 4 — Altitude radius-bonus prototype (shipped)

All-in-GS change, no NewGRF touched.

### Formula

For each Outpost, every monthly tick:

- Read the terrain height at the north corner of the Outpost's
  anchor tile (the NW tile of the 3×3 footprint, which is what
  `GSIndustry.GetLocation` returns).
- `altitude_level = max(0, tile_height - 1)`. Sea level (0) and
  height 1 both yield 0; every step from height 2 upward adds one
  tile to the radius bonus.
- `altitude_bonus = (stockpile > 0) ? altitude_level : 0`. A
  starved Outpost gets no altitude reward, matching the "alive
  gate" from concept §11.
- `radius = defensive_component + altitude_bonus`.

Both `altitude_level` and `altitude_bonus` are stamped on the
Outpost record (the former so the player can see what they would
have if they re-stocked; the latter so the actual contribution to
the radius is visible).

### Corner choice

Standardised on the **north corner** of the NW tile. The four
corners of a 3×3 footprint on a sloped tile can differ by a step
or two; we pick one and stay consistent so all Outposts are scored
on the same convention. Stage 1.3 may revisit this if NewGRF tile-
slope checks at placement land (e.g., if Outposts are constrained
to flat or near-flat 3×3 patches, the per-corner difference
becomes negligible).

### Sanity test (Phase 5 playtest)

`LogOutpostInventory` now prints `altitude_level=N (+B)` alongside
the stockpile and radius, so the sanity test from the task file
("hill Outpost's radius exceeds low one's by altitude_level when
both are stocked, and both collapse to 0 when starved") can be
read straight from the log without inferring.

### No NewGRF changes

The per-tile sprite gating (Phase 3 Chunk B) is independent of
altitude. Phase 4 only affects the GS-side radius / claim matrix
and the news state machine (via `radius > 0` rekey).

---

## Phase 5 — Continuous-evolution playtest

### Test harness — TO REMOVE BEFORE STAGE 1.2 SHIPS

Two harness pieces added to support the playtest. **Both must be
deleted when 1.2 wraps.**

**NewGRF: `[TEST] MILS Cheat Plant` industry**

A second producer of MILS, intended only for playtest. Located in
`mod/newgrf/outpost.nml` between two banner comment lines marked
`TEST INDUSTRY — REMOVE BEFORE SHIPPING`.

- Substitutes vanilla Steel Mill (`INDUSTRYTYPE_STEEL_MILL = 0x08`)
  for sprite + footprint.
- Produces 500 MILS per `produce_256_ticks` fire (~4000 MILS/month)
  → saturates a fresh 1000-cap Outpost in roughly two game days
  if rail is short.
- `fund_cost_multiplier: 0` (free to place).
- `prob_in_game: 1` so it appears in the "Fund new industry"
  dialog; `prob_map_gen: 0` so map-gen does not seed it.
- `produce_cargo("MILS", 255)` in `cargo_types` — note the byte
  cap on that property. The actual production callback emits
  500/fire; the property is just a hint to OpenTTD's UI.
- Map colour 194 (loud red on minimap) so the player can spot
  test plants at a glance.

**GS: enable raw-industry funding**

New function `MainGS::EnableRawIndustryConstruction` in
`mod/gs/main.nut`, called from `Start()` right after
`EnableMultipleIndustryPerTown()`. Forces the game setting
`construction.raw_industry_construction` to `2` ("as other
industries") so the player can fund raw industries by picking a
tile. Without this toggle, the Fund dialog hides raw industries
entirely and the [TEST] Cheat Plant is unreachable.

Banner-commented both at the function and at the call site.

### Playtest procedure (path C — manual + test harness)

1. New game, load both GRF and GS. Confirm in the log that
   `EnableRawIndustryConstruction` reports the setting flipped to 2.
2. Fund 4–5 [TEST] MILS Cheat Plants on chosen tiles (flat + at
   least one near a hill).
3. Fund Outposts next to them — verify that the right-click "more
   text" callback shows the four-line status (Phase 6).
4. Wait a few in-game days; Outposts should saturate to cap 1000
   and pin at radius 20. Confirm via the monthly log line.
5. **Altitude sanity test:** fund one Outpost at height 0/1 and
   one at height ≥ 2. Both stocked → hill's radius exceeds flat's
   by `altitude_level`. Starve both → both go to radius 0.
6. **Spiral test:** delete the rail leading to one Outpost's
   cheat plant. Watch monthly log; record how many monthly ticks
   from first missed delivery to `radius=0`. Note whether the
   shrinkage feels readable or jarring.
7. Findings get appended below.

### Findings (playtest 2026-05-18/19, path C, P=0.25)

All core Stage 1.2 mechanics confirmed working:

| Check | Result |
|---|---|
| 1. Cap clamp at 1000, excess wasted | PASS |
| 2. Continuous radius (scales <250, plateau 20 above) | PASS |
| 3. No cliff — radius shrinks gradually per month | PASS |
| 4. Altitude bonus (hill = flat + level; starved → 0; level still shown when bonus gated) | PASS |
| 5. Outpost persists at zero stock, revivable | PASS |
| 7. Spiral timing — readable, not sudden | PASS |
| 8. Demolition 2-month grace intact | PASS |
| 9. Founding grace pins radius at 20 | PASS |
| 10. Save/load survives | PASS |
| 6. more-text vs GS-log cross-check | NOT TESTED (low priority) |
| 11. 50% victory news | NOT TESTED (low priority) |

Also confirmed earlier this session: MILS rides Steel Wagon refit
(all climates), industry-window text shows count + units, more-text
renders black, test cheat plant self-produces (EXTRACTIVE), raw-
industry funding mode = "as other industries" (pick tile).

Bugs filed during playtest:
- #65 — Outpost label sign colour does not follow company colour
  change (Stage 1.1 carried-over open item, now confirmed broken).
- #66 — one hut perimeter tile shows wrong sprite when stocked
  (suspect: Phase 3 per-tile rank switch chain / 0x43 scope hop).

### P knob decision

Spiral (check 7) read as "readable, not sudden" at the concept-doc
default **P = 0.25**. No playtest signal to move it. P stays 0.25;
no concept-doc change needed (§11 already specifies 0.25 as the
locked starting value). P-sweep at 0.10 / 0.40 was NOT run — the
slope felt right at 0.25 so the sweep was unnecessary for Stage
1.2 sign-off. Recorded as the basis for not touching the knob.

---

## Phase 6 — Industry-window display (shipped)

All-NewGRF change. The Outpost's right-click info window now shows
its current Defense state, computed live by the NewGRF whenever the
window is opened or refreshed.

### Mechanism

Wired into the industry `extra_text_industry` graphics callback
(NewGRF callback `0x3A`). When the player opens an industry window,
OpenTTD calls into the NewGRF; the NewGRF's switch:

1. Reads `incoming_cargo_waiting("MILS")` (the stockpile).
2. Reads `nearby_tile_height(0, 0)` (height of the NW tile of the
   3×3 footprint — the same anchor the GS uses for altitude).
3. Computes the same derived values the GS computes —
   defensive_component via the §11 formula at P=0.25, altitude_level
   gated on stockpile>0, total radius — using integer arithmetic.
4. Writes all eight values into temp registers `0x100..0x107`,
   which are the "text stack" OpenTTD pops from when rendering
   `{COMMA}` placeholders in the returned string.
5. Returns the string ID `STR_OUTPOST_MORE_TEXT`.

The string template lives in `mod/newgrf/lang/english.lng` and uses
`{LTBLUE}` + four `{}` line-breaks to format four lines of state:
stockpile/cap/pct, defensive component, altitude bonus, total
radius.

### Formula duplication

This is the **second copy** of the radius formula (the first lives
in `mod/gs/main.nut::GatherOutposts`). The two must agree:

| Constant | NewGRF location | GS location |
|---|---|---|
| Cap (1000) | hardcoded in `outpost.nml` produce + more-text switches | `Config.defense_cap_units` |
| P-plateau (0.25) | hardcoded as `* 2 / 25` integer math in 0x103/0x107 | `Config.radius_plateau_P` |
| Max radius (20) | hardcoded as `min(20, ...)` and `STORE_TEMP(20, 0x104)` | `Config.territory_radius` |

A tuning pass to either side requires touching both files.
Decision: B2b in chat — keep hardcoded, accept recompile cost
for tuning.

### What's NOT in scope

- No interactive numbers (read-only display).
- No per-tile breakdown.
- No "predicted radius next month" prediction (Stage 1.4 will want
  one once Offense lands).
- No NewGRF parameters for player-side P/cap tuning (decision B2b).
