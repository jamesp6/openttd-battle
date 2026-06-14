/*
 * s1.6_hq_via_tick.nut — HQ relocation through the REAL main-loop body.
 * @requires-grf
 * @requires-company
 *
 * The other HQ tests hand-call PollHQRelocation; this one drives
 * MainGS::Tick() — the exact per-iteration logic Start() runs in the live
 * game (DrainEvents → ScanForCompanies → … → PollHQRelocation). So it
 * exercises company registration + poll ordering the way the real game
 * does, catching loop-integration bugs the method-level tests miss.
 *
 * Flow: let Tick() register the company + baseline the HQ, simulate a
 * native relocate, Tick() again, and assert the snap-back + window + signs
 * — all produced by the real loop body, nothing hand-called.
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

function RunTests(t) {
	local gs = MainGS();
	// Start() normally creates these before the loop; replicate, then skip
	// the heavy corner setup so the test focuses on the HQ path.
	gs.hq_current_tile = {};
	gs.hq_relocation   = {};
	gs.ownership_matrix = {};
	gs.company_founding = {};
	gs.postgen_done    = true;

	// Drive the real loop until Tick() has registered a company.
	for (local i = 0; i < 60 && gs.human_company == -1; i++) {
		GSController.Sleep(74);
		gs.Tick();
	}
	t.Case("tick_registered_company");
	t.AssertTrue(gs.human_company != -1, "Tick() registered a company: " + gs.human_company);
	if (gs.human_company == -1) return;
	local c = gs.human_company;

	t.Case("object_type_resolved_by_tick");
	t.AssertTrue(gs.hqcs_object_type != -1,
		"Tick()'s poll resolved the HQ Construction Site object type");
	if (gs.hqcs_object_type == -1) return;

	// Stage 1.10: Tick()'s PollHQRelocation enforces the corner radius
	// on the first-sight branch. Place starter HQ near a real
	// CornerAnchors() anchor so the natural loop body baselines
	// instead of demolishing.
	local anchor = gs.CornerAnchors()[0];
	local cx = GSMap.GetTileX(anchor), cy = GSMap.GetTileY(anchor);
	local A = -1;
	for (local minr = 1; minr < 60 && A == -1; minr += 2) {
		local cand = _find_hq_spot(cx, cy, minr, GSMap.TILE_INVALID);
		if (cand == GSMap.TILE_INVALID) break;
		local ok; { local cm = GSCompanyMode(c); ok = GSCompany.BuildCompanyHQ(cand); }
		if (ok) A = cand;
	}
	t.Case("starter_hq_built");
	t.AssertTrue(A != -1, "starter HQ at " + A);
	if (A == -1) return;

	// Relocation target — map centre, well clear of A. In grace
	// (just-registered company) any neutral tile is acceptable.
	local mcx = GSMap.GetMapSizeX() / 2, mcy = GSMap.GetMapSizeY() / 2;
	local B = _find_hq_spot(mcx, mcy, 6, A);
	t.Case("target_found");
	t.AssertTrue(B != -1, "target B at " + B);
	if (B == -1) return;

	gs.Tick();   // real loop body baselines the HQ
	t.Case("tick_baselined_hq");
	t.AssertTrue((c in gs.hq_current_tile) && gs.hq_current_tile[c] == A,
		"Tick() baselined HQ at A=" + A);

	// Stage 1.10 Option 1: the detect-move branch forks on
	// hq_reward_paid. The original Stage 1.6 path (snap-back +
	// construction-site window) only runs when reward IS paid. Force
	// the flag so this scenario exercises the original construction-
	// site flow regardless of whether the test's spiral-found A
	// happened to land inside the corner radius. The reward-not-paid
	// fork is exercised in s1.10_hq_placement_rules.nut.
	gs.PayHQPlacementReward(c);
	// Stage 1.10 lowered starting cash to £10k; the engine HQ
	// relocate cost can exceed that. Top up so BuildCompanyHQ(B)
	// below doesn't silently refuse on insufficient funds.
	GSCompany.ChangeBankBalance(c, 10000000,
		GSCompany.EXPENSES_OTHER, GSMap.TILE_INVALID);

	// Simulate the native Relocate-HQ click, then one more loop iteration.
	{ local cm = GSCompanyMode(c); GSCompany.BuildCompanyHQ(B); }
	gs.Tick();   // real loop body detects + snaps back + opens window

	t.Case("tick_opened_window");
	t.AssertTrue(c in gs.hq_relocation, "Tick() opened a relocation window");
	if (!(c in gs.hq_relocation)) return;
	local e = gs.hq_relocation[c];

	t.Case("tick_snapped_back");
	t.AssertTrue(GSCompany.GetCompanyHQ(c) == A,
		"HQ snapped back to A via the loop; got " + GSCompany.GetCompanyHQ(c));

	t.Case("tick_target_correct");
	t.AssertTrue(e.target_tile == B, "window targets B=" + B + "; got " + e.target_tile);

	t.Case("tick_signs_placed");
	t.AssertTrue(GSSign.IsValidSign(e.closes_sign) && GSSign.IsValidSign(e.opens_sign) &&
	             GSSign.GetLocation(e.closes_sign) == A && GSSign.GetLocation(e.opens_sign) == B,
		"both signs placed at A and B by the loop");
}
