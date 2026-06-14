/*
 * s2.0_label_unique_on_capture.nut
 * @requires-grf
 * @requires-company:2
 *
 * User report (2026-06-13, backlog #100 sibling): "An outpost that
 * changed hands has the same id as another outpost. Index shall be
 * unique."
 *
 * 2026-06-13 revised model: all outposts share a SINGLE GLOBAL
 * counter (global_label_counter). N is minted ONCE on first sight
 * and never changes — not on ownership transfer, not on colour
 * change. Only the colour part of "Colour-N" re-derives to the
 * current owner's livery. Because every N is globally unique,
 * collisions between Green-3 and another Green-3 are impossible.
 *
 * Test flow:
 *   1. Build TWO outposts owned by company A.
 *   2. SyncLabels → outposts get N=1, N=2 (global, in iteration order).
 *   3. Transfer outpost 2 to company B (simulate M2 capture).
 *   4. SyncLabels → outpost 2's owner refreshes to B but its N STAYS.
 *   5. Build a THIRD outpost owned by B.
 *   6. SyncLabels → third outpost mints N=3 from the global counter.
 *   7. Assert: every N globally unique AND outpost_label_owner
 *      reflects the current owner.
 *
 * Mock layer: TestGS replaces the sign-placement engine calls so the
 * test reads state from outpost_label_number + outpost_label_owner +
 * outpost_labels (the canonical record).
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
    t.AssertTrue(mate != -1 && op_type != -1,
        "MATE + Outpost type resolved");
    if (mate == -1 || op_type == -1) return;

    // Minimal state init.
    gs.outpost_owner             = {};
    gs.ownership_matrix          = {};
    gs.outpost_labels            = {};
    gs.outpost_label_signs       = {};
    gs.outpost_label_number      = {};
    gs.outpost_label_owner       = {};
	gs.global_label_counter = 1;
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

    // Build two outposts well apart so M2 doesn't accidentally flip
    // them off each other.
    local cx = GSMap.GetMapSizeX() / 2;
    local cy = GSMap.GetMapSizeY() / 2;
    local sep = Config.territory_radius * 3;

    local o1_anchor = gs.NearestLand(_at(cx - sep, cy), 40);
    gs.BuildIndustryNear(op_type, o1_anchor, 25);
    local iid1 = -1;
    foreach (i, _ in GSIndustryList()) {
        if (GSIndustry.GetIndustryType(i) == op_type) { iid1 = i; break; }
    }
    t.Case("o1_built"); t.AssertNeq(iid1, -1, "outpost 1 placed");
    if (iid1 == -1) return;
    gs.outpost_owner[iid1] <- A;

    local o2_anchor = gs.NearestLand(_at(cx + sep, cy), 40);
    gs.BuildIndustryNear(op_type, o2_anchor, 25);
    local iid2 = -1;
    foreach (i, _ in GSIndustryList()) {
        if (GSIndustry.GetIndustryType(i) == op_type && i != iid1) {
            iid2 = i; break;
        }
    }
    t.Case("o2_built"); t.AssertNeq(iid2, -1, "outpost 2 placed");
    if (iid2 == -1) return;
    gs.outpost_owner[iid2] <- A;

    // Drive SyncLabels with both outposts under A.
    local outposts1 = gs.GatherOutposts(true);
    gs.SyncLabels(outposts1);

    t.Case("o1_label_minted");
    t.AssertTrue(iid1 in gs.outpost_label_number,
        "outpost 1 has a label number");
    t.Case("o2_label_minted");
    t.AssertTrue(iid2 in gs.outpost_label_number,
        "outpost 2 has a label number");

    local o1_n_initial = gs.outpost_label_number[iid1];
    local o2_n_initial = gs.outpost_label_number[iid2];
    t.Case("a_labels_distinct");
    t.AssertNeq(o1_n_initial, o2_n_initial,
        "outposts 1 + 2 owned by A have distinct N (" + o1_n_initial +
        " vs " + o2_n_initial + ")");
    t.Case("a_label_owner_recorded");
    t.AssertEq(gs.outpost_label_owner[iid1], A,
        "outpost 1 label owner = A");
    t.AssertEq(gs.outpost_label_owner[iid2], A,
        "outpost 2 label owner = A");

    // --- Simulate M2 capture: outpost 2 flips to B. ----------------
    gs.outpost_owner[iid2] = B;
    local outposts2 = gs.GatherOutposts(true);
    gs.SyncLabels(outposts2);

    t.Case("o2_owner_refreshed");
    t.AssertEq(gs.outpost_label_owner[iid2], B,
        "after capture, outpost 2's label owner record = B");
    t.Case("o2_number_unchanged");
    t.AssertEq(gs.outpost_label_number[iid2], o2_n_initial,
        "outpost 2's N stays at " + o2_n_initial +
        " across transfer (numbers are permanent under the global " +
        "counter model — only the colour part of the label changes hands)");

    local o2_n_after_capture = gs.outpost_label_number[iid2];

    // --- Build outpost 3 owned by B. -------------------------------
    local o3_anchor = gs.NearestLand(_at(cx, cy + sep), 40);
    gs.BuildIndustryNear(op_type, o3_anchor, 25);
    local iid3 = -1;
    foreach (i, _ in GSIndustryList()) {
        if (GSIndustry.GetIndustryType(i) == op_type &&
            i != iid1 && i != iid2) { iid3 = i; break; }
    }
    t.Case("o3_built"); t.AssertNeq(iid3, -1, "outpost 3 placed");
    if (iid3 == -1) return;
    gs.outpost_owner[iid3] <- B;

    local outposts3 = gs.GatherOutposts(true);
    gs.SyncLabels(outposts3);

    t.Case("o3_label_minted");
    t.AssertTrue(iid3 in gs.outpost_label_number,
        "outpost 3 has a label number");
    t.AssertEq(gs.outpost_label_owner[iid3], B,
        "outpost 3 label owner = B");

    // The crux: every N is globally unique regardless of owner.
    t.Case("b_labels_unique");
    t.AssertNeq(gs.outpost_label_number[iid2], gs.outpost_label_number[iid3],
        "two B-owned outposts must have unique N " +
        "(iid2=" + o2_n_after_capture +
        ", iid3=" + gs.outpost_label_number[iid3] + ")");

    // Full uniqueness check: no two outposts share the same N at all.
    t.Case("global_N_unique");
    local seen = {};
    foreach (id, n in gs.outpost_label_number) {
        t.AssertTrue(!(n in seen),
            "duplicate N=" + n + " on outposts " +
            (n in seen ? seen[n] : "") + " and " + id);
        seen[n] <- id;
    }
}
