# Stage 1.0 — Implementation outcomes

What actually shipped, and where the implementation diverged from
`stage1_tasks.md`. Stage 1.1+ should read this before assuming the
original task list represents current behaviour.

---

## Phases delivered

All six phases of `stage1_tasks.md` are complete, with the deviations
listed below.

| Phase | Item | Status |
|---|---|---|
| 0 | Repo prep, NML toolchain, `mod/` tree | ✅ |
| 1 | NewGRF Outpost industry | ✅ |
| 2 | GS skeleton (info.nut + main.nut + config.nut) | ✅ |
| 3 | Territory system, monthly cycle, demolition, victory | ✅ |
| 4 | Border (signs) + newspaper events | ✅ (sprite variants deferred to 1.1) |
| 5 | Playtest plan | pending — see `stage1_notes.md` |
| 6 | Tag, hand-off | ✅ once tagged |

---

## Locked design decisions (Stage 1.0 final)

These supersede or refine the original `stage1_tasks.md` wording.

### Founding grace replaces starter Outpost

The original task list called for spawning a starter Outpost adjacent
to the HQ with a pre-seeded stockpile. **Replaced with a 6-month
founding grace** during which:

- All Outposts behave as effectively stocked regardless of real
  stockpile, so they project territory.
- No demolition runs.
- No depletion newspaper fires.
- Player has six months to fund Outposts, build supply lines, and
  understand the rules before enforcement kicks in.

Grace duration is `Config.grace_months` (default 6).

### Demolition trigger is "in neutral territory two consecutive
month-ends", not "Outpost is empty"

Tiles enter the demolition candidate set when:

- They are NOT in the current monthly claim matrix (no stocked
  Outpost covers them), AND
- They are owned by the human company OR they are an Outpost
  industry tile.

A tile is only demolished if it was marked at TWO consecutive
month-ends. This gives a 1-month grace per neutralisation, falling
out naturally from `current_marked_for_demolition ∩
prev_marked_for_demolition`.

An empty Outpost that sits inside another Outpost's territory
(overlap) is NOT demolished, because its tile is still claimed.

### Matrix-rebuild algorithm

Each month-end recomputes everything from scratch — no persistent
territory state between months beyond `prev_marked_for_demolition`
and the per-Outpost sign list. Simpler, idempotent, no migration
bugs.

Steps:

1. Gather Outposts and compute effective-stocked flag (grace-aware).
2. Sync signs to effective-stocked state.
3. If in grace: stop here.
4. Build claim matrix from stocked Outposts.
5. Check victory.
6. Scan whole map; build `current_marked_for_demolition`; demolish
   tiles in `current ∩ prev` under `GSCompanyMode(human_company)`.
7. `prev_marked_for_demolition = current_marked_for_demolition`.

### Border updates only at month-end

Signs are drawn/removed strictly at month boundaries. Mid-month
stockpile changes are not reflected on the map until next month-end.
Matches the monthly cadence of all enforcement.

### Outpost placement restrictions removed for Stage 1.0

- `conflicting_ind_types: []` in `outpost.nml` — no minimum distance
  to other industries.
- GS sets `economy.multiple_industry_per_town = 1` at Start() — town
  can hold multiple Outposts.
- `location_check` callback (cb 0x28) returns `LOCATION_ALLOW`
  unconditionally.
- `fund_cost_multiplier: 0` — free to fund for fast iteration.

Stage 1.2+ may tighten these (real cargo cost, possibly distance
limits). Stage 1.0 prioritised playtest velocity over realistic
placement constraints.

### Consumption: NewGRF v2 callback

Outpost consumes 1 GOOD every 256 ticks (~8 per month) via NewGRF v2
`produce_256_ticks` callback. Original task list specified
`GSIndustry.SetProductionLevel` scaling, which would have required
either v1 callback semantics (incompatible with our unified
`cargo_types` property) or a hand-written `current_production_level`
expression in the produce block. Deferred to Stage 1.2 when real
cargo cap and consumption rates land.

### Victory: 50% map coverage, automated

Replaces the task list's "manual victory via console / story page".
At each post-grace month-end the GS divides claim-matrix size by
buildable map area; if ratio ≥ `Config.victory_tile_ratio` (default
0.5), fires news + sets one-shot flag. Game continues; flag won't
re-fire.

### Two-stage newspaper warnings

1. **Depletion (`NT_GENERAL`)**: Outpost transitions stocked → empty
   at month-end. Text: `⚠ <name> is out of supplies. Without
   immediate action territory may be lost next month.` Red SCC code,
   warning glyph, industry image embedded via `NR_INDUSTRY`.
2. **Demolition (`NT_ACCIDENT`)**: same Outpost still empty next
   month-end. Text: `⚠ <name> has been unsupplied for two months.
   Infrastructure inside its former territory is being demolished
   now.`

State machine in `outpost_warned` (0/absent → 1 → 2). Reset on
revival (re-stocked).

---

## Knobs (live, edit `mod/gs/config.nut`)

| Key | Default | What |
|---|---|---|
| `starter_cash_bonus` | 10000000 | Cash granted on company founding |
| `territory_radius` | 20 | Chebyshev radius (41×41 square) |
| `sign_character` | `"."` | Perimeter sign glyph |
| `grace_months` | 6 | Months from founding with no enforcement |
| `victory_tile_ratio` | 0.5 | Buildable-map fraction needed to win |
| `verbose_logging` | true | Enable per-Outpost log lines |

---

## NewGRF Outpost properties (compile-time, `mod/newgrf/outpost.nml`)

| Property | Value | Why |
|---|---|---|
| `substitute` | `INDUSTRYTYPE_TEMPERATE_FACTORY` | Inherit Factory visuals |
| `cargo_types` | `[accept_cargo("GOOD")]` | Goods only, no production |
| `layouts` | `[outpost_layout]` (1 tile @ 0,0) | Single-tile footprint |
| `life_type` | `IND_LIFE_TYPE_PROCESSING` | No vanilla auto-close |
| `prob_in_game` / `prob_map_gen` | 0 / 0 | Player-funded only |
| `fund_cost_multiplier` | 0 | Stage 1.0: free for testing |
| `conflicting_ind_types` | `[]` | Stage 1.0: no distance check |
| `location_check` cb | always ALLOW | Stage 1.0: bypass all engine restrictions |
| Custom tile | substitutes 0x07 with `accepted_cargos: [[GOOD, 8]]` | Goods at the tile level for station accept |
| `produce_256_ticks` | `[GOOD: 1;]` consumed per cycle | ~8 GOOD/month consumption |

---

## What's deferred to Stage 1.1

See `design/stage1.1_tasks.md`. Headline items:

- Custom Outpost sprite (currently inherits Factory visuals)
- **Stockpile-state sprite variants** (full / half / low / critical)
  — Phase 2 of Stage 1.1
- Sign labels `<Color>-<N>` per Outpost
- Border markers as NewGRF objects (replaces GS-placed perimeter signs)

---

## Files

```
mod/
├── README.md
├── newgrf/
│   ├── outpost.nml         GRF v4
│   └── lang/english.lng
├── gs/
│   ├── info.nut            API v1.11
│   ├── main.nut            Phase 3 algorithm + two-stage news
│   └── config.nut          Live tunables
└── build/                  Generated (.grf, .tar) — gitignored

design/
├── stage1_tasks.md         Original phase-by-phase list
├── stage1_outcomes.md      This file
├── stage1_phase1_test.md   Phase 1 integration checklist
├── stage1_notes.md         Playtest notes (scaffold)
└── stage1.1_tasks.md       Next stage
```
