/*
 * s2.2_multi_co_matrix.nut — Stage 2.2 Phase 1.
 * @requires-grf
 * @requires-company:2
 *
 * Source: design/stage2.2_tasks.md Phase 1.
 *
 * Real-game test: spawns two puppet companies, builds one Outpost for
 * each, drives a real monthly cycle via RunMonthCycle, and asserts the
 * resulting ownership_matrix correctly attributes tiles to both
 * companies — including the overlap row.
 *
 * Stage 2.0 already shipped BuildPerCompanyClaims as the multi-co
 * matrix builder; this file is the 2.2-named regression that proves
 * the end-to-end monthly pipeline carries 2 companies' claims through
 * GatherOutposts -> BuildPerCompanyClaims -> ApplyM2Transitions ->
 * ownership_matrix without losing or mis-attributing tiles.
 */
require("modgs.nut");
require("cycle.nut");

function _at(x, y) { return GSMap.GetTileIndex(x, y); }

function _wait_companies(n, max_polls) {
	for (local i = 0; i < max_polls; i++) {
		local found = [];
		for (local c = 0; c < 15; c++) {
			if (GSCompany.ResolveCompanyID(c) != GSCompany.COMPANY_INVALID) {
				found.append(c);
			}
		}
		if (found.len() >= n) return found;
		GSController.Sleep(10);
	}
	return [];
}

function _count_owned(gs, owner) {
	local n = 0;
	foreach (t, o in gs.ownership_matrix) {
		if (o == owner) n++;
	}
	return n;
}

function RunTests(t) {
	local gs = MainGS();
	local companies = _wait_companies(2, 200);
	t.Case("two_companies");
	t.AssertTrue(companies.len() >= 2,
		"two puppet companies required (got " + companies.len() + ")");
	if (companies.len() < 2) return;
	local A = companies[0];
	local B = companies[1];

	local mate    = gs.FindDefenseCargo();
	local op_type = gs.FindOutpostType();
	t.Case("setup");
	t.AssertTrue(mate != -1 && op_type != -1,
		"MATE + Outpost type resolved (mate=" + mate +
		", op_type=" + op_type + ")");
	if (mate == -1 || op_type == -1) return;

	// Clean GS state.
	gs.outpost_mate_in           = {};
	gs.outpost_owner             = {};
	gs.ownership_matrix          = {};
	gs.outpost_dmg_dealt_lm      = {};
	gs.outpost_dmg_received_lm   = {};
	gs.outpost_offense_component = {};
	gs.outpost_troops_last_month = {};
	gs.outpost_signs             = {};
	gs.outpost_warned            = {};
	gs.outpost_labels            = {};
	gs.outpost_label_signs       = {};
	gs.outpost_label_number      = {};
	gs.outpost_label_owner       = {};
	gs.outpost_audit             = {};
	gs.global_label_counter      = 1;
	gs.boundary_signs            = {};
	gs.boundary_signs_owner      = {};
	gs.pending_removal           = {};
	gs.last_known_company_colour = {};
	gs.defense_cargo             = mate;
	gs.offense_cargo             = -1;
	gs.outpost_type              = op_type;
	gs.human_company             = A;
	gs.boundary_use_objects      = false;
	gs.boundary_fence_type       = -1;
	gs.training_dummy_iid        = -1;

	// --- Layout: two Outposts on the same row separated enough to
	// leave a real overlap band. Each Outpost is in-grace (no
	// stockpile drain) so radius stays pinned at the configured max.
	// Separation < 2 * radius => overlap band exists.
	local cx = GSMap.GetMapSizeX() / 2;
	local cy = GSMap.GetMapSizeY() / 2;
	local rad = Config.territory_radius;
	local sep = rad * 2 - 4;   // leave a small overlap band

	local a_anchor = gs.NearestLand(_at(cx - sep / 2, cy), 40);
	gs.BuildIndustryNear(op_type, a_anchor, 25);
	local iid_a = -1;
	foreach (i, _ in GSIndustryList()) {
		if (GSIndustry.GetIndustryType(i) == op_type) { iid_a = i; break; }
	}
	t.Case("a_outpost_built"); t.AssertNeq(iid_a, -1, "company A's Outpost placed");
	if (iid_a == -1) return;
	gs.outpost_owner[iid_a] <- A;

	local b_anchor = gs.NearestLand(_at(cx + sep / 2, cy), 40);
	gs.BuildIndustryNear(op_type, b_anchor, 25);
	local iid_b = -1;
	foreach (i, _ in GSIndustryList()) {
		if (GSIndustry.GetIndustryType(i) == op_type && i != iid_a) {
			iid_b = i; break;
		}
	}
	t.Case("b_outpost_built"); t.AssertNeq(iid_b, -1, "company B's Outpost placed");
	if (iid_b == -1) return;
	gs.outpost_owner[iid_b] <- B;

	// --- Drive one in-grace monthly cycle. With grace active radius is
	// pinned to Config.territory_radius and the M2 transitions still
	// run, so ownership_matrix populates from BuildPerCompanyClaims.
	RunMonthCycle(gs, true);

	local owned_a = _count_owned(gs, A);
	local owned_b = _count_owned(gs, B);
	t.Case("both_owners_present");
	t.AssertTrue(owned_a > 0 && owned_b > 0,
		"ownership_matrix contains tiles for BOTH A (" + owned_a +
		") and B (" + owned_b + ") after one monthly cycle");

	// --- Verify each Outpost's centre tile attributes to its owner.
	t.Case("a_centre_attributed");
	local a_centre = gs.OutpostClaimCentre(iid_a);
	t.AssertEq(gs.ownership_matrix[a_centre], A,
		"A's Outpost centre tile attributes to company A");
	t.Case("b_centre_attributed");
	local b_centre = gs.OutpostClaimCentre(iid_b);
	t.AssertEq(gs.ownership_matrix[b_centre], B,
		"B's Outpost centre tile attributes to company B");

	// --- Overlap-band sanity. Tiles on a straight line between the
	// centres lie inside both squares. Pick a tile in the middle of
	// that band; under M2 (sticky-tie/RNG on a fresh tile) it MUST
	// belong to exactly one of A or B — never neutral, never something
	// else.
	t.Case("overlap_band_belongs_to_a_claimant");
	local mid_x = (GSMap.GetTileX(a_centre) + GSMap.GetTileX(b_centre)) / 2;
	local mid_y = GSMap.GetTileY(a_centre);
	local mid_t = _at(mid_x, mid_y);
	t.AssertTrue(mid_t in gs.ownership_matrix,
		"overlap-band midpoint is owned (not neutral) after cycle");
	local mid_owner = gs.ownership_matrix[mid_t];
	t.AssertTrue(mid_owner == A || mid_owner == B,
		"overlap-band midpoint owner is one of the two claimants " +
		"(got " + mid_owner + ", expected A=" + A + " or B=" + B + ")");

	// --- Drive a second cycle. Owners should not lose tiles; sticky-
	// while-active keeps each company's land. Both Outposts are
	// still in-grace.
	RunMonthCycle(gs, true);
	t.Case("a_tiles_stable_across_cycles");
	t.AssertTrue(_count_owned(gs, A) >= owned_a,
		"A keeps >= its initial tile count after a second cycle " +
		"(was " + owned_a + ", now " + _count_owned(gs, A) + ")");
	t.Case("b_tiles_stable_across_cycles");
	t.AssertTrue(_count_owned(gs, B) >= owned_b,
		"B keeps >= its initial tile count after a second cycle " +
		"(was " + owned_b + ", now " + _count_owned(gs, B) + ")");
}
