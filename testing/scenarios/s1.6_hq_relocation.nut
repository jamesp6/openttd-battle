/*
 * s1.6_hq_relocation.nut — HQ relocation end-to-end.
 * @requires-grf      (warworks.grf: HQ Construction Site object exists)
 * @requires-company  (a company to own the HQ; idle AI started at game start)
 *
 * Drives the relocation the way the real game does, then asserts the
 * observable end state:
 *   1. build a starter HQ at flat 2x2 tile A; let the poll baseline it;
 *   2. simulate the native "Relocate HQ" click by moving the HQ to B
 *      (BuildCompanyHQ without touching GS tracking) — what the daily
 *      poll treats as a player relocation;
 *   3. poll → snap-back to A + construction object spawned at B;
 *   4. assert BOTH tiles are occupied (A = real HQ, B = object),
 *      BOTH carry a sign (closes@A, opens@B);
 *   5. advance ~1 game-month, servicing daily, and assert BOTH sign
 *      texts changed (the day-count ticked down).
 */
require("modgs.nut");

// Flat, buildable 2x2 HQ spot, spiralling out from (cx,cy). `minr` is the
// starting ring; `avoid` (or TILE_INVALID) keeps clear of an earlier pick.
function _find_hq_spot(cx, cy, minr, avoid) {
	for (local r = minr; r < 80; r++) {
		for (local dx = -r; dx <= r; dx++) {
			for (local dy = -r; dy <= r; dy++) {
				local adx = (dx < 0) ? -dx : dx;
				local ady = (dy < 0) ? -dy : dy;
				if (adx != r && ady != r) continue;   // ring perimeter only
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
	// Start() normally creates these; the scenario calls methods directly,
	// so initialise the HQ-relocation tables ourselves (else the poll
	// indexes null).
	gs.hq_current_tile = {};
	gs.hq_relocation   = {};

	gs.hqcs_object_type = gs.FindHQConstructionType();
	t.Case("object_type_resolved");
	t.AssertTrue(gs.hqcs_object_type != -1, "HQ Construction Site object type present");
	if (gs.hqcs_object_type == -1) return;

	// Adopt the (asynchronously created) idle-AI company, polling like Start().
	for (local i = 0; i < 60 && gs.human_company == -1; i++) {
		GSController.Sleep(74);
		gs.ScanForHumanCompany();
	}
	t.Case("company_adopted");
	t.AssertTrue(gs.human_company != -1, "company adopted: " + gs.human_company);
	if (gs.human_company == -1) return;
	local c = gs.human_company;

	// Stage 1.10: PollHQRelocation's first-sight branch enforces the
	// corner-radius rule. Place the starter HQ within
	// Config.hq_corner_max_distance of a real CornerAnchors() anchor
	// so the baseline poll accepts it instead of demolishing.
	local anchor = gs.CornerAnchors()[0];
	local cx = GSMap.GetTileX(anchor);
	local cy = GSMap.GetTileY(anchor);

	// Build the starter HQ at the first spot BuildCompanyHQ accepts.
	local A = -1;
	for (local minr = 1; minr < 60 && A == -1; minr += 2) {
		local cand = _find_hq_spot(cx, cy, minr, GSMap.TILE_INVALID);
		if (cand == GSMap.TILE_INVALID) break;
		local ok;
		{ local cm = GSCompanyMode(c); ok = GSCompany.BuildCompanyHQ(cand); }
		if (ok) A = cand;
	}
	t.Case("starter_hq_built");
	t.AssertTrue(A != -1, "starter HQ placed at tile " + A);
	if (A == -1) return;

	// Relocation target — anywhere on the map, well clear of A. In
	// grace period (which this scenario is, just-registered company)
	// the Stage 1.6 territory rule allows any neutral tile, so the
	// map-centre region is fine.
	local mcx = GSMap.GetMapSizeX() / 2;
	local mcy = GSMap.GetMapSizeY() / 2;
	local B = _find_hq_spot(mcx, mcy, 6, A);
	t.Case("target_spot_found");
	t.AssertTrue(B != -1, "target tile B found: " + B);
	if (B == -1) return;

	gs.PollHQRelocation();                              // baseline A
	// Stage 1.10 Option 1: detect-move forks on hq_reward_paid. The
	// Stage 1.6 snap-back + construction-site path only runs when
	// reward IS paid. Force-pay so this scenario exercises the
	// original Stage 1.6 flow regardless of the spiral-found A's
	// distance to the nearest corner.
	gs.PayHQPlacementReward(c);
	// Top up to cover engine relocation fee + construction-site
	// spawn fee. Stage 1.10 lowered starting cash to £10k; the
	// engine HQ relocate cost can exceed that and the BuildCompanyHQ
	// call would silently refuse.
	GSCompany.ChangeBankBalance(c, 10000000,
		GSCompany.EXPENSES_OTHER, GSMap.TILE_INVALID);
	{ local cm = GSCompanyMode(c); GSCompany.BuildCompanyHQ(B); }   // simulate native relocate
	// Stage 1.8: BuildCompanyHQ enqueues a DoCommand that needs a
	// tick to execute. Without this Sleep the next GetCompanyHQ
	// still returns A (the OLD tile) and the move-detection branch
	// in PollHQRelocationFor never fires.
	GSController.Sleep(2);
	gs.PollHQRelocation();                              // detect + snap-back + begin

	t.Case("relocation_window_open");
	t.AssertTrue(c in gs.hq_relocation, "relocation window active for company");
	if (!(c in gs.hq_relocation)) return;
	local e = gs.hq_relocation[c];

	// --- occupancy --------------------------------------------------------
	t.Case("old_tile_has_hq_snapped_back");
	t.AssertTrue(GSCompany.GetCompanyHQ(c) == A,
		"real HQ snapped back to old tile A; got " + GSCompany.GetCompanyHQ(c));

	t.Case("old_tile_occupied");
	t.AssertTrue(!GSTile.IsBuildable(A), "old tile A is occupied (HQ stands there)");

	t.Case("new_tile_occupied");
	t.AssertTrue(!GSTile.IsBuildable(B), "new tile B is occupied (construction object)");

	t.Case("new_tile_owned_by_company");
	t.AssertTrue(GSTile.GetOwner(B) == c,
		"construction object at B owned by company " + c + "; got " + GSTile.GetOwner(B));

	// --- signs ------------------------------------------------------------
	t.Case("both_signs_exist");
	t.AssertTrue(GSSign.IsValidSign(e.closes_sign) && GSSign.IsValidSign(e.opens_sign),
		"closes + opens signs both exist");

	t.Case("sign_at_old_tile");
	t.AssertTrue(GSSign.GetLocation(e.closes_sign) == A, "closes-sign sits on old tile A");

	t.Case("sign_at_new_tile");
	t.AssertTrue(GSSign.GetLocation(e.opens_sign) == B, "opens-sign sits on new tile B");

	local a0 = GSSign.GetName(e.closes_sign);
	local b0 = GSSign.GetName(e.opens_sign);
	GSLog.Info("[hqtest] signs before month: closes='" + a0 + "' opens='" + b0 + "'");

	// --- countdown over a month ------------------------------------------
	// Advance ~35 game-days, servicing daily exactly like Start(). Default
	// window is 18 months, so it will NOT complete — only the day-count
	// ticks down, so both sign texts must change.
	for (local d = 0; d < 35; d++) {
		GSController.Sleep(74);
		gs.PollHQRelocation();
	}

	local a1 = GSSign.GetName(e.closes_sign);
	local b1 = GSSign.GetName(e.opens_sign);
	GSLog.Info("[hqtest] signs after month:  closes='" + a1 + "' opens='" + b1 + "'");

	t.Case("closes_sign_changed_over_month");
	t.AssertTrue(a0 != a1, "closes-sign text changed over a month: '" + a0 + "' -> '" + a1 + "'");

	t.Case("opens_sign_changed_over_month");
	t.AssertTrue(b0 != b1, "opens-sign text changed over a month: '" + b0 + "' -> '" + b1 + "'");

	// Still mid-window (18 months >> 1 month): the relocation must persist.
	t.Case("window_still_open_after_month");
	t.AssertTrue(c in gs.hq_relocation, "relocation still in progress after one month");
}
