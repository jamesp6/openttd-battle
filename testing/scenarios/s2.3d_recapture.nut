/*
 * s2.3d_recapture.nut — Stage 2.3d Phase 2.
 * @requires-grf
 * @requires-company:2
 *
 * Source: design/stage2.3d_tasks.md Phase 2.
 *
 * Re-capture is symmetric: a centre tile that flips away from the
 * founder and then back transfers ownership again each time. We drive
 * founder A → captor B → back to A through in-grace monthly cycles
 * (grace suspends the pulse pipeline so the engine stockpile is a
 * stable witness) and assert two transfers plus stockpile inheritance —
 * the MATE garrison stays physically in place and becomes whichever
 * company currently holds the Outpost.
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
    local a_anchor = gs.NearestLand(_at(cx, cy), 40);
    gs.BuildIndustryNear(op_type, a_anchor, 25);
    local iid = -1;
    foreach (i, _ in GSIndustryList()) {
        if (GSIndustry.GetIndustryType(i) == op_type) { iid = i; break; }
    }
    t.Case("outpost_built"); t.AssertNeq(iid, -1, "A's Outpost placed");
    if (iid == -1) return;
    gs.outpost_owner[iid] <- A;
    gs.HandleIndustryOpen(iid);

    // Stockpile inheritance is STRUCTURAL: the capture path never
    // touches the engine MATE buffer (incoming_cargo_waiting), so
    // whatever garrison the Outpost holds simply becomes the new owner's
    // reserve. There is no script-side stockpile writer to seed an
    // arbitrary value, so we snapshot the Outpost's natural stockpile
    // and assert it is byte-for-byte unchanged across both transfers —
    // i.e. the capture inherits rather than resets it.
    local garrison0 = GSIndustry.GetStockpiledCargo(iid, mate);
    t.Case("garrison_snapshot");
    t.AssertTrue(garrison0 >= 0, "baseline stockpile readable (" + garrison0 + ")");

    // Capture 1: A -> B.
    gs.outpost_owner[iid] = B;
    RunMonthCycle(gs, true);
    t.Case("first_transfer");
    t.AssertEq(gs.outpost_audit[iid].logical_owner, B,
        "first overrun: logical_owner = B");
    t.AssertEq(gs.outpost_audit[iid].capture_count, 1,
        "capture_count = 1");
    t.AssertEq(GSIndustry.GetStockpiledCargo(iid, mate), garrison0,
        "stockpile inherited intact by B (capture does not mutate it)");

    // Capture 2: B -> A (back to the original founder).
    gs.outpost_owner[iid] = A;
    RunMonthCycle(gs, true);
    t.Case("second_transfer");
    t.AssertEq(gs.outpost_audit[iid].logical_owner, A,
        "re-capture: logical_owner back to A");
    t.AssertEq(gs.outpost_audit[iid].capture_count, 2,
        "capture_count monotonic = 2");
    t.AssertEq(GSIndustry.GetStockpiledCargo(iid, mate), garrison0,
        "stockpile inherited intact again on re-capture");

    t.Case("founder_immutable");
    t.AssertEq(gs.outpost_audit[iid].founder, A,
        "founder stays A through both transfers");
}
