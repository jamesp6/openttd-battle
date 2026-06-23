/*
 * s2.3d_delivery_new_owner.nut — Stage 2.3d Phase 3.
 * @requires-grf
 * @requires-company:2
 *
 * Source: design/stage2.3d_tasks.md Phase 3.
 *
 * Mirror of s2.3d_delivery_logical_only: when the NEW logical owner
 * (captor B) delivers MATE to the captured Outpost, that delivery IS
 * credited — B's window is the one the GS polls, so B's owner tally
 * rises. Confirms the credit follows the captor after capture.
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

    gs._mock = {};
    gs._mock[A] <- 0;    // foreign delivers nothing
    gs._mock[B] <- 50;   // logical owner delivers 50

    local outposts = { list = [ { id = iid, stockpile = 0 } ], seen = {} };
    gs.PollOutpostMateDeliveries(outposts);

    t.Case("owner_credit_rises");
    t.AssertEq(gs.outpost_mate_in[iid], 50,
        "owner MATE tally credits captor B's 50 delivered");
    t.AssertEq(outposts.list[0].mate_delivered, 50,
        "op.mate_delivered mirror is 50");
}
