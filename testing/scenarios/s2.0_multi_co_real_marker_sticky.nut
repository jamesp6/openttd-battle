/*
 * s2.0_multi_co_real_marker_sticky.nut
 * @long
 * @requires-grf
 * @requires-company:2
 *
 * Multi-company sticky-while-active retention with REAL engine marker
 * placement (Auz Fences object via GSObject.BuildObject) — no mocks
 * on PlaceBoundaryMarker / RemoveBoundaryMarker.
 *
 * s2.0_dummy_grace_boundary_retention stubs both calls so the
 * `GSCompanyMode(non_human_AI_company)` engine path never gets
 * exercised. Real-game players see boundary markers placed under
 * other companies' liveries — if the engine quietly refuses the place
 * (CheckTileOwnership-style gate) the GS would silently drop the
 * tracking entry and the visible perimeter would have holes around
 * captured outposts. This test catches that regression.
 *
 * Flow:
 *   1. Build 2 outposts: O1 under company A, O2 under company B.
 *      Both far apart (no claim overlap).
 *   2. Grace month — each outpost claims max_radius. Markers placed
 *      under A's mode for A's tiles, B's mode for B's tiles.
 *   3. Post-grace months 1..3 — neither outpost is supplied, both go
 *      to r=0. Sticky-while-active retains tiles for BOTH owners.
 *      Marker count per owner must NOT drop.
 */
require("modgs.nut");
require("cycle.nut");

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

function _count_markers_for(gs, owner) {
    local n = 0;
    foreach (t, o in gs.boundary_signs_owner) {
        if (o == owner && (t in gs.boundary_signs)) n++;
    }
    return n;
}

function RunTests(t) {
    local gs = MainGS();   // production class, no mocks
    local companies = _wait_company_count(2, 200);
    t.Case("two_companies");
    t.AssertTrue(companies.len() >= 2,
        "need 2 puppet companies (got " + companies.len() + ")");
    if (companies.len() < 2) return;
    local A = companies[0];
    local B = companies[1];

    local mate    = gs.FindDefenseCargo();
    local op_type = gs.FindOutpostType();
    t.Case("setup_resolves");
    t.AssertTrue(mate != -1 && op_type != -1, "MATE + Outpost types resolved");
    if (mate == -1 || op_type == -1) return;

    gs.boundary_fence_type  = gs.FindBoundaryFenceType();
    gs.boundary_use_objects = (gs.boundary_fence_type != -1);
    t.Case("boundary_fence_resolved");
    t.AssertTrue(gs.boundary_use_objects,
        "Auz Fences object type resolved (test needs real-object path)");

    // Minimal init.
    gs.outpost_owner             = {};
    gs.ownership_matrix          = {};
    gs.outpost_label_owner       = {};
    gs.outpost_label_number      = {};
	gs.global_label_counter = 1;
    gs.outpost_signs             = {};
    gs.outpost_labels            = {};
    gs.outpost_label_signs       = {};
    gs.outpost_warned            = {};
    gs.boundary_signs            = {};
    gs.boundary_signs_owner      = {};
    gs.pending_removal           = {};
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

    local cx = GSMap.GetMapSizeX() / 2;
    local cy = GSMap.GetMapSizeY() / 2;
    local sep = Config.territory_radius * 3;

    local oA_anchor = gs.NearestLand(_at(cx - sep, cy), 40);
    gs.BuildIndustryNear(op_type, oA_anchor, 25);
    local iidA = -1;
    foreach (i, _ in GSIndustryList()) {
        if (GSIndustry.GetIndustryType(i) == op_type) { iidA = i; break; }
    }
    t.Case("oA_built"); t.AssertNeq(iidA, -1, "outpost A placed");
    if (iidA == -1) return;
    gs.outpost_owner[iidA] <- A;

    local oB_anchor = gs.NearestLand(_at(cx + sep, cy), 40);
    gs.BuildIndustryNear(op_type, oB_anchor, 25);
    local iidB = -1;
    foreach (i, _ in GSIndustryList()) {
        if (GSIndustry.GetIndustryType(i) == op_type && i != iidA) {
            iidB = i; break;
        }
    }
    t.Case("oB_built"); t.AssertNeq(iidB, -1, "outpost B placed");
    if (iidB == -1) return;
    gs.outpost_owner[iidB] <- B;

    // --- Grace month ---------------------------------------------------
    RunMonthCycle(gs, true);
    local A_grace = _count_markers_for(gs, A);
    local B_grace = _count_markers_for(gs, B);

    t.Case("A_grace_markers_placed");
    t.AssertTrue(A_grace > 0,
        "company A got real engine markers placed under A's mode " +
        "(count=" + A_grace + ")");
    t.Case("B_grace_markers_placed");
    t.AssertTrue(B_grace > 0,
        "company B got real engine markers placed under B's mode " +
        "(count=" + B_grace + "). This is the path mocked tests miss.");

    // --- Post-grace 3 months, both outposts empty ----------------------
    foreach (m in [1, 2, 3]) {
        RunMonthCycle(gs, false);
        local A_now = _count_markers_for(gs, A);
        local B_now = _count_markers_for(gs, B);
        t.Case("month" + m + "_A_retained");
        t.AssertEq(A_now, A_grace,
            "month " + m + " post-grace: A's marker count stable " +
            "(grace=" + A_grace + " now=" + A_now + ")");
        t.Case("month" + m + "_B_retained");
        t.AssertEq(B_now, B_grace,
            "month " + m + " post-grace: B's marker count stable " +
            "(grace=" + B_grace + " now=" + B_now + ")");
    }
}
