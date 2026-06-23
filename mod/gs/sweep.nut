/*
 * sweep.nut — Stage 2.3a foreign-infrastructure sweep.
 *
 * Concept §S2-5. Once per month, after ApplyM2Transitions has stamped
 * the current ownership_matrix, every company A is checked for tiles
 * they own that sit inside another company B's territory. Each such
 * tile is demolished under GSCompanyMode(A) (owner-puppet) and A is
 * refunded.
 *
 * Why owner-puppet: Stage 2.1 spike verified that conqueror-puppet
 * universally REFUSES with err=261 ERR_OWNED_BY_ANOTHER_COMPANY. Owner-
 * puppet CAN-DO on every in-scope tile class (rail track, signal,
 * waypoint, rail station, road station, dock, rail/road/ship depot,
 * airport, rail bridge head, rail tunnel head). Industry + HQ refuse
 * under both puppets — §S2-9 lock, those classes are filtered out by
 * the ownership filter (their GSTile.GetOwner is OWNER_NONE, not a
 * player id) and the dispatcher's class branches don't include them.
 *
 * Vehicle handling (trains, ships, RVs, planes parked on foreign
 * infra) is OUT OF SCOPE for 2.3a — covered by 2.3b (trains) and
 * 2.3c (ship / plane / RV). 2.3a's per-tile sweep simply retries on
 * occupied-tile failures next month; once 2.3b/c remove the blocking
 * vehicles, the next 2.3a pass finds an empty tile and clears it
 * (Phase 4 idempotency).
 *
 * Refund model: §S2-5 says "full refund of tile build cost". The
 * engine doesn't expose build-cost lookup retrospectively, so we use a
 * single tunable knob: capture the demolition cost via GSAccounting
 * and refund cost × Config.sweep_refund_multiplier. With the default
 * multiplier = 5 the net refund approximates the original build cost
 * in practice (build cost is typically 4-6× demolish cost for the
 * affected classes). Tunable via the soak-rig config matrix.
 *
 * Cargo-loss news (Phase 5): before demolishing a station tile, sum
 * any cargo waiting at the station; if > 0, fire a GSNews entry for
 * the owner with the lost tonnage.
 *
 * Ordering (Phase 3):
 *   - Companies in ascending engine id (deterministic for replay).
 *   - Tiles per-company in ascending tile-index order (deterministic).
 *
 * Grace skip (Phase 3): companies still within Config.grace_months of
 * founding are skipped — their infra stays put even if it sits on
 * another company's territory.
 */


// Per-company sweep telemetry row. Single source of truth for the
// counter set, used for all three init sites (in-grace skip, no-foreign
// short-circuit, and the live sweep). Adding a counter = one edit here.
//   in_grace : true for the grace-skip row.
//   detected : foreign-candidate tile count (0 for the skip/empty rows).
function MainGS::_NewSweepStats(in_grace, detected) {
    return {
        attempted = 0, cleared = 0, refused = 0, refunded_total = 0,
        rail = 0, signal_only = 0, waypoint = 0, station = 0,
        depot = 0, airport = 0, bridge = 0, tunnel = 0, cargo_news = 0,
        in_grace = in_grace, detected = detected,
        // Set of station_ids already fired cargo-loss news for this pass
        // — prevents a multi-tile station firing duplicate news entries.
        cargo_news_for = {},
        // Stage 2.3b — train handling + trapped-tile log (array of
        // { tile, vid } recorded on ERR_VEHICLE_IN_THE_WAY refusals,
        // consumed by _SweepTrappedTrains).
        trains_sold = 0, trains_crashed = 0, trains_evicted = 0,
        trains_deferred = 0, trapped_tiles = [],
        // Stage 2.3c — ship + plane handling. foreign_docks /
        // foreign_airports are { station_id -> a tile } recorded by the
        // per-tile sweep for the ship / plane post-passes.
        ships_sold = 0, ships_evicted = 0, ships_deferred = 0,
        planes_sold = 0, planes_routed = 0, planes_deferred = 0,
        foreign_docks = {}, foreign_airports = {},
        // Stage 2.3c-fix (#153) — RVs sold from a foreign road depot
        // (depot pre-pass; the depot is being demolished so its occupant
        // is sold rather than recalled).
        rvs_sold = 0,
        // Stage 2.3c-fix (#D) — unified recall catch-all. recalled =
        // owner vehicles (any type) found on a foreign tile and sent home
        // to their own depot (kept, not sold); recall_failed = those with
        // no reachable own depot (left as vanilla); depots_built = road
        // depots planted near a stranded RV so it could be recalled
        // (round 4).
        recalled = 0, recall_failed = 0, depots_built = 0,
    };
}

// ====================================================================
// Top-level entry point. Hooked from lifecycle.nut ProcessMonthEnd
// AFTER ApplyM2Transitions / DetectAndRecordCaptures / ApplyBoundary
// have run, so the master ownership_matrix reflects this month's
// final state.
// ====================================================================

function MainGS::ProcessForeignInfraSweep() {
    // Reset the per-company stats dict that scenarios inspect.
    // Production callers never read this; scenarios use it to assert
    // exactly what the sweep did this pass.
    this.last_sweep_stats = {};
    // Ordered list of company ids visited this pass (skipped or
    // processed). Used by the ordering scenario to verify ascending-id
    // iteration determinism.
    this.last_sweep_order = [];

    if (this.ownership_matrix == null || this.ownership_matrix.len() == 0) {
        // No multi-co ownership recorded yet (Stage 1.x state or first
        // monthly tick after world-gen). Nothing to sweep.
        return;
    }

    GSLog.Info("");
    GSLog.Info("[sweep] Foreign-infrastructure sweep — beginning monthly pass.");

    local any_company_swept = false;
    // Phase 3: outer loop in ascending engine company id for replay
    // determinism. GSCompany.COMPANY_FIRST through COMPANY_LAST exclusive
    // covers the engine's 0..14 player-company range.
    for (local cid = GSCompany.COMPANY_FIRST; cid < GSCompany.COMPANY_LAST; cid++) {
        if (GSCompany.ResolveCompanyID(cid) == GSCompany.COMPANY_INVALID) continue;
        this.last_sweep_order.append(cid);

        if (this.InGracePeriod(cid)) {
            this.last_sweep_stats[cid] <- this._NewSweepStats(true, 0);
            GSLog.Info("[sweep]   company " + cid + ": in grace — SKIP.");
            continue;
        }

        local tiles = this._SweepDetectForeignTiles(cid);
        // Always create the stats row (scenarios rely on the entry
        // existing for every non-grace visited company).
        local stats = this._NewSweepStats(false, tiles.len());
        this.last_sweep_stats[cid] <- stats;

        if (tiles.len() > 0) {
            any_company_swept = true;
            // Deterministic per-company iteration: ascending tile index.
            tiles.sort();
            GSLog.Info("[sweep]   company " + cid + ": " + tiles.len() +
                       " foreign tile(s) detected — sweeping.");
            foreach (t in tiles) {
                // Defensive re-check: an earlier sweep this pass may have
                // taken the tile (whole-bridge / whole-airport clear).
                if (GSTile.GetOwner(t) != cid) continue;
                this._SweepTile(t, cid, stats);
            }
            // Stage 2.3b — sacrificial-crash pass for trains the per-tile
            // sweep recorded as ERR_VEHICLE_IN_THE_WAY blockers.
            this._SweepTrappedTrains(cid, stats);
            // Stage 2.3c — ship + plane post-passes. These CONSUME the
            // foreign_docks / foreign_airports maps the per-tile sweep
            // recorded above, so they are correctly gated on tiles>0.
            this._SweepTrappedShips(cid, stats);
            this._SweepPlanesOnAirport(cid, stats);
        } else {
            GSLog.Info("[sweep]   company " + cid + ": no foreign infra tiles.");
        }

        // Stage 2.3c-fix (#D) — unified recall catch-all. Runs for EVERY
        // non-grace company, even with zero foreign infra tiles: ANY of
        // the owner's vehicles standing in another company's territory is
        // sent home to its own depot and KEPT (no sale). Catches whatever
        // the infra-demolition passes above miss — a train transiting
        // foreign rail, a ship on foreign-claimed water, an RV on a
        // co-optable road, an over-flying plane. Keys on the vehicle's own
        // location vs ownership_matrix, so it is not gated on tiles>0.
        this._SweepRecallForeignVehicles(cid, stats);

        if (tiles.len() == 0 && stats.recalled == 0 &&
            stats.recall_failed == 0) continue;   // nothing happened; skip summary

        GSLog.Info("[sweep]   company " + cid + ": done. " +
                   "attempted=" + stats.attempted +
                   " cleared=" + stats.cleared +
                   " refused=" + stats.refused +
                   " refunded=" + stats.refunded_total +
                   " (rail=" + stats.rail +
                   " sig=" + stats.signal_only +
                   " wp=" + stats.waypoint +
                   " stn=" + stats.station +
                   " dep=" + stats.depot +
                   " air=" + stats.airport +
                   " brg=" + stats.bridge +
                   " tun=" + stats.tunnel +
                   " cargo_news=" + stats.cargo_news +
                   " trains_sold=" + stats.trains_sold +
                   " trapped=" + stats.trapped_tiles.len() +
                   " evicted=" + stats.trains_evicted +
                   " deferred=" + stats.trains_deferred +
                   " ships_sold=" + stats.ships_sold +
                   " ships_evicted=" + stats.ships_evicted +
                   " planes_sold=" + stats.planes_sold +
                   " planes_routed=" + stats.planes_routed +
                   " rvs_sold=" + stats.rvs_sold +
                   " recalled=" + stats.recalled +
                   " recall_failed=" + stats.recall_failed +
                   " depots_built=" + stats.depots_built + ")");
    }

    if (!any_company_swept) {
        GSLog.Info("[sweep]   No companies had foreign infrastructure this month.");
    }
    GSLog.Info("");
}


// ====================================================================
// Phase 1: foreign-tile detection.
//
// Walk the map. For each tile T:
//   1. owner-of-tile-as-engine = `owner` (else skip — not this co's).
//   2. T is in ownership_matrix (else neutral land, skip — §S2-5 "no
//      sweep on neutral").
//   3. ownership_matrix[T] != owner (i.e. another company's territory).
//
// HasPlayerInfra short-circuit (the §S2-5 detection hint, also used by
// the boundary marker placement code): only tiles that carry rail /
// road / station / industry need to be considered. Industry tiles fail
// the owner check anyway (they're OWNER_NONE), so we can use the same
// helper as the boundary placement pass.
// ====================================================================

function MainGS::_SweepDetectForeignTiles(owner) {
    local result = [];
    local size_x = GSMap.GetMapSizeX();
    local size_y = GSMap.GetMapSizeY();
    // Iterate the buildable interior. The 1-tile rim around the map is
    // engine-reserved "void" and isn't ownable.
    for (local x = 1; x < size_x - 1; x++) {
        for (local y = 1; y < size_y - 1; y++) {
            local t = GSMap.GetTileIndex(x, y);
            // Cheap pre-filter via _SweepIsCandidate: rail/road tracks,
            // station tiles, depot tiles, airport tiles, bridge/tunnel
            // heads. (HasPlayerInfra excludes depots/airports/bridges/
            // tunnels — it's tuned for the boundary-marker placement
            // path which has different semantics.)
            if (!this._SweepIsCandidate(t)) continue;
            if (GSTile.GetOwner(t) != owner) continue;
            if (!(t in this.ownership_matrix)) continue;
            local terr_owner = this.ownership_matrix[t];
            if (terr_owner == owner) continue;
            // terr_owner is another company. Foreign tile.
            result.append(t);
        }
    }
    return result;
}

// Sweep candidate predicate. Returns true for any tile class the §S2-5
// in-scope list covers (rail/signals/waypoints, rail bridges/tunnels,
// all depots, airports, rail stations, road stations, docks). Road and
// water tiles are excluded by design — they're co-optable per §S2-5.
function MainGS::_SweepIsCandidate(tile) {
    if (!GSMap.IsValidTile(tile)) return false;
    // Stage 2.3c-fix (#155) — buoys are SHARED navigation aids owned by
    // OWNER_NONE (engine waypoint_cmd.cpp: wp->owner = OWNER_NONE; the
    // RemoveBuoy ownership check is skipped for OWNER_NONE), so any
    // company may remove any buoy. Treat them as co-optable like roads
    // and open water — never swept. This also fixes the canal-vs-sea
    // inconsistency: a buoy on owned canal used to be swept (and took
    // the canal with it) while a buoy on OWNER_NONE sea was not. Must
    // come BEFORE the IsStationTile check, since a buoy is a station
    // tile (STATION_BUOY) and would otherwise match.
    if (GSMarine.IsBuoyTile(tile))          return false;
    if (GSRail.IsRailTile(tile))            return true;
    if (GSTile.IsStationTile(tile))         return true;   // incl. road stops
    if (GSRail.IsRailDepotTile(tile))       return true;
    // Road depot — IsRoadDepotTile is sensitive to the CURRENT road type
    // (round-3 fix), so sync the current type to the tile's own type
    // first; otherwise a road depot of a non-current type is invisible to
    // the sweep and its parked vehicles are never sold. Gate on the cheap
    // road-presence check so non-road tiles skip the type scan.
    if (GSTile.HasTransportType(tile, GSTile.TRANSPORT_ROAD)) {
        this._SweepSyncRoadType(tile);
        if (GSRoad.IsRoadDepotTile(tile))   return true;
    }
    if (GSMarine.IsWaterDepotTile(tile))    return true;
    if (GSAirport.IsAirportTile(tile))      return true;
    // Stage 2.3c-fix (#A) — bridges/tunnels are in-scope ONLY when they
    // carry RAIL. Road bridges/tunnels and aqueducts (canal/water
    // bridges) are co-optable like plain road and water, so they must
    // persist — never swept. GSTile.HasTransportType distinguishes them.
    if (GSBridge.IsBridgeTile(tile)) {
        return GSTile.HasTransportType(tile, GSTile.TRANSPORT_RAIL);
    }
    if (GSTunnel.IsTunnelTile(tile)) {
        return GSTile.HasTransportType(tile, GSTile.TRANSPORT_RAIL);
    }
    return false;
}

// Stage 2.3c-fix (#D) — unified recall catch-all (design call 2026-06-23:
// "all vehicles in foreign territory attempt to go to depot", recall +
// KEEP). For every one of `owner`'s vehicles standing on a tile inside
// another company's M2 territory, issue SendVehicleToDepot so it drives /
// sails / flies home to its own depot and survives — no sale, no refund.
//
// Fire-and-forget: the order is issued and the vehicle leaves over
// subsequent ticks; we do NOT poll/sleep. Skips:
//   - vehicles stopped in a depot (safe, or already sold by a depot
//     pre-pass this same pass);
//   - vehicles whose current order is ALREADY a goto-depot — re-issuing
//     SendVehicleToDepot TOGGLES it off, so a vehicle still en route
//     through foreign territory next month must not be re-recalled.
//
// This is additive to the per-type infra passes (depot occupants, dock
// ships, airport planes, rail-blocking trains) which still sell / forfeit
// / recall the vehicles tied to infra being demolished. Vehicles those
// passes already removed are invalid here and skipped.
function MainGS::_SweepRecallForeignVehicles(owner, stats) {
    if (this.ownership_matrix == null || this.ownership_matrix.len() == 0) return;
    local vlist = GSVehicleList();
    foreach (vid, _ in vlist) {
        if (!GSVehicle.IsValidVehicle(vid)) continue;
        if (GSVehicle.GetOwner(vid) != owner) continue;
        if (GSVehicle.IsStoppedInDepot(vid)) continue;
        // Already heading to a depot (recalled earlier, or player-routed)
        // — leave it; re-issuing would toggle the depot order off.
        if (GSOrder.IsGotoDepotOrder(vid, GSOrder.ORDER_CURRENT)) continue;
        local loc = GSVehicle.GetLocation(vid);
        if (!(loc in this.ownership_matrix)) continue;       // neutral / own
        if (this.ownership_matrix[loc] == owner) continue;   // own territory
        local ok;
        {
            local cm = GSCompanyMode(owner);
            ok = GSVehicle.SendVehicleToDepot(vid);
        }
        if (ok) {
            stats.recalled += 1;
            if (Config.verbose_logging) {
                GSLog.Info("[sweep/recall]   vid=" + vid + " (vtype " +
                           GSVehicle.GetVehicleType(vid) + ") recalled from " +
                           "foreign territory to its own depot (kept).");
            }
        } else if (GSVehicle.GetVehicleType(vid) == GSVehicle.VT_ROAD &&
                   this._SweepBuildRoadDepotForRV(vid, owner, stats)) {
            // Round 4 — the company has no reachable road depot for this
            // bus/truck; build one next to it and recall into that.
            stats.recalled += 1;
        } else {
            stats.recall_failed += 1;
            GSLog.Info("[sweep/recall]   vid=" + vid +
                       " SendVehicleToDepot REFUSED err=" + GSError.GetLastError() +
                       " — no reachable own depot; left as vanilla.");
        }
    }
}


// ====================================================================
// Phase 2: per-class demolition dispatcher.
//
// All sweeps run under GSCompanyMode(owner) (the owner-puppet, per
// 2.1 spike verdict). The dispatcher branches purely for stats /
// per-class side-effects (cargo-loss news on station tiles; whole-
// airport handling via RemoveAirport rather than per-tile DemolishTile).
//
// The actual removal primitive for most classes is GSTile.DemolishTile,
// which under owner-mode succeeds on every in-scope class per the
// stage 2.1 verdict matrix. Bridges and tunnels clear their whole span
// from a single head DemolishTile; subsequent head re-enumeration is
// naturally squashed by the defensive owner re-check in the outer
// loop.
// ====================================================================

function MainGS::_SweepTile(tile, owner, stats) {
    stats.attempted += 1;

    // Round-3 fix — sync the current road type to this tile's own road
    // type up front, so the road-type-sensitive GSRoad calls below
    // (IsRoadDepotTile in the dispatch; IsRoadStationTile +
    // RemoveRoadStation inside _SweepStation) operate on the right type.
    // Without this the live sweep used a stale current type and treated a
    // drive-through stop as a non-road station (DemolishTile destroyed the
    // road) and a road depot as out-of-scope (its bus was never sold).
    if (GSTile.HasTransportType(tile, GSTile.TRANSPORT_ROAD)) {
        this._SweepSyncRoadType(tile);
    }

    // Airport: use RemoveAirport for the WHOLE airport in one call,
    // not per-tile DemolishTile. Cleaner refund + one news item.
    if (GSAirport.IsAirportTile(tile)) {
        return this._SweepAirport(tile, owner, stats);
    }
    // Rail depot — depot first (a rail depot is also a rail tile).
    if (GSRail.IsRailDepotTile(tile)) {
        return this._SweepDepot(tile, owner, stats, "rail");
    }
    // Road depot.
    if (GSRoad.IsRoadDepotTile(tile)) {
        return this._SweepDepot(tile, owner, stats, "road");
    }
    // Ship depot.
    if (GSMarine.IsWaterDepotTile(tile)) {
        return this._SweepDepot(tile, owner, stats, "ship");
    }
    // Waypoint (rail-station-class).
    if (GSRail.IsRailWaypointTile(tile)) {
        return this._SweepWaypoint(tile, owner, stats);
    }
    // Rail station, road station, dock — all "station" class for
    // cargo-loss-news purposes.
    if (GSTile.IsStationTile(tile)) {
        return this._SweepStation(tile, owner, stats);
    }
    // Rail bridge head.
    if (GSBridge.IsBridgeTile(tile)) {
        return this._SweepBridge(tile, owner, stats);
    }
    // Rail tunnel head.
    if (GSTunnel.IsTunnelTile(tile)) {
        return this._SweepTunnel(tile, owner, stats);
    }
    // Plain rail track.
    if (GSRail.IsRailTile(tile)) {
        return this._SweepRail(tile, owner, stats);
    }
    // Out-of-scope tile (road tile, water/canal, etc.) — concept §S2-5
    // explicitly excludes roads and waterways as co-optable. Skip.
    stats.refused += 1;
    return false;
}


// --- per-class helpers ----------------------------------------------

// Generic owner-mode DemolishTile + cost capture + refund.
// Returns true on success, false on refusal.
function MainGS::_SweepDemolish(tile, owner, stats, class_tag) {
    // Snapshot vehicle-at-tile BEFORE attempting the demolish.
    // Empirically the failed DemolishTile causes the engine to re-
    // evaluate rail-block reservations, which can shift trains off
    // the tile in the same call. A post-demolish lookup then finds no
    // vehicle here and the trapped-tile recording silently no-ops.
    // Pre-snapshot is cheap (one GSVehicleList scan) and keeps the
    // trapped-train pass correct.
    local pre_vid = ("trapped_tiles" in stats)
                        ? this._SweepFindVehicleAt(tile, owner)
                        : -1;
    local ok;
    local cost;
    {
        local cm  = GSCompanyMode(owner);
        local acc = GSAccounting();
        ok = GSTile.DemolishTile(tile);
        cost = acc.GetCosts();
    }
    if (ok) {
        stats.cleared += 1;
        this._SweepApplyRefund(tile, owner, cost, stats);
        if (Config.verbose_logging) {
            GSLog.Info("[sweep]     " + class_tag + " (" +
                       GSMap.GetTileX(tile) + "," + GSMap.GetTileY(tile) +
                       ") CLEARED — refund applied.");
        }
    } else {
        stats.refused += 1;
        local err = GSError.GetLastError();
        local err_str = GSError.GetLastErrorString();
        // Stage 2.3b — record vehicle-blocked tiles for the trapped-
        // train sacrificial-crash pass. err=265 (ERR_VEHICLE_IN_THE_WAY)
        // is the spike-verified code (s2.1 phase2a depot, phase2b3
        // bridge). Other refusals (e.g. industry tile under foreign
        // puppet) stay in `refused` only. Log unconditionally on
        // refusal (small volume; helps diagnose unexpected codes).
        local vid = -1;
        if (err == GSError.ERR_VEHICLE_IN_THE_WAY && ("trapped_tiles" in stats)) {
            // Prefer the PRE-demolish snapshot; fall back to a fresh
            // lookup if the snapshot missed (vehicle joined the tile
            // mid-tick, etc.). The post-demolish lookup may return -1
            // for trains that the failed attempt shifted off the tile.
            vid = pre_vid != -1 ? pre_vid : this._SweepFindVehicleAt(tile, owner);
            if (vid != -1) {
                stats.trapped_tiles.append({ tile = tile, vid = vid });
            }
        }
        GSLog.Info("[sweep]     " + class_tag + " (" +
                   GSMap.GetTileX(tile) + "," + GSMap.GetTileY(tile) +
                   ") REFUSED — err=" + err + " '" + err_str + "'" +
                   (vid != -1 ? " trapped_vid=" + vid : ""));
    }
    return ok;
}

// Stage 2.3b helper. Find a vehicle of company `owner` whose current
// GSVehicle.GetLocation == `tile`. Returns -1 if none found. Used to
// pair an ERR_VEHICLE_IN_THE_WAY refusal with the actual trapped
// vehicle id for the sacrificial-crash pass.
function MainGS::_SweepFindVehicleAt(tile, owner) {
    // No GSVehicleList_Owner / GSVehicleList_Company variant exists
    // (script_vehiclelist.hpp only offers _Station, _Waypoint, _Depot,
    // _SharedOrders, _Group, _DefaultGroup). Iterate the global list
    // and filter by owner + location. Cheap on small maps; on a
    // populated 256x256 this is the dominant cost of the sweep — could
    // be optimised later with a per-owner cached index, but the
    // monthly cadence + small per-month vehicle delta keep it within
    // budget for now.
    //
    // No stationary filter (dropped 2026-06-20): the old crash mechanic
    // wasted money on passing trains, so it only flagged speed==0
    // vehicles. The eviction model (SendVehicleToDepot + force-sell)
    // costs nothing for a train that's merely transiting — it just
    // routes it to a depot and sells it — so we flag ANY of the
    // owner's vehicles sitting on the foreign tile, moving or not.
    // This makes moving trains and trains on bridges / tunnels (which
    // are essentially never stationary mid-span) detectable in the
    // same pass instead of only when they happen to halt. §S2-5: a
    // train on conquered rail is forfeit regardless of speed.
    local vlist = GSVehicleList();
    foreach (vid, _ in vlist) {
        if (!GSVehicle.IsValidVehicle(vid)) continue;
        if (GSVehicle.GetOwner(vid) != owner) continue;
        if (GSVehicle.GetLocation(vid) != tile) continue;
        return vid;
    }
    return -1;
}

// Refund helper. demo_cost is positive (money A spent on demolish).
// Refund = demo_cost × Config.sweep_refund_multiplier, EXPENSES_CONSTRUCTION.
function MainGS::_SweepApplyRefund(tile, owner, demo_cost, stats) {
    local refund = demo_cost * Config.sweep_refund_multiplier;
    if (refund <= 0) return;
    GSCompany.ChangeBankBalance(owner, refund,
        GSCompany.EXPENSES_CONSTRUCTION, tile);
    stats.refunded_total += refund;
}

function MainGS::_SweepRail(tile, owner, stats) {
    stats.rail += 1;
    // RemoveSignal-then-DemolishTile would be the per-signal precise
    // path, but DemolishTile under owner-mode clears signals + track
    // in a single call (verified by 2.1 phase2b1 scenario). Keep it
    // simple.
    return this._SweepDemolish(tile, owner, stats, "rail");
}

function MainGS::_SweepSignal(tile, owner, stats) {
    // Standalone "signal tile" doesn't exist as a separate class —
    // signals attach to rail tiles. Reaching here implies the caller
    // wants a signal-only removal pre-pass. Currently unused; the
    // rail-tile demolition picks up signals implicitly. Kept as a
    // stub so the per-class verdict table in 2.3a_notes.md lines up.
    stats.signal_only += 1;
    {
        local cm = GSCompanyMode(owner);
        // Sweep both possible signal directions; ignore failures.
        GSRail.RemoveSignal(tile, tile + 1);
        GSRail.RemoveSignal(tile, tile - 1);
        local mx = GSMap.GetMapSizeX();
        GSRail.RemoveSignal(tile, tile + mx);
        GSRail.RemoveSignal(tile, tile - mx);
    }
    return true;
}

function MainGS::_SweepWaypoint(tile, owner, stats) {
    stats.waypoint += 1;
    return this._SweepDemolish(tile, owner, stats, "waypoint");
}

// Station tile sweep — handles rail station, road station (bus + truck),
// and dock. Pre-checks cargo waiting and fires the §S2-5 Phase 5
// cargo-loss news on tonnage > 0 before clearing the tile.
function MainGS::_SweepStation(tile, owner, stats) {
    stats.station += 1;

    // Stage 2.3c Phase 2 — if this is a DOCK tile, record its owning
    // station for the ship post-pass. A ship loading at a dock sits on
    // an adjacent water tile, not on the dock tile itself, so the dock
    // DemolishTile below may well succeed while a ship is still using
    // the (now-gone) facility — the post-pass routes any such ship to a
    // transient depot and sells it. Recorded regardless of demolish
    // outcome; de-dup by station_id.
    if (GSMarine.IsDockTile(tile) && ("foreign_docks" in stats)) {
        local dock_sid = GSStation.GetStationID(tile);
        if (GSStation.IsValidStation(dock_sid) &&
            !(dock_sid in stats.foreign_docks)) {
            stats.foreign_docks[dock_sid] <- tile;
        }
    }

    // Phase 5: cargo-loss news. Read cargo waiting BEFORE demolition,
    // because the station may cease to exist once the last tile is gone.
    local station_id = GSStation.GetStationID(tile);
    local lost = 0;
    local lost_cargo_id = -1;
    if (GSStation.IsValidStation(station_id)) {
        // Sum across all engine cargo ids; remember the first non-zero
        // for the news string.
        local cargo_list = GSCargoList();
        foreach (cid, _ in cargo_list) {
            local q = GSStation.GetCargoWaiting(station_id, cid);
            if (q > 0) {
                lost += q;
                if (lost_cargo_id == -1) lost_cargo_id = cid;
            }
        }
    }

    // Stage 2.3c-fix (#152) — road stations (bus + truck, drive-through
    // and bay) are removed with GSRoad.RemoveRoadStation, which clears
    // ONLY the stop overlay and KEEPS the underlying road. Generic
    // DemolishTile would take the road too, severing the route — bad on
    // a drive-through stop where the road carries through-traffic. Rail
    // stations and docks still go through DemolishTile.
    local ok;
    if (GSRoad.IsRoadStationTile(tile)) {
        ok = this._SweepRemoveRoadStation(tile, owner, stats);
    } else {
        ok = this._SweepDemolish(tile, owner, stats, "station");
    }
    if (ok && lost > 0 && !(station_id in stats.cargo_news_for)) {
        this._SweepFireCargoLossNews(owner, station_id, lost, lost_cargo_id);
        stats.cargo_news += 1;
        stats.cargo_news_for[station_id] <- true;
    }
    return ok;
}

// Stage 2.3c-fix (#152) — remove a road stop (RemoveRoadStation) while
// preserving the road beneath it. Mirrors _SweepDemolish's owner-mode
// cost capture + cleared/refused stats + refund, but uses the
// road-stop-specific primitive so a drive-through stop's carriageway
// survives for safe routing. No trapped-vehicle recording here: an RV
// physically on the stop is handled by the unified recall catch-all
// (_SweepRecallForeignVehicles) once the stop is gone and it sits on
// plain (foreign-territory) road.
// The road type carried by `tile` (first match), or -1. HasRoadType takes
// the type as a parameter so it is NOT sensitive to the current road type
// (unlike IsRoadStationTile / IsRoadDepotTile). Used to rebuild a
// carriageway (#B) and to sync the current road type (below).
function MainGS::_SweepRoadTypeOf(tile) {
    for (local rt = 0; rt < 64; rt++) {
        if (GSRoad.IsRoadTypeAvailable(rt) && GSRoad.HasRoadType(tile, rt)) {
            return rt;
        }
    }
    return -1;
}

// Stage 2.3c-fix (round 3, 2026-06-23) — GSRoad.IsRoadStationTile /
// IsRoadDepotTile / RemoveRoadStation / RemoveRoadDepot are SENSITIVE TO
// THE CURRENT ROAD TYPE (engine: they test
// GetPresentRoadTypes(tile).Test(GetCurrentRoadType())). The live monthly
// sweep never sets a road type, so for a stop/depot whose road type is
// not the stale "current" one these all returned false — drive-through
// stops fell through to DemolishTile (road destroyed) and road depots
// were never detected (bus never sold). The unit tests passed only
// because they SetCurrentRoadType before asserting.
//
// Sync the current road type to one the tile actually carries before any
// such call. Returns true if the tile carries road (and it is now
// current). No-op-safe on non-road tiles.
function MainGS::_SweepSyncRoadType(tile) {
    local rt = this._SweepRoadTypeOf(tile);
    if (rt == -1) return false;
    GSRoad.SetCurrentRoadType(rt);
    return true;
}

function MainGS::_SweepRemoveRoadStation(tile, owner, stats) {
    // Stage 2.3c-fix (#B) — record the road type + the road-connected
    // neighbours BEFORE removal, so if RemoveRoadStation drops the
    // carriageway (it keeps it for a drive-through, but we guarantee it
    // regardless) we can REPLACE the road and re-link those neighbours.
    local rt = this._SweepRoadTypeOf(tile);
    local neighbours = [];
    local mx = GSMap.GetMapSizeX();
    foreach (d in [1, -1, mx, -mx]) {
        local n = tile + d;
        if (GSMap.IsValidTile(n) && GSRoad.IsRoadTile(n) &&
            GSRoad.AreRoadTilesConnected(tile, n)) {
            neighbours.append(n);
        }
    }

    local ok;
    local cost;
    {
        local cm  = GSCompanyMode(owner);
        local acc = GSAccounting();
        ok = GSRoad.RemoveRoadStation(tile);
        cost = acc.GetCosts();
    }
    if (ok) {
        stats.cleared += 1;
        this._SweepApplyRefund(tile, owner, cost, stats);
        // #B — preserve OR replace the road beneath the stop. Normally
        // RemoveRoadStation keeps it; if it didn't, rebuild it to the
        // recorded type + neighbours and refund the rebuild cost (net
        // zero for the owner — their road is preserved, not charged).
        if (rt != -1 && !GSRoad.IsRoadTile(tile) && neighbours.len() > 0) {
            local cm  = GSCompanyMode(owner);
            local acc = GSAccounting();
            GSRoad.SetCurrentRoadType(rt);
            foreach (n in neighbours) GSRoad.BuildRoad(n, tile);
            local rebuild_cost = acc.GetCosts();
            local abs_rb = (rebuild_cost < 0) ? -rebuild_cost : rebuild_cost;
            if (abs_rb > 0) {
                GSCompany.ChangeBankBalance(owner, abs_rb,
                    GSCompany.EXPENSES_CONSTRUCTION, tile);
                stats.refunded_total += abs_rb;
            }
            GSLog.Info("[sweep]     road-station (" +
                       GSMap.GetTileX(tile) + "," + GSMap.GetTileY(tile) +
                       ") road REPLACED after stop removal (kept connectivity).");
        }
        if (Config.verbose_logging) {
            GSLog.Info("[sweep]     road-station (" +
                       GSMap.GetTileX(tile) + "," + GSMap.GetTileY(tile) +
                       ") CLEARED (stop only; road preserved) — refund applied.");
        }
    } else {
        stats.refused += 1;
        GSLog.Info("[sweep]     road-station (" +
                   GSMap.GetTileX(tile) + "," + GSMap.GetTileY(tile) +
                   ") REFUSED — err=" + GSError.GetLastError() + " '" +
                   GSError.GetLastErrorString() + "'");
    }
    return ok;
}

function MainGS::_SweepDepot(tile, owner, stats, kind) {
    stats.depot += 1;
    // Stage 2.3b Step 1 — for rail depots, evacuate parked trains
    // (SellVehicle + refund) BEFORE attempting the demolish. Road and
    // ship depots are 2.3c (different vehicle types, different APIs).
    if (kind == "rail") {
        this._SweepTrainsInDepot(tile, owner, stats);
    } else if (kind == "ship") {
        // Stage 2.3c Phase 1 — evacuate ships parked in a foreign ship
        // depot (SellVehicle + full refund) BEFORE the demolish.
        this._SweepShipsInDepot(tile, owner, stats);
    } else if (kind == "road") {
        // Stage 2.3c-fix (#153) — evacuate road vehicles parked in a
        // foreign road depot (SellVehicle + full refund) BEFORE the
        // demolish, the same way rail + ship depots are cleared. Without
        // this the occupied-depot DemolishTile is refused and the bus /
        // truck survives inside enemy territory.
        this._SweepRoadVehiclesInDepot(tile, owner, stats);
    }
    return this._SweepDemolish(tile, owner, stats, kind + "_depot");
}

// Airport: RemoveAirport clears the whole footprint in one engine
// call. Cheaper + cleaner refund than per-tile DemolishTile (which
// would still work — verified 2.1 phase6 — but bills the engine N
// times for what is logically one structure).
function MainGS::_SweepAirport(tile, owner, stats) {
    stats.airport += 1;
    local station_id = GSStation.GetStationID(tile);
    // Per 2.1 phase6 note: GetStationID may return invalid for non-
    // marker airport tiles; scan footprint until we get a real id.
    if (!GSStation.IsValidStation(station_id)) {
        // 8-tile footprint scan around the detected tile is enough for
        // any vanilla airport.
        local mx = GSMap.GetMapSizeX();
        local offsets = [-mx-1, -mx, -mx+1, -1, 1, mx-1, mx, mx+1];
        foreach (off in offsets) {
            local t2 = tile + off;
            if (!GSMap.IsValidTile(t2)) continue;
            local s2 = GSStation.GetStationID(t2);
            if (GSStation.IsValidStation(s2)) { station_id = s2; break; }
        }
    }

    // Stage 2.3c Phase 3 — sell planes parked in this airport's hangars
    // (SellVehicle + full refund) BEFORE attempting RemoveAirport, the
    // same way the rail depot pre-pass clears parked trains. Planes that
    // are taxiing / on a runway are NOT in a hangar and stay; they're
    // handled by the Phase 4 post-pass (SendVehicleToDepot) after the
    // RemoveAirport attempt below refuses.
    this._SweepPlanesInHangar(tile, station_id, owner, stats);

    // Phase 5: cargo-loss news on the airport's owning station.
    local lost = 0;
    local lost_cargo_id = -1;
    if (GSStation.IsValidStation(station_id)) {
        local cargo_list = GSCargoList();
        foreach (cid, _ in cargo_list) {
            local q = GSStation.GetCargoWaiting(station_id, cid);
            if (q > 0) {
                lost += q;
                if (lost_cargo_id == -1) lost_cargo_id = cid;
            }
        }
    }

    local ok;
    local cost;
    {
        local cm = GSCompanyMode(owner);
        local acc = GSAccounting();
        ok = GSAirport.RemoveAirport(tile);
        cost = acc.GetCosts();
    }
    if (ok) {
        stats.cleared += 1;
        this._SweepApplyRefund(tile, owner, cost, stats);
        if (Config.verbose_logging) {
            GSLog.Info("[sweep]     airport (" +
                       GSMap.GetTileX(tile) + "," + GSMap.GetTileY(tile) +
                       ") CLEARED — whole footprint, refund applied.");
        }
        if (lost > 0 && !(station_id in stats.cargo_news_for)) {
            this._SweepFireCargoLossNews(owner, station_id, lost,
                                        lost_cargo_id);
            stats.cargo_news += 1;
            stats.cargo_news_for[station_id] <- true;
        }
    } else {
        stats.refused += 1;
        // Stage 2.3c Phase 4 — RemoveAirport refuses while a plane is
        // taxiing / on a runway / loading (ERR_VEHICLE_IN_THE_WAY).
        // Record the airport so the post-pass can SendVehicleToDepot the
        // occupant(s). Recorded by station_id (de-dup) with a footprint
        // tile for the occupant scan. Next month's pass clears the
        // now-empty airport.
        if (("foreign_airports" in stats) &&
            GSStation.IsValidStation(station_id) &&
            !(station_id in stats.foreign_airports)) {
            stats.foreign_airports[station_id] <- tile;
        }
        if (Config.verbose_logging) {
            GSLog.Info("[sweep]     airport (" +
                       GSMap.GetTileX(tile) + "," + GSMap.GetTileY(tile) +
                       ") REFUSED — err=" + GSError.GetLastError() +
                       " '" + GSError.GetLastErrorString() + "'");
        }
    }
    return ok;
}

function MainGS::_SweepBridge(tile, owner, stats) {
    // Stage 2.3c-fix (#A) — only rail bridges are swept; road bridges and
    // aqueducts persist (co-optable). Defence in depth: _SweepIsCandidate
    // already excludes them, so this is belt-and-braces.
    if (!GSTile.HasTransportType(tile, GSTile.TRANSPORT_RAIL)) return false;
    stats.bridge += 1;
    return this._SweepDemolish(tile, owner, stats, "bridge");
}

function MainGS::_SweepTunnel(tile, owner, stats) {
    if (!GSTile.HasTransportType(tile, GSTile.TRANSPORT_RAIL)) return false;
    stats.tunnel += 1;
    return this._SweepDemolish(tile, owner, stats, "tunnel");
}


// --- cargo-loss news -------------------------------------------------

// Phase 5. station_id may already be invalid by call time (whole-
// airport remove may have torn the station down). Fall back to a
// generic message in that case.
function MainGS::_SweepFireCargoLossNews(owner, station_id, lost_tonnage,
                                         cargo_id) {
    local station_name = "demolished station";
    if (GSStation.IsValidStation(station_id)) {
        local nm = GSStation.GetName(station_id);
        if (nm != null) station_name = nm;
    }
    local cargo_label = "cargo";
    if (cargo_id != -1) {
        local cnm = GSCargo.GetCargoLabel(cargo_id);
        if (cnm != null) cargo_label = cnm;
    }
    local body = lost_tonnage + " t of " + cargo_label +
                 " lost at " + station_name +
                 " (foreign-infrastructure sweep).";
    GSNews.Create(GSNews.NT_GENERAL, body, owner, GSNews.NR_NONE, 0);
}
