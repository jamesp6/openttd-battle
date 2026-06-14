/*
 * s2.0_grace_marker_count_long_horizon.nut
 * @long
 * @requires-grf
 * @requires-company
 *
 * User report 2026-06-12 (backlog #100): "Territory of an empty outpost
 * becomes NEUTRAL post-grace. My infrastructure gets deleted by the
 * subsequent ScanAndDemolish pass. By the time I check the moment in
 * isolation, state is internally consistent — the territory IS neutral
 * — so the bug is in the TRANSITION, not the snapshot. Best way to
 * find it: count flags before and after, monthly, for two years, with
 * a Save→Load in between."
 *
 * That's what this test does.
 *
 *   - Build ONE outpost, never supplied. Owner = the puppet company.
 *   - 9 in-grace months. Outpost claims max_radius. Markers placed.
 *     Record marker count A.
 *   - 24 month cycles total (covers 2 years past founding).
 *   - In month 12 (halfway), call Save() → reset GS state → Load()
 *     and continue the cycle stream.
 *   - Assert: marker count NEVER drops below A from grace-end onward.
 *     Sticky-while-active must hold across the Save→Load AND across
 *     long-horizon continuous play.
 *
 * The test mirrors _run_month_cycle (production ProcessMonthEnd
 * subset) so any change to that block must be reflected here too.
 *
 * NOTE: this test exists to isolate the Save→Load leak (fixed in
 * mod/gs/lifecycle.nut 2026-06-12 by persisting ownership_matrix +
 * boundary_signs_owner) AND to catch any future continuous-play drift
 * (the original s2.0_territory_grace_boundary_retention only checks
 * 2 post-grace months — too short to surface accumulated state leaks).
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

// Cycle driver moved to _runner/helpers/cycle.nut::RunMonthCycle so
// every territory/marker test drives the SAME post-month pipeline as
// production (including ScanAndDemolish — backlog #100).

// One-shot save → wipe → load cycle on the same GS instance.
//   1. Call gs.Save() to capture the data dict.
//   2. Wipe every persisted field to the same "fresh class" defaults
//      that MainGS sets at instance-creation. This reproduces what
//      happens when openttd loads a save: a fresh MainGS is
//      instantiated, then Load() runs to restore state.
//   3. Call gs.Load(version, data).
function _save_then_load(gs) {
    local data = gs.Save();
    // Wipe persisted state. The list mirrors lifecycle.nut Load()
    // defaults — anything Load() expects to find in `data` to merge
    // INTO, plus anything Save() writes that we want to round-trip.
    gs.outpost_signs                  = {};
    gs.outpost_labels                 = {};
    gs.outpost_label_signs            = {};
    gs.outpost_label_number           = {};
	gs.global_label_counter = 1;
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
    gs.raw_industry_types_resolved    = false;
    gs.gs_funded_industries           = {};
    gs.hq_reward_paid                 = {};
    gs.outpost_count                  = {};
    gs.hq_corner_warning_sent         = {};
    gs.pre_hq_industry_warning_sent   = {};
    gs.pre_hq_raw_warning_sent        = {};
    gs.welcome_story_page             = -1;
    gs.welcome_story_page_company     = {};
    gs.news_suppression_configured    = false;
    gs.global_goal                    = -1;
    gs.prev_marked_for_demolition     = {};
    gs.has_prev_marked_for_demolition = false;
    gs.bonus_pending                  = true;
    gs.victory_achieved               = false;
    gs.facility_count                 = {};
    // Now restore from data. Use the GS's declared save version.
    gs.Load(gs.GetVersion(), data);
}

function RunTests(t) {
    local gs = TestGS();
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

    // Clean state — mirrors the other s2.0 tests.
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
    gs.boundary_use_objects      = false;
    gs.boundary_fence_type       = -1;
    // Stage 1.10 buckets that Save()/Load() touch.
    gs.welcome_shown              = {};
    gs.welcome_nudge_sent         = {};
    gs.hq_seen                    = {};
    gs.gs_funded_industries       = {};
    gs.welcome_story_page_company = {};
    gs.hq_reward_paid             = {};
    gs.outpost_count              = {};
    gs.hq_corner_warning_sent     = {};
    gs.pre_hq_industry_warning_sent = {};
    gs.pre_hq_raw_warning_sent    = {};
    gs.hq_current_tile            = {};
    gs.hq_relocation              = {};
    gs.company_founding           = {};
    gs.territory_goals            = {};
    gs.facility_count             = {};
    // Save() looks at founding_date for the per-company list build.
    gs.founding_date              = GSDate.GetCurrentDate();
    gs.outpost_labels             = {};
    gs.outpost_label_signs        = {};
    gs.outpost_label_number       = {};
	gs.global_label_counter = 1;
    gs.last_known_company_colour  = {};
    gs.last_decay_day             = -1;
    gs.prev_marked_for_demolition = {};

    // Build the outpost, owned by the puppet.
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

    // --- Run 24 monthly cycles. Months 1..9 in grace, 10..24 post. --
    // Save→Load round-trip happens between month 12 (Dec, end-of-grace
    // + 3) and month 13. That matches the user's reported scenario
    // (territory neutral as of Dec 1, with continuous play through
    // grace-end).
    local SAVE_LOAD_BEFORE_MONTH = 13;
    local TOTAL_MONTHS           = 24;
    local GRACE_MONTHS           = 9;

    local count_in_grace = -1;
    local counts = [];

    for (local m = 1; m <= TOTAL_MONTHS; m++) {
        if (m == SAVE_LOAD_BEFORE_MONTH) {
            _save_then_load(gs);
            t.Case("save_load_roundtrip_owner_preserved");
            t.AssertEq(gs.OutpostOwner(iid), company,
                "OutpostOwner stable across Save→Load " +
                "(got " + gs.OutpostOwner(iid) + ", want " + company + ")");
            t.Case("save_load_ownership_matrix_restored");
            t.AssertTrue(gs.ownership_matrix.len() > 0,
                "ownership_matrix restored (len=" + gs.ownership_matrix.len() + ")");
            t.Case("save_load_boundary_signs_owner_restored");
            t.AssertTrue(gs.boundary_signs_owner.len() > 0,
                "boundary_signs_owner restored (len=" +
                gs.boundary_signs_owner.len() + ")");
        }

        local in_grace = (m <= GRACE_MONTHS);
        RunMonthCycle(gs, in_grace);
        local cnt = _count_markers_for(gs, company);
        counts.append(cnt);

        if (m == GRACE_MONTHS) {
            count_in_grace = cnt;
            t.Case("month" + m + "_grace_markers_present");
            t.AssertTrue(cnt > 0,
                "last in-grace month placed markers (count=" + cnt + ")");
        } else if (m > GRACE_MONTHS) {
            t.Case("month" + m + "_marker_count_stable");
            t.AssertEq(cnt, count_in_grace,
                "month " + m + " (post-grace, in_grace=false): empty " +
                "outpost must retain ALL its grace-period markers. " +
                "Grace count=" + count_in_grace + ", this month=" + cnt + ". " +
                "Drop here = neutralisation of player territory + " +
                "subsequent ScanAndDemolish of player infra (per backlog #100).");
        }
    }

    // Sanity: ownership_matrix non-empty at the end.
    t.Case("final_ownership_matrix_nonempty");
    t.AssertTrue(gs.ownership_matrix.len() > 0,
        "ownership_matrix retains tiles at month " + TOTAL_MONTHS +
        " (len=" + gs.ownership_matrix.len() + ")");
}
