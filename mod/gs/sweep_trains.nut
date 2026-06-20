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
               stats.trapped_tiles.len() + " trapped train(s) to sacrifice.");

    // De-dup by vehicle id — a long train spans multiple tiles, each
    // tile might independently appear in trapped_tiles, but the
    // sacrificial-crash should fire once per train.
    local seen = {};
    foreach (entry in stats.trapped_tiles) {
        local vid = entry.vid;
        if (vid in seen) continue;
        seen[vid] <- true;
        if (!GSVehicle.IsValidVehicle(vid)) continue;
        if (GSVehicle.GetVehicleType(vid) != GSVehicle.VT_RAIL) continue;

        // Quick-skip: if the vehicle has moved off the recorded tile by
        // the time the trapped-train pass runs, it's no longer trapped
        // here — the per-tile sweep's refused entry was a one-tick
        // moment-of-transit snapshot. The vehicle will get caught on a
        // later monthly pass if it's still problematic. Skipping here
        // avoids spending the sacrificial-crash budget on a vehicle
        // that vacated voluntarily.
        if (GSVehicle.GetLocation(vid) != entry.tile) {
            if (Config.verbose_logging) {
                GSLog.Info("[sweep_trains]   vid=" + vid +
                           " no longer at tile (" +
                           GSMap.GetTileX(entry.tile) + "," +
                           GSMap.GetTileY(entry.tile) + ") — moved on, skip.");
            }
            continue;
        }

        // Bridge/tunnel fallback (Phase 5): a train on a bridge span
        // returns the bridge head tile from GetLocation. Defer if
        // either end of the bridge or the tunnel head sits in a
        // foreign tile with no terrestrial adjacent buildable.
        local trapped_tile = entry.tile;
        local on_structure = GSBridge.IsBridgeTile(trapped_tile) ||
                             GSTunnel.IsTunnelTile(trapped_tile);
        if (on_structure) {
            // Try the per-Phase-5 budget probe: probe Phase 4 with a
            // small budget (4) — if no adjacent or short-range
            // extension succeeds, defer to next month.
            if (!this._SweepCrashTrapped(trapped_tile, vid, owner, stats, 4)) {
                stats.trains_deferred += 1;
                GSLog.Info("[sweep_trains]     vid=" + vid +
                           " on bridge/tunnel @ (" +
                           GSMap.GetTileX(trapped_tile) + "," +
                           GSMap.GetTileY(trapped_tile) +
                           ") — deferred to next month (Phase 5 fallback).");
            }
            continue;
        }

        // Non-bridge/tunnel trapped trains: full extension-rail budget
        // (10 tiles) for the §S2-5 step-3b fallback.
        if (!this._SweepCrashTrapped(trapped_tile, vid, owner, stats, 10)) {
            stats.trains_deferred += 1;
            GSLog.Info("[sweep_trains]     vid=" + vid + " @ (" +
                       GSMap.GetTileX(trapped_tile) + "," +
                       GSMap.GetTileY(trapped_tile) +
                       ") — no path to sacrificial depot, deferred.");
        }
    }
}


// _SweepCrashTrapped: apply the §S2-5 step-3+4 signal-place-then-remove
// hack against one trapped train. Returns true if a crash event was
// observed; false if the depot could not be built within the budget
// (caller logs + defers).
//
// `budget` caps how far along the rail direction we probe for an
// extension-rail path before giving up. Phase 4 uses ~10; Phase 5
// bridge/tunnel fallback uses a smaller value (e.g. 4) to defer quickly.
function MainGS::_SweepCrashTrapped(trapped_tile, vid, owner, stats, budget) {
    GSLog.Info("[sweep_trains]   crash-attempt vid=" + vid + " @ (" +
               GSMap.GetTileX(trapped_tile) + "," +
               GSMap.GetTileY(trapped_tile) + ") budget=" + budget);

    // Step 3a — try adjacent buildable neighbour first.
    local depot_info = this._SweepFindAdjacentDepotSite(trapped_tile);
    if (depot_info == null) {
        // Step 3b — extension-rail fallback. Probe outward along the
        // rail track direction for an extension path that ends with an
        // adjacent buildable neighbour.
        depot_info = this._SweepFindExtensionDepotSite(trapped_tile, owner,
                                                       stats, budget);
        if (depot_info == null) return false;
    }

    // Build the rail depot at the chosen neighbour, with `front` set
    // to the rail tile (so the depot opens onto the foreign rail row).
    local depot_tile = depot_info.depot_tile;
    local depot_front = depot_info.depot_front;

    // PRE-FLIGHT: viability check for the §S2-5 step-4 signal-place-
    // then-remove hack. The hack needs a rail tile BETWEEN the depot's
    // front and the trapped train where a divider signal can sit.
    // When depot_front == trapped_tile (the trapped train is parked
    // AT the rail tile the depot's exit opens onto, e.g. trapped in
    // the existing foreign depot that the 2.3a sweep refused) there's
    // no room for the signal and the trains would alternate forever
    // (spike Phase 4 finding). Bail before spending money on the
    // depot / loco / wagon — the trapped train will be revisited next
    // month, possibly with different geometry after other foreign
    // tiles in the area have cleared.
    if (depot_front == trapped_tile) {
        GSLog.Info("[sweep_trains]     depot_front == trapped_tile — " +
                   "no room for signal hack, defer to next month.");
        return false;
    }

    local rail_built_extra = depot_info.extension_tiles;
    GSLog.Info("[sweep_trains]     building depot at (" +
               GSMap.GetTileX(depot_tile) + "," + GSMap.GetTileY(depot_tile) +
               ") front=(" + GSMap.GetTileX(depot_front) + "," +
               GSMap.GetTileY(depot_front) + ") extension_tiles=" +
               rail_built_extra.len());

    // Determine the railtype to build with. Use the existing railtype of
    // the trapped tile so depot + sacrificial can run on it.
    local railtype = GSRail.GetRailType(trapped_tile);
    if (railtype < 0) {
        // Fallback — first usable railtype.
        for (local c = 0; c < 64; c++) {
            GSRail.SetCurrentRailType(c);
            if (GSRail.GetCurrentRailType() == c) { railtype = c; break; }
        }
    } else {
        GSRail.SetCurrentRailType(railtype);
    }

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
        return false;
    }
    // Refund the depot build cost so the puppeted owner pays nothing.
    if (depot_cost > 0) {
        GSCompany.ChangeBankBalance(owner, depot_cost,
            GSCompany.EXPENSES_CONSTRUCTION, depot_tile);
        stats.refunded_total += depot_cost;
    }

    // Pick the cheapest buildable loco for this railtype.
    local loco_engine = this._SweepCheapestLoco(railtype);
    if (loco_engine == -1) {
        GSLog.Info("[sweep_trains]     no buildable loco for railtype " +
                   railtype);
        return false;
    }

    local sacrificial = -1;
    local loco_cost;
    {
        local cm = GSCompanyMode(owner);
        local acc = GSAccounting();
        sacrificial = GSVehicle.BuildVehicle(depot_tile, loco_engine);
        loco_cost = acc.GetCosts();
    }
    if (!GSVehicle.IsValidVehicle(sacrificial)) {
        GSLog.Info("[sweep_trains]     loco build REFUSED — err=" +
                   GSError.GetLastError() + " '" +
                   GSError.GetLastErrorString() + "' engine=" + loco_engine);
        return false;
    }
    if (loco_cost > 0) {
        GSCompany.ChangeBankBalance(owner, loco_cost,
            GSCompany.EXPENSES_CONSTRUCTION, depot_tile);
        stats.refunded_total += loco_cost;
    }

    // Attach a single wagon so the loco is a "real" train — spike
    // Phase 4 finding: solo locos sometimes refuse to depart.
    local wagon_engine = this._SweepCheapestWagon(railtype);
    if (wagon_engine != -1) {
        local sac_wagon;
        local wagon_cost;
        {
            local cm = GSCompanyMode(owner);
            local acc = GSAccounting();
            sac_wagon = GSVehicle.BuildVehicle(depot_tile, wagon_engine);
            wagon_cost = acc.GetCosts();
            if (GSVehicle.IsValidVehicle(sac_wagon)) {
                GSVehicle.MoveWagon(sac_wagon, 0, sacrificial, 0);
            }
        }
        if (wagon_cost > 0) {
            GSCompany.ChangeBankBalance(owner, wagon_cost,
                GSCompany.EXPENSES_CONSTRUCTION, depot_tile);
            stats.refunded_total += wagon_cost;
        }
    }

    // Wire an order so the loco has somewhere to go — target the
    // trapped train's tile via GoToTile semantics. Use AppendOrder
    // against a station if available, otherwise an arbitrary tile
    // order (GSOrder.AppendOrder requires a station/depot/waypoint).
    // Simpler: use SendVehicleToDepot toward a remote depot, but we
    // don't have one. Use a station found along the rail direction.
    // Simplest workable: order to the trapped_tile-side. We use the
    // trapped tile itself as a goto-station target by ordering toward
    // the nearest station tile; if none, just StartStopVehicle and
    // the loco will exit toward the open track end.
    {
        local cm = GSCompanyMode(owner);
        // Place a conditional skip target by AppendOrder on the
        // trapped tile if it's a station; else search outward briefly.
        local target_station_tile = this._SweepFindNearbyStationOnRail(
            trapped_tile, owner, 30);
        if (target_station_tile != -1) {
            GSOrder.AppendOrder(sacrificial, target_station_tile,
                                GSOrder.OF_NONE);
        }
    }

    // Step-4 hack: place the divider signal between depot_front and
    // trapped_tile. depot_front != trapped_tile guaranteed by the
    // pre-flight check above.
    local sig = this._SweepFindSignalTile(depot_front, trapped_tile);
    local signal_ok = false;
    local div_tile = -1, div_front = -1;
    if (sig != null) {
        div_tile  = sig.tile;
        div_front = sig.front;
        {
            local cm = GSCompanyMode(owner);
            signal_ok = GSRail.BuildSignal(div_tile, div_front,
                GSRail.SIGNALTYPE_NORMAL_TWOWAY);
        }
        if (!signal_ok) {
            GSLog.Info("[sweep_trains]     divider signal build failed at (" +
                       GSMap.GetTileX(div_tile) + "," +
                       GSMap.GetTileY(div_tile) + ") err=" +
                       GSError.GetLastError() + " '" +
                       GSError.GetLastErrorString() + "'");
        }
    } else {
        GSLog.Info("[sweep_trains]     no signal site between depot and " +
                   "trapped — skipping signal hack (may still crash via " +
                   "direct collision).");
    }

    // Start the sacrificial. Drain stale crash events first so we only
    // observe THIS crash.
    while (GSEventController.IsEventWaiting()) {
        GSEventController.GetNextEvent();
    }
    local start_ok;
    {
        local cm = GSCompanyMode(owner);
        start_ok = GSVehicle.StartStopVehicle(sacrificial);
    }
    if (!start_ok) {
        GSLog.Info("[sweep_trains]     StartStopVehicle failed for vid=" +
                   sacrificial + " err=" + GSError.GetLastError());
        return false;
    }

    // Phase B/C of the spike recipe: poll for the loco to physically
    // leave the depot, then remove the signal, then poll for the
    // crash event. The whole loop is bounded by a generous tick
    // budget; if no crash within budget, the train will either move
    // on its own next month (deferred) or the next sweep tries again.
    return this._SweepPollForCrash(sacrificial, vid, owner, stats,
                                    signal_ok, div_tile, div_front,
                                    depot_tile);
}


// Poll for: (a) sacrificial physically leaves depot, (b) remove
// signal, (c) ET_VEHICLE_CRASHED observed for either trapped or
// sacrificial. Returns true on crash observation; false on timeout.
function MainGS::_SweepPollForCrash(sacrificial, trapped_vid, owner, stats,
                                    signal_built, div_tile, div_front,
                                    depot_tile) {
    local crashed = false;
    local signal_removed = !signal_built;   // If no signal placed, skip removal.
    // Poll budget: 600 iterations × Sleep(10 ticks). Spike Phase 4
    // observed crashes within ~150 polls on the canonical fixture.
    // Trapped trains that don't crash this pass get a fresh attempt
    // next month (the §S2-5 retry-next-month convention).
    local max_iter = 600;
    local sleep_ticks = 10;
    for (local i = 0; i < max_iter && !crashed; i++) {
        while (GSEventController.IsEventWaiting()) {
            local e = GSEventController.GetNextEvent();
            if (e == null) break;
            if (e.GetEventType() == GSEvent.ET_VEHICLE_CRASHED) {
                local crash = GSEventVehicleCrashed.Convert(e);
                local cvid = crash.GetVehicleID();
                if (cvid == trapped_vid || cvid == sacrificial) {
                    crashed = true;
                }
            }
        }
        if (!signal_removed) {
            // Trigger: sacrificial has physically left its depot tile.
            local sac_tile = GSVehicle.GetLocation(sacrificial);
            if (sac_tile != depot_tile &&
                GSVehicle.IsValidVehicle(sacrificial) &&
                !GSVehicle.IsStoppedInDepot(sacrificial)) {
                local removed;
                {
                    local cm = GSCompanyMode(owner);
                    removed = GSRail.RemoveSignal(div_tile, div_front);
                }
                signal_removed = true;
                if (Config.verbose_logging) {
                    GSLog.Info("[sweep_trains]     RemoveSignal -> " +
                               removed + " (sac left depot)");
                }
            }
        }
        if (!crashed) GSController.Sleep(sleep_ticks);
    }
    if (crashed) {
        stats.trains_crashed += 1;
        GSLog.Info("[sweep_trains]     CRASH OBSERVED vid=" + trapped_vid +
                   " / sacrificial=" + sacrificial);
    } else {
        GSLog.Info("[sweep_trains]     no crash observed within " +
                   max_iter + " polls for vid=" + trapped_vid);
    }
    return crashed;
}


// --- helpers -------------------------------------------------------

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
    foreach (dt in dirs) {
        local cur = trapped_tile;   // last confirmed track tile
        local guard = 0;
        while (guard++ < 60) {
            local nxt = cur + dt;
            if (!GSMap.IsValidTile(nxt)) break;

            // Bridge / tunnel span: jump across to the far head and keep
            // walking the same axis.
            if (GSBridge.IsBridgeTile(nxt)) {
                local far = GSBridge.GetOtherBridgeEnd(nxt);
                // far end is several tiles along dt; advance cur to it.
                cur = far;
                continue;
            }
            if (GSTunnel.IsTunnelTile(nxt)) {
                local far = GSTunnel.GetOtherTunnelEnd(nxt);
                cur = far;
                continue;
            }

            // Through-rail (plain / station / waypoint): keep walking.
            if (this._SweepIsThroughRail(nxt)) {
                cur = nxt;
                continue;
            }

            // A rail depot caps the line — can't pass, can't depot here.
            if (GSRail.IsRailDepotTile(nxt)) break;

            // First non-rail tile: candidate depot site if clear + flat
            // and there is at least one track tile (cur) between it and
            // the trapped train.
            if (cur != trapped_tile &&
                GSTile.IsBuildable(nxt) &&
                GSTile.GetSlope(nxt) == GSTile.SLOPE_FLAT) {
                return {
                    depot_tile = nxt,
                    depot_front = cur,
                    extension_tiles = [],
                    axis_dt = dt,
                };
            }
            break;   // blocked (water, building, or track ends at train)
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
        // Walk to the existing track end along this axis (through
        // plain rail, stations, bridge/tunnel spans).
        local end = trapped_tile;
        local guard = 0;
        while (guard++ < 60) {
            local nxt = end + dt;
            if (!GSMap.IsValidTile(nxt)) { end = -1; break; }
            if (GSBridge.IsBridgeTile(nxt)) { end = GSBridge.GetOtherBridgeEnd(nxt); continue; }
            if (GSTunnel.IsTunnelTile(nxt)) { end = GSTunnel.GetOtherTunnelEnd(nxt); continue; }
            if (this._SweepIsThroughRail(nxt)) { end = nxt; continue; }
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
                if (!GSTile.IsBuildable(cand) ||
                    GSTile.GetSlope(cand) != GSTile.SLOPE_FLAT) break;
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

            // Now `cand` is rail. If `beyond` is clear flat, depot goes
            // there fronting cand — colinear, with cand (plain rail) as
            // the signal-able divider between depot and train.
            if (!GSRail.IsRailTile(beyond) &&
                GSTile.IsBuildable(beyond) &&
                GSTile.GetSlope(beyond) == GSTile.SLOPE_FLAT) {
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

// Cheapest buildable loco for a railtype. Iterate the engine list and
// pick the min-cost non-wagon engine that can run on the railtype.
function MainGS::_SweepCheapestLoco(railtype) {
    local best = -1;
    local best_cost = -1;
    foreach (e, _ in GSEngineList(GSVehicle.VT_RAIL)) {
        if (!GSEngine.IsBuildable(e)) continue;
        if (GSEngine.IsWagon(e)) continue;
        if (!GSEngine.HasPowerOnRail(e, railtype)) continue;
        local c = GSEngine.GetPrice(e);
        if (best == -1 || c < best_cost) {
            best = e;
            best_cost = c;
        }
    }
    return best;
}

// Cheapest buildable wagon for a railtype.
function MainGS::_SweepCheapestWagon(railtype) {
    local best = -1;
    local best_cost = -1;
    foreach (e, _ in GSEngineList(GSVehicle.VT_RAIL)) {
        if (!GSEngine.IsBuildable(e)) continue;
        if (!GSEngine.IsWagon(e)) continue;
        if (!GSEngine.CanRunOnRail(e, railtype)) continue;
        local c = GSEngine.GetPrice(e);
        if (best == -1 || c < best_cost) {
            best = e;
            best_cost = c;
        }
    }
    return best;
}

// Find a station of the right railtype within `range` Chebyshev tiles
// of `tile`. Returns a tile index suitable as a station-order target,
// or -1 if none. Used to give the sacrificial loco SOMETHING to head
// toward — without an order it might stay in its depot.
function MainGS::_SweepFindNearbyStationOnRail(tile, owner, range) {
    local tx = GSMap.GetTileX(tile), ty = GSMap.GetTileY(tile);
    for (local r = 1; r <= range; r++) {
        for (local dx = -r; dx <= r; dx++) {
            for (local dy = -r; dy <= r; dy++) {
                local adx = (dx < 0) ? -dx : dx;
                local ady = (dy < 0) ? -dy : dy;
                if (adx != r && ady != r) continue;
                local nx = tx + dx, ny = ty + dy;
                if (nx < 1 || ny < 1) continue;
                local t = GSMap.GetTileIndex(nx, ny);
                if (!GSMap.IsValidTile(t)) continue;
                if (!GSTile.IsStationTile(t)) continue;
                if (!GSRail.IsRailStationTile(t)) continue;
                return t;
            }
        }
    }
    return -1;
}

// Find a rail tile between `from` and `to` that we can place a signal
// on (using `from`-or-adjacent as the tile, with the next step toward
// `to` as the front tile). Returns { tile, front } or null.
function MainGS::_SweepFindSignalTile(from, to) {
    local mx = GSMap.GetMapSizeX();
    local fx = GSMap.GetTileX(from), fy = GSMap.GetTileY(from);
    local tx = GSMap.GetTileX(to),   ty = GSMap.GetTileY(to);
    local dt;
    if (fy == ty) {
        // Horizontal — east or west.
        dt = (tx > fx) ? 1 : -1;
    } else if (fx == tx) {
        // Vertical — south or north.
        dt = (ty > fy) ? mx : -mx;
    } else {
        // Not on the same row/col — fall back to no signal site.
        return null;
    }
    // Walk from `from` toward `to`, looking for the first rail tile
    // that has a valid `next` rail tile in the same direction.
    local cur = from;
    for (local i = 0; i < 50; i++) {
        local next = cur + dt;
        if (!GSMap.IsValidTile(next)) return null;
        if (cur == to) return null;
        // Signal tile must be PLAIN rail — stations / waypoints / depots
        // report IsRailTile=true but reject BuildSignal (err=2
        // ERR_PRECONDITION_FAILED). `next` only needs to be rail-ish so
        // the signal has a facing direction.
        local plain = GSRail.IsRailTile(cur) &&
                      !GSTile.IsStationTile(cur) &&
                      !GSRail.IsRailWaypointTile(cur) &&
                      !GSRail.IsRailDepotTile(cur);
        if (plain && GSRail.IsRailTile(next)) {
            return { tile = cur, front = next };
        }
        cur = next;
        if (cur == to) return null;
    }
    return null;
}
