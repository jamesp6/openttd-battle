# Stage 1.6 — HQ relocation

> Player can relocate their HQ. 18-month construction window, dual
> vulnerable sites, custom NewGRF construction object. **Revised
> 2026-05-22** to the locked §11 "native button trigger, snap-back"
> model — the earlier Story-Page-button approach is dropped.
>
> The relocation is triggered by the **vanilla company-window
> "Relocate HQ" button** (`WID_C_RELOCATE_HQ`), not a Story Page. The
> GS detects the native relocation on a **daily poll**, immediately
> **snaps the real HQ back** to its old tile, validates the chosen
> target, and — if valid — spawns a construction-site object at the
> target and runs an 18-month timer. At timer end the GS moves the
> real HQ to the target. The same snap-back also blocks any
> unsanctioned HQ move.
>
> Solo-testable: click the native Relocate HQ button, pick a tile,
> watch the HQ snap back + a construction object appear + the
> "Opens/Closes in X days" signs count down, then (after 18 in-game
> months) watch the real HQ move to the new tile.
>
> **HQ-outside-territory loss (active at 1.6, solo-testable):** the
> company is shut down if EITHER HQ site (the real HQ, and during a
> relocation window the construction site) sits outside the company's
> own territory. Checked **monthly, after the territory recompute**.
> Because the HQ has no inherent territory radius (§11 — all player
> territory comes from supplied Outposts), this is testable
> single-player with no enemy: let an Outpost shrink/starve until its
> radius no longer covers the HQ, and the company should be shut down.
> The Stage 2.4 "enemy engulfment" trigger is a stricter special case
> of the same check and still wires up later.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §11 — "HQ relocation (LOCKED — native button
>   trigger, no Story Page)" entry
> - `design/concept.compressed.md` — `hq_relocation` key (regenerate
>   if stale; the snap-back revision may post-date the last
>   derivation)
> - `design/stage1.5_notes.md`
>
> **Stage 1.6 scope:**
> - NewGRF object: "HQ Construction Site" sprite (looks like HQ
>   with a "new/old" label or scaffolding overlay)
> - Detect native HQ relocation via daily `GetCompanyHQ()` poll
> - Snap real HQ back to old tile on detection (≤1-tick flicker)
> - Validate target: own or neutral territory; enemy → reject +
>   feedback, no construction object
> - Vanilla engine relocate fee is the relocation cost (knob /
>   accepted — replaces the old "no money cost" rule)
> - 18-month countdown stored per-construction-site
> - Countdown signs: old (real) HQ "Closes in X days"; new
>   (construction) site "Opens in X days"; updated on daily poll
> - Completion at 18 months: remove object, move real HQ to target
> - Snap-back also blocks unsanctioned moves (no active valid
>   window → revert on next poll)
> - Monthly check, run after the territory recompute: if either HQ
>   site is outside the company's own territory, shut the company
>   down (active and solo-testable at 1.6)
> - Stub for the stricter "site in enemy territory = loss" special
>   case (no enemy at Stage 1.6 — log and document where it plugs in)
>
> Single company. No enemy. The HQ-outside-own-territory loss is live
> and testable now; the enemy-engulfment special case wires up in
> Stage 2.4.
>
> **Note on construction-site pattern:** the HQ-relocation
> construction site is its own thing — a custom NewGRF *object*
> (not an industry, not a second real HQ), placed by the GS, removed
> at the end of the 18-month window when the GS moves the real HQ.
> Vanilla HQ machinery + save format stay untouched. Stage 1.3 used
> to ship a "Construction Site industry" as a precedent for Outposts;
> that pattern was dropped — Outposts now use vanilla industry
> funding. The HQ-relocation object pattern here is standalone and
> does not borrow shape from Stage 1.3.

---

## Phase 0 — Prerequisites

- [ ] Stage 1.5 complete and tagged. Single-player feature
      complete against §11; Phase 8 audit passed.
- [ ] Verify `GSCompany.BuildCompanyHQ(tile)` semantics in a
      throwaway GS:
      - Does it move an existing HQ freely (the snap-back relies
        on this), or does it refuse / require demolish first?
      - Does calling it from the GS incur the engine relocate fee,
        or only the player's own native click? Note which actor
        pays — concept treats the fee as the deterrent for
        unsanctioned moves, so confirm the player's native click
        is what's charged.
- [ ] Confirm `GSCompany.GetCompanyHQ(company)` returns the
      current HQ tile and can be polled cheaply each day.
- [ ] Confirm `GSObject.BuildObject` (or whatever the construction
      site uses) is available and working in the binary build.
- [ ] Confirm the GS can run a **daily** poll cadence (not just
      monthly) — the relocation detection + sign countdown need
      day resolution. Check the existing main loop's tick
      granularity.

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
        completion or loss).
- [ ] Compile and verify the object can be placed via GS test
      script.

## Phase 2 — Detect native relocation + snap-back

The trigger is the engine's own company-window "Relocate HQ"
button (`WID_C_RELOCATE_HQ`) + native tile-pick. No Story Page,
no `SPET_BUTTON_TILE`. The GS only watches the result.

- [ ] In `mod/gs/main.nut`, on each **daily** poll, for each
      company read `GSCompany.GetCompanyHQ(company)` and compare to
      the GS's recorded `current_hq_tile[company]`.
- [ ] If the HQ tile changed and the GS did **not** itself just
      move it (guard against reacting to its own Phase 5 move),
      treat it as a player-initiated relocation to tile T.
- [ ] **Snap back immediately:** call
      `GSCompany.BuildCompanyHQ(old_tile)` to return the real HQ
      to where it was. The player sees at most a one-tick flicker.
      The vanilla relocate fee the player already paid stands —
      that fee is the relocation cost and the deterrent.
- [ ] Pass T to the validation + spawn step (Phase 3).
- [ ] **Unsanctioned-move blocking falls out of the same code:**
      if there is no active valid relocation window for that
      company (validation fails, or one is already running), the
      snap-back is the whole response — HQ reverts, no construction
      object, optional feedback message. The fee is the cost the
      player ate for the rejected move.

## Phase 3 — Validate target + spawn construction object

- [ ] In `mod/gs/main.nut`, add a `BeginRelocation(company, T)`
      method called from the Phase 2 detection.
- [ ] Validate T:
      - Own or neutral territory (not enemy). At Stage 1.6 there
        is no enemy, so "enemy territory" is the same stub used in
        Phase 6; for now own/neutral always passes unless T is
        otherwise illegal.
      - Tile clear / buildable for the object (`GSTile.IsBuildable`
        or object-specific check).
      - No relocation already outstanding for this company (one at
        a time).
- [ ] If validation fails: snap-back already happened in Phase 2;
      show a feedback message via `GSGoal.QuestionClient`
      explaining the refusal. Do not spawn an object.
- [ ] If validation passes: spawn the `HQConstructionSite` object
      at T using `GSCompanyMode(company)`-impersonated
      `GSObject.BuildObject`. Store the metadata:
      - `owner_company`
      - `target_tile = T`
      - `days_remaining = 18 months` (store in days for the daily
        countdown; e.g. 18 × ~30 ≈ 540 days, or compute from the
        in-game date 18 months ahead — prefer the date-based
        approach so calendar-length variance does not drift the
        timer)
      - `old_hq_tile`

## Phase 4 — Countdown timer and signs

- [ ] On each **daily** poll, for each active relocation, recompute
      days remaining (from stored target date) and update the two
      signs:
      - Sign at `old_hq_tile`: **"Closes in X days"**.
      - Sign at `target_tile`: **"Opens in X days"**.
- [ ] Signs are company-owned so colour auto-follows. Place both
      on relocation start; remove both on completion (Phase 5) or
      loss (Phase 6).
- [ ] These signs let all players read the relocation clock off
      the map — important once Stage 2 adds opponents who can see
      the doubled vulnerable surface.

## Phase 5 — Completion at timer end

- [ ] When `days_remaining` reaches 0 (target date reached) on a
      relocation:
      1. Remove the `HQConstructionSite` object via the
         impersonation path.
      2. Call `GSCompany.BuildCompanyHQ(target_tile)` to move the
         real HQ. Set the GS's own `current_hq_tile[company]` to
         the target FIRST (or flag the move) so the Phase 2 poll
         does not mistake this sanctioned move for a player
         relocation and snap it back.
      3. Remove both relocation signs. Vanilla player-HQ
         indication takes over.
      4. Drop the relocation entry from the tracking table.
- [ ] Newspaper fire: `GSNews.Create` with `NT_GENERAL` message:
      "HQ relocation complete."
- [ ] Test: trigger a relocation, advance 18 in-game months, watch
      the completion.

## Phase 6 — HQ-outside-territory loss condition

The rule: a company is shut down if EITHER HQ site lies outside the
company's own territory. The two sites are the real HQ at all times,
plus — during an active relocation window — the construction site at
`target_tile`. The HQ has no inherent territory radius (§11), so its
coverage comes entirely from supplied Outposts; an Outpost that
shrinks or starves can leave an HQ stranded. This is fully testable
single-player at Stage 1.6 (no enemy required).

- [ ] Run this check **monthly**, ordered to fire **after** the
      territory recompute for the tick (so it reads fresh borders,
      not last month's). Confirm the recompute cadence + ordering
      against the Stage 1.5 territory pass and document it in
      `design/stage1.6_notes.md`.
- [ ] For each company, gather the HQ sites to test:
      `old_hq_tile` / current real HQ always; `target_tile` only
      while a relocation window is active.
- [ ] Check each against ownership:
      `if (!TileInOwnTerritory(company, site)) {
              TriggerCompanyLoss(company);
       }`
- [ ] `TileInOwnTerritory(company, tile)` reads the Stage 1.5
      territory data. Implement it for real at 1.6 (the data exists
      single-player). The stricter Stage 2.4 "enemy engulfment" case
      is a specialisation of the negation — note in
      `design/stage1.6_notes.md` where the enemy-territory branch
      plugs in.
- [ ] `TriggerCompanyLoss(company)` shuts the company down. At
      Stage 1.6 wire it to whatever single-player loss/end path is
      available (or, if none exists yet, log + end the match) and
      document the seam so Stage 2.4 can route it to the proper
      bankruptcy / surrender path.

## Phase 7 — Cancellation policy (re-confirm)

§11 says no cancellation, no refund. Re-confirm by code:

- [ ] Player demolish on the construction site must be rejected by
      the `HQConstructionSite`'s non-removable flag (set in
      Phase 1).
- [ ] No "cancel relocation" mechanism. A player who clicks the
      native Relocate HQ button again mid-window is just attempting
      another move — the snap-back reverts it, the existing window
      keeps running, and the player ate another relocate fee.
      Confirm this is the observed behaviour.
- [ ] Test that the player cannot abort a relocation by any means
      short of letting it complete.

## Phase 8 — Playtest

- [ ] Solo sandbox: click the native Relocate HQ button, pick a
      target, observe over 18 months.
- [ ] Specifically check:
  - Is the snap-back flicker acceptable, or jarring? (Player
    clicks relocate, HQ jumps to target then snaps back to old
    tile within a tick while the construction object appears at
    target.) Watch whether the one-tick flicker reads as a bug.
  - Does paying the vanilla relocate fee land as a reasonable
    cost, or is it trivial / punitive? Flag for the §11 fee knob.
  - Are the signs readable as "Closes in X days" / "Opens in
    X days"? Does the daily countdown update smoothly?
  - Does the 18-month wait feel as committing as intended?
    (~54 real minutes at default speed.)
  - Does the construction-site sprite communicate clearly that
    something important is happening there?
  - Does completion feel anticlimactic, or is there enough
    feedback (newspaper, sign removal, HQ move)?
  - Try an **unsanctioned** move: relocate with no valid window
    expectation (e.g. to an illegal tile). Confirm snap-back
    reverts it and the fee was charged.
  - **HQ-outside-territory loss:** starve/shrink an Outpost until
    its radius no longer covers the HQ tile. On the next monthly
    pass (after territory recompute) confirm the company is shut
    down. Repeat with a relocation in flight, starving the area
    around `target_tile`, to confirm the construction site also
    triggers the loss.
- [ ] Write findings to `design/stage1.6_notes.md`.

## Phase 9 — Hand-off prep

- [ ] Tag the build (`stage-1.6-prototype`).
- [ ] Confirm with §11 of the concept doc that everything in the
      "HQ relocation" entry is now implemented or stubbed with a
      clearly-documented hook — especially the snap-back, the
      daily poll, the fee-as-cost rule, and the days-based signs.

---

## Reference index

| Doc / file | Why |
|---|---|
| `design/concept.md` §11 | HQ relocation rule (native button + snap-back), all bullet points |
| `design/concept.compressed.md` | `hq_relocation` key |
| `src/script/api/script_company.hpp` | `BuildCompanyHQ`, `GetCompanyHQ` |
| `src/script/api/script_object.hpp` | Object placement |
| `src/company_gui.cpp` | `WID_C_RELOCATE_HQ` — the native button being intercepted |

## Out of scope for Stage 1.6

- Enemy-territory engulfment trigger firing for real (Stage 2.4) —
  the generic HQ-outside-own-territory loss IS in scope at 1.6; only
  the stricter enemy-specialisation defers
- Full bankruptcy / surrender routing (Stage 2.4) — at 1.6
  `TriggerCompanyLoss` uses the available single-player loss/end path
- HQ relocation in matches with more than one company — the rule
  is the same but the test surface needs the multiplayer
  infrastructure
- Story Page relocation UI (DROPPED — native company-window button
  replaces it)
