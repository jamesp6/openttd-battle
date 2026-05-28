# Stage 1.8 — Art pass (AuzObjects buildings + bespoke wagons)

> All sprite / art work bundled into one stage so it lands in a
> single art context. **Reframed 2026-05-28** around mixed sources:
> - **AuzObjects** (GarryG, BaNaNaS) — Outpost tower, hut, Barracks,
>   fences for border markers (backlog #81).
> - **FIRS Body Plant** — Munitions Works (replaces the 2×2 crate
>   placeholder per #76).
> - **Wagons / trucks** — research candidate sets (Military Items,
>   2cc, etc.) before committing to bespoke; AuzObjects has no
>   vehicles.
>
> Bug #66 (one hut perimeter tile shows wrong sprite when stocked)
> is **dropped** from this stage — the hut sprite is replaced
> wholesale by the Auz hut, so the buggy procedural switch chain
> goes away with it. Backlog #62 (ISR-style Outpost art) is
> **superseded** by the Auz tower swap.
>
> Mechanics are frozen by Stage 1.7. This stage changes how things
> look, not what they do.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/art_notes.md` — current procedural sprite direction
>   (becomes the fallback if Auz reuse is blocked)
> - `design/references.md` — AuzObjects, Military Items, FIRS,
>   ISR sprite sources
> - `design/stage1.7_notes.md`
> - Backlog #81 (Auz switch — primary), #60 (hut), #76 (Munitions
>   Works), #59 (border), #61 (MATE wagon), #78 (Troops/Civilians
>   wagons)
>
> **Stage 1.8 scope — mixed sources:**
> - Confirm AuzMilitaryObjects + FIRS license per-package, import
>   sprites, attribute authors (#81)
> - Outpost tower → AuzObjects tower (supersedes #62)
> - Outpost hut → AuzObjects hut (closes #60; makes #66 moot)
> - Munitions Works → FIRS Body Plant sprite (#76)
> - Barracks → AuzObjects barracks / tents
> - Border markers → AuzObjects fence + `FEAT_OBJECTS` (#59)
> - MATE wagon (#61) + Troops/Civilians wagons (#78) — **research
>   candidate vehicle sets first**, then decide reuse vs bespoke
>
> Single company. No enemy.
>
> **Fallback rule:** if the license check refuses bundling for any
> specific Auz sprite, fall back to the bespoke procedural plan for
> THAT item only (the older 1.8 art_notes.md direction). Other items
> proceed on Auz.

---

## Phase 0 — Prerequisites + license gate

- [ ] Stage 1.7 complete and tagged (`stage-1.7-prototype`).
- [ ] `build_sprites.py` pipeline working (still needed for wagons
      and any per-item bespoke fallbacks).
- [ ] **License gate (hard):** in OpenTTD's in-game content
      downloader, find AuzMilitaryObjects (GarryG) and read the
      license field on the package itself. GarryG's default is
      GPLv2 ("unless stated otherwise" — per his Auz Project
      Releases thread, tt-forums t=84725), but the specific package
      field is authoritative.
      - If **GPLv2 or compatible**: proceed with extract + bundle.
        Distributed `warworks.grf` must stay GPLv2-compatible
        (already true), credit GarryG in the GRF strings + README,
        ship source/credits.
      - If **stricter / permission-on-request**: contact GarryG OR
        switch the blocked items to the bespoke fallback (see
        `art_notes.md`) and continue with the rest.
- [ ] Download AuzMilitaryObjects via the content downloader to
      inspect its sprites + identify the specific tiles that map
      to Outpost tower, hut, Munitions Works, Barracks, fence.
      Note sprite IDs / file references for the Phase 1 import.

## Phase 1 — Import AuzObjects sprites into warworks.grf

- [ ] Extract the specific sprites identified in Phase 0 from
      AuzMilitaryObjects.
- [ ] Add them as new spritesets in `warworks.nml`. Keep file
      naming clear (e.g. `auz_tower_*.png`, `auz_hut_*.png`,
      `auz_mw_*.png`, `auz_barracks_*.png`, `auz_fence_*.png`) so
      provenance is obvious in the repo.
- [ ] Add a `LICENSES` / credits file to `mod/newgrf/` recording
      "AuzMilitaryObjects sprites by GarryG, GPLv2" + the source
      URL. Reference it from `warworks.grf` description / README.
- [ ] Compile `warworks.grf` clean; smoke-load in-game (sprites
      should appear via test fixtures, no rendering errors).

## Phase 2 — Outpost tower swap

- [ ] Replace the current tower sprite in the Outpost layout with
      the Auz tower sprite.
- [ ] Verify on flat ground + on each sloped/altitude variant the
      Outpost can sit on (Stage 1.3 flat-3×3 slope check keeps the
      footprint flat, so slope variants are bounded).
- [ ] Confirm 2CC tinting still works (the Auz sprite must
      preserve the company-colour overlay; check whether GarryG's
      sprite is 2CC-ready or needs a recolour-pass).
- [ ] Test: build an Outpost, confirm tower reads cleanly at all
      zoom levels.

## Phase 3 — Outpost hut swap (closes #60; makes #66 moot)

- [ ] Replace the procedural Nissen-hut sprite set with the Auz
      hut sprite.
- [ ] **Decision (record in `art_notes.md`):** does the Auz hut
      keep the stockpile-state full/empty variant cue, or is it a
      single sprite?
      - If single sprite → drop the stockpile-state switch chain
        for huts entirely (it caused #66; gone with no further
        work).
      - If Auz ships full/empty variants → wire them to the
        existing stockpile state. The switch chain stays, but on
        clean Auz sprites — the procedural-overpaint alignment
        problem from #60 disappears.
- [ ] Test: build + stock + drain an Outpost, confirm hut sprites
      render correctly at all stockpile states. The #66 reproducer
      (one perimeter tile shows wrong variant when stocked) must
      not recur with the new sprites.

## Phase 4 — Munitions Works swap — FIRS Body Plant (#76)

- [ ] Source: **FIRS Body Plant** sprite (FIRS is GPLv2 — bundle
      + attribute the FIRS team in `LICENSES` / credits, same
      pattern as the Auz attribution in Phase 1).
- [ ] Locate the Body Plant industry-tile sprites in the FIRS
      source tree (openttdcoop / GitHub — see `references.md`).
      Note the footprint shape Body Plant uses in FIRS so the
      Munitions Works tile layout can match.
- [ ] Extract the Body Plant tile sprites; add as a new spriteset
      in `warworks.nml` (naming: `firs_bodyplant_*.png`).
- [ ] Replace the 2×2 crate-pile placeholder. If the Body Plant
      footprint differs from 2×2, adjust the `muniworks_tile`
      layout to match.
- [ ] Preserve the 8-cargo acceptance + `muniworks_tile` machinery
      (`mod/newgrf/warworks.nml`). Only the visual swaps.
- [ ] Test: build a Munitions Works, route raw cargoes in, confirm
      it still produces Materiel correctly and reads visually as
      a body plant / industrial factory.

## Phase 5 — Barracks swap

- [ ] Replace the current Stage-1.5 hut-composite Barracks layout
      (3×4: hut row / parade / hut row) with an AuzObjects
      barracks / tent composition.
- [ ] If the Auz set has a single barracks sprite that fits the
      footprint: use it directly. If it ships tents + huts +
      parade-ground tiles separately: assemble a composition close
      to the original hut-composite shape, using Auz pieces.
- [ ] Preserve `MATE + PASS → TRPS` production rules (Stage 1.5
      Phase 3) untouched. Visual only.
- [ ] Test: build a Barracks, confirm it reads as a barracks +
      still produces Troops correctly.

## Phase 6 — Border marker swap (#59)

- [ ] Replace the GS dot-sign placeholder with a `FEAT_OBJECTS`
      item in `warworks.nml` using the Auz fence sprite.
- [ ] 2CC-tint the fence in owning company colour (verify Auz
      fence is 2CC-ready; if not, add a recolour pass).
- [ ] Refactor the GS perimeter placer (`mod/gs/main.nut`) to use
      `GSObject.BuildObject` in place of `GSSign.BuildSign` for
      border tiles. Keep the perimeter algorithm: every
      in-territory tile with ≥1 out-of-territory neighbour, skip
      tiles with player infra (rail / road / station / depot).
- [ ] Each monthly tick: recompute perimeter, remove stale
      markers, place new ones as the border moves. Same cadence
      as the dot-sign placer.
- [ ] Test: border reads as a real company-coloured fence line,
      tracks the border as Outposts are built / starved.

## Phase 7 — Wagon / truck research (#61, #78)

AuzObjects ships no vehicles. Before committing to bespoke
authoring, survey candidate NewGRF vehicle sets for reusable
military / cargo wagons + trucks.

- [ ] Survey candidates (open: license, art quality, era 1980,
      cargo refit):
      - **Military Items** (adpro, GitHub, GPLv2) — military
        aircraft + 2CC liveries; check whether it includes rail
        wagons / road military trucks usable for MATE / Troops /
        Civilians.
      - **2cc Trainset** — broad rail set, 2CC liveries.
      - **JP+Set / NARS / other vehicle sets** referenced from
        `references.md` — scan for crate-flatbed wagons + troop
        transports.
      - BaNaNaS keyword search ("military", "troop", "flatbed
        crate") for anything else.
- [ ] For each candidate: note (a) license + reuse terms,
      (b) sprite coverage (rail wagon? road truck? both?),
      (c) cargo class refit defaults, (d) art style match with
      Auz buildings + FIRS Body Plant.
- [ ] Decision matrix outcome (record in `design/stage1.8_notes.md`):
      one of —
      - **Reuse set X** as a soft dependency (load alongside
        `warworks.grf`),
      - **Extract specific wagons** from set X into
        `warworks.grf` (GPL-derivative, attribute), or
      - **Bespoke** via `build_sprites.py` — fallback if no set
        matches.

## Phase 8 — MATE + Troops + Civilians wagon implementation

Per Phase 7 decision. The implementation differs by route chosen.

**If reuse / extract (a sprite source exists):**
- [ ] Import or soft-depend on the chosen set; attribute in
      `LICENSES`.
- [ ] Adjust MATE / Troops / Civilians cargo class bits in
      `warworks.nml` so the chosen wagons refit correctly. For
      MATE: Stage 1.2 ships `CC_PIECE_GOODS + CC_COVERED` — likely
      drop `CC_COVERED` for the flatbed look.
- [ ] **Verify refit before flipping any class bit** — a class
      change can strand cargo if no vehicle refits to the new
      class. Test against the default OpenGFX fleet AND the
      reused set.

**If bespoke (no candidate fits):**
- [ ] Author MATE flatbed-with-crates, Troops transport,
      Civilians transport via `build_sprites.py`. One sprite
      pipeline pass for all three.

- [ ] Test (either route): build a MATE train, a Troops train,
      and a Civilians train. Confirm each loads with the correct
      visual + still transports cargo correctly.

## Phase 9 — Playtest the visual feel

- [ ] Solo sandbox covering all art changes:
  - Outpost tower + hut read cleanly at all zooms + stockpile
    states. No #66-style wrong-sprite glitches.
  - Munitions Works reads as a munitions factory, not a crate
    pile.
  - Barracks reads as a barracks composition.
  - Border reads as a real company-coloured fence frontier.
  - MATE trains use flatbed + crate visuals; Troops + Civilians
    trains use their purpose-built wagons.
- [ ] Write findings to `design/stage1.8_notes.md`.

## Phase 10 — Hand-off prep

- [ ] Tag the build (`stage-1.8-prototype`).
- [ ] Mark backlog complete with notes:
      - #81 Auz switch (primary direction landed)
      - #60 hut sprite (Auz swap)
      - #76 Munitions Works graphics
      - #59 border markers
      - #61 MATE wagon visuals
      - #78 Troops / Civilians wagons
      - #66 hut wrong-sprite bug — close as **MOOT** (procedural
        switch chain replaced)
      - #62 ISR Outpost sprites — close as **SUPERSEDED** by Auz
- [ ] This is the single-player visual-polish gate. After 1.8 the
      prototype should both play and look like a coherent game
      before Stage 2 multiplayer work.

---

## Reference index

| Doc / file | Why |
|---|---|
| `design/art_notes.md` | Bespoke fallback direction; wagon authoring notes |
| `design/references.md` | AuzObjects, Military Items, FIRS, ISR sprite sources |
| Backlog #81 | License finding + Auz switch decision |
| Backlog #60, #76, #59, #61, #78 | Per-item source items |
| `mod/newgrf/warworks.nml` | Spritesets, `FEAT_OBJECTS`, industry tile layouts |
| `build_sprites.py` | Wagon sprite generation pipeline |
| `mod/gs/main.nut` | Perimeter placer (sign → object refactor) |
| `src/script/api/script_object.hpp` | `GSObject.BuildObject` |
| AuzMilitaryObjects (BaNaNaS, GarryG) | Source for tower, hut, Barracks, border fences |
| FIRS (openttdcoop / GitHub) | Source for Munitions Works (Body Plant sprite) |
| [Auz Project Releases — TT-Forums](https://www.tt-forums.net/viewtopic.php?t=84725) | Auz license statement (GPLv2 default) |
| [FIRS docs](https://bundles.openttdcoop.org/firs/releases/LATEST/docs/html/code_reference.html) | FIRS source reference (Body Plant sprite location) |
| [Military Items — GitHub (adpro)](https://github.com/adpro/openttd-military-grf) | Wagon-research candidate |

## Out of scope for Stage 1.8

- All mechanics changes (frozen at Stage 1.7)
- Worldgen + supply reliability — #79 raw-output pinning, #80
  deterministic corner founding (Stage 1.9)
- Euclidean-circle radius (#69) — deferred, separate later stage
- Engine-string edits e.g. strip 'Requires:'/'waiting' (#74) —
  needs the C++ fork (Tier D), out of mod-only scope
- Anything multiplayer / enemy (Stage 2.x)
