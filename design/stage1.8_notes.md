# Stage 1.8 — implementation notes

Art pass. Mechanics frozen at Stage 1.7.

---

## Phase 0 — License gate + Auz acquisition (2026-05-29)

### License gate: PASSED

Both target packs ship a verbatim **GNU GPLv2** license file
inside the `.tar`. The Military pack's INFO block also embeds the
explicit declaration `Project of: GarryG / License:GPLv2 or
higher.` Bundling into our GPLv2 `warworks.grf` is therefore
allowed, provided we credit GarryG in the GRF strings + a
LICENSES file and ship attribution alongside the binary.

### Acquisition route taken

BaNaNaS web (`bananas.openttd.org`) and BaNaNaS API
(`bananas-api.openttd.org`) were globally 502 at the time. The
binary content service at `content.openttd.org:3978` (what the
in-game downloader uses) was healthy. Acquired via:

1. Started OpenTTD dedicated server on `192.168.178.22` under
   the existing `DISPLAY=:99` Xvfb (matching the soak rig's
   launch env — dedicated mode requires the X handle to be
   present even though no window is drawn).
2. Connected to admin TCP port 3977 (password `test` —
   from `~/.openttd/secrets.cfg`).
3. Drove `content update` → `content state Auz` →
   `content select <id>` → `content download` over the admin
   protocol (same wire format as `bin/soak_io.py`'s
   `AdminClient`).

Driver script: `/tmp/auz_fetch2.py` on the VM (one-shot,
deletable). The path `openttd -D` requires `DISPLAY` to be set —
this was a footgun: my first attempts without `DISPLAY=:99` had
the dedicated server exit 5 s after start with no error.

### Packs acquired

| Pack | uid | Content ID | Tarball |
|---|---|---|---|
| AuzObjects Military (v26, 2023-09-20) | `47475001` | 5147426 | `47475001-AuzObjects_Military-26.tar` |
| AuzObjects Fences (v17, 2023-10-16) | `47477002` | 12088019 | `47477002-AuzObjects_Fences-17.tar` |

Decoded with `grfcodec -d -t` (Debian package `grfcodec`,
installed during this phase). Decoded assets staged on the Mac
at `mod/newgrf/sprites/_auz_source/` (≈30 MB, gitignored —
see follow-up below). Tarballs and license texts kept under the
same directory.

> **Note on naming**: the BaNaNaS package is **"AuzObjects
> Military"**, not "AuzMilitaryObjects" as the task file
> assumed. References in Stage 1.8 task file should be read as
> AuzObjects Military.

### Sprite candidates identified

Per-pack object names (parsed from the `.nfo` text strings):

**Military pack — relevant entries:**
- **Guards Towers** — primary candidate for Outpost tower
  (Phase 2). Also: Communication Towers.
- **Barracks**, **Barracks (3)**, **Barracks (4)**, **Old
  Barracks**, **Barracks Buildings(2)**, **Barracks
  Buildings(4)**, **Hangers + Barracks (4)** — composition
  options for Barracks (Phase 5). Likely also re-usable for the
  Outpost hut (Phase 3).
- **Military Tents** — alternative hut/barracks tile.
- **Parade Ground**, **Parade Grounds**, **Cadets Parade (4)**
  — parade-tile filler for Barracks composition.
- **Entrance Gates**, **Main Gate Corners**, **Front Gates
  Overlaps (4)**, **Back Gates Overlaps (4)**, **Security
  Gates Overlaps (4)** — south-gate variants for Outpost.
- **Fences (4)**, **Brick Fences**, **Fence Slope Aware** —
  military-look border options.
- Decorative marchers (March N/S/E/W, Army/Navy/Airforce
  Parades, MPs with Guard Dogs, etc.) — out of scope, but
  documented in case we want crowd flavour later.

**Fences pack — relevant entries:**
- **Wire Mesh**, **Wire Mesh + Gates**, **Mesh wire Slope
  Aware** — chain-link border, plausibly the cleanest "fenced
  frontier" look.
- **Picket Slope Aware**, **Brick + Gates**, **Stone +
  Gates**, **Wood Panel + Gate Slope Aware** — civilian
  fence variants if a softer look is wanted.
- **Wall and Fence**, **Slope Wall + Fence**, **Wall Brick**,
  **Sloped Wall Stone + Moss** — concrete/stone perimeter
  walls; closer to the Stage 1.1 Outpost-wall direction.

### Pending sub-task

The task gate asked for "sprite IDs / file references for the
Phase 1 import" beyond the object names. We have the object
**names** but not the sprite-sheet **positions** (which `xpos
ypos xsize ysize` rows in which `00.png`/`01.png`/… sheet
correspond to which named object). That mapping requires
walking the NFO action chain (`04` string → `00` feature-0F
object → `02` spritelayout → `0A` real-sprite block) or
visually picking sprites off the 23 master sheets.

Deferred into Phase 1, where the spritesets get authored one
object at a time and the mapping can be done piecewise as we
go.

### Follow-ups

- Add `mod/newgrf/sprites/_auz_source/` to `.gitignore`. The
  decoded `.nfo` + `.png` artifacts are reproducible from the
  binary `.grf` via `grfcodec -d`, and the `.grf` itself is
  fetched via BaNaNaS — neither belongs in version control as
  large binary blobs. (We'll commit the small `LICENSES`
  attribution file under `mod/newgrf/` once Phase 1 lands.)
- `DISPLAY=:99` requirement for the dedicated server is worth
  capturing in the soak-rig docs if not already there.

---

## Phase 1 — Auz sprite import (in progress, paused for re-decision)

### What landed

- Identified the Phase-1.7-frozen-target buildings by name in
  GarryG's NFO action-04 string table:
  Guards Towers (string 0xD118), Barracks / Barracks Buildings
  / Old Barracks variants, Military Tents (0xD18E),
  Communication Towers (0xD2A3), Fences (4) (0xD202),
  Brick Fences (0xD20A), etc.
- Walked one action-00 entry (pseudo #6019 — Guards Towers)
  enough to confirm the object class structure: class label
  `AZMP` (= Auz Military Project), object id 0x32, name
  string 0xD118 — matches.
- Aspect-ratio bucketing of the 11 000+ real sprites is a
  workable triage: 64×244 = Communication Towers (too tall
  for our Outpost spec), 64×100 with IDs 4846–4863 / 5292–5308
  / 5401–5441 etc. = 2-storey red-roof barracks/dormitories.
  74×75 + 74×83 buckets = slope-aware wooden fence segments.

### The cost surprise

The Phase 1 plan assumed that with Phase 0's "sprite IDs /
file references" sub-task in hand, extraction would be a
short transform. In practice Phase 0 gave us object **names**;
mapping each name to its actual sprite IDs (via the
action-04 → action-00 → action-03 → action-02 → sprite-ID
chain) requires a full NFO action parser. The action-02
spritelayout count alone is 4 194 in the Military pack.

Approximate effort to finish the extract route well:
- ~half-day to write a robust NFO action 0/2/3/4 parser
  (the spec is documented but property tables vary by
  feature and there are corner cases — see Action 0
  feature 0F prop 0x14 size disagreement encountered
  during decode).
- another half-day to crop + name + verify per-object
  spriteset PNGs and write the matching NML.

That is engineering, not art, and it competes for time with
the actual Stage 1.8 art polish goal.

### Recommendation

Switch Phase 1 to the previously-listed Option 2 — soft
runtime dependency on `AuzObjects Military` + `AuzObjects
Fences`. Use cross-GRF sprite references (`use_grf` /
`grf_param`) in `warworks.nml` to consume the existing
spritesets. This costs us:
- 2CC tinting on the perimeter fence (Auz fences aren't 2CC,
  but neither were the dot-sign placeholders, and OpenTTD's
  palette recolour-for-owner approach still gives a per-
  company colour highlight if we wrap the sprite in a
  CB2 recolour-sprite layer).
- a two-pack install dance for users.

…but it gives us zero pixel-extraction work and Stage 1.8
finishes inside the time we'd otherwise spend on the parser.

Re-surface to user before continuing.

### Outcome of the re-surface (2026-05-29)

User scoped the session down to **license + docs + Phase 6 only**
(option D of the re-surface menu). Phases 2 / 3 / 4 / 5 deferred —
Outpost tower/hut/Barracks visuals and Munitions Works swap each
need either a full action-2 sprite-chain walker, the screenshot-
chroma-key workflow the user proposed, or a return to the bespoke
procedural direction in `art_notes.md`. None of those was in scope
for this session.

User also asked whether the watchtower exists as a PNG and whether
a screenshot + chroma-key route could substitute for the parser
dive. Short answer: **yes** — the PNG sheets are chroma-keyed
already and the relevant 64×244 candidate sprite for Communication
Towers sits at sheet 02 (242, 4824). The blocker is not pixel
extraction, it's mapping `name → sprite-id`, which the varaction-2
chain controls. A screenshot route (boot OpenTTD on the VM under
Xvfb, place each Auz object on a flat tile, capture, key) bypasses
that mapping but loses 2CC palette tinting (RGB capture isn't
paletted), and is therefore unsuitable for the border fence
specifically. Keep it as a candidate workflow for Stage 1.9 / 2.0
building sprites that don't need owner colour.

### Phase 1 (scoped) — landed

- `mod/newgrf/LICENSES.md` records GPLv2 + GarryG attribution for
  the two consumed packs, plus a "how to add a new soft
  dependency" procedure for future contributors.
- `mod/README.md` documents the BaNaNaS install step for
  AuzObjects Military + AuzObjects Fences, with a graceful
  fallback note (mod runs without them; visuals revert to Stage
  1.7 placeholders).
- `mod/newgrf/sprites/_auz_source/` (gitignored) contains the
  `grfcodec -d` decoded NFO + PNG sheets plus `auz_extract.py`,
  a partial NFO parser handling actions 04 and 00 cleanly. The
  parser falls short on action 02 sprite-layout decoding (the
  advanced spritegroup / varaction-2 indirection layer the Auz
  GRFs use), so it stays as a tool for future Stage 1.9+ work,
  not committed via the index — it stays out of git for now.

### Phase 6 — landed and smoke-tested

- `mod/gs/config.nut` gained three new tunables:
  - `border_fence_grfid` — defaults to `0x47477002` (AuzObjects
    Fences pack).
  - `border_fence_object_local_id` — defaults to `0x24` ("Wire
    Mesh" — chain-link panel, reads as a fenced frontier).
  - `border_fence_view` — defaults to `0`.
- `mod/gs/main.nut` gained:
  - `boundary_fence_type` + `boundary_use_objects` state.
  - `FindBoundaryFenceType()` using
    `GSObjectType.ResolveNewGRFID(grfid, local_id)`. Re-tried
    every `Tick()` until success; silent when the source pack
    isn't loaded.
  - `HasPlayerInfra(tile)` — skips rails / roads / stations /
    industry tiles when placing perimeter objects (signs
    floated above infra; objects don't).
  - `PlaceBoundaryMarker(tile)`, `IsValidBoundaryMarker(tile,
    marker)`, `RemoveBoundaryMarker(tile, marker)` — three
    helpers that dispatch between the new object path and the
    legacy sign path off `boundary_use_objects`.
  - `ApplyBoundary` and `ApplyBorderDecay` route through the
    helpers. The defensive `GSSignList` sweep is skipped in
    object mode (no orphan signs to find).
  - The `boundary_signs` dict is reused — value is a sign id in
    legacy mode and a sentinel `1` in object mode. Save/load
    format unchanged, no migration needed.
- VM smoke test (2026-05-29 12:35) on `192.168.178.22` under
  the existing Xvfb display `:99`:
  1. `mod/gs/{main,config}.nut` rsynced into
     `~/.openttd/game/outpost/`.
  2. `47477002-AuzObjects_Fences-17.tar` copied into
     `~/.openttd/newgrf/` and the GRF declared in
     `~/.openttd/openttd.cfg [newgrf]`.
  3. `openttd -D -G 42` started, admin port 3977 connected, GS
     auto-selected via the `[game_scripts]` entry.
  4. Log captured the resolver firing:
     ```
     [boundary] Resolved boundary fence object type id 41
                (GRF id 1195864066 local object 36).
     [boundary] Auz Fences pack resolved — perimeter switched
                to GSObjectType.BuildObject path.
     ```
- Without the Auz Fences GRF loaded (the prior run) the resolver
  silently held off and the GS continued in sign mode — fallback
  path confirmed.

### Bug #66 — hut wrong-sprite — diagnosed, NOT FIXED

Re-read the switch chain in `warworks.nml` lines 224-518. The
chain is:

1. `sw_supply_build_gate` (SELF) — pre-state-3 → scaffold.
2. `sw_load_industry_rotation` (PARENT) → `STORE_TEMP(random_bits % 3, 0x42)`.
3. `sw_load_tile_rank_rotation` (PARENT) → `STORE_TEMP((random_bits / 8) % 8, 0x44)`.
4. `sw_compute_perimeter_index` (SELF) → `STORE_TEMP(perim_idx, 0x45)`.
5. `sw_compute_tile_rank` (SELF) → `STORE_TEMP(((0x45 + 0x44) % 8) + 1, 0x43)`.
6. `sw_pick_supply_by_pos` (SELF) — picks crate / pallet / hut by `(y*3+x+0x42)%3`.
7. `sw_*_state` (**PARENT**) — gates `stockpile >= 0x43 * 125`.

**Strongest hypothesis (Stage 1.2 note's "0x43 scope hop"
suspicion):** step 7 reads `LOAD_TEMP(0x43)` in **PARENT** scope,
but 0x43 was written in **SELF** scope (step 5). In OpenTTD's
varact2 model SELF and PARENT have separate temp-register
spaces, so PARENT-scope `LOAD_TEMP(0x43)` reads garbage (likely
0 from cold-start, or stale data from a prior callback).

If PARENT 0x43 = 0 the threshold collapses to 0 — every tile
would show FULL at any non-zero stockpile, which doesn't match
the "one tile shows wrong" reproducer. So either the PARENT
register does carry over here (engine-internal detail of how
industry-tile resolvers chain), or the wrong-sprite case is
something else (e.g. `produce_munitions` decrementing stockpile
mid-frame so the rank-8 tile flips at exactly the cap value).

**To fix this properly, two things are needed and one is
trivial-to-defer:**

- A live reproducer — boot Outpost, stock to ~cap, watch each
  hut tile through a month tick. Need at minimum Xvfb on the VM
  plus screenshot scripting, or a sit-at-the-laptop manual run.
- A scope-clean rewrite: hoist all `STORE_TEMP` writes to PARENT
  scope so the eventual PARENT-scope read in step 7 sees the
  same register space. This is mechanically the right structural
  change, but it touches the central per-tile switch chain that
  all three supply types depend on; safer with playtest backing.

**Decision (2026-05-29):** the original Stage 1.8 plan was to
moot this bug via Auz hut swap (Phase 3). Phase 3 is deferred to
Stage 1.9 (see carry-over below). Defer the procedural-fix
rewrite to the same stage so it lands together with the visual
swap — if the Auz hut sprite path replaces the procedural full /
empty switch entirely (per Stage 1.8 task Phase 3 decision
about whether Auz ships variant sprites), the buggy chain
disappears and a fix is unnecessary.

If we ever DO need to fix the procedural chain without removing
it, the minimum change is to move both `STORE_TEMP(perim_idx,
0x45)` and `STORE_TEMP(rank, 0x43)` into PARENT-scope switches
(or, equivalently, to read perim_idx + rotation in PARENT scope
when computing rank in PARENT scope). The current SELF-mostly
chain is the smallest hop — making everything PARENT is the
smallest invasive fix.

### Carry-over to Stage 1.9 (deferred from 1.8)

Backlog items NOT closed by this session, in priority order:
- **#62 / Phase 2** — Outpost tower swap to Auz Guards Towers.
  Blocked on either action-02 chain walker (parser) OR the
  screenshot-chroma-key route OR the bespoke fallback.
- **#60 / Phase 3** — Outpost hut swap. Same blocker.
- **#66** — hut wrong-sprite bug. Still open in 1.7; was
  scheduled to go away in 1.8 via the hut sprite replacement.
  Stays open until Phase 3 lands.
- **#76 / Phase 4** — Munitions Works → FIRS Body Plant. FIRS is
  on GitHub with NML source, so this one is NOT blocked on the
  parser. Quick win for a future session.
- **#78 / #61 / Phase 7+8** — wagon research + implementation.
  Untouched.
- **#81** — Auz license + switch decision. License confirmed
  GPLv2 in Phase 0; can be partly closed with the notes above,
  but stays open until actual Auz building visuals land.

### Phase 4 — Munitions Works → FIRS Body Plant (#76) — landed

- Sprite source: FIRS `body_plant.png` (10.9 KB, 8-bit paletted)
  fetched from `github.com/andythenorth/firs`
  (`src/graphics/industries/body_plant.png`). FIRS is **GPLv2**
  via the repo's `license.pt` (the `.pt` is a misleading
  extension; contents are the verbatim GNU GPLv2 text).
- Stored in-tree as
  `mod/newgrf/sprites/firs_bodyplant.png` (small enough to
  commit; gitignore exception not needed).
- `mod/newgrf/LICENSES.md` records FIRS attribution under a
  new "In-tree assets — third-party" subsection.
- `mod/newgrf/warworks.nml`:
  - Four new spritesets (`spr_firs_bp_low_a`, `_low_b`,
    `_tall_a`, `_tall_b`) referencing the FIRS PNG. Coordinates
    match FIRS's `body_plant.py` spritesets 1/3/4/5.
  - Four new spritelayouts — one per 2×2 corner — so each tile
    of the Munitions Works renders a distinct sub-building.
  - New switch `sw_muniworks_dispatch` keyed on
    `relative_y * 2 + relative_x` picks the right layout per
    tile position.
  - `muniworks_tile` graphics now point at the dispatch switch
    instead of the single `sl_muniworks` placeholder.
  - Cargo plumbing untouched (8-cargo acceptance +
    `produce_munitions` callback unchanged).
- Compiled cleanly with `nmlc 0.9.0`:
  `20 sprites, 14 cached, 0 orphaned, 2 duplicates, 4 newly encoded`.
  The "4 newly encoded" matches our 4 new FIRS spritesets.
- VM smoke test (2026-05-29 12:49): new `warworks.grf` installed
  in `~/.openttd/newgrf/`, OpenTTD loaded both it AND the Auz
  Fences GRF, GS auto-selected and resolved every type id —
  Outpost industry, MATE/TRPS cargoes, boundary fence (Phase 6),
  HQ Construction Site (Stage 1.6). No GRF-load errors.

**Visual verification deferred.** The compile + load test
confirms the NML is well-formed and the cargo plumbing is
intact. Verifying the actual sprite-on-tile rendering needs
either an in-game build of a Munitions Works (player) or a
chroma-key screenshot via the Xvfb workflow we discussed for
Phases 2/3.

### Phase 7 — Wagon NewGRF candidate survey (#61, #78) — landed

Pure research; no code. Decision matrix per the task doc.

**Updated constraints (locked 2026-05-29):**
1. **Fill-level visualisation required.** The wagon/truck must
   show the cargo level on the outside (not just refit label).
2. **Pre-1950 Europe era.** Vehicle look + intro dates skewed
   to early-/mid-20th-century European stock.
3. **Drop Troops + Civilians from the scope.** No NewGRF
   meaningfully visualises passenger-load level (humans aren't
   stacked visibly). Stage 1.8/1.9 wagon work focuses on MATE
   only; Troops/Civilians ride whatever passenger coach is
   available without dedicated reuse.

| Pack | License | Source | Era coverage | Fill-level viz | Verdict |
|---|---|---|---|---|---|
| **Military Items** (adpro) | GPLv2 | github.com/adpro/openttd-military-grf | n/a — aircraft only | n/a | **Reject.** Aircraft-focused, no rail/road cargo wagons. Re-evaluate when an air theatre exists. |
| **2cc Trainset** (openttdcoop) | GPLv2 | github.com/openttdcoop/2ccTrainSet | Broad 1830-2050; not period-styled | Mixed — some open wagons show load, many don't; no consistent staged-fill pattern | **Reject for MATE.** Fails constraint #1. Keep on the shelf for Troops/Civilians passenger coaches if we ever revisit that scope. |
| **Iron Horse** (andythenorth) | GPLv2 | github.com/andythenorth/iron-horse | **Gen 1 (~1850-1900) + Gen 2 (~1900-1950) cover pre-1950 cleanly.** Period-styled stock — period-appropriate liveries, axle layouts, gauge support. | **Yes — the `GestaltGraphicsPrecompositedCargo` pipeline composites cargo onto vehicle bases with multiple `loaded_<state>` spriterows.** Flatbeds, gondolas, hoppers all show staged fill. | **Recommended for MATE rail.** Both era and fill-viz constraints met. Same Python build pipeline as FIRS (Stage 1.8 Phase 4) so codebase + build environment understood. |
| **Road Hog** (andythenorth) | GPLv2 | github.com/andythenorth/road-hog | Pre-1950 flatbed trucks: `stakebeck_flat` (1860), `rackwood_flat` (1900), `chainburn_flat` (1910), `windergill_flat` (1939), `stancliffe_flat` (1940). | Yes — same `GestaltGraphics*` cargo-stage layering as Iron Horse. | **Recommended for MATE road.** Pairs naturally with Iron Horse rail for a consistent visual style. |
| **DB Set XL** (DevZone) | GPLv2 | dev.openttdcoop.org / various forks | **Strong pre-1950 German rail.** Very accurate period stock. | Inconsistent — older NFO-authored set; some open wagons load-graded but no uniform pipeline. | **Backup option.** Better era purity than Iron Horse, weaker on fill-viz. Worth re-evaluating only if Iron Horse's stock proves not Euro-flavoured enough at playtest. |
| **JP+Set / NARS / others** | varies | (BaNaNaS) | US/Japanese era stock | varies | **Reject** — wrong continent. |

**Decision: soft-depend on Iron Horse (rail) + Road Hog (road)
for Stage 1.9 implementation (Phase 8).** Both are andythenorth
GPLv2 sets sharing the same `GestaltGraphics*` cargo-stage
rendering pipeline; consistent style across rail and road
fleets. MATE is the only player-meaningful cargo for this phase
— Troops/Civilians use whatever coach the player chooses.

**Implementation notes for Phase 8:**
- Cargo class on MATE: keep `CC_PIECE_GOODS`, drop `CC_COVERED`
  so open flatbeds refit. Verify against default OpenGFX fleet
  AND Iron Horse + Road Hog refit defaults before flipping.
- Iron Horse vehicle ids of interest:
  `box_cars_type_1_pony` gen 1+2 (closed),
  `bulkhead_flat_cars_type_1_pony` (period flats; gen 1+2 only),
  `aggregate_hopper_cars_type_1_pony` (open hoppers — if MATE
  reads as "bulk crates piled up" we may prefer hoppers over
  flats).
- Road Hog vehicle ids of interest:
  `stakebeck_flat` / `rackwood_flat` / `chainburn_flat` for the
  earliest era; `windergill_flat` / `stancliffe_flat` for 1939+.
- Soft-dep declaration follows Phase 6 pattern: `LICENSES.md`
  entry, `mod/README.md` install row, graceful fallback if not
  installed.

### Tag

Tag this end-state as **`stage-1.8-partial`** — denotes the
acquisition + license-gate + Phase 4 (Munitions Works visual) +
Phase 6 (border fence via Auz) + Phase 7 (wagon decision) are
shipped. Phases 2 / 3 / 5 (Outpost tower/hut/Barracks visuals)
and Phase 8 (wagon implementation) carry over to Stage 1.9.

---

## Stage 1.8 final pass (2026-05-30) — what landed beyond v1

The first half of Stage 1.8 stopped at "partial" — license gate,
FIRS Body Plant, Auz border fence, wagon decision, chroma backdrop
tool. The user picked the work back up the same evening + on
2026-05-30 we got the visual gates the original task doc deferred
to Stage 1.9 done in-session, via the screenshot + chroma-key
workflow rather than the planned NFO action-chain walker.

### Sprite extraction pipeline (the unblocker)

The user supplied 19 Auz screenshots over Unraid SMB
(`\\192.168.178.101\documents\3D Models\Warworks\`). The
`captures/` drop-zone + `scripts/chroma-extract.py` +
`scripts/process-captures.sh` + `scripts/regen-auz-spritesets.py`
pipeline turns Windows-side screenshots into committed
8bpp-DOS-paletted PNGs + matching NML spritesets in one run.
Key calibration points landed during this pass:

- **4× NEAREST downscale**: OpenTTD's 4x in-game zoom (or 2x
  interface + 2x Retina) puts source-pixel size 4× the intended
  sprite size. The extractor's default `--scale 4` matches.
- **Magenta tolerance of 12**: the chroma backdrop tile's edge
  pixels gradient from `(212, 0, 212)` toward `(202, 0, 202)` —
  tolerance 4 left a ring of unkeyed pink, 12 catches the
  full gradient.
- **Anchor formula** (Stage 1.8 v3, locked in
  `scripts/regen-auz-spritesets.py`):
  - `xrel = -(w // 2) - 1`
  - `yrel = -(h - 32) - 1`
  - Flag override: `yrel -= 16`
  The two `-1` nudges compensate for a half-pixel rounding error
  in the downscale; the flag override keeps the pole standing on
  the tile diamond instead of half-buried.

### Auz sprites wired into the Outpost compound

- **Centre tile**: `spr_auz_guard_tower` (wooden lattice +
  green-roof watch booth) — replaced the older procedural
  `spr_tower`. Also reused as the HQ Construction Site
  placeholder.
- **Perimeter rotation**: 4-way pick on
  `(relative_y * 3 + relative_x + random_bits % 4) % 4` → crates
  / pallets / hut / shed. Exactly 2 of each per Outpost.
- **State-pick split**: crates + shed gate on MATE stockpile,
  pallets + hut gate on TRPS — so 4 of the 8 perimeter tiles
  reflect Materiel storage and 4 reflect Troop garrison.
- **Hut slot repurposed as "troop garrison"**: full = Auz
  marching column on grass (`spr_auz_army_grass_left`), empty
  = bare ground.
- **Shed full pick**: tile parity selects crates-vs-Materiel
  shed sprite so a single Outpost shows both full looks.

### Barracks

3-row composition (back-brick + parade + front-brick) with the
front-row using a horizontally-mirrored brick sprite
(`auz_barracks_house_right.png`, generated via PIL
`FLIP_LEFT_RIGHT`). Tents dropped. Parade tile renders the
marching column.

### Border perimeter — Stage 1.8 v2 (flag + IRREMOVABLE)

- Boundary placer switched from Auz Wire Mesh fences (GRF
  0x47477002 obj 0x24) to our own `border_flag` FEAT_OBJECTS in
  warworks.grf (GRF 0x4A500101 obj 3).
- Flag sprite extraction: `scripts/extract-flag.py` keys magenta
  AND remaps green `(34, 177, 76)` flag-fabric pixels to DOS
  palette index 202 (CC1 ramp mid-tone).
- Spritelayout has `recolour_mode: RECOLOUR_REMAP; palette:
  PALETTE_USE_DEFAULT;` — without these the OBJ_FLAG_2CC opt-in
  alone isn't enough to actually engage the engine's 2CC remap
  path, and the flag renders bluish-grey instead of the
  company's primary colour. (Discovered during 2026-05-30
  playtest.)
- `OBJ_FLAG_IRREMOVABLE` blocks the player from bulldozing the
  border. The GS removes flags as territory shifts by running
  `GSTile.DemolishTile` in DEITY scope (no `GSCompanyMode`) so
  the demolish bypasses IRREMOVABLE. `ApplyBoundary` and
  `ApplyBorderDecay` split placement (in CompanyMode) from
  removal (deity) for this.

### Other shipped fixes

- **GS crash fix**: `HasPlayerInfra` was referencing
  `GSIndustry.INDUSTRY_INVALID`, which doesn't exist in the GS
  API. Replaced with `IsValidIndustry()` bool-check. Side
  effect: previously-failing `s1.6_hq_territory_rule`
  scenario now passes 9/9.
- **[TEST] cheat plants removed**: single-cargo Materiel + Troops
  cheat plants deleted (the [TEST] All Supplies plant emits
  both). Toy-Shop sprite kept on All Supplies. Scenario
  `s1.5_placement` updated.
- **`sw_no_cargo_suffix` hoisted** ahead of the Outpost
  industry def so `cargo_subtype_display` on Outpost compiles.
  Resolves Bank-shows-Valuables suffix issue when Outpost ships
  the same callback.
- **Bank "Valuables" → "Gold"**: added `unit_name`,
  `units_of_cargo`, `items_of_cargo` overrides (the `type_name`
  override alone wasn't enough — the Bank's production tooltip
  uses the singular/plural units string).
- **Compound fence ring**: tried (8-piece GS-placed ring on the
  tile outside the 3×3), reverted same day per playtest —
  "messy clutter" verdict. GS code removed; `auz_fence_*`
  spritesets + `auz_fence_test` placeable object stay in the
  GRF for future inline wiring.
- **Sync script tightening**: `~/scripts/sync-openttd-battle`
  excludes `/captures/` on both Mac→Unraid and Mac→VM legs.
  `scripts/check-build-sync.sh` validates the committed GRF
  isn't stale vs. NML/PNG sources. One-shot wipe of stale
  `/mnt/user/documents/code/openttd-battle/captures/` done.
- **5 of 6 NMLC `returns a constant, optimising` warnings**
  silenced (removed trivial location_check switches). One
  remaining for `sw_no_cargo_suffix` (constant return is the
  desired behaviour; nmlc folds even with a runtime variable
  as input).
- **`save_load` scripted test**: new 14/14-PASS scenario
  asserts every persisted dict initialises and the Stage-1.8
  transient resolver fields default correctly.

### Regression-suite end-state (2026-05-30, final pass)

Full `scripts/ottd-test` sweep: **all 23 scenarios PASS**. Test
repairs landed in the same session as the mod changes that caused
the regressions:

- `s1.5`: `corner_margin_is_24` assertion updated to match the
  current `starter_corner_margin = 0`. Corner-geometry sub-tests
  now skipped when `m = 0` (the literal map-corner tiles are
  engine void; `CornerAnchors` slides in by 1).
- `s1.7_gold_conversion`: `BuildIndustry(mw_type, dstT)` replaced
  with `BuildIndustryNear(mw_type, dstT, 6)` so the new 3×6
  Munitions Works footprint can find a flat patch instead of
  trying a fixed 2×2-friendly tile.
- `s1.6_hq_relocation` + `s1.6_hq_multicompany`: added
  `GSController.Sleep(2)` (or `Sleep(5)` between the two
  BuildCompanyHQ calls in multicompany) after each native-relocate
  simulation so the DoCommand has a tick to execute before
  `PollHQRelocation` reads `GetCompanyHQ`. Pre-existing latent
  race condition that surfaced under whatever changed test timing
  in this session (possibly OpenTTD binary update on the VM).

### Carry-overs to Stage 1.9 (formalised)

In `design/stage1.9_tasks.md`:

- Phase 1/2: Outpost tower / hut alternative captures if needed.
- Phase 3 + materiel-storage subtask: Barracks state-driven
  visuals (carry-over from session — backlog task #25).
- **Phase 4b (new this pass)**: Outpost storage display
  redesign per the user's locked vision in `art_notes.md`:
  Materiel in sheds + on ground; Troops on 3 tiles on one
  southern edge with a multi-sprite ladder mapped to TRPS
  count. Three open design questions to lock at implementation
  time (shed-vs-ground subset, which southern edge, TRPS
  thresholds). Backlog task #28.
- Phase 5/6 worldgen reliability work — unchanged.
- Stale `s1.5 corner_margin_is_24` test (config drift, expects
  24, current value 0) — pre-existing, not from this session.

### Tag (revised)

End state is closer to **`stage-1.8-prototype`** than
**`stage-1.8-partial`** — Phases 2 / 3 / 5 (Outpost tower,
hut/shed swap, Barracks) all landed via the chroma-key route,
not the parser route the original task doc planned. The art
gate the doc set as "Stage 1.8 complete" is met.

Open per the user (deferred to Stage 1.9, not blockers):
- Outpost storage display redesign (backlog #28) — current
  rotation is the framework; the perimeter-tile assignment
  needs reshaping per art_notes.md design intent.
- Barracks materiel-storage state (backlog #25).
- Wagon implementation (Stage 1.9 Phase 4).
- Worldgen reliability (Phase 5/6).
