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
- **Phase 5 — DROPPED.** Voluntary Outpost demolition is not in
  Stage 1.3. A first cut (Story Page tile-pick + confirm + refund +
  removal) was built and reverted: clean industry removal requires an
  engine command (`GSTile.DemolishTile` is refused on industry tiles;
  there is no vanilla GS API to delete an industry). The engine-patch
  route (`CmdIndustryRemove`) was ruled out — this project is mod-only,
  no C++ changes. The auto-close/starvation fallback is also dead
  (5-year `PROCESSING_INDUSTRY_ABANDONMENT_YEARS` floor + per-month
  RNG → ~5–20 years, and it blocks the tile the whole time). A
  mod-only "fake demolish" (refund + strip radius/signs, building
  stays inert and the footprint is permanently blocked) is captured
  as **backlog #72**; the feature umbrella stays **backlog #57**
  (reset to `proposed`). All Phase-5 GS code (Story Page, tile-pick,
  confirm, `DemolishOutpostVoluntary`, the `story_page_id` /
  `demolish_element` / `pending_demolish` state + save/load) has been
  removed.

- **NO_CLOSURE auto-close fix (NEW, this session).** Independent of
  the demolition discussion, a latent bug was found: an Outpost is a
  `Processing` industry that never produces a cargo, so it trips the
  engine's "abandoned" closure path after 5 economy years regardless
  of how well it is supplied (`last_prod_year` only advances on
  nonzero *produced* cargo). Fix: GS `EnsureNoClosure(id)` sets
  `INDCTL_NO_CLOSURE` via `GSIndustry.SetControlFlags` (deity-only,
  outside `GSCompanyMode`). Idempotent; called from `HandleIndustryOpen`
  (new Outposts) and the first-sight branch of `SyncLabels`
  (save-loaded Outposts whose open-event was missed). Mod-only.

- **Label-colour live-refresh fix (NEW, this session).** Bug: changing
  company colour left old colour in Outpost labels. Fix: store the
  per-Outpost integer N (`outpost_label_number`) separately and
  re-derive the `Colour-N` string from the owner's *current* primary
  livery colour every `SyncLabels` pass. Save/load + back-compat
  (parse trailing N from legacy `Colour-N` strings) added.

- **Stockpile %% rescale (NEW, this session).** Outpost info-window
  text now shows stockpile as a percentage of the radius **plateau**
  (250 = P·cap), not the absolute cap: 250 = 100%, cap 1000 = 400%.
  Makes it obvious radius stops growing past 250. `outpost.nml` temps
  0x101/0x102 + `STR_OUTPOST_MORE_TEXT` updated.

Artifacts rebuilt and installed: `mod/build/outpost.grf` →
`~/Documents/OpenTTD/newgrf/`, `mod/build/outpost_gs.tar` →
`~/Documents/OpenTTD/game/`. GS `info.nut` bumped to v5. **No engine
binary change — `src/` is untouched.**

## Deviations from the task text (intentional)

1. **Phase 5 (voluntary demolition) dropped** — see "What landed"
   above. Engine-patch removal route ruled out (mod-only project);
   mod-only fake-demolish deferred to backlog #72.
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
- [ ] Stockpile readout: at 250 MILS the info window shows 100%; at
      cap (1000) it shows 400%; radius stops growing past 250.
- [ ] Label colour: change the company primary colour in the company
      window → every Outpost label re-colours within one monthly tick
      (next `SyncLabels`), keeping its number.
- [ ] No auto-close: an old, well-supplied Outpost is NOT closed by
      the engine (NO_CLOSURE flag). (Hard to verify in a short
      session — confirm via GS log line "NO_CLOSURE set on Outpost
      #N" appearing on funding.)

Demolition is OUT of Stage 1.3 (dropped) — no demolish checks.

## Playtest result (sandbox, 2026-05-21)

ALL PASS. Backlog checklist cl#12 (item #68). Two issues found and
fixed in-session, both re-verified pass:
- "Military Supplies Plant" renamed to "Munitions Factory".
- Outpost info text reformatted to:
  `Stockpile: X (A%)` / `Defensive radius: X / 20 tiles` /
  `Altitude bonus: +X (level Y)` / `Total radius: X tiles`.
Earlier-session fixes (NO_CLOSURE, label-colour live-refresh,
stockpile %% rescale) also verified pass.

Demolition (Phase 5) not tested — dropped from stage (backlog #57/#72).

## Phase 8 — hand-off (DONE)

- Tagged `stage-1.3-prototype`.
- Testing-mode flag documented + still set: `config.nut`
  `outpost_cost_mode = "testing"`. **STAGE 1.5 AUDIT GATE: flip to
  "production" before any competitive match** (Stage 1.5 Phase 8).
- Tunings to surface to concept §11 if they move in later playtest:
  build cost £100k, terraform burst 12 / regen 354 per-64k-frames,
  radius plateau 250 (= P·cap, P=0.25), cap 1000.
- No engine changes shipped — `src/` untouched, mod-only stage.
