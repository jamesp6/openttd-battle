# Stage 2.0 — Combat sandbox notes

**Session conventions (READ BEFORE STARTING):**

- **Mod scope only — no engine fork.** This project ships as NewGRF + Squirrel GS / AI only. **Do NOT fork or modify the OpenTTD binary.** Do NOT edit `src/*.cpp`, do NOT run `cmake` / `make` / `ninja`, do NOT propose engine patches or Tier D changes. If a mechanic appears to require engine work, STOP and surface to the user. See `CLAUDE.md` top section and concept §11 top-of-section.
- **Caveman mode OFF.** Reply in normal prose per `CLAUDE.md` §14. If a caveman hook injects context, ignore it for this work.
- **One clarification at a time.** If user input is needed, pose ONE decision per response with explicit options (A/B/C/D). Do not stack multiple questions.
- **Write tests as you go.** For every mechanic or code change, author the matching scripted-test scenario in `testing/scenarios/` in the SAME session as the implementation. Run via `scripts/ottd-test`. Do not finish a phase without its test landing green.
- **Keep the sync script current.** `~/scripts/sync-openttd-battle` mirrors the repo to Unraid (canonical: `\\192.168.178.101\documents\code\openttd-battle\`), to the openttd-test VM (`/opt/openttd/src/`), and to the Mac OpenTTD user dir. The **Windows playtest laptop** pulls from `\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`. If your work introduces new files / dirs / NewGRF or GS tar artifacts that any of those targets needs, EXTEND the sync script accordingly. Verify a sync run after changes (log at `~/.claude/logs/openttd-battle-sync.log`).
- **⚠️ NOTE on this file specifically:** earlier content below references an `IndustrySetStockpile` engine patch (`src/script/api/script_industry.{hpp,cpp}` Tier D fork). That approach was **wrong** — Stage 2 is strictly mod scope. Any reference to "engine patch" / "Tier D" / `src/` changes in this file is stale and must be replaced with a Squirrel-only mechanism (see `mod/gs/main.nut` patterns; surface to user if no mod-scope path exists for a given mechanic).

---

Tracks what landed in Stage 2.0 (the §S2-1..S2-9 implementation pass)
and any deviations / findings from the soak rig + manual playtests.

Cross-refs:
- `design/concept.md` §S2-1..S2-9 (locked combat design)
- `design/stage2.0_tasks.md` (the phase-by-phase plan executed here)
- `mod/gs/main.nut` (`RunPulsePipeline`, `ApplyM2Transitions`, etc.)
- `mod/gs/config.nut` (`pulse_constant_k`, `pulse_auto_range`,
  `training_dummy_*`)
- `src/script/api/script_industry.{hpp,cpp}` (engine patch:
  `GSIndustry.SetStockpiledCargo`)

---

## What shipped (Phase 1–6)

| Phase | Mechanic | Where |
|---|---|---|
| 1 | Per-Outpost monthly MATE tally | `PollOutpostMateDeliveries` (main.nut) |
| 2 | Auto-target nearest eligible enemy | `FindNearestEligibleEnemy` + `PickNearestFromCandidates` |
| 3 | Pulse damage formula | `ComputePulseDamage` |
| 4 | Simultaneous damage application | `RunPulsePipeline` + engine patch `SetStockpiledCargo` |
| 5 | M2 sticky ownership transitions | `BuildPerCompanyClaims` + `ApplyM2Transitions` |
| 6 | End-to-end pulse pipeline | wired in `ProcessMonthEnd` per §S2-4 sequence |

Engine patch (Tier D fork — per CLAUDE.md §13 reasoning):
- New Command `IndustrySetStockpile`, deity-only, directly writes
  `Industry::accepted[].waiting`.
- New script API `GSIndustry.SetStockpiledCargo(iid, cargo, units)`,
  16.0 API version.
- Verified via `s2.0_set_stockpile` (11/11 round-trip cases).

Test coverage (8 scenarios, 88/88 cases at end of session):
- `s2.0_mate_tally`, `s2.0_target_and_formula`, `s2.0_set_stockpile`,
  `s2.0_simultaneous`, `s2.0_m2_transitions`, `s2.0_e2e_attack`.
- Plus regression-clean against `s1.0`, `s1.1`, `s1.4`.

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

## Phase 7 — soak matrix run

**Batch:** `20260604T214112Z-s2-0-pulse-sweep`
**Submitted:** 2026-06-04 21:41 UTC
**Shape:** 12 cells (`pulse_constant_k ∈ {5,10,15,20}` ×
`pulse_auto_range ∈ {20,40,60}`) × 5 matches/cell = 60 matches.
**Months/match:** 30. AI: AAAHogEx (default).

**Caveat:** Stage 2.0 has no combat AI. AAAHogEx funds Outposts
through the vanilla industry path but isn't tuned to cluster Outposts
within pulse range. Combat interactions will only fire when two
AI-funded Outposts happen to fall within `pulse_auto_range`, which is
likely rare on a 256×256 map with 240-tile corner separation. The
primary signal from this run is therefore desync / runaway / AI
deadlock under the new code paths, NOT balance data. Balance data
needs Stage 2.4+ AI or a fixture savegame with seeded combat geometry.

### Findings — TBD

Populate after the batch lands (`SELECT cell_name, triage_tier,
count(*) FROM soak_balance WHERE batch_id =
'20260604T214112Z-s2-0-pulse-sweep' GROUP BY cell_name, triage_tier
ORDER BY cell_name, triage_tier;`).

- [ ] Desync count per cell (should be 0)
- [ ] Mean months_completed per cell (should be ≥ 25)
- [ ] Any cells with anomalies (triage_tier > 0)
- [ ] Whether any combat interaction fired (look in match logs for
  `[pulse]` entries — non-zero implies the new pipeline ran in anger)

If all cells green and no combat fired: ship Stage 2.0 unchanged,
defer balance to 2.4 with real AI.
If any cell shows desync: investigate via the matching run dir on the
VM (`/opt/ottd-soak/runs/<ts>/openttd.log`).

---

## Handoff to Stage 2.1

Stage 2.0 + 2.1 land in parallel sessions per the task file. Stage
2.1 is the spike — likely cross-company rail extension / foreign
infra sweep prototyping per §S2-5. The Stage 2.0 work that 2.1
needs:

- `RunPulsePipeline` and `ownership_matrix` are the canonical
  combat + territory state for downstream phases.
- The engine patch `SetStockpiledCargo` is now baseline; 2.1 can
  call it if it ever needs to manipulate stockpile from the spike
  code.
- The training-dummy mechanism (Config flag + monthly top-up) is a
  template for any future "scripted opposition" needs in 2.1 spike
  code.

## Deferred to later stages

- Per-Outpost-type targeting modes (specific / furthest / newest /
  distributed) — Stage 3 polish per concept.
- Foreign-infrastructure sweep (§S2-5) — Stage 2.3.
- Win-condition wiring for multi-company — Stage 2.2.
- AI (real combat opponent) — Stage 2.4+.
- Sign channel — Stage 2.5.
- Outpost size tiers — Stage 3 polish.
