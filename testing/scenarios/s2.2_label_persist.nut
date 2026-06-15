/*
 * s2.2_label_persist.nut — Stage 2.2 Phase 4.
 * @requires-grf
 * @requires-company:2
 *
 * Source: design/stage2.2_tasks.md Phase 4; design/stage2.2_notes.md
 * decision matrix (Option A — bare founder label, default).
 *
 * Phase 4 rule: a captured Outpost's "<Colour>-<N>" label keeps the
 * FOUNDER's colour forever, even after another company takes control.
 * The current owner is read from the territory map, not from the
 * label text.
 *
 * Flow:
 *   1. Build one Outpost owned by company A.
 *   2. SyncLabels seeds outpost_audit[iid].founder = A and writes
 *      outpost_labels[iid] = "<A-colour>-1".
 *   3. Transfer the Outpost to B (M2 capture surrogate: flip
 *      outpost_owner override; territory map flip would also work but
 *      is heavier to stage).
 *   4. SyncLabels again. The label text must STILL start with A's
 *      colour name; the audit founder must STILL be A.
 *
 * Subclasses MainGS to skip engine sign placement; the canonical
 * record is outpost_labels + outpost_audit, which the test reads
 * directly.
 */
require("modgs.nut");

function _at(x, y) { return GSMap.GetTileIndex(x, y); }

function _wait_company_count(n, max_polls) {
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
	function PlaceBoundaryMarker(tile)        { return 0; }
	function RemoveBoundaryMarker(tile, m)    { return true; }
}

// Resolve a company's colour name by entering its CompanyMode and
// reading the primary livery colour, then mapping through the GS's
// own ColourName helper. Mirrors the path SyncLabels uses internally.
function _colour_name_of(gs, cid) {
	local cm = GSCompanyMode(cid);
	local cl = GSCompany.GetPrimaryLiveryColour(GSCompany.LS_DEFAULT);
	return gs.ColourName(cl);
}

function RunTests(t) {
	local gs = TestGS();
	local companies = _wait_company_count(2, 200);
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

	gs.outpost_owner             = {};
	gs.ownership_matrix          = {};
	gs.outpost_labels            = {};
	gs.outpost_label_signs       = {};
	gs.outpost_label_number      = {};
	gs.outpost_label_owner       = {};
	gs.outpost_audit             = {};
	gs.global_label_counter      = 1;
	gs.outpost_warned            = {};
	gs.outpost_signs             = {};
	gs.outpost_offense_component = {};
	gs.outpost_troops_last_month = {};
	gs.outpost_mate_in           = {};
	gs.outpost_dmg_dealt_lm      = {};
	gs.outpost_dmg_received_lm   = {};
	gs.last_known_company_colour = {};
	gs.defense_cargo             = mate;
	gs.offense_cargo             = -1;
	gs.outpost_type              = op_type;
	gs.human_company             = A;
	gs.boundary_use_objects      = false;
	gs.boundary_fence_type       = -1;

	// Build outpost on neutral land near the map centre.
	local cx = GSMap.GetMapSizeX() / 2;
	local cy = GSMap.GetMapSizeY() / 2;
	local anchor = gs.NearestLand(_at(cx, cy), 40);
	gs.BuildIndustryNear(op_type, anchor, 25);
	local iid = -1;
	foreach (i, _ in GSIndustryList()) {
		if (GSIndustry.GetIndustryType(i) == op_type) { iid = i; break; }
	}
	t.Case("outpost_built"); t.AssertNeq(iid, -1, "outpost placed");
	if (iid == -1) return;
	gs.outpost_owner[iid] <- A;
	// Simulate the industry-open event having seeded the audit row
	// (the real event path is exercised inside HandleIndustryOpen; in
	// this pure-label test we don't drive the event drain, so seed
	// directly).
	gs.EnsureAudit(iid, A);

	// --- Initial label under founder A --------------------------------
	local outposts1 = gs.GatherOutposts(true);
	gs.SyncLabels(outposts1);

	t.Case("initial_audit_recorded");
	t.AssertTrue(iid in gs.outpost_audit,
		"audit row created for outpost");
	t.AssertEq(gs.outpost_audit[iid].founder, A,
		"founder = A in audit row");

	local a_colour = _colour_name_of(gs, A);
	local b_colour = _colour_name_of(gs, B);
	t.Case("colours_distinct");
	t.AssertNeq(a_colour, b_colour,
		"companies A and B must have distinct livery colours " +
		"(A=" + a_colour + ", B=" + b_colour + ")");
	if (a_colour == b_colour) return;   // can't distinguish under-test if equal

	local initial_label = gs.outpost_labels[iid];
	t.Case("initial_label_colour");
	t.AssertTrue(initial_label.find(a_colour) == 0,
		"initial label '" + initial_label + "' starts with A's colour '" +
		a_colour + "'");

	// --- Capture: flip ownership to B ---------------------------------
	gs.outpost_owner[iid] = B;
	local outposts2 = gs.GatherOutposts(true);
	gs.SyncLabels(outposts2);

	t.Case("audit_founder_unchanged");
	t.AssertEq(gs.outpost_audit[iid].founder, A,
		"audit founder still A after capture by B");

	t.Case("label_colour_persists");
	local post_label = gs.outpost_labels[iid];
	t.AssertTrue(post_label.find(a_colour) == 0,
		"post-capture label '" + post_label +
		"' still starts with FOUNDER A's colour '" + a_colour +
		"' (not B's '" + b_colour + "')");

	t.Case("label_text_unchanged");
	t.AssertEq(post_label, initial_label,
		"label text identical pre/post capture (Option A bare founder)");

	t.Case("label_number_unchanged");
	t.AssertEq(gs.outpost_label_number[iid], 1,
		"label number N still 1 after capture");
}
