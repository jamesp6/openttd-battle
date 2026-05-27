# Stage 1.6 — implementation notes

HQ relocation (native button trigger + snap-back). Implementation
session 2026-05-24.

## Locked design decision (this session)

- **HQ-in-enemy-territory loss = ENEMY only.** A company is shut down
  if either HQ site falls into *enemy* territory; own + neutral land
  are safe (matches concept §11 "build freely on neutral"). Decided
  2026-05-24 after surfacing the conflict with the earlier "outside
  own territory" wording. Phase 6 is therefore a stub at 1.6 (no
  enemy) and goes live in Stage 2.4.

## What was implemented

All in `mod/gs/main.nut`, `mod/gs/config.nut`,
`mod/newgrf/warworks.nml`, `mod/newgrf/lang/english.lng`. **No C++
changes** — Stage 1.6 is entirely NewGRF (object) + Game Script.

- **Phase 1** — `FEAT_OBJECTS` `hq_construction_site`, 2×2,
  `OBJ_FLAG_2CC`, placeholder = reused guard-tower sprite. Lang:
  `STR_OBJCLASS_HQ_RELOC`, `STR_OBJ_HQ_CONSTRUCTION_SITE`.
- **Phase 2** — `PollHQRelocation()` daily (main loop sleeps 74 ticks
  ≈ 1 day). Detects native HQ moves, `SnapBackHQ()` reverts.
- **Phase 3** — `BeginRelocation()` validates target (enemy stub) +
  spawns object under `GSCompanyMode` impersonation.
- **Phase 4** — two date-based signs ("Closes/Opens in N days"),
  refreshed each day in `ServiceRelocation()`.
- **Phase 5** — `CompleteRelocation()` clears object, moves real HQ,
  removes signs, fires news. Sets `hq_current_tile` to target BEFORE
  the move so the poll does not snap the sanctioned move back.
- **Phase 6** — `CheckHQEnemyTerritoryLoss(claim)` called from
  `ProcessMonthEnd` **after** `BuildClaimMatrix`/`ApplyBoundary`.
  `TileInEnemyTerritory()` + `TriggerCompanyLoss()` are stubs.
- Config: `hq_relocation_months = 18`. Save/Load: `hq_current_tile`,
  `hq_relocation`.

## Key engine/API findings

- **HQ footprint is 2×2**, not 4×4 (`src/object_cmd.cpp` indexes
  `_object_hq` by `TileY<<1 | TileX`).
- **`BuildCompanyHQ` moves freely** — "if built again, the old one is
  removed" (`script_company.hpp`). Snap-back relies on this. Needs
  `GSCompanyMode` (it's a `@game` call) + a clear/flat target. After
  snap-back to `old`, the target tile `T` is clear, so the 2×2 object
  places fine.
- **Object must be REMOVABLE** (no `OBJ_FLAG_IRREMOVABLE`). That flag
  blocks the owning company — hence the GS impersonating it — from
  clearing the object (`object_cmd.cpp` `ClearTile_Object`, the
  `CannotRemove` branch refuses everyone but magic-bulldozer). With
  it set, Phase 5 completion-removal would be impossible.
- **No GS API to query an object on a tile.** So the relocation
  **countdown is GS-authoritative**, independent of the object. If the
  player demolishes the cosmetic object mid-window the timer still
  completes on schedule — which is exactly concept §11 "no
  cancellation" (demolishing buys nothing). The two signs carry the
  clock meanwhile.
- **Relocate fee:** the player's native button click pays the engine
  relocate cost (≈1% company value, `object_cmd.cpp` line ~600). The
  GS snap-back's `BuildCompanyHQ` also costs the company a build. Net
  deterrent for unsanctioned moves; flag in Phase 8 whether it lands
  as reasonable vs punitive (§11 fee knob).

## Stage 2.4 hook locations

- `MainGS::TileInEnemyTerritory(company, tile)` — replace the
  `return false` stub with a lookup against the enemy companies' claim
  matrices. Same stub serves the Phase 3 target validation and the
  Phase 6 loss check.
- `MainGS::TriggerCompanyLoss(company)` — replace the log-only stub
  with the real bankruptcy / surrender / HQ-engulfed-win path.
- The loss check already runs monthly after the territory recompute,
  iterating real HQ + (during a window) the construction-site tile.
- `PollHQRelocation` / `CheckHQEnemyTerritoryLoss` currently service
  only `this.human_company`; loop over all companies for Stage 2.

## Validation done

- **NewGRF object: nmlc-clean** (`Object items: 1/64001`, no errors).
  Compiled + deployed to `/opt/ottd-soak/.openttd/newgrf/warworks.grf`
  (symlinked to the source-tree build).
- **GS load: clean** in a real 24-month soak match (run
  `20260524T075644Z`): exit 0, GS start banner present,
  `effective_config` shows `hq_relocation_months: 18` (proves
  `config.nut` + `main.nut` parsed past `Start()`), zero
  Squirrel/script errors in the 55 KB log. All new functions parse.

## Phase 8 validation — DONE (live Windows game, 2026-05-27)

All items below were verified by the player in a real single-player
game (not just the soak rig, which is AI-only). See the "Stage 1.6
COMPLETE" section for the bugs surfaced + fixed during this validation.

- `FindHQConstructionType()` resolves the object id at runtime — ✅
  (confirmed via the drift-diag `resolved id=N` line; the stale-GRF
  deploy bug had been hiding it).
- Full flow: native Relocate HQ → snap-back → construction object →
  signs count down → HQ moves on completion — ✅ observed live.
- Snap-back of an unsanctioned / second move; demolishing the object
  does not cancel — ✅.
- Relocate fee: player's native click pays the engine cost; GS
  snap-back rebuild also bills the company (fee knob noted for tuning).

## Open items

- Real scaffolded-HQ art (placeholder reuses the tower) — deferred to
  the Stage 1.7+ art pass; logged in `design/art_notes.md`.
- Stage 2 multi-company gaps: facility cost + territory own-claim still
  key off `human_company`; enemy-territory loss check stubbed (2.4).

---

## Stage 1.6 COMPLETE (2026-05-27) — verified in live Windows game

Player demonstrated relocation end-to-end in the real game. All bugs
found + fixed this session:

1. **`human_company` never set in SP** — GS missed `ET_COMPANY_NEW`
   (company created before GS drains events). Fix: `ScanForCompanies`
   registers all companies every loop tick. Killed facility charge, HQ
   poll, territory check until fixed.
2. **Relocation signs invalid** — a company-mode `GSSign.BuildSign` run
   in the same tick after `BuildObject` silently no-ops. Fix: build
   signs as DEITY + SCC colour prefix (`_ColourSCC`).
3. **`[TEST]` industries spawning** — `prob_in_game:1` let the engine
   random-spawn cheat plants. Fix: `prob_in_game:0` on all four.
4. **Facility fund window showed £0** — NewGRF has no per-company cost
   callback; GS charged after the dialog. Fix: `fund_cost_multiplier:171`
   (engine shows/charges ~£500,976) + GS refunds the building cost on
   the first of each type and trues-up #2 to exactly £500,000.
5. **Corner placement collapsed at margin=0** — literal corner tiles
   (0,0) are MP_VOID so `GetTileX` returned -1; every anchor collapsed
   to one tile via coordinate-wrap. Fix: `CornerAnchors` clamps to the
   valid rim [1..size-2]; `NearestLand`/`BuildIndustryNear` bounds-check
   before `GetTileIndex`.
6. **THE big one — stale GRF on Windows.** `deploy-and-launch.ps1` read
   GRF from `mod\build\*.grf` (CMake output, sync-excluded, empty) so
   Windows never got an updated `.grf` — it ran an ancient GRF with no
   HQ Construction Site object, so `FindHQConstructionType()=-1` and the
   poll silently no-op'd forever. Root of "HQ relocates instantly, no
   signs, nothing in debug". Fix: repoint script GRF source to
   `mod\newgrf`; commit the compiled `.grf` to the repo so it rides the
   Mac->NAS->Windows sync.

### Multi-company generalisation
HQ relocation poll now loops ALL companies (`PollHQRelocationFor`,
per-company `company_founding`/`hq_current_tile`/`hq_relocation`,
`AbandonRelocation` on bankruptcy). MP-ready. Facility cost + territory
own-claim still single-company (Stage 2).

### Test-fidelity improvement
`Start()` loop body factored into `MainGS::Tick()` so scenarios drive
the EXACT live loop, not hand-called methods. New regression scenarios:
`s1.6_hq_via_tick`, `s1.6_corner_anchors`, `s1.6_hq_territory_rule`,
`s1.6_hq_multicompany`. Test harness gained `OTTD_MAP` + `@requires-
company:N`.

### Final suite (all green, VM)
hq_via_tick 9/9 · corner_anchors 4/4 · hq_relocation 15/15 ·
hq_territory_rule 9/9 · hq_multicompany 9/9 · facility_cost 11/11 ·
placement_coverage 5/5 · human_company_scan 3/3

### Deployment lesson (permanent)
The compiled `warworks.grf` is a binary — Windows cannot nmlc-rebuild
it. It must be built on the VM, pulled into repo `mod/newgrf/`, and
committed so the sync ships it. Source `.nut` self-syncs as text.
