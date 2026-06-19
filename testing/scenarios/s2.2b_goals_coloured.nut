/*
 * s2.2b_goals_coloured.nut
 * @requires-grf
 * @requires-company:2
 *
 * Backlog #112, #113 — V1.12 port. UpdateTerritoryGoal renders the
 * company-name segment in the company's livery colour using SCC_*
 * control codes, terminated with SCC_BLACK. Same pattern applies to
 * the global tab's leader segment.
 *
 * Direct text inspection is not exposed via the GS API (GSGoal has
 * SetText but no GetText). Instead we exercise the BUILDER paths:
 * the function constructs `txt = scc + name_part + SCC_BLACK + ...`
 * and the SCC_* / _ColourSCC helpers must be reachable. The contract
 * we can pin in-process is:
 *   1. SCC_BLACK constant exists with the V1.12 codepoint.
 *   2. _ColourSCC returns one of the SCC_* constants for valid ids
 *      and SCC_WHITE for out-of-range.
 *   3. UpdateTerritoryGoal runs without throwing for a multi-company
 *      shares array (regression: any miswired colour helper would
 *      throw on .CompanyColourId).
 */
require("modgs.nut");

function _wait_company_count(n, max_polls) {
    for (local i = 0; i < max_polls; i++) {
        local found = [];
        for (local c = 0; c < 15; c++) {
            if (GSCompany.ResolveCompanyID(c) != GSCompany.COMPANY_INVALID) {
                found.append(c);
            }
        }
        if (found.len() >= n) return found;
        GSController.Sleep(10);
    }
    return [];
}

function RunTests(t) {
    // --- Sub-test 1: SCC_BLACK constant exists -----------------------
    t.Case("scc_black_defined");
    t.AssertEq(SCC_BLACK, "\xEE\x81\x81",
               "SCC_BLACK must be U+E041 UTF-8 (V1.12)");

    // --- Sub-test 2: _ColourSCC valid ids return non-empty ------------
    for (local i = 0; i < 16; i++) {
        t.Case("colour_scc_id_" + i);
        local s = _ColourSCC(i);
        t.AssertTrue(s.len() == 3,
                     "_ColourSCC(" + i + ") must return a 3-byte SCC " +
                     "code (got len=" + s.len() + ")");
    }
    t.Case("colour_scc_out_of_range");
    t.AssertEq(_ColourSCC(99), SCC_WHITE,
               "_ColourSCC(out-of-range) must fall back to SCC_WHITE");

    // --- Sub-test 3: UpdateTerritoryGoal multi-company shapes ---------
    local companies = _wait_company_count(2, 200);
    t.Case("two_companies_present");
    t.AssertTrue(companies.len() >= 2,
                 "two puppet companies exist (got " + companies.len() + ")");
    if (companies.len() < 2) return;

    local gs = MainGS();
    gs.human_company           = companies[0];
    gs.territory_goals         = {};
    gs.territory_goal          = -1;
    gs.territory_goal_seeded   = false;
    gs.global_goal             = -1;
    gs.last_known_company_colour = {};

    local shares = [
        { company = companies[0], pct = 12, tiles = 100 },
        { company = companies[1], pct = 34, tiles = 200 },
    ];

    t.Case("update_territory_goal_multi_co");
    local threw = false;
    try {
        gs.UpdateTerritoryGoal(shares, 25);
    } catch (e) {
        threw = true;
        GSLog.Warning("UpdateTerritoryGoal threw: " + e);
    }
    t.AssertTrue(!threw,
                 "UpdateTerritoryGoal must not throw under multi-company shares");
    t.Case("goal_rows_created_per_company");
    t.AssertTrue(companies[0] in gs.territory_goals,
                 "row for company " + companies[0]);
    t.AssertTrue(companies[1] in gs.territory_goals,
                 "row for company " + companies[1]);
    t.Case("global_goal_created");
    t.AssertNeq(gs.global_goal, -1,
                "global goal id must be set after UpdateTerritoryGoal");
}
