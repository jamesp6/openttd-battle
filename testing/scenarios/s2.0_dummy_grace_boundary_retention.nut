/*
 * s2.0_dummy_grace_boundary_retention.nut
 * @requires-grf
 * @requires-company:2
 *
 * User report (2026-06-12, backlog #100): "An outpost auto-spawned at
 * game start (and so owned by the training-dummy AI's company, not the
 * human company) loses ALL of its border markers at grace-end. Other
 * stocked outposts (player-owned) retain theirs."
 *
 * Sibling test to s2.0_territory_grace_boundary_retention which pins
 * the SAME contract for a PLAYER-OWNED empty outpost. That test
 * passes, so the production path retains markers when
 *   outpost_owner[iid] == this.human_company.
 *
 * This test exercises the case the sibling can't:
 *   outpost_owner[iid] != this.human_company.
 * Both the empty-outpost path (per the user report) and an additional
 * cross-check where the dummy's outpost is the ONLY outpost the dummy
 * owns (so dummy still appears in active_owners → sticky-while-active
 * should fire). If the sibling passes and this fails, the bug is
 * specific to the multi-company ownership lookup somewhere in the
 * monthly orchestration (suspects: OutpostOwner fallback, active_owners
 * key type/quoting, ApplyBoundaryByOwner GSCompanyMode handling for a
 * non-human company id).
 *
 * Mock layer: TestGS replaces PlaceBoundaryMarker / RemoveBoundaryMarker
 * with sentinel-returning shims so the test does NOT need the border-flag
 * object loaded, and so the assertions read directly from
 * boundary_signs / boundary_signs_owner (the canonical record).
 *
 * Test flow (mirrors the sibling phase structure):
 *   Phase A: in_grace=true. Dummy outpost claims max_radius (def_component
 *            pinned). Markers placed under DUMMY's owner id. Snapshot
 *            count.
 *   Phase B: in_grace=false, stockpile still 0. Outpost def_component
 *            collapses to 0. Sticky must retain prev ownership_matrix
 *            tiles. Boundary must re-derive to the same set. Marker
 *            count for DUMMY owner must equal Phase A.
 *   Phase C: repeat Phase B once more (second post-grace tick — catches
 *            "first grace-end leak, then stable" patterns).
 */
require("modgs.nut");
require("cycle.nut");   // shared RunMonthCycle helper, see _runner/helpers/cycle.nut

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

function _flat(tile) {
    return GSMap.IsValidTile(tile) && GSTile.IsBuildable(tile) &&
           GSTile.GetSlope(tile) == GSTile.SLOPE_FLAT;
}

// TestGS mocks marker engine calls so the test doesn't depend on the
// GRF border_flag object existing. Counts boundary_signs /
// boundary_signs_owner state writes — those are the canonical record.
//
// Also lets the test FORCE a stockpile value per industry, so a
// "stocked" player outpost can keep claiming post-grace while the
// "empty" dummy outpost collapses to r=0. Engine stockpile is
// read-only from GS code, so we override GatherOutposts to consult
// `forced_stockpile` first (real GetStockpiledCargo for absent keys).
class TestGS extends MainGS {
    _next_sentinel  = 1000;
    forced_stockpile = null;     // iid -> int. Set by the test.

    function PlaceBoundaryMarker(tile) {
        local id = this._next_sentinel;
        this._next_sentinel = id + 1;
        return id;
    }
    function RemoveBoundaryMarker(tile, marker) { return true; }

    // Override GatherOutposts to honour `forced_stockpile`. Otherwise
    // identical to MainGS::GatherOutposts (lifted from territory.nut).
    // Keeping the body local means the test exercises every other
    // downstream method (BuildPerCompanyClaims, ApplyM2Transitions,
    // ComputeBoundaryByOwner, ApplyBoundaryByOwner) as production
    // does — only the stockpile read changes.
    function GatherOutposts(in_grace) {
        if (this.forced_stockpile == null) this.forced_stockpile = {};
        local list  = [];
        local seen  = {};
        local all   = GSIndustryList();
        local cap   = Config.defense_cap_units;
        local P     = Config.radius_plateau_P;
        local plateau = P * cap.tofloat();
        if (plateau < 1.0) plateau = 1.0;
        local max_radius = Config.territory_radius;
        foreach (industry_id, _ in all) {
            if (GSIndustry.GetIndustryType(industry_id) != this.outpost_type) continue;
            local s;
            if (industry_id in this.forced_stockpile) {
                s = this.forced_stockpile[industry_id];
            } else {
                s = GSIndustry.GetStockpiledCargo(industry_id, this.defense_cargo);
            }
            if (s < 0) s = 0;
            local centre = GSIndustry.GetLocation(industry_id);
            local fw = Config.outpost_footprint_w;
            local fh = Config.outpost_footprint_h;
            local ccx = GSMap.GetTileX(centre) + (fw / 2);
            local ccy = GSMap.GetTileY(centre) + (fh / 2);
            local claim_centre = GSMap.GetTileIndex(ccx, ccy);
            local def_component;
            if (in_grace) {
                def_component = max_radius;
            } else {
                local frac = s.tofloat() / plateau;
                if (frac > 1.0) frac = 1.0;
                def_component = (max_radius.tofloat() * frac).tointeger();
            }
            local r = def_component;   // skip altitude/offense for the test
            list.append({
                id                  = industry_id,
                centre              = centre,
                claim_centre        = claim_centre,
                stockpile           = s,
                defensive_component = def_component,
                offensive_component = 0,
                offense_next_month  = 0,
                troops_this_month   = 0,
                altitude_level      = 0,
                altitude_bonus      = 0,
                defense_multiplier  = 1.0,
                offense_multiplier  = 1.0,
                radius              = r,
                stocked             = (r > 0),
            });
            seen[industry_id] <- true;
        }
        return { list = list, seen = seen };
    }
}

function _count_markers_for(gs, owner) {
    local n = 0;
    foreach (t, o in gs.boundary_signs_owner) {
        if (o == owner && (t in gs.boundary_signs)) n++;
    }
    return n;
}

// Cycle driver moved to _runner/helpers/cycle.nut::RunMonthCycle so
// every territory/marker test drives the SAME post-month pipeline as
// production (including ScanAndDemolish, which was missing from the
// per-test inline helpers and let the user-reported "markers vanish
// in December" bug slip past the suite — backlog #100).

function RunTests(t) {
    local gs = TestGS();

    local companies = _wait_company_count(2, 200);
    t.Case("two_companies_present");
    t.AssertTrue(companies.len() >= 2,
        "two puppet companies exist (got " + companies.len() + ")");
    if (companies.len() < 2) return;
    local human = companies[0];
    local dummy = companies[1];   // simulates the training-dummy AI's company

    local mate    = gs.FindDefenseCargo();
    local trps    = gs.FindOffenseCargo();
    local op_type = gs.FindOutpostType();
    t.Case("mate"); t.AssertNeq(mate, -1, "MATE present");
    t.Case("op_type"); t.AssertNeq(op_type, -1, "Outpost type present");
    if (mate == -1 || op_type == -1) return;

    // Clean state. Mirrors the sibling setup. human_company is the
    // player; the outpost we build is tagged for DUMMY ownership so
    // the cross-company path under test reflects the auto-spawn case.
    gs.outpost_mate_in           = {};
    gs.outpost_owner             = {};
    gs.ownership_matrix          = {};
    gs.outpost_dmg_dealt_lm      = {};
    gs.outpost_dmg_received_lm   = {};
    gs.outpost_offense_component = {};
    gs.outpost_troops_last_month = {};
    gs.boundary_signs            = {};
    gs.boundary_signs_owner      = {};
    gs.pending_removal           = {};
    gs.defense_cargo             = mate;
    gs.offense_cargo             = trps;
    gs.outpost_type              = op_type;
    gs.human_company             = human;
    gs.training_dummy_iid        = -1;
    gs.training_dummy_company    = dummy;
    gs.boundary_use_objects      = false;
    gs.boundary_fence_type       = -1;

    // Build TWO outposts:
    //   - player_iid: owned by the human company, treated as stocked
    //     (forced_stockpile > plateau) so it keeps claiming post-grace.
    //   - dummy_iid:  owned by the dummy company, stockpile=0 so it
    //     collapses to r=0 post-grace (the empty case from the bug).
    //
    // Place them well apart so their grace-period max_radius claims
    // do NOT overlap — that way each company's tiles are distinct in
    // ownership_matrix and the test isolates the retention path from
    // the per-tile claimant tiebreak. (A follow-up test should cover
    // the overlapping case once this one is green.)
    local cx = GSMap.GetMapSizeX() / 2;
    local cy = GSMap.GetMapSizeY() / 2;
    local sep = Config.territory_radius * 3;   // 3x max_radius apart

    local p_anchor = gs.NearestLand(_at(cx - sep, cy), 40);
    gs.BuildIndustryNear(op_type, p_anchor, 25);
    local player_iid = -1;
    foreach (i, _ in GSIndustryList()) {
        if (GSIndustry.GetIndustryType(i) == op_type) { player_iid = i; break; }
    }
    t.Case("player_outpost_built");
    t.AssertNeq(player_iid, -1, "player outpost industry placed");
    if (player_iid == -1) return;
    gs.outpost_owner[player_iid] <- human;

    local d_anchor = gs.NearestLand(_at(cx + sep, cy), 40);
    gs.BuildIndustryNear(op_type, d_anchor, 25);
    local dummy_iid = -1;
    foreach (i, _ in GSIndustryList()) {
        if (GSIndustry.GetIndustryType(i) == op_type &&
            i != player_iid) { dummy_iid = i; break; }
    }
    t.Case("dummy_outpost_built");
    t.AssertNeq(dummy_iid, -1, "dummy outpost industry placed");
    if (dummy_iid == -1) return;
    gs.outpost_owner[dummy_iid] <- dummy;

    t.Case("owners_distinct");
    t.AssertTrue(gs.OutpostOwner(player_iid) != gs.OutpostOwner(dummy_iid),
        "player and dummy outposts have distinct owners " +
        "(player=" + gs.OutpostOwner(player_iid) +
        ", dummy=" + gs.OutpostOwner(dummy_iid) + ")");

    // Force stockpiles via the TestGS override.
    //   player: well above plateau so def_component pins at max_radius
    //   dummy:  0 so def_component collapses to 0 post-grace
    gs.forced_stockpile = {};
    local plateau = (Config.radius_plateau_P * Config.defense_cap_units).tointeger();
    gs.forced_stockpile[player_iid] <- plateau * 2;
    gs.forced_stockpile[dummy_iid]  <- 0;

    // --- Phase A: in-grace month. ------------------------------------
    RunMonthCycle(gs, true);
    local count_A_dummy  = _count_markers_for(gs, dummy);
    local count_A_player = _count_markers_for(gs, human);
    t.Case("phaseA_dummy_markers_placed_in_grace");
    t.AssertTrue(count_A_dummy > 0,
        "in-grace month placed border markers for the dummy " +
        "(count=" + count_A_dummy + ")");
    t.Case("phaseA_player_markers_placed_in_grace");
    t.AssertTrue(count_A_player > 0,
        "in-grace month placed border markers for the player " +
        "(count=" + count_A_player + ")");

    // --- Phase B: first post-grace month, dummy empty, player stocked. -
    // The user-reported failure mode would surface here: dummy's
    // markers vanish even though dummy still has 1 outpost on the map
    // (active_owners[dummy] == true) and the player's stocked outpost
    // continues to claim its own (distinct) tiles.
    RunMonthCycle(gs, false);
    local count_B_dummy  = _count_markers_for(gs, dummy);
    local count_B_player = _count_markers_for(gs, human);
    t.Case("phaseB_dummy_markers_retained_post_grace");
    t.AssertEq(count_B_dummy, count_A_dummy,
        "post-grace month retained marker count for DUMMY " +
        "(A=" + count_A_dummy + " B=" + count_B_dummy + "). " +
        "Empty dummy-owned outpost must NOT lose territory at end of grace " +
        "while a stocked player-owned outpost is also on the map.");
    t.Case("phaseB_player_markers_retained");
    t.AssertEq(count_B_player, count_A_player,
        "stocked player outpost still has its markers " +
        "(A=" + count_A_player + " B=" + count_B_player + ")");

    // --- Phase C: second post-grace month. ---------------------------
    RunMonthCycle(gs, false);
    local count_C_dummy  = _count_markers_for(gs, dummy);
    local count_C_player = _count_markers_for(gs, human);
    t.Case("phaseC_dummy_markers_retained_second_post_grace");
    t.AssertEq(count_C_dummy, count_A_dummy,
        "second post-grace month still retains DUMMY marker count " +
        "(A=" + count_A_dummy + " C=" + count_C_dummy + ")");
    t.Case("phaseC_player_markers_stable");
    t.AssertEq(count_C_player, count_A_player,
        "stocked player markers stable into second post-grace month " +
        "(A=" + count_A_player + " C=" + count_C_player + ")");
}
