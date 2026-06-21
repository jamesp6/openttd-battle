/*
 * sweep_trains.nut — Stage 2.3b §S2-5 train handling.
 *
 * Sits ALONGSIDE sweep.nut (2.3a). 2.3a clears the static
 * infrastructure (rail/station/depot/airport/bridge/tunnel tiles). 2.3b
 * handles trains parked on or trapped in that infrastructure, in three
 * progressive steps:
 *
 *   Step 1 — foreign-depot train sell (Phase 1)
 *     Run BEFORE the depot tile is demolished. For each train parked in
 *     a foreign rail depot: puppet the train's owner, SellVehicle,
 *     refund the difference between the engine-returned scrap value and
 *     the original build cost so the seller is made whole (per concept
 *     §S2-5 "full refund"). Hooked from sweep.nut::_SweepDepot.
 *
 *   Step 3 — sacrificial-crash for trains still on foreign rail (Phase 3/4)
 *     After the 2.3a per-tile sweep finishes, any rail tile that was
 *     refused with ERR_VEHICLE_IN_THE_WAY has a train on it. For each
 *     such trapped train:
 *       a) Find an orthogonally-buildable neighbour of the train's
 *          tile. If one exists, build a rail depot there under owner-
 *          puppet, build the cheapest loco in it, refund the build
 *          costs.
 *       b) If no adjacent neighbour is buildable, probe outward along
 *          the rail direction for an extension-rail path with a
 *          buildable neighbour. Lay extension rail; build depot at the
 *          neighbour; build loco; refund.
 *       c) Apply the §S2-5 step-4 signal-place-then-remove hack to
 *          force collision: build a SIGNALTYPE_NORMAL_TWOWAY signal
 *          between the new depot and the trapped train, start the
 *          sacrificial loco, remove the signal once the sacrificial
 *          has physically left its depot. The engine merges the two
 *          reserved blocks and fires ET_VEHICLE_CRASHED for both.
 *     Verified mechanism — see design/stage2.1_notes.md Phase 4.
 *
 *   Phase 5 — bridge/tunnel fallback
 *     Trapped train on a bridge or tunnel head with no
 *     extension/adjacent buildable within budget: log, defer to next
 *     month. Future passes either find buildable terrain or the train
 *     moves on its own.
 *
 * Why a separate file: keeps sweep.nut focused on the per-class tile
 * demolish dispatcher; 2.3b adds vehicle-state mechanics that don't
 * fit that pattern (multi-tick interactions: SellVehicle is
 * immediate but BuildDepot + BuildVehicle + StartStopVehicle +
 * RemoveSignal + crash-event poll is a small state machine per
 * trapped train). Wiring lives in sweep.nut where the dispatcher is.
 *
 * Refund model: same multiplier as 2.3a (Config.sweep_refund_multiplier).
 * SellVehicle credits the seller with vanilla scrap value; we capture
 * via GSAccounting and top up by (cost_returned * multiplier) so the
 * seller approaches a full refund. BuildRailDepot + BuildVehicle costs
 * are similarly captured and refunded so the puppeted owner pays
 * nothing net for the sacrificial-crash machinery (concept §S2-5
 * step 5: tile + depot + sacrificial loco all refunded; crashed
 * vehicles do not).
 *
 * Per-scenario observability — `last_sweep_stats[cid]` extensions:
 *   trains_sold      : count of trains sold via the depot pre-pass.
 *   trains_crashed   : count of trapped trains for which a crash event
 *                      was observed during this monthly tick.
 *   trains_deferred  : count of trapped trains skipped this pass
 *                      (bridge/tunnel fallback, or extension-rail
 *                      probe budget exhausted).
 *   trapped_tiles    : array of {tile, vid} entries for trapped
 *                      trains observed on rail tiles after the 2.3a
 *                      per-tile sweep returned refused.
 */


// ====================================================================
// Step 1 — depot pre-pass.
//
// Called from sweep.nut::_SweepDepot before the DemolishTile under
// owner-mode. For rail depots only — road / ship depots are 2.3c.
// Returns the number of trains evacuated (0 if depot was already
// empty). Caller (the depot sweep) does not gate the demolish on this
// return value — if the depot is now empty the DemolishTile will
// succeed; if not, the demolish refuses as in 2.3a and the trapped-
// train pass below picks it up.
// ====================================================================

function MainGS::_SweepTrainsInDepot(tile, owner, stats) {
    if (!GSRail.IsRailDepotTile(tile)) return 0;

    // Trains in a depot have IsValidVehicle && IsStoppedInDepot &&
    // VT_RAIL. GSVehicleList_Depot(tile) was the first attempt — it
    // returns vehicles with the depot in their order chain, NOT
    // vehicles currently parked there with no matching order
    // (verified empirically — pre-pass found 0 candidates for a
    // freshly-built loco that had been put into the depot manually).
    // Fall back to the global list filtered by owner + location +
    // stopped-in-depot. Cheap (small fleets per test); production
    // optimisation tracked separately if a soak match accumulates
    // 1000s of vehicles.
    local sold = 0;
    local vlist = GSVehicleList();
    foreach (vid, _ in vlist) {
        if (!GSVehicle.IsValidVehicle(vid)) continue;
        if (GSVehicle.GetVehicleType(vid) != GSVehicle.VT_RAIL) continue;
        if (GSVehicle.GetOwner(vid) != owner) continue;
        // Match on location only — IsStoppedInDepot returns false for
        // auto-started trains even when they're physically AT their
        // depot tile (engine flags "started" globally; the moment-by-
        // moment "in the depot waiting for path" state is not exposed
        // via that predicate). Let the engine decide via SellVehicle's
        // own gate — if the train is mid-transit through the tile and
        // SellVehicle refuses, we fall through to the trapped-train
        // pass on a later month when the train is actually parked.
        if (GSVehicle.GetLocation(vid) != tile) continue;

        // Per spike Phase 3: SellVehicle CAN-DO under owner-puppet on
        // own vehicle parked in own depot. SellVehicle returns true on
        // success and credits the engine's scrap value to the puppet.
        // We then add a top-up refund using the same multiplier model
        // as the 2.3a tile sweep — concept §S2-5 calls for a full
        // refund (not just scrap value).
        local sold_ok;
        local cost;   // SellVehicle credits a negative cost (income);
                      //   we capture so the multiplier top-up is keyed
                      //   on the actual engine-side number.
        {
            local cm  = GSCompanyMode(owner);
            local acc = GSAccounting();
            sold_ok = GSVehicle.SellVehicle(vid);
            cost = acc.GetCosts();
        }
        if (!sold_ok) {
            if (Config.verbose_logging) {
                GSLog.Info("[sweep_trains]   depot-sell REFUSED vid=" + vid +
                           " at (" + GSMap.GetTileX(tile) + "," +
                           GSMap.GetTileY(tile) + ") — err=" +
                           GSError.GetLastError() + " '" +
                           GSError.GetLastErrorString() + "'");
            }
            continue;
        }
        sold += 1;
        // SellVehicle returns a negative "cost" (income for the
        // seller). The 2.3a refund formula is `refund = demo_cost *
        // multiplier`; for a negative cost we want the multiplier to
        // top UP the seller's wallet by an absolute amount. Use the
        // absolute value × multiplier so the seller's net position is
        // approximately full refund (build_cost ≈ scrap_value × 2 for
        // engines, × multiplier=5 lands the seller a bit over full
        // refund on average — same trade-off as 2.3a).
        local abs_cost = (cost < 0) ? -cost : cost;
        local refund = abs_cost * Config.sweep_refund_multiplier;
        if (refund > 0) {
            GSCompany.ChangeBankBalance(owner, refund,
                GSCompany.EXPENSES_CONSTRUCTION, tile);
            stats.refunded_total += refund;
        }
        if (Config.verbose_logging) {
            GSLog.Info("[sweep_trains]   sold vid=" + vid + " from depot (" +
                       GSMap.GetTileX(tile) + "," + GSMap.GetTileY(tile) +
                       ") scrap_value=" + abs_cost + " refund=" + refund);
        }
    }
    if (sold > 0) {
        stats.trains_sold += sold;
    }
    return sold;
}


// ====================================================================
// Step 3 / Phase 3-5 — trapped-train sweep.
//
// Called from ProcessForeignInfraSweep AFTER the per-tile sweep loop
// completes for a company. Iterates the trapped_tiles list the 2.3a
// per-tile sweep recorded (rail tiles refused with vehicle-in-the-way)
// and applies the sacrificial-crash mechanism to each.
// ====================================================================

function MainGS::_SweepTrappedTrains(owner, stats) {
    if (!("trapped_tiles" in stats)) return;
    if (stats.trapped_tiles.len() == 0) return;

    GSLog.Info("[sweep_trains]   company " + owner + ": " +
               stats.trapped_tiles.len() + " trapped train(s) to evict.");

    // Two phases so all trains are handled SIMULTANEOUSLY (their travel
    // to their depots overlaps) instead of one-at-a-time:
    //   Phase 1 — DISPATCH: for each distinct train, build an aligned
    //             depot if needed and issue SendVehicleToDepot. No
    //             waiting. Collect the vids that were successfully
    //             dispatched.
    //   Phase 2 — POLL+SELL: a single poll loop watches every dispatched
    //             train and force-sells each one as soon as it parks in
    //             its depot. The budget is shared, so N trains take the
    //             time of the slowest single train, not the sum.
    //
    // De-dup by vid — a long train spans multiple recorded tiles but
    // must be evicted once. entry.tile is only a geometry hint for the
    // fallback depot when send-to-depot can't reach an existing one.
    local seen = {};
    local dispatched = [];
    local built = {};   // vid -> [tiles WE built (eviction depot + extension)]
    local orig  = {};   // vid -> [original blocked infra tiles]
    foreach (entry in stats.trapped_tiles) {
        local vid = entry.vid;
        // Record every recorded tile for this train (before the de-dup
        // skip) so cleanup demolishes all of the infra it was blocking.
        if (!(vid in orig)) orig[vid] <- [];
        orig[vid].append(entry.tile);

        if (vid in seen) continue;
        seen[vid] <- true;
        if (!GSVehicle.IsValidVehicle(vid)) continue;
        if (GSVehicle.GetVehicleType(vid) != GSVehicle.VT_RAIL) continue;

        local trapped_tile = entry.tile;
        local on_structure = GSBridge.IsBridgeTile(trapped_tile) ||
                             GSTunnel.IsTunnelTile(trapped_tile);
        local budget = on_structure ? 4 : 10;

        local info = this._SweepDispatchTrapped(trapped_tile, vid, owner,
                                                stats, budget);
        if (info != null) {
            dispatched.append(vid);
            built[vid] <- info.built_tiles;
        } else {
            stats.trains_deferred += 1;
            GSLog.Info("[sweep_trains]     vid=" + vid + " @ (" +
                       GSMap.GetTileX(trapped_tile) + "," +
                       GSMap.GetTileY(trapped_tile) +
                       ") — no reachable/buildable depot, deferred.");
        }
    }

    // Phase 2 — one shared poll loop sells every dispatched train as it
    // arrives. Returns the vids actually sold this pass.
    local evicted = this._SweepPollSellAll(dispatched, owner, stats);

    // Phase 3 — CLEANUP. For every train that was actually evicted, end
    // the job in the SAME pass: demolish the temporary eviction depot +
    // extension rail we built for it (no refund — the build was already
    // refunded), and demolish the original infrastructure it was
    // blocking (now empty; refunded per the 2.3a model). Trains that
    // only deferred keep their depot — they are still heading to it.
    foreach (vid in evicted) {
        if (vid in built) {
            foreach (tl in built[vid]) this._SweepRemoveBuilt(tl, owner);
        }
        if (vid in orig) {
            foreach (tl in orig[vid]) this._SweepCleanupBlocked(tl, owner, stats);
        }
    }
}


// _SweepDispatchTrapped: build a depot if needed and ROUTE one train to
// a depot. Does NOT wait or sell — that's batched in _SweepPollSellAll
// so all trains travel concurrently.
//
//   1. SendVehicleToDepot — if the train can already reach one of the
//      owner's depots over its own track, route it there. No build.
//   2. Otherwise build a depot ALIGNED with the train's track axis
//      (adjacent finder, or extension fallback laying colinear rail),
//      flatten the depot tile if sloped, then route.
//
// Refund: forced construction (depot + connecting rail) is refunded;
// the TRAIN is not (rolling stock on conquered territory is forfeit).
//
// `budget` is the extension-rail probe distance. Returns a result
// { built_tiles = [...] } if a depot order was set (train dispatched) —
// built_tiles lists the tiles WE built (eviction depot + extension rail)
// so the cleanup phase can remove them after the sale, or is empty when
// the train reached an existing depot without any build. Returns null
// to defer.
function MainGS::_SweepDispatchTrapped(trapped_tile, vid, owner, stats, budget) {
    GSLog.Info("[sweep_trains]   evict-dispatch vid=" + vid + " @ (" +
               GSMap.GetTileX(trapped_tile) + "," +
               GSMap.GetTileY(trapped_tile) + ") budget=" + budget);

    // Step 1: already-reachable depot (no build).
    if (this._SweepTrySendToDepot(vid, owner)) return { built_tiles = [] };

    // Step 2: build an aligned depot, then route.
    local depot_info = this._SweepFindAdjacentDepotSite(trapped_tile);
    if (depot_info == null) {
        depot_info = this._SweepFindExtensionDepotSite(trapped_tile, owner,
                                                       stats, budget);
        if (depot_info == null) return null;
    }
    local depot_tile  = depot_info.depot_tile;
    local depot_front = depot_info.depot_front;

    GSLog.Info("[sweep_trains]     building depot at (" +
               GSMap.GetTileX(depot_tile) + "," + GSMap.GetTileY(depot_tile) +
               ") front=(" + GSMap.GetTileX(depot_front) + "," +
               GSMap.GetTileY(depot_front) + ") ext=" +
               depot_info.extension_tiles.len());

    local railtype = GSRail.GetRailType(trapped_tile);
    if (railtype < 0) {
        for (local c = 0; c < 64; c++) {
            GSRail.SetCurrentRailType(c);
            if (GSRail.GetCurrentRailType() == c) { railtype = c; break; }
        }
    }

    // Uneven-terrain handling: a rail depot needs a flat tile.
    this._SweepFlattenTile(depot_tile, owner, stats);

    local depot_ok;
    local depot_cost;
    {
        local cm  = GSCompanyMode(owner);
        local acc = GSAccounting();
        GSRail.SetCurrentRailType(railtype);
        depot_ok = GSRail.BuildRailDepot(depot_tile, depot_front);
        depot_cost = acc.GetCosts();
    }
    if (!depot_ok) {
        GSLog.Info("[sweep_trains]     depot build REFUSED — err=" +
                   GSError.GetLastError() + " '" +
                   GSError.GetLastErrorString() + "'");
        return null;
    }
    if (depot_cost > 0) {
        GSCompany.ChangeBankBalance(owner, depot_cost,
            GSCompany.EXPENSES_CONSTRUCTION, depot_tile);
        stats.refunded_total += depot_cost;
    }

    // Tiles we built, for the post-eviction cleanup (depot + any
    // extension rail laid by the extension finder).
    local built_tiles = [depot_tile];
    foreach (e in depot_info.extension_tiles) built_tiles.append(e);

    // Route to the built depot.
    if (this._SweepTrySendToDepot(vid, owner)) {
        return { built_tiles = built_tiles };
    }
    GSLog.Info("[sweep_trains]     vid=" + vid + " could not be routed to " +
               "the built depot — defer.");
    return null;
}

// Issue SendVehicleToDepot under the owner's mode. Returns true if the
// engine accepted the order (a reachable depot exists). Does not wait.
function MainGS::_SweepTrySendToDepot(vid, owner) {
    local cm = GSCompanyMode(owner);
    return GSVehicle.SendVehicleToDepot(vid);
}

// Batch poll: watch every dispatched train and force-sell each as soon
// as it parks in a depot. Shared budget — all trains travel at once.
// Non-arrivals (still en route when the budget runs out) are counted as
// deferred; they keep their depot order and are caught next month.
function MainGS::_SweepPollSellAll(vids, owner, stats) {
    local evicted = [];
    if (vids.len() == 0) return evicted;

    local remaining = {};
    foreach (v in vids) remaining[v] <- true;
    local kicked = {};

    for (local i = 0; i < 600 && remaining.len() > 0; i++) {
        local done = [];
        foreach (v, _ in remaining) {
            if (!GSVehicle.IsValidVehicle(v)) { done.append(v); continue; }
            if (GSVehicle.IsStoppedInDepot(v)) {
                local sold;
                {
                    local cm = GSCompanyMode(owner);
                    sold = GSVehicle.SellVehicle(v);
                }
                if (sold) {
                    stats.trains_evicted += 1;
                    evicted.append(v);
                    GSLog.Info("[sweep_trains]     EVICTED vid=" + v +
                               " (sent to depot + force-sold, no refund).");
                } else {
                    GSLog.Info("[sweep_trains]     SellVehicle REFUSED vid=" +
                               v + " err=" + GSError.GetLastError());
                }
                done.append(v);
            } else if (i >= 30 && GSVehicle.GetCurrentSpeed(v) == 0 &&
                       !(v in kicked)) {
                local cm = GSCompanyMode(owner);
                GSVehicle.StartStopVehicle(v);   // unblock if halted
                kicked[v] <- true;
            }
        }
        foreach (v in done) delete remaining[v];
        if (remaining.len() > 0) GSController.Sleep(10);
    }

    // Anything still en route when the shared budget ran out — defer.
    foreach (v, _ in remaining) {
        stats.trains_deferred += 1;
        GSLog.Info("[sweep_trains]     vid=" + v + " did not reach a depot " +
                   "within the shared budget — deferred to next month.");
    }
    return evicted;
}

// Remove a tile WE built for the eviction (depot / extension rail).
// No refund — its construction was already refunded on the way in, so
// refunding the demolish too would over-credit the owner. Guarded to
// only touch the owner's own tile.
function MainGS::_SweepRemoveBuilt(tile, owner) {
    if (!GSMap.IsValidTile(tile)) return;
    if (GSTile.GetOwner(tile) != owner) return;
    local cm = GSCompanyMode(owner);
    local ok = GSTile.DemolishTile(tile);
    if (Config.verbose_logging) {
        GSLog.Info("[sweep_trains]     cleanup: removed built tile (" +
                   GSMap.GetTileX(tile) + "," + GSMap.GetTileY(tile) +
                   ") -> " + ok);
    }
}

// Demolish the original infrastructure the train was blocking, now that
// the train is gone. Owner-owned only; refunded via the 2.3a model
// (_SweepDemolish captures the demolish cost and refunds × multiplier).
// Skips tiles already cleared (GetOwner flips to OWNER_NONE) or never
// ours.
function MainGS::_SweepCleanupBlocked(tile, owner, stats) {
    if (!GSMap.IsValidTile(tile)) return;
    if (GSTile.GetOwner(tile) != owner) return;
    // Only in-scope rail-ish classes (defensive — never industry/HQ).
    if (!this._SweepIsCandidate(tile)) return;
    this._SweepDemolish(tile, owner, stats, "post-evict");
}



// --- helpers -------------------------------------------------------

// Uneven-terrain handling. Flatten `tile` to SLOPE_FLAT so a rail
// depot can be built on it. Returns true if the tile is (or became)
// flat. LevelTiles over a single-tile rectangle levels that tile to a
// common corner height. The forced terraform cost is refunded. If the
// engine refuses to flatten (e.g. a steep coastal tile bordering
// water at multiple heights), returns false and the caller defers.
function MainGS::_SweepFlattenTile(tile, owner, stats) {
    // Lower the raised corners until the tile is flat. GSTile.GetSlope
    // returns a bitmask of which corners are up; LowerTile(tile, slope)
    // lowers exactly those corners. One pass suffices for a simple
    // single/double-corner slope; steep slopes (the "steep" flag makes
    // GetSlope > 15) may need a couple of iterations, so loop with a
    // small guard. LevelTiles over a single-tile rectangle is a no-op
    // (verified 2026-06-21) — corner-lowering is the working path.
    local total_cost = 0;
    for (local iter = 0; iter < 8; iter++) {
        local s = GSTile.GetSlope(tile);
        if (s == GSTile.SLOPE_FLAT) break;
        local ok;
        local cost;
        {
            local cm  = GSCompanyMode(owner);
            local acc = GSAccounting();
            ok = GSTile.LowerTile(tile, s);
            cost = acc.GetCosts();
        }
        if (cost > 0) total_cost += cost;
        if (!ok) break;
    }
    if (total_cost > 0) {
        GSCompany.ChangeBankBalance(owner, total_cost,
            GSCompany.EXPENSES_CONSTRUCTION, tile);
        stats.refunded_total += total_cost;
    }
    local flat = (GSTile.GetSlope(tile) == GSTile.SLOPE_FLAT);
    if (!flat) {
        GSLog.Info("[sweep_trains]     could not flatten (" +
                   GSMap.GetTileX(tile) + "," + GSMap.GetTileY(tile) +
                   ") slope=" + GSTile.GetSlope(tile));
    }
    return flat;
}

// Unit orthogonal tile-index step (±1 or ±mx) pointing from tile `a`
// toward tile `b`, when they share a row or column. -1/+1 along X
// (east/west), -mx/+mx along Y (north/south). Returns 0 if not
// orthogonally colinear (shouldn't happen for bridge/tunnel ends,
// which are always straight).
function MainGS::_SweepOrthoDir(a, b) {
    local mx = GSMap.GetMapSizeX();
    local ax = GSMap.GetTileX(a), ay = GSMap.GetTileY(a);
    local bx = GSMap.GetTileX(b), by = GSMap.GetTileY(b);
    if (ay == by && ax != bx) return (bx > ax) ? 1 : -1;
    if (ax == bx && ay != by) return (by > ay) ? mx : -mx;
    return 0;
}

// Detect the orthogonal axis direction(s) the track at `tile`
// connects to — the "ends of the track the train is placed on"
// (playtest bug 2026-06-20). Returns an array of unit tile-index
// steps (±1 / ±mx). The sacrificial depot must be laid colinear with
// ONE of these so the depot exit feeds straight into the trapped
// train's track.
//
//   - Bridge / tunnel head: the span runs straight; the reachable
//     approach is OFF the near head, away from the far end. Returns
//     the single outbound direction (-dir-toward-other-end).
//   - Rail station: GetRailStationDirection gives the platform axis
//     (NE_SW → X, NW_SE → Y); both directions along it are ends.
//   - Plain / corner rail: GetRailTracks is a TrackBits mask. The two
//     straight bits map to their axis; the four corner bits each
//     connect two orthogonal edges (e.g. NW_NE connects the NW and
//     NE edges). Diagonal track is a run of corner pieces, so a
//     corner's two edges are the directions a sacrificial loco can
//     approach from.
function MainGS::_SweepTrackAxisDirs(tile) {
    local mx = GSMap.GetMapSizeX();
    // NE neighbour = -1 (X-), SW = +1 (X+), NW = -mx (Y-), SE = +mx (Y+).
    if (GSBridge.IsBridgeTile(tile)) {
        local dir = this._SweepOrthoDir(tile, GSBridge.GetOtherBridgeEnd(tile));
        return (dir != 0) ? [-dir] : [];
    }
    if (GSTunnel.IsTunnelTile(tile)) {
        local dir = this._SweepOrthoDir(tile, GSTunnel.GetOtherTunnelEnd(tile));
        return (dir != 0) ? [-dir] : [];
    }
    if (GSRail.IsRailStationTile(tile)) {
        local sd = GSRail.GetRailStationDirection(tile);
        if (sd == GSRail.RAILTRACK_NE_SW) return [-1, 1];
        return [-mx, mx];
    }
    local tr = GSRail.GetRailTracks(tile);
    local dirs = [];
    local add = function(arr, v) {
        foreach (e in arr) if (e == v) return;
        arr.append(v);
    };
    if (tr & GSRail.RAILTRACK_NE_SW) { add(dirs, -1);  add(dirs, 1);  }
    if (tr & GSRail.RAILTRACK_NW_SE) { add(dirs, -mx); add(dirs, mx); }
    if (tr & GSRail.RAILTRACK_NW_NE) { add(dirs, -mx); add(dirs, -1); }  // NW + NE
    if (tr & GSRail.RAILTRACK_SW_SE) { add(dirs, 1);   add(dirs, mx); }  // SW + SE
    if (tr & GSRail.RAILTRACK_NW_SW) { add(dirs, -mx); add(dirs, 1);  }  // NW + SW
    if (tr & GSRail.RAILTRACK_NE_SE) { add(dirs, -1);  add(dirs, mx); }  // NE + SE
    return dirs;
}

// True if `tile` is part of a continuous rail line (plain track,
// station, or waypoint) — i.e. the sacrificial loco can travel
// through it. Depots are excluded (they cap the line). Bridge/tunnel
// handled separately by the caller (span jump).
function MainGS::_SweepIsThroughRail(tile) {
    if (!GSRail.IsRailTile(tile)) return false;
    if (GSRail.IsRailDepotTile(tile)) return false;
    return true;
}

// Find a viable AXIS-ALIGNED depot site for the §S2-5 step-3a path
// (playtest fix 2026-06-20).
//
// Walk along each track-axis direction from the trapped tile, passing
// THROUGH plain rail, stations, waypoints and bridge/tunnel spans
// (jumping across to the far end), until reaching the first clear flat
// tile past the end of the track. Place the depot there, fronting the
// last track tile — so the depot's exit track is colinear with the
// trapped train's line and the sacrificial loco drives straight at it.
//
// Requires depot_front != trapped_tile (≥1 track tile between depot
// and train, so a divider signal has somewhere to sit). If the track
// ends right at the trapped tile in a direction (no room), that
// direction is skipped; the caller falls back to
// _SweepFindExtensionDepotSite which lays connecting rail.
//
// Returns { depot_tile, depot_front, extension_tiles=[], axis_dt } or
// null.
function MainGS::_SweepFindAdjacentDepotSite(trapped_tile) {
    local dirs = this._SweepTrackAxisDirs(trapped_tile);
    // The stranded train can only travel over its OWN rail. A foreign
    // tile on the line (e.g. the conqueror's station) is impassable, so
    // a depot built beyond it is unreachable. Walk only through tiles
    // owned by the train's owner; a direction blocked by foreign infra
    // is abandoned and the other end of the segment is tried instead
    // (playtest fix 2026-06-21).
    local owner = GSTile.GetOwner(trapped_tile);
    foreach (dt in dirs) {
        local cur = trapped_tile;   // last confirmed track tile
        local guard = 0;
        while (guard++ < 60) {
            local nxt = cur + dt;
            if (!GSMap.IsValidTile(nxt)) break;

            // Bridge / tunnel span: jump across to the far head and keep
            // walking the same axis — but only if the head is the
            // train's own (a foreign bridge/tunnel is impassable).
            if (GSBridge.IsBridgeTile(nxt)) {
                if (GSTile.GetOwner(nxt) != owner) break;
                cur = GSBridge.GetOtherBridgeEnd(nxt);
                continue;
            }
            if (GSTunnel.IsTunnelTile(nxt)) {
                if (GSTile.GetOwner(nxt) != owner) break;
                cur = GSTunnel.GetOtherTunnelEnd(nxt);
                continue;
            }

            // Through-rail (plain / station / waypoint): keep walking,
            // but only over the train's own track. Foreign rail/station
            // on the line blocks the train → stop, try the other end.
            if (this._SweepIsThroughRail(nxt)) {
                if (GSTile.GetOwner(nxt) != owner) break;
                cur = nxt;
                continue;
            }

            // A rail depot caps the line — can't pass, can't depot here.
            if (GSRail.IsRailDepotTile(nxt)) break;

            // First non-rail tile: candidate depot site. The depot
            // fronts `cur` (the last track tile, which may BE the
            // trapped tile — no intermediate "signal gap" track is
            // needed now the crash mechanic is gone). Slope is NOT
            // required to be flat here: the build step flattens the
            // chosen tile via LevelTiles, so any buildable tile is a
            // candidate (uneven-terrain handling).
            if (GSTile.IsBuildable(nxt)) {
                return {
                    depot_tile = nxt,
                    depot_front = cur,
                    extension_tiles = [],
                    axis_dt = dt,
                };
            }
            break;   // blocked (water, building)
        }
    }
    return null;
}

// Extension-rail fallback (playtest fix 2026-06-20 — now COLINEAR).
//
// Used when _SweepFindAdjacentDepotSite finds no clear depot tile past
// an open track end (e.g. the track ends right at the trapped train,
// or the only clear land is one tile too far). Walks each track-axis
// direction, laying connecting rail STRAIGHT along the axis, then
// places the depot colinear at the end — depot exit, extension rail,
// and the trapped train's track all share one straight line so the
// sacrificial loco drives directly at the train.
//
// Old behaviour laid a perpendicular spur and opened the depot AWAY
// from the line — the depot exit never connected to the train's track,
// which is the root cause this fix addresses. Aligned placement is now
// used here too, not just in the adjacent finder.
//
// Budget = max colinear rail tiles laid before giving up a direction.
function MainGS::_SweepFindExtensionDepotSite(trapped_tile, owner, stats,
                                              budget) {
    local dirs = this._SweepTrackAxisDirs(trapped_tile);
    foreach (dt in dirs) {
        // Walk to the existing track end along this axis (through the
        // train's OWN plain rail / stations / bridge-tunnel spans only;
        // foreign infra on the line is impassable so we stop there and
        // try the other end).
        local end = trapped_tile;
        local guard = 0;
        while (guard++ < 60) {
            local nxt = end + dt;
            if (!GSMap.IsValidTile(nxt)) { end = -1; break; }
            if (GSBridge.IsBridgeTile(nxt)) {
                if (GSTile.GetOwner(nxt) != owner) break;
                end = GSBridge.GetOtherBridgeEnd(nxt); continue;
            }
            if (GSTunnel.IsTunnelTile(nxt)) {
                if (GSTile.GetOwner(nxt) != owner) break;
                end = GSTunnel.GetOtherTunnelEnd(nxt); continue;
            }
            if (this._SweepIsThroughRail(nxt)) {
                if (GSTile.GetOwner(nxt) != owner) break;
                end = nxt; continue;
            }
            break;   // nxt is the first non-track tile past the end
        }
        if (end == -1) continue;

        // Lay colinear rail outward from `end`, one tile at a time, then
        // try to drop the depot on the next clear tile fronting the last
        // rail. Stop at budget or first blocked tile.
        local prev = end;
        local laid = [];
        for (local step = 1; step <= budget; step++) {
            local cand = end + dt * step;
            local beyond = end + dt * (step + 1);
            if (!GSMap.IsValidTile(cand) || !GSMap.IsValidTile(beyond)) break;

            // Stop if we run into station/depot/waypoint/bridge/tunnel —
            // can't lay plain rail over them.
            if (GSTile.IsStationTile(cand) || GSRail.IsRailDepotTile(cand) ||
                GSRail.IsRailWaypointTile(cand) || GSBridge.IsBridgeTile(cand) ||
                GSTunnel.IsTunnelTile(cand)) break;

            // `cand` must become plain rail. If not already, build it
            // colinear (BuildRail straight from prev through cand to
            // beyond keeps the piece on the axis).
            if (!GSRail.IsRailTile(cand)) {
                // Slope not required — BuildRail tolerates sloped tiles;
                // it refuses (break) if the slope is genuinely unusable.
                if (!GSTile.IsBuildable(cand)) break;
                local rail_ok;
                local rail_cost;
                {
                    local cm  = GSCompanyMode(owner);
                    local acc = GSAccounting();
                    GSRail.SetCurrentRailType(GSRail.GetRailType(trapped_tile));
                    rail_ok = GSRail.BuildRail(prev, cand, beyond);
                    rail_cost = acc.GetCosts();
                }
                if (!rail_ok) break;
                laid.append(cand);
                if (rail_cost > 0) {
                    GSCompany.ChangeBankBalance(owner, rail_cost,
                        GSCompany.EXPENSES_CONSTRUCTION, cand);
                    stats.refunded_total += rail_cost;
                }
            }

            // Now `cand` is rail. If `beyond` is a buildable non-rail
            // tile, depot goes there fronting cand — colinear. Slope is
            // not required (the build step flattens via LevelTiles).
            if (!GSRail.IsRailTile(beyond) &&
                GSTile.IsBuildable(beyond)) {
                return {
                    depot_tile = beyond,
                    depot_front = cand,
                    extension_tiles = laid,
                    axis_dt = dt,
                };
            }
            prev = cand;
        }
    }
    return null;
}
