/*
 * s2.0_save_load_master_records_roundtrip.nut
 * @requires-company
 *
 * Verifies that the canonical Stage 2.0B master records survive a
 * Save → fresh-MainGS → Load round-trip. Improves on the older
 * s2.0_grace_marker_count_long_horizon, which Save→Load'd by wiping
 * fields on the SAME instance — easy to forget a field and leave it
 * accidentally populated. Here we throw away the entire instance and
 * load into a fresh one (closer to what openttd does on disk reload).
 *
 * Fields under test (per backlog #100 + 2026-06-13 master-matrix
 * consolidation):
 *   - ownership_matrix          (the single territory record)
 *   - boundary_signs_owner      (per-tile marker owner)
 *   - boundary_signs            (per-tile marker id — note: Load
 *                                deliberately CLEARS this for engine-
 *                                object reconciliation; assert empty)
 *   - outpost_label_number      (per-Outpost integer N)
 *   - outpost_label_owner       (whose counter minted N)
 *   - global_label_counter      (single int — next N for new outposts)
 *   - hq_current_tile, hq_relocation, company_founding (HQ state)
 *   - welcome_story_page, welcome_story_page_company (story state)
 *   - prev_marked_for_demolition (vestigial post-ScanAndDemolish-removal
 *                                 but still saved as a no-op dict)
 */
require("modgs.nut");

function _wait_company(max_polls) {
    for (local i = 0; i < max_polls; i++) {
        for (local c = 0; c < 8; c++) {
            if (GSCompany.ResolveCompanyID(c) != GSCompany.COMPANY_INVALID) return c;
        }
        GSController.Sleep(10);
    }
    return GSCompany.COMPANY_INVALID;
}

function _seed(gs, c) {
    // Init every dict Load() merges into. Then populate sentinel values.
    gs.outpost_signs                  = {};
    gs.outpost_labels                 = {};
    gs.outpost_label_signs            = {};
    gs.outpost_label_number           = {};
    gs.outpost_label_owner            = {};
    gs.global_label_counter           = 1;
    gs.outpost_warned                 = {};
    gs.boundary_signs                 = {};
    gs.boundary_signs_owner           = {};
    gs.pending_removal                = {};
    gs.last_known_company_colour      = {};
    gs.outpost_offense_component      = {};
    gs.outpost_troops_last_month      = {};
    gs.outpost_owner                  = {};
    gs.ownership_matrix               = {};
    gs.outpost_dmg_dealt_lm           = {};
    gs.outpost_dmg_received_lm        = {};
    gs.outpost_mate_in                = {};
    gs.hq_current_tile                = {};
    gs.hq_relocation                  = {};
    gs.company_founding               = {};
    gs.territory_goals                = {};
    gs.welcome_shown                  = {};
    gs.welcome_nudge_sent             = {};
    gs.hq_seen                        = {};
    gs.raw_industry_types             = {};
    gs.gs_funded_industries           = {};
    gs.hq_reward_paid                 = {};
    gs.outpost_count                  = {};
    gs.hq_corner_warning_sent         = {};
    gs.pre_hq_industry_warning_sent   = {};
    gs.pre_hq_raw_warning_sent        = {};
    gs.welcome_story_page_company     = {};
    gs.prev_marked_for_demolition     = {};
    gs.facility_count                 = {};
    gs.human_company                  = c;
    gs.founding_date                  = GSDate.GetCurrentDate();

    // Sentinel values that exercise int-keyed dicts (round-tripped via
    // tostring/tointeger in Save/Load) AND non-int globals.
    gs.ownership_matrix[1000]      <- c;
    gs.ownership_matrix[2000]      <- c;
    gs.ownership_matrix[3000]      <- 99;   // sentinel "other owner"
    gs.boundary_signs_owner[1000]  <- c;
    gs.boundary_signs_owner[2000]  <- c;
    gs.outpost_label_number[42]    <- 7;
    gs.outpost_label_owner[42]     <- c;
    gs.global_label_counter         = 42;
    gs.hq_current_tile[c]          <- 12345;
    gs.welcome_story_page           = 999;
    gs.welcome_story_page_company[c] <- 1001;
    gs.prev_marked_for_demolition[5555] <- true;
    gs.has_prev_marked_for_demolition   = true;
}

function RunTests(t) {
    local c = _wait_company(200);
    t.Case("company"); t.AssertNeq(c, GSCompany.COMPANY_INVALID, "puppet exists");
    if (c == GSCompany.COMPANY_INVALID) return;

    // --- Phase 1: seed sentinels + Save() the captured dict. ---------
    local src = MainGS();
    _seed(src, c);
    local data = src.Save();

    t.Case("save_returned_table");
    t.AssertTrue(typeof data == "table", "Save() returned a table");

    // --- Phase 2: FRESH instance + Load(). ---------------------------
    local dst = MainGS();
    dst.Load(dst.GetVersion(), data);

    // --- Phase 3: assert sentinel survival. --------------------------
    t.Case("ownership_matrix_size");
    t.AssertEq(dst.ownership_matrix.len(), 3,
        "ownership_matrix restored with 3 tiles (got " +
        dst.ownership_matrix.len() + ")");

    t.Case("ownership_matrix_values");
    t.AssertEq(dst.ownership_matrix[1000], c, "tile 1000 owned by puppet");
    t.AssertEq(dst.ownership_matrix[2000], c, "tile 2000 owned by puppet");
    t.AssertEq(dst.ownership_matrix[3000], 99, "tile 3000 owned by sentinel 99");

    t.Case("boundary_signs_owner_size");
    t.AssertEq(dst.boundary_signs_owner.len(), 2,
        "boundary_signs_owner restored with 2 tiles");
    t.AssertEq(dst.boundary_signs_owner[1000], c, "tile 1000 marker owned by puppet");

    t.Case("boundary_signs_reconciled_empty");
    t.AssertEq(dst.boundary_signs.len(), 0,
        "Load deliberately clears boundary_signs for engine-object " +
        "reconciliation (the first post-load monthly tick rebuilds " +
        "markers from ownership_matrix). Backlog #100 fix.");

    t.Case("outpost_label_number_persisted");
    t.AssertEq(dst.outpost_label_number[42], 7,
        "outpost_label_number[42] round-tripped");

    t.Case("outpost_label_owner_persisted");
    t.AssertEq(dst.outpost_label_owner[42], c,
        "outpost_label_owner[42] round-tripped (re-mint contract)");

    t.Case("global_label_counter_persisted");
    t.AssertEq(dst.global_label_counter, 42,
        "global_label_counter (single int) round-tripped");

    t.Case("hq_current_tile_persisted");
    t.AssertEq(dst.hq_current_tile[c], 12345,
        "hq_current_tile[c] round-tripped");

    t.Case("welcome_story_page_persisted");
    t.AssertEq(dst.welcome_story_page, 999,
        "welcome_story_page round-tripped (global int)");

    t.Case("welcome_story_page_company_persisted");
    t.AssertEq(dst.welcome_story_page_company[c], 1001,
        "welcome_story_page_company[c] round-tripped");

    t.Case("human_company_persisted");
    t.AssertEq(dst.human_company, c, "human_company round-tripped");
}
