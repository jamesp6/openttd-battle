# Stage 1 — Next Steps Task List

> Self-contained worklist for picking up Stage 1 prototype in a new
> chat session. Stage 1 = single-player territory loop with placeholder
> art. Goal: prove the supply → territory → consequence loop is fun
> BEFORE building the industry chain, the second player, or any of the
> downstream mechanics.
>
> **Read first:** `CLAUDE.md` (codebase map + modding tiers),
> `design/concept.md` (full design with locked decisions and knobs).
>
> **Scope of Stage 1 (intentionally narrow):**
> - One human player. No second company, no AI opponent.
> - Placeholder cargo (vanilla `GOODS`) instead of Defense/Offense.
> - Fixed Outpost radius (20 tiles, not the dynamic formula yet).
> - No tier system, no Offense pulse, no pressure projection.
> - No HQ relocation, no time limit win, no surrender.
> - **What we ARE testing:** Outpost-as-industry with stockpile,
>   monthly consumption, fixed-radius territory drawn on the map,
>   demolition of player infrastructure when an Outpost depletes.
>
> Anything in `design/concept.md` that isn't in the list below is
> deliberately deferred to Stage 2 or later.

---

## Phase 0 — Repo prep

- [ ] Confirm `bun` / OpenTTD build toolchain works on this Mac.
      Build vanilla OpenTTD from `src/` once to bake the build dir.
      Commands:
      `cmake -S . -B build && cmake --build build -j`
      Run `./build/openttd` once to verify.
- [ ] Create directories:
      `mod/newgrf/` for the WepDep NewGRF source (NML).
      `mod/gs/` for the Game Script (Squirrel `.nut` files).
      `mod/build/` for generated `.grf` and `.tar` artifacts.
- [ ] Install NML compiler (`pip install nml` or via Homebrew).
      Verify with `nmlc --version`.
- [ ] Add a `mod/README.md` stub explaining the directory layout.

## Phase 1 — Outpost NewGRF (single industry, placeholder)

Reference: `CLAUDE.md` §13 Tier A, NML docs at
<https://newgrf-specs.tt-wiki.net/page/NML>.

- [ ] Create `mod/newgrf/outpost.nml` defining ONE custom industry:
      - Name: "Outpost"
      - Accepts cargo: `GOOD` (vanilla Goods — placeholder for
        Defense/Offense at Stage 1).
      - Produces nothing.
      - **Important flag:** set `IndustryBehaviour::ProdMultiHandling`
        (via the `prod_multiplier`-driven production callback path —
        see `CLAUDE.md` §13 Risk #2). Even though Stage 1 has fixed
        consumption, baking the flag in now means Stage 4's variable
        consumption rate will work without re-emitting the GRF.
      - Production callback: `subtract_input[GOOD] = 1`,
        `prod_level` defaults to 16. This gives a baseline monthly
        consumption when GS sets `prod_level`.
      - Sprite: any recognisable placeholder. A coloured cube,
        ASCII-art fort, or copy of the vanilla Factory sprite with
        a recolour is enough. Real art comes later.
- [ ] Compile to `mod/build/outpost.grf` with `nmlc outpost.nml`.
- [ ] Install the GRF into a local OpenTTD content folder for testing
      (`~/Documents/OpenTTD/newgrf/`).
- [ ] Manual test: start a vanilla game, enable the GRF, fund an
      Outpost, deliver Goods to it via a placeholder train route,
      confirm the `accepted.waiting` stockpile field accumulates.
      Verify via the in-game industry window and / or by reading
      saved game state.

## Phase 2 — Game Script skeleton (single-player territory loop)

Reference: `bin/game/compat_15.nut` (latest GS compat shim) and
`src/script/api/script_*.hpp` for the available API surface.

- [ ] Create `mod/gs/info.nut` declaring the GS:
      name, short_name, version, GetSetting handlers, etc.
      Minimum content per OpenTTD GS conventions.
- [ ] Create `mod/gs/main.nut` with the `MainGS extends GSController`
      class. Empty `Start()` and `Save()` / `Load()` for now.
- [ ] Tar the GS as `mod/build/outpost_gs.tar` and install to
      `~/Documents/OpenTTD/game/`.
- [ ] Verify the GS loads in-game (Settings → Game Script).

## Phase 3 — Territory system (the heart of Stage 1)

This is the work that proves the design. Build incrementally and
test each step.

- [ ] **Outpost discovery:** add a method on `MainGS` that scans all
      industries via `GSIndustryList`, filters by `GetIndustryType` to
      keep only our Outpost type, and stores their `IndustryID`s in a
      table. Run at game start and re-run each monthly tick (Outposts
      may have been demolished or newly built).
- [ ] **Fixed-radius territory data structure:** for Stage 1 the
      radius is hardcoded to 20 tiles. Build an in-memory map of
      `tile -> owning_company_id` by iterating each Outpost's tile
      and marking every tile within Manhattan distance 20 as owned
      by the Outpost's founder.
      - Note: Manhattan distance gives a diamond, Chebyshev gives a
        square. Concept doc said "~41×41 square" so use Chebyshev
        (`max(abs(dx), abs(dy)) <= 20`).
      - Conflict resolution: at Stage 1 there's only one company, so
        no conflict. Punt overlap rules to Stage 2.
- [ ] **Monthly consumption:** at each monthly tick, for every
      Outpost, decrement its stockpile by the fixed Stage 1 demand
      (start with `2` units/month — tune to feel). Mechanism:
      `GSIndustry.SetProductionLevel(industry, X)` where X gates the
      `subtract_input` in the NewGRF callback. Stage 1 X is fixed.
      Verify the stockpile actually decreases in-game.
- [ ] **Depletion detection:** at each monthly tick, after
      consumption, check each Outpost's `GetStockpiledCargo`. If
      zero, mark the Outpost as depleted.
- [ ] **Depletion → territory loss:** when an Outpost depletes,
      remove its tiles from the territory map. Tiles flipped to
      neutral (since only one company exists at Stage 1).
- [ ] **Cascade demolition:** for every tile that just flipped out
      of the player's territory, demolish player infrastructure on
      it. Mechanism: `GSCompanyMode(player_company_id)` scope +
      `GSTile.DemolishTile` / `GSRail.RemoveRail` /
      `GSStation.RemoveStation` / `GSRoad.RemoveRoad` as
      appropriate. Verified path — see `CLAUDE.md` §13.
      - Industries other than Outposts persist (concept doc rule).
- [ ] **Outpost itself:** when an Outpost depletes, demolish its
      own tile too via the same impersonation path.
- [ ] **Stage 1 victory condition:** since this is single-player
      with no opponent, victory is by player choice (sandbox feel)
      OR by reaching a target tile-count claimed (e.g. 50% of map).
      For prototype, use a console command or a Story Page button
      to "claim victory" manually. Real win conditions are Stage 2+.

## Phase 4 — At-a-glance feedback

Concept doc requires the player to read battlefield state from the
map without opening windows. Minimal viable version for Stage 1:

- [ ] **Stockpile sprite variants:** in `outpost.nml`, define 3-4
      sprite variants keyed to stockpile ratio (full / half /
      critical / about-to-collapse). Use a NewGRF `random_switch`
      driven by `var(0x40)` or similar reading the industry's own
      `accepted.waiting` value. The sprite changes automatically as
      cargo accumulates / depletes.
- [ ] **Border visualisation:** for Stage 1 a placeholder is fine.
      Two viable options:
      - Cheap: GS places signs (`GSSign.BuildSign`) on perimeter
        tiles each month. Recompute and replace each tick.
      - Better: define a custom NewGRF object ("border marker") in
        `outpost.nml`, have the GS place these on perimeter tiles.
      Start with signs (cheap), upgrade to objects if time permits.
- [ ] **Newspaper on depletion:** call `GSNews.Create` with an
      `NT_GENERAL` message naming the lost Outpost and the lost
      tile count. Provides the "confirmation event" per concept doc.

## Phase 5 — Playtest the core loop

Once the above works, the actual point of Stage 1 is to play it.

- [ ] Generate a 256×256 no-water map. Place an HQ in a corner. Use
      the GS to spawn one starter Outpost adjacent to the HQ with
      full placeholder stockpile (mimic the Stage 1-with-design
      starter conditions).
- [ ] Play through a sandbox: build rail to nearby vanilla industries,
      deliver Goods to the Outpost, expand by funding new Outposts.
      Watch what happens when you cut off a route.
- [ ] **The question Stage 1 must answer:** is the
      supply → territory → demolition loop fun? Specifically:
      - Does losing an Outpost feel meaningful?
      - Is the player engaged moment-to-moment, or staring at trains?
      - Is the monthly-tick cadence right?
      - Does the territory visualisation read clearly?
- [ ] Write findings to `design/stage1_playtest_notes.md`. Either
      proceed to Stage 2, or refactor Stage 1 before going further.

## Phase 6 — Hand-off prep for Stage 2

- [ ] Tag the working Stage 1 build in git (`stage-1-prototype`).
- [ ] Update `design/concept.md` open questions with anything that
      changed during Stage 1 playtest.
- [ ] Confirm Stage 2 spike plan from `design/concept.md` §6 is
      still the right next move (cross-company tile flip, verified
      in `CLAUDE.md` §13 Risk #1 but never exercised on a real map
      against a real second company).

---

## Reference index for the new session

| Doc | What's in it |
|---|---|
| `CLAUDE.md` | Codebase map. §13 = modding tier verdict + verified risk audit. |
| `design/concept.md` | Full design. §11 = locked decisions. §14 = open questions. §13 = parked ideas. |
| `design/stage1_tasks.md` | This file. |
| `src/script/api/` | Game Script API surface. ~70 `script_*.hpp` files. |
| `bin/game/compat_15.nut` | Latest GS API shim — useful documentation of what each verb does. |
| `src/newgrf_industries.cpp` | Industry production callback handling. Reference for the `ProdMultiHandling` path. |
| `src/industry.h` | Industry struct, `AcceptedCargo::waiting`, `prod_level` field. |

## What is intentionally NOT in Stage 1

Just to keep the scope honest:

- Second company / AI opponent (Stage 2).
- Cross-company tile flip / scorched-earth (Stage 2).
- Defense + Offense two-cargo split (Stage 3 art pass + Stage 4 logic).
- Dynamic radius from Offense/Defense formulas (Stage 4).
- Outpost build cost in Defense cargo + construction site (Stage 4).
- HQ relocation (post-Stage 4).
- Surrender, disconnect grace, multiplayer lobby (Stage 4+).
- Border visualisation upgrade to NewGRF objects (Stage 5 polish).
- Animations, fog of war (Stage 5).
