/*
 * testharness.nut — Stage 2.0B per-domain module.
 *
 * Stage 2.0 dev/playtest autopilot: human-side rail rig, training-dummy AI builder, top-up shim. Symbols are inert unless Config flag is set.
 *
 * Pure refactor: every method below was lifted verbatim from
 * mod/gs/main.nut. See design/stage2.0b_tasks.md.
 */


// Stage 2.0 manual-test — daily idempotent check that spawns the
// dummy Outpost + builds the rail rig once all prerequisites line up.
// Cheap to call every tick; bails immediately when:
//   - Config.training_dummy_enabled is false, or
//   - the rig is already built, or
//   - the cargoes / Outpost type / dummy AI company aren't yet
//     resolved (then retries next tick).
//
// Runs from Tick() rather than RunPostGenSetup because the dummy AI's
// company is registered after RunPostGenSetup finishes — the daily
// retry naturally waits for the AI start.

function MainGS::MaybeBuildTrainingDummy() {
    if (!Config.training_dummy_enabled) return;
    if (this.training_dummy_rig_built) return;
    if (this.outpost_type == -1)  return;
    if (this.defense_cargo == -1) return;
    // No AI loaded yet (or user didn't load one) — keep waiting.
    if (this.training_dummy_company == -1) return;

    // BuildTrainingDummyRig spawns the Outpost itself AFTER stations
    // exist (the catchment registration on Outpost-build relies on
    // the stations already being there). Tests still call
    // SpawnTrainingDummy directly to set up state without a real rig.
    local ok = this.BuildTrainingDummyRig(this.training_dummy_company);

    // Stage 2.2B (2026-06-15 playtest fix) — single-attempt policy.
    // Previously the flag was only set on success, so a failed
    // build (e.g. depot too short for chosen loco, station refused)
    // retried every Tick — same inputs → same failure mode → log
    // spam + half-built junk left on the map. New rule: one attempt
    // per game, pass OR fail. Operator starts a new test if the
    // attempt failed.
    if (!ok) {
        GSLog.Warning("[dummy] Rig build failed — marking " +
                      "training_dummy_rig_built = true to suppress " +
                      "retries. Operator: start a new test.");
    }
    this.training_dummy_rig_built = true;
}

// Stage 2.0 manual-test — find a flat 14x7 region near map center
// suitable for the s1.7-style rail rig the dummy's full setup needs.
// Returns the NW tile of the region, or GSMap.TILE_INVALID if no
// flat slot exists within Config.training_dummy_search_radius
// Chebyshev tiles of center.
function MainGS::FindRigBaseNearCenter() {
    local cx = GSMap.GetMapSizeX() / 2;
    local cy = GSMap.GetMapSizeY() / 2;
    local max_r = Config.training_dummy_search_radius;
    // Region: 18 wide × 7 tall to fit the Stage 2.0 dummy rig layout
    // (PLEN=5 source + PLEN=5 dest stations + depot + 5-tile track
    // gap + a buffer column). The 3×3 Outpost footprint sits in the
    // lower-right of the region, source [TEST] All Supplies in the
    // lower-left.
    local W = 18, H = 7;
    for (local r = 0; r <= max_r; r++) {
        for (local dx = -r; dx <= r; dx++) {
            for (local dy = -r; dy <= r; dy++) {
                local adx = (dx < 0) ? -dx : dx;
                local ady = (dy < 0) ? -dy : dy;
                if (r > 0 && adx != r && ady != r) continue;
                local ox = cx + dx, oy = cy + dy;
                if (ox < 1 || oy < 1) continue;
                if (ox + W >= GSMap.GetMapSizeX()) continue;
                if (oy + H >= GSMap.GetMapSizeY()) continue;
                local flat = true;
                for (local x = 0; x < W && flat; x++) {
                    for (local y = 0; y < H && flat; y++) {
                        local t = GSMap.GetTileIndex(ox + x, oy + y);
                        if (!GSMap.IsValidTile(t))          { flat = false; break; }
                        if (!GSTile.IsBuildable(t))         { flat = false; break; }
                        if (GSTile.GetSlope(t) != GSTile.SLOPE_FLAT) { flat = false; break; }
                    }
                }
                if (flat) return GSMap.GetTileIndex(ox, oy);
            }
        }
    }
    return GSMap.TILE_INVALID;
}

// Stage 2.0 manual-test — spawn the dummy's Outpost (deity scope) +
// a [TEST] All Supplies (deity scope) at the s1.7 rig layout
// positions: source at (bx+2, R+2), Outpost at (bx+10, R+2), with R
// = the rail row inside a flat 14x7 region near map center.
//
// Records:
//   training_dummy_iid           = Outpost id
//   outpost_owner[training_dummy_iid] = training_dummy_company
//     (or Config.training_dummy_owner fallback if no AI present)
//
// Idempotent via training_dummy_iid != -1. Skipped if cargoes /
// types aren't yet resolved (caller retries next month).
//
// Returns true on success, false otherwise. The caller (the build-
// rig wrapper) only proceeds to the rail rig if this returns true.
function MainGS::SpawnTrainingDummy() {
    if (this.training_dummy_iid != -1) return true;
    if (this.outpost_type == -1) return false;
    if (this.defense_cargo == -1) return false;

    local rig_base = this.FindRigBaseNearCenter();
    if (rig_base == GSMap.TILE_INVALID) {
        GSLog.Warning("[dummy] No flat 18x7 region within " +
                      Config.training_dummy_search_radius +
                      " tiles of map center — dummy NOT spawned.");
        return false;
    }
    local bx = GSMap.GetTileX(rig_base);
    local by = GSMap.GetTileY(rig_base);
    // Layout (R = by + 2 = rail row):
    //   depot at (bx,   R), front (bx+1, R)
    //   source station: 5 tiles, (bx+2..bx+6, R)
    //   track gap:      (bx+7..bx+11, R)
    //   dest station:   5 tiles, (bx+12..bx+16, R)
    //   source industry [TEST] All Supplies at (bx+2, R+2)
    //   Outpost (3x3) NW at (bx+12, R+2) — within dest station catchment
    local outpost_tile = GSMap.GetTileIndex(bx + 12, by + 4);   // R+2

    // Build Outpost in deity scope (industries can be built without
    // a company under GSCompanyMode).
    if (!GSIndustryType.BuildIndustry(this.outpost_type, outpost_tile)) {
        GSLog.Warning("[dummy] BuildIndustry refused for Outpost at (" +
                      (bx+10) + "," + (by+4) + ") — dummy NOT spawned.");
        return false;
    }
    // Resolve the new industry id (highest-id Outpost wins as the most
    // recent build).
    local best_iid = -1;
    foreach (i, _ in GSIndustryList()) {
        if (GSIndustry.GetIndustryType(i) != this.outpost_type) continue;
        if (i > best_iid) best_iid = i;
    }
    if (best_iid == -1) {
        GSLog.Warning("[dummy] Built Outpost but cannot resolve its id.");
        return false;
    }
    this.training_dummy_iid = best_iid;
    // Tag with the real dummy company id if we have it, else fall back
    // to the sentinel. The pulse pipeline cares only about owner !=
    // attacker, so either works for combat purposes — but the real id
    // also routes the cargo-monitor query correctly so the dummy can
    // fire BACK at the player when its train delivers MATE.
    local tag = (this.training_dummy_company != -1)
                    ? this.training_dummy_company
                    : Config.training_dummy_owner;
    this.outpost_owner[best_iid] <- tag;
    this.EnsureNoClosure(best_iid);
    // §S2-3a — the dummy starts at 0 MATE in its engine stockpile.
    // It becomes targetable only once its companion train (built by
    // BuildTrainingDummyRig under GSCompanyMode(dummy)) starts
    // physically delivering MATE from the supply source. Until then
    // its radius is 0 and FindNearestEligibleEnemy skips it. This
    // is intentional: the manual playtest sees the dummy come on
    // line organically once its rig settles, mirroring how a
    // player's own Outpost would behave.
    GSLog.Info("[dummy] Training-dummy Outpost #" + best_iid +
               " spawned at tile " + outpost_tile + " (base=" + rig_base +
               "), owner=" + tag + " (engine MATE stockpile = 0 " +
               "until rig delivery).");
    return true;
}

// Stage 2.0 manual-test — build a real rail rig (depot + 2 stations
// + connecting track + loco + MATE-refitted wagon) owned by the
// dummy company, supplying MATE from [TEST] All Supplies into the
// dummy's Outpost. Ports the s1.7_barracks_consumption layout
// directly into the GS so manual playtests see a physical supply
// train.
//
// Pre-conditions:
//   - SpawnTrainingDummy has run successfully (training_dummy_iid != -1).
//   - training_dummy_company != -1 (the AI is loaded).
//   - GRF [TEST] All Supplies type resolves.
//
// Idempotent via training_dummy_rig_built.
//
// Returns true on success, false on any step failing (in which case
// the caller retries next month; building is best-effort and any
// partial progress stays on the map).
function MainGS::BuildTrainingDummyRig(dummy_company) {
    if (this.training_dummy_rig_built) return true;
    if (this.defense_cargo == -1) return false;
    if (this.outpost_type == -1) return false;

    // Re-find the rig base (deterministic; same result as the spawn
    // call's earlier search).
    local rig_base = this.FindRigBaseNearCenter();
    if (rig_base == GSMap.TILE_INVALID) return false;
    local bx = GSMap.GetTileX(rig_base);
    local by = GSMap.GetTileY(rig_base);
    local R = by + 2, PLEN = 5;

    // Stage 2.0 layout (PLEN=5, 18x7 region):
    //
    //   depot at (bx,    R) facing (bx+1, R)
    //   source station   (bx+2..bx+6, R), 5 tiles
    //   track gap        (bx+7..bx+11, R), 5 tiles
    //   dest station     (bx+12..bx+16, R), 5 tiles
    //   source industry  [TEST] All Supplies at (bx+2, R+2)
    //   Outpost          NW corner (bx+12, R+2), 3x3 footprint
    //
    // Build ORDER (critical for catchment): stations FIRST under the
    // dummy company, THEN the industries (deity). When an industry
    // is built it scans existing stations within its tile catchment
    // and registers itself with each; building industries before
    // stations would miss this registration on some engine paths,
    // breaking delivery. Verified empirically with this rig.
    local src_type = this.FindIndustryTypeByName("[TEST] All Supplies");
    if (src_type == -1) {
        GSLog.Warning("[dummy] [TEST] All Supplies type not resolved — " +
                      "rail rig NOT built. (Did you load the warworks GRF?)");
        return false;
    }
    local srcT   = GSMap.GetTileIndex(bx +  2, R + 2);
    local stSrc  = GSMap.GetTileIndex(bx +  2, R);
    local stA    = GSMap.GetTileIndex(bx + 12, R);
    local depotT = GSMap.GetTileIndex(bx +  0, R);
    local depotF = GSMap.GetTileIndex(bx +  1, R);

    // --- Phase 1: stations (company-owned) ----------------------------
    // Stations BEFORE industries: when an industry is built it scans
    // existing nearby stations and registers itself with each as an
    // accepting/producing endpoint. Building industries BEFORE the
    // stations existed misses this registration on the warworks
    // Outpost industry (empirically: train picks up at source but
    // delivers 0 to Outpost when industry-then-station order is used).
    local sS = false, sA = false, dep = false;
    local track = true;
    local veh_ok = false, wagons_built = 0;
    local loco = -1, mwagon = -1;
    {
        local cm = GSCompanyMode(dummy_company);
        local rt = this._WorkingRailType();

        // Stage 2.2B (2026-06-15 playtest fix) — pick the FIRST stock
        // loco + wagon. GSEngineList enumeration order is engine_id
        // ascending; vanilla baseset engines are registered first
        // (lowest ids) and modded engines (artillery_train etc.) get
        // higher ids. Collect candidates into sorted lists, pick the
        // lowest-id buildable engine that satisfies rail + cargo
        // constraints. Previous foreach over the unsorted list could
        // latch onto a modded loco (e.g. the artillery_train Gustav)
        // whose length overflowed the depot, killing the rig.
        local locos  = [];
        local wagons = [];
        foreach (e, _ in GSEngineList(GSVehicle.VT_RAIL)) {
            if (!GSEngine.IsBuildable(e)) continue;
            if (GSEngine.IsWagon(e)) wagons.append(e);
            else                     locos.append(e);
        }
        // Insertion sort ascending (engine_id is an integer).
        for (local i = 1; i < locos.len(); i++) {
            local j = i;
            while (j > 0 && locos[j - 1] > locos[j]) {
                local tmp = locos[j - 1]; locos[j - 1] = locos[j]; locos[j] = tmp;
                j--;
            }
        }
        for (local i = 1; i < wagons.len(); i++) {
            local j = i;
            while (j > 0 && wagons[j - 1] > wagons[j]) {
                local tmp = wagons[j - 1]; wagons[j - 1] = wagons[j]; wagons[j] = tmp;
                j--;
            }
        }
        foreach (e in locos) {
            if (GSEngine.HasPowerOnRail(e, rt)) { loco = e; break; }
        }
        foreach (e in wagons) {
            if (GSEngine.CanRefitCargo(e, this.defense_cargo)
                && GSEngine.CanRunOnRail(e, rt)) { mwagon = e; break; }
        }
        GSLog.Info("[dummy] Engine pick — scanned " + locos.len() +
                   " loco(s), " + wagons.len() + " wagon(s); chose " +
                   "loco=" + loco + " mwagon=" + mwagon +
                   " (first stock buildable, ascending engine_id).");
        local NE = GSRail.RAILTRACK_NE_SW;
        sS = GSRail.BuildRailStation(stSrc, NE, 1, PLEN, GSStation.STATION_NEW);
        sA = GSRail.BuildRailStation(stA,   NE, 1, PLEN, GSStation.STATION_NEW);
        for (local x = bx + 1; x <= bx + 11; x++) {
            if (x >= bx + 2 && x <= bx + 6) continue;   // source station
            if (!GSRail.BuildRailTrack(GSMap.GetTileIndex(x, R), NE)) track = false;
        }
        dep = GSRail.BuildRailDepot(depotT, depotF);
    }   /* drop CompanyMode before industry build (deity scope). */

    // --- Phase 2: industries (deity scope, AFTER stations) -----------
    local src_ok = GSIndustryType.BuildIndustry(src_type, srcT);
    if (!src_ok) {
        GSLog.Warning("[dummy] BuildIndustry refused for [TEST] All " +
                      "Supplies at " + srcT + ".");
    }
    // Outpost — built AFTER the destination station so the catchment
    // registration latches the station immediately. Tag the new
    // industry id as the training dummy.
    local outpost_tile = GSMap.GetTileIndex(bx + 12, by + 4);
    local outpost_ok = GSIndustryType.BuildIndustry(this.outpost_type, outpost_tile);
    if (!outpost_ok) {
        GSLog.Warning("[dummy] BuildIndustry refused for Outpost at " +
                      outpost_tile + ".");
    } else if (this.training_dummy_iid == -1) {
        // Resolve the freshly-built Outpost (highest id wins).
        local best_iid = -1;
        foreach (i, _ in GSIndustryList()) {
            if (GSIndustry.GetIndustryType(i) != this.outpost_type) continue;
            if (i > best_iid) best_iid = i;
        }
        if (best_iid != -1) {
            this.training_dummy_iid = best_iid;
            local tag = (this.training_dummy_company != -1)
                            ? this.training_dummy_company
                            : Config.training_dummy_owner;
            this.outpost_owner[best_iid] <- tag;
            this.EnsureNoClosure(best_iid);
            GSLog.Info("[dummy] Outpost #" + best_iid + " spawned at " +
                       outpost_tile + " AFTER stations (catchment-clean)," +
                       " owner=" + tag + ".");
        }
    }

    // --- Phase 3: train (company-owned) ------------------------------
    {
        local cm = GSCompanyMode(dummy_company);
        if (loco != -1 && mwagon != -1 && dep && sS && sA && track && src_ok) {
            local lv = GSVehicle.BuildVehicle(depotT, loco);
            if (GSVehicle.IsValidVehicle(lv)) {
                local target_wagons = Config.training_dummy_wagons;
                for (local i = 0; i < target_wagons; i++) {
                    GSController.Sleep(1);
                    local w = GSVehicle.BuildVehicleWithRefit(depotT, mwagon, this.defense_cargo);
                    if (!GSVehicle.IsValidVehicle(w)) {
                        GSLog.Warning("[dummy] Wagon #" + (i + 1) +
                                      "/" + target_wagons +
                                      " BuildVehicleWithRefit refused — " +
                                      GSError.GetLastErrorString());
                        break;
                    }
                    if (!GSVehicle.MoveWagon(w, 0, lv, 0)) {
                        GSLog.Warning("[dummy] MoveWagon for wagon #" +
                                      (i + 1) + " refused — " +
                                      GSError.GetLastErrorString());
                        break;
                    }
                    wagons_built++;
                }
                if (wagons_built > 0) {
                    GSOrder.AppendOrder(lv, stSrc, GSOrder.OF_FULL_LOAD);
                    GSOrder.AppendOrder(lv, stA,   GSOrder.OF_UNLOAD | GSOrder.OF_NO_LOAD);
                    veh_ok = GSVehicle.StartStopVehicle(lv);
                }
            }
        }
        GSLog.Info("[dummy] Rig builder: sS=" + sS + " sA=" + sA +
                   " track=" + track + " depot=" + dep + " loco=" + loco +
                   " mwagon=" + mwagon + " wagons_built=" + wagons_built +
                   " src_ok=" + src_ok + " outpost_ok=" + outpost_ok +
                   " veh_ok=" + veh_ok + " (PLEN=" + PLEN +
                   ", target " + Config.training_dummy_wagons +
                   " wagons, OF_FULL_LOAD)");
    }
    local rig_ok = sS && sA && track && dep && veh_ok && src_ok && outpost_ok;
    if (rig_ok) {
        this.training_dummy_rig_built = true;
        GSLog.Info("[dummy] Rail rig built under company " + dummy_company +
                   " — MATE train shuttling [TEST] All Supplies -> " +
                   "Outpost #" + this.training_dummy_iid + ".");
    } else {
        GSLog.Warning("[dummy] Rail rig partial / failed — will retry next " +
                      "month. Already-placed track + buildings remain on the map.");
    }
    return rig_ok;
}
function MainGS::TopUpTrainingDummy() {}
