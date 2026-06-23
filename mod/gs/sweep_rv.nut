/*
 * sweep_rv.nut — Stage 2.3c-fix road-vehicle DEPOT handling.
 *
 * The road-vehicle depot pre-pass of the foreign-infrastructure sweep
 * (backlog #153). Sits alongside sweep_ships.nut / sweep_planes.nut.
 *
 *   RVs in a foreign ROAD DEPOT — _SweepRoadVehiclesInDepot (#153).
 *   Run BEFORE the depot tile is demolished (hooked from
 *   sweep.nut::_SweepDepot kind=="road"). Puppet the owner, SellVehicle,
 *   full refund (scrap × Config.sweep_refund_multiplier), mirroring the
 *   rail + ship depot pre-passes. Without this the occupied-depot
 *   DemolishTile is refused and the bus/truck survives. The depot is
 *   being destroyed, so its occupant is SOLD (cannot be kept in place);
 *   this is the "keep per-type" infra-demolition behaviour.
 *
 * RVs merely DRIVING on a foreign (co-optable) road are NOT handled here
 * — they are covered by the unified recall catch-all
 * sweep.nut::_SweepRecallForeignVehicles (#D, 2026-06-23), which sends
 * any foreign-territory vehicle of any type home to its own depot and
 * KEEPS it (no sale). The old RV-specific sell post-pass
 * (_SweepTrappedRoadVehicles) was superseded by that catch-all.
 *
 * Also holds the stranded-RV rescue (round 4): when the unified recall
 * catch-all cannot SendVehicleToDepot a bus/truck (the company owns no
 * reachable road depot), _SweepBuildRoadDepotForRV builds a PERMANENT
 * road depot next to it (preferring non-foreign ground; build refunded)
 * and recalls it. The depot front is an ADJACENT road tile, never the
 * RV's own tile (a bus on its depot entrance cannot maneuver in).
 *
 * Per-company stats (last_sweep_stats[cid]):
 *   rvs_sold     : RVs sold from foreign road depots (this pre-pass).
 *   depots_built : rescue road depots planted for stranded RVs.
 */


// ====================================================================
// Road-depot pre-pass.
//
// Hooked from sweep.nut::_SweepDepot before the DemolishTile under
// owner-mode, for road depots only. Mirrors _SweepShipsInDepot /
// _SweepTrainsInDepot. Returns the number of RVs sold. A road depot is
// a single tile, so a parked RV reports GetLocation == the depot tile.
// ====================================================================

function MainGS::_SweepRoadVehiclesInDepot(tile, owner, stats) {
    if (!GSRoad.IsRoadDepotTile(tile)) return 0;

    local sold = 0;
    local vlist = GSVehicleList();
    foreach (vid, _ in vlist) {
        if (!GSVehicle.IsValidVehicle(vid)) continue;
        if (GSVehicle.GetVehicleType(vid) != GSVehicle.VT_ROAD) continue;
        if (GSVehicle.GetOwner(vid) != owner) continue;
        if (GSVehicle.GetLocation(vid) != tile) continue;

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
                GSLog.Info("[sweep_rv]   depot-sell REFUSED vid=" + vid +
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
            GSLog.Info("[sweep_rv]   sold RV vid=" + vid + " from depot (" +
                       GSMap.GetTileX(tile) + "," + GSMap.GetTileY(tile) +
                       ") scrap_value=" + abs_cost + " refund=" + refund);
        }
    }
    if (sold > 0) stats.rvs_sold += sold;
    return sold;
}


// ====================================================================
// Stranded-RV rescue (round 4, 2026-06-23).
//
// When the unified recall catch-all (sweep.nut::_SweepRecallForeignVehicles)
// cannot SendVehicleToDepot an RV — the company owns no reachable road
// depot — build one next to the bus/truck and recall it into that. The
// depot is PERMANENT (recall + keep: the RV lives in it), unlike the ship
// dock post-pass's transient depot. We prefer a build site on NON-foreign
// ground so neither the new depot nor the parked RV is swept next month;
// if only foreign ground is reachable we build there anyway (a depot the
// RV can reach this month beats a bus stranded in enemy territory). The
// build cost is refunded — the company is made whole for infra the sweep
// forced on it.
// ====================================================================

// Find a road-depot build site near `near_tile`: an empty buildable tile
// adjacent to a road tile carrying `road_type` (the front the depot opens
// onto, and the road the RV drives in from). Prefers a depot tile on
// non-foreign ground. Returns { depot_tile, front_tile } or null.
function MainGS::_SweepFindRoadDepotSite(near_tile, owner, road_type) {
    local mx   = GSMap.GetMapSizeX();
    local dirs = [1, -1, mx, -mx];
    local nx = GSMap.GetTileX(near_tile);
    local ny = GSMap.GetTileY(near_tile);
    local sx = GSMap.GetMapSizeX();
    local sy = GSMap.GetMapSizeY();
    local fallback = null;
    for (local r = 0; r <= 6; r++) {
        for (local dx = -r; dx <= r; dx++) {
            for (local dy = -r; dy <= r; dy++) {
                local adx = (dx < 0) ? -dx : dx;
                local ady = (dy < 0) ? -dy : dy;
                if (r > 0 && adx != r && ady != r) continue;   // ring only
                local cx = nx + dx, cy = ny + dy;
                if (cx < 1 || cy < 1 || cx >= sx - 1 || cy >= sy - 1) continue;
                local c = GSMap.GetTileIndex(cx, cy);          // candidate front (road)
                if (c == near_tile) continue;                  // not the RV's own tile
                if (!GSRoad.HasRoadType(c, road_type)) continue;
                foreach (d in dirs) {
                    local depot = c + d;
                    if (!GSMap.IsValidTile(depot)) continue;
                    if (!GSTile.IsBuildable(depot)) continue;
                    local cand = { depot_tile = depot, front_tile = c };
                    local depot_foreign = (depot in this.ownership_matrix) &&
                                          this.ownership_matrix[depot] != owner;
                    if (!depot_foreign) return cand;           // safe ground — best
                    if (fallback == null) fallback = cand;     // foreign fallback
                }
            }
        }
    }
    return fallback;
}

// Build a road depot for the stranded RV `vid` and recall it. Returns true
// iff a depot was built AND the subsequent SendVehicleToDepot succeeded.
function MainGS::_SweepBuildRoadDepotForRV(vid, owner, stats) {
    local rv_tile = GSVehicle.GetLocation(vid);
    // Road type the RV is standing on (current-agnostic; see round-3 fix).
    local road_type = this._SweepRoadTypeOf(rv_tile);
    if (road_type == -1) return false;

    local site = this._SweepFindRoadDepotSite(rv_tile, owner, road_type);
    if (site == null) return false;

    local built;
    local cost;
    {
        local cm  = GSCompanyMode(owner);
        local acc = GSAccounting();
        GSRoad.SetCurrentRoadType(road_type);
        built = GSRoad.BuildRoadDepot(site.depot_tile, site.front_tile);
        // Forge the depot<->front link explicitly (BuildRoadDepot's
        // auto-connect is unreliable in scripted context — see
        // s2.3c_rv_transit notes).
        if (built) GSRoad.BuildRoad(site.front_tile, site.depot_tile);
        cost = acc.GetCosts();
    }
    if (!built) {
        GSLog.Info("[sweep_rv]   could not build rescue depot for vid=" + vid +
                   " at (" + GSMap.GetTileX(site.depot_tile) + "," +
                   GSMap.GetTileY(site.depot_tile) + ") — err=" +
                   GSError.GetLastError() + " '" + GSError.GetLastErrorString() + "'");
        return false;
    }
    local abs_cost = (cost < 0) ? -cost : cost;
    if (abs_cost > 0) {
        GSCompany.ChangeBankBalance(owner, abs_cost,
            GSCompany.EXPENSES_CONSTRUCTION, site.depot_tile);
        stats.refunded_total += abs_cost;
    }
    stats.depots_built += 1;

    local recall_ok;
    {
        local cm = GSCompanyMode(owner);
        recall_ok = GSVehicle.SendVehicleToDepot(vid);
    }
    GSLog.Info("[sweep_rv]   built rescue road depot (" +
               GSMap.GetTileX(site.depot_tile) + "," +
               GSMap.GetTileY(site.depot_tile) + ") for stranded RV vid=" + vid +
               " — recall " + (recall_ok ? "issued, RV kept" : "STILL refused"));
    return recall_ok;
}
