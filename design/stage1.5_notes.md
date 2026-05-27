# Stage 1.5 — implementation notes

Status at session close: **committed + tagged, not pushed.**

- Commit: `73d4e5d4` on branch `feature-b-implementation`
- Tag: `stage-1.5-prototype` (annotated)
- No remote `origin` exists (only `upstream` = OpenTTD official). Push
  deferred by user decision. Work rsyncs to Unraid as usual.

## What shipped

NewGRF (`mod/newgrf/warworks.nml`, renamed from `outpost.nml`):
- **Munitions Works** — custom `muniworks_tile` accepting all 9 inputs
  (Coal, Oil, Iron Ore, Grain, Livestock, Wood, Goods, Steel, Gold).
  Hardcoded conversion ratios: raw ×1 / Goods,Gold ×2 / Steel ×4 →
  Materiel. More-text window shows the rates.
- **Barracks** — 3×4 parade-ground layout, mirrored hut sprites. Converts
  Materiel + Civilians → Troops. **Cap-only model**: Materiel stockpiled
  to 1000, Civilians consumed instantly (see limitation below). More-text
  shows status.
- Cargo relabels: Passengers→Civilians (slot 0), Valuables→Gold (slot 10).
  Materiel (slot 12), Troops (slot 13) added without evicting temperate
  defaults.
- `[TEST] Coal Source` + `[TEST] Supply Source` restored for scripted tests.

Game Script (`mod/gs/`):
- `RunPostGenSetup` runs per-corner: `FoundCornerTown` (mandatory,
  exhaustive square scan) + `EnsureResourceCoverage` (4-attempt
  full-radius placement of the six raw producers, radius 40).
- Facilities now **player-funded**: first Munitions Works / Barracks free,
  subsequent £500k, via `HandleIndustryOpen` count table. No longer
  pre-placed.
- `FindIndustryTypeProducing` skips `[TEST]` industries so real vanilla
  producers resolve.
- DisableBreakdowns, EnableFoundTown, territory-goal % display.

Testing:
- Company-puppet harness: idle-AI runner (`testing/scenarios/_runner/idle-ai/`)
  + `GSCompanyMode` so GS can build rail/stations.
- 6 scenarios, all green at close:
  `s1.5_placement_coverage` 5/5, `s1.5_conversion_coal` 10/10,
  `s1.5_barracks` 13/13, `s1.5_no_mapgen` 4/4, `s1.5_placement` 12/12,
  `s1.5` 20/20 (plus `s1.4` 13/13 regression).
- Wired into remote soak orchestrator on docker-host.

## Known limitations (backlogged)

- **#77** — Barracks per-Troop Materiel drain. Matched-drain term made the
  engine discard the reserve; could not fix in NewGRF callback. Cap-only
  model is the workaround. Needs persistent register.
- **#79** — Vanilla raw industries ignore `produce_256_ticks` /
  `prod_multiplier` override (coal mine stays ~4080/mo, not 200). Could not
  override from NewGRF.
- **#80** — Corner industry founding not deterministic. 4-attempt-then-
  give-up can leave a corner missing a raw producer under worldgen variance.
  Scenarios pass but real maps differ.
- **#76** — Munitions Works graphics are a 2×2 crate-pile placeholder.
- **#78** — Dedicated rail vehicles for Troops + Civilians not yet added.

## Hard constraints carried forward

- **No local builds on the Mac** (cmake/make/ninja crash it). Only `nmlc`
  allowed locally. Heavy build/test = remote VM 192.168.178.22.
- Commit/push only when user asks.

## Next

Stage 1.6 — task file `design/stage1.6_tasks.md` exists. Fresh
implementation session.
