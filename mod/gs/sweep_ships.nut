/*
 * sweep_ships.nut — Stage 2.3c §S2-5 ship handling.
 *
 * Sits alongside sweep.nut (2.3a static-tile sweep) and sweep_trains.nut
 * (2.3b train handling). 2.3c covers the three non-train vehicle classes;
 * this file is the ship half (planes in sweep_planes.nut; road vehicles
 * get no sweep-side treatment per §S2-5, the accepted loophole).
 *
 * Concept §S2-5 ship handling has three cases:
 *
 *   1. Ships in a foreign SHIP DEPOT — _SweepShipsInDepot (Phase 1).
 *      Run BEFORE the depot tile is demolished (hooked from
 *      sweep.nut::_SweepDepot kind=="ship"). Puppet the owner,
 *      SellVehicle, full refund (same scrap-value × multiplier model as
 *      the 2.3b rail-depot pre-pass). The clean sell-and-refund path —
 *      ships parked in their own depot are made whole.
 *
 *   2. Ships at a foreign DOCK — _SweepTrappedShips (Phase 2 post-pass).
 *      Run AFTER the per-tile sweep, from ProcessForeignInfraSweep.
 *      A docked/loading ship sits on a water tile next to the dock, not
 *      on the dock tile itself, so the dock demolish in _SweepStation
 *      doesn't touch it. For each ship using a recorded foreign dock:
 *      puppet the owner, build a transient water depot on the nearest
 *      open water (refund), SendVehicleToDepot, force-sell on arrival
 *      (full refund), then demolish the transient depot. Ships on water
 *      are NEVER demolished directly (water is co-optable per §S2-5) —
 *      they are only ever sold from a depot they were routed into.
 *
 *   3. Ships in transit on open water — untouched. They carry no foreign
 *      infra tile, so the per-tile sweep never records them, and they
 *      are not tied to any foreign dock/depot this pass. A later sweep
 *      processes them when they next dock at a foreign facility.
 *
 * Refund model: full refund (concept §S2-5 ship steps 1-2 both say
 * "full refund" / "refund all costs"). This DIFFERS from the 2.3b train
 * eviction path, which force-sells trapped trains with NO refund (a
 * train-specific playtest decision — rolling stock trapped on conquered
 * rail is forfeit). Ships use a clean depot-route-and-sell with no
 * sacrificial mechanic, so the concept's full-refund intent stands.
 * The transient depot build is refunded; the ship sale gets the same
 * scrap-value × Config.sweep_refund_multiplier top-up as the depot
 * pre-pass.
 *
 * Per-company stats (last_sweep_stats[cid]):
 *   ships_sold     : ships sold from foreign ship depots (Phase 1).
 *   ships_evicted  : ships at foreign docks routed + force-sold (Phase 2).
 *   ships_deferred : ships that could not be evicted this pass (no
 *                    buildable depot site, or still en route when the
 *                    shared poll budget ran out) — retried next month.
 *   foreign_docks  : { station_id -> dock tile }, recorded by
 *                    _SweepStation, consumed here.
 */


// ====================================================================
// Phase 1 — ship-depot pre-pass.
//
// Hooked from sweep.nut::_SweepDepot before the DemolishTile under
// owner-mode, for ship depots only. Mirrors _SweepTrainsInDepot.
// Returns the number of ships sold.
// ====================================================================

function MainGS::_SweepShipsInDepot(tile, owner, stats) {
    if (!GSMarine.IsWaterDepotTile(tile)) return 0;

    // A WaterDepot is 1×2 tiles; a ship parked in it reports
    // GetLocation on one of the two depot tiles. Match on owner +
    // VT_WATER + location-on-this-depot. GSVehicleList_Depot keys on the
    // order chain (wrong shape, per 2.3b finding) — use the global list
    // filtered by owner + location, same as the rail pre-pass.
    local sold = 0;
    local vlist = GSVehicleList();
    foreach (vid, _ in vlist) {
        if (!GSVehicle.IsValidVehicle(vid)) continue;
        if (GSVehicle.GetVehicleType(vid) != GSVehicle.VT_WATER) continue;
        if (GSVehicle.GetOwner(vid) != owner) continue;
        local loc = GSVehicle.GetLocation(vid);
        if (!GSMarine.IsWaterDepotTile(loc)) continue;
        // The depot spans two tiles; GetStationID isn't meaningful for a
        // depot, so accept any ship sitting on a water-depot tile within
        // one tile of the swept depot tile (covers both halves of the
        // 1×2 footprint regardless of which half `tile` is).
        if (!this._SweepSameWaterDepot(loc, tile)) continue;

        local sold_ok;
        local cost;
        {
            local cm  = GSCompanyMode(owner);
            local acc = GSAccounting();
            sold_ok = GSVehicle.SellVehicle(vid);
            cost = acc.GetCosts();
        }
        if (!sold_ok) {
            if (Config.verbose_logging) {
                GSLog.Info("[sweep_ships]   depot-sell REFUSED vid=" + vid +
                           " at (" + GSMap.GetTileX(tile) + "," +
                           GSMap.GetTileY(tile) + ") — err=" +
                           GSError.GetLastError() + " '" +
                           GSError.GetLastErrorString() + "'");
            }
            continue;
        }
        sold += 1;
        local abs_cost = (cost < 0) ? -cost : cost;
        local refund = abs_cost * Config.sweep_refund_multiplier;
        if (refund > 0) {
            GSCompany.ChangeBankBalance(owner, refund,
                GSCompany.EXPENSES_CONSTRUCTION, tile);
            stats.refunded_total += refund;
        }
        if (Config.verbose_logging) {
            GSLog.Info("[sweep_ships]   sold ship vid=" + vid + " from depot (" +
                       GSMap.GetTileX(tile) + "," + GSMap.GetTileY(tile) +
                       ") scrap_value=" + abs_cost + " refund=" + refund);
        }
    }
    if (sold > 0) stats.ships_sold += sold;
    return sold;
}

// True if water-depot tiles `a` and `b` belong to the same 1×2 water
// depot (the same tile, or orthogonally adjacent — the two halves of a
// water depot are adjacent). Both must already be water-depot tiles.
function MainGS::_SweepSameWaterDepot(a, b) {
    if (a == b) return true;
    local mx = GSMap.GetMapSizeX();
    return (a == b + 1 || a == b - 1 || a == b + mx || a == b - mx);
}


// ====================================================================
// Phase 2 — trapped-ship post-pass (ships at foreign docks).
//
// Called from ProcessForeignInfraSweep after the per-tile sweep. Two
// sub-phases mirroring _SweepTrappedTrains so every ship travels to its
// transient depot concurrently:
//   DISPATCH — build a transient water depot near each ship, send it.
//   POLL+SELL — one shared loop force-sells each ship as it arrives.
// Then CLEANUP demolishes the transient depots (their build was already
// refunded; no demolish refund, to avoid over-crediting).
// ====================================================================

function MainGS::_SweepTrappedShips(owner, stats) {
    if (!("foreign_docks" in stats)) return;
    if (stats.foreign_docks.len() == 0) return;

    // Collect distinct owner-owned ships using any recorded foreign dock.
    // GSVehicleList_Station(sid, VT_WATER) lists ships with this station
    // in their orders; we further require the ship to be near the dock
    // (loading / waiting) — a ship merely routed THROUGH this dock but
    // currently mid-ocean is "in transit" and left alone this pass.
    local seen = {};
    local targets = [];   // { vid, near_tile }
    foreach (sid, dock_tile in stats.foreign_docks) {
        local slist = GSVehicleList_Station(sid, GSVehicle.VT_WATER);
        foreach (vid, _ in slist) {
            if (vid in seen) continue;
            if (!GSVehicle.IsValidVehicle(vid)) continue;
            if (GSVehicle.GetOwner(vid) != owner) continue;
            if (GSVehicle.GetVehicleType(vid) != GSVehicle.VT_WATER) continue;
            // Only act on ships actually AT the dock (within a couple of
            // tiles). In-transit ships keep their full freedom (§S2-5
            // case 3) and are caught on a later pass.
            local loc = GSVehicle.GetLocation(vid);
            if (GSMap.DistanceManhattan(loc, dock_tile) > 3) continue;
            seen[vid] <- true;
            targets.append({ vid = vid, near_tile = loc });
        }
    }
    if (targets.len() == 0) return;

    GSLog.Info("[sweep_ships]   company " + owner + ": " + targets.len() +
               " ship(s) at foreign dock(s) to evict.");

    // DISPATCH — build a transient depot near each ship and route it.
    local dispatched = [];
    local built = {};   // vid -> [depot tiles WE built]
    foreach (tgt in targets) {
        local vid  = tgt.vid;
        local site = this._SweepFindShipDepotSite(tgt.near_tile, owner);
        if (site == null) {
            stats.ships_deferred += 1;
            GSLog.Info("[sweep_ships]     vid=" + vid +
                       " — no buildable water-depot site nearby, deferred.");
            continue;
        }
        local depot_ok;
        local depot_cost;
        {
            local cm  = GSCompanyMode(owner);
            local acc = GSAccounting();
            depot_ok = GSMarine.BuildWaterDepot(site.depot_tile, site.depot_front);
            depot_cost = acc.GetCosts();
        }
        if (!depot_ok) {
            stats.ships_deferred += 1;
            GSLog.Info("[sweep_ships]     vid=" + vid +
                       " — water depot build REFUSED err=" +
                       GSError.GetLastError() + " '" +
                       GSError.GetLastErrorString() + "', deferred.");
            continue;
        }
        if (depot_cost > 0) {
            GSCompany.ChangeBankBalance(owner, depot_cost,
                GSCompany.EXPENSES_CONSTRUCTION, site.depot_tile);
            stats.refunded_total += depot_cost;
        }
        local send_ok;
        {
            local cm = GSCompanyMode(owner);
            send_ok = GSVehicle.SendVehicleToDepot(vid);
        }
        if (!send_ok) {
            stats.ships_deferred += 1;
            GSLog.Info("[sweep_ships]     vid=" + vid +
                       " — SendVehicleToDepot REFUSED err=" +
                       GSError.GetLastError() + ", deferred (built depot kept).");
            // Keep the depot — next pass routes the ship into it.
            continue;
        }
        dispatched.append(vid);
        built[vid] <- [site.depot_tile];
        GSLog.Info("[sweep_ships]     vid=" + vid + " dispatched to transient " +
                   "depot (" + GSMap.GetTileX(site.depot_tile) + "," +
                   GSMap.GetTileY(site.depot_tile) + ").");
    }

    // POLL+SELL — shared loop, all ships travel at once.
    local evicted = this._SweepShipPollSellAll(dispatched, owner, stats);

    // CLEANUP — demolish the transient depots of ships that actually
    // sold. No refund on the demolish (the build was already refunded).
    foreach (vid in evicted) {
        if (vid in built) {
            foreach (tl in built[vid]) this._SweepRemoveBuilt(tl, owner);
        }
    }
}

// Shared poll loop: force-sell every dispatched ship as it parks in its
// transient depot. Full refund on each sale (scrap × multiplier).
// Returns the vids actually sold. Ships still en route when the budget
// runs out are deferred (keep their depot order, caught next month).
function MainGS::_SweepShipPollSellAll(vids, owner, stats) {
    local evicted = [];
    if (vids.len() == 0) return evicted;

    local remaining = {};
    foreach (v in vids) remaining[v] <- true;
    local kicked = {};

    // Ships are slow; allow a generous shared budget. Sleep(10) per
    // iteration; 900 iters ≈ the slowest single ship's travel time, not
    // the sum across ships.
    for (local i = 0; i < 900 && remaining.len() > 0; i++) {
        local done = [];
        foreach (v, _ in remaining) {
            if (!GSVehicle.IsValidVehicle(v)) { done.append(v); continue; }
            if (GSVehicle.IsStoppedInDepot(v)) {
                local sold;
                local cost;
                {
                    local cm = GSCompanyMode(owner);
                    local acc = GSAccounting();
                    sold = GSVehicle.SellVehicle(v);
                    cost = acc.GetCosts();
                }
                if (sold) {
                    stats.ships_evicted += 1;
                    evicted.append(v);
                    local abs_cost = (cost < 0) ? -cost : cost;
                    local refund = abs_cost * Config.sweep_refund_multiplier;
                    if (refund > 0) {
                        GSCompany.ChangeBankBalance(owner, refund,
                            GSCompany.EXPENSES_CONSTRUCTION,
                            GSVehicle.GetLocation(v));
                        stats.refunded_total += refund;
                    }
                    GSLog.Info("[sweep_ships]     EVICTED ship vid=" + v +
                               " (routed to transient depot + sold) refund=" +
                               refund + ".");
                } else {
                    GSLog.Info("[sweep_ships]     SellVehicle REFUSED ship vid=" +
                               v + " err=" + GSError.GetLastError());
                }
                done.append(v);
            } else if (i >= 40 && GSVehicle.GetCurrentSpeed(v) == 0 &&
                       !(v in kicked)) {
                local cm = GSCompanyMode(owner);
                GSVehicle.StartStopVehicle(v);   // unblock if halted
                kicked[v] <- true;
            }
        }
        foreach (v in done) delete remaining[v];
        if (remaining.len() > 0) GSController.Sleep(10);
    }

    foreach (v, _ in remaining) {
        stats.ships_deferred += 1;
        GSLog.Info("[sweep_ships]     ship vid=" + v + " did not reach its " +
                   "depot within the shared budget — deferred to next month.");
    }
    return evicted;
}

// Find a transient water-depot site near `near_tile`. A WaterDepot is
// 1×2 (the depot tile + the tile to its south, per BuildWaterDepot's
// note), so we need TWO connected open-water tiles. Scan outward in a
// growing diamond; the first candidate whose two halves are both plain
// water (sea/canal, not already a dock/depot/buoy/lock) and ship-
// connected is returned. Returns { depot_tile, depot_front } or null.
//
// Owner is unused for the geometry but kept in the signature for
// symmetry / future ownership-aware filtering.
function MainGS::_SweepFindShipDepotSite(near_tile, owner) {
    local mx = GSMap.GetMapSizeX();
    local nx = GSMap.GetTileX(near_tile);
    local ny = GSMap.GetTileY(near_tile);
    local sx = GSMap.GetMapSizeX();
    local sy = GSMap.GetMapSizeY();
    for (local r = 1; r <= 6; r++) {
        for (local dx = -r; dx <= r; dx++) {
            for (local dy = -r; dy <= r; dy++) {
                local adx = (dx < 0) ? -dx : dx;
                local ady = (dy < 0) ? -dy : dy;
                if (adx != r && ady != r) continue;   // ring only
                local cx = nx + dx, cy = ny + dy;
                if (cx < 1 || cy < 1 || cx >= sx - 1 || cy >= sy - 2) continue;
                local c  = GSMap.GetTileIndex(cx, cy);
                local c2 = c + mx;   // the south half (towards +Y)
                if (!GSMap.IsValidTile(c) || !GSMap.IsValidTile(c2)) continue;
                if (!this._SweepIsPlainWater(c) || !this._SweepIsPlainWater(c2)) {
                    continue;
                }
                if (!GSMarine.AreWaterTilesConnected(c, c2)) continue;
                return { depot_tile = c, depot_front = c2 };
            }
        }
    }
    return null;
}

// Plain navigable water suitable to host a water depot: sea or canal,
// not already occupied by a dock / depot / buoy / lock / bridge.
function MainGS::_SweepIsPlainWater(tile) {
    if (!GSMap.IsValidTile(tile)) return false;
    if (!GSTile.IsWaterTile(tile)) return false;
    if (GSMarine.IsWaterDepotTile(tile)) return false;
    if (GSMarine.IsDockTile(tile))       return false;
    if (GSMarine.IsBuoyTile(tile))       return false;
    if (GSMarine.IsLockTile(tile))       return false;
    if (GSBridge.IsBridgeTile(tile))     return false;
    return true;
}
