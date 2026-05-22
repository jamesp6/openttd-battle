/*
 * s1.3.nut — Stage 1.3 build-cost, refund, terraform-budget invariants.
 * Source: design/stage1.3_tasks.md (vanilla-flow funding, build cost,
 * 50% demolition refund, engine terraform rate-limit).
 *
 * Tests real mod code, no live state needed:
 *   - MainGS::OutpostBuildCost (mode-driven; 0 in testing, 100k in prod)
 *   - 50% refund derivation from the single source of truth
 *   - Config terraform rate-limit constants
 *
 * Mutating Config.outpost_cost_mode here is safe: process-per-test
 * isolation means it cannot leak to another scenario. Restored anyway.
 *
 * NOTE: flat-3x3-footprint rejection, scaffolding/operational sprites,
 * and owner-checked voluntary demolition need a funded Outpost (fixture
 * savegame, deferred) — see testing/scripted-tests.md §6.
 */
require("modgs.nut");

function RunTests(t) {
	local gs = MainGS();
	local saved_mode = Config.outpost_cost_mode;

	// --- testing mode: building is free ------------------------------
	Config.outpost_cost_mode = "testing";
	t.Case("build_cost_testing_is_zero");
	t.AssertEq(gs.OutpostBuildCost(), 0, "testing mode = free");

	// --- production mode: configured baseline ------------------------
	Config.outpost_cost_mode = "production";
	t.Case("build_cost_production_is_100k");
	t.AssertEq(gs.OutpostBuildCost(), 100000, "production mode = £100k");

	t.Case("build_cost_matches_config");
	t.AssertEq(gs.OutpostBuildCost(), Config.outpost_build_cost_production,
		"OutpostBuildCost == configured production cost");

	// --- 50% refund derived from the same source of truth ------------
	t.Case("demolition_refund_is_half");
	t.AssertEq((0.5 * gs.OutpostBuildCost()).tointeger(), 50000,
		"refund = floor(0.5 * build cost) = £50k");

	Config.outpost_cost_mode = saved_mode;   // restore

	// --- terraform rate-limit (Stage 1.3 Phase 3) --------------------
	t.Case("terraform_burst_is_12");
	t.AssertEq(Config.terraform_frame_burst, 12,
		"terraform reservoir cap = 12 tiles");

	t.Case("terraform_regen_is_354");
	t.AssertEq(Config.terraform_per_64k_frames, 354,
		"regen rate ~= 12 tiles/month");
}
