/*
 * s2.2b_goals_day1_visible.nut
 * @requires-grf
 * @requires-company
 *
 * Backlog #114 — V1.12 port. SeedTerritoryGoalOnce must populate the
 * per-company Goals row on the first Tick that has cargo +
 * outpost_type + human_company resolved, BEFORE the first
 * ProcessMonthEnd. Player sees "Your territory: 0%" from day 1
 * instead of waiting ~9 months for grace to end.
 *
 * Idempotency: a second call must NOT reset territory_goal or
 * re-create the goal id (territory_goal_seeded gates it).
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

function RunTests(t) {
    local gs = MainGS();
    local c  = _wait_company(200);
    t.Case("company"); t.AssertNeq(c, GSCompany.COMPANY_INVALID, "puppet exists");
    if (c == GSCompany.COMPANY_INVALID) return;

    // Minimum GS state required by SeedTerritoryGoalOnce.
    gs.human_company           = c;
    gs.outpost_type            = gs.FindOutpostType();
    gs.territory_goals         = {};
    gs.territory_goal          = -1;
    gs.territory_goal_seeded   = false;
    gs.global_goal             = -1;
    gs.last_known_company_colour = {};

    t.Case("outpost_type_resolved");
    t.AssertNeq(gs.outpost_type, -1, "warworks GRF must be loaded");
    if (gs.outpost_type == -1) return;

    // First call seeds.
    gs.SeedTerritoryGoalOnce();
    t.Case("seeded_flag_set");
    t.AssertTrue(gs.territory_goal_seeded,
                 "territory_goal_seeded must flip true after first call");
    t.Case("goal_row_created");
    t.AssertTrue(c in gs.territory_goals,
                 "per-company goal entry must exist for human " + c);
    local first_gid = gs.territory_goals[c];
    t.AssertNeq(first_gid, -1, "goal id must be valid");

    // Second call must be a no-op.
    gs.SeedTerritoryGoalOnce();
    t.Case("idempotent_second_call");
    t.AssertEq(gs.territory_goals[c], first_gid,
               "second SeedTerritoryGoalOnce must NOT replace the goal id");

    // Missing human_company guards.
    local gs2 = MainGS();
    gs2.human_company = -1;
    gs2.outpost_type  = gs.outpost_type;
    gs2.territory_goals = {};
    gs2.territory_goal_seeded = false;
    gs2.SeedTerritoryGoalOnce();
    t.Case("guard_no_human");
    t.AssertTrue(!gs2.territory_goal_seeded,
                 "must NOT seed when human_company == -1");
}
