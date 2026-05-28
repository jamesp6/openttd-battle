# Stage 1.7 — implementation notes

Geometry, readouts + economy fix. GS-side + small NML; no art.
Backlog #67, #75, #73, #77.

---

## Phase 1 — Centre radius on the tower (#67)

**Approach chosen: (a) pure-GS centre offset.** No NML layout change.
The tower sprite stays where it is; the GS now computes the claim
square's centre as `anchor + (floor(w/2), floor(h/2))` from the
footprint dimensions, so the claimed territory is centred on the
visible tower instead of sitting one tile NW.

Why (a) over (b) (moving the tower sprite to the anchor in NML):
option (b) would look wrong on the future 5×5 Outpost, and (a) is
footprint-size general — when the 5×5 lands, only the two config
values change.

Changes:
- `mod/gs/config.nut`: added `outpost_footprint_w` / `outpost_footprint_h`
  (both 3 for the Stage 1 Medium Outpost). The 5×5 just needs these
  bumped to 5/5 — no code change.
- `mod/gs/main.nut` `GatherOutposts`: compute `claim_centre =
  anchor + (fw/2, fh/2)` (integer division → (1,1) for 3×3). Added a
  `claim_centre` field to the per-Outpost dict alongside the existing
  `centre` (= NW anchor).
- The altitude read (`GSTile.GetCornerHeight`) now reads `claim_centre`,
  so altitude reflects the tower tile, not the offset anchor.
- `BuildClaimMatrix` and the inventory log now read `op.claim_centre`.
- The label sign still uses `centre` (NW anchor) deliberately —
  `OutpostLabelTile` keeps the sign floating directly above the tower
  in screen space (unchanged).

## Phase 2 — Territory % in Goals window (#75)

The single-company territory goal already existed
(`UpdateTerritoryGoal` / `CheckVictory`). Generalised it to a
per-company loop for Stage 2 reuse:
- New persistent member `territory_goals` (company_id -> GSGoal id),
  saved/loaded. Legacy `territory_goal` kept + kept in sync for the
  human company, and seeded from it on load of pre-#75 saves (so we
  don't create a duplicate goal).
- `CheckVictory` builds a `shares` array of `{ company, pct }` rows
  (one row at 1.7 = the human company) and passes it to
  `UpdateTerritoryGoal`, which creates/updates one Goals-window row
  per company. No extra map scan — reuses the monthly claim matrix.
- Added `CompanyColour(company)` helper for labelling opponent rows
  ("<Colour> territory") in Stage 2; the human row reads
  "Territory owned".

## Phase 3 — Gold as Munitions Works input (#73)

**Already implemented in the NewGRF before Stage 1.7 began.** This
fork is temperate-only; "Gold" is the vanilla Valuables cargo (label
`VALU`) relabelled to display as "Gold" (see the `gold` cargo item).
`VALU` is already:
- accepted in `produce_munitions` and converted at ×2 (Goods tier),
- in the Munitions Works tile + industry `cargo_types`,
- shown in the industry window via `STR_MUNI_MORE_TEXT` →
  "Goods, Gold: x2".

So #73 required no code change. Confirmed + documented; updated
`concept.md` §11 Munitions Works table to list Gold at the Goods tier
and flagged `concept.compressed.md` for re-derive.

> If the mod ever ships an arctic/tropic climate, the *separate* base
> cargo with label `GOLD` (arctic) / `DIAM` (tropic) would need adding
> to the cargo table + accept lists. Out of scope while temperate-only.

## Phase 4 — Barracks true Materiel consumption (#77)

Reimplemented the Barracks Materiel reserve via a persistent NewGRF
register (`STORE_PERM`/`LOAD_PERM` slot **0x10**) instead of the
engine's accepted-cargo waiting buffer. This is what lets the callback
both *retain* unspent Materiel across deliveries AND *deplete* it 1:1
per Troop — the engine's matched-drain on the waiting buffer could not
do both (it discarded the un-matched remainder, so the reserve never
built up; that was the pre-1.7 limitation).

Mechanism (`warworks.nml`):
- `produce_cargo_arrival` now chains through a new switch
  `sw_barracks_arrival` (defined *after* `produce_barracks` for NML's
  forward-reference rule), which runs before the produce drain:
  - reserve := min(reserve + incoming MATE, 1000)  (cap; excess wasted)
  - troops  := min(reserve, incoming Civilians)     (TEMP 0x51)
  - reserve := reserve - troops  → STORE_PERM 0x10
- `produce_barracks` drains ALL incoming MATE + PASS (reserve now lives
  in PERM) and emits `TRPS = LOAD_TEMP(0x51)`.
- `sw_barracks_more_text` now reads `LOAD_PERM(0x10)` for the
  "Materiel in store" line (the waiting buffer is always 0 now).

Concept §11 Barracks IMPLEMENTATION STATUS updated to "fully
implemented".

### Test rig change (`testing/scenarios/s1.5_barracks.nut`)

The reserve is no longer GS-observable (`GetStockpiledCargo(barracks,
MATE)` reads ~0 since the buffer is drained every arrival). Rewrote the
test to be behavioural:
- Flipped `[TEST] Supply Source` to **Civilian-heavy** (5 MATE : 255
  PASS) so Materiel is the binding constraint.
- Accumulate per calendar month: cumulative Troops produced and
  cumulative Materiel delivered.
- Assert `cumulative Troops <= cumulative Materiel delivered` — the
  per-Troop consumption invariant. The pre-#77 model (reserve not
  charged per Troop) would let Troops climb toward the Civilian rate
  and violate this.
- Dropped the old `materiel_reserve_accumulates` / `reserve_capped_at_1000`
  assertions: both read the waiting buffer, which no longer holds the
  reserve. The 1000 cap is still enforced in-GRF (`min(..., 1000)`) but
  is no longer GS-observable — covered by code, not the scripted test.

---

## Validation (remote scripted tests, openttd-test VM, 2026-05-28)

- `nmlc` compiles `warworks.nml` clean on both Mac and VM (only
  pre-existing "returns a constant" optimiser warnings).
- Built the fork binary + `warworks.grf` on the VM (incremental,
  ccache) and ran `scripts/ottd-test` (full suite):
  - **`s1.5_barracks` PASS 13/13** — directly proves #77. The
    rewritten behavioural test (Civilian-heavy supply) confirms Troops
    are produced, Materiel is delivered, and `cumulative Troops <=
    cumulative Materiel delivered` (the per-Troop consumption
    invariant the pre-#77 model violated).
  - **All `s1.4` and `s1.6_*` scenarios PASS** — these exercise
    `GatherOutposts`, the claim matrix, territory and HQ paths I
    modified for #67/#75, so no regression from the `claim_centre`
    field or the `territory_goals` table.
  - `smoke`, `s1.3`, `s1.5_conversion_coal`, `s1.5_placement*`,
    `s1.5_no_mapgen` all PASS.
  - **`s1.5` FAIL (pre-existing, NOT caused by Stage 1.7).** It
    asserts `Config.starter_corner_margin == 24` and the deterministic
    corner-anchor geometry — the Stage 1.9 deterministic-corner-
    founding feature (#80). `starter_corner_margin` is still `0`, so
    `CornerAnchors` clamps to the playable corner (1,1) → the test's
    `got=1 want=0` / `got=0 want=24`. `s1.5.nut` was last changed in
    the Stage 1.5 commit; this commit did not touch it. Deferred to
    Stage 1.9 per the 1.7 task file.

Caveat: Squirrel syntax gotcha hit during validation — `local function
name(){}` is rejected by OpenTTD's Squirrel ("expected IDENTIFIER");
use `local name = function(){}`. Fixed in `s1.5_barracks.nut`.

## Playtest (manual — 2026-05-29, all PASS)

All four feature items verified visually on the running Mac client:
- [#67] Radius square centred on the visible watch tower.
- [#75] Goals-window territory % updates monthly, tracks border changes.
- [#73] Gold → Materiel at ×2; Gold visible in Munitions Works window
  Goods tier. (No code change — the NewGRF already accepted VALU at ×2;
  Stage 1.7 confirmed + documented.)
- [#77] Barracks consumes Materiel per Troop; the reserve climbs, caps
  at 1000, drops as Troops are produced. Troops stop when Materiel is
  cut while Civilians keep flowing.

### Follow-up fixes surfaced during manual playtest

Bundled into Stage 1.7 (commits after the original code-complete commit
`6b98768471`):

- **Barracks "0 passengers waiting" → "0 civilians waiting".** The civ
  cargo was missing `units_of_cargo` + `items_of_cargo` properties, so
  the engine fell back to the base-set passengers string. Added
  `STR_CARGO_UNITS_CIV` + `STR_CARGO_ITEMS_CIV` and wired the props.
  (Commit `a693e3f34b`.)
- **Barracks "0 tons of materiel" → live reserve.** Moved the reserve
  out of `STORE_PERM 0x10` and back into the engine's accepted-cargo
  waiting buffer. The pre-1.7 attempt failed on evaluation order, not
  engine semantics — snapshotting `incoming_cargo_waiting` into TEMPs
  in `sw_barracks_arrival` before the `produce` drain lets the buffer
  carry the reserve AND deplete 1:1 per Troop. The engine's auto
  "X tons of materiel" line now reads the live reserve, matching the
  custom `STR_BARRACKS_MORE_TEXT` line. `s1.5_barracks` PASS 13/13
  preserved through the rewrite. (Commit `a693e3f34b`.)
- **Munitions Works: just cargo names on accepted-input lines.** OpenTTD
  defaults the first three input slots to
  `CargoSuffixDisplay::Amount` ("X units of <cargo> waiting"), slots
  4+ to `None` (bare name). With nine inputs the mixed format looked
  broken. Added the per-industry `cargo_subtype_display` callback
  (CBID 0x37) returning `0x401` → `CargoSuffixDisplay::None` for every
  slot. (Commit `4a3d395c51`.)
- **Same callback reused for the Barracks** (commit `c397d16d7c`) so
  "Materiel" and "Civilians" also render as bare names.
- **Facility cost: no GS true-up.** Removed the £976 refund the GS
  applied to bring `(750000 × 171) >> 8 = £500,976` down to a round
  `£500,000` design value. Player now pays the engine's exact charge.
  First-of-each-type-free behaviour preserved. `Config.facility_build_cost`
  retired. (Commit `5f98a929c0`.)
- **Cargo-string padding stripped.** With the suffix-suppress callback
  in place, the `{SILVER}{NBSP}×40` padding on `STR_CARGO_UNITS_MATE`,
  `STR_CARGO_ITEMS_MATE`, `STR_CARGO_UNITS_TRPS`, `STR_CARGO_ITEMS_TRPS`
  was unused (and was leaking into the vehicle viewport cargo
  display). Trimmed to the bare unit format. (Commit `c695806bac`.)
- **[TEST] Supply Source removed** (commit `5dd1ca93f4`); dependent
  `s1.5_barracks.nut` removed with it.
- **[TEST] All Supplies plant added** (commit `d47c7f6142`) — single
  pink tower, fundable, produces 255/cycle of all nine Munitions Works
  inputs plus Civilians. Uses `IND_FLAG_LONG_CARGO_TYPE_LISTS` to lift
  the legacy 2-output cap and reuses `sw_no_cargo_suffix` so its
  Produces lines stay bare.
- **[TEST] Coal Source removed** with its scenario (commit `c695806bac`)
  — superseded by [TEST] All Supplies.

### Infrastructure shake-out

- **Sync script (`~/scripts/sync-openttd-battle`) extended** to also
  push Mac → VM (`/opt/openttd/src/`) with remote `nmlc warworks.grf`,
  AND Mac → local `~/Documents/OpenTTD/{newgrf,game}/` with local
  `nmlc` + GS tar build. Three-leg deploy, all best-effort. Excludes
  `/build/`, `/.git/`, `/.claude/`, `/.refs/`. Cold sync 154s → 6s
  after excludes.
- **Sync bug fixed:** initial VM leg used `--filter='P /build/'` which
  only protects from `--delete` — it still let the Mac's Mach-O binary
  clobber the VM's ELF binary. Swapped to `--exclude '/build/'`.
- **`mod/build/warworks.grf` deletion:** the gitignored stale artifact
  (May 24, pre-HQ-object) was being preferred by `scripts/ottd-test`
  over the fresh `mod/newgrf/warworks.grf`, causing every
  `s1.6_hq_*` scenario to fail HQ object resolution. Deleted; runner
  now uses the fresh GRF.

## Final scripted-suite status (2026-05-29)

Full `scripts/ottd-test` run on VM (`/opt/openttd/src/build/openttd`):
- **All scenarios PASS** except:
  - `s1.5` FAIL — pre-existing, Stage 1.9 #80
    (`starter_corner_margin = 0` vs test wants 24). Not touched by
    Stage 1.7.
  - `s1.1` occasional flake in the full-suite ordering (3/3 PASS on
    standalone rerun).

## Stage 1.7 complete

Tagged `stage-1.7-prototype`. Backlog #67 / #75 / #73 / #77 closed.
Art pass deferred to Stage 1.8; deterministic-corner-founding to
Stage 1.9.
