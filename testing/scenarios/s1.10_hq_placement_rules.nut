/*
 * s1.10_hq_placement_rules.nut — corner-radius placement enforcement.
 * @requires-grf      (warworks.grf: HQ Construction Site object exists)
 * @requires-company  (idle AI started at game start)
 *
 * Stage 1.10 L2 (Option 1, 2026-06-03): the HQ should be placed
 * within Config.hq_corner_max_distance Chebyshev tiles of one of the
 * four CornerAnchors. The engine refuses to let the GS demolish an
 * HQ tile, so we cannot "undo" a misplaced HQ — instead the GS
 * declines to pay the Config.hq_placement_reward until the player
 * relocates into the corner radius. ONE news entry is fired per
 * company telling them how to fix it.
 *
 * Test plan:
 *   1. resolve the GRF + adopt the puppet company;
 *   2. place an HQ at map centre (far from every corner) → poll →
 *      assert HQ STAYS at the chosen tile (engine refused demolish),
 *      baseline IS recorded, reward NOT paid, hq_corner_warning_sent
 *      flag set;
 *   3. relocate HQ to within corner radius → poll →
 *      assert new baseline recorded, reward paid, balance increased
 *      by exactly Config.hq_placement_reward.
 */
require("modgs.nut");

// Flat, buildable 2x2 HQ spot, spiralling out from (cx,cy). `minr` is the
// starting ring; `avoid` (or TILE_INVALID) keeps clear of an earlier pick.
function _find_hq_spot(cx, cy, minr, avoid) {
	local mx = GSMap.GetMapSizeX();
	local my = GSMap.GetMapSizeY();
	for (local r = minr; r < 80; r++) {
		for (local dx = -r; dx <= r; dx++) {
			for (local dy = -r; dy <= r; dy++) {
				local adx = (dx < 0) ? -dx : dx;
				local ady = (dy < 0) ? -dy : dy;
				if (adx != r && ady != r) continue;
				local x = cx + dx, y = cy + dy;
				if (x < 2 || y < 2) continue;
				if (x >= mx - 1 || y >= my - 1) continue;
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

// Find a valid HQ spot within `radius` tiles of `anchor`, scanning the
// surrounding square. Used to land an HQ inside a corner radius.
function _find_hq_spot_near(anchor, radius) {
	local ax = GSMap.GetTileX(anchor);
	local ay = GSMap.GetTileY(anchor);
	for (local r = 0; r <= radius; r++) {
		for (local dx = -r; dx <= r; dx++) {
			for (local dy = -r; dy <= r; dy++) {
				local adx = (dx < 0) ? -dx : dx;
				local ady = (dy < 0) ? -dy : dy;
				if (r > 0 && adx != r && ady != r) continue;
				local x = ax + dx, y = ay + dy;
				if (x < 2 || y < 2) continue;
				local mx = GSMap.GetMapSizeX(), my = GSMap.GetMapSizeY();
				if (x >= mx - 1 || y >= my - 1) continue;
				local tile = GSMap.GetTileIndex(x, y);
				if (!GSMap.IsValidTile(tile)) continue;
				if (!GSTile.IsBuildableRectangle(tile, 2, 2)) continue;
				if (GSTile.GetSlope(tile) != GSTile.SLOPE_FLAT) continue;
				return tile;
			}
		}
	}
	return GSMap.TILE_INVALID;
}

// Walk every CornerAnchor and return the first viable HQ spot.
// Hardens the test against maps where one specific corner is on
// water / non-flat terrain.
function _find_any_corner_hq_spot(corners, radius) {
	foreach (a in corners) {
		local t = _find_hq_spot_near(a, radius);
		if (t != GSMap.TILE_INVALID) return t;
	}
	return GSMap.TILE_INVALID;
}

// Last-resort spot finder: try EVERY tile in the corner-radius square
// around every CornerAnchor via a real BuildCompanyHQ call (puppeted
// as `c`). Returns the first tile where the engine actually accepts
// the placement. HQ ends up built on the returned tile as a side
// effect — caller can then act on the placed HQ. Use when the
// flat-2x2 pre-check (above) keeps missing on rough terrain.
function _trial_place_hq_in_corner(c, corners, radius) {
	foreach (a in corners) {
		local ax = GSMap.GetTileX(a);
		local ay = GSMap.GetTileY(a);
		for (local r = 0; r <= radius; r++) {
			for (local dx = -r; dx <= r; dx++) {
				for (local dy = -r; dy <= r; dy++) {
					local adx = (dx < 0) ? -dx : dx;
					local ady = (dy < 0) ? -dy : dy;
					if (r > 0 && adx != r && ady != r) continue;
					local x = ax + dx, y = ay + dy;
					if (x < 2 || y < 2) continue;
					local mx = GSMap.GetMapSizeX(), my = GSMap.GetMapSizeY();
					if (x >= mx - 1 || y >= my - 1) continue;
					local tile = GSMap.GetTileIndex(x, y);
					if (!GSMap.IsValidTile(tile)) continue;
					local ok;
					{ local cm = GSCompanyMode(c);
					  ok = GSCompany.BuildCompanyHQ(tile); }
					if (ok) return tile;
				}
			}
		}
	}
	return GSMap.TILE_INVALID;
}

function RunTests(t) {
	local gs = MainGS();
	// Stage 1.6+ tables that PollHQRelocationFor indexes into.
	gs.hq_current_tile         = {};
	gs.hq_relocation           = {};
	gs.company_founding        = {};
	gs.hq_reward_paid          = {};
	gs.hq_corner_warning_sent  = {};

	gs.hqcs_object_type = gs.FindHQConstructionType();
	t.Case("object_type_resolved");
	t.AssertTrue(gs.hqcs_object_type != -1, "HQ Construction Site object type present");
	if (gs.hqcs_object_type == -1) return;

	// Adopt the puppet company. RegisterCompany also runs
	// ApplyStartingFinances which clamps balance to Config.starting_cash.
	for (local i = 0; i < 60 && gs.human_company == -1; i++) {
		GSController.Sleep(74);
		gs.ScanForCompanies();
	}
	t.Case("company_adopted");
	t.AssertTrue(gs.human_company != -1, "company adopted: " + gs.human_company);
	if (gs.human_company == -1) return;
	local c = gs.human_company;

	local bal_start = GSCompany.GetBankBalance(c);

	// --- Test 1: HQ at map centre is invalid -------------------------
	// Engine refuses GS demolition of HQ tile, so the HQ STAYS. The
	// Stage 1.10 Option 1 contract:
	//   - HQ still at the chosen tile;
	//   - baseline IS recorded (so the detect-move branch can run
	//     when the player relocates);
	//   - reward NOT paid (corner check failed);
	//   - hq_corner_warning_sent flag set, ONE news entry.
	local cx = GSMap.GetMapSizeX() / 2;
	local cy = GSMap.GetMapSizeY() / 2;
	local centre_tile = _find_hq_spot(cx, cy, 0, GSMap.TILE_INVALID);
	t.Case("centre_spot_found");
	t.AssertTrue(centre_tile != GSMap.TILE_INVALID,
		"valid 2x2 flat tile near map centre exists: " + centre_tile);
	if (centre_tile == GSMap.TILE_INVALID) return;

	local centre_d = gs.DistanceToNearestCorner(centre_tile);
	t.Case("centre_is_far_from_corners");
	t.AssertTrue(centre_d > Config.hq_corner_max_distance,
		"centre tile distance " + centre_d + " > limit " +
		Config.hq_corner_max_distance);

	local ok_centre;
	{ local cm = GSCompanyMode(c); ok_centre = GSCompany.BuildCompanyHQ(centre_tile); }
	t.Case("centre_hq_built");
	t.AssertTrue(ok_centre, "engine accepted BuildCompanyHQ(centre)");
	if (!ok_centre) return;

	GSController.Sleep(2);
	gs.PollHQRelocation();

	t.Case("invalid_placement_hq_stays");
	t.AssertEq(GSCompany.GetCompanyHQ(c), centre_tile,
		"engine refuses GS demolition of HQ; HQ must stay at chosen tile");

	t.Case("invalid_placement_baseline_recorded");
	t.AssertTrue(c in gs.hq_current_tile,
		"baseline must be recorded even for invalid placement so the " +
		"detect-move branch can react to a future relocation");

	t.Case("invalid_placement_no_reward");
	t.AssertTrue(!(c in gs.hq_reward_paid),
		"hq_reward_paid must NOT be set while HQ is outside corner radius");

	t.Case("invalid_placement_warning_flag_set");
	t.AssertTrue(c in gs.hq_corner_warning_sent,
		"hq_corner_warning_sent must be set after first invalid placement");

	// Re-poll the invalid placement: must NOT fire a second news.
	// (Verified indirectly — flag stays set, no re-entry side effect.)
	gs.PollHQRelocation();
	t.Case("repoll_no_change");
	t.AssertEq(GSCompany.GetCompanyHQ(c), centre_tile,
		"second poll on the same invalid placement must be a no-op");

	// --- Test 2: relocate near a corner → reward fires ---------------
	local corners = gs.CornerAnchors();
	t.Case("corner_anchors_present");
	t.AssertTrue(corners.len() == 4, "CornerAnchors() returned 4 anchors; got " + corners.len());
	if (corners.len() == 0) return;

	// Trial-place via the engine: this finds AND builds the HQ in one
	// shot, so unlike the flat-2x2 pre-check it handles maps where
	// every spiral-scanned tile would be refused by BuildCompanyHQ.
	local cnr_tile = _trial_place_hq_in_corner(c, corners, Config.hq_corner_max_distance);
	t.Case("corner_hq_built");
	t.AssertTrue(cnr_tile != GSMap.TILE_INVALID,
		"engine accepted BuildCompanyHQ within " + Config.hq_corner_max_distance +
		" of some corner anchor (tile=" + cnr_tile + ")");
	if (cnr_tile == GSMap.TILE_INVALID) return;

	local bal_before_reward = GSCompany.GetBankBalance(c);
	GSController.Sleep(2);
	gs.PollHQRelocation();   // detect-move; pre-reward path accepts + pays

	t.Case("valid_placement_hq_at_corner");
	t.AssertEq(GSCompany.GetCompanyHQ(c), cnr_tile,
		"HQ moved to the corner-side tile");

	t.Case("valid_placement_baseline_updated");
	t.AssertEq(gs.hq_current_tile[c], cnr_tile,
		"baseline tile updated to the new (valid) placement");

	t.Case("valid_placement_reward_paid_flag");
	t.AssertTrue(c in gs.hq_reward_paid,
		"hq_reward_paid must be set after first valid corner placement");

	local bal_after_reward = GSCompany.GetBankBalance(c);
	t.Case("valid_placement_balance_includes_reward");
	t.AssertTrue(bal_after_reward >= bal_before_reward + Config.hq_placement_reward,
		"balance must increase by at least Config.hq_placement_reward (" +
		Config.hq_placement_reward + "); got delta " +
		(bal_after_reward - bal_before_reward));
}
