# Stage 1.1 — Presentation pass

> Visual identity for Outposts, signs, and borders. **Zero gameplay
> rule changes.** Stage 1 proved the supply→territory→demolition loop
> works with placeholder art; this stage replaces the placeholders.
>
> **Read first:**
> - `CLAUDE.md` §13 (modding tier verdict), §14 (conventions)
> - `design/concept.md` §11 (locked decisions, esp. sprite-state
>   feedback and border visualization)
> - `design/stage1_tasks.md` — Stage 1 must be complete and the loop
>   playtested before starting this work
> - `design/references.md` — for NewGRF asset patterns and the FIRS /
>   Wannaroo examples
>
> **Stage 1.1 scope:**
> - Custom Outpost sprite (still one type, no construction site yet)
> - Sprite-state variants reflecting stockpile level
> - Sign labels with auto-assigned `<Color>-<N>` ID
> - Border markers upgraded from GS-placed signs to NewGRF object
>   tiles
>
> Mechanics still use the Stage 1 placeholder cargo (GOODS), fixed
> 20-tile radius, single company. Everything Stage 1 did keeps
> working unchanged.

---

## Phase 0 — Prerequisites

- [ ] Stage 1 prototype builds and runs. The core loop has been
      playtested at least once. Findings (if any) are in
      `design/stage1_notes.md`.
- [ ] Open `mod/newgrf/warworks.nml` from Stage 1. Confirm it
      compiles cleanly with `nmlc`.
- [ ] Pick a visual direction for the Outpost. Decide between:
      stylised fort, command bunker, sandbagged outpost, watchtower.
      Make a note in `design/art_notes.md` (create if absent).
- [ ] Decide single-tile vs. multi-tile footprint. Vanilla
      industries are often 2×2 or 3×3. Recommend 2×2 to keep the
      Outpost visually weighty without dominating the map.

## Phase 1 — Custom Outpost sprite

- [ ] Author or source a sprite for the Outpost. Options:
      hand-pixel, voxel-render via MagicaVoxel (see Military Items
      mod in references), or recolour of an existing FIRS/vanilla
      industry as placeholder-better-than-placeholder.
- [ ] Replace the placeholder sprite reference in `warworks.nml`
      with the new asset. Compile and verify in-game.
- [ ] Confirm the Outpost still functions identically to Stage 1
      (cargo accepts, monthly consumption, depletion → demolition).
      No mechanic should have shifted.

## Phase 2 — Stockpile-state sprite variants

The player should read battlefield health at a glance without
opening any window. Sprite variants are the main channel.

- [ ] Author 3-4 sprite variants for the Outpost reflecting
      stockpile state: **full** (≥75% of cap), **half** (25-75%),
      **low** (5-25%), **critical** (<5%, about to deplete).
- [ ] In `warworks.nml`, define a `random_switch` (or equivalent
      variable lookup) that reads the industry's `waiting` field
      via the appropriate NewGRF variable (var 0x60 or similar,
      look up exact in `newgrf-specs.tt-wiki.net`). Map the
      stockpile-relative-to-cap ratio onto the four variants.
- [ ] Compile and verify in-game: deliver cargo and watch the
      sprite change as the stockpile fills; cut off supply and
      watch it decay back through the states.
- [ ] Note: at Stage 1.1 there is no cap yet (the cap arrives in
      1.2). Use a hardcoded value for now (e.g., 240) so the four
      states have meaningful thresholds. Document this in
      `design/art_notes.md` so Stage 1.2 knows to refactor.

## Phase 3 — Sign labels with auto-IDs

Each Outpost gets a sign over it showing its assigned label.
Labels are `<CompanyColor>-<N>`, e.g. "Red-1", "Red-2".

- [ ] In `mod/gs/main.nut`, add an `outpost_labels` table mapping
      `IndustryID -> label_string`.
- [ ] On Outpost creation (detected each monthly tick via
      `GSIndustryList` diff), assign the next free label for that
      Outpost's owning company. Use `GSCompany.GetCompanyColour` or
      similar to derive the colour name. Numbering: per-company
      sequence starting at 1, never reusing numbers even if an
      Outpost is destroyed (a destroyed Red-3 stays gone; the next
      Red is Red-4 or higher).
- [ ] Use `GSSign.BuildSign(tile, label)` to place a sign at the
      Outpost's tile each tick the label is fresh. On Outpost
      destruction, remove the sign via `GSSign.RemoveSign`.
- [ ] If a sign already exists for the Outpost, update its text
      via `GSSign.SetName(sign_id, new_text)` only if the label
      changed (no-op otherwise — avoid spam).
- [ ] At Stage 1.1, the sign text is just the label. Future
      stages will append targeting mode. Architect the
      sign-text-build code as a helper function so future text
      additions are clean.
- [ ] Playtest: build several Outposts, confirm each gets a
      unique label, confirm destruction cleans up the sign.

## Phase 4 — Border markers as NewGRF objects

Stage 1 used GS-placed signs around the perimeter. Stage 1.1
replaces them with custom NewGRF "border post" objects — looks
better, integrates with the world properly.

- [ ] In `warworks.nml`, define a new NewGRF object type
      `BorderPost`. Single-tile, lightweight sprite (e.g., flag
      on a pole, sandbag stack, or fence segment) tinted with
      the owning company's colour via 2CC.
- [ ] In `mod/gs/main.nut`, refactor the Stage 1 perimeter sign
      placer to use `GSObject.BuildObject` (or appropriate API —
      verify exact name in `script_object.hpp`) placing BorderPost
      tiles instead of signs.
- [ ] Tile selection logic: same perimeter algorithm from Stage 1
      (every tile that is in-territory and has at least one
      out-of-territory neighbour gets a marker). Skip tiles that
      have player infrastructure on them already — markers cannot
      be placed on rail/road/stations.
- [ ] Each monthly tick, recompute perimeter; remove obsolete
      markers; place new ones where the border moved.
- [ ] Confirm the visible "border line" matches the territory map
      maintained by the GS. Playtest by building/demolishing
      Outposts and watching the line move.

## Phase 5 — Playtest visual feel

- [ ] Play one full Stage-1-style sandbox: build HQ + starter
      Outpost, route cargo, expand with more Outposts, cut off one
      Outpost, watch it die.
- [ ] Specifically check:
  - Can you tell which Outpost is which by glance, without
    opening any window?
  - Does the stockpile state read clearly at all zoom levels?
  - Does the border feel like a real frontier rather than a row
    of signs?
  - Any visual glitches (sign overlap with sprite, border on
    rail tiles, missing colour tint)?
- [ ] Write findings to `design/stage1.1_notes.md` (create the
      file). Note anything that needs revisiting.

## Phase 6 — Hand-off prep

- [ ] Tag the working build in git (`stage-1.1-prototype`).
- [ ] If sprite or border refactors had to bend any rule that
      conflicts with later stages, document in
      `design/stage1.1_notes.md`.

---

## Reference index

| Doc / file | Why |
|---|---|
| `CLAUDE.md` | Codebase map, conventions |
| `design/concept.md` §11 | "Border visualization," "At-a-glance UX" |
| `design/stage1_tasks.md` | Prior stage; must be complete |
| `design/references.md` | FIRS, Wannaroo for industry sprite patterns; Military Items for voxel-rendered art workflow |
| `src/script/api/script_sign.hpp` | Sign API surface |
| `src/script/api/script_object.hpp` | Object placement API |
| `src/script/api/script_company.hpp` | Company colour lookup |
| `src/newgrf_industries.cpp` | Industry variable IDs (for the random_switch) |
| `https://newgrf-specs.tt-wiki.net/` | NML language reference |

## Out of scope for Stage 1.1

- Cargo split into Materiel + Troops (Stage 1.2 / 1.4)
- Stockpile cap as a real cap (Stage 1.2)
- Dynamic radius (Stage 1.2)
- Construction sites (Stage 1.3)
- Second company (Stage 2.x)
- AI (Stage 2.5)
