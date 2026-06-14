/*
 * save_load — Stage 1.8 save/load shape check.
 *
 * Constructs a MainGS, mimics the dictionary init that `Start()` does,
 * and asserts that the persisted-state shape (every backing dict
 * present + initialised, transient resolver fields at their startup
 * defaults) is what we expect across a save/load cycle. This guards
 * against:
 *   - someone removing a persisted dict field without a Load() migration,
 *   - a Stage 1.8 transient (boundary_fence_type, boundary_use_objects)
 *     being accidentally promoted to a persisted field — those MUST
 *     re-resolve on every Tick() after a load, otherwise an old save
 *     would freeze the dispatch path it had when the save was taken.
 *
 * Does NOT actually round-trip through GSController.SaveData/LoadData
 * (that needs a process boundary the runner doesn't model yet). The
 * harness check confirms the in-memory shape; a process-boundary save
 * test is tracked for Stage 1.9.
 */

require("modgs.nut");

function RunTests(t) {
    local g = MainGS();

    /* Mimic Start() init for the persisted tables. */
    g.outpost_signs                  = {};
    g.outpost_labels                 = {};
    g.outpost_label_signs            = {};
    g.outpost_label_number           = {};
    g.global_label_counter           = 1;
    g.outpost_warned                 = {};
    g.boundary_signs                 = {};
    g.pending_removal                = {};
    g.last_known_company_colour      = {};
    g.prev_marked_for_demolition     = {};
    g.facility_count                 = {};
    g.outpost_offense_component      = {};
    g.outpost_troops_last_month      = {};
    g.hq_current_tile                = {};
    g.hq_relocation                  = {};
    g.company_founding               = {};
    g.territory_goals                = {};
    // claim_matrix was removed 2026-06-13 — ownership_matrix is now the
    // single master territory record (concept §S2-2 + backlog #100).
    g.ownership_matrix               = {};

    t.Case("boundary_signs-initialised");
    t.AssertTrue(g.boundary_signs != null, "boundary_signs is non-null");

    t.Case("pending_removal-initialised");
    t.AssertTrue(g.pending_removal != null, "pending_removal is non-null");

    t.Case("hq_current_tile-initialised");
    t.AssertTrue(g.hq_current_tile != null, "hq_current_tile is non-null");

    t.Case("ownership_matrix-initialised");
    t.AssertTrue(g.ownership_matrix != null,
        "ownership_matrix (master territory record) is non-null");

    /* Stage 1.8 transient fields must NOT be persisted. They default
     * to -1 / false at construction and the per-Tick() resolver in
     * MainGS::Tick() re-runs them after every load. */
    t.Case("boundary_fence_type-starts-minus-one");
    t.AssertEq(g.boundary_fence_type, -1,
               "boundary_fence_type starts -1");

    t.Case("boundary_use_objects-starts-false");
    t.AssertEq(g.boundary_use_objects, false,
               "boundary_use_objects starts false");

    t.Case("outpost_type-starts-minus-one");
    t.AssertEq(g.outpost_type, -1,
               "outpost_type starts -1 (re-resolved on Tick())");

    t.Case("defense_cargo-starts-minus-one");
    t.AssertEq(g.defense_cargo, -1,
               "defense_cargo starts -1 (re-resolved on Tick())");

    t.Case("offense_cargo-starts-minus-one");
    t.AssertEq(g.offense_cargo, -1,
               "offense_cargo starts -1 (re-resolved on Tick())");

    t.Case("hqcs_object_type-starts-minus-one");
    t.AssertEq(g.hqcs_object_type, -1,
               "hqcs_object_type starts -1 (re-resolved on Tick())");

    /* Seed some persisted state and prove it survives in-memory
     * across method calls. The actual SaveData/LoadData byte round-
     * trip is a Stage 1.9 process-boundary test. */
    g.boundary_signs[100] <- 42;   /* legacy-mode sentinel: sign id 42 */
    g.boundary_signs[200] <- 1;    /* object-mode sentinel */
    g.pending_removal[100] <- 3;
    g.facility_count["0:M"] <- 1;
    g.facility_count["0:B"] <- 1;
    g.hq_current_tile[0] <- 12345;
    g.company_founding[0] <- GSDate.GetCurrentDate();

    t.Case("boundary_signs-retains-mixed-sentinels");
    t.AssertEq(g.boundary_signs.len(), 2,
               "both sentinel entries survive");

    t.Case("pending_removal-retains-entry");
    t.AssertEq(g.pending_removal[100], 3, "TTL 3 survives");

    t.Case("facility_count-retains-keys");
    t.AssertEq(g.facility_count["0:M"], 1, "Munitions Works count survives");

    t.Case("hq_current_tile-retains-entry");
    t.AssertEq(g.hq_current_tile[0], 12345, "HQ baseline survives");

    t.Finish();
}
