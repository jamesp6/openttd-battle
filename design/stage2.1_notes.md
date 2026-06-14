# Stage 2.1 — implementation notes

Live notes for the cross-company demolition spike. Updated as each
phase lands.

---

## Phase 0 — prerequisites (2026-06-14, DONE)

- `scripts/ottd-test` patched to honour three new scenario-header
  annotations: `@seed:N`, `@map:N`, `@requires-spike-builder`. Existing
  scenarios use none of them, so defaults are preserved.
- `~/scripts/sync-openttd-battle` extended to tar `testing/spike_gs/`
  → `mod/build/warworks_spike_gs.tar`; deploy that tar to
  `~/Documents/OpenTTD/game/`; rsync `testing/scenarios/_runner/idle-ai/`
  → `~/Documents/OpenTTD/ai/idle-ai/`; mirror `testing/saves/*.sav`
  → `~/Documents/OpenTTD/save/`. (Sync script lives outside the repo.)

Commit: `a662d5f18b Stage 2.1 Phase 0: ottd-test per-scenario
seed/map/builder overrides`.

---

## Phase 1 — fixture (2026-06-14, DONE)

### Files

- `testing/spike_gs/info.nut` — `SpikeGS` standalone-loadable GS package.
- `testing/spike_gs/main.nut` — `SpikeMain`: waits for first company,
  puppets it, calls `SpikeBuilder.BuildAll()`, idles forever. Used by
  the operator when probing from the GUI debug console.
- `testing/spike_gs/builder.nut` — `SpikeBuilder` library shared by both
  the standalone GS and the scripted-test scenario. Pipeline:
  `_TopUpCash → _ResolveTypes → _BuildSupplier → _BuildOutpost →
  _BuildRail → _BuildTrain → _WireOrders → _StartTrain`.
- `testing/scenarios/s2.1_spike_fixture.nut` — `@long`, asserts that the
  full pipeline greens AND the supplier shipped MATE within ≤30 game
  months (proof of orbit completion).

### Geometry locked

| Element | Tile (x,y) | Notes |
|---|---|---|
| Outpost industry | (32, 34) | 3×3, anchor |
| `[TEST] All Supplies` | (24, 34) | 2×2, 8 W of Outpost |
| Rail row | y=30 | — |
| Station A (load) | (24, 30) | 1 platform, 3 long, NE_SW |
| Station B (unload + no-load) | (32, 30) | 1 platform, 3 long, NE_SW |
| Track gap | x=27..31, y=30 | 5 straight tiles |
| Rail depot | (23, 30), front (24, 30) | west of station A |

Train: 1 engine + 5 MATE-refit wagons. Orders A=`OF_NONE`,
B=`OF_UNLOAD | OF_NO_LOAD`. Single-platform terminus at B forces vanilla
auto-reverse.

### Seed lock

- **Seed 17, map 6 (64×64), temperate, smoothness=0, variety=0.**
  Sweep 1..30 on the openttd-test VM (2026-06-14) — only seed 17 (and
  later 24, 25, 27) reached `train_shape`; seed 17 was the first.

### Amendments to the task-file geometry

1. **HQ dropped from the shared fixture.** The locked "HQ 4 NW of
   Outpost" position (28, 30) collides with the rail row at y=30 — HQ
   is 2×2 and would occupy (28..29, 30..31), blocking track at x=28, 29.
   HQ is not a Phase 1 dependency (the canonical fixture is a
   delivery rig, not a territory anchor — Stage 2.1's spike probes
   demolition, not HQ semantics). Phase 2's HQ-refused probe builds
   an HQ on demand under whichever company it puppets. Task-file
   geometry block updated 2026-06-14.

2. **`GSVehicle.GetNumWagons` counts the loco.** The Phase 1 scenario
   asserts `GetNumWagons(loco) == 6` for a "loco + 5 wagons" train,
   not 5. Verified empirically on seed 17. Worth knowing for any
   2.3 sweep code that counts attached wagons.

### Sweep table (raw, 2026-06-14)

After Phase 0 + HQ-removed builder, seeds 1..30 swept (each ≈3s):

```
seed= 1..15  most fail supplier_built (slope at 24,34) or outpost_built (slope at 32,34)
seed=16,19,20,22       fail rail_built (slope on rail row x=27..31, y=30)
seed=17,24,25,27       reach train_shape — fixture builds cleanly
seed=17                first green; LOCKED
```

The remaining tile-class verdicts (Phase 2+) inherit seed 17.

---

## Phase 2+ — verdict matrix (TODO)

Populated as each probe scenario lands. Format:

```
| tile_class            | demolish_path           | verdict   | notes |
|-----------------------|--------------------------|-----------|-------|
| rail_track            | GSTile.DemolishTile     | ?         |       |
| rail_signal           | GSTile.DemolishTile     | ?         |       |
| ...                                                                |
```

Empty until Phase 2 starts.
