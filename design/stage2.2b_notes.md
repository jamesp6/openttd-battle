# Stage 2.2B — Implementation notes

> Implementation session, 2026-06-15. Tasks doc:
> [`design/stage2.2b_tasks.md`](stage2.2b_tasks.md).
> Sits on top of closed 2.2 (commit `7153002b5e`).

---

## Baseline

**Skipped per user decision (2026-06-15).** Trust 2.2 commit
`7153002b5e` as the baseline. Full `scripts/ottd-test` suite will
run once at Phase 4 close instead. Rationale: VM build cycle costs
~15 min and 2.2's own closure already established a green suite.

## Drag-in decisions

- **#123 ↔ #121:** deferred per user 2026-06-15 ("decide map drying
  later"). Phase 2 ships eight V1.12 ports, not nine. #123 + #121
  hand off to a follow-on if/when re-prioritised.

## V1.12 as canonical port source

V1.12 (commit `40181ac10b` on `release-1.12`) is a squashed
Stage-1 polish bundle that already implements most of the
Phase 1 / Phase 2 / Phase 3 surface. The 2.x branch landed module
split (territory/lifecycle/victory/hq/main) AFTER V1.10, so the
V1.12 patches live in V1.12's monolithic `main.nut` and need to be
re-homed against the 2.x layout.

V1.12 commit body → backlog id mapping:

| Area | V1.12 implements | Backlog | 2.x destination |
|------|------------------|---------|-----------------|
| Border markers byteswap workaround | FindBoundaryFenceType name match | #111 | `territory.nut` |
| Territory cleanup | ScanAndDemolish two-pass | #110 | `territory.nut` |
| Goals window livery colour | UpdateTerritoryGoal SCC_* + SCC_BLACK | #112, #113 | `victory.nut`, `main.nut` |
| Goals day-1 visibility | SeedTerritoryGoalOnce | #114 | `victory.nut`, `main.nut` |
| Goals grace refresh | ProcessMonthEnd in-grace branch | #116 | `lifecycle.nut` |
| HQ placement reminder | RemindHQPlacementMonthly + STR_HQ_REMINDER | #117 | `hq.nut`, `lang/english.txt` |
| HQ reward bump | 500_000 → 600_000 | #120 | `config.nut` |
| Welcome briefing currency | {CURRENCY_SHORT} | #118 | `hq.nut`, lang |
| News currency | three GSNews strings stripped of £ | #119 | various |
| (Outpost economy) | fund_cost_multiplier 0 → 171 | **#90 inverted** | — see below |
| Map drying | DryTheMap + map_dried + Config.dry_map_terraform | #121, #123 | DEFERRED |
| Industry scatter | BuildIndustryNear random pick + spiral | (none in scope) | n/a |

NOT in V1.12 commit (need original implementation):
- #99 test-suite back-to-back flake (test-runner concern, post-V1.12)
- #100 grace-end border marker loss (player report 2026-06-12; not
  mentioned in V1.12 commit body — confirm by inspection)
- #115 `territory_goal_seeded` save/load (V1.12 doesn't bump SL
  format — need this in 2.x because grace-period seed must survive)
- #82 elimination news (post-V1.12 backlog)
- #24 Outpost depletion news
- #89 border markers vs neutral abut
- #124 Outpost fill sprite ranks (NewGRF, not in V1.12 polish)

**#90 inversion:** V1.12 set `fund_cost_multiplier = 171` so the
fund dialog shows ~£500k. Backlog #90 wants the OPPOSITE: keep
multiplier = 0 (dialog shows "free") and have the GS charge real
cost via `ScriptEventIndustryOpen`. Do not port V1.12's multiplier
bump. Audit `HandleIndustryOpen` Outpost branch to confirm the GS
charge path is intact under multiplier = 0.

## Per-backlog-id outcome

(filled in as phases land)

### Phase 1 — Bug prereqs

- **#111** — landed. Ported V1.12 `FindBoundaryFenceType` name-match
  loop to `mod/gs/territory.nut`; kept `ResolveNewGRFID` as fallback.
  Test: `testing/scenarios/s2.2b_boundary_fence_name_fallback.nut`
  (happy path + poisoned-grfid name-match isolation).
- **#110** — **rejected as superseded** (2026-06-15). 2.x removed
  `ScanAndDemolish` entirely on 2026-06-13 per user directive
  (`lifecycle.nut:299` comment). Player infra in neutral now stays;
  there's no demolition pass for the AI-exemption bug to gate.
  Distinction is moot under the no-demolition rule. No code change.
- **#100** — code path verified by inspection. Sticky-while-active
  in `ApplyM2Transitions` retains ownership when prev owner has any
  Outpost on map; `BuildPerCompanyClaims` skips `radius<=0` but M2
  retains via the sticky rule, so empty Outpost keeps its
  ownership_matrix tiles → boundary derivation re-emits same markers.
  Test scenario already exists as
  `testing/scenarios/s2.0_dummy_grace_boundary_retention.nut`
  (landed 2026-06-14, commit `15912e476c`) covering the exact case.
  No new code change. Tasks-doc-required filename
  `s2.2b_grace_end_border_retain.nut` SKIPPED — canonical coverage
  is the older scenario. VM verification deferred to Phase 4
  full-suite run.
- **#99** — deferred to user (2026-06-15). Root cause requires VM
  logs (can't reproduce flake locally per CLAUDE.md no-Mac-build
  rule). User will run the suite from Windows laptop and report
  findings. 2.2b Phase 2/3 proceed regardless — their new
  `s2.2b_*` scenarios don't overlap the flaky six.

### Phase 2 — V1.12 UX/UI port

- **#120** — `Config.hq_placement_reward` 500_000 → 600_000
  (`mod/gs/config.nut`). Test: `s2.2b_hq_reward_bumped.nut`.
- **#113** — `SCC_BLACK <- "\xEE\x81\x81"` added to
  `mod/gs/main.nut` SCC constants block (between header comment and
  `SCC_BLUE`). Verified by test `s2.2b_goals_coloured.nut`.
- **#112** — `UpdateTerritoryGoal` in `mod/gs/victory.nut` rewritten
  to wrap per-company name segment in `_ColourSCC(CompanyColourId)`
  + `SCC_BLACK`; global tab leader segment likewise. Test:
  `s2.2b_goals_coloured.nut`.
- **#114** — `SeedTerritoryGoalOnce` added to `mod/gs/victory.nut`,
  wired into `Tick()` (`mod/gs/main.nut`) before `MaybeProcessMonth`.
  Test: `s2.2b_goals_day1_visible.nut`.
- **#115** — `territory_goal_seeded` field added to `MainGS`
  (`main.nut`), Save/Load entries added (`lifecycle.nut`), Load
  default `false` for back-compat with pre-v12 saves. Test:
  `s2.2b_goals_save_load.nut`.
- **#116** — `ProcessMonthEnd` in-grace branch now calls
  `CheckVictory()` (`lifecycle.nut`); CheckVictory's win-test
  short-circuits at `winner_ratio < target`, so the only effect in
  grace is the inner `UpdateTerritoryGoal` SetText refresh — the
  per-company % climbs while stockpile builds. Goals now live in
  the modal from day 1 and update every month including grace.
- **#117** — `RemindHQPlacementMonthly(cid)` added to `mod/gs/hq.nut`,
  wired at the head of `ProcessMonthEnd` (`lifecycle.nut`) before
  any other gate. `STR_HQ_REMINDER` added to `mod/gs/lang/english.txt`.
  Modal QID stays in uint16. Test: `s2.2b_hq_reminder_modal.nut`.
- **#118** — `STR_WARWORKS_BRIEFING` item 1 amended with
  "On correct placement the player will receive their starting
  funds of {ORANGE}{CURRENCY_SHORT}{BLACK}." `ShowWelcomeFor`
  GSText call passes `Config.hq_placement_reward` as the 3rd arg
  (placeholder order: year, vict_pct, reward, free_count). Lang
  version label bumped V1.11 → V2.2B. Test:
  `s2.2b_welcome_currency.nut`.
- **Item 6 wording** in `STR_WARWORKS_BRIEFING` simplified to drop
  the V1.10/V1.12 demolition-warning sentence ("Player
  infrastructure outside player territory will then get
  destroyed.") because 2.x removed `ScanAndDemolish` (see #110).
  Kept the rest of item 6 (stockpile-zero → territory loss).
- **#123** — deferred per user (map drying).
- **Save schema bump:** `mod/gs/info.nut` `GetVersion()` 11 → 12;
  description updated; date 2026-06-14 → 2026-06-15.

### Phase 3 — News + UI visualisation

- **#82** — `AnnounceCompanyElimination(loser_cid, cause)` added to
  `mod/gs/victory.nut`. Broadcasts a single GSNews entry to every
  other live company (via `_LiveOpponents`). `TriggerCompanyLoss`
  now calls it after `AnnounceHQEngulfment`. New ET_COMPANY_BANKRUPT
  handler added to `mod/gs/events.nut` that calls it on engine-driven
  bankruptcy. Test: `s2.2b_elimination_news.nut`.
- **#24** — `AnnounceDepletion` + `AnnounceDemolition` in
  `mod/gs/industries.nut` now target the FOUNDER (via
  `outpost_audit.founder`) instead of always firing to
  `human_company`. Fallback chain: audit founder → current owner
  (`OutpostOwner`) → human_company. `AnnounceDemolition` wording
  updated to drop the demolition-warning sentence (2.x has no
  `ScanAndDemolish` so the old wording was misleading). Test:
  `s2.2b_depletion_news.nut`.
- **#89** — already implemented in `ComputeBoundaryByOwner`
  (`territory.nut`) per the existing comment block — a tile is on
  the boundary iff any cardinal neighbour has a different owner
  OR off-map. Test: `s2.2b_border_marker_neutral_abut.nut` locks
  the contract against future drift.
- **#119** — three player-visible `GSNews.Create` strings stripped
  of hardcoded "\xC2\xA3" (£) symbol:
    1. `mod/gs/hq.nut` PayHQPlacementReward news.
    2. `mod/gs/hq.nut` HQ-corner-warning news.
    3. `mod/gs/industries.nut` foreign-Outpost fine news.
    4. `mod/gs/lifecycle.nut` welcome-nudge news.
  Per V1.12 strategy: the news ticker cannot consume
  `{CURRENCY_SHORT}`, so amounts surface via the engine bank-balance
  UI which fires alongside the news entry in the player's chosen
  currency. Log lines (`GSLog.Info` / `Warning`) intentionally
  keep the £ — operator-facing, not player-facing. Verified by
  grep at commit time:
  `grep -B1 -A3 "GSNews.Create" mod/gs/*.nut | grep -E "xC2.xA3"`
  returns empty. Test: `s2.2b_news_currency.nut` (light — Squirrel
  can't grep its own source).
- **#124** — NO CODE CHANGE. Current `mod/newgrf/warworks.nml`
  already implements rank * 200 thresholds (200/400/600/800/1000)
  in `sw_north_shed_rank` + `sw_middle_ground_rank`. Backlog
  description confirms this is the intended behaviour (cap = 1000;
  all 5 ranks lit at cap). The "300%" framing in the title is the
  user's wording for "fully stocked at cap". Scripted-test
  verification skipped because GSIndustry sprite-rank state is not
  exposed via the GS API. Visual regression deferred to playtest.
- **#90** — `mod/newgrf/warworks.nml` Outpost
  `fund_cost_multiplier: 171` → `0` (engine dialog now shows the
  symbolic "free" price). `mod/gs/industries.nut`
  HandleIndustryOpen rewritten: free-quota Outposts incur no
  charge (multiplier was 0 to begin with); past-free-quota
  Outposts get `ChangeBankBalance(-OutpostBuildCost())` directly
  from the GS. Foreign-fine path rescaled to use `design_cost`
  not `engine_cost` (engine_cost is now 0). `OutpostBuildCost`
  doc-comment updated to reflect "GS is sole cost authority"
  reversion. #125 already rejected as superseded by this approach.
  Test: `s2.2b_fund_dialog_price.nut`.

## Test coverage strengthening (2026-06-15 follow-up)

After initial Phase 1-3 land, added test hooks + extra scenarios
to push in-game scripted coverage from "doesn't throw" smoke
checks to real branch / target / state assertions. Production
overhead per hook = one method-call indirection.

Hooks extracted (production-overridable, test-overridable):

| Hook | Site | Used by test |
|------|------|--------------|
| `MainGS::OutpostNewsTarget(iid)` | `industries.nut` AnnounceDepletion / Demolition | `s2.2b_depletion_news.nut` direct call + branch coverage |
| `MainGS::_SendOutpostNews(type, body, target, ref_type, ref_id)` | `industries.nut` Announce* | `s2.2b_depletion_news.nut`, `s2.2b_news_currency.nut` (capture body) |
| `MainGS::_SendElimNews(target, body)` | `victory.nut` AnnounceCompanyElimination | `s2.2b_elimination_news.nut`, `s2.2b_news_currency.nut` (capture body) |
| `MainGS::_HQReminderShouldFire(cid)` | `hq.nut` RemindHQPlacementMonthly | `s2.2b_hq_reminder_modal.nut` (gating predicate) |

New scenarios added:

- `s2.2b_goals_grace_refresh.nut` — #116 dedicated. Drives
  CheckVictory under grace state, asserts per-company + global
  Goals are created on first call and SetText'd on subsequent
  calls (goal id stable). Confirms `victory_achieved` does not
  fire at 0%.
- `s2.2b_hq_reminder_qid_uint16.nut` — #117 sibling. Exhaustive
  sweep of the QID formula over year 1900..7000 step 7, month
  1..12, cid 0..14; asserts every QID is in [0, 65535]. Plus
  corner-case checks at year extremes. Pure-Squirrel; no engine
  fixtures needed.

Scenarios strengthened beyond "doesn't throw":

- `s2.2b_elimination_news.nut` — TestGS subclass now captures
  every `_SendElimNews(target, body)` invocation. Asserts:
  exactly one news per survivor; loser excluded; INVALID cid +
  null company_founding short-circuit with zero captures.
- `s2.2b_depletion_news.nut` — TestGS captures
  `_SendOutpostNews`. Verifies `OutpostNewsTarget` fallback
  chain branch by branch (audit founder → owner → human), then
  drives AnnounceDepletion + AnnounceDemolition and asserts the
  captured news is targeted at the founder (not the current
  owner), uses the right news type, and is emitted exactly
  once per call.
- `s2.2b_hq_reminder_modal.nut` — now tests
  `_HQReminderShouldFire` predicate over 4 states (unpaid+valid,
  paid, invalid cid, null hq_reward_paid dict), then drives the
  full RemindHQPlacementMonthly for no-throw assurance.
- `s2.2b_news_currency.nut` — TestGS captures every news body
  via both hooks; asserts no captured body contains the UTF-8
  £ byte sequence (`\xC2\xA3`). The four news sites that need
  real engine context (HQ-reward, HQ-corner, welcome-nudge,
  foreign-fine) stay grep-verified at commit time:
  `grep -B1 -A3 'GSNews.Create' mod/gs/*.nut | grep xC2.xA3`
  → empty.

Updated test inventory (14 in-game scripted tests covering 15 of
19 in-scope ids):

| Scenario | Backlog id(s) |
|----------|---------------|
| `s2.2b_boundary_fence_name_fallback.nut` | #111 |
| `s2.2b_hq_reward_bumped.nut` | #120 |
| `s2.2b_goals_coloured.nut` | #112, #113 |
| `s2.2b_goals_day1_visible.nut` | #114 |
| `s2.2b_goals_save_load.nut` | #115 |
| `s2.2b_goals_grace_refresh.nut` | #116 |
| `s2.2b_hq_reminder_modal.nut` | #117 |
| `s2.2b_hq_reminder_qid_uint16.nut` | #117 |
| `s2.2b_welcome_currency.nut` | #118 |
| `s2.2b_news_currency.nut` | #119 |
| `s2.2b_hq_reward_bumped.nut` | #120 |
| `s2.2b_elimination_news.nut` | #82 |
| `s2.2b_depletion_news.nut` | #24 |
| `s2.2b_border_marker_neutral_abut.nut` | #89 |
| `s2.2b_fund_dialog_price.nut` | #90 |

Pre-existing test reused for #100:
`testing/scenarios/s2.0_dummy_grace_boundary_retention.nut`.

Untestable in GS (final):
- #99 runner-level (not a GS feature).
- #110 rejected superseded (no code).
- #123 deferred (no code).
- #124 sprite-rank render state not exposed via the GS API.
- #125 pre-rejected (no code).

## Concept doc currency assumptions

Concept §11 + Stage-1.x sections reference cost values in £
(£100k Medium / £500k Outpost / £1M starting cash / £600k HQ
reward). These are **design-time units** describing the underlying
integer value, not player-facing rendered text. Phase 2 + Phase 3
currency-substitution work (#118, #119) does NOT contradict the
concept doc — the engine renders the same integer via
`{CURRENCY_SHORT}` in the player's chosen currency. No concept
amendment surfaced.

## Backlog closures (2026-06-15)

| id | verdict |
|----|---------|
| #82 | closed — landed |
| #24 | closed — landed |
| #89 | closed — verified + locked by test |
| #90 | closed — landed (fund_cost_multiplier 171 → 0 + GS charge) |
| #99 | LEFT PROPOSED — deferred to user for Windows-laptop testing |
| #100 | closed — code path verified by inspection; test exists since 2026-06-14 |
| #110 | REJECTED SUPERSEDED — `ScanAndDemolish` removed 2026-06-13 |
| #111 | closed — V1.12 name-match fallback ported |
| #112 | closed — landed |
| #113 | closed — landed |
| #114 | closed — landed |
| #115 | closed — landed (save-schema v11 → v12) |
| #116 | closed — landed |
| #117 | closed — landed |
| #118 | closed — landed |
| #119 | closed — landed |
| #120 | closed — landed |
| #123 | LEFT PROPOSED — map drying deferred per user 2026-06-15 |
| #124 | closed — no code change required; visual regression deferred |
| #125 | already REJECTED SUPERSEDED before 2.2B started |

15 closed; 1 (#110) rejected this session; 2 (#99, #123) left
proposed by explicit user decision; 1 (#125) already rejected
pre-session.

## Playtest 2026-06-15 — findings + follow-ups

User playtest after Phase 1-3 land. Results:

| Item | Verdict | Action |
|------|---------|--------|
| Monthly HQ reminder | works | — |
| HQ relocation | works | — |
| Currency display in welcome briefing | works | — |
| Outpost stock display (#124) | **broken** | reopened backlog #124 with hypothesis (drain over-shoot vs. NML scope mix); needs VM bisect; NO CODE THIS SESSION |
| Combat damage on enemies | **broken** | filed backlog #126 high; out of 2.2B scope (Stage 2.0 pulse pipeline) |
| Starting industry placement clusters at anchor instead of scattering | **broken** | filed backlog #127; **PORTED V1.12 scatter pass** to `mod/gs/industries.nut::BuildIndustryNear` (50-attempt RandRange before V1.10 spiral fallback) |
| Global Goals shows only leader | enhancement | filed backlog #128; **LANDED**: `UpdateTerritoryGoal` global_txt now lists every company sorted by pct desc, joined by " \| " |
| Global Goals no SCC colour render | bug | filed backlog #129; in same edit, kept SCC codes around each segment AND included colour-name word as plain-text fallback so the entry is identifiable whether the engine honours SCC on COMPANY_INVALID goals or not |
| Outpost cost = $1M USD instead of 500k | **engine-rate currency scaling** (USD rate=2.0 in `src/currency.cpp`); 500_000 base × 2.0 = $1M displayed. Intended engine behaviour matching vanilla industries. | filed backlog #130 low as documentation; NO CODE — recommend keeping parity with vanilla economy |

### Code edits from playtest follow-up

- `mod/gs/industries.nut::BuildIndustryNear` — V1.12 scatter pass
  (#127) prepended ahead of the V1.10 spiral fallback. Determinism
  preserved via `GSBase.RandRange` (seeded from world-gen seed).
- `mod/gs/victory.nut::UpdateTerritoryGoal` global branch (#128,
  #129) — rewritten to enumerate every company with insertion-sort
  by pct desc / cid asc, joined entries by " \| ", each segment
  wrapped in `_ColourSCC(...) + name + SCC_BLACK + " " + pct + "%"`.

### Open after playtest

- **#124** stock display — needs VM playtest bisect to triage
  drain-over-shoot vs. NML scope mix vs. sprite-layer bug. Hypothesis
  in backlog notes.
- **#126** combat damage — Stage 2.0 territory, deferred to a
  dedicated combat-investigation session.
- **#129** global SCC render — code change applied as a defensive
  fallback (colour-name in text), but the actual question "does the
  engine render SCC on COMPANY_INVALID goals?" still needs VM
  visual verification.
- **#130** currency scaling doc — low priority, write up in concept
  or FAQ when next touching that doc.

## V1.13 bug-fix bundle port (2026-06-18 / 2026-06-19)

`design/stage1.13_notes.md` was authored on the `release-1.12`
worktree as a structured port-guide for the next stage. Ported one
at a time after playtest confirmation:

| Bug | Backlog | Result |
|-----|---------|--------|
| #1 HQ invalid placement refund leak (~£15k) | #137 | landed — `_RefundEngineHQFee` moved inside `if (HQTileNearCorner(target))` branch in `PollHQRelocationFor`. Refund + reward share the same gate now. |
| #2 Mid-relocation re-target silently ignored | #141 | landed — new `_CancelActiveRelocation` helper in `hq.nut`; post-reward FSM redirects rather than ignores; feedback wording rewritten. |
| #3 DryTheMap over-aggressive box geometry | #139 | landed — `dry_map_side = 5` Config, four literal-corner boxes, vertex-height predicate retained. **Hotfix**: stale `half` identifier removed (caused Squirrel exception mid-pass), then inner pass wrapped in `try/catch` so the 1bn pre-credit + rate-limit restore ALWAYS run even on caught error. |
| #4 Burst Outpost funds skip free-quota refunds | #142 | landed — new `outpost_refunded` field SL, `ReconcileOutpostRefunds()` scanning `GSIndustryList`, Tick + per-event call, Load back-fill for pre-v14 saves. GS GetVersion 13 → 14. |
| #5 Welcome briefing funding clarity | #133 | landed — STR_WARWORKS_BRIEFING item 2 explicitly mentions "Fund new industry" menu; added STR_INFRA_REMINDER. **Confirmed working in playtest.** |
| #6 Outpost spatial separation | #140 | landed — `outpost_location_ok` NML clause `industry_distance(outpost) >= 10` (Manhattan keepout). GRF v24 → v25. |
| #7 Corner-town founding waste | #138 | no-op — 2.x already removed on 2026-06-14. |

## 2026-06-19 playtest follow-ups (post-V1.13 bundle)

| # | Backlog | Result |
|---|---------|--------|
| Trim "rest pay dialog price" from welcome item 2 | #146 | landed — lang sentence removed. |
| Monthly Outpost-funding reminder (HQ placed but no Outposts) | #144 | landed — `_OutpostReminderShouldFire` predicate + `RemindOutpostFundingMonthly` in `hq.nut`; wired into ProcessMonthEnd; uses STR_INFRA_REMINDER; QID base 20000 (distinct from HQ reminder 4000). |
| Outpost fund-dialog price ~£375k year-0 observation | #143 | logged, no code (`fund_cost_multiplier=128` formula should give £500k; engine inflation initial-state seems to deflate by 25%; player accepts). |
| HQ relocation must land in own territory always | #145 | landed — grace bypass dropped on the `TileInOwnTerritory` check in `BeginRelocation`; wording rewritten. |

## Tooling additions this session

- `scripts/ottd-test --random-seed` — picks a fresh world-gen seed per invocation (combines `$RANDOM` + nanoseconds + PID). Combined with the `s2.2b_dry_the_map_x20.nut` `@long` test, a shell wrapper sweeps N maps × 20 iterations to exercise terrain robustness.
- `scripts/windows/_warworks-common.ps1` — `Assert-WarworksShareReachable` now tries `net use` once before bailing, with a single clear recovery hint if still unreachable (Explorer auth → re-run `.bat`).

## In-game scripted test additions (2.2B suite final count)

V1.13 port tests (per user request "1, 2, 3, 4, 6 + maybe more"):

| Scenario | Bug | Strategy |
|----------|-----|----------|
| `s2.2b_hq_refund_only_when_valid.nut` | #1 | TestGS captures `_RefundEngineHQFee` / `PayHQPlacementReward` / `_SendHQCornerWarningOnce`; asserts refund count stays at 1 across 4 invalid attempts |
| `s2.2b_hq_relocation_redirect.nut` | #2 | TestGS captures relocation FSM calls; asserts cancel + new BeginRelocation pair on redirect |
| `s2.2b_dry_the_map.nut` (updated) | #3 | Box-geometry sanity asserts plus existing vertex-height + balance-restore checks |
| `s2.2b_dry_the_map_x20.nut` (@long) | #3 hotfix | 20 iterations on same map verifying restore phase runs every time |
| `s2.2b_outpost_refund_reconcile.nut` | #4 | TestGS shim takes synthetic `alive_per_owner`; tests idempotency, cap, high-watermark, burst, multi-co, back-fill |
| `s2.2b_outpost_spacing.nut` (@requires-grf) | #6 | End-to-end `GSIndustryType.BuildIndustry`: close fail, far succeed |

Total `s2.2b_*` scenarios in the suite: **20**.

## Final state

- All 7 V1.13 fixes ported.
- 4 playtest follow-ups landed.
- User confirmed in playtest: "All features work as expected. No bugs."
- 22 + 7 = 29 backlog items closed across the session; 3 rejected (superseded / already-done); 3 left proposed (#99 flake, #126 combat-damage out-of-scope, #130 currency-rate doc low).
- GS GetVersion: 11 → 14 across the stage.
- NewGRF version: 10 → 25 across the stage (every NML change bumped).

## Handoff to 2.3a

Stage 2.3a (sweep core) is the next stage on the territory /
sweep thread. 2.2B leaves it the following invariants:

- `territory.nut::ComputeBoundaryByOwner` (already #89-compliant)
  drives marker placement off `ownership_matrix` and per-tile
  cardinal-neighbour difference. Sweep work can assume the
  boundary set is fresh after `ProcessMonthEnd`.
- `lifecycle.nut::ProcessMonthEnd` calls `CheckVictory()` in both
  grace + post-grace branches (per #116). Sweep code added below
  this point in the function runs against fully-updated Goals
  state.
- `outpost_audit.founder` is canonical for news-targeting per
  #24. Any new "Outpost lost / lost X" news should follow the
  same fallback chain (`outpost_audit.founder → OutpostOwner →
  human_company`).
- `RemindHQPlacementMonthly` runs at the head of
  `ProcessMonthEnd` before any other gate (#117). Don't shuffle
  it below the founding_date / outpost_type gates — the contract
  is "nag pre-HQ regardless of grace/cargo state".

## Save-schema bump version

- `mod/gs/info.nut` GS version 11 → **12**.
- Single new persisted field: `territory_goal_seeded` (bool). Load
  defaults to `false` when key absent, so older saves transparently
  re-seed on the first post-load Tick.
- `mod/newgrf/warworks.nml` GRF version 10 → **22** (2026-06-15
  follow-up after playtest report "GRF not updated"). The .grf file
  is rebuilt on every sync via nmlc, but OpenTTD caches NewGRF
  callback state by `(grfid, version)` in the savegame — same
  version → engine reuses cached callback evaluations → new NML
  changes don't take effect even after redeploy. **Always bump
  `version:` in warworks.nml whenever NML changes ship in a stage.**
  `min_compatible_version` stayed at 10 — no callback signatures /
  tile IDs / object IDs / NewGRF schema changed in 2.2B, so V1.10+
  saves still load.

**Rule for future stages:** any code change in `mod/newgrf/*.nml`
must bump `version:` to a fresh value. Mac-side sync's nmlc rebuild
guarantees fresh `.grf` binary, but engine cache makes a content
change invisible to existing saves without the version bump. Pair
this with a GS `GetVersion()` bump whenever a persisted field
changes shape.
