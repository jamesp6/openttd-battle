/*
 * s2.3d_no_capture_edge_only.nut — Stage 2.3d Phase 2.
 * @requires-grf
 * @requires-company:2
 *
 * Source: design/stage2.3d_tasks.md Phase 2.
 *
 * Capture is a SINGLE-TILE test on the centre (tower) tile, offset
 * (1,1) of the 3×3 footprint. An enemy claim that covers a footprint
 * EDGE but not the centre must NOT transfer ownership. We drive
 * DetectAndRecordCaptures directly against a hand-built ownership_matrix
 * so we can place the enemy on an edge tile only (the whole-Outpost
 * outpost_owner override can't express per-tile coverage). A positive
 * control then puts the enemy ON the centre tile and confirms the same
 * code path DOES capture — proving the negative is the edge rule, not a
 * dead detector.
 */
require("modgs.nut");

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
    function PlaceBoundaryMarker(tile)     { return 0; }
    function RemoveBoundaryMarker(tile, m) { return true; }
}

function RunTests(t) {
    local gs = TestGS();
    local companies = _wait_companies(2, 200);
    t.Case("two_companies");
    t.AssertTrue(companies.len() >= 2, "two puppet companies required");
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
    gs.outpost_offense_component = {};
    gs.outpost_troops_last_month = {};
    gs.outpost_audit             = {};
    gs.outpost_label_number      = {};
    gs.global_label_counter      = 1;
    gs.defense_cargo             = mate;
    gs.offense_cargo             = -1;
    gs.outpost_type              = op_type;
    gs.human_company             = A;
    gs.training_dummy_iid        = -1;

    local cx = GSMap.GetMapSizeX() / 2;
    local cy = GSMap.GetMapSizeY() / 2;
    local a_anchor = gs.NearestLand(_at(cx, cy), 40);
    gs.BuildIndustryNear(op_type, a_anchor, 25);
    local iid = -1;
    foreach (i, _ in GSIndustryList()) {
        if (GSIndustry.GetIndustryType(i) == op_type) { iid = i; break; }
    }
    t.Case("outpost_built"); t.AssertNeq(iid, -1, "A's Outpost placed");
    if (iid == -1) return;

    // Seed founder A via the event path, then DROP the override so
    // OutpostOwner resolves purely from ownership_matrix + the
    // human_company (= A) neutral fallback.
    gs.outpost_owner[iid] <- A;
    gs.HandleIndustryOpen(iid);
    gs.outpost_owner = {};

    local centre = gs.OutpostClaimCentre(iid);
    local anchor = GSIndustry.GetLocation(iid);   // footprint NW corner = an edge
    t.Case("centre_distinct_from_edge");
    t.AssertNeq(centre, anchor, "centre tile (1,1) differs from the NW edge tile");

    local outposts = gs.GatherOutposts(true);

    // --- Negative: enemy on an EDGE tile only, centre still neutral. --
    gs.ownership_matrix = {};
    gs.ownership_matrix[anchor] <- B;   // edge covered by B
    // centre deliberately absent → OutpostOwner falls back to A.
    t.Case("centre_resolves_to_founder");
    t.AssertEq(gs.OutpostOwner(iid), A,
        "edge-only enemy: centre tile still resolves to founder A");

    gs.DetectAndRecordCaptures(outposts, {});
    t.Case("no_capture_edge_only");
    t.AssertEq(gs.outpost_audit[iid].logical_owner, A,
        "edge coverage does NOT transfer ownership");
    t.AssertEq(gs.outpost_audit[iid].capture_count, 0,
        "capture_count stays 0 for edge-only coverage");

    // --- Positive control: enemy ON the centre tile. -----------------
    gs.ownership_matrix = {};
    gs.ownership_matrix[centre] <- B;
    t.Case("centre_resolves_to_enemy");
    t.AssertEq(gs.OutpostOwner(iid), B,
        "centre tile now owned by B");

    gs.DetectAndRecordCaptures(outposts, {});
    t.Case("capture_on_centre");
    t.AssertEq(gs.outpost_audit[iid].logical_owner, B,
        "centre coverage DOES transfer ownership to B");
    t.AssertEq(gs.outpost_audit[iid].capture_count, 1,
        "capture_count bumps to 1 on centre overrun");
}
