/*
 * s1.6_hq_multicompany.nut — HQ relocation runs per-company (MP-ready).
 * @requires-grf
 * @requires-company:2   (two idle-AI companies)
 *
 * Verifies the multi-company generalisation: the relocation poll tracks
 * EVERY company independently. Both companies relocate at once; each must
 * get its own snap-back + construction window keyed by company id.
 */
require("modgs.nut");

function _find_hq_spot(cx, cy, minr, avoid) {
	for (local r = minr; r < 80; r++) {
		for (local dx = -r; dx <= r; dx++) {
			for (local dy = -r; dy <= r; dy++) {
				local adx = (dx < 0) ? -dx : dx;
				local ady = (dy < 0) ? -dy : dy;
				if (adx != r && ady != r) continue;
				local x = cx + dx, y = cy + dy;
				if (x < 2 || y < 2) continue;
				local tile = GSMap.GetTileIndex(x, y);
				if (!GSMap.IsValidTile(tile)) continue;
				if (avoid != GSMap.TILE_INVALID && GSMap.DistanceMax(tile, avoid) < 6) continue;
				if (!GSTile.IsBuildableRectangle(tile, 2, 2)) continue;
				if (GSTile.GetSlope(tile) != GSTile.SLOPE_FLAT) continue;
				return tile;
			}
		}
	}
	return GSMap.TILE_INVALID;
}

function _build_hq(c, tile) {
	local cm = GSCompanyMode(c);
	GSCompany.ChangeBankBalance(c, 10000000, GSCompany.EXPENSES_OTHER, GSMap.TILE_INVALID);
	return GSCompany.BuildCompanyHQ(tile);
}

function RunTests(t) {
	local gs = MainGS();
	gs.hq_current_tile = {};
	gs.hq_relocation   = {};
	gs.ownership_matrix = {};
	gs.company_founding = {};

	gs.hqcs_object_type = gs.FindHQConstructionType();
	t.Case("object_type_resolved");
	t.AssertTrue(gs.hqcs_object_type != -1, "HQ Construction Site object present");
	if (gs.hqcs_object_type == -1) return;

	// Wait for both idle-AI companies, registering each (mirrors Start()).
	for (local i = 0; i < 90 && gs.company_founding.len() < 2; i++) {
		GSController.Sleep(74);
		gs.ScanForCompanies();
	}
	t.Case("two_companies_registered");
	t.AssertTrue(gs.company_founding.len() >= 2,
		"two companies registered; got " + gs.company_founding.len());
	if (gs.company_founding.len() < 2) return;

	local ids = [];
	foreach (cid, _ in gs.company_founding) ids.append(cid);
	local c0 = ids[0], c1 = ids[1];

	// Stage 1.10: PollHQRelocation's first-sight branch enforces the
	// corner-radius rule. Anchor each company's starter HQ to an
	// opposite corner (CornerAnchors()[0] vs [3]) so both baseline
	// polls accept. Relocation targets stay near the same region —
	// in grace any neutral tile works under the Stage 1.6 rule.
	local cnr0 = gs.CornerAnchors()[0];
	local cnr1 = gs.CornerAnchors()[3];
	local c0x = GSMap.GetTileX(cnr0), c0y = GSMap.GetTileY(cnr0);
	local c1x = GSMap.GetTileX(cnr1), c1y = GSMap.GetTileY(cnr1);
	local A0 = _find_hq_spot(c0x, c0y, 1,  GSMap.TILE_INVALID);
	local B0 = _find_hq_spot(c0x, c0y, 14, A0);
	local A1 = _find_hq_spot(c1x, c1y, 1,  GSMap.TILE_INVALID);
	local B1 = _find_hq_spot(c1x, c1y, 14, A1);

	t.Case("spots_found");
	t.AssertTrue(A0 != GSMap.TILE_INVALID && B0 != GSMap.TILE_INVALID &&
	             A1 != GSMap.TILE_INVALID && B1 != GSMap.TILE_INVALID,
		"four distinct HQ spots: A0=" + A0 + " B0=" + B0 + " A1=" + A1 + " B1=" + B1);
	if (A0 == GSMap.TILE_INVALID || B0 == GSMap.TILE_INVALID ||
	    A1 == GSMap.TILE_INVALID || B1 == GSMap.TILE_INVALID) return;

	t.Case("both_hqs_built");
	t.AssertTrue(_build_hq(c0, A0) && _build_hq(c1, A1), "both companies' HQs built");
	// Stage 1.8: HQ build commands run on the next tick. Sleep so
	// GetCompanyHQ reflects the placement before the baseline poll.
	GSController.Sleep(2);

	gs.PollHQRelocation();   // baseline both
	// Stage 1.10 Option 1: detect-move forks on hq_reward_paid. The
	// Stage 1.6 snap-back + construction-site path only runs when
	// reward IS paid. Force-pay both companies so the relocate step
	// below exercises the original two-company Stage 1.6 path.
	gs.PayHQPlacementReward(c0);
	gs.PayHQPlacementReward(c1);
	t.Case("both_baselined");
	t.AssertTrue((c0 in gs.hq_current_tile) && (c1 in gs.hq_current_tile),
		"both companies baselined");

	// Simulate a native relocate for BOTH companies, then one poll.
	// Each BuildCompanyHQ enqueues a DoCommand that takes a tick to
	// execute. Sleep between the two so both relocations have a
	// chance to commit before PollHQRelocation reads GetCompanyHQ.
	{ local cm = GSCompanyMode(c0); GSCompany.BuildCompanyHQ(B0); }
	GSController.Sleep(5);
	{ local cm = GSCompanyMode(c1); GSCompany.BuildCompanyHQ(B1); }
	GSController.Sleep(5);
	gs.PollHQRelocation();

	t.Case("both_windows_open");
	t.AssertTrue((c0 in gs.hq_relocation) && (c1 in gs.hq_relocation),
		"both companies have independent relocation windows");

	t.Case("c0_correct");
	t.AssertTrue(GSCompany.GetCompanyHQ(c0) == A0 &&
	             (c0 in gs.hq_relocation) && gs.hq_relocation[c0].target_tile == B0,
		"company 0 snapped back to A0 + window targets B0");

	t.Case("c1_correct");
	t.AssertTrue(GSCompany.GetCompanyHQ(c1) == A1 &&
	             (c1 in gs.hq_relocation) && gs.hq_relocation[c1].target_tile == B1,
		"company 1 snapped back to A1 + window targets B1");

	t.Case("windows_are_distinct");
	t.AssertTrue(gs.hq_relocation[c0].target_tile != gs.hq_relocation[c1].target_tile,
		"the two companies' windows are independent");
}
