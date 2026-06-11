# Stage 1.10 — implementation notes

Companion to `design/stage1.10_tasks.md`. Records playtest tuning
findings + impl-time decisions that the task file deferred.

## Phase 0 verification — deferred to first soak run

Three checks the task file required were not run locally (CLAUDE.md
forbids local builds). They will be observed on the next nightly
soak / first VM smoke run:

- **`GSGoal.Question` modal availability.** The code calls
  `GSGoal.Question(QID, cid, summary, GSGoal.QT_INFORMATION,
  GSGoal.BUTTON_OK)`. Falls back to a `GSNews` ticker if the call
  returns false. Verify in the GS log: `[welcome] Question modal
  fired ...` (success path) vs `[welcome] Question modal not
  available; news fallback ...` (fallback path).
- **`GSGameSettings.SetValue("difficulty.max_loan", 0)`.** Tried
  with both `"difficulty.max_loan"` and `"max_loan"` keys; first
  match wins. Verify in the GS log: `[finances] '<key>' set N -> 0`.
- **`GSCompany.SetLoanAmount(0)`.** Called under `GSCompanyMode`
  for each company on first sighting. Verify in the GS log:
  `[finances] Company N loan M -> 0`.

## Phase 2 — demolish is best-effort (engine limit)

The task file says "demolish + refund". OpenTTD's GS API has no
public method to remove an industry, and `GSTile.DemolishTile` is
refused on industry tiles (see existing comment at
`mod/gs/main.nut` line ~340 from the Stage 1.3 voluntary-demolition
cancellation).

Honest fallback implemented in `MainGS::RefundAndWreck`:

1. Refund the engine charge via `ChangeBankBalance`.
2. `SetProductionLevel(industry_id, 0, false, null)` — zero output.
3. Clear `INDCTL_NO_CLOSURE` so the engine's 5-year abandonment
   path will eventually reclaim the building.
4. `SetText` marks the industry "DECOMMISSIONED — refused by
   Warworks rules.".
5. Best-effort `GSTile.DemolishTile` under owner-mode in case a
   future engine exposes the path.
6. `GSNews` entry directed at the owner explaining the refusal.

The player gets their money back and is told why. The building
sits inert for up to ~5 years (engine clean-up). Acceptable for
Stage 1.10; revisit if a real `GSIndustry.Demolish` API ever
lands upstream.

## Phase 3 — re-aimed at HQ-from-corner (2026-06-01)

The original Stage-1.10 Phase 3 ("HQ-sustained first Outpost")
combined two ideas:
1. The first Outpost a company funds must be within 10 tiles of
   the HQ.
2. The HQ injects a small monthly MATE trickle into that Outpost
   so it can survive without an external supply chain.

Both were ABANDONED on 2026-06-01:

- Idea 1 only existed to give the HQ a target for the injection.
  Without the injection it has no purpose — the player can build
  their first Outpost wherever within their corner area.
- Idea 2 has no public GS API path (the `GSIndustry` header has
  no writer for incoming-cargo stockpiles). The viable fallbacks
  — a new "HQ Supply Depot" industry produced by the NewGRF, or a
  Munitions Works spawned at the HQ — both interact badly with HQ
  relocation: respawning the depot on every HQ move creates a UI
  blip and a possible refund/charge loop, and the locked-in
  spawn-then-cut state machine was already a sore point in the
  planning session.

**Replacement (L2 updated).** The 10-tile rule is re-aimed at the
HQ itself: the HQ must be placed within 10 Chebyshev tiles of one
of the four map corners (`CornerAnchors`). The GS validates on
first HQ sighting in `PollHQRelocationFor` and UNDOES invalid
placements — the 2x2 HQ object is demolished under owner-mode + a
warning news fires + the player must click "Build company HQ"
again. **No snap-to-corner**: snapping was rejected 2026-06-01 on
operator request — the player chooses, the GS enforces.
Relocation attempts that violate the corner radius are rejected
through the existing relocation-feedback path. The first Outpost
has no proximity rule at all.

This is enforced via the corner anchors already used by
`EnsureResourceCoverage` — the player gets a free coverage square
of raws around their HQ as a side effect.

## Q2 — pre-HQ infrastructure gate is NOT cleanly implementable

The operator asked whether the player is also blocked from
building infrastructure (rail, road, stations, depots, signs,
terraform) before placing the HQ. They want this to be the case.

**The GS event surface does not expose per-build infrastructure
events.** Confirmed against `src/script/api/script_event_types.hpp`:

- Infrastructure events: NONE. There is no
  `ET_RAIL_BUILT`, `ET_ROAD_BUILT`, `ET_STATION_BUILT`,
  `ET_TERRAFORM`, `ET_TILE_PLAYER_OWNED`, etc.
- The only build-side events are `ET_INDUSTRY_OPEN`,
  `ET_TOWN_FOUNDED`, `ET_COMPANY_NEW`, and vehicle / engine
  lifecycle events.

The HandleIndustryOpen-style intercept used for the HQ-first
industry gate has no equivalent for infrastructure. Realistic
workarounds with their trade-offs:

| Option | What | Trade-off |
|---|---|---|
| **A. Cash clamp** | Set pre-HQ balance to a small fixed amount (just enough to fund the HQ build + a small buffer for re-attempts). On valid HQ placement, top up to £1M. | Hard enforcement (player can't afford infra). Accidental lockout if player wastes the clamp on infra and can't afford HQ. Requires knowing the HQ build cost (engine `_price` table; varies by inflation). |
| **B. Per-tick demolish sweep** | Each Tick (~daily) scan player-owned tiles; demolish anything that isn't the HQ if HQ not placed. | Hard enforcement, but expensive on large maps and noisy UX (player builds, GS rips it up next day). |
| **C. News guidance only** | Welcome news + HQ-first industry gate signal intent; no enforcement of infrastructure. | Easy. Soft enforcement only — disciplined players follow, others can cheese. |

**Decision (2026-06-01, revised same day): cash clamp.** The
initial pick was Option B (per-Tick demolish sweep,
`SweepPreHQPlayerTiles`). Reverted within the same session —
O(map_area) per pre-HQ Tick was judged too expensive.

Replacement: an economy that makes infrastructure unaffordable
until the HQ unlocks the budget.

| Knob | Value |
|---|---|
| `Config.starting_cash` | £50,000 (was £1,000,000) |
| `Config.hq_placement_reward` | £1,000,000 (new) |
| `Config.outpost_build_cost_production` | £500,000 (was £100,000) |
| `Config.outpost_cost_mode` | `"production"` (was `"testing"`) |
| `Config.outpost_free_count` | 5 (new) |
| `Config.pre_hq_infrastructure_sweep` | REMOVED |
| `SweepPreHQPlayerTiles` | REMOVED |

Flow:
1. `RegisterCompany` → `ApplyStartingFinances` sets balance to £50k.
2. Player attempts to build infrastructure — engine charges as
   normal, player burns through their £50k fast. Cannot afford any
   £500k Outpost. Industry funding still gated by L4 anyway.
3. Player places HQ. If outside corner radius → undone (L2).
   If inside → `PayHQPlacementReward` credits £1M with a news entry.
4. First 5 Outposts opened by that company are tracked in
   `outpost_count` and refunded by skipping the cost charge.
   Outpost #6 onwards costs the full £500k.

`PayHQPlacementReward` is one-shot (tracked in `hq_reward_paid`)
and idempotent on save/load. The free-Outpost counter persists too.
The welcome briefing rule #2 substitutes `Config.outpost_free_count`
into "The cost of the first N outposts will be refunded.".

## Phase 5 — raw-producer filter via GS intercept (Route B)

Chose Route B (GS-side intercept) over Route A (NewGRF property
override) for two reasons:

1. **Route A property name is uncertain.** NML exposes
   `prob_in_game` / `prospect_chance` per industry but no clear
   "exclude from fund dialog" property. Overriding vanilla
   industries to clamp `prospect_chance = 0` would also break
   prospecting (the `enable_industry_construction` setting toggled
   by `EnableRawIndustryConstruction` relies on it).
2. **Route B is certain to work.** The GS already drains
   `ET_INDUSTRY_OPEN` for every spawn; adding a raw-type filter
   takes ~10 lines and shares the same `RefundAndWreck` path as
   the HQ-first gate.

Cosmetic regression: the seven raw types still APPEAR in the Fund
Industry dialog. Clicking one debits the cost, fires the gate, and
returns the money. Player sees a news entry telling them not to
bother. Acceptable for now; if the cosmetic noise grates, revisit
Route A.

The filter is gated on `gs_funded_industries` membership so
`EnsureResourceCoverage`'s own spawns are not refused.

## Backlog items pending filing (cam-backlog service was 404 at filing time)

- **News when a company is eliminated** (enhancement, normal priority).
  When a company is bankrupted via Warworks loss conditions (HQ
  engulfed by enemy territory, voluntary surrender, time-limit
  loser), fire a `GSNews` entry announcing the elimination to
  surviving companies. Currently relies on the engine's generic
  "company bankrupt" news. Filed during Stage 1.10 implementation;
  pairs with the Stage 1.10 end-game messaging work flagged for the
  next session. Source: this notes file. **Refile via
  `./scripts/backlog add` once the backlog service responds.**

## Phase 6 — bonus_pending field retained as a tombstone

`Config.starter_cash_bonus` is now 0 (was £100M). The
`RegisterCompany` code path that consumed `bonus_pending` was
deleted; the flag itself is still toggled to `false` on first
sighting so that a save file from Stage 1.9 or earlier does not
double-credit the new £1M target on load. Tombstone can be removed
in Stage 1.11+.
