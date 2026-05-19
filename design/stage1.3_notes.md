# Stage 1.3 — implementation notes

Source: `design/stage1.3_tasks.md`. Companion to that worklist;
records what was built, decisions taken, deviations, and the
playtest checklist still owed (Phases 6–7).

## Locked decision (asked at session start)

**Build-cost toggle = GS-charged via a `config.nut` knob.**
The NewGRF keeps `fund_cost_multiplier: 0` (the vanilla "Fund new
industry" dialog is free). The GS charges the real cost on
`ScriptEventIndustryOpen`. Cost and the 50% demolition refund share
one source of truth: `Config.outpost_cost_mode` /
`Config.outpost_build_cost_production` in `mod/gs/config.nut`.
Flipping production⇄testing needs no recompile — edit config, restart.

## What landed

- **Phase 1** — `outpost.nml`: `prob_in_game: 1` (lists in the fund
  dialog, same mechanism as the cheat plant), `prob_map_gen: 0`
  (never world-gen), `fund_cost_multiplier: 0`. GS `HandleIndustryOpen`
  charges `EXPENSES_CONSTRUCTION` when `outpost_cost_mode ==
  "production"`. Labels/signs still drawn by the existing monthly
  Gather/Sync pass — no GS polling for build completion.
- **Phase 2** — `outpost.nml` `outpost_location_ok` rewritten from
  `return ALLOW` to a flat-3×3 check: all 9 tiles `SLOPE_FLAT`, all
  at the same height as anchor (0,0), none water. Refusal returns
  `CB_RESULT_LOCATION_DISALLOW` (vanilla "site is not suitable").
- **Phase 3** — GS `ConfigureTerraformBudget()` called once at match
  start, before the main loop. Writes
  `construction.terraform_frame_burst = 12` and
  `construction.terraform_per_64k_frames = 354` via
  `GSGameSettings.SetValue`. Idempotent (guarded by
  `terraform_configured`, persisted).
- **Phase 4** — `outpost.nml`: `sl_outpost_scaffold` (ground only) +
  `sw_tower_build_gate` / `sw_supply_build_gate` switches keyed on
  `construction_state`. States 0–2 → scaffold; state 3 → operational.
- **Phase 5** — GS command-console Story Page (`EnsureStoryPage`),
  one `SPET_BUTTON_TILE` "Demolish Outpost". Flow: pick → ownership
  check → `GSGoal.Question` YES/NO → on YES: 50% refund
  (`EXPENSES_OTHER`), raze 3×3 under `GSCompanyMode(owner)`, drop
  tracking, `GSNews.NT_GENERAL`. Defense stockpile forfeit (no cargo
  refund). Persisted: `story_page_id`, `demolish_element`,
  `terraform_configured`.

Artifacts rebuilt and installed: `mod/build/outpost.grf` →
`~/Documents/OpenTTD/newgrf/`, `mod/build/outpost_gs.tar` →
`~/Documents/OpenTTD/game/`. GS `info.nut` bumped to v3.

## Deviations from the task text (intentional)

1. **`GSGoal.Question`, not `GSGoal.QuestionClient`.** Task Phase 5
   wrote `QuestionClient`. `QuestionClient` targets a network
   *client* (dedicated/MP). For the single-player sandbox the
   company-targeted `GSGoal.Question` is the correct call and the
   one that actually shows a dialog. Same single-button-vs-confirm
   intent (YES/NO confirm to prevent misclicks).
2. **Scaffolding = ground-only placeholder.** No new art was drawn.
   OpenTTD reuses `construction_state == 3` for both the final build
   frame and the operational state, so scaffolding shows for states
   0–2 only. A dedicated 4-frame scaffold progression is explicitly
   a Stage 5 polish item (task Phase 4 permits "single image ...
   acceptable for v1"; ground-only is the zero-art floor of that).

## Watch items / tunings for §11 + Stage 1.5 audit

- **`prob_in_game: 1` side effect.** Fundability is tied to the
  random in-game spawn probability; there is no NewGRF "fundable but
  never random" flag. At prob 1 a stray random Outpost is very
  unlikely but nonzero. In **production mode** such a stray would
  wrongly charge the player (the open event can't tell "player
  funded" from "ticker funded"). Acceptable for Stage 1.3 sandbox
  scope; **flag for the Stage 1.5 production audit** — consider a
  funding-intent guard or accept the rarity.
- **Terraform regen = 354 / 64k frames** is the computed
  `12 × 65536 / 2220` starting value. Confirm in Phase 7 playtest
  that ~12 tiles regenerate per game month; refine in
  `Config.terraform_per_64k_frames`.
- **Refund rate 50%, build cost £100k, terraform burst 12** — all
  in `config.nut`; surface to `concept.md` §11 if playtest moves them.

## Phases 6–7 — playtest checklist (OWED — interactive)

Run a sandbox session with `outpost.grf` enabled and the Outpost
Battle GS selected. Suggested checks:

- [ ] Vanilla "Fund new industry" lists "Outpost"; funding on a flat
      3×3 pad succeeds; one sloped tile / a step / water refuses with
      "site is not suitable".
- [ ] `outpost_cost_mode = "testing"` → £0 fund. Flip to
      `"production"` (restart) → £100k debited on placement, visible
      in the company finances as Construction.
- [ ] Build animation shows the bare pad (scaffold) then pops the
      tower + stockpile sprites cleanly at completion.
- [ ] Outpost is functional from completion: claims radius next
      monthly tick once supplied; no warm-up.
- [ ] Terraform: run out of budget mid-raise → vanilla
      `STR_ERROR_TERRAFORM_LIMIT_REACHED`; budget refills
      continuously; ~12 tiles back per game month; implicit draws
      (track/station) hit the same pool.
- [ ] Story Page "Demolish Outpost": pick own Outpost → confirm →
      50% refund credited, 3×3 razed, news fired, signs/labels gone.
      Pick a non-Outpost tile → picker exits silently, no popup.
      Demolish mid-build → still works, same refund.
- [ ] Phase 6 thought-experiment: demolish a low Outpost, terraform
      the pad up within the monthly budget, re-fund higher. Confirm
      the new Outpost starts at zero Defense/zero radius and the
      total cost (cash + time + forfeit + supply gap) feels heavy
      enough that relocation is a real decision.

Record outcomes here, then Phase 8: tag `stage-1.3-prototype`,
confirm the testing flag is documented (it is — `config.nut`
`outpost_cost_mode`), surface tunings to §11.
