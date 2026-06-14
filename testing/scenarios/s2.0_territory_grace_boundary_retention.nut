/*
 * s2.0_territory_grace_boundary_retention.nut
 * @requires-grf
 * @requires-company
 *
 * User report (2026-06-11): "The flags of an empty outpost are erased
 * instantly at the end of the 9 month starting grace period."
 *
 * Pins the contract: an outpost that never received any MATE (engine
 * stockpile=0 throughout) MUST retain its border markers when the
 * grace flag flips from true to false. Stockpile is NOT a gate for
 * territory retention (see §11 design call 2026-06-10).
 *
 * Mechanism under test: the production path executes, per month,
 *   GatherOutposts(in_grace)
 *   → BuildPerCompanyClaims (zero-radius outpost claims nothing when
 *      in_grace=false; max_radius pinned when in_grace=true)
 *   → active_owners := {co | co owns >=1 Outpost on map}
 *      (NOT gated on stockpile — main.nut:4956)
 *   → ApplyM2Transitions(per_tile, prev_owners, active_owners)
 *      (sticky-while-active: tile with prev_owner in active_owners
 *      and 0 claimants this month stays owned by prev_owner)
 *   → ComputeBoundaryByOwner(ownership_matrix)
 *   → ApplyBoundaryByOwner(boundary)
 *
 * Test flow:
 *   Phase A: in_grace=true. Outpost claims max_radius (def_component
 *            pinned). Markers placed. Snapshot count.
 *   Phase B: in_grace=false, stockpile still 0. Outpost def_component
 *            collapses to 0. Sticky must retain old ownership_matrix
 *            tiles. Boundary must re-derive to the same set. Marker
 *            count snapshot must equal Phase A.
 *   Phase C: repeat Phase B once more to catch state-leakage on
 *            second post-grace month.
 *
 * No rail rig — the outpost never sees MATE. Markers mocked via
 * TestGS subclass (same pattern as retain_and_flip).
 */
require("modgs.nut");
require("cycle.nut");   // shared RunMonthCycle helper, see _runner/helpers/cycle.nut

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

function _flat(tile) {
    return GSMap.IsValidTile(tile) && GSTile.IsBuildable(tile) &&
           GSTile.GetSlope(tile) == GSTile.SLOPE_FLAT;
}

function _flat_region(w, h, max_r) {
    local cx = GSMap.GetMapSizeX() / 2;
    local cy = GSMap.GetMapSizeY() / 2;
    for (local r = 0; r <= max_r; r++) {
        for (local dx = -r; dx <= r; dx++) {
            for (local dy = -r; dy <= r; dy++) {
                local adx = (dx < 0) ? -dx : dx;
                local ady = (dy < 0) ? -dy : dy;
                if (r > 0 && adx != r && ady != r) continue;
                local ok = true;
                local ox = cx + dx, oy = cy + dy;
                for (local x = 0; x < w && ok; x++)
                    for (local y = 0; y < h && ok; y++)
                        if (!_flat(GSMap.GetTileIndex(ox + x, oy + y))) ok = false;
                if (ok) return GSMap.GetTileIndex(ox, oy);
            }
        }
    }
    return GSMap.TILE_INVALID;
}

// TestGS mocks marker engine calls so the test doesn't depend on the
// GRF border_flag object actually existing on this build. Counts
// boundary_signs / boundary_signs_owner state writes — those are the
// canonical "is the territory boundary marked here" record.
class TestGS extends MainGS {
    _next_sentinel = 1000;
    function PlaceBoundaryMarker(tile) {
        local id = this._next_sentinel;
        this._next_sentinel = id + 1;
        return id;
    }
    function RemoveBoundaryMarker(tile, marker) { return true; }
}

function _count_markers_for(gs, owner) {
    local n = 0;
    foreach (t, o in gs.boundary_signs_owner) {
        if (o == owner && (t in gs.boundary_signs)) n++;
    }
    return n;
}

// Cycle driver moved to _runner/helpers/cycle.nut::RunMonthCycle.
// This test previously had its own _run_month_cycle that stopped after
// ApplyBoundaryByOwner, so it never exercised ScanAndDemolish —
// exactly the path that demolished sticky-retained markers in the
// user-reported failure (backlog #100). All RunMonthCycle calls below
// drive the SAME post-month pipeline as production.

function RunTests(t) {
    local gs = TestGS();

    local company = _wait_company(200);
    t.Case("puppet_company");
    t.AssertNeq(company, GSCompany.COMPANY_INVALID, "puppet company exists");
    if (company == GSCompany.COMPANY_INVALID) return;

    local mate    = gs.FindDefenseCargo();
    local trps    = gs.FindOffenseCargo();
    local op_type = gs.FindOutpostType();
    t.Case("mate"); t.AssertNeq(mate, -1, "MATE present");
    t.Case("op_type"); t.AssertNeq(op_type, -1, "Outpost type present");
    if (mate == -1 || op_type == -1) return;

    // Clean state. Required fields for the production-path code we
    // call below. Mirrors the matched setup in the other s2.0 tests.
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
    gs.human_company             = company;
    gs.training_dummy_iid        = -1;
    gs.boundary_use_objects      = false;
    gs.boundary_fence_type       = -1;

    // Build one outpost owned by the puppet company. No supply rig,
    // never receives MATE.
    local cx = GSMap.GetMapSizeX() / 2;
    local cy = GSMap.GetMapSizeY() / 2;
    local anchor = gs.NearestLand(_at(cx, cy), 40);
    gs.BuildIndustryNear(op_type, anchor, 25);
    local iid = -1;
    foreach (i, _ in GSIndustryList()) {
        if (GSIndustry.GetIndustryType(i) == op_type) { iid = i; break; }
    }
    t.Case("outpost_built");
    t.AssertNeq(iid, -1, "outpost industry placed");
    if (iid == -1) return;
    gs.outpost_owner[iid] <- company;

    t.Case("stockpile_zero_at_start");
    t.AssertEq(GSIndustry.GetStockpiledCargo(iid, mate), 0,
        "outpost has no MATE delivered");

    // --- Phase A: in-grace month. -------------------------------------
    // GatherOutposts(true) pins def_component at max_radius. Outpost
    // claims its full neighbourhood. Markers placed on the boundary.
    RunMonthCycle(gs, true);
    local count_A = _count_markers_for(gs, company);
    t.Case("phaseA_markers_placed_in_grace");
    t.AssertTrue(count_A > 0,
        "in-grace month placed border markers (count=" + count_A + ")");
    t.AssertEq(GSIndustry.GetStockpiledCargo(iid, mate), 0,
        "stockpile still 0 after Phase A (no rig)");

    // --- Phase B: first post-grace month, stockpile still 0. ---------
    // RecomputeOutpostRadii re-reads engine stockpile → 0 → r=0. The
    // outpost claims no tiles. Sticky-while-active MUST retain the
    // ownership_matrix from Phase A because:
    //   - owner has >=1 outpost (in_active_owners)
    //   - prev_owners has tiles, per_tile has none, n=0 sticky branch
    // ComputeBoundaryByOwner re-derives the same boundary; markers
    // unchanged.
    RunMonthCycle(gs, false);
    local count_B = _count_markers_for(gs, company);
    t.Case("phaseB_markers_retained_post_grace");
    t.AssertEq(count_B, count_A,
        "post-grace month retained marker count " +
        "(A=" + count_A + " B=" + count_B + "). " +
        "Empty outpost must NOT lose territory at end of grace.");

    // --- Phase C: second post-grace month, catches state-leakage. ----
    RunMonthCycle(gs, false);
    local count_C = _count_markers_for(gs, company);
    t.Case("phaseC_markers_retained_second_post_grace");
    t.AssertEq(count_C, count_A,
        "second post-grace month still retains marker count " +
        "(A=" + count_A + " C=" + count_C + ")");

    // --- Phase D-H: months 3..7 post-grace. --------------------------
    // User report 2026-06-12: "outpost built in grace, never supplied,
    // territory became NEUTRAL in December". With grace_months=9 and
    // founding January, December is month 3 post-grace (Phase E).
    // Run 5 extra cycles so the test fails at the exact month the
    // user observes if the bug is reproducible from synthetic state.
    local long_phases = ["D", "E", "F", "G", "H"];
    foreach (idx, name in long_phases) {
        RunMonthCycle(gs, false);
        local cnt = _count_markers_for(gs, company);
        t.Case("phase" + name + "_markers_retained_month_" + (3 + idx) + "_post_grace");
        t.AssertEq(cnt, count_A,
            "month " + (3 + idx) + " post-grace still retains marker count " +
            "(A=" + count_A + " " + name + "=" + cnt + ")");
    }
}
