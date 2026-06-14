# Stage 2.2 — Two-player territory rules + win condition

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> Productionises the M2 transition matrix + win condition for
> human-vs-human play. Two human companies should be able to play
> a complete game with a working win screen. No AI yet — that's 2.4+.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §6 (Stage 2 prose), §S2-1..S2-4
> - `design/stage2.0_tasks.md` — sandbox foundation
> - `design/stage2.1_tasks.md` — spike findings (per-tile-class
>   verdicts for the sweep wiring in 2.3)
> - `mod/gs/territory.nut` — claim matrix (`BuildClaimMatrix`)
> - `mod/gs/lifecycle.nut` — `MaybeProcessMonth`, `ProcessMonthEnd`
> - `mod/gs/victory.nut` — `CheckVictory`
> - `mod/gs/config.nut` — `victory_tile_ratio = 0.75`
>
> (Module layout: see `design/stage2.0b_notes.md`.)
>
> **Stage 2.2 scope:**
> 1. Multi-company claim-matrix build (extend Stage 1 single-co
>    matrix).
> 2. M2 transition rules wired into monthly tick.
> 3. Per-Outpost audit row (founder, last_capture_tick, capture_count).
> 4. Founder-identity preservation on capture (label stays Blue-3
>    when Red captures it).
> 5. Foreign-Outpost fine on `ScriptEventIndustryOpen` per §S2-7.
> 6. Win condition check per company under M2 sticky territory.
> 7. End-of-match victory news + match-end handling.

---

## Locked decisions (carried from concept §S2)

- M2 transition matrix per §S2-2.
- Uniform-random tiebreak (seeded `Random()`).
- Foreign-Outpost fine = 1× standard purchase price.
- No decommissioning attempt for foreign Outposts.
- Win condition: first company to ≥ 75% of buildable map tiles
  claimed at month boundary.
- Match duration: `Config.match_months = 30` (existing default
  per concept §1.10 L5).
- Sweep in 2.3, not 2.2. 2.2 leaves foreign-infra alone for now.

---

## Phase 0 — Prerequisites

- 2.0 sandbox green (pulse pipeline working).
- 2.1 spike findings published — needed by 2.3 but 2.2 reads them
  for context.
- Two-company harness via `@requires-company:2`.

---

## Phase 1 — Multi-company claim matrix

- Generalise `BuildClaimMatrix` to iterate Outposts of ALL active
  companies, not just company 0.
- Per-tile claim list: `claim[x][y] = [(company_id, outpost_iid), ...]`.
- Storage: stays a 2D array; companion list per tile (small;
  contested tiles are bounded).

**Tests:**
- `s2.2_multi_co_matrix.nut` — two companies, two Outposts in
  range overlap; assert overlap tiles have both claimants.
- `s2.2_single_co_matrix.nut` (regression) — single-co case still
  matches Stage 1 behaviour.

**Exit:** matrix correct for 1, 2, 4 companies.

---

## Phase 2 — M2 transition rules

- Implement `ApplyM2Transitions(prev_ownership, claim_lists) →
  new_ownership`:
  - Per-tile lookup against the transition table (§S2-2).
  - Uniform random across claimants for >1 case via
    `GSBase.RandRange(N)` (seeded).
- Read previous-month ownership; write new ownership.

**Tests:**
- `s2.2_m2_neutral_zero.nut`, `..._one.nut`, `..._many.nut`,
  `..._owned_zero_sticky.nut`, `..._owned_one.nut`,
  `..._owned_many.nut` — one scenario per row of §S2-2 table.

**Exit:** all six rows verified.

---

## Phase 3 — Per-Outpost audit row

- New GS state: `outpost_audit[iid] = { founder, last_capture_tick, capture_count }`.
- On `ScriptEventIndustryOpen` for an Outpost: record founder.
- On transition where derived current-owner moves from X to Y (Y ≠ X
  and Y ≠ neutral): increment `capture_count`; set
  `last_capture_tick = GSDate.GetCurrentDate()`.
- Save: persist audit; rebuild claim matrix on load (concept §S2 D-rule).

**Tests:**
- `s2.2_audit_founder.nut` — found Outpost, assert founder set.
- `s2.2_audit_capture.nut` — flip via M2 contest; assert capture
  fields increment.
- `s2.2_audit_save_load.nut` — save, reload, assert audit intact.

**Exit:** audit survives save/load and tracks captures.

---

## Phase 4 — Outpost label preservation on capture

- Label `<Colour>-<N>` is by FOUNDER, not current owner.
- Sign over Outpost shows founder's colour string + Outpost number.
- On capture, sign text does NOT change; current-owner colour
  reflected via a separate suffix marker (e.g. `Blue-3 [Red]`)
  OR no current-owner indicator (label stays bare).

**Decision** (record in stage2.2_notes.md):
- Option A — bare label (founder only); current owner derivable
  from territory map.
- Option B — suffix marker.

Pick at implementation time based on UI clarity. Default A.

**Tests:**
- `s2.2_label_persist.nut` — capture Outpost; assert sign text
  unchanged from founder's label format.

**Exit:** labels survive captures.

---

## Phase 5 — Foreign-Outpost fine on industry-open

- On `ScriptEventIndustryOpen` for new Outpost:
  - Read territory at footprint centre.
  - If owner = enemy (not founder, not neutral):
    - `GSCompany.ChangeBankBalance(founder, -fund_cost,
      GSCompany.EXPENSES_CONSTRUCTION, footprint_tile)`.
    - News to founder: "Outpost founded on enemy ground —
      penalty £NNN charged."
  - Audit row records founder; current owner stays territory-derived.

**Tests:**
- `s2.2_foreign_fine.nut` — company A's Outpost on B's territory;
  assert A's balance reduced by 1× fund cost; B's balance unchanged;
  industry stands; territory-owner = B.

**Exit:** fine fires correctly; Outpost stands; audit row recorded.

---

## Phase 6 — Win condition under M2

- Existing `CheckVictory` (Stage 1.10 outcomes:118-129) extends to
  per-company tile count.
- Trigger: any company with `claimed_tiles ≥ buildable_tiles *
  Config.victory_tile_ratio`.
- Win news + freeze game (no auto-exit — let player observe).
- Tiebreak if simultaneous: highest `claimed_tiles` wins; if
  still tied, lowest company id wins.

**Tests:**
- `s2.2_victory.nut` — manipulate one company's Outpost radius to
  exceed threshold; assert victory news fires.
- `s2.2_no_premature_victory.nut` — close-to-threshold but under;
  assert no news.

**Exit:** win condition fires correctly under M2 sticky territory.

---

## Phase 7 — Match-end / time-limit

- `Config.match_months` from §1.10. At `founding_date +
  match_months`: end match. Highest tile count wins.
- News, no auto-exit.

**Tests:**
- `s2.2_time_limit.nut` — advance to match end; assert news +
  scoring.

**Exit:** time-limit path works.

---

## Phase 8 — Concept doc updates + handoff

- Update concept §11 victory description if M2 needs threshold
  retune.
- Write `design/stage2.2_notes.md`.
- Hand off to 2.3 (sweep) and 2.4 (AI fork prep) — independent;
  can run in parallel.

---

## Reference index

- `mod/gs/territory.nut` — `BuildClaimMatrix`.
- `mod/gs/victory.nut` — `CheckVictory`.
- `mod/gs/lifecycle.nut` — `MaybeProcessMonth`, `ProcessMonthEnd`.
- `mod/gs/config.nut` — `victory_tile_ratio`, `match_months`,
  `foreign_outpost_fine_mult`.
- Concept locks: §S2-1, §S2-2, §S2-4, §S2-7.

---

## Out of scope for 2.2

- Foreign-infrastructure sweep — 2.3.
- AI work — 2.4+.
- Targeting mode UI / sign-channel — 2.5+.
- Outpost size tiers, multi-mode targeting — Stage 3 polish.
