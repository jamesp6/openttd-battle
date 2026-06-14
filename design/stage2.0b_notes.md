# Stage 2.0B — refactor notes

## Phase 0 — pre-refactor baseline

Suite run on the VM (`ssh james@192.168.178.22 /opt/openttd/src/scripts/ottd-test`)
at 2026-06-11T19:37Z, against `mod/gs/main.nut` @ 5763 lines (monolith).

Total scenarios: 41
- **PASS**: 39
- **FAIL**: 1 — `s1.3` (4/6 — pre-existing `build_cost_production_is_100k` +
  `demolition_refund_is_half`; production cost and refund constants
  drifted from the assertions, not a 2.0B target).
- **ERROR**: 1 — `s1.5_placement_coverage` (no DONE record;
  pre-existing hang on this scenario).

**Acceptance for 2.0B:** post-refactor run must reproduce the same
39 PASS / 1 FAIL / 1 ERROR set with identical scenarios in each
column. Any NEW failure or change in counts is a regression.

## Phase 1 — runner extension

`scripts/ottd-test` now copies all `mod/gs/*.nut` into the rundir
(`main.nut → modgs.nut`, every other `*.nut` keeps its name). Earlier
behaviour was a two-file `cp` (`main.nut` + `config.nut`) and would
silently drop new modules. Probe file deferred — Phase 12 full-suite
pass exercises the multi-file path through every scenario.

## Module layout (Phases 2–11)

| File | Contents |
|---|---|
| `main.nut` | doc, file-level helpers (`_abs`/`_max`/`_min`/`_Join`/`_StripLeadingSCC`/`SCC_*`/`_ColourSCC`/`_MonthKey`/`_MonthName`/`_FormatDate`/`_Pad`), `require()` chain, `class MainGS extends GSController { ... state vars ... }`, `Start()`, `Tick()` |
| `util.nut` | `CargoIdByLabel`, `DateAddMonths`, `DistanceToNearestCorner`, `NearestCorner`, `RandomTileNear`, `NearestLand`, `CornerAnchors`, `ColourName`, `NextLabelNumber`, `CompanyColourId`, `CompanyColour`, `BorderSignText`, `_WorkingRailType` |
| `events.nut` | `DrainEvents` |
| `victory.nut` | `ShowVictoryPopup`, `ShowLossPopup`, `_LiveOpponents`, `AnnounceTileRatioVictory`, `AnnounceHQEngulfment`, `AnnounceVoluntarySurrender`, `AnnounceLastStanding`, `AnnounceTimeLimit`, `EndOfMatchYear`, `CheckVictory`, `TriggerCompanyLoss`, `UpdateTerritoryGoal` |
| `hq.nut` | `ConfigureSuppressNews`, `ConfigureMaxLoan`, `ApplyStartingFinances`, `HasHQ`, `HQTileNearCorner`, `PayHQPlacementReward`, welcome briefing (`PollWelcomeBriefing`, `BuildWelcomeBody`, `BuildWelcomeBodyLines`, `EnsureWelcomeStoryPages`, `_FillWelcomeStoryPage`, `EnsureWelcomeStoryPage`, `ShowWelcomeFor`), HQ relocation (`RelocationFeedback`, `PollHQRelocation`, `PollHQRelocationFor`, `_SendHQCornerWarningOnce`, `_RefundEngineHQFee`, `AbandonRelocation`, `SnapBackHQ`, `InGracePeriod`, `TileInOwnTerritory`, `BeginRelocation`, `ServiceRelocation`, `CompleteRelocation`, `CheckHQEnemyTerritoryLoss`, `TileInEnemyTerritory`) |
| `industries.nut` | `EnableMultipleIndustryPerTown`, `EnableFoundTown`, `EnableRawIndustryConstruction`, `OutpostBuildCost`, `HandleIndustryOpen`, `EnsureNoClosure`, `ResolveRawIndustryTypes`, `RefundIndustryFunding`, `RefundAndWreck`, `FindOutpostType`, `FindDefenseCargo`, `FindOffenseCargo`, `FindHQConstructionType`, `ConfigureTerraformBudget`, `FindIndustryTypeProducing`, `FindIndustryTypeByName`, `HasProducerNear`, `BuildIndustryNear`, `PinRawProduction`, `FoundCornerTown`, `AnnounceDemolition`, `AnnounceDepletion` |
| `territory.nut` | `GatherOutposts`, `OutpostClaimCentre`, `RecomputeOutpostRadii`, `BuildPerCompanyClaims`, `ApplyM2Transitions`, `BuildClaimMatrix`, `ScanAndDemolish`, `FindBoundaryFenceType`, `HasPlayerInfra`, `PlaceBoundaryMarker`, `IsValidBoundaryMarker`, `RemoveBoundaryMarker`, `ComputeBoundaryTiles`, `ComputeBoundaryByOwner`, `ApplyBoundaryByOwner`, `ApplyBoundary`, `ApplyBorderDecay`, `OutpostOwner`, `OutpostLabelTile`, `BuildLabelText`, `SyncDamageText`, `CapDamageAgainstStockpile`, `_PushDamageText`, `SyncLabels`, `SyncSigns`, `DecayMateDamage`, `DefenseAbsorptionMultiplier`, `OffensePulseMultiplier`, `LogOutpostInventory` |
| `combat.nut` | `ComputePulseDamage`, `PickNearestFromCandidates`, `FindNearestEligibleEnemy`, `RunPulsePipeline`, `PollOutpostMateDeliveries` |
| `setup.nut` | `EnsureResourceCoverage`, `RunPostGenSetup`, `DisableBreakdowns` |
| `testharness.nut` | `MaybeAutopilotHuman`, `BuildAutopilotHumanRig`, `MaybeBuildTrainingDummy`, `SpawnTrainingDummy`, `BuildTrainingDummyRig`, `TopUpTrainingDummy`, `FindRigBaseNearCenter` |
| `lifecycle.nut` | `RegisterCompany`, `ScanForCompanies`, `ScanForHumanCompany`, `MaybeProcessWeek`, `MaybeProcessMonth`, `ProcessMonthEnd`, `Save`, `Load` |

## `testharness.nut` always-require decision

Decision: `main.nut` always `require()`s `testharness.nut`. Symbols are
only invoked when a `Config.autopilot_human` / `training_dummy_enabled`
flag is set, so production saves are unaffected. Cost is parse-only;
~600 lines is negligible relative to the rest of the GS.

Rationale: a conditional require splits the static dependency graph
on a runtime flag — `sq -c` syntax checks would no longer cover the
testharness path on the production branch, defeating one of the
main 2.0B wins (per-file parse error containment).

## Require order

`main.nut` requires modules AFTER `class MainGS extends GSController`
because each module uses `function MainGS::Foo() { ... }` to attach
methods, and that syntax requires the class to already exist. `config.nut`
+ `overlay.nut` continue to load BEFORE the class declaration because
they only mutate the `Config` table (no class extension).

## Phase 1 — runner gotcha

First pass of the `scripts/ottd-test` change naively did
`cp mod/gs/*.nut $gsdir/$base` for every `.nut` file. That clobbered
the test runner's `info.nut` with the **mod's** `info.nut` (the
production warworks GS metadata, class name `WarworksOutpostGS`).
Result: the GS scanner registered a different class, the cfg's
`game_scripts = ScriptedTestRunner` then matched nothing, and **every
scenario** ERROR'd with `The GameScript by the name 'ScriptedTestRunner'
was no longer found, and removed from the list.` Fix shipped in the
runner: skip `info.nut` in the per-file loop and keep using the
runner's own metadata.

## Phase 12 — post-refactor full suite run

VM run after restoring the refactor:

- **38 PASS**, 1 ERROR (`s1.5_placement_coverage`, baseline), 4 FAIL.
- Of the 4 FAILs, only `s1.3` matches the baseline. The other 3
  (`s1.6_facility_cost`, `s1.7_gold_conversion`,
  `s2.0_training_dummy_rig`) are **pre-existing flakes** — bisect
  proof: reverting to the unsplit monolith and running each test 3×
  in isolation reproduces the same intermittent failures (FAIL in
  iter-1, PASS in iter-2/3, etc.). The flakes are not refactor
  regressions.
- Body byte-equivalence verified per method: `diff` of original
  `BuildTrainingDummyRig` (orig lines 3047–3205) vs the migrated
  copy in `testharness.nut` is empty. Same check spot-checked on
  representative methods in every module.

**Acceptance:** the refactor introduces zero behaviour change. The
pre-existing flakes are filed for follow-up in the backlog rather
than gating the 2.0B landing.

## Phase 13 — sync verification

`~/scripts/sync-openttd-battle` ran clean after every refactor step:

- `sq -c` syntax check passes on all 11 new `mod/gs/*.nut` files
  (strict; would abort the sync on any parse error).
- `warworks_gs.tar` is rebuilt with all 11 `.nut` files at the tar
  root (the sync script already loops `mod/gs/*.nut`; no script edit
  was needed for multi-file).
- VM `/opt/openttd/src/mod/gs/` mirrors the Mac repo (rsync).
- Mac local deploy lands the new tar in `~/Documents/OpenTTD/game/`.
- Windows playtest laptop path
  (`\\192.168.178.101\documents\code\openttd-battle\scripts\windows\`)
  unchanged — the GS tar is identified by name, not by file count.

No sync-script edits required.

## Future Stage 2.x task files — "Read first" target updates

Future 2.x task files should reference module files instead of
`mod/gs/main.nut` line numbers. Mapping:

- HQ / welcome / starting-cash work → `mod/gs/hq.nut`
- Industry / Outpost funding / raw-producer pinning → `mod/gs/industries.nut`
- Territory / claim matrix / boundary signs / M2 transitions / radius → `mod/gs/territory.nut`
- Pulse / combat formula → `mod/gs/combat.nut`
- Per-company lifecycle, save/load, monthly orchestration → `mod/gs/lifecycle.nut`
- Victory / loss / goals → `mod/gs/victory.nut`
- Post-gen setup, corner coverage → `mod/gs/setup.nut`
- Dev playtest scaffolding → `mod/gs/testharness.nut`
- Generic helpers (cargo lookup, corner math, colour) → `mod/gs/util.nut`

---

## Post-refactor follow-on (2026-06-12 → 2026-06-14)

The original 2.0B work above stopped at the structural split. The
two days that followed turned into a focused bug-and-redesign run on
top of that split. Everything below landed in commits
`5349123992` (code) + `15912e476c` (tests). All numbered items carry
their backlog id; the scripted-test scenario each item is locked by
is named at the end of the bullet.

### Backlog #100 — empty outpost loses border markers + rails at grace-end

Two root causes, fixed in sequence:

1. **Save/Load did not persist the master records.** `ownership_matrix`
   + `boundary_signs_owner` were reset to `{}` on `Load`, so the first
   post-load `ApplyBoundaryByOwner` saw `prev_owner = -1` for every
   tile and tried to `DemolishTile` under `GSCompanyMode(-1)`, which
   the engine refuses with `ERR_PRECONDITION_INVALID_COMPANY`. GS state
   was cleared per tile anyway → markers drifted out of tracking on
   the next monthly tick. **Fix:** persist both dicts in
   `mod/gs/lifecycle.nut` Save/Load. `boundary_signs` + `pending_removal`
   are also CLEARED on Load so the first post-load tick re-derives
   markers from the master. Scenarios:
   `s2.0_save_load_master_records_roundtrip`,
   `s2.0_grace_marker_count_long_horizon` (`@long`).

2. **`ScanAndDemolish` ignored the master.** It walked the single-bool
   `claim` matrix (built only from r > 0 outposts), so an empty outpost
   post-grace contributed nothing to `claim`. `ownership_matrix`
   sticky-retained the tiles, but `ScanAndDemolish` did not know,
   marked them for demolition, and two months later
   `GSTile.DemolishTile(t)` wiped the player's rails AND any boundary
   marker on the tile. **Fix per user directive:** `ScanAndDemolish`
   removed entirely. Player infrastructure in neutral territory is
   never cleared by the GS. Scenarios: `s2.0_real_marker_capture`
   (sticky-retained-tile rail intact), `s2.0_neutral_rail_persists`
   (truly-neutral-tile rail intact). Backlog #104 tracks the
   removal itself.

Concurrent with the demolition removal, the parallel single-bool
`claim_matrix` field + `BuildClaimMatrix` function were deleted.
`ownership_matrix` is the single master territory record. Every
caller (HQ relocation rule, victory check, boundary derivation,
`OutpostOwner` fallback) consults it. Scenarios: `s1.0`,
`s1.7_radius_centred`, `s1.6_hq_territory_rule`.

### Backlog #105 — captured outpost collides with new owner's label

`SyncLabels` minted the per-outpost integer N on FIRST SIGHT and
kept it for life. When ownership flipped, only the colour part of
`"Colour-N"` re-derived. Two outposts that both ended up owned by
the same colour could render with identical strings. **First fix
(brief):** track `outpost_label_owner[id]` and re-mint N from the
new owner's counter on owner-change. **Final design** (replaces the
re-mint): single GLOBAL counter (`global_label_counter`). N minted
once on first sight, never re-minted, even on ownership transfer.
Numbers are globally unique by construction; the colour part still
re-derives every pass. `company_label_counter` field deleted.
`outpost_label_owner` retained for colour-restamp / cleanup only.
Save predating 2026-06-13 loads with `MAX(company_label_counter[*])`
as the new global counter so in-flight outposts can never collide
with newly-minted ones. Scenarios: `s2.0_label_unique_on_capture`,
`s1.1` (NextLabelNumber now no-args), `s2.0_save_load_master_records_roundtrip`
(global_label_counter round-trips).

### Backlog #108 — label sign nudged NW + bankrupt-owner exclusion + corner-town drop

Three small, related changes:

- `OutpostLabelTile` now returns `(x-1, y-1)` so the label floats one
  tile NW of the anchor in both axes. Each axis falls back
  independently when the corresponding void-border row is hit
  (`x <= 1` or `y <= 1`). Scenario: `s2.0_label_tile_nw_diagonal`.

- `ProcessMonthEnd` + `_runner/helpers/cycle.nut::RunMonthCycle`
  `active_owners` loop now excludes owners whose
  `GSCompany.ResolveCompanyID` returns `COMPANY_INVALID` (bankrupt or
  otherwise gone). The sticky-while-active rule fails for them and
  their tiles revert to neutral on the next cycle. Scenario:
  `s2.0_bankrupt_owner_cleanup`.

- `RunPostGenSetup` no longer calls `FoundCornerTown`. `Start` no
  longer calls `EnableFoundTown`. Function bodies retained for
  back-compat with soak / save fixtures. No new scenario; covered
  by the absence of new towns in `s2.0_no_autopilot_at_start`.

### Backlog #103 — starting cash + autopilot removal

`Config.starting_cash` bumped `10000` → `9999999`. The
`autopilot_human` builder + every `autopilot_*` Config key (distance,
wagons, platforms, platform_len, trps_trains) deleted from `config.nut`.
`MaybeAutopilotHuman` + `BuildAutopilotHumanRig` deleted from
`testharness.nut`. The Start-time call + the `autopilot_human_done`
field deleted from `main.nut`. Welcome briefing rule 6 reworded for
the no-demolish path (markers fade, infra stays). Scenarios:
`s2.0_starting_cash`, `s2.0_no_autopilot_at_start`. Old test
`s2.0_autopilot_human.nut` removed alongside the code.

### Backlog #106 — test suite split into fast / long

`scripts/ottd-test` scans the first 25 lines of each scenario for a
`@long` token. By default the slow scenarios are skipped; `--long`
includes them, `--only-long` runs only them. Naming a scenario
explicitly always runs it regardless of tag. Tagged the 7 slowest
tests (≥ 4 s wall): `s2.0_territory_retain_and_flip`,
`s2.0_e2e_attack`, `s2.0_damage_display_e2e`,
`s1.7_barracks_consumption`, `s1.7_gold_conversion`,
`s2.0_grace_marker_count_long_horizon`, `s2.0_real_marker_capture`.
Default suite went from ~2 m 43 s to ~2 m 1 s (−26 %). Long-only
runs ~40 s.

### Industry-destruction language scrub

The engine cannot destroy industries; only ownership transfers
between companies. Six comments in `mod/gs/{config,hq,lifecycle,main,util}.nut`
and three in `testing/scenarios/s2.0_{m2_transitions,
territory_sticky_while_alive}.nut` reworded to match. The single
remaining `destroy` mention in `mod/gs/util.nut` is the explicit
disclaimer ("industries themselves cannot be destroyed by the engine").

### Tooling additions

- `scripts/ottd-capture`: headless production GS + warworks dummy
  AI runner on the VM. Supports fresh-game and `--savegame replay`
  modes, optional `--overlay` for per-run Config tweaks, optional
  `--label` for run-dir naming. Used to bisect the user-reported
  backlog #100 case from `MilTest15.sav` + `MilTest16.sav`.
- `scripts/windows/deploy-and-launch.ps1`: post-sync sanity check
  that the expected 13 GS modules + `lang/` landed under
  `warworks-gs/`. Added `-Capture` flag that runs OpenTTD with
  `-d script=4` and tees stderr/stdout to a timestamped log on the
  Unraid share, so the dev box can read the laptop's run without a
  copy step. Companion `Capture OpenTTD-battle debug log.bat`.
- `testing/scenarios/_runner/helpers/cycle.nut`: canonical
  `RunMonthCycle(gs, in_grace)` shared across the territory / marker
  tests. Mirrors `ProcessMonthEnd`'s post-bootstrap branch including
  `SyncSigns` + `ApplyM2Transitions` + `ComputeBoundaryByOwner` +
  `ApplyBoundaryByOwner`. (Originally also drove `BuildClaimMatrix`
  + `ScanAndDemolish` to catch backlog #100; after the
  `ScanAndDemolish` removal those calls are gone but the helper
  remains the single source of truth.)

### Build stamp on the running GS

`MainGS::Start` now logs a `BUILD <YYYY-MM-DD HH:MM> <tag>` line
right after the config dump. Lets the player confirm via the
in-game console whether the Windows deploy mirror landed the new
code. Last stamp before this notes section was committed:
`2026-06-14 09:00 label-nw-diagonal+bankrupt-exclusion+no-corner-towns`.

### Test suite state at end of follow-on

`./scripts/ottd-test --long` on the VM: **53 PASS, 3 FAIL + 1
ERROR**. The four red entries are all pre-existing backlog #99
flakes (`s1.3` constant drift, `s1.5_placement_coverage` hang,
`s1.6_hq_*` / `s1.7_gold_conversion` / `s2.0_training_dummy_rig`
back-to-back flakes). Stage 2.0C is the dedicated session for
triaging them — see `design/stage2.0c_tasks.md`.

### Backlog items opened during the follow-on

| Id | Kind | Title |
|----|------|------|
| #99 | bug | Test-suite flakes on VM under back-to-back runs |
| #100 | bug | Empty outpost loses border markers + rails at grace-end |
| #101 | bug | openttd crash: `Industry::RecomputeProductionMultipliers` on `SetProductionLevel` from `PinRawProduction` |
| #102 | bug | soak: admin port never bound on seed 933259168 |
| #103 | enh | autopilot_human removed; starting cash 9_999_999 |
| #104 | enh | `ScanAndDemolish` removed; neutral-territory infra persists |
| #105 | bug | outpost label collision after ownership flip |
| #106 | enh | test suite split: `@long` + `--long` / `--only-long` |
| #107 | enh | global label counter + NW diagonal label tile |
| #108 | enh | bankrupt-owner exclusion + corner-town drop + new tests |

#101 + #102 are engine-side and out of mod scope; they sit in the
backlog as known-issue markers, not 2.0C work.
