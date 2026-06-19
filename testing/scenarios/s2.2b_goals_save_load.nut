/*
 * s2.2b_goals_save_load.nut
 *
 * Backlog #115 — V1.12 port. territory_goal_seeded must survive
 * Save → Load round-trip so a reload mid-game does not re-seed the
 * day-1 goal (which would create a duplicate row).
 *
 * Drives Save() / Load() in-process (the same helpers production
 * uses); skips real game state via direct field setup.
 */
require("modgs.nut");

function RunTests(t) {
    local gs = MainGS();

    // Minimum state Save() reads. Field set is large; only matters
    // here that territory_goal_seeded round-trips.
    gs.founding_date                  = -1;
    gs.human_company                  = 0;
    gs.bonus_pending                  = false;
    gs.last_processed_month           = 0;
    gs.has_prev_marked_for_demolition = false;
    gs.victory_achieved               = false;
    gs.terraform_configured           = false;
    gs.postgen_done                   = false;
    gs.training_dummy_iid             = -1;
    gs.training_dummy_company         = -1;
    gs.training_dummy_rig_built       = false;
    gs.territory_goal                 = -1;
    gs.territory_goal_seeded          = true;     // the field under test
    gs.prev_marked_for_demolition     = {};
    gs.outpost_signs                  = {};
    gs.outpost_labels                 = {};
    gs.outpost_label_number           = {};
    gs.outpost_label_owner            = {};
    gs.outpost_label_signs            = {};
    gs.outpost_audit                  = {};
    gs.global_label_counter           = 1;
    gs.outpost_warned                 = {};
    gs.boundary_signs                 = {};
    gs.pending_removal                = {};
    gs.last_known_company_colour      = {};
    gs.outpost_offense_component      = {};
    gs.outpost_troops_last_month      = {};
    gs.hq_current_tile                = {};
    gs.hq_relocation                  = {};
    gs.company_founding               = {};
    gs.territory_goals                = {};
    gs.welcome_shown                  = {};
    gs.welcome_nudge_sent             = {};
    gs.hq_seen                        = {};
    gs.gs_funded_industries           = {};
    gs.welcome_story_page             = -1;
    gs.welcome_story_page_company     = {};
    gs.hq_reward_paid                 = {};
    gs.outpost_count                  = {};
    gs.hq_corner_warning_sent         = {};
    gs.pre_hq_industry_warning_sent   = {};
    gs.pre_hq_raw_warning_sent        = {};
    gs.news_suppression_configured    = false;
    gs.global_goal                    = -1;

    local data = gs.Save();
    t.Case("save_contains_field");
    t.AssertTrue("territory_goal_seeded" in data,
                 "Save() output must contain territory_goal_seeded");
    t.AssertEq(data.territory_goal_seeded, true,
               "Save() must serialise the true value");

    // Round-trip into a fresh GS.
    local gs2 = MainGS();
    gs2.Load(12, data);
    t.Case("load_restores_field");
    t.AssertEq(gs2.territory_goal_seeded, true,
               "Load() must restore territory_goal_seeded to true");

    // Back-compat: a save without the key must Load with the field at
    // its default (false) so the next Tick seeds the day-1 row.
    local data_old = {};
    foreach (k, v in data) {
        if (k != "territory_goal_seeded") data_old[k] <- v;
    }
    local gs3 = MainGS();
    gs3.Load(11, data_old);
    t.Case("backcompat_missing_key");
    t.AssertEq(gs3.territory_goal_seeded, false,
               "Load() of a pre-v12 save (no key) must leave " +
               "territory_goal_seeded = false so day-1 seed runs");
}
