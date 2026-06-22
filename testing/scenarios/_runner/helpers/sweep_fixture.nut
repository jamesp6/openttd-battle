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

// Park the spike-fixture train on a SPECIFIC mid-rail tile by placing
// a red signal in front of it. Returns { vid, parked_tile, sig_tile,
// sig_front } on success, or null on failure. Caller is responsible
// for removing the signal in teardown if they care.
//
// Mechanism (same shape as spike Phase 4 line 116-124):
//   1. Build a SIGNALTYPE_NORMAL_TWOWAY signal under the puppet on
//      `sig_tile` facing `sig_front` (one tile downstream of the
//      target rail tile we want the train to park ON).
//   2. Start the (auto_start=false) train.
//   3. Poll until loco enters target_tile AND speed drops to 0
//      (blocked by the signal).
//   4. Return — train is parked, sweep can run against it.
//
// Why this is the cleanest approach: the GS API exposes no
// "teleport vehicle" or "halt vehicle in place" primitive. Vanilla
// "stop" commands route to the next station (no mid-rail halt).
// Signal-blocking is the only reliable mid-rail park mechanism.
function SweepParkTrainAtSignal(t, b, target_tile, sig_tile, sig_front) {
    local cm = GSCompanyMode(b.company);
    local sig_ok = GSRail.BuildSignal(sig_tile, sig_front,
        GSRail.SIGNALTYPE_NORMAL_TWOWAY);
    t.Case("park_signal_built");
    t.AssertTrue(sig_ok, "parking signal built (" +
        GSMap.GetTileX(sig_tile) + "," + GSMap.GetTileY(sig_tile) +
        ") front=(" + GSMap.GetTileX(sig_front) + "," +
        GSMap.GetTileY(sig_front) + ") err=" + GSError.GetLastError());
    if (!sig_ok) return null;

    if (GSVehicle.IsStoppedInDepot(b.loco)) {
        GSVehicle.StartStopVehicle(b.loco);
    }

    local depot_tile = b.depot_tile;
    local tx = GSMap.GetTileX(target_tile);
    local ty = GSMap.GetTileY(target_tile);

    // Phase 1: wait until loco PHYSICALLY leaves the depot tile.
    // IsInDepot / IsStoppedInDepot flip to false the moment
    // StartStopVehicle is called, well before the loco has actually
    // moved — so those predicates can't be used to detect departure.
    // Use location-change as the primitive.
    t.Case("park_train_departed_depot");
    local departed = false;
    local last_log = -1;
    for (local i = 0; i < 4000; i++) {
        local cur = GSVehicle.GetLocation(b.loco);
        if (cur != depot_tile) { departed = true; break; }
        if (i - last_log >= 200) {
            GSLog.Info("[park-depart] poll=" + i +
                       " loc=" + cur +
                       " in_depot=" + GSVehicle.IsInDepot(b.loco) +
                       " stopped=" + GSVehicle.IsStoppedInDepot(b.loco));
            last_log = i;
        }
        GSController.Sleep(5);
    }
    t.AssertTrue(departed, "loco left depot tile (" +
        GSMap.GetTileX(depot_tile) + "," + GSMap.GetTileY(depot_tile) +
        ") within 4000 polls");
    if (!departed) return null;

    // Phase 2: poll until loco is stationary AND on the rail row.
    // Accept any rail-row tile (not just the literal target) — braking
    // distance / consist length affect where the head halts.
    t.Case("park_train_reached_and_stopped");
    local parked = false;
    last_log = -1;
    for (local i = 0; i < 4000; i++) {
        local cur = GSVehicle.GetLocation(b.loco);
        local cx = GSMap.GetTileX(cur), cy = GSMap.GetTileY(cur);
        local spd = GSVehicle.GetCurrentSpeed(b.loco);
        if (spd == 0 && cy == ty && cur != depot_tile) {
            parked = true;
            target_tile = cur;
            break;
        }
        if (i - last_log >= 200) {
            GSLog.Info("[park-stop] poll=" + i + " loc=(" + cx + "," + cy +
                       ") spd=" + spd);
            last_log = i;
        }
        GSController.Sleep(5);
    }
    t.AssertTrue(parked, "loco stopped on rail row (target row y=" +
        ty + ", actual=(" + GSMap.GetTileX(GSVehicle.GetLocation(b.loco)) +
        "," + GSMap.GetTileY(GSVehicle.GetLocation(b.loco)) +
        ") spd=" + GSVehicle.GetCurrentSpeed(b.loco) + ")");
    if (!parked) return null;

    return {
        vid = b.loco,
        parked_tile = target_tile,
        sig_tile = sig_tile,
        sig_front = sig_front,
    };
}

// Start the spike-fixture train, poll until its head reaches a given
// rail tile (x, y), then StartStopVehicle to park it there. Returns
// true if parked at the requested tile, false on timeout. Used by
// 2.3b scenarios that need a train ON the rail row (not in the depot)
// so _SweepRail can encounter it.
function SweepRunTrainToTile(t, b, target_x, target_y, max_polls) {
    local owner = b.company;
    local loco  = b.loco;
    // If train is parked in depot, start it.
    if (GSVehicle.IsStoppedInDepot(loco)) {
        local cm = GSCompanyMode(owner);
        GSVehicle.StartStopVehicle(loco);
    }
    for (local i = 0; i < max_polls; i++) {
        local tile = GSVehicle.GetLocation(loco);
        local tx = GSMap.GetTileX(tile), ty = GSMap.GetTileY(tile);
        if (tx == target_x && ty == target_y) {
            // Park at this tile by stopping. Engine StartStopVehicle
            // on a moving train requests stop at the next opportunity
            // (typically the next station). For deterministic mid-rail
            // parking, set speed to 0 — but no GS API exposes that.
            // Best we can do: stop the loco; the engine then halts at
            // the next station, NOT at the current rail tile. For
            // mid-rail "trapped" testing we use a different shape:
            // build a dead-end stub so the train arrives, fails to
            // proceed further, and parks on the stub. That fixture is
            // built by SweepBuildTrappedRailStub below.
            //
            // For this helper, we just verify the train passed through
            // the target tile (used by scenarios that want to confirm
            // ordering, not actually park there).
            return true;
        }
        GSController.Sleep(5);
    }
    return false;
}

// Variant fixture: spike fixture WITH the train forced onto a foreign
// rail tile, parked, ready for the sacrificial-crash machinery to
// engage. Builds the normal fixture then issues an immediate stop
// after the train enters the rail gap. Returns { fx, vid, rail_tile }
// or null on failure.
//
// Strategy: build with auto_start=true. Poll until loco enters a gap
// tile (b.track_middle). Issue StartStopVehicle to request a stop;
// engine then drives the train to the next station and parks. For
// 2.3b scenarios we want the train trapped on a rail TILE not at a
// station — so instead we pause via the trick of using the trapped
// train's own block-reservation: pause as soon as the loco enters a
// chosen gap tile. The GS doesn't expose "halt now" — but it can
// SellVehicle / RemoveOrder, etc. For a clean mid-rail parking we
// piggyback on the spike Phase 4 setup: drive the train into station
// B, stop it there. Station B's tile is foreign-marked, so the train
// counts as "on a foreign station tile" — which behaves identically
// to mid-rail for the trapped-train detection (both refuse with
// ERR_VEHICLE_IN_THE_WAY, both are picked up by _SweepFindVehicleAt).
function SweepFixtureTrainOnStation(t, target_station_tile) {
    local fx = SweepFixtureSetup(t, true);
    if (fx == null) return null;
    local b = fx.b;
    local loco = b.loco;
    local target_x = GSMap.GetTileX(target_station_tile);
    local target_y = GSMap.GetTileY(target_station_tile);

    // Wait for the train to enter the target tile.
    t.Case("train_reached_target_tile");
    local reached = false;
    for (local i = 0; i < 4000; i++) {
        local tile = GSVehicle.GetLocation(loco);
        if (GSMap.GetTileX(tile) == target_x &&
            GSMap.GetTileY(tile) == target_y) {
            reached = true;
            break;
        }
        GSController.Sleep(5);
    }
    t.AssertTrue(reached, "loco head reached target tile (" + target_x +
                 "," + target_y + ") within 4000 polls");
    if (!reached) return null;

    // Stop the train. Engine drives to next station and parks; if
    // already at a station it parks immediately.
    {
        local cm = GSCompanyMode(fx.A);
        GSVehicle.StartStopVehicle(loco);
    }
    // Poll until current speed is zero (train parked).
    t.Case("train_parked");
    local parked = false;
    for (local i = 0; i < 4000; i++) {
        if (GSVehicle.GetCurrentSpeed(loco) == 0 &&
            !GSVehicle.IsInDepot(loco)) {
            parked = true;
            break;
        }
        GSController.Sleep(10);
    }
    t.AssertTrue(parked, "loco came to rest outside depot");
    if (!parked) return null;

    return { fx = fx, vid = loco, rail_tile = GSVehicle.GetLocation(loco) };
}

// ====================================================================
// Stage 2.3c — scratch-fixture helpers (ship / plane / RV scenarios).
//
// The 2.3a/b scenarios all hang off SpikeBuilder's rail fixture. The
// 2.3c ship/plane/RV scenarios instead build small bespoke water /
// airport / road fixtures in scratch flat land, then drive the sweep
// against them. These helpers cover the shared scaffolding: flat-region
// search (copied from the spike Phase 5/6 scenarios) and a bare
// initialised-and-aged MainGS with no SpikeBuilder fixture.
// ====================================================================

function SweepFlat(tile) {
    return GSMap.IsValidTile(tile) && GSTile.IsBuildable(tile) &&
           GSTile.GetSlope(tile) == GSTile.SLOPE_FLAT;
}

// Find the NW corner of a flat w×h region near (cx, cy). Returns the
// tile index or GSMap.TILE_INVALID. Diamond search out to max_r.
function SweepFindFlatRect(cx, cy, w, h, max_r) {
    for (local r = 0; r <= max_r; r++) {
        for (local dx = -r; dx <= r; dx++) {
            for (local dy = -r; dy <= r; dy++) {
                local adx = (dx < 0) ? -dx : dx;
                local ady = (dy < 0) ? -dy : dy;
                if (r > 0 && adx != r && ady != r) continue;
                local ox = cx + dx, oy = cy + dy;
                if (ox < 2 || oy < 2) continue;
                local ok = true;
                for (local x = 0; x < w && ok; x++) {
                    for (local y = 0; y < h && ok; y++) {
                        if (!SweepFlat(GSMap.GetTileIndex(ox + x, oy + y))) {
                            ok = false;
                        }
                    }
                }
                if (ok) return GSMap.GetTileIndex(ox, oy);
            }
        }
    }
    return GSMap.TILE_INVALID;
}

// Bare MainGS: initialised dicts + both companies aged past grace, but
// NO SpikeBuilder fixture and NO ownership_matrix entries. The caller
// builds its own fixture and stamps ownership_matrix for the tiles it
// wants treated as foreign. Returns { gs, A, B } or null.
function SweepBareGS(t) {
    local companies = SweepWaitCompanies(2, 300);
    t.Case("sweep_bare_two_companies");
    t.AssertTrue(companies.len() >= 2,
        "two idle-AI companies present (got " + companies.len() + ")");
    if (companies.len() < 2) return null;
    local A = companies[0];
    local B = companies[1];
    local gs = MainGS();
    SweepInitGS(gs);
    SweepAgeCompaniesPastGrace(gs, [A, B]);
    return { gs = gs, A = A, B = B };
}

// Stamp a single tile as `terr_owner`-owned territory.
function SweepMarkTileForeign(gs, tile, terr_owner) {
    gs.ownership_matrix[tile] <- terr_owner;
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
