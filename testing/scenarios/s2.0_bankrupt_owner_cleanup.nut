/*
 * s2.0_bankrupt_owner_cleanup.nut
 * @requires-grf
 * @requires-company
 *
 * Locks the contract (2026-06-14): when an owner in ownership_matrix
 * is no longer a valid engine company (bankrupt / removed / never
 * existed), its tiles MUST revert to neutral on the next monthly
 * cycle. Active_owners excludes invalid company IDs so the
 * sticky-while-active rule fails for them, and ApplyM2Transitions
 * drops their tiles back to neutral.
 *
 * Synthetic — no real bankruptcy machinery. We simulate by setting
 * outpost_owner to a sentinel company id (99) that
 * GSCompany.ResolveCompanyID does NOT recognise. The bankrupt-owner
 * exclusion in ProcessMonthEnd's active_owners loop should then
 * leave 99 out of active_owners, and sticky-retain fails for
 * everything previously owned by 99.
 */
require("modgs.nut");
require("cycle.nut");

function _at(x, y) { return GSMap.GetTileIndex(x, y); }

function _wait_company(max_polls) {
    for (local i = 0; i < max_polls; i++) {
        for (local c = 0; c < 8; c++) {
            if (GSCompany.ResolveCompanyID(c) != GSCompany.COMPANY_INVALID) return c;
        }
        GSController.Sleep(10);
    }
    return GSCompany.COMPANY_INVALID;
}

class TestGS extends MainGS {
    function PlaceBoundaryMarker(tile)        { return 0; }
    function RemoveBoundaryMarker(tile, m)    { return true; }
}

function _count_owned_tiles(gs, owner) {
    local n = 0;
    foreach (t, o in gs.ownership_matrix) {
        if (o == owner) n++;
    }
    return n;
}

function RunTests(t) {
    local gs = TestGS();
    local real_co = _wait_company(200);
    t.Case("real_company"); t.AssertNeq(real_co, GSCompany.COMPANY_INVALID, "real puppet exists");
    if (real_co == GSCompany.COMPANY_INVALID) return;

    local mate    = gs.FindDefenseCargo();
    local op_type = gs.FindOutpostType();
    t.Case("setup");
    t.AssertTrue(mate != -1 && op_type != -1, "MATE + Outpost type resolved");
    if (mate == -1 || op_type == -1) return;

    // Init state.
    gs.outpost_owner             = {};
    gs.ownership_matrix          = {};
    gs.outpost_label_owner       = {};
    gs.outpost_label_number      = {};
    gs.global_label_counter      = 1;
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
    gs.human_company             = real_co;

    // Build outpost. Tag it as owned by the BANKRUPT sentinel (99).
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

    local BANKRUPT = 99;
    gs.outpost_owner[iid] <- BANKRUPT;

    t.Case("bankrupt_id_invalid_in_engine");
    t.AssertEq(GSCompany.ResolveCompanyID(BANKRUPT),
               GSCompany.COMPANY_INVALID,
               "company id 99 must not exist (test depends on this)");

    // --- Grace month: outpost owned by BANKRUPT claims max_radius. -----
    // active_owners excludes BANKRUPT (ResolveCompanyID fails), so
    // ApplyM2Transitions assigns tiles to the CLAIMANT (BANKRUPT)
    // anyway — sticky check is only consulted when there are NO
    // claimants. So tiles do get owner=BANKRUPT in the grace month.
    RunMonthCycle(gs, true);
    local grace_bankrupt = _count_owned_tiles(gs, BANKRUPT);
    t.Case("grace_bankrupt_owns_claim");
    t.AssertTrue(grace_bankrupt > 0,
        "in-grace claim still flows through ApplyM2Transitions for " +
        "the bankrupt owner (count=" + grace_bankrupt + ") — the " +
        "exclusion lives in the sticky path, not the explicit-claim path");

    // --- Post-grace month: claim drops to 0 (stockpile=0, r=0). -------
    // sticky-while-active needs BANKRUPT in active_owners to retain
    // the tiles. With the bankrupt-exclusion fix in place, BANKRUPT
    // is NOT in active_owners → all its tiles revert to neutral.
    RunMonthCycle(gs, false);
    local post_bankrupt = _count_owned_tiles(gs, BANKRUPT);
    t.Case("post_grace_bankrupt_tiles_dropped");
    t.AssertEq(post_bankrupt, 0,
        "post-grace: BANKRUPT (99) tiles must revert to neutral " +
        "because ResolveCompanyID(99) returns COMPANY_INVALID and " +
        "the active_owners exclusion (lifecycle.nut 2026-06-14) drops " +
        "the owner from sticky-retention. Got " + post_bankrupt +
        " tiles still attributed to BANKRUPT.");

    // --- Second post-grace month: matrix stays clean. -----------------
    RunMonthCycle(gs, false);
    local post2_bankrupt = _count_owned_tiles(gs, BANKRUPT);
    t.Case("post2_bankrupt_stays_zero");
    t.AssertEq(post2_bankrupt, 0,
        "subsequent months: BANKRUPT stays at 0 tiles (no re-acquire)");
}
