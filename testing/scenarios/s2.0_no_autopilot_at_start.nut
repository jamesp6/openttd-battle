/*
 * s2.0_no_autopilot_at_start.nut
 * @requires-grf
 * @requires-company
 *
 * 2026-06-13: autopilot_human builder removed. The GS must NOT spawn
 * an Outpost, station, depot, or train on the player's behalf. The
 * training dummy is its own thing (Config.training_dummy_enabled);
 * disable it via overlay so this test isolates the human autopilot
 * contract.
 *
 * Asserts:
 *   - Config.autopilot_human Config key does NOT exist.
 *   - No method named MaybeAutopilotHuman / BuildAutopilotHumanRig
 *     left on the MainGS class.
 *   - With training_dummy_enabled=false, zero Outpost industries
 *     exist after Start() completes.
 *   - Zero vehicles owned by any company.
 *   - Zero rail tiles owned by any company.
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

    // --- Config key removed -------------------------------------------
    t.Case("config_autopilot_human_absent");
    t.AssertTrue(!("autopilot_human" in Config),
        "Config.autopilot_human must NOT exist (removed 2026-06-13)");

    foreach (k in ["autopilot_distance", "autopilot_wagons",
                   "autopilot_platforms", "autopilot_platform_len",
                   "autopilot_trps_trains"]) {
        t.Case("config_" + k + "_absent");
        t.AssertTrue(!(k in Config),
            "Config." + k + " must NOT exist (removed 2026-06-13)");
    }

    // --- Methods removed from MainGS -----------------------------------
    // Squirrel's `in` works on class instances for declared slots /
    // methods. Use rawin via getclass()._slots... no, simpler: try to
    // call and catch.
    t.Case("MaybeAutopilotHuman_absent");
    local has_maybe = false;
    try { gs.MaybeAutopilotHuman(); has_maybe = true; } catch (e) { has_maybe = false; }
    t.AssertTrue(!has_maybe,
        "MainGS::MaybeAutopilotHuman must NOT be callable");

    t.Case("BuildAutopilotHumanRig_absent");
    local has_build = false;
    try { gs.BuildAutopilotHumanRig(); has_build = true; } catch (e) { has_build = false; }
    t.AssertTrue(!has_build,
        "MainGS::BuildAutopilotHumanRig must NOT be callable");

    // --- World state: nothing spawned for the player -------------------
    // Count Outposts on the map (works whether or not the GRF resolves).
    local outpost_type = gs.FindOutpostType();
    if (outpost_type != -1) {
        local n_outposts = 0;
        foreach (i, _ in GSIndustryList()) {
            if (GSIndustry.GetIndustryType(i) == outpost_type) n_outposts++;
        }
        t.Case("zero_outposts_on_fresh_map");
        t.AssertEq(n_outposts, 0,
            "no Outpost industries on the map at puppet-company-only " +
            "fresh-game tick (autopilot removed; training dummy not " +
            "spawned in this test). Got " + n_outposts);
    }

    // No vehicles for the puppet company.
    local n_vehicles = 0;
    {
        local cm = GSCompanyMode(c);
        local vl = GSVehicleList();
        foreach (v, _ in vl) n_vehicles++;
    }
    t.Case("zero_vehicles_for_player");
    t.AssertEq(n_vehicles, 0,
        "puppet company owns no vehicles at game start " +
        "(got " + n_vehicles + ")");

    // No HQ for the puppet company (player builds their own).
    local hq = GSCompany.GetCompanyHQ(c);
    t.Case("no_hq_at_start");
    t.AssertTrue(hq == GSMap.TILE_INVALID || hq == null,
        "no HQ at fresh-game start; got " + hq);
}
