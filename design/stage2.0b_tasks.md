# Stage 2.0B — Refactor `mod/gs/main.nut` into per-domain modules

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).

---

> 2.0B is a **pure refactor**. No behaviour change. `mod/gs/main.nut`
> sits at ~5800 lines after 2.0 shipped, with ~129 `MainGS::` methods
> in one file. This stage splits it into per-domain modules so that
> 2.2, 2.3{a,b,c} land cleanly in the right files, and so a single
> parse error stops affecting the whole GS at once.
>
> **No new feature work in this session.** Any temptation to "fix
> this while I'm in here" — file as a backlog item, do not land.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §11 (Stage 2 scope reduction notes)
> - `design/stage2.0_tasks.md` — feature work landed just before this
> - `design/stage2.0_notes.md` — observed Stage 2.0 outcomes
> - `mod/gs/main.nut` — target of the split
> - `mod/gs/config.nut`, `mod/gs/info.nut` — already separate, no change
> - `scripts/ottd-test` — runner; needs extension to copy multi-file
>   mod/gs to the scenario rundir
>
> **Stage 2.0B scope:**
> 1. Decompose `mod/gs/main.nut` into ~10 named modules along the
>    existing section-banner boundaries.
> 2. Extend `scripts/ottd-test` to stage all `mod/gs/*.nut` into the
>    scenario rundir.
> 3. Verify every existing scripted-test scenario still passes
>    unchanged.
> 4. Verify soak rig + manual playtest on the Windows laptop both
>    still work.
> 5. Update sync script if multi-file `mod/gs/` needs any new artifact
>    handling (likely no change — already tars the whole dir).
> 6. Document the new layout for future task files to target.

---

## Locked decisions

- **Pure refactor.** Zero behaviour change. Every test that passed
  pre-2.0B must pass post-2.0B without modification.
- **Class declaration stays in `main.nut`.** All state vars +
  `class MainGS extends GSController { ... }` live there. Other
  files only add methods via `function MainGS::Foo()`.
- **`main.nut` becomes the require-root.** It calls `require()` on
  every other module at top, in dependency order.
- **Test scenarios that `require("modgs.nut")` keep working.** The
  ottd-test runner continues to copy `main.nut → modgs.nut` (and now
  also copies the rest of `mod/gs/*.nut` as-is).
- **Module file names are stable and document-able.** They will be
  referenced from every future Stage 2.x task file's "Read first"
  list.
- **Dev/playtest scaffolding splits out into its own module
  (`testharness.nut`).** Production GS does not pull it in unless
  a Config flag is set (so production saves stay clean of dev
  symbols).

---

## Planned module layout

| File | Domain | Approx lines |
|---|---|---|
| `main.nut` | `class MainGS` declaration + state vars + `Start()` / `Tick()` orchestration + top-of-file `require()`s | 500–800 |
| `lifecycle.nut` | `RegisterCompany`, `ScanForCompanies`, monthly / weekly tick orchestration, save / load entry points | 300–500 |
| `hq.nut` | Stage 1.6 + 1.10 HQ corner-rule, relocation poll + snap-back, welcome briefing, max-loan force, starting-cash clamp | 600–800 |
| `industries.nut` | `BuildIndustryNear`, `FindOutpostType`, `FindIndustryTypeByName`, raw-producer pin / fund-block, `HandleIndustryOpen` | 600–800 |
| `territory.nut` | `BuildClaimMatrix`, claim-centre helper, radius computation, M2 transition rules, ownership matrix maintenance | 500–700 |
| `combat.nut` | Stage 2.0 §S2-3a pulse pipeline: `RunPulsePipeline`, `FindNearestEligibleEnemy`, `ComputePulseDamage`, drain-signal emit + reset | 400–600 |
| `setup.nut` | Stage 1.5 / 1.6 post-gen starter setup, corner anchors, `EnsureResourceCoverage` | 400–600 |
| `victory.nut` | Win / loss orchestrators per §11 conditions; `CheckVictory` | 200–300 |
| `events.nut` | `HandleEvents`, event dispatch, `ScriptEvent*` decode helpers | 200–400 |
| `testharness.nut` | Stage 2.0 dev/playtest autopilot: dummy AI builder, rail rig, manual-test scaffolding | 500–700 |
| `util.nut` | `CargoIdByLabel`, distance helpers, small leaf utilities | 100–200 |

Total expected: ~5500–6400 lines spread across 11 files (including
the existing `info.nut` + `config.nut`). Net code churn = the
existing 5800-line file moved into 9 new ones, plus a slim main +
`require()` plumbing.

---

## Phase 0 — Prerequisites

- 2.0 must be fully landed and soak-stable. 2.0B cannot ride on top
  of an unstable feature stage.
- Existing test scenarios must all pass pre-refactor (capture the
  baseline result set in `design/stage2.0b_notes.md`).
- `sq -c` syntax-check pre-flight in the sync script is operational
  (already shipped) — this is the safety net for the refactor.

**Exit:** baseline scripted-test report committed; nothing else.

---

## Phase 1 — Runner support for multi-file `mod/gs/`

`scripts/ottd-test` currently does:

```bash
cp "$REPO/mod/gs/main.nut"   "$gsdir/modgs.nut"
cp "$REPO/mod/gs/config.nut" "$gsdir/config.nut"
```

Extend to copy every `*.nut` in `mod/gs/` into the scenario's
`game/scripted-test/` directory, with `main.nut → modgs.nut` and all
other names preserved.

```bash
for f in "$REPO/mod/gs"/*.nut; do
  base="$(basename "$f")"
  if [ "$base" = "main.nut" ]; then
    cp "$f" "$gsdir/modgs.nut"
  else
    cp "$f" "$gsdir/$base"
  fi
done
```

**Tests:**
- Add a stub second file `mod/gs/_runner_probe.nut` containing only
  `function MainGS::__RunnerProbe() { return 42; }`.
- Add a scripted-test scenario `s2.0b_runner_probe.nut` that
  asserts `gs.__RunnerProbe() == 42`.
- Verify pass → runner copies multi-file correctly.
- Delete `_runner_probe.nut` after Phase 1 confirms.

**Exit:** runner-multi-file works; probe scenario passes.

---

## Phase 2 — Extract `util.nut` (smallest-risk lift)

Move leaf helpers with no inter-module dependencies. Examples
(verify exact set against the file):

- `CargoIdByLabel(label)`
- Chebyshev / Manhattan distance helpers
- Any small string / array utility

`main.nut` adds `require("util.nut");` at top, after `require("config.nut");`.

**Tests:**
- All existing scripted-test scenarios still PASS unchanged.
- `sq -c` parse check passes on both files.

**Exit:** util module live; full suite green.

---

## Phase 3 — Extract `victory.nut` (small + well-scoped)

Move the win / loss orchestrators (existing section banner at line
~1842 in current main.nut).

- `CheckVictory()` and any per-condition helpers.
- Any sudden-death / time-limit / surrender branches.

`main.nut` adds `require("victory.nut");`.

**Tests:**
- Existing victory-related tests (`s1.10_*`, any `s2.0_victory*` if
  written) PASS unchanged.
- `sq -c` clean.

**Exit:** victory module live; suite green.

---

## Phase 4 — Extract `events.nut`

Move `HandleEvents()` + per-event dispatch helpers.

- Keep `MainGS::HandleEvents` as the public method; helpers ride
  alongside.

**Tests:**
- Industry-open event tests (`s1.10_*`, `s2.2_foreign_fine.*` if
  pre-2.2 stub exists) PASS.
- Company-event tests PASS.

**Exit:** events module live; suite green.

---

## Phase 5 — Extract `hq.nut`

Move Stage 1.6 + 1.10 HQ machinery (banner at line ~1440 and
~2065 in current main.nut):

- HQ corner-rule placement gate.
- HQ relocation poll + snap-back.
- Welcome briefing (Stage 1.10 L5).
- Max-loan force + zero-loan clamp + £1M starting-cash.

**Tests:**
- `s1.6_hq_*` and `s1.10_*` PASS unchanged.

**Exit:** hq module live; suite green.

---

## Phase 6 — Extract `industries.nut`

Move industry-funding + raw-producer pinning:

- `BuildIndustryNear`, `FindOutpostType`, `FindIndustryTypeByName`,
  `FindIndustryTypeProducing`, `HasProducerNear`.
- `HandleIndustryOpen` for the Outpost + raw-producer paths.
- `EnableRawIndustryConstruction`, `PinRawProduction`.

**Tests:**
- `s1.5_placement*`, `s1.7_*`, `s1.10_*` industry-related scenarios
  PASS.

**Exit:** industries module live; suite green.

---

## Phase 7 — Extract `territory.nut`

Move claim-matrix + radius + M2:

- `BuildClaimMatrix`, claim-centre helper.
- Radius computation (existing §11 formula).
- M2 transition rules (`ApplyM2Transitions` per concept §S2-2).
- Ownership-matrix maintenance.

**Tests:**
- `s1.1_*`, `s1.2_*`, `s1.7_radius_centred`, `s1.7_territory_goal`,
  `s2.0_m2_*` PASS.

**Exit:** territory module live; suite green.

---

## Phase 8 — Extract `setup.nut`

Move Stage 1.5 / 1.6 post-gen starter setup:

- `RunPostGenSetup`, corner anchors, `EnsureResourceCoverage`,
  `EnsureCornerResourceCoverage` (or whatever variants exist).

**Tests:**
- `s1.5_placement_coverage`, `s1.6_corner_anchors`, `s1.6_hq_*`
  PASS.

**Exit:** setup module live; suite green.

---

## Phase 9 — Extract `testharness.nut`

Move Stage 2.0 dev/playtest autopilot scaffolding:

- Manual-test dummy AI / opponent builder.
- Rail rig builder (`BuildPlaytestRailRig` or equivalent).
- Any `Config.devmode_*` gated entry points.

Decision in this phase: should `main.nut` ALWAYS `require()` this
module, or only when a Config flag is set?

- Default: ALWAYS `require()` (file is small; symbols only invoked
  when Config flag enabled; no runtime cost beyond parse).
- Document this in `design/stage2.0b_notes.md`.

**Tests:**
- Manual playtest entry point still works on the Windows laptop
  after a sync.

**Exit:** testharness module live; manual playtest path verified.

---

## Phase 10 — Extract `combat.nut`

Move Stage 2.0 §S2-3a pulse pipeline:

- `RunPulsePipeline` (or equivalent monthly orchestrator).
- `FindNearestEligibleEnemy`, `PickNearestFromCandidates`.
- `ComputePulseDamage`.
- Drain-signal emit + sleep + reset (`SetProductionLevel` calls).

This is moved LAST because it is the most recently-landed code and
the highest risk of subtle breakage on extraction. Land it after
every other module has been proven by the test suite.

**Tests:**
- `s2.0_*` pulse / drain / m2 scenarios PASS.

**Exit:** combat module live; full Stage 2.0 suite green.

---

## Phase 11 — Extract `lifecycle.nut`

Move company-lifecycle plumbing:

- `RegisterCompany`, `ScanForCompanies`.
- Monthly / weekly tick orchestration helpers (the `MaybeProcess*`
  family).
- Save / load entry points (`Save()`, `Load()`, `CallLoad()`).

This is moved late because the orchestration helpers reach into
many other modules; doing it last ensures each leaf module is
already in place.

**Tests:**
- `s1.6_hq_via_tick`, save-load scenarios PASS.

**Exit:** lifecycle module live; suite green.

---

## Phase 12 — `main.nut` slim-down + require-graph verification

After Phases 2-11, `main.nut` should contain only:

- File-level doc comment.
- `require("config.nut");`
- `require("util.nut");`
- `require("events.nut");`
- `require("victory.nut");`
- `require("hq.nut");`
- `require("industries.nut");`
- `require("territory.nut");`
- `require("setup.nut");`
- `require("testharness.nut");`
- `require("combat.nut");`
- `require("lifecycle.nut");`
- `class MainGS extends GSController { ... state vars only ... }`
- `MainGS::Start()` (entry orchestration only — calls into other modules).
- `MainGS::Tick()` (dispatcher only).

Anything else still in `main.nut` after this phase is a sign that
some method needs to migrate. Audit + relocate.

**Tests:**
- Full scripted-test suite PASS.
- Soak baseline (1 match, 18 months) PASS.
- Manual playtest on Windows laptop PASS.

**Exit:** `main.nut` ≤ 800 lines; only orchestration in it.

---

## Phase 13 — Sync script verification

Run `~/scripts/sync-openttd-battle` end-to-end. Verify:

- `mod/gs/*.nut` all land on Unraid + VM + local Mac OpenTTD dir.
- `warworks_gs.tar` artifact contains all the new files at root.
- Windows laptop pulls cleanly from
  `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`.
- `~/.claude/logs/openttd-battle-sync.log` shows no warnings.

If the sync script needs updates (likely NOT — it already tars the
whole `mod/gs/` dir), extend per the session conventions.

**Exit:** sync verified.

---

## Phase 14 — Concept doc updates + handoff

- Update `design/concept.md` if any of the Stage 2.x task files
  reference `mod/gs/main.nut` by line number — replace with the
  appropriate module file. (This is mostly a comment hygiene pass;
  no behaviour change.)
- Write `design/stage2.0b_notes.md` summarising:
  - Module file list + final line counts.
  - Decision on `testharness.nut` always-require vs gated-require.
  - Any subtle Squirrel `require()` ordering gotchas observed.
- Update all 2.x task files to reference the new module names in
  their "Read first" sections (mechanical edit pass).
- Hand off to 2.2 (which will now write into `territory.nut` +
  `lifecycle.nut`, not into a single mega-`main.nut`).

---

## Reference index

- `mod/gs/main.nut` (current monolith).
- `scripts/ottd-test` — runner extension.
- `~/scripts/sync-openttd-battle` — sync verification.
- `testing/scenarios/` — full suite must re-pass.
- Concept §11 + §S2-1..S2-9.

---

## Out of scope for 2.0B

- Any new feature work.
- Any behaviour change.
- Touching `mod/newgrf/`.
- Touching the AI (`ai/quartermaster-ai/`).
- Reorganising `testing/scenarios/`.
- Cleaning up Stage 1.x stale-comment debt — file as backlog item
  if surfaced.
