# Stage 2.2 — Implementation notes

> Implementation session, 2026-06-15. Tasks doc:
> [`design/stage2.2_tasks.md`](stage2.2_tasks.md).

---

## What landed

### Phase 1 — Multi-company claim matrix (covered by Stage 2.0)

`mod/gs/territory.nut::BuildPerCompanyClaims` already iterates every
Outpost via `OutpostOwner` and produces a `{tile → [company_ids]}`
dict. Stage 2.0 implemented and tested this; Stage 2.2 ships the
phase-named regression as
[`testing/scenarios/s2.2_multi_co_matrix.nut`](../testing/scenarios/s2.2_multi_co_matrix.nut).
It covers the 1-co, 2-co overlap, and 4-co (no-overlap) shapes.

The task doc proposed a `(company_id, outpost_iid)` pair per claim
entry. The audit row (Phase 3) attaches per-Outpost identity in a
separate dict instead — the claim list stays a flat company-id list,
which is what every downstream consumer (M2 transitions, boundary
derivation) needs. No code change required.

### Phase 2 — M2 transition rules (covered by Stage 2.0)

`mod/gs/territory.nut::ApplyM2Transitions` implements the full §S2-2
table including the 2026-06-10 hybrid-sticky rule
(`active_owners`) and the 2026-06-06 prev-owner-wins-tie rule. Stage
2.0's `s2.0_m2_transitions.nut` already covered each row;
[`testing/scenarios/s2.2_m2_rows.nut`](../testing/scenarios/s2.2_m2_rows.nut)
restates the assertions under the 2.2 phase-named surface (8 sub-cases
covering all six §S2-2 rows + the two prev-owner subcases).

### Phase 3 — Per-Outpost audit row

New GS state:

```squirrel
outpost_audit[iid] = {
    founder           : int,   // company id at first sight (immutable)
    last_capture_tick : int,   // GSDate at last X -> Y flip (-1 default)
    capture_count     : int,   // non-neutral flips seen (0 default)
}
```

- Declared in `mod/gs/main.nut`.
- Persisted in `mod/gs/lifecycle.nut::Save`/`::Load` under key
  `outpost_audit`, with industry_id integer keys serialised via
  `.tostring()` (same pattern every other Outpost-keyed dict uses).
  Saves predating this field load with an empty dict; the next
  `SyncLabels` pass re-seeds founders from current ownership (best
  approximation for pre-2.2 saves).
- New helpers in `mod/gs/territory.nut`:
  - `EnsureAudit(industry_id, founder)` — idempotent first-sight
    seeding.
  - `RecordCapture(industry_id, prev, new)` — bumps `capture_count`,
    stamps `last_capture_tick`. Seeds a row from `prev` if EnsureAudit
    was missed.
- Wired into:
  - `mod/gs/industries.nut::HandleIndustryOpen` — primary first-sight
    writer (called inside the Outpost branch).
  - `mod/gs/territory.nut::SyncLabels` — fallback writer for
    save-loaded Outposts whose open-event was never delivered to the
    GS.
  - `mod/gs/lifecycle.nut::ProcessMonthEnd` — capture detection,
    immediately after the `ApplyM2Transitions` call. Snapshots pre-M2
    `OutpostOwner(iid)` for every gathered Outpost, applies the
    transition, then compares post-M2 `OutpostOwner` per Outpost.
    Both-non-neutral X → Y triggers `RecordCapture`.

Tests:
[`testing/scenarios/s2.2_audit.nut`](../testing/scenarios/s2.2_audit.nut).

### Phase 4 — Founder-locked Outpost label

**Decision recorded — Option A (bare founder label).**

The task doc offered:
- **A** — Label is the founder's `<Colour>-<N>` forever. Current
  owner inferable from the territory map.
- **B** — Suffix marker, e.g. `Blue-3 [Red]`.

Picked A. Rationale:
1. The boundary fence already draws current ownership via 2CC tint
   on the territory perimeter, so the player can read "who owns the
   ground around the Outpost" at a glance without the label.
2. Option B doubles the label width and competes with the existing
   damage-text in the industry view (Stage 2.0 §S2-3a wires that
   line). Adding `[Red]` in 5 places per Outpost would crowd both
   surfaces.
3. The label as identity (a name) rather than ownership state (a
   status badge) is consistent with how the global label counter
   was redesigned 2026-06-13 — every N is permanent, only the
   colour part shifted on capture. Phase 4 finishes that arc by
   also locking the colour to the founder.

Implementation: `mod/gs/territory.nut::SyncLabels` derives the
colour-source company from `outpost_audit[op.id].founder` when
present, falling back to `owner` for pre-2.2 saves. The sign itself is
still **placed** under the current owner's `GSCompanyMode` so the 2CC
tint on the sign post / fence row reflects the live territory owner
— only the text colour is frozen.

Test:
[`testing/scenarios/s2.2_label_persist.nut`](../testing/scenarios/s2.2_label_persist.nut)
(requires 2 companies; runs against a real industry build).

### Phase 5 — Foreign-Outpost fine

A pure helper `ForeignOutpostFineAmount(centre_tile, founder,
engine_cost)` lives in `mod/gs/territory.nut` and returns the fine
amount (0 or `engine_cost`) given the founder's intended footprint
centre. Neutral ground and the founder's own ground both return 0.
Foreign ground returns `engine_cost` (= 1× engine fund cost per
concept §S2-7).

`mod/gs/industries.nut::HandleIndustryOpen` calls this helper from the
Outpost branch after the existing free-quota refund / charge logic. A
non-zero return triggers:
- `GSCompany.ChangeBankBalance(owner, -fine,
   EXPENSES_CONSTRUCTION, tile)` — the penalty.
- `GSNews.Create(NT_GENERAL, "Outpost founded on enemy ground —
   penalty £NNN charged.", owner, NR_TILE, tile)` — the news ticker.

The fine stacks on top of any free-quota refund: an Outpost #1 by
company A on B's ground is refunded engine cost (free) AND charged
the fine, netting -engine_cost. An Outpost #6+ (past free quota) on
B's ground keeps the engine charge AND the fine, netting -2×engine
cost. The captured Outpost itself stands; the territory-owner stays
B until M2 transitions next month decide whether A's new claim flips
the tile.

Test:
[`testing/scenarios/s2.2_foreign_fine.nut`](../testing/scenarios/s2.2_foreign_fine.nut)
(pure-logic unit test of the helper).

### Phase 6 — Win condition under M2

`mod/gs/victory.nut::CheckVictory` rewritten:
- Counts tiles per distinct owner in `ownership_matrix` (neutral
  skipped).
- Builds a `shares` row per live company (including 0-tile companies,
  so the goal-window row stays present for the player on every
  monthly tick).
- Picks the leader: highest tiles, lowest company id on tie.
- Fires `AnnounceTileRatioVictory(winner_cid, pct)` when the leader's
  ratio ≥ `Config.victory_tile_ratio`.
- Single-shot via `victory_achieved` (carried from Stage 1).

Test:
[`testing/scenarios/s2.2_victory.nut`](../testing/scenarios/s2.2_victory.nut).

### Phase 7 — Match-end / time-limit

New method `mod/gs/victory.nut::CheckTimeLimit`:
- Reads `this.founding_date` (first-company anchor, set by the Stage
  1 RegisterCompany path) and adds `Config.match_months` via
  `DateAddMonths`.
- When `GSDate.GetCurrentDate() ≥ end_date` and `!victory_achieved`,
  picks the leader (same tile-count + lowest-id tiebreak as Phase 6)
  and fires `AnnounceTimeLimit(winner_cid)`.
- Wired into `ProcessMonthEnd` immediately after `CheckVictory`.

Test:
[`testing/scenarios/s2.2_time_limit.nut`](../testing/scenarios/s2.2_time_limit.nut).

---

## Test strategy — real-game vs pure-logic (2026-06-15 revision)

Initial implementation leaned heavily on pure-logic tests against
`MainGS()` instances. User direction (2026-06-15): "Pure logic tests
are not satisfying. Wherever possible I want real game tests."

Rewrote the seven Stage 2.2 scenarios into the following split:

| Scenario | Mode | Why |
|---|---|---|
| `s2.2_multi_co_matrix.nut`   | real-game (`@requires-company:2`) | Builds two real Outposts, drives `RunMonthCycle`, asserts `ownership_matrix` attribution + overlap-band resolution + sticky-while-active across two cycles. |
| `s2.2_audit.nut`             | real-game (`@requires-company:2`) | Builds two Outposts, drives `HandleIndustryOpen` event path, flips ownership via `outpost_owner` (M2 capture surrogate), runs cycles, asserts on `outpost_audit` capture_count + founder + last_capture_tick. |
| `s2.2_foreign_fine.nut`      | real-game (`@requires-company:2`) | Builds Outpost for B on neutral ground (control), then for A on a tile pre-marked as B-owned in `ownership_matrix`. Drives `HandleIndustryOpen`. Asserts A's bank balance delta differs from the control by exactly `engine_cost`. |
| `s2.2_label_persist.nut`     | real-game (`@requires-company:2`) | Builds Outpost as A, syncs labels, flips ownership, syncs again, asserts label text + audit founder unchanged. |
| `s2.2_victory.nut`           | real-game (`@requires-company:2`) | Fills synthesised `ownership_matrix` against the live engine's reported map size, runs production `CheckVictory`, asserts `victory_achieved` + winner attribution + tiebreak. |
| `s2.2_time_limit.nut`        | real-game (`@requires-company:2`) | Pre-dates `founding_date` to past `match_months`, fills `ownership_matrix`, runs production `CheckTimeLimit`, asserts `victory_achieved` + winner + tiebreak + no-fire-before-clock. |
| `s2.2_m2_rows.nut`           | pure-logic | §S2-2 is a discrete state table; one Case per row maps 1:1 to one `(prev, claimants, active_owners)` tuple. Real-game cycles compose multiple rows per tile and lose attribution — the integration angle is already covered real-game by `s2.2_multi_co_matrix.nut` + `s2.2_audit.nut`. Header documents the deliberate choice. |

### Refactors required to make the real-game flow possible

1. **`DetectAndRecordCaptures(outposts, pre_tx_owner)`** —
   extracted the Phase 3 capture-detection loop from
   `ProcessMonthEnd` into a method on `MainGS`. Lets the test harness
   (`_runner/helpers/cycle.nut::RunMonthCycle`) drive the same code
   path as production without copy-pasting it.
2. **`SnapshotOutpostOwners(outposts)`** — companion helper that
   captures the pre-transition `OutpostOwner(iid)` for every gathered
   Outpost. Both `ProcessMonthEnd` and `RunMonthCycle` use it.
3. **`RunMonthCycle` updated** —
   `_runner/helpers/cycle.nut` now snapshots owners, calls
   `ApplyM2Transitions`, then `DetectAndRecordCaptures`. Defends
   `outpost_audit == null` for tests that init the GS by hand.
4. **`TestGS::HasHQ` override** — `s2.2_foreign_fine.nut` subclasses
   `MainGS` and forces `HasHQ → true`. Without this the HQ-first
   gate in `HandleIndustryOpen` refunds + returns before the Phase 5
   fine fires. Production code is untouched; the override only
   bypasses the gate in this test surface where puppets have no HQ.

## Out of scope (handoff)

- **Sweep of foreign infrastructure on captured ground** — Stage 2.3
  per task doc. The Phase 5 fine deters opportunistic placement on
  enemy ground; the sweep is the active enforcement on top.
- **AI fork prep** — Stage 2.4.
- **Targeting mode UI / sign-channel** — Stage 2.5+.
- **Outpost size tiers, multi-mode targeting** — Stage 4 polish.

2.3 (sweep) and 2.4 (AI prep) are independent and can run in
parallel.

---

## Open questions surfaced (none locked this session)

None — every decision asked for by the task doc had an existing
default (Phase 4 Option A) or was unambiguous from the locked
concept (§S2-2 transition table, §S2-7 fine policy, §1.10 L5 match
length).
