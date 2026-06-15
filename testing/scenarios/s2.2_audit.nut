/*
 * s2.2_audit.nut — Stage 2.2 Phase 3.
 * @requires-grf
 * @requires-company:2
 *
 * Source: design/stage2.2_tasks.md Phase 3.
 *
 * Real-game audit-row test. Builds two Outposts on the live engine —
 * one owned by A, one by B — drives the monthly cycle through the
 * shared RunMonthCycle helper (which now includes the Phase 3 capture-
 * detection pass), and asserts on outpost_audit.
 *
 * Flow:
 *   1. Build outpost iid_a for company A. HandleIndustryOpen runs
 *      via the engine event drain (or via direct call as fallback)
 *      and seeds outpost_audit[iid_a].founder = A.
 *   2. Build outpost iid_b for company B; same path seeds founder = B.
 *   3. Run one in-grace monthly cycle. ownership_matrix populates;
 *      each Outpost's OutpostOwner resolves to its founder. No
 *      capture: founder == post-cycle owner.
 *   4. Flip iid_a's outpost_owner override to B (M2 capture surrogate
 *      — mirrors what M2 does when an enemy claim flips a tile).
 *   5. Run a second cycle. DetectAndRecordCaptures sees prev=A,
 *      post=B for iid_a and increments capture_count.
 *   6. Assertions: founder stays A; capture_count = 1; last_capture_tick
 *      stamped; iid_b's audit row untouched.
 *   7. Flip iid_a's owner back to A and cycle again to confirm
 *      capture_count is monotonic and the second flip is recorded.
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

class TestGS extends MainGS {
	// Avoid placing real signs/objects during the test. The audit
	// row is what we're checking; the visible markers are not.
	function PlaceBoundaryMarker(tile)        { return 0; }
	function RemoveBoundaryMarker(tile, m)    { return true; }
}

function RunTests(t) {
	local gs = TestGS();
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
	t.AssertTrue(mate != -1 && op_type != -1, "MATE + Outpost type resolved");
	if (mate == -1 || op_type == -1) return;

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

	local cx = GSMap.GetMapSizeX() / 2;
	local cy = GSMap.GetMapSizeY() / 2;
	local sep = Config.territory_radius * 3;   // no overlap; clean test

	// --- Build A's Outpost + seed audit through the real event path.
	local a_anchor = gs.NearestLand(_at(cx - sep / 2, cy), 40);
	gs.BuildIndustryNear(op_type, a_anchor, 25);
	local iid_a = -1;
	foreach (i, _ in GSIndustryList()) {
		if (GSIndustry.GetIndustryType(i) == op_type) { iid_a = i; break; }
	}
	t.Case("a_outpost_built"); t.AssertNeq(iid_a, -1, "A's Outpost placed");
	if (iid_a == -1) return;
	gs.outpost_owner[iid_a] <- A;
	// Drive HandleIndustryOpen directly (production path runs it on
	// the event drain; test does not run a Tick loop).
	gs.HandleIndustryOpen(iid_a);

	t.Case("a_audit_founder");
	t.AssertTrue(iid_a in gs.outpost_audit,
		"audit row created for A's Outpost on industry-open");
	t.AssertEq(gs.outpost_audit[iid_a].founder, A,
		"founder = A");
	t.AssertEq(gs.outpost_audit[iid_a].capture_count, 0,
		"capture_count starts at 0");
	t.AssertEq(gs.outpost_audit[iid_a].last_capture_tick, -1,
		"last_capture_tick starts at -1");

	// --- Build B's Outpost on neutral ground far from A.
	local b_anchor = gs.NearestLand(_at(cx + sep / 2, cy), 40);
	gs.BuildIndustryNear(op_type, b_anchor, 25);
	local iid_b = -1;
	foreach (i, _ in GSIndustryList()) {
		if (GSIndustry.GetIndustryType(i) == op_type && i != iid_a) {
			iid_b = i; break;
		}
	}
	t.Case("b_outpost_built"); t.AssertNeq(iid_b, -1, "B's Outpost placed");
	if (iid_b == -1) return;
	gs.outpost_owner[iid_b] <- B;
	gs.HandleIndustryOpen(iid_b);

	t.Case("b_audit_founder");
	t.AssertTrue(iid_b in gs.outpost_audit,
		"audit row created for B's Outpost on industry-open");
	t.AssertEq(gs.outpost_audit[iid_b].founder, B,
		"founder = B");

	// --- First cycle — no captures because nobody flipped owner.
	RunMonthCycle(gs, true);
	t.Case("no_capture_first_cycle");
	t.AssertEq(gs.outpost_audit[iid_a].capture_count, 0,
		"first cycle: capture_count(A) stays 0 (no flip)");
	t.AssertEq(gs.outpost_audit[iid_b].capture_count, 0,
		"first cycle: capture_count(B) stays 0 (no flip)");

	// --- Flip iid_a to B. The outpost_owner override is exactly the
	// path M2 transitions exercise: OutpostOwner reads it first, so
	// pre-tx snapshot sees A and post-cycle resolves to B.
	gs.outpost_owner[iid_a] = B;
	RunMonthCycle(gs, true);

	t.Case("capture_recorded");
	t.AssertEq(gs.outpost_audit[iid_a].capture_count, 1,
		"capture_count bumped to 1 after A -> B flip");
	t.AssertNeq(gs.outpost_audit[iid_a].last_capture_tick, -1,
		"last_capture_tick stamped with current date");
	t.AssertEq(gs.outpost_audit[iid_a].founder, A,
		"founder is immutable (still A) after capture");

	t.Case("other_outpost_unaffected");
	t.AssertEq(gs.outpost_audit[iid_b].capture_count, 0,
		"B's Outpost audit row unchanged by A's capture event");

	// --- Flip iid_a back to A. Second capture; capture_count monotonic.
	gs.outpost_owner[iid_a] = A;
	RunMonthCycle(gs, true);

	t.Case("capture_count_monotonic");
	t.AssertEq(gs.outpost_audit[iid_a].capture_count, 2,
		"second flip bumps capture_count to 2");
	t.AssertEq(gs.outpost_audit[iid_a].founder, A,
		"founder still A after two flips");

	// --- No spurious capture on a no-op cycle (owner unchanged).
	local tick_before = gs.outpost_audit[iid_a].last_capture_tick;
	local count_before = gs.outpost_audit[iid_a].capture_count;
	RunMonthCycle(gs, true);
	t.Case("no_capture_on_noop_cycle");
	t.AssertEq(gs.outpost_audit[iid_a].capture_count, count_before,
		"capture_count not incremented on a cycle with no owner flip");
	t.AssertEq(gs.outpost_audit[iid_a].last_capture_tick, tick_before,
		"last_capture_tick unchanged on a no-flip cycle");
}
