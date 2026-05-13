/*
 * config.nut — Stage 1 tunables for the Battle mod GS.
 *
 * Edit values in this file, then rebuild the GS tar and reinstall:
 *
 *     cd mod/gs && tar -cf ../build/outpost_gs.tar *.nut
 *     cp mod/build/outpost_gs.tar ~/Documents/OpenTTD/game/
 *     (Windows: copy via Explorer to %USERPROFILE%\Documents\OpenTTD\game\)
 *
 * OpenTTD must be fully restarted to pick up changes (quitting to
 * main menu is not enough). The new values take effect on the next
 * new game.
 *
 * --- What is tunable here ---
 * Anything in this table is runtime / GS-controlled. Values that
 * live in the NewGRF (compile-time) are noted below for reference
 * but cannot be edited here — see mod/newgrf/outpost.nml.
 *
 * --- What lives in outpost.nml (recompile-only) ---
 *   fund_cost_multiplier   : Outpost fund price. Currently 0 (free).
 *   substitute             : Industry visual template (Factory).
 *   life_type              : IND_LIFE_TYPE_PROCESSING (no auto-close).
 *   map_colour             : Minimap colour (194 = red).
 */

Config <- {

    // ---------------------------------------------------------------
    // Player economy
    // ---------------------------------------------------------------

    // One-off cash bonus granted to the human player at game start.
    // Default OpenTTD start is ~£100,000 with the standard loan.
    // 10_000_000 = £10M, comfortable for testing without running out.
    starter_cash_bonus = 10000000,

    // ---------------------------------------------------------------
    // Territory
    // ---------------------------------------------------------------

    // Chebyshev radius around each Outpost. Stage 1 design value is
    // 20 (gives a 41x41 square). Lower values = faster sign placement
    // during testing; higher = more dramatic territory.
    territory_radius = 20,

    // Character (or short string) used for perimeter signs.
    // A single character keeps the sign tiles uncluttered.
    sign_character = ".",

    // ---------------------------------------------------------------
    // Logging
    // ---------------------------------------------------------------

    // Set true for per-tile / per-Outpost log lines, false for terse.
    verbose_logging = true,

};
