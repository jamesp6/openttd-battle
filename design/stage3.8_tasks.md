# Stage 3.8 — Soak coverage + Stage 3 exit

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> Final sub-stage of Stage 3. Comprehensive soak sweeps over all
> Stage 3 knobs; exit-criteria check; concept doc reconciliation
> sweep. After 3.8, Stage 4 (polish) is unblocked.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §S2-1..S2-9 + Stage 2 scope reduction
> - All `design/stage2.X_notes.md` files from 2.0 through 3.3
> - `testing/soak-rig.md` — rig operator guide
>
> **Stage 3.8 scope:**
> 1. Multi-knob matrix soak runs.
> 2. Exit-criteria checks against locked Stage 3 success metrics.
> 3. Concept §11 cleanup (backlog #84) executed.
> 4. NewGRF + GS cleanup (backlog #85) executed.
> 5. Stage 3 done gate signed off.

---

## Locked decisions (Stage 3 exit criteria)

To declare Stage 3 done, ALL of the following must hold across
soak runs:

- **Determinism:** same seed + same Config → same outcome
  (replay-safe).
- **AI completion:** QMTR completes 30-month matches at ≥ 95%
  rate (no deadlock, no exception).
- **Player playability:** human player can beat default QMTR on
  default settings (manual playtest report).
- **Multi-co stability:** four-company soak runs without
  desync.
- **Sweep correctness:** foreign-infra sweep clears stranded
  infra within 3 months consistently.
- **M2 stability:** territory transitions deterministic;
  no oscillation patterns.
- **Pulse balance:** average match has visible territorial
  contest (no single-company runaway in < 10 months;
  no permanent stalemate at default settings).

---

## Phase 0 — Prerequisites

- 2.0 through 3.3 each green individually.
- Backlog #84 (concept §11 cleanup) ready to address.
- Backlog #85 (NewGRF + GS cleanup) ready to address.

---

## Phase 1 — Matrix soak runs

Submit ad-hoc `ottd-soak-batch` with `--config-matrix`. Cells:

| Cell | `pulse_constant_k` | `pulse_auto_range` | `victory_tile_ratio` | `grace_months` |
|---|---|---|---|---|
| baseline | 10 | 40 | 0.75 | 9 |
| hot-pulse | 20 | 40 | 0.75 | 9 |
| cool-pulse | 5 | 40 | 0.75 | 9 |
| short-range | 10 | 20 | 0.75 | 9 |
| long-range | 10 | 60 | 0.75 | 9 |
| low-win | 10 | 40 | 0.50 | 9 |
| high-win | 10 | 40 | 0.90 | 9 |
| short-grace | 10 | 40 | 0.75 | 3 |

- 10 runs per cell, 30 months each.
- Objective: "Stage 3 exit soak — flag desync, AI deadlock,
  runaway expansion, stalemate, sweep failures."
- Inspect `soak_balance` Postgres.

**Exit:** matrix completes; balance findings filed.

---

## Phase 2 — Exit-criteria check

For each criterion in the lock list above:
- Read soak findings.
- Produce a one-line verdict (PASS / FAIL).
- Failures: file backlog items + revisit upstream sub-stage.

**Exit:** all criteria PASS (or failures triaged to specific
sub-stages for re-work).

---

## Phase 3 — Concept §11 cleanup (backlog #84)

- Sweep §11 line-by-line for Materiel/Troops dual-cargo
  references.
- Strike or update to single-cargo MATE references.
- Specifically: §11 Munitions Works section, §11 Barracks
  section, §11 Materiel cap discussion, §11 supplier hierarchy
  diagrams.
- Preserve §11 sub-sections from Stage 1 that are still valid
  (radius formula, grace period, altitude rules).

**Exit:** §11 self-consistent with single-cargo scope cut.

---

## Phase 4 — NewGRF + GS cleanup (backlog #85)

- Remove Barracks industry from `mod/newgrf/warworks.nml`
  (or mark inactive).
- Decide fate of `military_supplies_plant`:
  - Option A: rename to "MATE Supplier" or "Quartermaster Depot",
    keep as the primary MATE source.
  - Option B: remove entirely; MATE produced by vanilla industries
    (Factory → Goods relabelled? or new MATE-producing test
    industry only).
- Remove TRPS cargo references from `mod/gs/industries.nut`
  (`FindOffenseCargo` and call sites) plus any survivors in
  `mod/gs/territory.nut` / `mod/gs/combat.nut`.
- Remove Troops-flow code paths.
- Update welcome-briefing copy.

**Exit:** mod builds clean; soak still passes.

---

## Phase 5 — Stage 3 done gate

- All exit criteria PASS.
- Concept doc reconciled.
- NewGRF + GS cleanup landed.
- Write `design/stage3.8_notes.md` summarising Stage 3 outcomes.
- File backlog item: "Stage 4 (polish) kickoff session — read
  Stage 3 outcomes, plan polish features."
- Update `design/stage2_plan.md` — mark 3.8 complete; note
  Stage 3 closed.

**Exit:** Stage 3 closed.

---

## Reference index

- All `design/stage2.X_notes.md`.
- `testing/soak-rig.md`.
- `mod/gs/industries.nut`, `mod/gs/territory.nut`, `mod/gs/combat.nut`,
  `mod/newgrf/warworks.nml`. (Module layout: `design/stage2.0b_notes.md`.)
- Backlog items #84, #85.
- Concept §11.

---

## Out of scope for 3.8

- Stage 4 polish features — separate stage.
- Targeting mode UI, size tiers, animation — Stage 3.
- AI write-back signs — Stage 3.
- Fog of war — permanently parked.
- Engine patches — out of project scope per §11 top.
