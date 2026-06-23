/*
 * s2.3d_pulse_from_captor.nut — Stage 2.3d Phase 4.
 * @requires-grf
 * @requires-company:2
 *
 * Source: design/stage2.3d_tasks.md Phase 4.
 *
 * A captured Outpost fires pulses on behalf of its CAPTOR. Targeting
 * recomputes "nearest enemy" from the captor's perspective, so an
 * Outpost that is friendly to the founder but hostile to the captor (or
 * vice-versa) is reclassified.
 *
 * Setup: attacker X is founded by A but captured by B (logical_owner =
 * B). Two candidates in range:
 *   - enemy_B: logically owned by B → FRIENDLY to the captor, must be
 *     skipped (even though it is the closer of the two).
 *   - enemy_A: logically owned by A → HOSTILE to the captor, the only
 *     valid target.
 * FindNearestEligibleEnemy must return enemy_A. A founder-based bug
 * would invert this and pick enemy_B.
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
    _stock = null;
    function PlaceBoundaryMarker(tile)     { return 0; }
    function RemoveBoundaryMarker(tile, m) { return true; }
    // Inject defence stockpile so candidates are eligible without a
    // real cargo rig (FindNearestEligibleEnemy skips stock <= 0).
    function _OutpostStock(industry_id) {
        if (this._stock != null && industry_id in this._stock) return this._stock[industry_id];
        return 0;
    }
}

function _build_outpost_near(gs, op_type, tile, existing) {
    gs.BuildIndustryNear(op_type, tile, 25);
    foreach (i, _ in GSIndustryList()) {
        if (GSIndustry.GetIndustryType(i) != op_type) continue;
        if (i in existing) continue;
        existing[i] <- true;
        return i;
    }
    return -1;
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

    gs.outpost_owner    = {};
    gs.ownership_matrix = {};
    gs.outpost_audit    = {};
    gs.defense_cargo    = mate;
    gs.offense_cargo    = -1;
    gs.outpost_type     = op_type;
    gs.human_company    = A;

    // This test isolates the OWNER-classification logic (captor-friendly
    // vs captor-hostile), not the distance gate. BuildIndustryNear may
    // relocate Outposts well off their requested tiles, so widen the
    // auto-target range to cover the whole region and remove distance as
    // a variable.
    Config.pulse_auto_range = 250;

    local cx = GSMap.GetMapSizeX() / 2;
    local cy = GSMap.GetMapSizeY() / 2;
    local seen = {};

    // Attacker X — founded by A, captured by B. enemy_B closer (+15),
    // enemy_A farther (+30); both inside pulse_auto_range (40).
    local iid_X = _build_outpost_near(gs, op_type, gs.NearestLand(_at(cx, cy), 40), seen);
    local iid_B = _build_outpost_near(gs, op_type, gs.NearestLand(_at(cx + 15, cy), 40), seen);
    local iid_A = _build_outpost_near(gs, op_type, gs.NearestLand(_at(cx + 30, cy), 40), seen);
    t.Case("three_outposts");
    t.AssertTrue(iid_X != -1 && iid_B != -1 && iid_A != -1,
        "attacker + two candidate Outposts placed");
    if (iid_X == -1 || iid_B == -1 || iid_A == -1) return;

    gs.outpost_audit[iid_X] <- { founder = A, logical_owner = B, last_capture_tick = 1, capture_count = 1 };
    gs.outpost_audit[iid_B] <- { founder = B, logical_owner = B, last_capture_tick = -1, capture_count = 0 };
    gs.outpost_audit[iid_A] <- { founder = A, logical_owner = A, last_capture_tick = -1, capture_count = 0 };

    // Both candidates must be garrisoned (FindNearestEligibleEnemy skips
    // stockpile <= 0 targets) — injected via the _OutpostStock seam.
    gs._stock = {};
    gs._stock[iid_B] <- 100;
    gs._stock[iid_A] <- 100;

    t.Case("attacker_logical_owner");
    t.AssertEq(gs.LogicalOwner(iid_X), B, "attacker fires as captor B");

    // Diagnostics — isolate which filter governs the result.
    t.Case("diag_owners");
    t.AssertEq(gs.LogicalOwner(iid_A), A, "iid_A logical owner = A (enemy of B)");
    t.AssertEq(gs.LogicalOwner(iid_B), B, "iid_B logical owner = B (friendly to B)");
    t.Case("diag_stock");
    t.AssertEq(gs._OutpostStock(iid_A), 100, "iid_A stock injected = 100");
    t.AssertEq(gs._OutpostStock(iid_B), 100, "iid_B stock injected = 100");
    t.Case("diag_distance");
    local axc = gs.OutpostClaimCentre(iid_X);
    local aac = gs.OutpostClaimCentre(iid_A);
    local dx = GSMap.GetTileX(axc) - GSMap.GetTileX(aac); if (dx < 0) dx = -dx;
    local dy = GSMap.GetTileY(axc) - GSMap.GetTileY(aac); if (dy < 0) dy = -dy;
    local cheb = (dx > dy) ? dx : dy;
    t.AssertTrue(cheb <= Config.pulse_auto_range,
        "iid_A within range (cheb=" + cheb + " <= " + Config.pulse_auto_range + ")");

    local target = gs.FindNearestEligibleEnemy(iid_X);

    t.Case("targets_hostile_to_captor");
    t.AssertEq(target, iid_A,
        "pulse targets enemy_A (hostile to captor B), not the closer " +
        "enemy_B which is friendly to B");
    t.AssertNeq(target, iid_B,
        "captor-friendly Outpost is excluded even though it is nearer");
}
