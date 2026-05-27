/*
 * s1.6_hq_territory_rule.nut — HQ relocation territory restriction.
 * @requires-grf      (warworks.grf: HQ Construction Site object)
 * @requires-company  (a company to own the HQ)
 *
 * Rule: the first HQ may be placed anywhere neutral DURING the founding
 * grace period; AFTER grace the HQ may only relocate into the company's
 * own territory (the monthly claim matrix). Enemy territory is always
 * refused (stub at Stage 1.6).
 *
 * Grace-path acceptance (neutral allowed) is already covered end-to-end
 * by s1.6_hq_relocation. This scenario drives the POST-grace branch:
 * relocating outside own territory is rejected (no window, HQ stays);
 * relocating into own territory is accepted.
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
	gs.hq_current_tile = {};
	gs.hq_relocation   = {};
	gs.claim_matrix    = {};

	gs.hqcs_object_type = gs.FindHQConstructionType();
	t.Case("object_type_resolved");
	t.AssertTrue(gs.hqcs_object_type != -1, "HQ Construction Site object present");
	if (gs.hqcs_object_type == -1) return;

	for (local i = 0; i < 60 && gs.human_company == -1; i++) {
		GSController.Sleep(74);
		gs.ScanForHumanCompany();
	}
	t.Case("company_adopted");
	t.AssertTrue(gs.human_company != -1, "company adopted: " + gs.human_company);
	if (gs.human_company == -1) return;
	local c = gs.human_company;

	// --- predicates (per-company grace via company_founding) --------------
	gs.company_founding[c] <- GSDate.GetCurrentDate();
	t.Case("in_grace_when_fresh");
	t.AssertTrue(gs.InGracePeriod(c), "fresh founding is within grace");

	gs.company_founding[c] = GSDate.GetCurrentDate() - (Config.grace_months * 31 + 62);
	t.Case("not_in_grace_when_old");
	t.AssertTrue(!gs.InGracePeriod(c), "founding older than grace is out of grace");

	// Build a starter HQ at A.
	local cx = GSMap.GetMapSizeX() / 2, cy = GSMap.GetMapSizeY() / 2;
	local A = -1;
	for (local minr = 3; minr < 70 && A == -1; minr += 2) {
		local cand = _find_hq_spot(cx, cy, minr, GSMap.TILE_INVALID);
		if (cand == GSMap.TILE_INVALID) break;
		local ok; { local cm = GSCompanyMode(c); ok = GSCompany.BuildCompanyHQ(cand); }
		if (ok) A = cand;
	}
	t.Case("starter_hq_built");
	t.AssertTrue(A != -1, "starter HQ at " + A);
	if (A == -1) return;

	local B = _find_hq_spot(cx, cy, 12, A);
	t.Case("target_found");
	t.AssertTrue(B != -1, "target B at " + B);
	if (B == -1) return;

	gs.PollHQRelocation();   // baseline A

	// --- post-grace, OUTSIDE own territory → rejected ---------------------
	gs.claim_matrix = {};    // own territory contains nothing
	{ local cm = GSCompanyMode(c); GSCompany.BuildCompanyHQ(B); }   // simulate native relocate
	gs.PollHQRelocation();   // snap-back + BeginRelocation (should reject)

	t.Case("post_grace_outside_rejected");
	t.AssertTrue(!(c in gs.hq_relocation),
		"relocation outside own territory must be rejected (no window)");
	t.Case("post_grace_reject_keeps_hq");
	t.AssertTrue(GSCompany.GetCompanyHQ(c) == A,
		"HQ snapped back to A after rejected relocation; got " + GSCompany.GetCompanyHQ(c));

	// --- post-grace, INSIDE own territory → accepted ----------------------
	gs.claim_matrix = {};
	gs.claim_matrix[B] <- true;   // B is now own territory
	{ local cm = GSCompanyMode(c); GSCompany.BuildCompanyHQ(B); }   // simulate native relocate again
	gs.PollHQRelocation();        // snap-back + BeginRelocation (should accept)

	t.Case("post_grace_inside_accepted");
	t.AssertTrue(c in gs.hq_relocation,
		"relocation into own territory must be accepted (window opens)");
}
