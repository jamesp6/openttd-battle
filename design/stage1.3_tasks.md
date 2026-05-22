# Stage 1.3 — Vanilla cash funding + terraform budget + voluntary demolition

> Outposts become player-placeable via the vanilla **Fund new
> industry** flow. No separate Construction Site entity, no
> cargo-fund-to-completion gate, no GS conversion logic. The engine's
> standard industry build animation serves as the scaffolding sprite
> state; the Outpost is mechanically fully functional from the
> moment placement completes.
>
> Two new infrastructure pieces land alongside the placement model:
> the NewGRF tile-slope check (forcing flat 3×3 footprints before
> funding succeeds), and the engine-native terraform rate-limit
> (giving each company a rolling 12-tile reservoir at match start,
> refilled at ~12 tiles per game month). Both are prerequisites for
> the altitude system that fully lands in 1.4.
>
> The voluntary Outpost demolition mechanic (backlog #57) lands here
> too: 50% cash refund, Materiel stockpile forfeit, GS-mediated under
> `GSCompanyMode`. Demolish-and-rebuild becomes the locked path for
> altitude relocation.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §11 — "Outpost build cost," "Outpost
>   demolition triggers," "Outpost implementation," "Terraforming —
>   engine-native rate-limit," and "Outpost lifecycle" entries
> - `design/concept.compressed.md` — `outpost_build_cost`,
>   `outpost_demolition_triggers`, `outpost_implementation`,
>   `terraforming_engine_native`, `radius_formula.with_altitude` keys
> - `design/stage1.2_notes.md` for continuous-radius tuning context
> - Backlog #57 — voluntary Outpost demolition mechanic
>
> **Stage 1.3 scope:**
> - Outpost is player-fundable via vanilla industry funding flow
> - Production-config build cost: £100,000 (knob)
> - Feature-testing build cost: £0 (testing knob; MUST flip back
>   for any competitive match)
> - Scaffolding sprite for the engine's standard 4-stage build
>   animation; transition to the operational stockpile-state
>   sprite once construction completes
> - NewGRF tile-slope check enforcing flat 3×3 footprint at fund
>   time; uneven ground refuses the fund
> - Engine-native terraform rate-limit configured via
>   `GSGameSettings.SetValue` at match start
>   (`construction.terraform_frame_burst = 12`,
>   `construction.terraform_per_64k_frames` tuned for ~12
>   tiles/game-month regen)
> - Voluntary Outpost demolition: GS-mediated Story Page tile-pick;
>   50% cash refund; Materiel stockpile forfeit; no Troops salvage
>   (none stockpiled)
>
> Single company, Materiel only (Troops in 1.4), no enemy (in 2.x).

---

## Phase 0 — Prerequisites

- [ ] Stage 1.2 complete and tagged. Continuous radius works,
      altitude radius-bonus prototype is in, cap = 1000 is
      enforced.
- [ ] Verify in a throwaway run that `GSGameSettings.SetValue` can
      write to `construction.terraform_frame_burst` and
      `construction.terraform_per_64k_frames`. Concept §11 lists
      the SetValue path with a "fallback: ship as scenario file
      with settings baked in (if GSGameSettings can't write)" —
      confirm or fall back early.
- [ ] Read `terraform_cmd.cpp` around line 169 (the engine's only
      terraform command, `CmdTerraformLand`) to confirm it
      deducts from `Company::terraform_limit` for every code
      path — explicit toolbar use AND implicit
      (track/road/station/tunnel/bridge/object/industry) draws.
- [ ] Quick smoke test of vanilla `Fund new industry` against a
      stock industry to confirm the flow still works on the
      battle-fork binary.

## Phase 1 — Outpost as player-fundable industry

- [ ] In `warworks.nml`, add the NewGRF property that marks an
      industry as fundable from the vanilla `Fund new industry`
      dialog. Confirm in-game that the Outpost now appears in the
      fund menu under the player's "Build industry" toolbar.
- [ ] Wire the build cost via the appropriate NewGRF property
      (`fund_cost_multiplier` or equivalent). The current
      `warworks.nml` sets this to `0` per the existing dev
      comment; this stage adds a two-mode knob:
      - **Production mode:** £100,000 (the v1 baseline cost).
      - **Testing mode:** £0 (used during 1.x feature work;
        MUST be flipped back to £100,000 before any competitive
        match).
- [ ] Implement the two-mode toggle in whichever way is cleanest:
      a NewGRF parameter switchable via the GS at start, a
      `Config` knob in `mod/gs/config.nut`, or a compile-time
      define. Document the chosen path so the Stage 1.5 audit
      gate can verify it (Stage 1.5 Phase 8).
- [ ] Confirm the funded Outpost is **mechanically fully
      functional from placement**: claims its radius the
      moment build animation completes, accepts Materiel
      immediately, is a valid pressure target the next monthly
      tick (no warm-up, no special grace beyond the implicit
      "stockpile = 0 at spawn means radius = 0 until first
      delivery" behaviour already established in 1.2).
- [ ] **No GS polling for build-threshold completion.** The GS's
      only role at funding time is to react to two events:
      - `ScriptEventIndustryOpen` (or equivalent) — record the
        new Outpost in the tracking table, assign a label per
        Stage 1.1 conventions, draw initial signs.
      - The voluntary-demolish event (Phase 5) — handled there.

## Phase 2 — NewGRF tile-slope check (flat 3×3 footprint)

The Outpost must occupy a flat 3×3 footprint. Uneven ground
refuses the fund. This is the precondition the player must satisfy
with the terraform budget from Phase 3 before placing the Outpost.

- [ ] In `warworks.nml`, implement `CBID_INDUSTRY_LOCATION_CHECK`
      (the industry location-check callback) so that the Outpost
      refuses placement unless all nine tiles of the 3×3
      footprint are flat at the same height. Use
      `tile.slope` / `tile.height` NewGRF variables.
- [ ] On rejection, return the appropriate refusal code so the
      vanilla fund dialog displays a "site is not suitable"
      error. Confirm the error reads cleanly in-game.
- [ ] Test cases:
  - Funding on a fully flat 3×3 pad → succeeds.
  - Funding with a single sloped tile in the footprint → refused.
  - Funding with a step in altitude across the footprint →
    refused.
  - Funding on water → refused (this should fall out of the same
    check, but confirm).

## Phase 3 — Terraform engine-native rate-limit configuration

The engine has a native per-company terraform rate-limit
(`Company::terraform_limit`) wired to `CmdTerraformLand`. We need
to set the burst cap to 12 and the regen rate to refill ~12 tiles
per game month. Reference: BTPro and similar competitive
multiplayer servers use this mechanism with different tuning.

- [ ] In `mod/gs/main.nut`, add a `ConfigureTerraformBudget()`
      method called once at match start (right after
      `MaybeProcessMonth` initialisation).
- [ ] Set the two engine settings via `GSGameSettings.SetValue`:
      - `construction.terraform_frame_burst = 12` — the maximum
        budget any company can hold at a given moment.
      - `construction.terraform_per_64k_frames = <tuned value>`
        — the regen rate. Tune so that 12 raise/lower commands
        regenerate over approximately one game month. Game
        months are ~30 in-game days; one in-game day is 74
        ticks; one tick is one frame at default speed; so one
        game month is approximately `30 × 74 = 2220` frames.
        Compute the per-64k-frames value that yields 12 in 2220
        frames: roughly `12 × (65536 / 2220) ≈ 354`. Use that
        as the starting tuning value; refine in playtest.
- [ ] If `GSGameSettings.SetValue` refuses to write either
      setting at runtime, fall back to the documented escape:
      ship the prototype as a scenario file with the two
      settings baked in. Note the fallback in
      `design/stage1.3_notes.md` if it had to be used.
- [ ] Confirm engine behaviour after the SetValue call:
      - Player runs out of budget mid-build → vanilla
        `STR_ERROR_TERRAFORM_LIMIT_REACHED` popup fires.
      - Budget refills continuously as ticks advance (not in
        monthly batches); cap clamps at 12.
      - All terraform sources draw from the same pool (explicit
        toolbar, implicit from track/road/station/tunnel/bridge/
        object/industry placement).
- [ ] No GS polling, no post-hoc reversal, no continuous numeric
      UI in v1 — the engine handles enforcement entirely.

## Phase 4 — Scaffolding sprite for the standard build animation

The vanilla industry build animation cycles through construction
stages 0–3 before the industry becomes operational. The Outpost
NewGRF must define a scaffolding sprite for those stages, then
switch to the operational stockpile-state sprite (from Stage 1.1)
once construction completes.

- [ ] In `warworks.nml`, add a sprite-selection switch keyed on
      the construction-stage NewGRF variable (commonly
      `construction_state` or var 0x40 — confirm exact ID in the
      industry-tile variable spec).
- [ ] During construction stages 0–3, render a scaffolding
      sprite. A single scaffolding image reused across all four
      stages is acceptable for v1; a progression of four sprites
      is a polish item that can land in Stage 5.
- [ ] Once the engine flips construction_state to "complete," the
      switch must fall through to the Stage 1.1 stockpile-state
      random_switch (full / half / low / critical) keyed on
      Materiel waiting cargo.
- [ ] Confirm in-game: fund a new Outpost, watch the engine's
      built-in build animation cycle through scaffolding sprites,
      then transition cleanly to the full operational sprite the
      moment the animation completes. The transition should look
      like a vanilla industry coming online.

## Phase 5 — Voluntary Outpost demolition (backlog #57)

Concept §11 locks two demolition triggers and only two: tile
falls to enemy (Stage 2.x), and voluntary demolish (here).
Vanilla industries are not normally player-demolishable; the GS
mediates under `GSCompanyMode`.

- [ ] In `mod/gs/main.nut`, add a "Demolish Outpost" entry on the
      Story Page command console (same Story Page pattern used by
      Stage 2.3's targeting console, due to land later; the
      Story Page will need a single button at 1.3 and will gain
      siblings in later stages).
- [ ] Flow:
  1. Player clicks "Demolish Outpost" on the Story Page.
  2. Cursor enters tile-pick mode via `SPET_BUTTON_TILE`.
  3. Player clicks one of their own Outposts on the map. GS
     verifies ownership via `ScriptEventStoryPageTileSelect` +
     lookup against the company's Outpost set.
  4. GS pops a single-button `GSGoal.QuestionClient` confirming
     the demolition (one-click confirm — concept §11 marks this
     as a real commitment, not a casual action; but a confirm
     dialog prevents misclicks).
  5. On confirm, GS computes the cash refund:
     `refund = floor(0.5 × build_cost)`. With the production
     £100k cost, that's £50,000; with the testing £0 cost, it's
     £0.
  6. GS credits the refund to the owning company via
     `GSCompany.ChangeBankBalance(owner, +refund, EXPENSES_OTHER,
     outpost_tile)`.
  7. GS demolishes the Outpost industry under
     `GSCompanyMode(owner)`. The Materiel stockpile is **forfeit**
     — no cargo refund, no cash-equivalent for stockpiled
     Materiel (this is the "no cargo-to-cash back-door" rule from
     §11).
  8. GS removes signs, drops the Outpost from tracking tables,
     fires a `GSNews.NT_GENERAL` confirming demolition with
     the label and refund amount.
- [ ] Edge cases:
  - Player picks a tile that isn't their Outpost → refuse
    silently and end the tile-pick (no error popup; just exit
    the picker).
  - Player picks an Outpost mid-build animation (construction
    stage 0–3) → still allowed; same refund rule applies.
    Voluntary demolition during build is a real strategic
    option (e.g., player misclicked the location).
  - Outpost has unlabelled stockpile because Stage 1.2 hasn't
    yet wired the label-tracking edge case → confirm the
    demolition still proceeds; label is cosmetic.

## Phase 6 — Demolish-and-rebuild for altitude relocation

This phase is a thought-experiment playtest rather than new code.
Concept §11 locks "demolish + rebuild" as the only path for
changing an Outpost's altitude (vanilla blocks terraforming on
tiles occupied by an industry). Confirm the workflow is feasible
end-to-end with the mechanics now in place.

- [ ] Sandbox playtest: place an Outpost on a low tile. Wait for
      it to stockpile some Materiel. Voluntarily demolish it
      (Phase 5). Use the terraform budget (Phase 3) to raise the
      pad to a higher altitude. Re-fund the Outpost on the new
      pad.
- [ ] Confirm:
  - The 50% refund recovers half the build cost.
  - The terraform budget has enough capacity to do a meaningful
    raise within one game month, but not enough to do a giant
    one — that's the intended dial.
  - The new Outpost begins with zero Materiel, zero radius, has
    to be re-supplied to claim any territory.
  - Total strategic cost (cash, time, Materiel forfeit, supply
    interruption) feels heavy enough that relocation is a real
    decision, not a casual move.
- [ ] Record findings in `design/stage1.3_notes.md`. Tunings to
      watch: build cost (£100k), refund rate (50%), terraform
      burst (12) and regen rate.

## Phase 7 — Playtest the new placement model

- [ ] Full sandbox session: start from match start, use the
      vanilla fund flow to place 3–4 Outposts at chosen
      locations, route Materiel, observe behaviour.
- [ ] Specifically test:
  - Does £0 testing cost trivialise placement? (Yes — that's
    the point of testing mode. Verify the toggle works and that
    £100k production mode visibly bites.)
  - Does the flat-3×3 slope check feel fair? Are most natural
    sites unbuildable without terraforming?
  - Does the 12-tile terraform burst with ~12/month regen
    create a meaningful pacing decision (climb a frontline
    Outpost now vs hold for next month's pad)?
  - Does voluntary demolish + rebuild feel like a tool, not a
    burden?
- [ ] Note findings in `design/stage1.3_notes.md`.

## Phase 8 — Hand-off prep

- [ ] Tag the build (`stage-1.3-prototype`).
- [ ] Confirm the testing-mode flag is documented and easy to
      flip back to production-mode for the Stage 1.5 audit gate.
- [ ] Surface any concept-doc-relevant tunings (terraform regen
      value, refund rate) for §11 updates.

---

## Reference index

| Doc / file | Why |
|---|---|
| `design/concept.md` §11 | Outpost build cost, demolition triggers, terraform-engine-native, lifecycle |
| `design/concept.compressed.md` | `outpost_build_cost`, `outpost_demolition_triggers`, `terraforming_engine_native`, `outpost_implementation` |
| `design/stage1.2_tasks.md` | Materiel cargo, continuous radius, altitude bonus |
| `src/terraform_cmd.cpp` (~line 169) | `CmdTerraformLand` — engine's only terraform command; verify limit deduction |
| `src/company_cmd.cpp` | `Company::terraform_limit` location |
| `src/script/api/script_industry.hpp` | `BuildIndustry`, industry events |
| `src/script/api/script_gamesettings.hpp` | `SetValue` for terraform settings |
| `src/script/api/script_companymode.hpp` | Impersonation scope for demolition |
| `src/script/api/script_storypage.hpp` | Tile-select button events for demolish UI |
| `src/script/api/script_company.hpp` | `ChangeBankBalance` for refund |

## Out of scope for Stage 1.3

- DROPPED: separate Construction Site industry entity
- DROPPED: cargo-fund-to-completion gate (no trainload-of-Materiel
  build cost)
- DROPPED: GS conversion logic from ConstructionSite to Outpost
- Troops cargo and offensive radius extension (Stage 1.4)
- Altitude multipliers for Materiel absorption and Troops pulse
  (Stage 1.4)
- Real industry chain to PRODUCE Materiel (Stage 1.5)
- Cross-company demolition (Stage 2.x — the territory-flip path
  uses the same `GSCompanyMode(victim)` impersonation pattern
  but with the victim's company instead of the demolisher's)
- Stranded-vehicle order-clearing (Stage 2.x)
- HQ relocation construction site (Stage 1.6 — uses its own
  NewGRF object pattern, not shared with Outpost placement)
