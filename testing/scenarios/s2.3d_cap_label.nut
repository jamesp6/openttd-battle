/*
 * s2.3d_cap_label.nut — Stage 2.3d Phase 5.
 * @requires-grf
 * @requires-company:2
 *
 * Source: design/stage2.3d_tasks.md Phase 5.
 *
 * On capture the label is rewritten to "<CaptorColour>-CAP-<Founder
 * label>" — e.g. capturing "Red-3" with Blue yields "Blue-CAP-Red-3".
 * The captor's global label counter is NOT advanced (only fresh funds
 * mint a new N; captures inherit the founder's number). Puppet liveries
 * are read from the engine rather than assumed, so the expected string
 * is built from the actual colours.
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
    local anchor = gs.NearestLand(_at(cx, cy), 40);
    gs.BuildIndustryNear(op_type, anchor, 25);
    local iid = -1;
    foreach (i, _ in GSIndustryList()) {
        if (GSIndustry.GetIndustryType(i) == op_type) { iid = i; break; }
    }
    t.Case("outpost_built"); t.AssertNeq(iid, -1, "A's Outpost placed");
    if (iid == -1) return;
    gs.outpost_owner[iid] <- A;
    gs.HandleIndustryOpen(iid);

    // Mint the label + base sign under founder A.
    local outposts = gs.GatherOutposts(true);
    gs.SyncLabels(outposts);

    local N = gs.outpost_label_number[iid];
    local founder_base = gs.ColourName(gs.CompanyColourId(A)) + "-" + N;
    t.Case("base_label");
    t.AssertEq(gs.outpost_labels[iid], founder_base,
        "pre-capture label is the founder base \"" + founder_base + "\"");

    local counter_before = gs.global_label_counter;

    // Capture by B (centre overrun surrogate) → detect → relabel.
    gs.outpost_owner[iid] = B;
    gs.DetectAndRecordCaptures(outposts, {});

    local expected = gs.ColourName(gs.CompanyColourId(B)) + "-CAP-" + founder_base;
    t.Case("cap_label");
    t.AssertEq(gs.outpost_labels[iid], expected,
        "captured label is \"" + expected + "\" (Captor-CAP-Founder-N)");

    t.Case("counter_unchanged");
    t.AssertEq(gs.global_label_counter, counter_before,
        "capture does not advance the global label counter");

    // The live sign text matches too.
    t.Case("sign_text_matches");
    if (iid in gs.outpost_label_signs) {
        local sid = gs.outpost_label_signs[iid];
        local cm = GSCompanyMode(B);
        if (GSSign.IsValidSign(sid)) {
            t.AssertEq(GSSign.GetName(sid), expected,
                "live sign renders the CAP label");
        }
    }

    // Idempotency: a monthly SyncLabels recomputes the identical string.
    gs.SyncLabels(outposts);
    t.Case("sync_idempotent");
    t.AssertEq(gs.outpost_labels[iid], expected,
        "monthly SyncLabels reproduces the CAP label, no drift");
}
