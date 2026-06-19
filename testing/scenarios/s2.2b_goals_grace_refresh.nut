/*
 * s2.2b_goals_grace_refresh.nut
 * @requires-grf
 * @requires-company
 *
 * Backlog #116 — V1.12 port. ProcessMonthEnd's in-grace branch must
 * refresh the Goals window each month so the per-company %
 * climbs as Outposts stock up. Pre-2.2B the branch short-circuited
 * with "no victory check this month" and the territory % stayed
 * frozen at the SeedTerritoryGoalOnce day-1 value for the full
 * 9-month grace window.
 *
 * Contract: CheckVictory in grace builds the shares array from
 * ownership_matrix + company_founding and calls UpdateTerritoryGoal,
 * which creates (or SetText's) the per-company Goals entry. The
 * win-test inside CheckVictory short-circuits at
 * winner_ratio < target so no false victory fires at 0%.
 *
 * Asserts:
 *   - territory_goals[c] populated after a grace CheckVictory call.
 *   - global_goal populated too.
 *   - Re-running with a higher pct does not throw and keeps the
 *     same goal id (SetText path, not New).
 */
require("modgs.nut");

function _wait_company(max_polls) {
    for (local i = 0; i < max_polls; i++) {
        for (local c = 0; c < 8; c++) {
            if (GSCompany.ResolveCompanyID(c) != GSCompany.COMPANY_INVALID) return c;
        }
        GSController.Sleep(10);
    }
    return GSCompany.COMPANY_INVALID;
}

function _at(x, y) { return GSMap.GetTileIndex(x, y); }

function RunTests(t) {
    local gs = MainGS();
    local c = _wait_company(200);
    t.Case("company"); t.AssertNeq(c, GSCompany.COMPANY_INVALID, "puppet exists");
    if (c == GSCompany.COMPANY_INVALID) return;

    // Minimum GS state CheckVictory + UpdateTerritoryGoal touch.
    gs.human_company             = c;
    gs.company_founding          = {};
    gs.company_founding[c]       <- GSDate.GetCurrentDate();
    gs.ownership_matrix          = {};
    gs.victory_achieved          = false;
    gs.territory_goals           = {};
    gs.territory_goal            = -1;
    gs.territory_goal_seeded     = true;       // skip SeedTerritoryGoalOnce
    gs.global_goal               = -1;
    gs.last_known_company_colour = {};
    gs.outpost_type              = gs.FindOutpostType();
    gs.defense_cargo             = gs.FindDefenseCargo();

    t.Case("outpost_type_resolved");
    t.AssertNeq(gs.outpost_type, -1, "warworks GRF must be loaded");
    if (gs.outpost_type == -1) return;

    // --- Phase A: zero-tile state -----------------------------------
    // Empty ownership_matrix → company holds 0 tiles → 0%. CheckVictory
    // must create the per-company + global Goals rows.
    t.Case("grace_check_no_throw_empty");
    local threw = false;
    try { gs.CheckVictory(); }
    catch (e) { threw = true; GSLog.Warning("threw: " + e); }
    t.AssertTrue(!threw,
                 "CheckVictory must not throw with empty ownership_matrix");

    t.Case("per_company_goal_seeded_in_grace");
    t.AssertTrue(c in gs.territory_goals,
                 "territory_goals[" + c + "] must be populated after " +
                 "a grace CheckVictory call");
    local first_gid = gs.territory_goals[c];
    t.AssertNeq(first_gid, -1, "per-company goal id must be valid");

    t.Case("global_goal_seeded_in_grace");
    t.AssertNeq(gs.global_goal, -1,
                "global goal id must be populated after grace CheckVictory");
    local first_global = gs.global_goal;

    t.Case("victory_not_achieved_at_zero");
    t.AssertTrue(!gs.victory_achieved,
                 "victory must NOT fire at 0% territory");

    // --- Phase B: simulate stocked Outposts owning some tiles -------
    // Hand-populate ownership_matrix with a handful of tiles to push
    // the share above 0%. CheckVictory's UpdateTerritoryGoal must
    // SetText the EXISTING goal id, not create a new one.
    for (local x = 60; x < 70; x++) {
        for (local y = 60; y < 70; y++) {
            gs.ownership_matrix[_at(x, y)] <- c;
        }
    }
    t.Case("grace_check_no_throw_with_tiles");
    threw = false;
    try { gs.CheckVictory(); }
    catch (e) { threw = true; GSLog.Warning("threw: " + e); }
    t.AssertTrue(!threw,
                 "CheckVictory must not throw with populated " +
                 "ownership_matrix");

    t.Case("goal_id_stable_across_calls");
    t.AssertEq(gs.territory_goals[c], first_gid,
               "per-company goal id must stay the same — second call " +
               "must SetText not New");
    t.AssertEq(gs.global_goal, first_global,
               "global goal id must stay the same — second call must " +
               "SetText not New");

    t.Case("victory_still_not_achieved_at_low_pct");
    t.AssertTrue(!gs.victory_achieved,
                 "100 tiles is well under the 60% threshold; victory " +
                 "must not fire");
}
