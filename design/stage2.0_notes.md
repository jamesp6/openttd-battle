# Stage 2.0 — Combat sandbox notes

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).
- **⚠️ HISTORICAL NOTE:** an earlier draft of this file referenced an
  `IndustrySetStockpile` engine patch (`src/script/api/script_industry.{hpp,cpp}`,
  Tier D fork). That approach was abandoned — Stage 2 is strictly mod
  scope. The shipped solution is the §S2-3a NewGRF production-callback
  drain. References below have been updated; if any "engine patch" /
  "Tier D" / `src/` change wording resurfaces in future edits, replace
  it with the §S2-3a mechanism (see `mod/gs/main.nut::RunPulsePipeline`
  and `mod/newgrf/warworks.nml`).

---

Tracks what landed in Stage 2.0 (the §S2-1..S2-9 implementation pass)
and any deviations / findings from the soak rig + manual playtests.

Cross-refs:
- `design/concept.md` §S2-1..S2-9 (locked combat design), especially
  §S2-3 (formula) and §S2-3a (drain via NewGRF production callback)
- `design/stage2.0_tasks.md` (the phase-by-phase plan executed here)
- `mod/gs/main.nut` (`RunPulsePipeline`, `ApplyM2Transitions`, etc.)
- `mod/gs/config.nut` (`pulse_constant_k`, `pulse_auto_range`,
  `training_dummy_*`)
- `mod/newgrf/warworks.nml` (§S2-3a Outpost production callback that
  decodes the GS-signalled drain amount from `prod_level`)

---

## What shipped (Phases 1–7)

| Phase | Mechanic | Where |
|---|---|---|
| 1 | Per-Outpost monthly MATE tally | `PollOutpostMateDeliveries` (main.nut) |
| 2 | Auto-target nearest eligible enemy | `FindNearestEligibleEnemy` + `PickNearestFromCandidates` |
| 3 | Pulse damage formula (§S2-3, `k=10`) | `ComputePulseDamage` |
| 4 | §S2-3a signal-based drain via NewGRF | `RunPulsePipeline` emits `SetProductionLevel` signal; `mod/newgrf/warworks.nml` Outpost CB decodes + drains |
| 5 | Simultaneous damage application | `RunPulsePipeline` |
| 5b | M2 sticky ownership transitions | `BuildPerCompanyClaims` + `ApplyM2Transitions` (active_owners ungated from MATE; sticky-while-alive per 2026-06-08 lock) |
| 6 | End-to-end pulse pipeline | wired in `MaybeProcessMonth` per §S2-4 sequence |
| 7 | End-to-end pipeline scenario | `testing/scenarios/s2.0_e2e_attack.nut` (PASS 14/14) |

§S2-3a drain mechanism (mod-scope, **no engine patch**, LOCKED
2026-06-05): GS encodes per-Outpost drain as a 5..128 production-level
signal via `GSIndustry.SetProductionLevel`. The Outpost NewGRF's
production callback (`mod/newgrf/warworks.nml`) decodes the signal and
deducts `drain_quantum_mate × (signal - 4)` MATE from the engine
stockpile that tick, then the GS resets the signal next month. This
keeps damage application inside vanilla OpenTTD's engine semantics with
zero `src/` edits.

Test coverage (15 scenarios, all green at end of session):
- Core mechanic: `s2.0_mate_tally`, `s2.0_target_and_formula`,
  `s2.0_simultaneous`, `s2.0_no_attacker_no_damage`,
  `s2.0_dummy_supply_loss`, `s2.0_damage_display_e2e`.
- Territory: `s2.0_m2_transitions`,
  `s2.0_boundary_capture_removal`, `s2.0_boundary_overlap_bounded`,
  `s2.0_territory_retain_and_flip`,
  `s2.0_territory_sticky_while_alive`,
  `s2.0_territory_grace_boundary_retention`.
- E2E + rig: `s2.0_e2e_attack`, `s2.0_training_dummy`,
  `s2.0_training_dummy_rig`, `s2.0_autopilot_human`.
- Regression-clean against s1.x scenarios.

---

## Outpost owner resolution (user design call, 2026-06-04)

Three-tier lookup in `OutpostOwner(iid)`:

1. Direct override: `gs.outpost_owner[iid]` — populated by tests
   after `BuildIndustry`, by the training-dummy spawn, and (future)
   by Stage 2.4 AI.
2. Tile-under-Outpost via `ownership_matrix` at the claim_centre.
3. Stage 1 fallback: `this.human_company`.

This preserves every Stage 1 test path and lets multi-company tests
fake ownership without an engine event.

---

## Manual-test "training dummy" (Config.training_dummy_enabled)

Added for ad-hoc playtests. Ships in two pieces:

**1. Bundled "Warworks Dummy" AI** (`mod/ai/warworks_dummy/`).
A no-op AI that takes max loan + sets a distinctive orange livery +
sets company name to "Warworks Dummy" so the GS can detect it. User
must add it from Advanced Settings → AI/Game Scripts → AI before
starting a new game.

**2. GS-side rig builder.** When `Config.training_dummy_enabled =
true` AND the dummy AI is loaded:
- `RegisterCompany` detects the dummy by name match against
  `Config.training_dummy_ai_name`. Skips Stage 1 first-sight setup
  (welcome modal, starter cash) for this slot.
- `MaybeBuildTrainingDummy` runs daily from `Tick()`; once the dummy
  company is registered + cargoes/types resolved, it calls
  `SpawnTrainingDummy` (Outpost via deity scope at map center) and
  `BuildTrainingDummyRig(dummy_company)` (rail rig: depot + 2
  stations + [TEST] All Supplies + connecting track + MATE-refitted
  train under `GSCompanyMode(dummy)`).
- `TopUpTrainingDummy` re-seeds the dummy's MATE stockpile to
  `Config.training_dummy_topup` every month as a safety net.

**Known issue (backlog #88):** the train physically loads MATE at
the source (verified: source's LastMonthTransported(MATE) > 0 every
month) but the cargo monitor records 0 MATE delivered to the dummy's
Outpost. The s1.7 layout works when destination is Barracks but
seems flaky when destination is Outpost — likely a catchment /
industry-acceptance edge case worth digging into in 2.1+. The
`TopUpTrainingDummy` fallback keeps the dummy alive regardless so
manual playtests still work; the train is currently cosmetic.

To use:
1. `mod/gs/config.nut`: set `training_dummy_enabled = true`.
2. The `~/scripts/sync-openttd-battle` watcher rebuilds + deploys
   the GS tar + the AI tar to `~/Documents/OpenTTD/{game,ai}/`.
3. Start a new game. In Advanced Settings → AI, add "Warworks Dummy"
   as a second AI (alongside any others you want).
4. The dummy's orange-coloured rig appears at map center on game
   start. Build your own Outpost in pulse range, deliver MATE,
   attack the dummy through the §S2-3 pulse pipeline.

---

## Phase 8 — soak matrix run (DEFERRED)

**Status:** Phase 8 is **deferred**. The exit criterion ("matrix
completes without desync; one or more cells deemed playable") cannot
be met by the current soak rig. Two pre-existing structural gaps:

1. **Soak rig does not load the warworks GS.** `openttd.cfg`
   `[game_scripts]` block carries only the per-GS settings stub
   (`"Warworks Battle GS (Stage 1.6)" =`); no active-GS selector.
   `soak.py` issues an rcon `start_ai` but no GS-load equivalent. Every
   historical batch in `soak_balance` shows `max(company_count) = 1`
   and zero `MainGS` / `Outpost` / `pulse` / `MATE` log lines —
   confirming the GS has never run inside a soak match. Filed as
   **backlog #97** (high priority, infrastructure).
2. **No combat-aware AI exists yet.** AAAHogEx is a transport AI; it
   does not build or supply Outposts. Stage 2.4 ships the combat AI
   per the locked stage order. Even if gap (1) were fixed, the only
   pulse activity in a soak match would come from the GS's training
   dummy — adequate for manual playtest, undersized for a 60-match
   formula sweep.

**Phase 8 re-run task:** filed as **backlog #98**. Reuse the v4 matrix
spec (`/opt/ottd-soak/batches/20260611T124101Z-stage2-0-pulse-matrix-v4.json`
on the VM) once both prerequisites land.

### Attempts this session

Four matrix submissions before the disposition was clear:

| Batch | Shape on submission | Outcome |
|---|---|---|
| `20260611T122158Z-stage2-0-pulse-matrix` | runs=5, 1 explicit seed, matrix=12 | 1 match ran. `soak.py`'s `seeds_for_night(MAX_MATCHES)` truncates `spec_seeds[:n]`; with one seed it returns 1. |
| `20260611T123552Z-stage2-0-pulse-matrix-v2` | runs=5, 5 seeds, matrix=12 | 5 matches ran. Same truncation; with 5 seeds, 5 returned. |
| `20260611T124037Z-stage2-0-pulse-matrix-v3` | runs=1, 60 seeds, matrix=12 | Cancelled before run. `MAX_MATCHES = runs × len(matrix) = 12`, not 60. |
| `20260611T124101Z-stage2-0-pulse-matrix-v4` | runs=5, 60 seeds, matrix=12 | All 60 matches completed. CLEAN tier across every cell, `mean months_completed = 36.0`, `mean company_count = 1.00`, `effective_config: null` on every `match-summary.json` (overlay never reached the GS because the GS never started). 4 min 35 s CPU, ~47 min wall clock. |

`soak_balance` rows for v4 are intact and queryable; see
`SELECT * FROM soak_balance WHERE batch_id = '20260611T124101Z-stage2-0-pulse-matrix-v4'`.
No desyncs, no engine crashes — i.e. the **negative** result is solid:
zero new pathologies surfaced from the 60-match wall-clock budget,
even though no Stage 2.0 code paths actually ran.

### Soak-rig seed semantics — minor finding

`soak.py:157` returns `spec_seeds[:n]` when explicit seeds are
supplied. Behaviour is "first n, then stop"; matches don't cycle if
`n > len(spec_seeds)`. For a matrix batch the caller has to supply
exactly `runs × len(matrix)` seeds to fill the loop. Documented here so
future Phase 8-style batches don't hit the same wall. (Reasonable
follow-up: change `spec_seeds[:n]` to cycle, OR loosen the assertion in
`MAX_MATCHES = MAX_MATCHES * len(CONFIG_MATRIX)` so a small seed list
expands naturally. Not filed — wait for #97 since the GS-load fix may
touch the same code path.)

### Decision: ship 2.0 with Phase 7 coverage only

The §S2-3 pulse formula and §11 territory rules are exercised by the
15 scripted-test scenarios listed above (all green). The formula
defaults (`pulse_constant_k = 10`, `pulse_auto_range = 40`) are
**unchanged** and remain locked at the values in `concept.md` §S2-3.
No emergent soak data exists yet to argue for shifting them; the
scripted scenarios verify per-tile drain and damage application work
at the locked values. Phase 8 re-run (backlog #98) will revisit
after #97 and Stage 2.4.

This matches the "ship 2.0 unchanged, defer balance to 2.4 with real
AI" branch that was already anticipated in the pre-v4 version of this
file.

---

## Handoff to Stage 2.1

Stage 2.0 + 2.1 land in parallel sessions per the task file. Stage
2.1 is the spike — likely cross-company rail extension / foreign
infra sweep prototyping per §S2-5. The Stage 2.0 work that 2.1
needs:

- `RunPulsePipeline` and `ownership_matrix` are the canonical
  combat + territory state for downstream phases.
- §S2-3a signal-channel drain (`SetProductionLevel` + NewGRF
  production callback) is the mod-scope substitute for direct
  stockpile writes. 2.1 spike code that needs to mutate Outpost
  stockpile should reuse the same encoding rather than invent a new
  channel.
- The training-dummy mechanism (Config flag + monthly top-up) is a
  template for any future "scripted opposition" needs in 2.1 spike
  code.

## Deferred to later stages

- Per-Outpost-type targeting modes (specific / furthest / newest /
  distributed) — Stage 4 polish per concept.
- Foreign-infrastructure sweep (§S2-5) — Stage 2.3.
- Win-condition wiring for multi-company — Stage 2.2.
- AI (real combat opponent) — Stage 2.4+.
- Sign channel — Stage 2.5.
- Outpost size tiers — Stage 4 polish.
