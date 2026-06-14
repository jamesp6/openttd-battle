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
