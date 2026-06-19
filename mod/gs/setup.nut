/*
 * setup.nut — Stage 2.0B per-domain module.
 *
 * Stage 1.5 / 1.6 post-gen starter setup, corner-resource coverage, breakdown disable.
 *
 * Pure refactor: every method below was lifted verbatim from
 * mod/gs/main.nut. See design/stage2.0b_tasks.md.
 */


// Turn off vehicle breakdowns (playtest feel — supply lines shouldn't
// stall on random breakdowns).
function MainGS::DisableBreakdowns() {
    local key = "difficulty.vehicle_breakdowns";
    if (!GSGameSettings.IsValid(key)) {
        GSLog.Warning("[setup] Game setting '" + key + "' not recognised.");
        return;
    }
    if (GSGameSettings.GetValue(key) == 0) {
        GSLog.Info("[setup] vehicle_breakdowns already 0 (none).");
        return;
    }
    if (GSGameSettings.SetValue(key, 0)) {
        GSLog.Info("[setup] vehicle_breakdowns forced to 0 (none).");
    } else {
        GSLog.Warning("[setup] Could not disable vehicle_breakdowns.");
    }
}

// Ensure every Munitions Works raw input has a producer within the
// resource_radius square of `anchor`; fund the missing ones by scanning
// outward from the anchor (deterministic + reliable).
//
// Stage 1.9 / backlog #80 — placement is now fully seed-deterministic.
// The earlier 4-attempt loop used GSBase.RandRange to scatter retry
// anchors which made the per-corner industry layout vary run-to-run on
// the same map seed. Replaced with a fixed sequence of cardinal-shift
// retries (anchor → +X, -X, +Y, -Y) plus a final widen-radius pass.
// Same seed → same layout, across 5+ verified seeds.
//
// Returns the number of the six raws covered.
function MainGS::EnsureResourceCoverage(anchor) {
    local radius = Config.resource_radius;
    // Deterministic retry sequence. Each entry is a (dx, dy) offset in
    // tiles applied to the anchor before scanning. Attempt 1 is the
    // original anchor (covers the corner square outward from the corner).
    // Attempts 2-5 shift the search anchor by ±radius along each cardinal
    // axis so the radius-bounded BuildIndustryNear scan reaches into the
    // neighbouring squares — total reachable area ≈ 3 × radius square
    // centred on the original anchor.
    local retry_offsets = [
        [ 0,        0       ],
        [ radius,   0       ],
        [-radius,   0       ],
        [ 0,        radius  ],
        [ 0,       -radius  ],
    ];
    local final_widen = 2 * radius;     // last-ditch single attempt with double radius

    local covered = 0;
    foreach (label in Config.munitions_raw_labels) {
        local cid = this.CargoIdByLabel(label);
        if (cid == -1) {
            GSLog.Warning("[postgen]   " + label + ": cargo not active");
            continue;
        }
        if (this.HasProducerNear(cid, anchor, radius)) {
            covered++;
            GSLog.Info("[postgen]   " + label + ": already covered");
            continue;
        }
        local type_id = this.FindIndustryTypeProducing(cid);
        if (type_id == -1) {
            GSLog.Warning("[postgen]   " + label + ": no buildable producer type");
            continue;
        }
        GSLog.Info("[postgen]   " + label + ": placing type " + type_id +
                   " (" + GSIndustryType.GetName(type_id) + ")");
        local tile = GSMap.TILE_INVALID;
        local total_attempts = retry_offsets.len() + 1;
        // Pass 1: fixed cardinal-shift sequence at the configured radius.
        for (local n = 0; n < retry_offsets.len() && tile == GSMap.TILE_INVALID; n++) {
            local off = retry_offsets[n];
            local shifted = GSMap.GetTileIndex(
                GSMap.GetTileX(anchor) + off[0],
                GSMap.GetTileY(anchor) + off[1]);
            // GetTileIndex returns INVALID on out-of-bounds; NearestLand
            // also tolerates INVALID by returning the input (then the scan
            // just fails for this attempt and we move on).
            local target = GSMap.IsValidTile(shifted)
                         ? this.NearestLand(shifted, 8)
                         : anchor;
            tile = this.BuildIndustryNear(type_id, target, radius);
            GSLog.Info("[postgen]     attempt " + (n + 1) + "/" + total_attempts +
                       " @ " + target + " (dx=" + off[0] + ",dy=" + off[1] + ") -> " +
                       (tile != GSMap.TILE_INVALID ? ("placed " + tile) : "fail"));
        }
        // Pass 2: last-ditch widen — same anchor, doubled radius.
        if (tile == GSMap.TILE_INVALID) {
            tile = this.BuildIndustryNear(type_id, anchor, final_widen);
            GSLog.Info("[postgen]     attempt " + total_attempts + "/" + total_attempts +
                       " @ " + anchor + " (widen radius=" + final_widen + ") -> " +
                       (tile != GSMap.TILE_INVALID ? ("placed " + tile) : "fail"));
        }
        if (tile != GSMap.TILE_INVALID) {
            covered++;
        } else {
            GSLog.Warning("[postgen]   " + label + ": gave up after " +
                          total_attempts + " deterministic attempts");
        }
    }
    return covered;
}

// Stage 2.2B (backlog #121, ported from V1.12, 2026-06-16) — at
// game start, scan the four corner zones (each 2 * resource_radius
// half-side around each CornerAnchor) and raise every water tile.
// Wrapped in GSCompanyMode(human_company) because GSTile.RaiseTile
// EnforceCompanyModeValid(false). Bumps construction.terraform_-
// frame_burst + terraform_per_64k_frames to 65535 for the pass and
// restores after. Brackets with a balance snapshot + £1bn pre-credit
// + restore so the company's wallet ends at the snapshot value.
// Driven directly from Tick (its own map_dried guard) so old saves
// with postgen_done=true still terraform on first reload.
// Configurable via Config.dry_map_terraform (default true), persisted
// via map_dried.
function MainGS::DryTheMap() {
    if (this.map_dried) return;
    if (!Config.dry_map_terraform) {
        this.map_dried = true;
        return;
    }
    if (this.human_company == -1) {
        GSLog.Info("[dry-map] Deferred — no human company adopted yet.");
        return;
    }

    local sx = GSMap.GetMapSizeX();
    local sy = GSMap.GetMapSizeY();
    // SLOPE_W=1 SLOPE_S=2 SLOPE_E=4 SLOPE_N=8 → all corners = 15.
    local SLOPE_ALL = 15;
    // Stage 2.2B (2026-06-16 playtest fix) — bumped from 8 to 32.
    // Deep lake centres need many passes (each pass raises one
    // corner-step; a 6-tile-deep basin needs ≥6 iterations to lift
    // the centre above sea, plus extra rounds to follow up on
    // engine-refused adjacent-slope cases). Convergence break still
    // exits early when a pass raises nothing.
    local MAX_PASSES = 32;

    // Stage 2.2B (V1.13 §3 port, 2026-06-18) — re-anchored to the
    // literal map corners (NW / NE / SW / SE) instead of
    // CornerAnchors() ± radius. Each box is `Config.dry_map_side`
    // tiles per axis, clipped to the playable rim [1, size-2]
    // (row/col 0 and size-1 are MP_VOID, GetTileIndex there returns
    // an invalid tile). Defaults to a 5×5 patch per corner so
    // coastlines + shipping lanes in the middle of the map stay
    // untouched. V1.12's 81×81 reach was over-aggressive — see
    // V1.13 bug notes §3.
    local side = Config.dry_map_side;
    if (side < 1) side = 1;
    local nx0 = 1;             local nx1 = side;
    local ex1 = sx - 2;        local ex0 = sx - 1 - side;
    local ny0 = 1;             local ny1 = side;
    local ey1 = sy - 2;        local ey0 = sy - 1 - side;
    if (nx1 > sx - 2) nx1 = sx - 2;
    if (ex0 < 1)      ex0 = 1;
    if (ny1 > sy - 2) ny1 = sy - 2;
    if (ey0 < 1)      ey0 = 1;
    local boxes = [
        { x0 = nx0, y0 = ny0, x1 = nx1, y1 = ny1 },   // NW
        { x0 = ex0, y0 = ny0, x1 = ex1, y1 = ny1 },   // NE
        { x0 = nx0, y0 = ey0, x1 = nx1, y1 = ey1 },   // SW
        { x0 = ex0, y0 = ey0, x1 = ex1, y1 = ey1 },   // SE
    ];

    GSLog.Info("");
    GSLog.Info("[dry-map] Starting corner-zone terraform pass (no water).");
    GSLog.Info("          Map " + sx + " x " + sy +
               ", per-corner side " + side +
               " (Config.dry_map_side), max " + MAX_PASSES + " passes.");
    foreach (i, b in boxes) {
        GSLog.Info("[dry-map]   Box " + (i + 1) + "/4: (" +
                   b.x0 + "," + b.y0 + ") .. (" + b.x1 + "," + b.y1 +
                   ")  = " + ((b.x1 - b.x0 + 1) * (b.y1 - b.y0 + 1)) +
                   " tile(s).");
    }

    local cid       = this.human_company;
    local bal_before = GSCompany.GetBankBalance(cid);
    // Stage 2.2B (backlog #134, 2026-06-17) — central config value.
    local credit    = Config.dry_map_credit_buffer;
    GSCompany.ChangeBankBalance(cid, credit,
        GSCompany.EXPENSES_OTHER, GSMap.TILE_INVALID);
    GSLog.Info("[dry-map] Snapshot balance " + bal_before +
               "; pre-credited " + credit + " for terraform headroom.");

    // Bypass the per-company terraform rate limit for the pass.
    local saved_burst = GSGameSettings.GetValue("construction.terraform_frame_burst");
    local saved_regen = GSGameSettings.GetValue("construction.terraform_per_64k_frames");
    local MAX_BURST   = 65535;
    local MAX_REGEN   = 65535;
    GSGameSettings.SetValue("construction.terraform_frame_burst",    MAX_BURST);
    GSGameSettings.SetValue("construction.terraform_per_64k_frames", MAX_REGEN);
    GSLog.Info("[dry-map] Bumped terraform_frame_burst " + saved_burst +
               " -> " + MAX_BURST + ", terraform_per_64k_frames " +
               saved_regen + " -> " + MAX_REGEN + " for the pass.");

    local total_raised = 0;
    local total_refused = 0;
    local pass_num = 0;
    local pass_error = null;

    // Stage 2.2B (2026-06-18 playtest hotfix) — wrap the inner pass
    // in try/catch so ANY exception (Squirrel index miss, engine
    // refusal, etc.) still falls through to the rate-limit + balance
    // restore phase below. Without this guard a thrown error left
    // the 1bn pre-credit in the player's account and the engine's
    // terraform rate-limit at 65535 (extremely lax).
    try {
        local cm = GSCompanyMode(cid);

        // Switch from IsWaterTile to per-corner height inspection.
        // IsWaterTile misses tiles whose `tile` is technically land
        // but with one or more corners at sea level (half-submerged
        // coast tiles) — the user's contract is "no min_height <= 0"
        // anywhere. For each tile: check all 4 corners; for any
        // corner at 0 build the slope mask + RaiseTile to lift only
        // the offending corners. Iterate until no corner needs
        // raising.
        local SLOPE_N = 8;
        local SLOPE_E = 4;
        local SLOPE_S = 2;
        local SLOPE_W = 1;

        while (pass_num < MAX_PASSES) {
            pass_num++;
            local raised_this_pass  = 0;
            local refused_this_pass = 0;
            local low_corners       = 0;
            foreach (b in boxes) {
                for (local x = b.x0; x <= b.x1; x++) {
                    for (local y = b.y0; y <= b.y1; y++) {
                        if (GSController.GetOpsTillSuspend() < 2000) {
                            GSController.Sleep(1);
                        }
                        local t = GSMap.GetTileIndex(x, y);
                        if (!GSMap.IsValidTile(t)) continue;
                        local mask = 0;
                        if (GSTile.GetCornerHeight(t, GSTile.CORNER_N) <= 0) {
                            mask = mask | SLOPE_N; low_corners++;
                        }
                        if (GSTile.GetCornerHeight(t, GSTile.CORNER_E) <= 0) {
                            mask = mask | SLOPE_E; low_corners++;
                        }
                        if (GSTile.GetCornerHeight(t, GSTile.CORNER_S) <= 0) {
                            mask = mask | SLOPE_S; low_corners++;
                        }
                        if (GSTile.GetCornerHeight(t, GSTile.CORNER_W) <= 0) {
                            mask = mask | SLOPE_W; low_corners++;
                        }
                        if (mask == 0) continue;
                        if (GSTile.RaiseTile(t, mask)) {
                            raised_this_pass++;
                        } else {
                            refused_this_pass++;
                        }
                    }
                }
            }
            GSLog.Info("[dry-map] Pass " + pass_num + " — raised " +
                       raised_this_pass + " tile(s), engine-refused " +
                       refused_this_pass + ", offending corners seen " +
                       low_corners + " (across 4 corner boxes).");
            total_raised  += raised_this_pass;
            total_refused += refused_this_pass;
            if (low_corners == 0) break;   // every corner ≥ 1: done
        }
    } catch (e) {
        pass_error = e;
        GSLog.Warning("[dry-map] Inner pass threw '" + e + "' at pass " +
                      pass_num + " — proceeding to restore phase " +
                      "to keep the wallet + rate-limit consistent.");
    }

    // Restore rate-limit — ALWAYS, even on caught exception above.
    GSGameSettings.SetValue("construction.terraform_frame_burst",    saved_burst);
    GSGameSettings.SetValue("construction.terraform_per_64k_frames", saved_regen);
    GSLog.Info("[dry-map] Restored terraform_frame_burst -> " + saved_burst +
               ", terraform_per_64k_frames -> " + saved_regen + ".");

    // Restore balance to snapshot — ALWAYS. Idempotent: ChangeBank-
    // Balance with delta = bal_before - bal_after lands the wallet
    // exactly on the snapshot regardless of what was credited / debited
    // in between.
    local bal_after = GSCompany.GetBankBalance(cid);
    local restore_delta = bal_before - bal_after;
    GSCompany.ChangeBankBalance(cid, restore_delta,
        GSCompany.EXPENSES_OTHER, GSMap.TILE_INVALID);
    GSLog.Info("[dry-map] Restored balance to snapshot (delta " +
               restore_delta + "). Final balance " +
               GSCompany.GetBankBalance(cid) + ".");

    if (pass_error != null) {
        GSLog.Warning("[dry-map] Pass aborted on '" + pass_error +
                      "'. Leaving map_dried = false so next Tick can " +
                      "retry from scratch.");
        // Do NOT flip map_dried so the daily Tick retries. Restore
        // already ran — wallet + rate-limit are clean.
        return;
    }

    GSLog.Info("[dry-map] Complete. Total tiles raised: " + total_raised +
               " (engine refused " + total_refused + ") over " +
               pass_num + " pass(es).");
    GSLog.Info("");
    this.map_dried = true;
}

// One-shot match-start setup. Idempotent via postgen_done.
function MainGS::RunPostGenSetup() {
    if (this.postgen_done) return;
    // Need both mod cargoes resolved so the facility types can be found.
    if (this.defense_cargo == -1 || this.offense_cargo == -1) return;

    local total_raws = Config.munitions_raw_labels.len();
    GSLog.Info("[postgen] Running corner setup (radius=" +
               Config.resource_radius + ", margin=" +
               Config.starter_corner_margin + "). Munitions Works + Barracks " +
               "are NOT pre-placed — players fund them.");
    local corner = 0;
    foreach (raw_anchor in this.CornerAnchors()) {
        corner++;
        // Slide onto land if the corner itself is water.
        local anchor = this.NearestLand(raw_anchor, Config.resource_radius);
        // 2026-06-14: corner-town founding dropped — players found
        // their own towns. FoundCornerTown + EnableFoundTown left
        // in the codebase for back-compat with existing soak / save
        // fixtures but no longer called from the post-gen path.
        local covered = this.EnsureResourceCoverage(anchor);
        GSLog.Info("[postgen] Corner " + corner + "/4 @ tile " + anchor +
                   " (from " + raw_anchor + "): raws " + covered + "/" + total_raws);
    }
    // Stage 1.9 / backlog #79 — raw-output pinning RETIRED in 2.0C
    // (engine assertion crash under smooth economy). PinRawProduction
    // is now a no-op stub; call site kept for symmetry with the monthly
    // tick removal but doing nothing. See industries.nut for context.
    this.PinRawProduction();
    this.postgen_done = true;
    GSLog.Info("[postgen] Corner setup complete (4 corners processed).");

    // Stage 2.0 — note: the training-dummy is NOT spawned here because
    // RunPostGenSetup runs before the dummy AI's company has registered.
    // The MaybeBuildTrainingDummy daily hook (see main loop) waits for
    // the AI to register, then spawns + builds the rig.
}
