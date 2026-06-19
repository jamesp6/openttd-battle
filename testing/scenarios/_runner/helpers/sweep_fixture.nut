/*
 * sweep_fixture.nut — shared scaffolding for Stage 2.3a sweep scenarios.
 *
 * Each Stage 2.3a test starts with the same shape:
 *   - 2 idle-AI companies present (A + B).
 *   - SpikeBuilder fixture built under A (rail row, two stations,
 *     depot, supplier + Outpost industries, parked train) — see
 *     testing/spike_gs/builder.nut.
 *   - MainGS instantiated in test-mode (all dicts present as {}),
 *     both companies aged 10 years (= well past Config.grace_months
 *     so InGracePeriod is false unless a test overrides it).
 *   - The 12 rail-row tiles (depot + station A + 5-tile gap +
 *     station B) flipped to B-owned in ownership_matrix.
 *
 * That setup is what ProcessForeignInfraSweep iterates: A owns the
 * tiles (engine), B owns the territory (ownership_matrix), so every
 * rail-row tile is foreign infrastructure from A's perspective and
 * eligible for the §S2-5 sweep.
 *
 * Use:
 *   local fx = SweepFixtureSetup(t, false);   // auto_start = false
 *   if (fx == null) return;                   // setup failed
 *   fx.gs.ProcessForeignInfraSweep();         // exercise the sweep
 *   // ...assert on fx.gs.last_sweep_stats[fx.A]
 *
 * The `auto_start` flag follows SpikeBuilder's convention — false
 * parks the train in the depot (depot-occupied paths get tested);
 * true releases the train so depot/station tiles are clear when the
 * sweep runs.
 */

function SweepWaitCompanies(n, max_polls) {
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

// Initialise every dict the production code reads on the sweep + month-end
// path. Mirrors lifecycle.nut::Load's reset block.
function SweepInitGS(gs) {
    gs.outpost_mate_in           = {};
    gs.outpost_owner             = {};
    gs.ownership_matrix          = {};
    gs.outpost_dmg_dealt_lm      = {};
    gs.outpost_dmg_received_lm   = {};
    gs.outpost_offense_component = {};
    gs.outpost_troops_last_month = {};
    gs.outpost_signs             = {};
    gs.outpost_warned            = {};
    gs.outpost_labels            = {};
    gs.outpost_label_signs       = {};
    gs.outpost_label_number      = {};
    gs.outpost_label_owner       = {};
    gs.outpost_audit             = {};
    gs.global_label_counter      = 1;
    gs.boundary_signs            = {};
    gs.boundary_signs_owner      = {};
    gs.pending_removal           = {};
    gs.last_known_company_colour = {};
    gs.training_dummy_iid        = -1;
    gs.company_founding          = {};
    gs.last_sweep_stats          = {};
}

// Pin both companies' founding date 10 years in the past so InGracePeriod
// returns false. Tests that want a company STILL in grace overwrite the
// specific entry after this call.
function SweepAgeCompaniesPastGrace(gs, companies) {
    local far_back = GSDate.GetCurrentDate() - 365 * 10;
    foreach (cid in companies) {
        gs.company_founding[cid] <- far_back;
    }
    gs.founding_date = far_back;
}

// Range of rail-row tile indices the SpikeBuilder paints (depot at
// base_x-1 through end of station B at base_x+10). Returns an array of
// (x, y, tile_index) triples so callers can inspect each tile class.
function SweepRailRowTiles(b) {
    local ry = b.base_y - 4;
    local out = [];
    for (local x = b.base_x - 1; x <= b.base_x + 10; x++) {
        out.append({
            x = x, y = ry, tile = GSMap.GetTileIndex(x, ry),
        });
    }
    return out;
}

// Stamp every rail-row tile as `terr_owner`-owned in ownership_matrix.
function SweepMarkRailRowForeign(gs, b, terr_owner) {
    foreach (cell in SweepRailRowTiles(b)) {
        gs.ownership_matrix[cell.tile] <- terr_owner;
    }
}

// One-shot full setup. Returns { gs, A, B, b } or null on failure.
// SpikeBuilder.BuildAll opens its own harness cases.
function SweepFixtureSetup(t, auto_start) {
    local companies = SweepWaitCompanies(2, 300);
    t.Case("sweep_fixture_two_companies");
    t.AssertTrue(companies.len() >= 2,
        "two idle-AI companies present (got " + companies.len() + ")");
    if (companies.len() < 2) return null;
    local A = companies[0];
    local B = companies[1];

    local b = SpikeBuilder(A, t, auto_start);
    if (!b.BuildAll()) return null;

    local gs = MainGS();
    SweepInitGS(gs);
    SweepAgeCompaniesPastGrace(gs, [A, B]);
    SweepMarkRailRowForeign(gs, b, B);

    return { gs = gs, A = A, B = B, b = b };
}
