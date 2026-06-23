/*
 * s2.3d_delivery_logical_only.nut — Stage 2.3d Phase 3.
 * @requires-grf
 * @requires-company:2
 *
 * Source: design/stage2.3d_tasks.md Phase 3.
 *
 * On a captured Outpost, MATE is CREDITED to the logical owner only. The
 * delivery monitor is per-company, so the GS reads only the logical
 * owner's window — any other company's MATE is never queried and so
 * never enters the owner tally (outpost_mate_in). Here the ORIGINAL
 * owner A (now foreign after B captured the Outpost) "delivers" 50 MATE;
 * the captured Outpost's owner tally must stay 0 because only captor B's
 * window is polled.
 *
 * (Per the 2026-06-22 design call, foreign MATE physically left in the
 * engine stockpile is deliberately NOT drained — a rare, self-inflicted
 * situation for the losing player. This test covers the credit filter,
 * the part that lands GS-side. See design/stage2.3d_notes.md.)
 *
 * Real cargo flow can't run in a scripted GS test, so deliveries are
 * injected through the _MateDeliveredBy seam.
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
    _mock = null;
    function PlaceBoundaryMarker(tile)     { return 0; }
    function RemoveBoundaryMarker(tile, m) { return true; }
    // Injected per-company MATE deliveries for this industry-month.
    function _MateDeliveredBy(company, industry_id) {
        if (this._mock != null && company in this._mock) return this._mock[company];
        return 0;
    }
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

    gs.outpost_mate_in  = {};
    gs.outpost_owner    = {};
    gs.ownership_matrix = {};
    gs.outpost_audit    = {};
    gs.defense_cargo    = mate;
    gs.offense_cargo    = -1;
    gs.outpost_type     = op_type;
    gs.human_company    = A;

    local cx = GSMap.GetMapSizeX() / 2;
    local cy = GSMap.GetMapSizeY() / 2;
    local anchor = gs.NearestLand(_at(cx, cy), 40);
    gs.BuildIndustryNear(op_type, anchor, 25);
    local iid = -1;
    foreach (i, _ in GSIndustryList()) {
        if (GSIndustry.GetIndustryType(i) == op_type) { iid = i; break; }
    }
    t.Case("outpost_built"); t.AssertNeq(iid, -1, "Outpost placed");
    if (iid == -1) return;

    // Captured Outpost: founder A, logical owner B.
    gs.outpost_audit[iid] <- {
        founder = A, logical_owner = B, last_capture_tick = 1, capture_count = 1,
    };
    t.Case("captured_state");
    t.AssertEq(gs.LogicalOwner(iid), B, "logical owner is B (captor)");

    gs._mock = {};
    gs._mock[A] <- 50;   // foreign (original owner) delivers 50
    gs._mock[B] <- 0;    // logical owner delivers nothing

    local outposts = { list = [ { id = iid, stockpile = 0 } ], seen = {} };
    gs.PollOutpostMateDeliveries(outposts);

    t.Case("owner_credit_zero");
    t.AssertEq(gs.outpost_mate_in[iid], 0,
        "owner MATE tally is 0 — only captor B's window is polled, so " +
        "A's foreign 50 is never credited");
    t.AssertEq(outposts.list[0].mate_delivered, 0,
        "op.mate_delivered mirror is 0");
}
