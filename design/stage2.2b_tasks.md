# Stage 2.2B — Post-2.2 backlog absorption: 2.2 bug prereqs + V1.12 UX/UI port + News & visualisation

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> 2.2 was declared complete before the V1.12 port backlog and the
> news/visualisation enhancements were known to belong with it.
> 2.2B picks up that work as a follow-on against the closed 2.2
> baseline.
>
> Three logical groups in one sub-stage because they share
> touchpoints (`territory.nut`, `lifecycle.nut::ProcessMonthEnd`,
> `victory.nut` Goals plumbing, news strings):
> 1. **Bug prereqs** — would have gone into a 2.2 Phase 0
>    expansion. Land first because every subsequent phase reads
>    `territory.nut` or the test runner.
> 2. **V1.12 UX/UI port** — coherent feature cluster cherry-picked
>    from the V1.12 branch.
> 3. **News + UI visualisation** — distinct UI surface (news,
>    map markers, industry-window cosmetics).
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §S2-1, §S2-2, §S2-4, §S2-7
> - `design/stage2.2_tasks.md` — closed; baseline this work sits
>   on top of
> - `design/stage2.2_notes.md` — what 2.2 actually landed
> - `design/stage2.0b_notes.md` — module layout (`territory.nut`,
>   `victory.nut`, `lifecycle.nut`, `hq.nut`)
> - The V1.12 source files this work ports from (specify in
>   `design/stage2.2b_notes.md` as the session opens)
>
> **Stage 2.2B scope:**
> 1. 4 bug prereqs (#99, #100, #110, #111).
> 2. 9 V1.12 UX/UI ports (#112, #113, #114, #115, #116, #117,
>    #118, #120, #123).
> 3. 6 news + visualisation items (#82, #24, #89, #119, #124, #90).
> 4. Backlog #125 already rejected as superseded by #90 during
>    the 2026-06-15 planning session.

---

## Locked decisions

- **No new mechanic.** Every change is a bug fix, a feature port
  from V1.12, or a cosmetic / news enhancement. If implementation
  surfaces a mechanic that needs a concept lock, STOP and surface
  per `CLAUDE.md` §14.
- **2.2 baseline is the starting point.** Do not re-open 2.2's
  closed phases. If a 2.2 lock conflicts with a port, surface to
  the user.
- **Save-schema bumps land together.** Phase 2 ports add multiple
  persisted fields (`territory_goal_seeded`, `map_dried`); bump
  the schema version once for the group.
- **Drag-in policy for #123 ↔ #121.** #123 is the save/load for
  the `map_dried` flag; #121 (DryTheMap terraform pass) is its
  producer. Default: land #123 as save/load only with a permanent
  `false` default; drag in #121 if the implementation session
  prefers to ship producer + state together. Surface the call to
  the user before committing.
- **#90 supersedes #125.** #125 was rejected on 2026-06-15.
  Phase 3 implements #90 (fund-dialog price = 0).

---

## Phase 0 — Prerequisites

- 2.2 is closed; `stage2.2_notes.md` exists and documents what
  landed.
- Full scripted-test suite green on the post-2.2 baseline
  (`scripts/ottd-test` → all PASS before any 2.2B edit).
- Backlog reflects the 19 ids in scope.

**Exit:** baseline test result recorded in `stage2.2b_notes.md`
under "Baseline".

---

## Phase 1 — Bug prereqs

Land all 4 before Phase 2 or 3 touches `territory.nut` or the
test runner. These were the items earmarked as "2.2 Phase 0
prereqs" during planning; 2.2 closed before they landed there.

- **Backlog #99** — test-suite back-to-back flakes on the VM:
  `s1.6_hq_multicompany`, `s1.6_facility_cost`,
  `s1.7_gold_conversion`, `s2.0_autopilot_human`,
  `s2.0_training_dummy_rig`, `s1.10_hq_placement_rules`. Diagnose
  per-scenario state leakage; either fix in the runner
  (`scripts/ottd-test` reset path) or document a reliable
  per-scenario reset.
- **Backlog #100** — empty auto-spawned Outpost loses border
  markers at grace-end (player report 2026-06-12). Border / claim
  recompute interacts with grace-end transition; pin and fix.
- **Backlog #110** — V1.12 AI-exemption demolish fix
  (`mod/gs/territory.nut`). Port the fix that prevents cross-AI
  false demolition.
- **Backlog #111** — V1.12 `FindBoundaryFenceType` name-match
  fallback (`mod/gs/territory.nut`). Port the fallback that
  prevents fence-type lookup failure when the GRF rev shifts.

**Tests:**
- Re-run the 6 scenarios named in #99 ten times back-to-back; all
  PASS.
- `s2.2b_grace_end_border_retain.nut` — empty Outpost; advance to
  grace-end; assert border markers still in place.
- `s2.2b_ai_exemption_no_demolish.nut` — second AI company exists
  in neutral; assert first company's territory recompute does not
  destroy its objects.
- `s2.2b_boundary_fence_name_fallback.nut` — assert
  `FindBoundaryFenceType` returns a valid id even when the
  primary id lookup fails.

**Exit:** 4 bug ids closed; tests green; back-to-back run clean.

---

## Phase 2 — V1.12 UX/UI port

Coherent V1.12 cluster. Items share string constants, save/load
schema, and `ProcessMonthEnd` plumbing — co-land to avoid
redundant edits.

- **Backlog #112** — V1.12 SCC coloured Goals text
  (`mod/gs/victory.nut` + `mod/gs/main.nut`). Wrap Goals strings
  in `SCC_*` colour codes.
- **Backlog #113** — V1.12 `SCC_BLACK` constant
  (`mod/gs/main.nut`). Named-constant alias used by #112.
- **Backlog #114** — V1.12 `SeedTerritoryGoalOnce` day-1 Goals
  window visibility. Goals seeded once at company founding so
  the Goals window has content from day 1.
- **Backlog #115** — V1.12 `territory_goal_seeded` per-company
  member + Save/Load entries. Persist the day-1 seed so
  save/load round-trips do not re-seed.
- **Backlog #116** — V1.12 grace-period Goals refresh in
  `ProcessMonthEnd` (`mod/gs/lifecycle.nut`). Goals text updates
  monthly while company in grace.
- **Backlog #117** — V1.12 monthly HQ-placement reminder modal
  (`RemindHQPlacementMonthly` + `STR_HQ_REMINDER`,
  `mod/gs/hq.nut`). Modal nudge while HQ not placed.
- **Backlog #118** — V1.12 currency-aware welcome briefing +
  reminder (`{CURRENCY_SHORT}` substitution,
  `mod/gs/hq.nut`).
- **Backlog #120** — V1.12 HQ placement reward bump
  (`Config.hq_placement_reward = 500_000 → 600_000`,
  `mod/gs/config.nut`).
- **Backlog #123** — V1.12 `map_dried` member + Save/Load entries
  (DryTheMap prereq). See "Drag-in policy" in Locked decisions.

**Tests:**
- `s2.2b_goals_coloured.nut` — Goals strings carry `SCC_*` codes.
- `s2.2b_goals_day1_visible.nut` — Goals populated before first
  monthly tick.
- `s2.2b_goals_save_load.nut` — `territory_goal_seeded` survives
  save/load.
- `s2.2b_hq_reminder_modal.nut` — pre-HQ company; advance one
  in-game month; assert modal fired.
- `s2.2b_welcome_currency.nut` — change `economy.currency`;
  assert welcome briefing substitutes symbol.
- `s2.2b_hq_reward_bumped.nut` — assert reward = 600_000.
- `s2.2b_map_dried_save_load.nut` — `map_dried` round-trips.

**Exit:** 9 backlog ids closed; tests green; save schema bumped
once for the group.

---

## Phase 3 — News + UI visualisation

UI surface separate from Goals — news entries, map markers,
industry-window cosmetics.

- **Backlog #82** — News when a company is eliminated
  (`mod/gs/lifecycle.nut` company-death path).
- **Backlog #24** — Newspaper on Outpost depletion (port from
  old Stage 1 list; still valid under M2). When stockpile hits 0,
  news to founder.
- **Backlog #89** — Border markers on tiles abutting foreign or
  neutral territory (`mod/gs/territory.nut` boundary placer
  extension).
- **Backlog #119** — Hardcoded GBP removal from player-visible
  `GSNews` strings; use `{CURRENCY_SHORT}` across all news call
  sites.
- **Backlog #124** — Outpost fill indication: sprite ranks 1..5
  fully visible at 300% stockpile (`mod/newgrf/warworks.nml`
  Outpost layout; sprite-rank selection callback).
- **Backlog #90** — Outpost fund-dialog price corrected to 0
  (engine displays the symbolic fund cost; GS charges real cost
  via `ScriptEventIndustryOpen`). #125 already rejected as
  superseded.

**Tests:**
- `s2.2b_elimination_news.nut` — terminate a company; news fires
  with company name + match context.
- `s2.2b_depletion_news.nut` — drain stockpile to 0 via §S2-3a;
  news fires to founder.
- `s2.2b_border_marker_neutral_abut.nut` — single-co Outpost in
  centre map; border markers on every tile abutting neutral.
- `s2.2b_news_currency.nut` — change `economy.currency`; every
  news entry uses substituted symbol (regression of hardcoded "£").
- `s2.2b_fill_sprite_rank.nut` — sprite-rank matches stockpile
  percentile at 0% / 25% / 50% / 75% / 100% / 300%.
- `s2.2b_fund_dialog_price.nut` — fund-dialog displays 0 for the
  Outpost row.

**Exit:** 6 backlog ids closed; tests green.

---

## Phase 4 — Concept doc updates + handoff

- Concept §11 currency assumptions: if Phase 2 / Phase 3 currency
  substitution surfaces a lock-incompatible statement, surface to
  user (do not silently amend).
- Write `design/stage2.2b_notes.md` summarising:
  - Per-backlog-id outcome line.
  - Drag-in decision on #123 ↔ #121.
  - Save-schema bump version.
  - Per-scenario verdict on the #99 back-to-back run.
- Close all 19 in-scope backlog ids per project convention.
- Hand off to 2.3a (sweep core) — the next stage on the
  territory/sweep thread.

---

## Reference index

- `mod/gs/territory.nut`, `mod/gs/lifecycle.nut`,
  `mod/gs/victory.nut`, `mod/gs/hq.nut`, `mod/gs/config.nut`,
  `mod/gs/main.nut`.
- `mod/newgrf/warworks.nml`.
- `scripts/ottd-test` — runner.
- `design/stage2.2_tasks.md`, `design/stage2.2_notes.md` —
  closed baseline.
- Concept §S2-1, §S2-2, §S2-4, §S2-7.

---

## Out of scope for 2.2B

- Re-opening any 2.2 phase.
- Stage 2.3 sweep work — separate stage.
- AI work — 2.4+.
- Stage 3 polish — Outpost size tiers, multi-mode targeting, AI
  write-back signs, fog of war.
- #121 DryTheMap terraform pass — default deferred; can be
  dragged in per Locked decisions if implementation session
  prefers to ship producer + state together.
