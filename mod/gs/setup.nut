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
