# Stage 1.10 — Single-player finishing touches: HQ-first opening, starter rules, new-player guidance

> Stage 1.10 wraps the Stage 1 prototype into a self-contained
> single-player opening: the player must place their HQ before
> anything else, the HQ alone sustains the first Outpost, and a
> first-time welcome window puts the objective and special rules
> in front of the player. The features land in 1.10 but are
> intentionally generic — every later stage inherits them.
>
> No multiplayer, no enemy. Single human company.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §11 — locked design parameters (note: this
>   stage edits §11; see Phase 7)
> - `design/stage1.9_tasks.md` — most recent task-file template
> - `mod/gs/main.nut` — existing HQ-relocation poll, RegisterCompany,
>   HandleIndustryOpen, EnsureResourceCoverage
> - `mod/gs/config.nut` — `starter_cash_bonus`, raw-pin knobs
> - `mod/gs/info.nut` — GS name + version strings
> - `mod/newgrf/warworks.nml` — `grfid`, `name`, `version`
>
> **Stage 1.10 scope (6 items, derived from operator brief 2026-06-01):**
> 1. Mandatory HQ placement before any other build (hard block).
> 2. HQ produces enough MATE to sustain one Outpost on its own —
>    GS-injected directly to the first Outpost, supply gated by
>    territory + HQ stability.
> 3. First-time welcome window on HQ placement — modal-style pop
>    backed by a persistent Story Book page.
> 4. Remove raw-material producers (Coal Mine, Oil Well/Rig, Iron
>    Ore Mine, Farm, Forest, Power Plant) from the fund-industry
>    dialog.
> 5. Player starting balance fixed at exactly £1,000,000 cash,
>    zero loan, max loan disabled.
> 6. Rename GS + GRF display strings to "Warworks (V1.10)".

---

## Locked decisions (planning session 2026-06-01, revised 2026-06-01 post-impl)

Treat as immutable for the rest of this task file. The L1a / L3
revision was driven by Q1 reconsideration during implementation; the
welcome-text revision (L5) was driven by Q2.

- **L1 — Player places the HQ; no GS pre-place.** The GS does NOT
  auto-place a company HQ. Player clicks the vanilla "Build company
  HQ" toolbar button. Until then every other industry-funding
  attempt is hard-blocked (L4).
- **L1a — HQ does NOT produce / supply Materiel.** The
  GS-MATE-injection model originally proposed for L1 was abandoned
  on 2026-06-01 (no public `GSIndustry` setter for incoming
  stockpile; the HQ-Supply-Depot workarounds interacted badly with
  HQ relocation). The player's first Outpost is supplied via the
  normal Munitions Works chain.
- **L2 — HQ within 10 tiles of a corner.** Replaces the abandoned
  "first Outpost within 10 of HQ" gate. Validates HQ placement
  against `Config.hq_corner_max_distance` (default 10) Chebyshev
  tiles to the nearest of the four `CornerAnchors`. First-sight
  violations are snapped to the nearest corner via `BuildCompanyHQ`
  + a news entry; relocation attempts that violate the radius are
  rejected via the existing relocation-feedback path. The first
  Outpost has no proximity rule.
- **L3 — (removed)**. Existed only to service the abandoned L1a.
- **L4 — HQ-first gate strictness.** Hard block. Any Outpost or
  facility funded while `GetCompanyHQ() == TILE_INVALID` is
  best-effort razed + refunded on the next industry-open event.
- **L4a — Pre-HQ infrastructure gate (cash clamp).** Same spirit
  as L4 but for infrastructure (rail, road, stations, depots,
  signs, terraform). The GS event surface has no per-build
  infrastructure hook (verified against
  `src/script/api/script_event_types.hpp`), so direct intercept is
  impossible. An initial per-Tick map-sweep implementation
  (`Config.pre_hq_infrastructure_sweep`) was reverted same day
  (2026-06-01) as too costly (O(map_area) per pre-HQ Tick).
  Replaced with the L6 cash clamp: starting cash £50k is too
  small to fund meaningful infra or any £500k Outpost; the £1M
  reward unlocks only on valid HQ placement.
- **L5 — Welcome surface (user-composed copy).** Three layers
  sharing one canonical body text (see `BuildWelcomeBody` in
  `mod/gs/main.nut`):
  - Pre-HQ `GSNews` nudge on company first sight — "Build your
    headquarters within 10 tiles of a map corner to begin."
  - Post-HQ modal `GSGoal.Question` (QT_INFORMATION, OK button)
    rendering the full briefing copy; falls back to a news
    pointer at the Story Book toolbar if Question is refused.
  - Persistent `GSStoryPage` "Warworks Briefing" with the same
    body.
  - Runtime substitutions: version string ("V1.10"), end-of-match
    year (founding date + `Config.match_months`, default 30),
    author tag ("YK7942").
- **L6 — Economy (revised twice on 2026-06-02).** Final shape:
  £500k cash up front, no loans → £1M HQ reward on valid placement
  → £500k Outpost cost with first 5 free per company. The brief
  detour through a £250k+£250k cash/loan split was reverted on
  UX grounds (loan adds clicks without strategic depth). Config
  knobs: `starting_cash`, `max_loan_amount` (= 0),
  `hq_placement_reward`, `outpost_build_cost_production`,
  `outpost_free_count`. The free-quota count is substituted into
  the welcome briefing rule #2 wording at render time so the
  player always sees the live number.

---

## Phase 0 — Prerequisites

- [ ] Stage 1.9 complete and tagged (`stage-1.9-prototype` or
      `stage-1.9-partial`). The Outpost art + worldgen reliability
      are not gating prerequisites for the 1.10 changes, but a
      stable baseline build makes regression triage easier.
- [ ] Confirm the `GSGoal.Question` modal can ship a "see briefing"
      button that opens a specific Story Book page on click. If
      the API does not support that (it may only deliver answer
      events back to the GS), fall back to L5's news-ticker
      variant: the news entry tells the player "Open the Story
      Book for full rules". Record the verdict in
      `design/stage1.10_notes.md`.
- [ ] Confirm `GSGameSettings.SetValue("difficulty.max_loan", 0)`
      writes successfully at GS start AND that
      `GSCompany.SetLoanAmount(0)` is honoured after company
      creation. Record the verified setting key + write timing.

## Phase 1 — Rename to "Warworks (V1.10)" (low-risk warmup)

Lands the cosmetic version bump first so the rest of the phases
ship under the new name.

- [ ] `mod/gs/info.nut`:
      - `GetName()` → `"Warworks (V1.10)"`.
      - `GetVersion()` → `10`.
      - `GetDescription()` → rewrite to reflect Stage 1.10's
        single-player opening (HQ-first, £1M cash, welcome
        briefing, raw producers removed from fund dialog). Keep
        ≤200 chars.
      - `GetDate()` → today's date at implementation time.
      - `GetAPIVersion()` → keep `"1.11"` unless Phase 0 verification
        reveals we need a newer call.
- [ ] `mod/newgrf/warworks.nml`:
      - `STR_GRF_NAME` (in `mod/newgrf/lang/english.lng`) →
        `"Warworks (V1.10)"`. Audit description string too.
      - `version` → `10`. `min_compatible_version` → `10` (this
        stage's GS-injection state + HQ-first gate are not
        save-compatible with v9 prototypes).
- [ ] Build + load a fresh game; verify the GRF list and the GS
      selection dropdown both show `Warworks (V1.10)`.

## Phase 2 — HQ-first hard-block gate (L4)

Implements the rule that nothing else may be built until the
company has an HQ.

- [ ] Add `MainGS::HasHQ(company_id)` returning
      `GSCompany.GetCompanyHQ(company_id) != GSMap.TILE_INVALID`.
- [ ] Extend `MainGS::HandleIndustryOpen(industry_id)`: when the
      industry owner is a human company AND `HasHQ(owner)` is
      false, demolish the industry, refund the engine charge, and
      emit a `GSNews` entry directed at that company:
      `"Build your HQ before funding industries."` Use the
      existing `GSCompany.ChangeBankBalance(... EXPENSES_OTHER ...)`
      pattern from the £500k first-facility refund (line ~698).
- [ ] Demolition path: prefer `GSIndustry.Demolish` if available;
      otherwise impersonate the owner via `GSCompanyMode` and
      raze the tile via the standard demolish command. Record the
      chosen path in notes.
- [ ] Test: with a brand-new game, attempt to fund an Outpost
      before placing the HQ. Expected: industry is razed within
      one tick, full refund, news entry, GS log line. Place the
      HQ, fund another Outpost — succeeds normally.
- [ ] Edge case: starter resource-coverage industries are funded
      by the GS itself in `EnsureResourceCoverage` and must NOT
      trip the gate (the GS funds them, not the player). Verify
      `HandleIndustryOpen` either filters on owner ≠ GS or runs
      coverage BEFORE the human company is registered. Add a
      regression check.

## Phase 3 — HQ-from-corner placement (L2, post-revision)

> **REVISION 2026-06-01.** The original Phase 3 ("HQ-sustained first
> Outpost") was abandoned during implementation — see the revised
> L1a / L2 / L3 locks above and `design/stage1.10_notes.md`. The
> retained scope is HQ-from-corner enforcement: validate placement
> against `Config.hq_corner_max_distance` (default 10) Chebyshev
> tiles, snap invalid first placements to the nearest corner via
> `BuildCompanyHQ` + news, reject invalid relocations via the
> existing relocation-feedback path. Implemented in
> `PollHQRelocationFor` (first-sight branch) and `BeginRelocation`.
> The original Phase-3 bullets below are kept as a historical
> record only.

### Original Phase 3 plan (HISTORICAL — superseded)

- [ ] State: add `first_outpost` table on `MainGS` keyed by
      company_id, value `{ industry_id, location_tile,
      supply_active }`. Persist via the existing save hooks.
- [ ] Funding-time proximity gate (L2): in `HandleIndustryOpen`,
      when an Outpost is funded AND the owner's `first_outpost`
      slot is empty, check Chebyshev distance to the HQ tile. If
      > 10, demolish + refund + news (`"Your first Outpost must be
      within 10 tiles of the HQ."`). If ≤ 10, populate the
      `first_outpost` slot and mark `supply_active = true`.
- [ ] Monthly MATE injection: extend the monthly tick handler to,
      for each company with `first_outpost.supply_active == true`,
      call `GSIndustry.SetIncomingCargoWaiting(industry_id,
      mate_cargo_id, current + monthly_rate)` (or the closest
      equivalent — confirm the script API supports incoming-cargo
      injection on a player-owned industry; fall back to a
      vehicle-style `GSCargoMonitor` workaround if not).
- [ ] Injection rate calibration: pick a rate equal to the
      Outpost's monthly MATE consumption (per `warworks.nml`
      `produce_256_ticks` ≈ 8/month) plus a 25% margin so that an
      Outpost with no other supply holds a steady non-zero
      stockpile but does NOT accumulate beyond a small buffer.
      Tune via playtest; record final number in
      `design/stage1.10_notes.md`.
- [ ] Supply-cut conditions (L3): the monthly tick re-evaluates
      `supply_active`. Set it to `false` (permanently) if:
      - the recorded `industry_id` is no longer valid
        (`GSIndustry.IsValidIndustry` returns false), OR
      - `OutpostOwner(industry_id) != company_id` (ownership
        changed), OR
      - the Outpost's current `location_tile` is no longer in
        the company's own territory (re-use the existing
        territory check from the Stage 1.4 / 1.5 path), OR
      - HQ relocation: hook into `PollHQRelocation` — when a
        company successfully completes an HQ relocation (the
        engine call `BuildCompanyHQ(T)` in step 5 of
        `PollHQRelocationFor`), set `supply_active = false` for
        that company. The cut is permanent; no resumption logic.
- [ ] Emit a `GSNews` entry on each transition `true → false`
      describing the cause.
- [ ] Test cases:
      - Fund first Outpost within 10 tiles → supply ticks
        monthly; stockpile holds steady at the buffer level even
        with zero external MATE delivery.
      - Fund first Outpost outside 10 tiles → demolished + refunded.
      - Demolish the first Outpost manually → supply state goes
        inactive permanently. Funding a NEW Outpost does NOT
        revive supply (the first slot is one-shot).
      - Relocate the HQ → supply cuts the moment the relocation
        completes.

## Phase 4 — First-time welcome briefing (L5)

- [ ] Create a persistent `GSStoryPage` titled "Warworks Briefing"
      registered at GS start. Page body covers:
      - Objective (single-player Stage 1.10 framing — last
        company standing / territory at timer expiry — pull
        wording from concept §11 §"Win conditions").
      - Special rules a new player needs to know up-front:
        1. Place your HQ first.
        2. First Outpost must be within 10 tiles of HQ.
        3. Your HQ produces enough Materiel to sustain that one
           Outpost.
        4. Move the HQ and that free supply is gone for good.
        5. Raw producers (Coal, Oil, Iron Ore, Farm, Forest,
           Power Plant) cannot be funded — they only appear via
           map gen.
        6. Starting balance £1M, no loans available.
      - The page must be re-openable from the Story Book toolbar
        button at any later point.
- [ ] First-HQ-placement trigger: extend `PollHQRelocation` (or
      a sibling daily poll) to detect each company's FIRST
      transition `GetCompanyHQ() == INVALID → valid`. On that
      transition:
      - Fire a `GSGoal.Question` (modal) titled "Welcome to
        Warworks" with a short summary and two buttons: `Open
        Briefing`, `OK`.
      - On the `Open Briefing` button-press event (caught via
        `GSEventGoalQuestionAnswer`), open the Story Book page
        if the engine supports it. If Phase 0 verification ruled
        the open-on-answer path out, fall back to emitting a
        `GSNews` ticker entry pointing the player at the
        toolbar.
- [ ] Idempotency: track per-company `welcome_shown` flag; never
      fire the welcome twice for the same company. Persist via
      save hooks.
- [ ] Test: start a new game → no welcome until HQ placed. Place
      HQ → modal pops, persistent page is available in the Story
      Book. Click `Open Briefing` → page opens (or news fallback
      fires). Save + load → welcome does not re-trigger.

## Phase 5 — Raw-producer fund-list removal

Removes Coal Mine, Oil Well, Oil Rig, Iron Ore Mine, Farm, Forest,
Power Plant from the engine's "Fund new industry" dialog. World
generation still spawns them, and `EnsureResourceCoverage` still
funds them via `GSIndustry.BuildIndustry`.

- [ ] Decide route during implementation:
      - **Route A — NewGRF property override.** Override each
        vanilla industry block in `warworks.nml` with
        `prob_in_game` left untouched but `prospect_chance`
        and `appears_in_fund_list` (verify exact NML property
        name) set so the engine omits them from
        `IsAvailableForFunding`. Cleanest if it works.
      - **Route B — GS-side intercept.** Identify the seven
        vanilla types at GS start; in `HandleIndustryOpen`,
        when a human company funds one of them, demolish and
        refund with a news entry. Always works; player still
        sees the entries in the dialog (cosmetic regression).
      - **Route C — Both.** A + B as belt-and-braces.
- [ ] Verify the chosen route does NOT break
      `EnsureResourceCoverage` (the GS funds these same industries
      during post-gen setup). The GS path runs under a
      `GSCompanyMode(GSCompany.DEITY)` or `COMPANY_INVALID` —
      confirm the intercept filters on player-owned funding only.
- [ ] Test: open the Fund Industry dialog mid-game. Under Route A
      the seven types are absent; under Route B they appear but
      are demolished + refunded on click. World gen still
      produces them, and the resource-coverage pass at game start
      still works.

## Phase 6 — £1M cash, zero loan, no borrowing (L6)

- [ ] At GS start (before company registration), call
      `GSGameSettings.SetValue("difficulty.max_loan", 0)` so the
      Finances window cannot show a positive loan-available
      figure.
- [ ] In `RegisterCompany`, after the existing founding-date
      record:
      - `GSCompany.SetLoanAmount(0)` to clear any vanilla
        starting loan.
      - Read `GSCompany.GetBankBalance(cid)`; compute delta to
        £1,000,000; apply via `GSCompany.ChangeBankBalance(cid,
        delta, EXPENSES_OTHER, GSMap.TILE_INVALID)`.
      - Skip the existing `starter_cash_bonus` block — it is
        superseded by the explicit £1M target. Either delete the
        Config knob or set its default to 0 and gate the block
        on `if (starter_cash_bonus > 0)` so older save files
        still load.
- [ ] Verify the Finances window shows: Bank balance £1,000,000,
      Loan £0, Max loan £0.
- [ ] Edge case: if the player has spent any cash in the brief
      window between vanilla-start and GS-start (unlikely in SP
      but possible if the GS init defers), the delta calculation
      still targets exactly £1M — over-credit, not under-credit.
      Document this in notes.

## Phase 7 — Concept doc updates + hand-off

- [ ] Edit `design/concept.md` §11 to reflect the locks L1-L6:
      - Replace the "starter Outpost adjacent to HQ, pre-stocked
        with Materiel" paragraphs (lines ~846-877) with the new
        model: HQ-mandatory-first, player funds the first Outpost
        within 10 tiles of HQ, GS injects MATE while the
        conditions in L3 hold.
      - Add a new bullet under §11 "Locked design parameters"
        for the £1M cash-only starting balance (L6) and the
        Welcome Briefing surface (L5).
      - Add a bullet for the raw-producer fund-list removal.
- [ ] Edit `mod/README.md` if the install/run sections reference
      "Stage 1.6" or older — bump to `(V1.10)`.
- [ ] Tag the build (`stage-1.10-prototype`).
- [ ] Mark backlog items complete with notes. File NEW backlog
      items for any open questions surfaced during playtest
      (rate calibration, modal-vs-news fallback, etc.).
- [ ] After 1.10 the prototype is the "shippable single-player
      product floor": the player can start a fresh game, get
      told what to do, has the right amount of money, can only
      fund the buildings the game expects them to fund, and the
      starter loop (HQ → first Outpost → MATE-fed territory) is
      self-contained.

---

## Reference index

| Doc / file | Why |
|---|---|
| `design/concept.md` §11 | Locked params — Phase 7 edits §11 to match L1-L6 |
| `mod/gs/main.nut` | `HandleIndustryOpen` (gate + filter hooks), `PollHQRelocation` (HQ-state change), `RegisterCompany` (starting balance), `EnsureResourceCoverage` (GS-funded raws — must bypass Phase 5 intercept) |
| `mod/gs/info.nut` | Rename + version bump (Phase 1) |
| `mod/gs/config.nut` | `starter_cash_bonus` retire/zero in Phase 6 |
| `mod/newgrf/warworks.nml` | `grfid` / `name` / `version` bump (Phase 1); Phase 5 Route A vanilla-industry overrides |
| `mod/newgrf/lang/english.lng` | `STR_GRF_NAME` string for Phase 1 |
| Backlog | File any 1.10 playtest follow-ups |

## Out of scope for Stage 1.10

- Multiplayer / enemy logic (Stage 2.x).
- HQ-relocation supply-resumption logic (L3 makes the cut
  permanent — deferred indefinitely).
- Any rebalancing of Outpost Materiel-burn rates (Phase 3
  calibration tunes the injection to whatever the current burn
  is; the burn itself is untouched).
- C++ patch fork changes — every item in this stage lives in the
  GS + NewGRF layers (Tier A/C).
- A standalone-distribution build (bundled binary + installer).
  That is the separate-repo product fork discussed pre-planning
  and is out of this stage's mod-only scope.
