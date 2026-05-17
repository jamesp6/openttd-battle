/*
 * config.nut — Stage 1 tunables for the Battle mod GS.
 *
 * Edit values in this file. If running from a loose folder (the
 * recommended setup for testing), the changes apply next launch.
 *
 * If running from a tar, rebuild and reinstall first:
 *     cd mod/gs && tar -cf ../build/outpost_gs.tar *.nut
 *     cp mod/build/outpost_gs.tar ~/Documents/OpenTTD/game/
 *
 * OpenTTD must be fully restarted to pick up changes. New values
 * apply at the next new game.
 *
 * --- What is tunable here ---
 * Anything in this table is runtime / GS-controlled. Values that
 * live in the NewGRF (compile-time) are noted below for reference
 * but cannot be edited here — see mod/newgrf/outpost.nml.
 *
 * --- What lives in outpost.nml (recompile-only) ---
 *   fund_cost_multiplier  : Outpost fund price. Currently 0 (free).
 *   substitute            : Industry visual template (Factory).
 *   life_type             : IND_LIFE_TYPE_PROCESSING (no auto-close).
 *   map_colour            : Minimap colour (194 = red).
 *   produce_256_ticks     : Consumes 1 GOOD per ~256 ticks (~8/month).
 */

Config <- {

    // ---------------------------------------------------------------
    // Player economy
    // ---------------------------------------------------------------

    // One-off cash bonus granted to the human company at game start
    // (on ET_COMPANY_NEW). Default OpenTTD start is ~£100,000 with
    // the standard loan; 10_000_000 = £10M.
    starter_cash_bonus = 10000000,

    // ---------------------------------------------------------------
    // Territory
    // ---------------------------------------------------------------

    // Chebyshev radius around each Outpost. Stage 1 design value is
    // 20 (41x41 square).
    territory_radius = 20,

    // Character (or short string) used for the body of a perimeter
    // sign. The actual sign text is prefixed with an SCC colour
    // code (e.g. SCC_RED) so the dot inherits the owning company's
    // primary livery colour.
    sign_character = ".",

    // Maximum decay TTL, in weeks, for a perimeter sign that is no
    // longer on the boundary of the controlled territory. Each
    // obsolete sign is assigned a random TTL between 1 and this
    // value; one tick (= 1 game week) later that TTL counts down,
    // and the sign vanishes when it hits zero. Gives the border a
    // "fading out" feel when an Outpost depletes or is destroyed
    // instead of all the signs disappearing at once. Default 8 ≈ a
    // two-month soft fade.
    border_sign_decay_weeks_max = 8,

    // ---------------------------------------------------------------
    // Stage 1 enforcement
    // ---------------------------------------------------------------

    // Number of in-game months from company founding during which no
    // enforcement runs (no demolition, no depletion checks). Lets the
    // player set up an Outpost and supply line without being killed
    // by the rules before they understand them.
    grace_months = 6,

    // ---------------------------------------------------------------
    // Victory
    // ---------------------------------------------------------------

    // Fraction of buildable map tiles the player must claim (cover
    // with stocked Outpost territory) to trigger Stage 1 victory.
    // 0.5 = 50%. Stage 1 has only the human company so this is
    // essentially "dominate half the map". Stage 2+ replaces this
    // with a competitive condition.
    victory_tile_ratio = 0.5,

    // ---------------------------------------------------------------
    // Logging
    // ---------------------------------------------------------------

    // Set true for per-tile / per-Outpost log lines, false for terse.
    verbose_logging = true,

};
