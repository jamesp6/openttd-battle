# Stage 2.0C — Fix failing scripted tests

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> 2.0C is **bugfix-only**. The scripted-test suite has accumulated
> regressions across the Stage 2.0 + 2.0B work. Triage each failure
> to root cause, then fix EITHER the test (if its expectations are
> now stale relative to a locked Stage-2 decision) OR the code (if
> behaviour has actually drifted from a lock).
>
> **No new feature work in this session.** Any temptation to extend
> a mechanic while fixing — file as a backlog item, do not land.
>
> **No concept change in this session.** If a fix would require
> reinterpreting a locked decision in `concept.md`, STOP and
> surface to the user (concept-session boundary per `CLAUDE.md`
> §14). The fix waits for a concept-session resolution.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §S2-1..S2-9 + Stage 2 scope reduction
> - `design/stage2.0_notes.md` — what Stage 2.0 shipped
> - `design/stage2.0b_notes.md` — module layout after the refactor
> - `mod/gs/main.nut` + the rest of the `mod/gs/*.nut` modules
> - `testing/scenarios/*.nut` — the failing scenarios
> - `testing/.runs/<latest>/` — kept rundirs for failed scenarios
> - `scripts/ottd-test` — runner; honours `OTTD_KEEP=1`
>
> **Stage 2.0C scope:**
> 1. Triage 4 known-failing scenarios from the latest kept run.
> 2. Catch any additional failures surfaced on a clean re-run.
> 3. Fix root cause for each (code or test, whichever is wrong).
> 4. Re-run full suite; confirm all green.
> 5. Soak baseline still passes.

---

## Locked decisions (this session)

- **No code without test rerun.** Every fix lands with a fresh
  `scripts/ottd-test <scenario>` run that the fix turns green.
- **Test-vs-code call** is per-scenario. If the test's expected
  numeric value contradicts a config knob's locked default, the
  TEST is wrong. If observed behaviour contradicts a concept §S2
  lock, the CODE is wrong.
- **Engine crashes never get a code-side workaround that hides
  the cause.** Root-cause first, then a minimal fix.
- **No concept revision in this session.** If a fix would require
  it, stop and surface.

---

## Phase 0 — Prerequisites

Capture the baseline failure set before touching anything:

- Run `OTTD_KEEP=1 scripts/ottd-test` from repo root.
- Record PASS / FAIL / ERROR per scenario in
  `design/stage2.0c_notes.md` under "Baseline failures".
- For each FAIL / ERROR: copy the relevant `[TEST] FAIL ...`
  reason lines + any engine crash traces.

Known failures from the run at `testing/.runs/20260611T193331Z/`
(the latest kept):

| Scenario | Symptom |
|---|---|
| `s1.3` | `production mode` got £500k want £100k; `demolition_refund_is_half` got £250k want £50k |
| `s1.5_placement_coverage` | openttd crashed at `Industry::RecomputeProductionMultipliers` (`CmdIndustrySetProduction`) |
| `s1.6_hq_multicompany` | uncaught Squirrel exception `the index '0' does not exist` — only one of two expected idle-AI companies registered |
| `s2.0_simultaneous` | empty `openttd.log`; no `[TEST]` lines at all |

A clean re-run may surface more. Treat the table as a floor, not
a ceiling.

**Exit:** baseline failure table committed to `stage2.0c_notes.md`.

---

## Phase 1 — Triage `s1.3` (numerical drift)

Reasons recorded:

```
[TEST] FAIL build_cost_production_is_100k reason=production mode = £100k got=500000 want=100000
[TEST] FAIL demolition_refund_is_half     reason=refund = floor(0.5 * build cost) = £50k got=250000 want=50000
```

Investigation steps:

1. Read `testing/scenarios/s1.3.nut`; identify which Outpost /
   facility cost it asserts on and which config knob backs it.
2. Read `mod/gs/config.nut` for the current value of that knob.
3. Read `mod/gs/industries.nut` for the cost-calculation path
   (likely `HandleIndustryOpen` / facility-cost charge).
4. Decide if the £100k value was a Stage-1.3-era number and the
   knob since drifted under a locked Stage 1.6 / 1.10 decision.

Decision matrix:

- If the £500k value is a config drift bug → fix the config knob,
  keep the test.
- If the £500k is the new locked default per a Stage 1.6 / 1.10
  lock → update the test's expected numbers; note in
  `stage2.0c_notes.md` which lock supersedes Stage 1.3's
  assumption.

**Tests:**
- `scripts/ottd-test s1.3` → PASS.

**Exit:** s1.3 green.

---

## Phase 2 — Triage `s1.6_hq_multicompany` (multi-co setup regression)

Reasons recorded:

```
[TEST] FAIL both_hqs_built       reason=both companies' HQs built
[TEST] FAIL both_baselined       reason=both companies baselined
[TEST] FAIL both_windows_open    reason=both companies have independent relocation windows
[TEST] FAIL c0_correct           reason=company 0 snapped back to A0 + window targets B0
[TEST] FAIL c1_correct           reason=company 1 snapped back to A1 + window targets B1
[TEST] FAIL scenario-exception   reason=uncaught: the index '0' does not exist
```

Investigation steps:

1. Read `testing/scenarios/s1.6_hq_multicompany.nut`. It declares
   `@requires-company:2` and expects two AI companies plus their
   per-company state from `gs.company_founding`.
2. Read `scripts/ottd-test` lines that handle `@requires-company:N`
   and `game_start.scr` writing. Confirm it still emits two
   `start_ai IdleTestAI` lines.
3. Read `mod/gs/lifecycle.nut` (post-2.0B) for `RegisterCompany`
   / `ScanForCompanies`. The "index '0' does not exist" suggests
   `gs.company_founding[0]` is missing — i.e., either the GS
   didn't register the first AI before the scenario asserted, or
   the registration table is keyed differently than the scenario
   assumes.
4. Check whether the 2.0B refactor moved `RegisterCompany` to a
   module that no longer fires on `ScriptEventCompanyNew` (e.g.,
   `events.nut` lost the dispatch case).

Likely fixes:

- If event dispatch lost the case → restore in `events.nut`.
- If timing changed (scan happens before the AI registers) →
  scenario should sleep / poll longer before asserting.
- If table layout changed (keyed differently post-2.0B) →
  scenario reads need updating.

**Tests:**
- `scripts/ottd-test s1.6_hq_multicompany` → PASS.
- `scripts/ottd-test s1.6_hq_via_tick`, `s1.6_hq_relocation`,
  `s1.6_hq_territory_rule` → PASS regression.

**Exit:** s1.6_hq_multicompany green; sibling s1.6 tests still
green.

---

## Phase 3 — Triage `s2.0_simultaneous` (empty log)

Empty `openttd.log` means either:

- Scenario file has a Squirrel parse error → the GS never started.
- Engine crashed before the first `GSLog` flush.
- `openttd.cfg` references the wrong GS slot.

Investigation steps:

1. Read `testing/scenarios/s2.0_simultaneous.nut`. Run
   `sq -c -o /tmp/x.cnut testing/scenarios/s2.0_simultaneous.nut`
   to catch any parse errors the sync script's warning pass may
   have missed.
2. Re-run with `OTTD_TIMEOUT=300 OTTD_KEEP=1 scripts/ottd-test s2.0_simultaneous`
   and inspect every artifact in `testing/.runs/<ts>/s2.0_simultaneous/`
   (cfg, game_start.scr, full openttd log including stderr).
3. If a crash trace appears, treat similar to Phase 4.
4. If no crash and no log: check that the runner's GS staging
   step copied `modgs.nut` + every other module file under
   `game/scripted-test/`. (2.0B's runner change should handle
   this, but a regression here would explain empty output.)

**Tests:**
- `scripts/ottd-test s2.0_simultaneous` → PASS with non-empty log
  and a `[TEST] DONE` line.

**Exit:** s2.0_simultaneous green.

---

## Phase 4 — Triage `s1.5_placement_coverage` (engine crash)

⚠️ **Highest-risk failure.** The engine crashed at
`Industry::RecomputeProductionMultipliers` during
`CmdIndustrySetProduction`. The §S2-3a drain mechanism calls
`GSIndustry.SetProductionLevel`, which routes through that command.
A crash here means the mod hit an engine assertion / invariant.

Investigation steps:

1. Read `testing/scenarios/s1.5_placement_coverage.nut`. Identify
   what state it puts industries into.
2. Read `mod/gs/combat.nut` (post-2.0B) for `SetProductionLevel`
   call sites and their precondition checks (industry exists, is
   the Outpost type, is not closed, prod-level in [4,128] range).
3. Read `mod/gs/main.nut::Tick()` or monthly-tick orchestration
   to confirm the pulse pipeline isn't firing on a not-yet-fully-
   initialised industry during s1.5's setup.
4. Read `mod/newgrf/warworks.nml` Outpost production callback for
   any branch that could trip the engine's
   `RecomputeProductionMultipliers` assertion (e.g., negative or
   out-of-range `subtract_input`).
5. If the crash is reproducible with the GS off, the bug is in
   the NewGRF callback. If only with the GS on, in the GS
   signalling.

Fix candidates (mod-scope only):

- Add a precondition check before every `SetProductionLevel`
  call: industry valid, not closed, type is Outpost.
- Gate the pulse pipeline on `Outposts.len() > 0` and the
  one-time post-gen-setup-complete flag.
- Clamp the NewGRF callback's computed `subtract_input` to
  `[0, accepted_MATE_waiting]`.

**⚠️ If after investigation the crash appears to require an engine
fix:** STOP. Document the trace + repro in
`design/stage2.0c_notes.md` under "Concept-blocker". Surface to
the user for a concept-session resolution. Do NOT add a code-side
workaround that masks the cause.

**Tests:**
- `scripts/ottd-test s1.5_placement_coverage` → PASS.
- `scripts/ottd-test s2.0_simultaneous s2.0_e2e_attack` →
  PASS regression (since these exercise the same drain path).

**Exit:** s1.5_placement_coverage green AND no other §S2-3a-using
scenario regresses.

---

## Phase 5 — Catch-all: clean full-suite re-run

After Phases 1-4:

- `OTTD_KEEP=1 scripts/ottd-test` → expect all green.
- Address any additional failures surfaced (use the Phase 1-4
  triage pattern: numerical drift → fix knob or test; engine
  crash → root-cause then minimal fix; missing event → restore
  module wiring).

Per-failure entry in `design/stage2.0c_notes.md`: scenario name,
symptom, root cause, fix, test verdict.

**Exit:** every scenario PASS or ERROR-free.

---

## Phase 6 — Soak baseline rerun

After full suite green:

- Submit a small ad-hoc soak via the rig with the project
  default config:
  - `--runs 3 --months 12 --name s2.0c_post_fix`
  - Objective: "Post-2.0C bugfix soak — confirm no regression in
    pulse / M2 / sweep behaviour."
- Inspect `soak_balance` Postgres for any new anomalies.

**Exit:** soak completes without desync; no new bug items filed.

---

## Phase 7 — Concept doc updates + handoff

- Update `design/stage2.0c_notes.md` with the full per-failure
  table from Phase 5.
- If any test had its expected values updated, note in
  `stage2.0c_notes.md` which Stage-2 lock supersedes the
  Stage-1-era expectation.
- If a concept-blocker was surfaced under Phase 4, do not close
  this stage — wait on the concept session.
- Otherwise, mark 2.0C complete in `design/stage2_plan.md`. The
  AI thread (Stage 3: 3.0 → 3.1 → 3.2 → 3.3 → 3.4 → 3.5 → 3.6 → 3.7)
  and the territory/sweep thread (2.1 → 2.2 → 2.3a/b/c) can both
  resume cleanly.

---

## Reference index

- `scripts/ottd-test` — runner; honours `OTTD_KEEP=1`.
- `testing/.runs/<ts>/<scenario>/openttd.log` — per-run log.
- `mod/gs/*.nut` — module layout per `design/stage2.0b_notes.md`.
- `mod/newgrf/warworks.nml` — Outpost production callback (§S2-3a).
- Concept §S2-3a, §S2-9.
- Stage 1.3, 1.5, 1.6, 1.10 task files for the lock context behind
  any numerical-drift fix.

---

## Out of scope for 2.0C

- New feature work — surface to a 2.x task file.
- Refactoring beyond the minimum needed to fix a root cause.
- Concept revision — surface to a concept session.
- AI work — 2.4+.
- Cleaning up unrelated stale comments — backlog if surfaced.
