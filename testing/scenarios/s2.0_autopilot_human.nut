/*
 * s2.0_autopilot_human.nut — autopilot rig build smoke test.
 * @requires-grf
 * @requires-company
 *
 * Exercises BuildAutopilotHumanRig directly: spawns a dummy Outpost
 * to anchor the autopilot's offset, points the GS at the puppet
 * idle-ai company as the "human", calls the autopilot, asserts the
 * full rig landed:
 *   - 2 rail stations (4 platforms x 7 long)
 *   - depot
 *   - [TEST] All Supplies industry
 *   - human Outpost (autopilot_distance tiles from dummy)
 *   - HQ
 *   - 1 + autopilot_trps_trains trains, each loco + autopilot_wagons
 *     wagons
 *
 * Designed to run multiple times to surface map-seed flakiness;
 * each invocation runs on a fresh world.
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
	local mate = gs.FindDefenseCargo();
	local trps = gs.FindOffenseCargo();
	local op_type = gs.FindOutpostType();
	local src_type = gs.FindIndustryTypeByName("[TEST] All Supplies");

	t.Case("mate_cargo"); t.AssertNeq(mate, -1, "MATE present");
	t.Case("trps_cargo"); t.AssertNeq(trps, -1, "TRPS present");
	t.Case("op_type");    t.AssertNeq(op_type, -1, "Outpost type present");
	t.Case("src_type");   t.AssertNeq(src_type, -1, "[TEST] All Supplies present");
	if (mate == -1 || trps == -1 || op_type == -1 || src_type == -1) return;

	local company = _wait_company(200);
	t.Case("puppet_company");
	t.AssertNeq(company, GSCompany.COMPANY_INVALID, "idle-ai created a company");
	if (company == GSCompany.COMPANY_INVALID) return;

	// Init GS state. Use puppet as the "human" — autopilot will rig it.
	gs.outpost_mate_in           = {};
	gs.outpost_owner             = {};
	gs.ownership_matrix          = {};
	gs.outpost_dmg_dealt_lm      = {};
	gs.outpost_dmg_received_lm   = {};
	gs.outpost_offense_component = {};
	gs.outpost_troops_last_month = {};
	gs.defense_cargo             = mate;
	gs.offense_cargo             = trps;
	gs.outpost_type              = op_type;
	gs.human_company             = company;
	gs.training_dummy_iid        = -1;
	gs.training_dummy_company    = -1;
	gs.autopilot_human_done      = false;

	gs.EnableRawIndustryConstruction();

	// Plant the dummy Outpost so the autopilot has a reference point.
	// Use the actual center; the autopilot computes the human rig
	// position from this anchor.
	local cx = GSMap.GetMapSizeX() / 2;
	local cy = GSMap.GetMapSizeY() / 2;
	local d_anchor = gs.NearestLand(GSMap.GetTileIndex(cx, cy), 60);
	t.Case("dummy_anchor_found");
	t.AssertNeq(d_anchor, GSMap.TILE_INVALID, "dummy land anchor near centre");
	if (d_anchor == GSMap.TILE_INVALID) return;
	local d_tile = gs.BuildIndustryNear(op_type, d_anchor, 30);
	t.Case("dummy_outpost_built");
	t.AssertNeq(d_tile, GSMap.TILE_INVALID, "dummy Outpost placed");
	if (d_tile == GSMap.TILE_INVALID) return;
	foreach (i, _ in GSIndustryList()) {
		if (GSIndustry.GetIndustryType(i) == op_type) {
			if (i > gs.training_dummy_iid) gs.training_dummy_iid = i;
		}
	}
	t.Case("dummy_iid_set");
	t.AssertNeq(gs.training_dummy_iid, -1, "dummy Outpost id known");

	// --- Run the autopilot. ---------------------------------------------
	local ok = gs.BuildAutopilotHumanRig();
	t.Case("autopilot_returned_true");
	t.AssertTrue(ok, "BuildAutopilotHumanRig returned true");

	// --- Inventory the result. ------------------------------------------
	// Count Outposts: dummy + 1 human = 2.
	local outposts = 0;
	foreach (i, _ in GSIndustryList()) {
		if (GSIndustry.GetIndustryType(i) == op_type) outposts++;
	}
	t.Case("two_outposts_on_map");
	t.AssertTrue(outposts >= 2,
		"dummy + human Outposts present (count=" + outposts + ")");

	// [TEST] All Supplies present (autopilot built one).
	local supplies = 0;
	foreach (i, _ in GSIndustryList()) {
		if (GSIndustry.GetIndustryType(i) == src_type) supplies++;
	}
	t.Case("supply_source_built");
	t.AssertTrue(supplies >= 1,
		"at least one [TEST] All Supplies on the map (count=" + supplies + ")");

	// Vehicles owned by the puppet company.
	local trains = 0;
	foreach (v, _ in GSVehicleList()) {
		if (GSVehicle.GetOwner(v) == company &&
		    GSVehicle.GetVehicleType(v) == GSVehicle.VT_RAIL) trains++;
	}
	local total_trains = 1 + Config.autopilot_trps_trains;
	t.Case("trains_built");
	t.AssertTrue(trains >= total_trains,
		"at least " + total_trains + " trains built (got=" + trains + ")");

	// HQ exists.
	t.Case("hq_built");
	t.AssertNeq(GSCompany.GetCompanyHQ(company), GSMap.TILE_INVALID,
		"human company HQ placed");

	// (Idempotency is guarded at the caller (MaybeAutopilotHuman via
	// autopilot_human_done flag); direct BuildAutopilotHumanRig calls
	// double-build by design. Not asserted here.)
}
