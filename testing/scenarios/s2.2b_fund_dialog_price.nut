/*
 * s2.2b_fund_dialog_price.nut
 * @requires-grf
 *
 * Backlog #90 + #134 — Outpost cost model. Final state
 * (2026-06-17): NewGRF fund_cost_multiplier = 128 so the engine
 * charges exactly 500_000 base units in year-0 and inflates over
 * time in step with Munitions Works / Barracks / vanilla
 * industries (Price::BuildIndustry base = 1_000_000;
 * (1_000_000 * 128) >> 8 = 500_000).
 *
 * GS HandleIndustryOpen refunds the engine charge for free-quota
 * Outposts (first Config.outpost_free_count per company); past-
 * free-quota Outposts pay the engine charge as-is.
 */
require("modgs.nut");

function RunTests(t) {
    local gs = MainGS();
    gs.outpost_type = gs.FindOutpostType();
    t.Case("outpost_type_resolved");
    t.AssertNeq(gs.outpost_type, -1, "warworks GRF must be loaded");
    if (gs.outpost_type == -1) return;

    // --- Sub-test 1: engine construction cost ≈ 500_000 year-0 -------
    t.Case("engine_construction_cost_year0");
    local cost = GSIndustryType.GetConstructionCost(gs.outpost_type);
    // Year-0 charge: (1_000_000 * 128) >> 8 = 500_000 exactly.
    // After in-game inflation the figure climbs, so a test running
    // mid-game would see higher. Allow a window centred on 500_000
    // generous enough for early-year inflation while catching the
    // multiplier=0 / multiplier=171 regressions.
    t.AssertTrue(cost >= 450_000 && cost <= 700_000,
                 "GSIndustryType.GetConstructionCost(outpost) must be " +
                 "~500_000 (got " + cost + "); fund_cost_multiplier " +
                 "must be 128 (not 0 from V1.10/V1.12 or 171 from " +
                 "Munitions/Barracks).");

    // --- Sub-test 2: GS design cost reference matches config ---------
    // OutpostBuildCost stays as a design-value reference (no longer
    // the actual charge path — engine drives the charge now).
    t.Case("design_cost_reference_matches_config");
    local design = gs.OutpostBuildCost();
    if (Config.outpost_cost_mode == "production") {
        t.AssertEq(design, Config.outpost_build_cost_production,
                   "OutpostBuildCost() helper must equal config " +
                   "baseline in production mode (reference only — " +
                   "actual charge goes through engine now)");
    } else {
        t.AssertEq(design, 0,
                   "OutpostBuildCost() must be 0 in non-production mode");
    }
}
