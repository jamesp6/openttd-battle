/*
 * s2.3d_capture_on_centre_flip.nut — Stage 2.3d Phase 2.
 * @requires-grf
 * @requires-company:2
 *
 * Source: design/stage2.3d_tasks.md Phase 2.
 *
 * Pushing company B's territory over an Outpost's centre tile transfers
 * logical ownership at end-of-month. We build A's Outpost, confirm
 * logical_owner == A, then flip the centre-tile owner to B (via the
 * outpost_owner override — exactly the value M2 writes into the centre
 * of the ownership_matrix) and run a monthly cycle. logical_owner must
 * flip to B and capture_count bump to 1; the founder stays A.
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

function _reset_state(gs, mate, op_type, A) {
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

    _reset_state(gs, mate, op_type, A);

    local cx = GSMap.GetMapSizeX() / 2;
    local cy = GSMap.GetMapSizeY() / 2;

    // Build A's Outpost; seed audit via the real event path.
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

    t.Case("logical_owner_starts_founder");
    t.AssertTrue(iid in gs.outpost_audit, "audit row exists");
    t.AssertEq(gs.outpost_audit[iid].logical_owner, A,
        "fresh fund: logical_owner == founder A");
    t.AssertEq(gs.LogicalOwner(iid), A, "LogicalOwner() == A pre-capture");

    // First (in-grace) cycle: nobody flipped the centre → no capture.
    RunMonthCycle(gs, true);
    t.Case("no_capture_baseline");
    t.AssertEq(gs.outpost_audit[iid].logical_owner, A,
        "no capture when centre owner unchanged");
    t.AssertEq(gs.outpost_audit[iid].capture_count, 0,
        "capture_count still 0");

    // Flip the centre tile owner to B (M2-overrun surrogate) + cycle.
    gs.outpost_owner[iid] = B;
    RunMonthCycle(gs, true);

    t.Case("logical_owner_flipped");
    t.AssertEq(gs.outpost_audit[iid].logical_owner, B,
        "centre overrun by B → logical_owner flips to B");
    t.AssertEq(gs.LogicalOwner(iid), B, "LogicalOwner() == B post-capture");

    t.Case("capture_recorded");
    t.AssertEq(gs.outpost_audit[iid].capture_count, 1,
        "capture_count bumped to 1");
    t.AssertNeq(gs.outpost_audit[iid].last_capture_tick, -1,
        "last_capture_tick stamped");

    t.Case("founder_immutable");
    t.AssertEq(gs.outpost_audit[iid].founder, A,
        "founder stays A after capture");
}
