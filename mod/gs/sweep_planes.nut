/*
 * sweep_planes.nut — Stage 2.3c §S2-5 plane handling.
 *
 * The plane half of 2.3c (ships in sweep_ships.nut). Concept §S2-5
 * plane handling, five cases:
 *
 *   1. Planes in a foreign HANGAR — _SweepPlanesInHangar (Phase 3).
 *      Run BEFORE RemoveAirport (hooked from sweep.nut::_SweepAirport).
 *      Puppet the owner, SellVehicle, full refund. Same clean
 *      sell-and-refund as the rail/ship depot pre-passes — a hangar IS
 *      the air depot.
 *
 *   2. Attempt to remove the whole airport — done by _SweepAirport
 *      (2.3a). RemoveAirport refuses while a plane is taxiing / on a
 *      runway / loading (ERR_VEHICLE_IN_THE_WAY); _SweepAirport records
 *      the airport's station_id into stats.foreign_airports for case 3.
 *
 *   3. Planes still ON a foreign airport tile — _SweepPlanesOnAirport
 *      (Phase 4 post-pass). Run from ProcessForeignInfraSweep. Puppet
 *      the owner, SendVehicleToDepot — the engine routes the plane to
 *      its nearest reachable OWN hangar, where it lives (NOT sold, NOT
 *      refunded — the plane survives, it just leaves the conquered
 *      airport). Next month's pass finds the now-empty airport and
 *      RemoveAirport succeeds.
 *
 *   4. Planes IN FLIGHT — no sweep action (Phase 5). An airborne plane
 *      carries no foreign infra tile; the per-tile sweep never records
 *      it and case 3 only matches planes physically on a recorded
 *      airport's tiles. Vanilla lost-orders / auto-redirect handles a
 *      plane whose destination airport is demolished out from under it.
 *
 *   5. Edge case — a plane sent to depot in case 3 with NO reachable
 *      own hangar becomes a vanilla "lost" vehicle. SendVehicleToDepot
 *      may refuse (no route); we log and leave it. No extra refund or
 *      cleanup — "lost" is an accepted outcome per §S2-5.
 *
 * Refund model: hangar-parked planes (case 1) get a full refund
 * (scrap × Config.sweep_refund_multiplier), like the depot pre-passes.
 * Airport-tile planes (case 3) are NOT sold — they fly home intact, so
 * there is nothing to refund.
 *
 * Per-company stats (last_sweep_stats[cid]):
 *   planes_sold      : planes sold from foreign hangars (Phase 3).
 *   planes_routed    : planes on foreign airport tiles issued
 *                      SendVehicleToDepot (Phase 4).
 *   planes_deferred  : SendVehicleToDepot refused (no reachable hangar /
 *                      becomes lost) — logged, retried next month.
 *   foreign_airports : { station_id -> airport tile }, recorded by
 *                      _SweepAirport, consumed here.
 */


// ====================================================================
// Phase 3 — hangar pre-pass.
//
// Hooked from sweep.nut::_SweepAirport before RemoveAirport. `tile` is
// the detected airport tile; `station_id` the resolved owning station
// (the airport-tile scan in _SweepAirport already handled the
// GetStationID-returns-invalid-on-non-marker-tiles gotcha). Returns the
// number of planes sold.
// ====================================================================

function MainGS::_SweepPlanesInHangar(tile, station_id, owner, stats) {
    if (!GSStation.IsValidStation(station_id)) return 0;

    local sold = 0;
    local vlist = GSVehicleList();
    foreach (vid, _ in vlist) {
        if (!GSVehicle.IsValidVehicle(vid)) continue;
        if (GSVehicle.GetVehicleType(vid) != GSVehicle.VT_AIR) continue;
        if (GSVehicle.GetOwner(vid) != owner) continue;
        // Parked in a hangar: stopped-in-depot AND on a hangar tile of
        // THIS airport. IsStoppedInDepot is the air-depot equivalent of
        // the rail/ship depot check; the hangar-tile + station match
        // scopes it to the airport currently being swept.
        if (!GSVehicle.IsStoppedInDepot(vid)) continue;
        local loc = GSVehicle.GetLocation(vid);
        if (!GSAirport.IsHangarTile(loc)) continue;
        if (GSStation.GetStationID(loc) != station_id) continue;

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
                GSLog.Info("[sweep_planes]   hangar-sell REFUSED vid=" + vid +
                           " at (" + GSMap.GetTileX(loc) + "," +
                           GSMap.GetTileY(loc) + ") — err=" +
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
                GSCompany.EXPENSES_CONSTRUCTION, loc);
            stats.refunded_total += refund;
        }
        if (Config.verbose_logging) {
            GSLog.Info("[sweep_planes]   sold plane vid=" + vid +
                       " from hangar (" + GSMap.GetTileX(loc) + "," +
                       GSMap.GetTileY(loc) + ") scrap_value=" + abs_cost +
                       " refund=" + refund);
        }
    }
    if (sold > 0) stats.planes_sold += sold;
    return sold;
}


// ====================================================================
// Phase 4 — airport-tile post-pass.
//
// Called from ProcessForeignInfraSweep after the per-tile sweep. For
// every plane physically on a recorded foreign airport's tiles (and not
// in a hangar — those were sold in Phase 3), SendVehicleToDepot so it
// flies home to its own hangar. No sale, no refund. Next month's sweep
// clears the emptied airport.
// ====================================================================

function MainGS::_SweepPlanesOnAirport(owner, stats) {
    if (!("foreign_airports" in stats)) return;
    if (stats.foreign_airports.len() == 0) return;

    local routed = 0;
    local vlist = GSVehicleList();
    foreach (vid, _ in vlist) {
        if (!GSVehicle.IsValidVehicle(vid)) continue;
        if (GSVehicle.GetVehicleType(vid) != GSVehicle.VT_AIR) continue;
        if (GSVehicle.GetOwner(vid) != owner) continue;

        local loc = GSVehicle.GetLocation(vid);
        // Must be physically on an airport tile. An airborne plane
        // (Phase 5) is left alone — its location is not an airport tile
        // it's grounded on. Hangar-parked planes were already sold in
        // Phase 3 (and would not be on a recorded airport anyway, since
        // a hangar occupant doesn't block RemoveAirport the same way).
        if (!GSAirport.IsAirportTile(loc)) continue;
        // Don't re-touch hangar-parked planes (Phase 3 territory).
        if (GSVehicle.IsStoppedInDepot(vid)) continue;
        // Scope to the airports we actually tried (and failed) to remove
        // this pass — i.e. the ones a ground plane was blocking.
        local sid = GSStation.GetStationID(loc);
        if (!GSStation.IsValidStation(sid)) continue;
        if (!(sid in stats.foreign_airports)) continue;

        local send_ok;
        {
            local cm = GSCompanyMode(owner);
            send_ok = GSVehicle.SendVehicleToDepot(vid);
        }
        if (send_ok) {
            routed += 1;
            stats.planes_routed += 1;
            GSLog.Info("[sweep_planes]     ROUTED plane vid=" + vid +
                       " off foreign airport (sid=" + sid +
                       ") to its own hangar (no sale).");
        } else {
            // Edge case (§S2-5 step 5): no reachable own hangar. The
            // plane becomes vanilla "lost". No refund handling.
            stats.planes_deferred += 1;
            GSLog.Info("[sweep_planes]     plane vid=" + vid +
                       " SendVehicleToDepot REFUSED err=" +
                       GSError.GetLastError() + " — no reachable own hangar; " +
                       "plane left as vanilla 'lost'.");
        }
    }
    if (routed > 0) {
        GSLog.Info("[sweep_planes]   company " + owner + ": routed " + routed +
                   " plane(s) off foreign airport tiles.");
    }
}
