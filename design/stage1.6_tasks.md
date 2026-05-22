# Stage 1.6 — HQ relocation

> Player can relocate their HQ. 18-month construction window, dual
> vulnerable sites, custom NewGRF construction object. Mechanic
> defined in concept doc §11 "HQ relocation."
>
> Solo-testable: place relocation site, wait 18 monthly ticks, watch
> the construction object disappear and the real HQ teleport to the
> new tile.
>
> The "either site in enemy territory = game over" rule cannot be
> validated single-player (no enemy yet). Stub the hook; Stage 2.4
> wires the loss trigger.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §11 — "HQ relocation" entry
> - `design/concept.compressed.md` — `hq_relocation` key
> - `design/stage1.5_notes.md`
>
> **Stage 1.6 scope:**
> - NewGRF object: "HQ Construction Site" sprite (looks like HQ
>   with a "new" label or scaffolding overlay)
> - Story Page button for initiating relocation
> - GS validation: target tile must be own or neutral territory
> - 18-month countdown stored per-construction-site
> - Sign labels on both sites: "Current HQ" / "New HQ — N mo"
> - Conversion at month 18: remove object, teleport real HQ
> - Stub for "site in enemy territory = loss" (no enemy at Stage 1.6
>   so just log and document where the check fires)
>
> Single company. No enemy. The HQ-engulfment rule is real but its
> loss-trigger wires up in Stage 2.4.
>
> **Note on construction-site pattern:** the HQ-relocation
> construction site is its own thing — a custom NewGRF *object*
> (not an industry) placed by the GS, owned and labelled at the
> GS level, removed at the end of the 18-month window via a single
> GS-driven teleport command. Stage 1.3 used to ship a
> "Construction Site industry" as a precedent for Outposts; that
> pattern was dropped — Outposts now use vanilla industry funding
> with the engine's standard build animation. The HQ-relocation
> object pattern in this stage is therefore standalone and does
> not borrow shape from Stage 1.3.

---

## Phase 0 — Prerequisites

- [ ] Stage 1.5 complete and tagged. Single-player feature
      complete against §11; Phase 8 audit passed.
- [ ] Verify `GSCompany.BuildCompanyHQ(tile)` semantics.
      Specifically: when called with a new tile while the company
      already has an HQ, does the engine automatically remove the
      old HQ, or must the GS demolish it first? Quick test in a
      throwaway GS.
- [ ] Confirm `GSObject.BuildObject` (or whatever the construction
      site uses) is available and working in the binary build.

## Phase 1 — HQ Construction Site NewGRF object

- [ ] In `warworks.nml` (or a new `hq_relocation.nml` file if the
      spec grows), define a new NewGRF object type
      `HQConstructionSite`:
      - Footprint matches the vanilla HQ (4×4 in OpenTTD; verify).
      - Sprite: visually similar to a player HQ with an
        unfinished / scaffolded overlay, or a clear "WIP" cue.
        Instantly recognisable as "an HQ being built here."
      - 2CC tinted with owning company colour so both HQ sites
        share the same livery.
      - Cannot be removed by player demolish (locked until
        conversion or loss).
- [ ] Compile and verify the object can be placed via GS test
      script.

## Phase 2 — Story Page button for relocation

The existing Story Page command-console pattern (established
elsewhere in 1.x for the voluntary-demolish flow in 1.3) is the
channel.

- [ ] Add a new button to the Story Page:
      `SPET_BUTTON_TILE` "Relocate HQ here."
- [ ] On click, capture tile via
      `ScriptEventStoryPageTileSelect`.

## Phase 3 — GS validation & spawn

- [ ] In `mod/gs/main.nut`, add a `RelocateHQ(company, target_tile)`
      method.
- [ ] Validate the target tile BEFORE doing anything:
      - Is the tile owned by no one or by `company` (i.e. own
        territory or neutral)?
      - Is the tile clear and buildable? (`GSTile.IsBuildable`.)
      - Is there already an outstanding relocation for this
        company? If yes, refuse (one relocation at a time).
- [ ] If any check fails, show a feedback message via
      `GSGoal.QuestionClient` with a single OK button explaining
      the refusal. Do not spawn.
- [ ] If validation passes, spawn the HQConstructionSite object
      on the target tile using `GSCompanyMode(company)`-
      impersonated `GSObject.BuildObject`. Store the metadata:
      - `owner_company`
      - `target_tile`
      - `months_remaining = 18`
      - `old_hq_tile` (read from
        `GSCompany.GetCompanyHQ(company_id)`)

## Phase 4 — Countdown timer and signs

- [ ] Each monthly tick, iterate active relocations. Decrement
      `months_remaining` by 1.
- [ ] Update signs each tick:
      - Sign at `old_hq_tile`: "Current HQ"
      - Sign at `target_tile`: "New HQ — N mo" where N is the
        months remaining.
- [ ] On creation, place the signs. On conversion (Phase 5) or
      loss (Phase 6), remove them.

## Phase 5 — Conversion at month 0

- [ ] When `months_remaining` reaches 0 on a relocation:
      1. Remove the HQConstructionSite object via the
         impersonation path.
      2. Call `GSCompany.BuildCompanyHQ(target_tile)` to teleport
         the real HQ. Verify the old HQ is removed automatically
         by the engine (if not, demolish explicitly).
      3. Remove both relocation signs. Existing player-HQ
         indication takes over.
      4. Drop the relocation entry from the tracking table.
- [ ] Newspaper fire: `GSNews.Create` with `NT_GENERAL` message:
      "HQ relocation complete."
- [ ] Test: trigger a relocation manually, advance the game
      18 months, watch the conversion.

## Phase 6 — Loss-condition stub

The §11 rule says: if EITHER site falls into enemy territory
during the 18-month window, the company loses immediately.

At Stage 1.6 there is no enemy, so the trigger is not testable.
Wire the structure now so Stage 2.4 just connects the loss path.

- [ ] In the monthly tick relocation pass, add a check:
      `if (TileInEnemyTerritory(old_hq_tile) ||
           TileInEnemyTerritory(target_tile)) {
              TriggerCompanyLoss(owner_company);
       }`
- [ ] At Stage 1.6, `TileInEnemyTerritory` is a stub that always
      returns `false` (no enemy exists). Document the location of
      this stub in `design/stage1.6_notes.md` so Stage 2.4 knows
      where to plug in the real check.
- [ ] `TriggerCompanyLoss` is also a stub at Stage 1.6 — log to
      console and continue. Stage 2.4 wires it to the
      bankruptcy / surrender path.

## Phase 7 — Cancellation policy (re-confirm)

§11 says no cancellation, no refund. Re-confirm by code:

- [ ] Player demolish on either HQ tile must be rejected by the
      HQConstructionSite's non-removable flag (set in Phase 1).
- [ ] No "cancel relocation" button on the Story Page.
- [ ] Test that the player cannot abort a relocation by any
      means short of starting over after it completes.

## Phase 8 — Playtest

- [ ] Solo sandbox: trigger a relocation, observe over 18 months.
- [ ] Specifically check:
  - Does the 18-month wait feel as committing as intended? In
    real time at default speed that's roughly 54 minutes.
  - Are the signs at both sites clearly readable as
    "Current HQ" / "New HQ — N mo"?
  - Does the construction-site sprite communicate clearly that
    something important is happening there?
  - Does the conversion feel anticlimactic at month 0, or is
    there enough feedback (newspaper, sign removal, HQ change)?
- [ ] Write findings to `design/stage1.6_notes.md`.

## Phase 9 — Hand-off prep

- [ ] Tag the build (`stage-1.6-prototype`).
- [ ] Confirm with §11 of the concept doc that everything in the
      "HQ relocation" entry is now implemented or stubbed with a
      clearly-documented hook.

---

## Reference index

| Doc / file | Why |
|---|---|
| `design/concept.md` §11 | HQ relocation rule, all bullet points |
| `design/concept.compressed.md` | `hq_relocation` key |
| `src/script/api/script_company.hpp` | `BuildCompanyHQ`, `GetCompanyHQ` |
| `src/script/api/script_object.hpp` | Object placement |
| `src/script/api/script_storypage.hpp` | Tile-select button events |

## Out of scope for Stage 1.6

- Enemy-territory engulfment trigger firing for real (Stage 2.4)
- Loss / bankruptcy wiring (Stage 2.4)
- HQ relocation in matches with more than one company — the rule
  is the same but the test surface needs the multiplayer
  infrastructure
