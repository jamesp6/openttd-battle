# Stage 1.7 — Territory geometry + readouts (cheap mechanics/UX wins)

> Post-feature-complete polish. All items are GS-side or small NML —
> **no art dependency**, ship fast. Bundles three backlog items that
> each improve correctness or readability of the single-player loop
> without touching sprites.
>
> Graphics/art work (border-marker sprite, hut repaint, cargo wagon
> visuals, ISR sprites) is deliberately held for Stage 1.8 so all art
> lands in one context. The Euclidean-circle radius change (backlog
> #69) is deferred for later — not in 1.7 or 1.8.
>
> **Read first:**
> - `CLAUDE.md` §13, §14
> - `design/concept.md` §11 — radius formula, Outpost footprint,
>   win-condition (territory %), Munitions Works input table
> - `design/stage1.5_notes.md`, `design/stage1.6_notes.md`
> - Backlog #67, #75, #73
>
> **Stage 1.7 scope:**
> - #67 — centre the territory radius on the watch tower, not the
>   NW anchor tile; solve generally for any footprint size
> - #75 — show each company's territory % in the GS Goals window
> - #73 — add Gold as a Munitions Works input at the Goods ratio (×2)
>
> Single company. No enemy. No art.

---

## Phase 0 — Prerequisites

- [ ] Stage 1.6 complete and tagged (`stage-1.6-prototype`).
- [ ] Confirm current radius centring: `GSIndustry.GetLocation`
      returns the NW anchor tile of the 3×3 (the bug #67 fixes).

## Phase 1 — Centre radius on the tower (#67)

Radius is currently computed from `GSIndustry.GetLocation` = the NW
anchor tile of the 3×3, so the claimed square sits ~1 tile NW of the
visible tower. Centre it on the tower, solved generally so it also
works for the future 5×5 Outpost.

- [ ] In `mod/gs/main.nut` (`GatherOutposts` + `BuildClaimMatrix`),
      compute the claim centre as
      `centre = anchor + (floor(w/2), floor(h/2))` where `w`,`h` are
      the footprint dimensions (3×3 now → anchor + (1,1)). Do not
      hardcode (1,1) — derive from footprint so 5×5 (anchor + (2,2))
      works without a second fix.
- [ ] Revisit the altitude read: it currently uses the north corner
      of the anchor tile. Re-point it to match the chosen centre so
      altitude reflects the tower's tile, not the offset anchor.
- [ ] Decide approach (per backlog #67): (a) pure-GS centre offset
      (no visual change), or (b) move the tower sprite to the anchor
      in the NML layout so visual + centre coincide. Note: (b) risks
      looking wrong on 5×5. Recommend (a) — pure GS, footprint-size
      general. Document the choice in `design/stage1.7_notes.md`.
- [ ] Test: build an Outpost, confirm the claimed square (border
      signs) is now centred on the visible tower, not offset NW.

## Phase 2 — Territory % in Goals window (#75)

Surface win-condition progress (75% map, or most-territory at time
limit) so the player isn't counting tiles by eye.

- [ ] In `mod/gs/main.nut`, after the monthly claim-matrix
      recompute, compute each company's territory share =
      claimed_tiles / total_buildable_tiles, as a percentage.
- [ ] Publish per-company rows in the GS Goals window via `GSGoal`
      (own + opponents visible — single company at 1.7, but write
      the loop to handle N companies for Stage 2 reuse).
- [ ] Update on the monthly territory recompute (no extra scan —
      reuse the matrix already built for border draw).
- [ ] Test: confirm the Goals window shows a live territory % that
      tracks the border as Outposts are built / starved.

## Phase 3 — Gold as Munitions Works input (#73)

Add Gold to the Munitions Works accepted-inputs table as another
path to Materiel, at the Goods tier ratio (×2).

- [ ] In `warworks.nml`, add Gold (`GOLD` — verify exact base-set
      label) to the Munitions Works accepted-cargo list.
- [ ] Map Gold's conversion to `mate_ratio_goods` (default 2) — the
      same parameter the Goods tier uses. No new parameter.
- [ ] Update the Munitions Works industry-window grouping
      (Raw ×1 / Goods ×2 / Steel ×4) so Gold appears in the Goods
      tier line.
- [ ] **Concept sync:** §11 Munitions Works input table must list
      Gold at the Goods tier. Update concept.md §11 + flag the
      compressed doc as needing re-derive.
- [ ] Test: deliver Gold to a Munitions Works, confirm Materiel out
      = delivered × 2.

## Phase 4 — Playtest

- [ ] Solo sandbox covering all three:
  - Radius visibly centred on towers.
  - Goals window territory % readable + tracks border changes.
  - Gold → Materiel at ×2; Gold appears in the Munitions Works
    window Goods tier.
- [ ] Write findings to `design/stage1.7_notes.md`.

## Phase 5 — Hand-off prep

- [ ] Tag the build (`stage-1.7-prototype`).
- [ ] Mark backlog #67, #75, #73 complete with notes.
- [ ] Confirm concept.md §11 reflects the Gold input addition.

---

## Reference index

| Doc / file | Why |
|---|---|
| `design/concept.md` §11 | Radius formula, footprint, win-condition %, Munitions Works inputs |
| `mod/gs/main.nut` | `GatherOutposts`, `BuildClaimMatrix` (centre + %), Goals publish |
| `mod/newgrf/warworks.nml` | Munitions Works accepted-cargo + ratio params |
| `src/script/api/script_goal.hpp` | `GSGoal` for territory % rows |
| Backlog #67, #75, #73 | Source items |

## Out of scope for Stage 1.7

- All graphics / art (Stage 1.8): border-marker sprite (#59), hut
  repaint (#60), MATE wagon visuals (#61), ISR sprites (#62), hut
  wrong-sprite bug (#66)
- Euclidean-circle radius (#69) — deferred, not 1.7 or 1.8
- Anything multiplayer / enemy (Stage 2.x)
