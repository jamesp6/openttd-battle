/*
 * s2.0_real_marker_capture.nut
 * @long
 * @requires-grf
 * @requires-company
 *
 * Real-engine marker capture. Unlike s2.0_grace_marker_count_long_horizon
 * which mocks PlaceBoundaryMarker / RemoveBoundaryMarker, this scenario
 * exercises the REAL Auz Fences object placement + GSTile.DemolishTile
 * removal paths. Builds one outpost owned by the puppet company,
 * NEVER supplies it (stockpile=0 throughout), then drives the
 * production monthly cycle for 24 months. Logs the marker count from
 * the GS's boundary_signs after every cycle and asserts the count is
 * monotonic from the last grace month onwards.
 *
 * Goal: catch the user-reported failure that the synthetic mocked
 * tests miss — markers vanishing post-grace despite sticky-while-
 * active retention working at the ownership_matrix layer. Suspect
 * paths the mocked tests don't exercise:
 *
 *   - Real GSObject.BuildObject for border_fence_object — can return
 *     m == 0 ("skipped, tile carries player infra") for tiles that
 *     LOOK like player infra to PlaceBoundaryMarker's HasPlayerInfra
 *     check (the Stage 1.9 fix may be incomplete for some tile types).
 *   - Real GSTile.DemolishTile under engine-side CompanyMode that
 *     silently succeeds without removing the boundary object
 *     (CheckTileOwnership pass + CannotRemove gate).
 *   - Weekly ApplyBorderDecay firing between months — pending_removal
 *     mutated by real-time ticks the test cycle doesn't see.
 *
 * Mechanism: drives _run_month_cycle (mirrored from the sibling tests)
 * which calls production GatherOutposts → BuildPerCompanyClaims →
 * ApplyM2Transitions → ComputeBoundaryByOwner → ApplyBoundaryByOwner.
 * No overlay needed; uses real openttd binary headless.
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

// Cycle driver moved to _runner/helpers/cycle.nut::RunMonthCycle.
// That helper now drives BuildClaimMatrix + ScanAndDemolish post-grace,
// which is exactly the path the user-reported failure (backlog #100)
// surfaced through. Keeping it shared means every territory/marker
// test catches a future regression in the same way.

// Count tiles in ownership_matrix owned by a specific company. The
// canonical "how much land does company X hold" measure.
function _count_owned_tiles(gs, owner) {
    local n = 0;
    foreach (t, o in gs.ownership_matrix) {
        if (o == owner) n++;
    }
    return n;
}

function RunTests(t) {
    local gs = MainGS();   // production class, no mocks
    local company = _wait_company(200);
    t.Case("puppet_company");
    t.AssertNeq(company, GSCompany.COMPANY_INVALID, "puppet company exists");
    if (company == GSCompany.COMPANY_INVALID) return;

    local mate    = gs.FindDefenseCargo();
    local op_type = gs.FindOutpostType();
    t.Case("setup");
    t.AssertTrue(mate != -1 && op_type != -1,
        "MATE + Outpost type resolved (mate=" + mate +
        ", op_type=" + op_type + ")");
    if (mate == -1 || op_type == -1) return;

    // Resolve the Auz Fences border-fence object type so PlaceBoundaryMarker
    // uses the OBJECT path (player visible). If unresolved, the test
    // falls back to the sign path and we'll catch that in the assertions.
    gs.boundary_fence_type = gs.FindBoundaryFenceType();
    gs.boundary_use_objects = (gs.boundary_fence_type != -1);

    // Clean state — mirror the other s2.0 tests.
    gs.outpost_mate_in           = {};
    gs.outpost_owner             = {};
    gs.ownership_matrix          = {};
    gs.outpost_dmg_dealt_lm      = {};
    gs.outpost_dmg_received_lm   = {};
    gs.outpost_offense_component = {};
    gs.outpost_troops_last_month = {};
    gs.outpost_signs             = {};
    gs.outpost_warned            = {};
    gs.boundary_signs            = {};
    gs.boundary_signs_owner      = {};
    gs.pending_removal           = {};
    gs.defense_cargo             = mate;
    gs.offense_cargo             = -1;
    gs.outpost_type              = op_type;
    gs.human_company             = company;
    gs.training_dummy_iid        = -1;
    gs.outpost_labels            = {};
    gs.outpost_label_signs       = {};
    gs.outpost_label_number      = {};
	gs.global_label_counter = 1;
    gs.last_known_company_colour = {};
    gs.last_decay_day            = -1;

    // Build one outpost, owned by the puppet. NEVER supplied — engine
    // stockpile stays at 0 throughout.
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

    t.Case("stockpile_zero");
    t.AssertEq(GSIndustry.GetStockpiledCargo(iid, mate), 0,
        "outpost stockpile = 0 at start (no supply rig)");

    // Plant a row of player rail inside the outpost's grace radius so
    // ScanAndDemolish has something to chew on. Without this, the
    // bug doesn't surface synthetically: ScanAndDemolish only marks
    // tiles where GSTile.GetOwner == human_company OR is_outpost; on
    // natural land both are false, so the demolition pass is a no-op.
    // Real player games always have rail/stations/depots in their
    // territory, which is what the bug actually destroys.
    //
    // Build under puppet's CompanyMode + DT_RAIL. Track count of
    // tiles laid so the test can later assert how many survived.
    local planted_rail_tiles = [];
    {
        local cm = GSCompanyMode(company);
        // Lay 10 rail tiles a few squares away from the outpost
        // anchor — within the 41x41 grace claim but outside the
        // 3x3 outpost footprint.
        local ax = GSMap.GetTileX(anchor);
        local ay = GSMap.GetTileY(anchor);
        local rail_type = -1;
        local rtl = GSRailTypeList();
        foreach (rt, _ in rtl) { rail_type = rt; break; }
        if (rail_type != -1) {
            GSRail.SetCurrentRailType(rail_type);
            for (local dx = 5; dx < 15; dx++) {
                local tx = ax + dx;
                local ty = ay;
                local rt_tile  = GSMap.GetTileIndex(tx, ty);
                local prev_tile = GSMap.GetTileIndex(tx - 1, ty);
                local next_tile = GSMap.GetTileIndex(tx + 1, ty);
                if (!GSMap.IsValidTile(rt_tile)) continue;
                if (!GSTile.IsBuildable(rt_tile)) continue;
                // BuildRail(from, tile, to) — direction tile is the
                // middle, from/to are adjacent neighbours.
                if (GSRail.BuildRail(prev_tile, rt_tile, next_tile)) {
                    planted_rail_tiles.append(rt_tile);
                }
            }
        }
    }
    t.Case("rail_planted");
    t.AssertTrue(planted_rail_tiles.len() > 0,
        "planted at least one rail tile inside grace radius for " +
        "ScanAndDemolish to inspect (got " + planted_rail_tiles.len() + ")");

    // Sanity: rail engine-owned by the puppet company.
    local rail_player_owned = 0;
    foreach (rt_tile in planted_rail_tiles) {
        if (GSTile.GetOwner(rt_tile) == company) rail_player_owned++;
    }
    t.Case("rail_engine_ownership");
    t.AssertEq(rail_player_owned, planted_rail_tiles.len(),
        "every planted rail tile shows GSTile.GetOwner==company " +
        "(else ScanAndDemolish's is_player check won't fire)");

    // Run cycles. Log each month so the openttd.log shows the curve.
    local TOTAL  = 24;   // 2 years
    local GRACE  = 9;
    local base_markers = -1;
    local base_owned   = -1;
    local prev_markers = -1;
    local prev_owned   = -1;

    for (local m = 1; m <= TOTAL; m++) {
        local in_grace = (m <= GRACE);
        RunMonthCycle(gs, in_grace);
        local mark_cnt  = gs.boundary_signs.len();
        local owned_cnt = _count_owned_tiles(gs, company);
        local total_cnt = gs.ownership_matrix.len();
        // Survivor count for the planted rail tiles. ScanAndDemolish
        // demolishes rail under puppet's CompanyMode → GSTile.GetOwner
        // flips to OWNER_NONE for demolished tiles. Track each month
        // so a single demolition pass is visible in the log.
        local rail_alive = 0;
        foreach (rt_tile in planted_rail_tiles) {
            if (GSTile.GetOwner(rt_tile) == company) rail_alive++;
        }
        GSLog.Info("[capture] month=" + m +
                   " in_grace=" + in_grace +
                   " boundary_signs=" + mark_cnt +
                   " owned_by_player=" + owned_cnt +
                   " ownership_matrix=" + total_cnt +
                   " pending_removal=" + gs.pending_removal.len() +
                   " stockpile=" + GSIndustry.GetStockpiledCargo(iid, mate) +
                   " rail_alive=" + rail_alive + "/" + planted_rail_tiles.len());

        // Rail must NEVER drop. If it does, ScanAndDemolish demolished
        // player infrastructure on sticky-retained territory — exactly
        // the user-reported failure.
        t.Case("month" + m + "_rail_intact");
        t.AssertEq(rail_alive, planted_rail_tiles.len(),
            "month " + m + ": planted rail must remain intact. " +
            "Drop = ScanAndDemolish destroyed player infrastructure " +
            "on territory the ownership_matrix attributes to the player " +
            "(backlog #100 — the user-visible 'rails get deleted in " +
            "December' failure).");

        if (m == GRACE) {
            base_markers = mark_cnt;
            base_owned   = owned_cnt;
            t.Case("month" + m + "_grace_markers_placed");
            t.AssertTrue(mark_cnt > 0,
                "last in-grace month placed >0 markers (count=" +
                mark_cnt + ")");
            t.Case("month" + m + "_grace_player_owns_tiles");
            t.AssertTrue(owned_cnt > 0,
                "last in-grace month: player owns >0 tiles " +
                "(owned=" + owned_cnt + ")");
        } else if (m > GRACE) {
            t.Case("month" + m + "_player_tile_count_stable");
            t.AssertEq(owned_cnt, base_owned,
                "month " + m + " (post-grace): player-owned tile count " +
                "must equal last-grace count. base=" + base_owned +
                " now=" + owned_cnt + " (prev=" + prev_owned + "). " +
                "Drop here = territory of empty outpost flipped to " +
                "neutral; subsequent ScanAndDemolish would delete " +
                "player infrastructure on those tiles.");
            t.Case("month" + m + "_marker_count_no_drop");
            t.AssertTrue(mark_cnt >= base_markers,
                "month " + m + " (post-grace): marker count must not " +
                "drop below the last-grace count. base=" + base_markers +
                " now=" + mark_cnt + " (prev=" + prev_markers + ").");
        }
        prev_markers = mark_cnt;
        prev_owned   = owned_cnt;
    }
}
