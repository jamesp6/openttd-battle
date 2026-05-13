# Stage 1 — Phase 1 integration test checklist

Verifies that `outpost.grf` and `outpost_gs.tar` load cleanly, that the
Game Script can see the NewGRF-defined Outpost industry, that
coordinates line up between the two, and that the vanilla cargo-accept
path works against the new industry.

Anything that fails here points at a specific integration seam — see
the "if it fails" notes under each step.

---

## Prereqs (already done — verify only)

- [ ] `mod/build/outpost.grf` exists.
      Check: `ls -la mod/build/outpost.grf` → ~631 bytes.
- [ ] `mod/build/outpost_gs.tar` exists.
      Check: `ls -la mod/build/outpost_gs.tar` → ~6 KB.
- [ ] GRF installed: `~/Documents/OpenTTD/newgrf/outpost.grf` present.
- [ ] GS installed: `~/Documents/OpenTTD/game/outpost_gs.tar` present.
- [ ] OpenTTD binary builds and launches: `./build/openttd --help`
      returns the usage screen.

If any prereq is missing, re-run the compile + install steps from
`mod/README.md` before continuing.

---

## Launch sequence

- [ ] Start OpenTTD: `./build/openttd`
- [ ] From the main menu, open **Game Options → Difficulty → NewGRF
      Settings** (or whichever path the current build uses — newer
      OpenTTD also exposes it from the new-game configuration screen).
- [ ] Move **"Battle mod — Outpost (Stage 1 placeholder)"** from the
      inactive list to the active list. Apply.
      - ✅ Pass: GRF appears in the active list with no red error icon.
      - ❌ Fail: GRF missing → it's not in `~/Documents/OpenTTD/newgrf/`,
        re-copy.
      - ❌ Fail: red error icon → click "View parameters" / inspect the
        warning. Most likely cause is a deprecation that became an
        error in this branch's version. Report the exact text.
- [ ] Open **Game Script** settings; select
      **"Outpost (Battle mod — Stage 1)"**. Leave defaults. Apply.
      - ✅ Pass: selected GS appears as the active one.
      - ❌ Fail: GS not listed → `outpost_gs.tar` missing or malformed.
        Re-tar from `mod/gs/`.

---

## New game

- [ ] Start a new game: **Temperate** climate, **256×256** map, default
      industries / towns / dates. Single human player (no AI).
- [ ] As soon as the world loads, open **Console** (default backtick `).
      Look for lines like:
      ```
      [Game Script] Outpost GS: Start()
      [Game Script] Outpost industry type id = N
      ```
      where N is some small integer (the dynamically allocated type ID).
      - ✅ Pass: both lines present.
      - ❌ Fail: only `Start()` printed, then
        `Outpost industry type not found` →
        the GS can't find the industry. The NewGRF probably loaded but
        the name string didn't reach the API as "Outpost" — check
        `mod/newgrf/lang/english.lng` `STR_IND_OUTPOST` value.
      - ❌ Fail: nothing printed at all → GS didn't start. Check
        Game Script Settings shows it as the active script, or look
        for a panic message in the console.

---

## Fund an Outpost

- [ ] Open **Industries → Fund new industry** (the toolbar icon or
      keyboard shortcut). Outpost should appear in the list of fundable
      industries.
      - ✅ Pass: "Outpost" is in the list.
      - ❌ Fail: not in the list → `prob_in_game` / `prob_map_gen` are 0
        as intended, but the funding-window predicate might also need
        a non-zero fund cost. Check `fund_cost_multiplier` is set
        (currently 80).
- [ ] Fund one Outpost on a flat patch of land, away from towns, away
      from the map edge (need 20 tiles of clearance in every
      direction).
      - ✅ Pass: Outpost is placed; tiles look like a normal Factory
        (this is expected — we substituted Factory's sprites).

---

## Verify GS reaches the Outpost

After funding, wait a few seconds and re-check the console.

- [ ] Console should print:
      ```
      [Game Script] Outpost N: placed M perimeter signs
      ```
      where M should be close to 160 (perimeter of a 41×41 square is
      4 × 40 = 160; deduct any signs that fell off the map edge or
      landed on invalid tiles, e.g. water).
      - ✅ Pass: M is between 120 and 160.
      - ❌ Fail: line never printed → `DrawAllPerimeters` wasn't called
        for the new Outpost. Note that Stage 1 only runs the draw pass
        once at `Start()`; an Outpost funded *after* that pass won't
        get signs until we add a tick loop in Phase 3.
        **Workaround for this test:** save the game, exit to main
        menu, re-load the save. `Start()` re-runs on load and should
        catch the existing Outpost.

- [ ] Visual check: zoom out to "8x" or "16x". A diamond-edged square
      ring of `.`-signs should be visible around the Outpost.
      - ✅ Pass: square ring, roughly 41 tiles per side, centred on
        the Outpost tile.
      - ❌ Fail: ring is a diamond shape → my Chebyshev/Manhattan logic
        is inverted; the design spec wants Chebyshev (square). Report
        and I'll flip the `_max` for `+` in `main.nut`.
      - ❌ Fail: signs scattered all over the map → coordinate frame
        mismatch between `GSMap.GetTileX/Y` and `GSMap.GetTileIndex`.
        Should not happen but flag it.

---

## Verify the cargo-accept path

- [ ] Build a station adjacent to the Outpost. Confirm the station's
      "Accepted cargo" tooltip lists **Goods**.
      - ✅ Pass: Goods listed.
      - ❌ Fail: cargo not accepted → the `cargo_types` /
        `accept_cargo("GOOD")` mapping in `outpost.nml` didn't survive
        compilation. Check the GRF's industry definition in-game via
        the industry chain window.

- [ ] Use cheats (or a money-fund hack: **Options → Cheats → Money**)
      to lay rail from any existing town with a Goods-producing
      industry (typically a Factory) to the Outpost. Run one train
      delivering Goods.
      - ✅ Pass: Goods unload at the Outpost station and disappear
        (they're consumed/stockpiled). Open the **Outpost industry
        window** — the "Waiting" / stockpile field should show a
        non-zero number that climbs with each delivery.
      - ❌ Fail: Goods stay in the station, never consumed → station
        isn't connected to the Outpost's accept tiles. Move the
        station closer.
      - ❌ Fail: Goods disappear but stockpile stays at zero → the
        production callback is consuming them every cycle (cb 0x29B
        fires every 256 ticks). Disconnect the train and wait — if
        stockpile goes up while disconnected this rules out the cb;
        otherwise the cb is consuming faster than deliveries arrive.

---

## Verify it doesn't auto-close

- [ ] Stop all deliveries. Speed time up (fast-forward, default `Tab`).
      Let several in-game years pass.
      - ✅ Pass: Outpost is still there. (Concept doc requires the GS
        to handle depletion, not the vanilla closure timer.
        `life_type: IND_LIFE_TYPE_PROCESSING` should suppress
        auto-close.)
      - ❌ Fail: Outpost is auto-demolished with a "closed down"
        newspaper article → `life_type` didn't take effect. Switch to
        `IND_LIFE_TYPE_BLACK_HOLE` and retry.

---

## Pass criteria (Phase 1 complete)

All of:

- [ ] NewGRF loads with no error icons.
- [ ] GS starts and finds the Outpost industry type by name.
- [ ] Outpost is fundable.
- [ ] Perimeter signs appear in a square ring of ~160 signs.
- [ ] Goods deliveries cause the Outpost stockpile to climb.
- [ ] Outpost survives a multi-year drought without auto-closing.

If all six pass, Phase 1 is done and we move on to Phase 3 (territory
tracking + monthly consumption + cascade demolition). Phase 2 is
implicitly done since the GS skeleton already exists.

---

## What to record

Write a short note back in this format:

```
NewGRF load: pass/fail [notes]
GS start:    pass/fail [notes]
Fundable:    pass/fail [notes]
Signs:       pass/fail [count seen]
Stockpile:   pass/fail [highest number reached]
No autoclose: pass/fail [years survived]
```

That's enough for me to either green-light Phase 3 or fix whichever
seam is broken.
