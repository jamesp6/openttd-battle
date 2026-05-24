# Stage 1.8 — Art + content pass (graphics topics batched)

> All sprite / art work bundled into one stage so it lands in a
> single art context. Fix the hut-sprite correctness bug first, then
> repaint, then the bespoke border marker, cargo wagon visuals, and
> optional ISR-style Outpost art.
>
> Mechanics are frozen by Stage 1.7 — this stage changes how things
> look, not what they do (the one exception is the #66 bug fix, which
> is visual correctness, not a rule change).
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/art_notes.md` — border-marker + hut sprite direction
> - `design/references.md` — ISR, Military Items, FIRS sprite sources
> - `design/stage1.7_notes.md`
> - Backlog #66, #60, #59, #61, #62
>
> **Stage 1.8 scope (priority order):**
> - #66 — fix: one hut perimeter tile shows wrong sprite when stocked
>   (NML state-switch bug; do FIRST so the repaint builds on a
>   correct switch chain)
> - #60 — hut sprite revisit (alignment, theme, random-pick set)
> - #59 — bespoke border-marker sprite + NewGRF object (replace the
>   dot-sign placeholder)
> - #61 — MATE (Materiel) cargo wagon visuals (flatbed + crates)
> - #62 — ISR-style Outpost sprites (low priority / optional)
>
> Single company. No enemy.

---

## Phase 0 — Prerequisites

- [ ] Stage 1.7 complete and tagged (`stage-1.7-prototype`).
- [ ] `build_sprites.py` pipeline working (the hut/perimeter sprite
      generator). Confirm it still compiles `warworks.grf` clean.

## Phase 1 — Fix hut wrong-sprite bug (#66)

Do this before any repaint — the repaint should sit on a correct
switch chain.

- [ ] Reproduce: stock an Outpost full, eyeball all 8 perimeter
      tiles, note which physical tile + which random rotation shows
      the wrong (empty / door-open) variant while siblings render
      the stocked variant.
- [ ] Suspect (per backlog #66): the Phase-3 outside-in depletion
      switch chain in `warworks.nml`
      (`sw_compute_perimeter_index` / `sw_compute_tile_rank` /
      `sw_hut_state`). Two leading hypotheses:
      - the centre-skip perimeter-index mapping (`y*3+x` with the
        `-1` for index >4) collides for one hut position;
      - temp register `0x43` not surviving the SELF→PARENT scope hop
        into `sw_hut_state` for that tile.
- [ ] Fix the switch chain. Verify all 8 perimeter tiles render the
      correct full/empty variant at every stockpile state.

## Phase 2 — Hut sprite revisit (#60)

- [ ] Address the outstanding issues from backlog #60:
      - open-door overpaint area doesn't align with the closed-door
        panel — clean pass;
      - the hut reads as permanent, contradicting the "temporary
        supplies" theme;
      - decide whether the hut stays in the random-pick alongside
        crates + pallets, or is replaced with a third
        temporary-looking sprite.
- [ ] Regenerate variants via `build_sprites.py`. Keep the
      full/empty (door closed/open) state mapping the #66 fix
      depends on.
- [ ] Update `design/art_notes.md` with the final hut decision.

## Phase 3 — Bespoke border-marker sprite + NewGRF object (#59)

Stage 1.1 Phase 4 was deferred; the border still uses dot-signs.
Replace with a real object.

- [ ] Author a `BorderPost` sprite per `art_notes.md` (concrete-wall
      fragment with CC1 banner; company-colour via 2CC).
- [ ] Define a `FEAT_OBJECTS` item in `warworks.nml` for `BorderPost`.
- [ ] Refactor the GS perimeter placer to use `GSObject.BuildObject`
      in place of `GSSign.BuildSign` for border tiles. Keep the
      perimeter algorithm (every in-territory tile with ≥1
      out-of-territory neighbour; skip tiles with player infra).
- [ ] Each monthly tick: recompute perimeter, remove stale markers,
      place new ones as the border moves.
- [ ] Test: border reads as a real frontier in company colour, not
      a row of dots; markers track the border as Outposts are built
      / starved.

## Phase 4 — MATE cargo wagon visuals (#61)

- [ ] Stage 1.2 ships MATE (Materiel) with `CC_PIECE_GOODS +
      CC_COVERED`, so it rides Goods Vans (boxcars). Drop
      `CC_COVERED` (and/or add a custom NewGRF wagon set) so MATE
      rides flatbeds with visible wooden crates.
- [ ] **Before flipping class bits:** test that existing wagon sets
      still refit to MATE. A class change can strand the cargo if no
      vehicle refits to the new class — verify against the default
      OpenGFX fleet.
- [ ] Test: build a MATE train, confirm it loads onto flatbeds with
      visible crate sprites and still moves cargo correctly.

## Phase 5 — ISR-style Outpost sprites (#62, optional / low)

Lowest priority; optional within 1.8. Pure art direction, no
mechanic dependency (ISR tiles don't advertise cargo acceptance —
verified, so this is cosmetic only).

- [ ] Review ISR (Industrial Stations Renewed) sprites. Decide:
      (a) bundle ISR as a soft dependency, (b) commission new
      sprites in a similar style, or (c) extract/license specific
      tiles.
- [ ] If pursued, repaint the Outpost tower + footprint in the ISR
      style. If deferred, leave a note in `art_notes.md` and close
      the phase as "deferred."

## Phase 6 — Playtest the visual feel

- [ ] Solo sandbox covering all art changes:
  - Hut perimeter tiles all render correctly at every stockpile
    state (#66 fix holds).
  - Hut sprite reads as intended (temporary vs permanent decision).
  - Border reads as a real company-coloured frontier (#59).
  - MATE rides flatbeds with crates and still transports (#61).
  - Outpost art (ISR or original) reads clearly at all zooms.
- [ ] Write findings to `design/stage1.8_notes.md`.

## Phase 7 — Hand-off prep

- [ ] Tag the build (`stage-1.8-prototype`).
- [ ] Mark backlog #66, #60, #59, #61 complete (#62 complete or
      explicitly deferred) with notes.
- [ ] This is the single-player visual-polish gate. After 1.8 the
      prototype should both play and look like a coherent game
      before Stage 2 multiplayer work.

---

## Reference index

| Doc / file | Why |
|---|---|
| `design/art_notes.md` | Border-marker + hut sprite direction |
| `design/references.md` | ISR, Military Items, FIRS sprite sources |
| `mod/newgrf/warworks.nml` | Hut switch chain, `FEAT_OBJECTS`, cargo class bits |
| `build_sprites.py` | Sprite generation pipeline |
| `mod/gs/main.nut` | Perimeter placer (sign → object refactor) |
| `src/script/api/script_object.hpp` | `GSObject.BuildObject` |
| Backlog #66, #60, #59, #61, #62 | Source items |

## Out of scope for Stage 1.8

- All mechanics changes (frozen at Stage 1.7)
- Euclidean-circle radius (#69) — deferred, separate later stage
- Engine-string edits e.g. strip 'Requires:'/'waiting' (#74) —
  needs the C++ fork (Tier D), out of mod-only scope
- Anything multiplayer / enemy (Stage 2.x)
