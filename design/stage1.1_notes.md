# Stage 1.1 — Implementation notes

What shipped, what was deferred, and what was learned during the
Stage 1.1 presentation pass. Companion to `stage1_outcomes.md`.

---

## Shipped

### Sprites (NewGRF)
- 3×3 Outpost footprint. Centre tile = AFB control tower lifted from
  `adpro/openttd-military-grf` (GPL-2.0); roof corner markers and the
  central antenna re-coloured into the CC1 palette range so they
  render in the founding company's primary livery colour.
- Eight perimeter tiles, each randomly picking one of three
  stockpile visuals at construction time:
  - `crates` (FIRS `builders_yard.png` tile 1)
  - `pallets` (FIRS `timber_yard.png` row-2 stack)
  - `hut` (FIRS `supply_yard.png` tile 1 — closed-door variant, with
    a procedurally-derived open-door variant for the empty state).
- Pick is deterministic-by-position with per-Outpost rotation
  (`(relative_y*3 + relative_x + industry.random_bits) % 3`), so every
  Outpost is guaranteed to contain at least two of each sprite type.
- Full / empty switching driven by `incoming_cargo_waiting("GOOD")`;
  Stage 1.1 uses a single threshold (stockpile > 0 ⇒ full).
- All five sprites packed into one sheet via `build_sprites.py`,
  with a WIN → DOS palette remap so the FIRS source PNGs can be
  composited into a DOS-palette output that nmlc accepts.

### Game Script

- **Per-Outpost labels.** Each Outpost gets a per-company auto-
  assigned identifier `<Colour>-<N>` (Red-1, Red-2, …, DarkBlue-1,
  …). Counter never decrements: a destroyed Red-3 stays gone; the
  next Red is Red-4 or higher. The label sign floats above the
  tower (anchored at the NW tile of the 3×3 — directly above the
  tower in screen-space) and is owned by the human company, so its
  text renders in the company's primary livery colour and follows
  any later colour change automatically.

- **Border drawn as the boundary of the union of all stocked
  territories.** Recomputed each month from the same claim matrix
  the demolition pass already builds. One sign per boundary tile.
  No double-stamps at the seam between adjacent Outposts; no signs
  through the interior of a contiguous controlled region. Signs
  are company-owned for automatic colour-following.

- **Sign fade-out.** When the border moves, the tiles that fall off
  it are kept for a random 1–8 weeks (configurable via
  `border_sign_decay_weeks_max`) before they actually disappear.
  A weekly subprocess on the day-loop decrements TTLs and removes
  signs whose TTL hits zero — gives the border a "soft fade" feel
  when an Outpost runs dry, instead of the whole ring vanishing at
  once.

- **Defensive stray-sign sweep** at every month-end. Walks
  `GSSignList()`, strips any leading SCC bytes from each sign's
  text, and adopts any sign whose body matches `Config.
  sign_character` but whose tile is not on the current boundary —
  catches stale signs from save migrations or previous code paths.

- **State persistence** extended in `Save()` / `Load()` for all of
  the new tables (`outpost_labels`, `outpost_label_signs`,
  `company_label_counter`, `boundary_signs`, `pending_removal`,
  `last_decay_day`).

### Conventions / docs

- `design/art_notes.md` captures the locked visual choices and the
  source attributions.
- `mod/newgrf/sprites/_source/README.md` is the licence-and-source
  record for every lifted sprite (all GPL-2.0).

---

## Deferred

| Item | Reason | Where to pick it back up |
|---|---|---|
| Bespoke "BorderPost" NewGRF object (custom sprite + 2CC banner) replacing the dot-signs | Saving art effort; rail-fence placeholder also recorded as a fallback | Stage 1.7 — backlog **#59** |
| Cleaner door-open overpaint on the Nissen hut; reconsidering whether the hut belongs in the random pick | Hut reads slightly "permanent" against the "temporary supplies" theme | Stage 1.7 — backlog **#60** |
| Compound perimeter walls + gate on the 3×3 | Pushed off the Phase 1 vertical slice; the layout reads fine without them at current sprite scale | Future Stage 1.x polish pass |
| Per-tile state thresholds (compound depletes from the outside in) | The real stockpile cap arrives in Stage 1.2; per-tile is meaningful then | Stage 1.2 |
| GS reaction to a colour change during a month | Replaced by company-owned signs (engine auto-updates), so no explicit polling needed | — |

---

## Calibration log (anchor values)

Final per-sprite vertical anchors in `build_sprites.py`
(`anchor_screen_y` — screen-Y of the sprite's bottom row, relative
to the tile's north corner):

| Sprite | Anchor | Rationale |
|---|---|---|
| `spr_tower` | 18 | Bottom 3 px below tile centre — user-confirmed placement |
| `spr_crates` | 24 | No concrete pad — lifted off the south corner to read as a pile on the ground |
| `spr_pallets` | 22 | Same; pallet stack is low-profile |
| `spr_hut_full` / `spr_hut_empty` | 30 | Has a baked-in concrete pad; anchored flush with tile south |

Fine-tuned `xrel` for `spr_pallets` to `-20` (one extra pixel left
beyond `offset_for_anchor`'s -18) so the stack sits on the tile
diamond's vertical centre line at default zoom.

---

## Open items for next playtest

- Verify the company-coloured borders survive a manual livery colour
  change without needing a save-reload.
- Check whether multiple Outposts close together produce a clean
  continuous outline, especially at the diagonal seam.
- Spot-check the label numbering after destroying and replacing
  several Outposts — the counter should never reuse a number.
