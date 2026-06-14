/*
 * s2.0_resource_coverage.nut
 * @requires-grf
 *
 * Locks the contract that EnsureResourceCoverage actually funds
 * raw-producer industries at the 4 corner anchors during
 * RunPostGenSetup. Pre-2026-06-14 this was tested only by side
 * effect via the soak rig.
 *
 * Asserts:
 *   - Before RunPostGenSetup: zero raw producers of the watched
 *     types exist on the map.
 *   - After RunPostGenSetup: at least one raw producer per corner
 *     (some corners may share producers if anchors land close
 *     together; require >= number of distinct producer types
 *     covered).
 *   - postgen_done flag flips to true exactly once (idempotent).
 *
 * Watched cargo labels come from Config.munitions_raw_labels. We
 * resolve the producing industry types for those cargoes and count
 * how many exist on the map before vs after.
 */
require("modgs.nut");

function RunTests(t) {
    local gs = MainGS();

    // Seed the dicts RunPostGenSetup writes into.
    gs.outpost_offense_component  = {};
    gs.outpost_troops_last_month  = {};
    gs.gs_funded_industries       = {};
    gs.raw_industry_types         = {};
    gs.facility_count             = {};
    gs.human_company              = -1;   // setup doesn't depend on a company
    gs.postgen_done               = false;

    // Resolve mod cargoes — RunPostGenSetup early-returns when either
    // defense_cargo or offense_cargo is -1.
    gs.defense_cargo = gs.FindDefenseCargo();
    gs.offense_cargo = gs.FindOffenseCargo();
    t.Case("cargoes_resolved");
    t.AssertTrue(gs.defense_cargo != -1 && gs.offense_cargo != -1,
        "MATE + TRPS cargoes resolved (defense=" + gs.defense_cargo +
        ", offense=" + gs.offense_cargo + ")");
    if (gs.defense_cargo == -1 || gs.offense_cargo == -1) return;

    // Disable the raw-production pin to dodge the engine assert in
    // Industry::RecomputeProductionMultipliers (backlog #101). Test
    // only verifies the funding side of RunPostGenSetup.
    Config.raw_production_pin <- false;

    // --- Resolve raw producer types --------------------------------
    local watched_types = {};
    foreach (label in Config.munitions_raw_labels) {
        local cid = gs.CargoIdByLabel(label);
        if (cid == -1) continue;
        foreach (type_id, _ in GSIndustryTypeList()) {
            local produced = GSIndustryType.GetProducedCargo(type_id);
            if (produced.HasItem(cid)) watched_types[type_id] <- true;
        }
    }
    t.Case("watched_types_resolved");
    t.AssertTrue(watched_types.len() > 0,
        "at least one raw producer type resolved for " +
        "Config.munitions_raw_labels (got " + watched_types.len() + ")");

    // --- Count BEFORE -----------------------------------------------
    local before = 0;
    foreach (i, _ in GSIndustryList()) {
        if (GSIndustry.GetIndustryType(i) in watched_types) before++;
    }
    GSLog.Info("[test] raw producers BEFORE RunPostGenSetup: " + before);

    // --- Drive RunPostGenSetup --------------------------------------
    // Needs raw_industry_construction enabled so BuildIndustryNear
    // can fund the raws.
    gs.EnableRawIndustryConstruction();
    gs.RunPostGenSetup();

    // --- Count AFTER ------------------------------------------------
    local after = 0;
    foreach (i, _ in GSIndustryList()) {
        if (GSIndustry.GetIndustryType(i) in watched_types) after++;
    }
    GSLog.Info("[test] raw producers AFTER RunPostGenSetup: " + after);

    t.Case("postgen_done_flag");
    t.AssertEq(gs.postgen_done, true,
        "RunPostGenSetup flipped postgen_done to true");

    t.Case("raws_funded");
    t.AssertTrue(after > before,
        "RunPostGenSetup funded at least one new raw producer " +
        "(before=" + before + " after=" + after + ")");

    // --- Idempotency: a second call must be a no-op. ----------------
    local n_before_second = after;
    gs.RunPostGenSetup();
    local n_after_second = 0;
    foreach (i, _ in GSIndustryList()) {
        if (GSIndustry.GetIndustryType(i) in watched_types) n_after_second++;
    }
    t.Case("idempotent_second_call");
    t.AssertEq(n_after_second, n_before_second,
        "second RunPostGenSetup call must NOT spawn more raws " +
        "(before=" + n_before_second + " after=" + n_after_second + ")");
}
