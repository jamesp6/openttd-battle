/*
 * territory.nut — Stage 2.0B per-domain module.
 *
 * Claim matrix, per-Outpost radius, M2 transition rules, ownership-matrix maintenance, boundary signs / fence objects, label + damage text sync.
 *
 * Pure refactor: every method below was lifted verbatim from
 * mod/gs/main.nut. See design/stage2.0b_tasks.md.
 */


// Stage 2.0 §S2-3a — no-op stubs (shadow-stockpile removed). The
// monthly ProcessMonthEnd flow still references these so they stay
// as zero-cost shims; pulse-driven drain now goes through the engine
// stockpile directly via GSIndustry.SetProductionLevel signalling
// (see RunPulsePipeline below). The dummy Outpost is restocked by
// its companion train, not by a GS-side refill — same path a real
// player's Outpost takes.
function MainGS::DecayMateDamage(outposts) {}

// --- Stage 1.4 altitude multipliers (dormant) ----------------------
//
// Both land as live GS code but are applied DORMANT in Stage 1.4:
// the quantities they scale (pressure absorption, enemy-targeted
// pulse magnitude) are zero in single-player with no enemy. Stage 2
// wires the inputs and these light up. Gate for BOTH is Materiel
// stockpile > 0 (the §11 "alive" threshold) — NOT Troops delivery.
//
//   DefenseAbsorptionMultiplier = 1 + defense_alt_coef * altitude
//   OffensePulseMultiplier      = 1 + offense_alt_coef * altitude
// Return 1.0 when starved (stockpile <= 0) so a depleted Outpost
// gets no altitude reward.
function MainGS::DefenseAbsorptionMultiplier(altitude_level, defense_stockpile) {
    if (defense_stockpile <= 0) return 1.0;
    return 1.0 + Config.defense_alt_coef * altitude_level;
}

function MainGS::OffensePulseMultiplier(altitude_level, defense_stockpile) {
    if (defense_stockpile <= 0) return 1.0;
    return 1.0 + Config.offense_alt_coef * altitude_level;
}

// Returns table { list = [{ id, centre, stockpile, defensive_component,
//                            radius, stocked }],
//                 seen = {id:true} }.
//
// Stage 1.2 Phase 3 — continuous radius. Per-Outpost radius is derived
// from the current stockpile via the §11 formula
//     defensive_component = floor(20 * min(1, stockpile / (P * cap)))
// where P = Config.radius_plateau_P and cap = Config.defense_cap_units.
//
// During the founding grace period every Outpost is treated as fully
// stocked — radius pinned at Config.territory_radius (20) regardless
// of real stockpile, matching Stage 1.0/1.1 behaviour. Post-grace,
// radius = defensive_component. (Altitude bonus folded in by Phase 4.)
//
// `stocked` flag is preserved for now to keep diff size down; it is
// now defined as `radius > 0` so the existing news-state machine
// keeps working. Will likely retire fully once Phase 6's industry
// window display lands and no caller needs the boolean.
function MainGS::GatherOutposts(in_grace) {
    local list  = [];
    local seen  = {};
    local all   = GSIndustryList();
    local cap   = Config.defense_cap_units;
    local P     = Config.radius_plateau_P;
    // Plateau stockpile: stockpile at which defensive_component
    // reaches its max of 20. Pre-computed once per month tick.
    local plateau = P * cap.tofloat();
    if (plateau < 1.0) plateau = 1.0;  // guard divide-by-zero
    local max_radius = Config.territory_radius;  // 20 by Stage 1 design

    foreach (industry_id, _ in all) {
        if (GSIndustry.GetIndustryType(industry_id) != this.outpost_type) continue;
        // Stage 2.0 §S2-3a — radius reads the engine stockpile
        // directly. Pulse damage subtracts from this stockpile via
        // the NewGRF production callback (driven by SetProductionLevel
        // signalling from RunPulsePipeline), so a single source of
        // truth carries the post-pulse value.
        local s      = GSIndustry.GetStockpiledCargo(industry_id, this.defense_cargo);
        if (s < 0) s = 0;
        local centre = GSIndustry.GetLocation(industry_id);

        // #67 — centre the territory claim on the visible tower, not the
        // NW anchor that GSIndustry.GetLocation returns. The claim
        // centre is anchor + (floor(w/2), floor(h/2)). Solved generally
        // from the footprint config so the future 5×5 Outpost works
        // without a second fix. `centre` (the anchor) is still used for
        // the label sign, which is deliberately anchored NW so it floats
        // directly above the tower in screen space (see OutpostLabelTile).
        local fw = Config.outpost_footprint_w;
        local fh = Config.outpost_footprint_h;
        local ccx = GSMap.GetTileX(centre) + (fw / 2);
        local ccy = GSMap.GetTileY(centre) + (fh / 2);
        local claim_centre = GSMap.GetTileIndex(ccx, ccy);

        local def_component;
        if (in_grace) {
            // Grace: pin defensive component at max regardless of
            // real stockpile. Player should not see territory shrink
            // before they have had a chance to build a supply line.
            def_component = max_radius;
        } else {
            local frac = s.tofloat() / plateau;
            if (frac > 1.0) frac = 1.0;
            def_component = (max_radius.tofloat() * frac).tointeger();
        }

        // Stage 1.2 Phase 4 — altitude radius bonus.
        //
        // Read the terrain height at the north corner of this
        // Outpost's CLAIM CENTRE (the tower tile, #67), so altitude
        // reflects the tower the player sees rather than the offset NW
        // anchor. We standardise
        // on this corner so the bonus is consistent across all
        // Outposts (the four corners of a 3×3 on a sloped tile can
        // legitimately differ by a step or two, but we don't care
        // about the per-corner detail at Stage 1.2 — pick one and
        // keep it).
        //
        // altitude_level = max(0, height - 1). At sea level (0) and
        // at height 1 the level is 0, so coastal / lowland Outposts
        // get no bonus. Each terraformed step from height 2 upwards
        // adds one tile of radius.
        //
        // Gate the BONUS on stockpile > 0. An Outpost with zero
        // Materiel in storage gets no altitude reward — the "alive"
        // gate from concept §11. (The altitude_level itself is
        // still computed and stored for display purposes, even when
        // the bonus is suppressed.)
        local tile_height    = GSTile.GetCornerHeight(claim_centre, GSTile.CORNER_N);
        local altitude_level = tile_height - 1;
        if (altitude_level < 0) altitude_level = 0;
        local altitude_bonus = (s > 0) ? altitude_level : 0;

        // Stage 1.4 — offensive radius component (one-month delay).
        //
        // The radius applied THIS month uses the offensive component
        // derived from LAST month's Troops delivery (cached in
        // outpost_offense_component). We then poll this month's Troops
        // total and recompute the component to use NEXT month.
        //
        // Troops are counted by GSCargoMonitor, which returns the
        // amount delivered to this industry since the previous poll
        // (keep_monitoring = true resets the window). GatherOutposts
        // runs exactly once per month, so each poll == one month's
        // delivery.
        local prev_off = (industry_id in this.outpost_offense_component)
                             ? this.outpost_offense_component[industry_id] : 0;

        local troops_this_month = 0;
        if (this.offense_cargo != -1 && this.human_company != -1) {
            troops_this_month = GSCargoMonitor.GetIndustryDeliveryAmount(
                this.human_company, this.offense_cargo, industry_id, true);
            if (troops_this_month < 0) troops_this_month = 0;
        }
        // offensive_component = floor(k * sqrt(troops)). _isqrt gives
        // floor(sqrt), then the k-scale is floored — deterministic,
        // integer-only. (For k=1.0 this is exactly floor(sqrt).)
        local next_off = (Config.radius_offense_k * _isqrt(troops_this_month)).tointeger();

        // Persist for next month + for the label-sign display.
        this.outpost_offense_component[industry_id] <- next_off;
        this.outpost_troops_last_month[industry_id] <- troops_this_month;

        // Dormant altitude multipliers (Stage 1.4 Phase 4) — computed
        // for display only; the quantities they scale are zero until
        // Stage 2.
        local def_mult = this.DefenseAbsorptionMultiplier(altitude_level, s);
        local off_mult = this.OffensePulseMultiplier(altitude_level, s);

        // Offense applies only post-grace AND only with a live Materiel
        // garrison (stockpile > 0) — same "alive" gate as the altitude
        // bonus, and matching the NewGRF window's Materiel>0 gate.
        local off_applied = (in_grace || s <= 0) ? 0 : prev_off;
        local r = def_component + off_applied + altitude_bonus;

        list.append({
            id                  = industry_id,
            centre              = centre,
            claim_centre        = claim_centre,
            stockpile           = s,
            defensive_component = def_component,
            offensive_component = off_applied,
            offense_next_month  = next_off,
            troops_this_month   = troops_this_month,
            altitude_level      = altitude_level,
            altitude_bonus      = altitude_bonus,
            defense_multiplier  = def_mult,
            offense_multiplier  = off_mult,
            radius              = r,
            stocked             = (r > 0),
        });
        seen[industry_id] <- true;
    }
    return { list = list, seen = seen };
}

// Stage 2.2 Phase 3 — record the audit row for an Outpost on first
// sight. Founder is the company id passed in (typically the result of
// OutpostOwner at the moment the GS first sees the industry). Re-calls
// for an already-tracked Outpost are no-ops (founder never re-mints).
// Callers: HandleIndustryOpen (event path, primary) and SyncLabels'
// first-sight branch (fallback for save-loaded Outposts whose open-
// event was delivered before the GS started draining the queue).
function MainGS::EnsureAudit(industry_id, founder) {
    if (this.outpost_audit == null) this.outpost_audit = {};
    if (industry_id in this.outpost_audit) return;
    if (founder == -1) return;   // can't attribute; try again next pass
    this.outpost_audit[industry_id] <- {
        founder           = founder,
        // Stage 2.3d (§6 #11) — logical (battle-layer) owner. On fresh
        // fund this equals the founder; capture detection re-points it
        // to whichever company's M2 territory overruns the centre tile.
        // The engine industry-owner field is ignored by the battle
        // layer; this is the single source of truth for "who owns this
        // Outpost" for deliveries, pulses, owned-count and the sign.
        logical_owner     = founder,
        last_capture_tick = -1,
        capture_count     = 0,
    };
    if (Config.verbose_logging) {
        GSLog.Info("[audit] Outpost #" + industry_id + " founded by company " +
                   founder + " — audit row created (logical_owner=" +
                   founder + ").");
    }
}

// Stage 2.2 Phase 3 — record an X → Y ownership flip. Both X and Y
// must be non-neutral and distinct (caller already filters). Bumps
// capture_count and stamps last_capture_tick with the current game
// date. Idempotent if called twice on the same flip within one tick
// (capture_count is the only mutation).
function MainGS::RecordCapture(industry_id, prev_owner, new_owner) {
    if (this.outpost_audit == null) this.outpost_audit = {};
    if (!(industry_id in this.outpost_audit)) {
        // No founder recorded yet → seed with the PREVIOUS owner. That
        // gives the most useful semantic (founder = "the first non-
        // neutral owner we ever saw"), even if EnsureAudit was missed
        // for some reason at first sight.
        this.outpost_audit[industry_id] <- {
            founder           = prev_owner,
            logical_owner     = prev_owner,
            last_capture_tick = -1,
            capture_count     = 0,
        };
    }
    local row = this.outpost_audit[industry_id];
    // Stage 2.3d (§6 #11) — logical ownership transfers to the new
    // owner. Stockpile inheritance is implicit: the engine stockpile
    // stays physically in place, and because the battle layer now reads
    // it under new_owner's identity, whatever MATE was in it becomes
    // the conqueror's reserve. Re-capture is symmetric — this runs
    // again on every subsequent flip.
    row.logical_owner      = new_owner;
    row.capture_count     += 1;
    row.last_capture_tick  = GSDate.GetCurrentDate();
    if (Config.verbose_logging) {
        GSLog.Info("[audit] Outpost #" + industry_id + " captured: company " +
                   prev_owner + " -> " + new_owner +
                   " (logical_owner=" + new_owner +
                   ", capture_count=" + row.capture_count +
                   ", tick=" + row.last_capture_tick + ").");
    }
}

// Stage 2.2 Phase 3 — Driver for the per-Outpost capture-detection
// loop that runs right after ApplyM2Transitions. Extracted from the
// inline ProcessMonthEnd block so test scenarios that drive the
// monthly pipeline via _runner/helpers/cycle.nut::RunMonthCycle can
// re-use the same code path without copy-pasting it.
//
// Stage 2.3d (§6 #11) rewrite — capture is now defined relative to the
// per-Outpost `logical_owner`, not a month-over-month snapshot. For
// each Outpost we read the post-M2 owner of its centre (tower) tile via
// OutpostOwner — whose primary resolution IS ownership_matrix[centre]
// (the test harness injects the same value through the outpost_owner
// override). If that owner is non-neutral and differs from the current
// logical_owner, ownership transfers: RecordCapture re-points
// logical_owner + bumps the audit counters, and ApplyCaptureLabel
// rewrites the sign to "<NewOwnerColour>-CAP-<original_label>" in the
// SAME monthly tick (SyncLabels runs earlier in ProcessMonthEnd, so we
// cannot rely on it to reflect the capture until next month).
//
// `pre_tx_owner` is retained for call-site compatibility (ProcessMonthEnd
// + RunMonthCycle still snapshot it) but is no longer consulted — the
// logical_owner comparison subsumes it and is robust to no-op cycles.
function MainGS::DetectAndRecordCaptures(outposts, pre_tx_owner) {
    foreach (op in outposts.list) {
        local centre_owner = this.OutpostOwner(op.id);
        if (centre_owner == -1) continue;            // unresolved / neutral
        local cur = this.LogicalOwner(op.id);
        if (cur == centre_owner) continue;           // no ownership change
        this.RecordCapture(op.id, cur, centre_owner);
        this.ApplyCaptureLabel(op.id, centre_owner);
    }
}

// Stage 2.3d (§6 #11) — battle-layer ("logical") owner of an Outpost.
// This is the single source of truth the battle systems consult for
// deliveries, pulses, owned-outpost count, and the sign channel.
//
// Resolution: the cached logical_owner on the audit row when present
// (set at fund time = founder, re-pointed by RecordCapture on capture),
// else fall back to the live territory derivation OutpostOwner(). The
// fallback covers Outposts the GS has minted no audit row for yet
// (first-sight before EnsureAudit, or saves predating the audit
// concept). Returns a CompanyID or -1 if wholly unresolved.
function MainGS::LogicalOwner(industry_id) {
    if (this.outpost_audit != null && industry_id in this.outpost_audit) {
        local lo = this.outpost_audit[industry_id].logical_owner;
        if (lo != -1) return lo;
    }
    return this.OutpostOwner(industry_id);
}

// Helper for callers that drive a monthly cycle manually (tests +
// future overlay paths). Snapshot OutpostOwner per Outpost BEFORE
// ApplyM2Transitions runs. Returns a dict keyed by industry id.
function MainGS::SnapshotOutpostOwners(outposts) {
    local snap = {};
    foreach (op in outposts.list) {
        snap[op.id] <- this.OutpostOwner(op.id);
    }
    return snap;
}

// Stage 2.2 Phase 5 — pure helper, used by HandleIndustryOpen to
// decide whether the §S2-7 foreign-territory penalty applies.
// Returns the fine to charge (the engine fund cost) when the territory
// at `centre_tile` is owned by a company OTHER than `founder`, else 0.
// Neutral ground (tile absent from ownership_matrix) is NOT foreign;
// it returns 0 (Outposts placed on un-claimed ground pay no penalty).
function MainGS::ForeignOutpostFineAmount(centre_tile, founder, engine_cost) {
    if (this.ownership_matrix == null) return 0;
    if (!(centre_tile in this.ownership_matrix)) return 0;
    local owner = this.ownership_matrix[centre_tile];
    if (owner == -1) return 0;
    if (owner == founder) return 0;
    return engine_cost;
}

// Stage 2.0 helper — claim_centre tile for an Outpost from its anchor
// (NW corner). Mirrors the arithmetic GatherOutposts already does so
// callers outside GatherOutposts (FindNearestEligibleEnemy, OutpostOwner
// matrix lookup) can derive the centre from just an industry id.
//
// Returns GSMap.TILE_INVALID if the industry is gone.
function MainGS::OutpostClaimCentre(industry_id) {
    if (!GSIndustry.IsValidIndustry(industry_id)) return GSMap.TILE_INVALID;
    local anchor = GSIndustry.GetLocation(industry_id);
    local fw = Config.outpost_footprint_w;
    local fh = Config.outpost_footprint_h;
    local ccx = GSMap.GetTileX(anchor) + (fw / 2);
    local ccy = GSMap.GetTileY(anchor) + (fh / 2);
    return GSMap.GetTileIndex(ccx, ccy);
}

// Stage 2.0 §S2-4 step 4 — re-derive radius from POST-pulse stockpile.
//
// The pulse pipeline above just mutated engine stockpile via
// SetStockpiledCargo. The outposts.list entries built by
// GatherOutposts still hold the PRE-pulse stockpile + the PRE-pulse
// defensive_component / radius. This helper walks outposts.list,
// re-reads stockpile from the engine, and rebuilds the radius numbers
// in-place using the same §11 formula GatherOutposts does — but
// without re-polling cargo monitors (that would clobber next month's
// Troops accounting via the keep_monitoring=true reset).
//
// Inputs:
//   outposts — the dict returned by GatherOutposts (mutated in place).
//   in_grace — boolean. Always false in the current call site, but
//              accepted for symmetry; in-grace skips the recompute
//              because the pulse pipeline didn't run anyway.
//
// Side effects on each entry of outposts.list:
//   .stockpile           updated to post-pulse value
//   .defensive_component recomputed from new stockpile
//   .altitude_bonus      recomputed (gated on s > 0 per §11)
//   .radius              recomputed = def + offense_applied + altitude
//   .stocked             updated to (radius > 0)
// offensive_component is NOT touched — it derives from THIS month's
// Troops delivery, which the pulse doesn't affect.
function MainGS::RecomputeOutpostRadii(outposts, in_grace) {
    if (in_grace) return;
    local cap = Config.defense_cap_units;
    local P = Config.radius_plateau_P;
    local plateau = P * cap.tofloat();
    if (plateau < 1.0) plateau = 1.0;
    local max_radius = Config.territory_radius;

    foreach (op in outposts.list) {
        if (!GSIndustry.IsValidIndustry(op.id)) continue;
        // Stage 2.0 §S2-3a — re-read the engine stockpile (now
        // post-pulse-drain since RunPulsePipeline ran SetProductionLevel
        // signalling + sleep + reset just before this).
        local s = GSIndustry.GetStockpiledCargo(op.id, this.defense_cargo);
        if (s < 0) s = 0;
        local frac = s.tofloat() / plateau;
        if (frac > 1.0) frac = 1.0;
        local def_component = (max_radius.tofloat() * frac).tointeger();

        local tile_height    = GSTile.GetCornerHeight(op.claim_centre, GSTile.CORNER_N);
        local altitude_level = tile_height - 1;
        if (altitude_level < 0) altitude_level = 0;
        local altitude_bonus = (s > 0) ? altitude_level : 0;

        local off_applied = (s <= 0) ? 0 : op.offensive_component;

        local r = def_component + off_applied + altitude_bonus;

        op.stockpile           = s;
        op.defensive_component = def_component;
        op.altitude_bonus      = altitude_bonus;
        op.altitude_level      = altitude_level;
        op.offensive_component = off_applied;
        op.radius              = r;
        op.stocked             = (r > 0);
    }
}

// Stage 2.0 §S2-4 step 5 — per-tile, per-company claim view.
//
// For each Outpost with radius > 0 and a resolved owner, fill in
// every tile in its Chebyshev-radius square with the owner's
// company id. Returns a {tile_index -> [company_ids]} dict; tiles
// claimed by multiple companies have multiple entries (one per
// claimant; duplicates within a single company are deduped).
//
// The legacy single-bool BuildClaimMatrix is left intact for the
// Stage 1 demolition + HQ-territory-rule callers; this helper is
// the §S2-2 transition input.
function MainGS::BuildPerCompanyClaims(outposts) {
    local per_tile = {};
    local map_x = GSMap.GetMapSizeX();
    local map_y = GSMap.GetMapSizeY();
    foreach (op in outposts.list) {
        if (op.radius <= 0) continue;
        local owner = this.OutpostOwner(op.id);
        if (owner == -1) continue;
        local r = op.radius;
        local ctile = ("claim_centre" in op) ? op.claim_centre : op.centre;
        local cx = GSMap.GetTileX(ctile);
        local cy = GSMap.GetTileY(ctile);
        for (local dx = -r; dx <= r; dx++) {
            for (local dy = -r; dy <= r; dy++) {
                local x = cx + dx;
                local y = cy + dy;
                if (x < 1 || y < 1 || x >= map_x - 1 || y >= map_y - 1) continue;
                local t = GSMap.GetTileIndex(x, y);
                if (!GSMap.IsValidTile(t)) continue;
                if (!(t in per_tile)) {
                    per_tile[t] <- [owner];
                } else {
                    local seen = false;
                    foreach (o in per_tile[t]) if (o == owner) { seen = true; break; }
                    if (!seen) per_tile[t].append(owner);
                }
            }
        }
    }
    return per_tile;
}

// Stage 2.0 §S2-2 — M2 hold-until-claimed ownership transitions.
//
//   | Previous | This-month claimants | New owner       |
//   |----------|----------------------|-----------------|
//   | neutral  | 0                    | neutral         |
//   | neutral  | 1                    | that claimant   |
//   | neutral  | > 1                  | random claimant |
//   | owned X  | 0                    | X (sticky)      |
//   | owned X  | 1 (any Y)            | Y               |
//   | owned X  | > 1                  | random claimant |
//
// Read order (per §S2-2): prev_owners is the PREVIOUS month's
// resolved ownership — never mutated mid-iteration. The returned
// dict is the new ownership matrix; the caller writes it back to
// this.ownership_matrix to become the next month's "prev".
//
// Random tiebreak uses GSBase.RandRange (seeded, replay-safe);
// consumed RNG state is part of the game's deterministic stream.
// Neutral (-1) is omitted from the output dict to keep the matrix
// sparse — callers must treat absence as "neutral".
function MainGS::ApplyM2Transitions(per_tile_claims, prev_owners, active_owners = null) {
    if (per_tile_claims == null) per_tile_claims = {};
    if (prev_owners == null) prev_owners = {};
    local new_owners = {};

    local seen = {};
    foreach (t, _ in per_tile_claims) seen[t] <- true;
    foreach (t, _ in prev_owners)     seen[t] <- true;

    foreach (tile, _ in seen) {
        local prev = (tile in prev_owners) ? prev_owners[tile] : -1;
        local claimants = (tile in per_tile_claims) ? per_tile_claims[tile] : [];
        local n = claimants.len();
        // 2026-06-10 design call: hybrid sticky.
        //   - 0 claimants AND prev owner is "active" (has >=1 alive
        //     Outpost) -> tile STAYS owned by prev (sticky vs neutral).
        //   - 0 claimants AND prev owner not active -> tile reverts to
        //     neutral.
        //   - active_owners == null preserves the original "no sticky"
        //     fallback so legacy callers keep working.
        local prev_active = false;
        if (active_owners != null && prev != -1) {
            prev_active = (prev in active_owners);
        }
        local new_owner = prev_active ? prev : -1;

        if (n == 1) {
            new_owner = claimants[0];
        } else if (n > 1) {
            // Previous owner wins ties if it is among the claimants
            // (user design call 2026-06-06 — sticky priority for
            // prev_owner). Otherwise fall back to seeded RandRange
            // across all claimants.
            local prev_in_claim = false;
            if (prev != -1) {
                foreach (c in claimants) {
                    if (c == prev) { prev_in_claim = true; break; }
                }
            }
            if (prev_in_claim) {
                new_owner = prev;
            } else {
                local pick = GSBase.RandRange(n);
                new_owner = claimants[pick];
            }
        }

        if (new_owner != -1) new_owners[tile] <- new_owner;
    }
    return new_owners;
}

// Determine which company "owns" an Outpost.
//
// Stage 2.0 lookup order, per the user's design call (2026-06-04):
//   1. Direct override: outpost_owner[iid] — set by tests after
//      founding under GSCompanyMode(c). Also written by future
//      handlers that can derive the founder reliably.
//   2. Tile-under-Outpost via ownership_matrix at the Outpost's
//      claim_centre. The matrix is built at month-end (Phase 5);
//      between months it's the canonical territory record.
//   3. Stage 1 fallback: this.human_company. Preserves single-
//      player behaviour for every Stage 1 path and keeps every
//      existing Stage 1 test green.
//
// Returns -1 if no company can be attributed (caller treats as
// "skip"). The fallback returning this.human_company means -1 is
// only seen when human_company itself is unset (very early bootstrap
// / pre-company-registration).
function MainGS::OutpostOwner(industry_id) {
    if (this.outpost_owner != null && industry_id in this.outpost_owner) {
        return this.outpost_owner[industry_id];
    }
    if (this.ownership_matrix != null && this.ownership_matrix.len() > 0 &&
        GSIndustry.IsValidIndustry(industry_id)) {
        local anchor = GSIndustry.GetLocation(industry_id);
        local fw = Config.outpost_footprint_w;
        local fh = Config.outpost_footprint_h;
        local ccx = GSMap.GetTileX(anchor) + (fw / 2);
        local ccy = GSMap.GetTileY(anchor) + (fh / 2);
        local ctile = GSMap.GetTileIndex(ccx, ccy);
        if (ctile in this.ownership_matrix) {
            return this.ownership_matrix[ctile];
        }
    }
    return this.human_company;
}

// The tile to attach the Outpost's label sign to. 2026-06-14 (v2):
// shifted one tile NW (x-1, y-1) from the anchor so the sign floats
// clear of the tower silhouette in BOTH axes. The shift is BOTH-OR-
// NOTHING: if the anchor is on either of the two top map edges
// (x <= 1 or y <= 1 — i.e. shifting NW would land on the engine
// void rim) the sign stays at the unshifted anchor. Independent
// per-axis fallback (v1) produced a sign that "snapped flat" against
// the rim on one side of the corner; the user-requested rule is to
// keep the original placement whole when near the top.
function MainGS::OutpostLabelTile(location_tile) {
    local x = GSMap.GetTileX(location_tile);
    local y = GSMap.GetTileY(location_tile);
    if (x <= 1 || y <= 1) return location_tile;
    return GSMap.GetTileIndex(x - 1, y - 1);
}

// Build the visible text for an Outpost's label sign. In Stage 1.1
// it's just the assigned label; future stages will append targeting
// mode and other status hints. Centralised here so all callers go
// through one place.
function MainGS::BuildLabelText(industry_id) {
    if (!(industry_id in this.outpost_labels)) return "";
    // Stage 1.4 Phase 6: the Troops/offense readout now lives in the
    // Outpost industry window (NewGRF more-text), so the label sign is
    // back to just the colour-number identity.
    return this.outpost_labels[industry_id];
}

// Stage 2.3d (§6 #11) — canonical label string for an Outpost.
//
// Base identity (Stage 2.2 Phase 4 Option A): "<FounderColour>-<N>"
// e.g. "Red-3". The colour is the FOUNDER's livery, never the current
// owner's; N is the global, mint-once index.
//
// When the Outpost has been captured (logical_owner differs from the
// founder), the rendered label gains a captor prefix:
//     "<CaptorColour>-CAP-<FounderColour>-<N>"   e.g. "Blue-CAP-Red-3".
// The prefix is always built from the ORIGINAL founder base (not from
// the possibly-already-CAP current string), so a third-party re-capture
// produces "Green-CAP-Red-3", not a nested "Green-CAP-Blue-CAP-Red-3".
// The global counter N is NOT advanced on capture — captures inherit
// the founder's number; only fresh funds mint a new N.
//
// Returns "" if the Outpost has no minted number yet (caller should
// have minted via NextLabelNumber first).
function MainGS::ComputeOutpostLabel(industry_id) {
    if (this.outpost_label_number == null) return "";
    if (!(industry_id in this.outpost_label_number)) return "";
    local n = this.outpost_label_number[industry_id];

    // Founder colour (Option A) — fall back to the current owner when no
    // audit row exists (legacy / pre-2.2 saves) so the label never goes
    // blank.
    local founder = this.OutpostOwner(industry_id);
    if (this.outpost_audit != null && industry_id in this.outpost_audit) {
        local fnd = this.outpost_audit[industry_id].founder;
        if (fnd != -1) founder = fnd;
    }
    // ("base" is a reserved Squirrel keyword — name it founder_base.)
    local founder_base = this.ColourName(this.CompanyColourId(founder)) + "-" + n;

    // Captor prefix when logical ownership has moved off the founder.
    local logical = this.LogicalOwner(industry_id);
    if (logical != -1 && logical != founder) {
        return this.ColourName(this.CompanyColourId(logical)) + "-CAP-" + founder_base;
    }
    return founder_base;
}

// Stage 2.3d (§6 #11) — rewrite an Outpost's stored label + live sign
// to the captured form in the SAME tick a capture is detected. Called
// from DetectAndRecordCaptures (after RecordCapture has re-pointed
// logical_owner). SyncLabels recomputes the identical string on its
// next monthly pass, so this is purely a "don't wait a month for the
// sign to update" optimisation and is idempotent with SyncLabels.
function MainGS::ApplyCaptureLabel(industry_id, new_owner) {
    local fresh = this.ComputeOutpostLabel(industry_id);
    if (fresh == "") return;
    if (this.outpost_labels == null) this.outpost_labels = {};
    this.outpost_labels[industry_id] <- fresh;
    if (this.outpost_label_owner != null) {
        this.outpost_label_owner[industry_id] <- new_owner;
    }
    if (this.outpost_label_signs != null &&
        industry_id in this.outpost_label_signs) {
        local sign_id = this.outpost_label_signs[industry_id];
        // Sign was built under the previous owner's CompanyMode; rename
        // under the NEW owner's mode so the text re-renders in the
        // captor's livery colour. SetName is owner-scoped.
        local cm = GSCompanyMode(new_owner);
        if (GSSign.IsValidSign(sign_id)) {
            GSSign.SetName(sign_id, fresh);
        }
    }
    if (Config.verbose_logging) {
        GSLog.Info("[label] Outpost #" + industry_id +
                   " relabelled on capture -> \"" + fresh + "\".");
    }
}

// Assign labels to new Outposts, place/update label signs, and
// clean up vanished Outposts.
// Stage 2.0 — push per-Outpost damage dealt + received into the
// industry-window text via GSIndustry.SetText. Runs once per month
// from ProcessMonthEnd. Empty SetText when both values are 0 to keep
// the display clean during quiet months.
function MainGS::SyncDamageText(outposts) {
    foreach (op in outposts.list) {
        if (!GSIndustry.IsValidIndustry(op.id)) continue;
        local dealt = (op.id in this.outpost_dmg_dealt_lm)
                          ? this.outpost_dmg_dealt_lm[op.id] : 0;
        local recv  = (op.id in this.outpost_dmg_received_lm)
                          ? this.outpost_dmg_received_lm[op.id] : 0;
        // 2026-06-10 user design call: always show the line, even
        // when both values are 0. Reassures the player that the
        // counter is genuinely zero, not missing. Dispatch through
        // _PushDamageText so tests can subclass + capture the values
        // pushed to the industry view (GSIndustry has no GetText
        // readback API).
        this._PushDamageText(op.id, dealt, recv);
    }
}

function MainGS::CapDamageAgainstStockpile(tgt_iid, raw_dmg) {
    local pre = GSIndustry.IsValidIndustry(tgt_iid)
                    ? GSIndustry.GetStockpiledCargo(tgt_iid, this.defense_cargo)
                    : 0;
    if (pre < 0) pre = 0;
    return (raw_dmg < pre) ? raw_dmg : pre;
}

function MainGS::_PushDamageText(iid, dealt, recv) {
    // GSText with STR_xxx + {} renders the line break (RawText would
    // map \n to '?' via script_text.cpp:67).
    GSIndustry.SetText(iid, GSText(GSText.STR_OUTPOST_DAMAGE, dealt, recv));
}

function MainGS::SyncLabels(outposts) {
    local labeled_new   = 0;
    local signs_placed  = 0;
    local signs_updated = 0;
    local signs_removed = 0;

    if (this.outpost_label_owner == null) this.outpost_label_owner = {};

    foreach (op in outposts.list) {
        local owner = this.OutpostOwner(op.id);

        // Mint the per-Outpost integer N on first sight. Number is
        // GLOBAL (single counter across every company) so two
        // Outposts can never share the same N regardless of how many
        // times ownership flips. The colour part of the rendered
        // "Colour-N" label re-derives from the CURRENT owner's livery
        // on every sync pass, so a transferred outpost shows the new
        // colour automatically. outpost_label_owner just records the
        // current owner for sign re-stamping / cleanup; it does NOT
        // trigger a re-mint.
        if (!(op.id in this.outpost_label_number)) {
            this.outpost_label_number[op.id] <- this.NextLabelNumber();
            labeled_new++;
            // First time the GS has seen this Outpost this session —
            // covers save-loaded Outposts whose open-event we missed.
            // Called here (before the GSCompanyMode block below) so it
            // runs in deity scope as SetControlFlags requires.
            this.EnsureNoClosure(op.id);
            // Stage 2.2 Phase 3 — fallback audit-row seeding for the
            // save-load path. The event handler is the primary writer;
            // this catches Outposts the GS missed the open-event for.
            // Owner here is the current OutpostOwner; for the save-
            // load case that's the right founder approximation (we
            // have no record of who actually funded it pre-2.2).
            this.EnsureAudit(op.id, owner);
        }
        // Always refresh owner record (may have changed via M2).
        this.outpost_label_owner[op.id] <- owner;

        // Stage 2.2 Phase 4 (Option A) + Stage 2.3d (§6 #11) — the label
        // string is now produced by the shared ComputeOutpostLabel
        // helper. Uncaptured: "<FounderColour>-<N>" (founder livery, not
        // the current owner — an "Blue-3" Outpost captured by Red still
        // carries "Blue" in its base). Captured (logical_owner off the
        // founder): "<CaptorColour>-CAP-<FounderColour>-<N>". Centralised
        // so the capture path (ApplyCaptureLabel) and this monthly pass
        // never drift.
        local fresh_label = this.ComputeOutpostLabel(op.id);
        if (!(op.id in this.outpost_labels) ||
            this.outpost_labels[op.id] != fresh_label) {
            this.outpost_labels[op.id] <- fresh_label;
        }

        local label_tile   = this.OutpostLabelTile(op.centre);
        local desired_text = this.BuildLabelText(op.id);

        // Place / update under the owner's CompanyMode so the sign
        // text renders in that company's primary colour and follows
        // future colour changes automatically. `owner` is already
        // bound above.
        local cm    = GSCompanyMode(owner);

        if (op.id in this.outpost_label_signs) {
            local sign_id = this.outpost_label_signs[op.id];
            if (GSSign.IsValidSign(sign_id)) {
                if (GSSign.GetName(sign_id) != desired_text) {
                    GSSign.SetName(sign_id, desired_text);
                    signs_updated++;
                }
            } else {
                local new_sign = GSSign.BuildSign(label_tile, desired_text);
                this.outpost_label_signs[op.id] = new_sign;
                signs_placed++;
            }
        } else {
            local new_sign = GSSign.BuildSign(label_tile, desired_text);
            this.outpost_label_signs[op.id] <- new_sign;
            signs_placed++;
        }
    }

    // Clean up signs + label entries for Outposts that no longer exist.
    // Label signs are company-owned (BuildSign was wrapped in
    // GSCompanyMode); IsValidSign / RemoveSign therefore need the
    // same mode active or they no-op silently.
    local gone = [];
    foreach (id, _ in this.outpost_label_signs) {
        if (!(id in outposts.seen)) gone.append(id);
    }
    {
        local cm = GSCompanyMode(this.human_company);
        foreach (id in gone) {
            local sign_id = this.outpost_label_signs[id];
            if (GSSign.IsValidSign(sign_id)) GSSign.RemoveSign(sign_id);
            delete this.outpost_label_signs[id];
            signs_removed++;
        }
    }
    // Also drop label entries so a re-created industry with the same
    // ID doesn't inherit the old label. The per-company counter is
    // NOT decremented, so the freed-up number is never reused.
    local gone_labels = [];
    foreach (id, _ in this.outpost_labels) {
        if (!(id in outposts.seen)) gone_labels.append(id);
    }
    foreach (id in gone_labels) delete this.outpost_labels[id];
    // Drop the parallel integer-N tracking too.
    local gone_numbers = [];
    foreach (id, _ in this.outpost_label_number) {
        if (!(id in outposts.seen)) gone_numbers.append(id);
    }
    foreach (id in gone_numbers) delete this.outpost_label_number[id];
    // Drop outpost_label_owner for vanished outposts (parallel cleanup
    // so a re-created industry with the same id re-mints fresh).
    if (this.outpost_label_owner != null) {
        local gone_owners = [];
        foreach (id, _ in this.outpost_label_owner) {
            if (!(id in outposts.seen)) gone_owners.append(id);
        }
        foreach (id in gone_owners) delete this.outpost_label_owner[id];
    }

    GSLog.Info("[labels] Outpost label sync this month:");
    GSLog.Info("  - " + labeled_new   + " new label(s) assigned");
    GSLog.Info("  - " + signs_placed  + " label sign(s) placed");
    if (signs_updated > 0) {
        GSLog.Info("  - " + signs_updated + " label sign(s) text updated");
    }
    if (signs_removed > 0) {
        GSLog.Info("  - " + signs_removed +
                   " label sign(s) removed (Outpost vanished)");
    }
}

// --- signs (monthly) -----------------------------------------------

// Per-Outpost depletion / demolition news state machine. Tracks
// each Outpost's "was contributing last month" state in
// `outpost_signs[id]` (a bool now — the actual sign objects live in
// `boundary_signs`, not here).
//
// Stage 1.2 Phase 3: `op.stocked` is now defined as `radius > 0`,
// where radius is derived from the continuous formula in
// GatherOutposts. Under this definition the state machine fires:
//   - "depletion news" when an Outpost's radius drops to 0 (it has
//     been drained below ~1/20 of plateau ≈ 12 Materiel at P=0.25).
//   - "demolition news" the next month if it's still at 0.
// The two-month gap between the two news items naturally lines up
// with the two-month grace built into the demolition scan.
//
// Transitions:
//   radius>0 → radius=0 : depletion news (first warning),  warned=1
//   radius=0 → radius=0 (warned=1) : demolition news,       warned=2
//   radius=0 → radius>0 : warning state cleared
function MainGS::SyncSigns(outposts, in_grace) {
    local newly_stocked  = 0;
    local newly_empty    = 0;
    local unchanged      = 0;
    local vanished_clean = 0;
    local news_first     = 0;
    local news_second    = 0;

    foreach (op in outposts.list) {
        local was_contributing = (op.id in this.outpost_signs);
        if (op.stocked && !was_contributing) {
            this.outpost_signs[op.id] <- true;
            newly_stocked++;
            if (op.id in this.outpost_warned) {
                delete this.outpost_warned[op.id];
            }
        } else if (!op.stocked && was_contributing) {
            delete this.outpost_signs[op.id];
            newly_empty++;
            if (!in_grace) {
                if (this.AnnounceDepletion(op.id)) news_first++;
                this.outpost_warned[op.id] <- 1;
            }
        } else if (!op.stocked && !was_contributing) {
            unchanged++;
            if (!in_grace &&
                (op.id in this.outpost_warned) &&
                this.outpost_warned[op.id] == 1) {
                if (this.AnnounceDemolition(op.id)) news_second++;
                this.outpost_warned[op.id] = 2;
            }
        } else {
            unchanged++;
        }
    }

    // Clean up state for vanished Outposts.
    local gone = [];
    foreach (id, _ in this.outpost_signs) {
        if (!(id in outposts.seen)) gone.append(id);
    }
    foreach (id in gone) {
        delete this.outpost_signs[id];
        vanished_clean++;
    }
    local gone_w = [];
    foreach (id, _ in this.outpost_warned) {
        if (!(id in outposts.seen)) gone_w.append(id);
    }
    foreach (id in gone_w) delete this.outpost_warned[id];

    GSLog.Info("[outpost state] Per-Outpost transitions this month:");
    GSLog.Info("  - " + newly_stocked + " newly stocked (now contributing border)");
    GSLog.Info("  - " + newly_empty   + " newly empty (will fade off the border)");
    GSLog.Info("  - " + unchanged     + " unchanged");
    if (vanished_clean > 0) {
        GSLog.Info("  - " + vanished_clean +
                   " vanished Outpost(s) cleaned out of state tables");
    }
    if (news_first > 0) {
        GSLog.Info("  - " + news_first +
                   " 'out of supplies' news fired (first warning)");
    }
    if (news_second > 0) {
        GSLog.Info("  - " + news_second +
                   " 'infrastructure being demolished' news fired (second warning)");
    }
}

// Stage 1.8 — Resolve the configured Auz Fences object type. Returns
// the in-game GSObjectType id on success, -1 if the source NewGRF
// isn't loaded or the local object id isn't valid in this game.
// Re-called each tick from Tick() until it succeeds; once it succeeds
// the result is cached on `boundary_fence_type` and the GS switches
// the perimeter placer to the object path.
//
// Stage 2.2B (2026-06-15, backlog #111): port V1.12 name-match
// fallback. V1.10/2.x used GSObjectType.ResolveNewGRFID exclusively;
// that API byteswaps the grfid before lookup
// (src/script/api/script_objecttype.cpp:55 — `grfid =
// std::byteswap(GB(grfid, 0, 32))`). Our grfid "JP\01\01" =
// 0x4A500101 probes 0x0101504A and silently misses in real builds,
// leaving boundary_fence_type = -1 forever — perimeter markers
// stayed as GSSign rather than the in-grf `border_flag` object.
// Mirror FindHQConstructionType: resolve by GSObjectType.GetName ==
// "Border Flag"; keep ResolveNewGRFID as a fallback for a future
// engine that fixes the byteswap convention.
function MainGS::FindBoundaryFenceType() {
    local types = GSObjectTypeList();
    foreach (type_id, _ in types) {
        local name = GSObjectType.GetName(type_id);
        if (name == "Border Flag") {
            GSLog.Info("[boundary] Resolved boundary fence object type id " +
                       type_id + " (name match: 'Border Flag').");
            return type_id;
        }
    }
    local grfid = Config.border_fence_grfid;
    local local_id = Config.border_fence_object_local_id;
    local t = GSObjectType.ResolveNewGRFID(grfid, local_id);
    if (t >= 0 && GSObjectType.IsValidObjectType(t)) {
        GSLog.Info("[boundary] Resolved boundary fence object type id " + t +
                   " via ResolveNewGRFID fallback (grfid=" + grfid +
                   ", local=" + local_id + ").");
        return t;
    }
    return -1;
}

// Stage 2.4 — resolve the on-water perimeter flag object
// (border_flag_water, name "Border Flag (Water)"). Name-match only,
// mirroring FindBoundaryFenceType; distinct from the land "Border Flag"
// so the two never collide. Returns the GSObjectType id or -1.
function MainGS::FindWaterFlagType() {
    local types = GSObjectTypeList();
    local names = [];
    foreach (type_id, _ in types) {
        local nm = GSObjectType.GetName(type_id);
        names.append(type_id + ":'" + nm + "'");
        if (nm == "Border Flag (Water)") {
            GSLog.Info("[boundary] Resolved water border flag object type id " +
                       type_id + " (name match: 'Border Flag (Water)').");
            return type_id;
        }
    }
    // Diagnostic: dump every object name we DID see, so a missing-object
    // (stale GRF) vs name-mismatch can be told apart from the log.
    GSLog.Warning("[boundary] 'Border Flag (Water)' not in object list (" +
                  types.Count() + " types): " + _Join(names, ", "));
    return -1;
}

// Stage 1.8 — tiles that already carry player infrastructure must
// NOT have a perimeter fence dropped on them: rails / roads / stations
// / depots are functional, and an Outpost or other industry tile is
// itself a building. Used by the object-mode perimeter placer to skip
// such tiles (the legacy sign-mode placer never had this problem
// because signs float above existing infra).
function MainGS::HasPlayerInfra(tile) {
    if (!GSMap.IsValidTile(tile)) return true;   // off-map → also skip
    if (GSRoad.IsRoadTile(tile)) return true;
    if (GSRail.IsRailTile(tile)) return true;
    if (GSTile.IsStationTile(tile)) return true;
    // Industry tile of any kind — Outpost, Munitions Works, Barracks,
    // raw resource, or any vanilla industry.
    // GSIndustry.INDUSTRY_INVALID doesn't exist as a constant in the
    // GS API — GetIndustryID returns an int that IsValidIndustry()
    // bool-checks. Using the missing constant crashed PlaceBoundary-
    // Marker → ApplyBoundary → ProcessMonthEnd on the first month
    // after the first Outpost build (2026-05-30 playtest, screenshot
    // dropped in chat).
    local iid = GSIndustry.GetIndustryID(tile);
    if (GSIndustry.IsValidIndustry(iid)) return true;
    return false;
}

// Place one perimeter marker on `tile`. Returns:
//   * a positive marker handle on success (sign id in legacy mode,
//     sentinel 1 in object mode);
//   * 0 if the tile was skipped (object mode only — player infra);
//   * -1 on failure.
// Caller is responsible for any GSCompanyMode scoping it wants
// applied — see ApplyBoundary for the canonical usage.
function MainGS::PlaceBoundaryMarker(tile) {
    // Stage 2.4 (C2, 2026-06-25) — water frontier markers are a
    // company-coloured on-water flag OBJECT (border_flag_water), not a
    // buoy. Buoys rendered neutral grey (no 2CC livery) and carried a
    // large waypoint nametag — the playtest complaint. The flag object
    // is placed only on water frontier CORNERS (ComputeBoundaryByOwner
    // emits corners only), so straight runs stay open and the solid
    // object never walls a ship lane shut. Like the land flag it is
    // removed by GSTile.DemolishTile, so it needs no special water case
    // in RemoveBoundaryMarker / IsValidBoundaryMarker.
    if (GSTile.IsWaterTile(tile)) {
        if (this.water_flag_type == -1) {
            if (Config.verbose_logging) {
                GSLog.Warning("[border] water marker @" + tile +
                              " skipped — water_flag_type unresolved (GRF " +
                              "object 'Border Flag (Water)' not found).");
            }
            return 0;
        }
        // Never overwrite existing player water infra.
        if (GSMarine.IsDockTile(tile) ||
            GSMarine.IsLockTile(tile) ||
            GSMarine.IsWaterDepotTile(tile)) {
            return 0;
        }
        if (GSObjectType.BuildObject(this.water_flag_type,
                                     Config.border_fence_view, tile)) {
            if (Config.verbose_logging) {
                GSLog.Info("[border] water flag placed @" + tile);
            }
            return 1;   // object sentinel — same as land; DemolishTile removes it
        }
        if (Config.verbose_logging) {
            GSLog.Warning("[border] water flag BuildObject FAILED @" + tile +
                          " — " + GSError.GetLastErrorString());
        }
        return -1;
    }
    if (this.boundary_use_objects) {
        if (this.HasPlayerInfra(tile)) return 0;
        if (GSObjectType.BuildObject(this.boundary_fence_type,
                                     Config.border_fence_view, tile)) {
            return 1;
        }
        return -1;
    } else {
        local sid = GSSign.BuildSign(tile, this.BorderSignText());
        if (GSSign.IsValidSign(sid)) return sid;
        return -1;
    }
}

// True if the marker stored under `marker` at `tile` still exists.
// The GS API does not expose per-tile object presence, so in object
// mode we trust our own `boundary_signs[tile]` dict as the source of
// truth (a player demolish gets re-placed on the next monthly tick
// when the perimeter recompute notices the gap). In legacy sign mode
// we ask GSSign directly — the engine can lose signs to user actions.
function MainGS::IsValidBoundaryMarker(tile, marker) {
    // Stage 2.4 — land AND water markers are objects in object mode
    // (border_flag / border_flag_water), so the object-mode handle test
    // covers both; sign mode asks GSSign directly.
    if (this.boundary_use_objects) return marker > 0;
    return GSSign.IsValidSign(marker);
}

// Remove a perimeter marker. In object mode we demolish the tile
// unconditionally (the engine no-ops if the object is already
// cleared). In legacy mode we remove the sign id. Both paths assume
// the caller has already entered the appropriate GSCompanyMode for
// ownership.
function MainGS::RemoveBoundaryMarker(tile, marker) {
    // Stage 2.4 — both land (border_flag) and water (border_flag_water)
    // markers are objects, removed by DemolishTile under the owner's
    // CompanyMode. No water-specific case needed.
    if (this.boundary_use_objects) {
        local ok = GSTile.DemolishTile(tile);
        if (!ok && Config.verbose_logging) {
            GSLog.Warning("[border] DemolishTile(" + tile + ") refused — " +
                          GSError.GetLastErrorString() +
                          " (marker stays on map; GS state cleared anyway)");
        }
        return ok;
    } else {
        if (GSSign.IsValidSign(marker)) return GSSign.RemoveSign(marker);
        return false;
    }
}

// Stage 2.4 (C1) — reconcile land markers against player construction.
//
// The border_flag object ships OBJ_FLAG_ANYTHING_REMOVE (engine
// Autoremove), so a player laying rail / road / a station on a marker
// tile auto-clears the flag without a manual bulldoze; legacy signs
// float above infra and never block at all. Either way the build is
// non-blocking — but the engine's auto-clear leaves our boundary_signs
// tracking stale, and a floating sign over fresh infra reads wrong.
//
// No build-intent event exists (§S2-9), so we cannot clear reactively
// on the player's build attempt. Instead we reconcile after the fact on
// the monthly territory pass: any tracked marker tile that now carries
// player infra has its marker removed (if still present) and its
// tracking dropped. The next ComputeBoundaryByOwner re-places a marker
// only if the tile is still frontier AND infra-free (PlaceBoundaryMarker
// already skips infra tiles with the 0 "skipped" code).
//
// Water flag objects are not player infra (HasPlayerInfra checks
// rail/road/station/industry, not objects), so they are not cleared by
// this pass. If a player builds a dock/lock over a water flag, the tile
// becomes a station and IS reconciled — correct, the flag is gone.
function MainGS::ReconcileMarkersOverInfra() {
    if (this.boundary_signs == null) return;
    local to_clear = [];
    foreach (t, _ in this.boundary_signs) {
        if (this.HasPlayerInfra(t)) to_clear.append(t);
    }
    foreach (t in to_clear) {
        local m = this.boundary_signs[t];
        local owner = (t in this.boundary_signs_owner)
                          ? this.boundary_signs_owner[t]
                          : this.human_company;
        {
            local cm = GSCompanyMode(owner);
            this.RemoveBoundaryMarker(t, m);
        }
        delete this.boundary_signs[t];
        if (t in this.boundary_signs_owner) delete this.boundary_signs_owner[t];
        if (t in this.pending_removal)      delete this.pending_removal[t];
    }
    if (Config.verbose_logging && to_clear.len() > 0) {
        GSLog.Info("[border] reconciled " + to_clear.len() +
                   " marker(s) off tiles that gained player infra");
    }
}

// Compute the set of boundary tiles from a claim matrix.
// A tile is on the boundary if it's claimed AND at least one of its
// 4 cardinal neighbours is NOT claimed. Returns table tile -> true.
function MainGS::ComputeBoundaryTiles(claim) {
    local map_x = GSMap.GetMapSizeX();
    local map_y = GSMap.GetMapSizeY();
    local boundary = {};
    foreach (t, _ in claim) {
        local x = GSMap.GetTileX(t);
        local y = GSMap.GetTileY(t);
        local is_boundary = false;
        // 4 cardinal neighbours. Off-map tiles count as "not claimed"
        // so an Outpost at the map edge still gets a visible border.
        local n_offsets = [[-1, 0], [1, 0], [0, -1], [0, 1]];
        foreach (off in n_offsets) {
            local nx = x + off[0];
            local ny = y + off[1];
            if (nx < 0 || ny < 0 || nx >= map_x || ny >= map_y) {
                is_boundary = true;
                break;
            }
            local nt = GSMap.GetTileIndex(nx, ny);
            if (!(nt in claim)) {
                is_boundary = true;
                break;
            }
        }
        if (is_boundary) boundary[t] <- true;
    }
    return boundary;
}

// Stage 2.0 — per-owner boundary. For each owned tile, check 4
// cardinal neighbours. If ANY neighbour has a different owner
// (neutral or foreign company), the tile is on that owner's
// boundary. Interior tiles (all 4 cardinal neighbours share the
// tile's owner) get no marker.
//
// Returns {tile -> owner_company} suitable for ApplyBoundaryByOwner.
//
// off-map neighbour counts as foreign so map-edge tiles keep their
// border markers.
function MainGS::ComputeBoundaryByOwner(ownership) {
    local map_x = GSMap.GetMapSizeX();
    local map_y = GSMap.GetMapSizeY();
    local out = {};
    local n_offsets = [[-1, 0], [1, 0], [0, -1], [0, 1]];
    // Stage 2.4 diagnostics — surface why water markers do / don't appear.
    local dbg_water_owned  = 0;   // owned tiles the engine still calls water
    local dbg_water_corner = 0;   // of those, frontier convex corners (marked)
    local dbg_water_edge   = 0;   // frontier straight edges (deliberately open)
    foreach (t, owner in ownership) {
        local x = GSMap.GetTileX(t);
        local y = GSMap.GetTileY(t);
        // Track which AXES carry a non-owned neighbour, so water frontier
        // corners can be told from straight edges (Stage 2.4 sparse-water
        // marking). x_diff = a non-owned tile to W/E; y_diff = to N/S.
        local x_diff = false;
        local y_diff = false;
        foreach (off in n_offsets) {
            local nx = x + off[0];
            local ny = y + off[1];
            local diff;
            if (nx < 0 || ny < 0 || nx >= map_x || ny >= map_y) {
                diff = true;                        // off-map = foreign
            } else {
                local nt = GSMap.GetTileIndex(nx, ny);
                local n_owner = (nt in ownership) ? ownership[nt] : -1;
                diff = (n_owner != owner);
            }
            if (diff) {
                if (off[0] != 0) x_diff = true;     // west / east
                else             y_diff = true;     // north / south
            }
        }
        local is_water = GSTile.IsWaterTile(t);
        if (is_water) dbg_water_owned++;

        if (!(x_diff || y_diff)) continue;          // interior tile

        // Stage 2.4 (2026-06-25) — water frontier markers are SPARSE.
        // A solid on-water flag object blocks ship movement, so a full
        // water perimeter would wall the owner in. Mark only convex
        // CORNERS (a non-owned neighbour on BOTH axes); straight water
        // runs and 1-wide channels (one axis only) are left open. Land
        // frontier keeps every tile — the land flag is build-through and
        // never obstructs. (Once a corner flag is placed the tile becomes
        // an object, so IsWaterTile flips false and this filter no longer
        // applies — fine, ApplyBoundaryByOwner skips already-marked tiles.)
        if (is_water) {
            if (!(x_diff && y_diff)) { dbg_water_edge++; continue; }
            dbg_water_corner++;
        }

        out[t] <- owner;
    }
    if (Config.verbose_logging) {
        GSLog.Info("[border] ComputeBoundaryByOwner: " + out.len() +
                   " boundary tile(s); water owned=" + dbg_water_owned +
                   " corners marked=" + dbg_water_corner +
                   " straight edges left open=" + dbg_water_edge +
                   "; water_flag_type=" + this.water_flag_type);
    }
    return out;
}

// Sync the on-map boundary-sign set to a freshly computed boundary.
//   - Tiles already in boundary_signs but no longer in the boundary
//     get scheduled for removal with a random 1..N week TTL.
//   - Tiles in boundary that have a pending removal get their
//     removal cancelled (the border came back to this tile).
//   - Tiles in boundary with no sign yet get a new sign placed
//     immediately, prefixed with the company's colour SCC code.
//   - If the company's primary livery colour has changed since the
//     last monthly tick, every existing sign is re-stamped.
// Stage 2.0 multi-company variant — apply boundary markers using
// per-tile owner so each tile's marker is placed in the territory's
// owning company's primary livery colour. Builds on ApplyBoundary
// (which assumes a single owner) by splitting the placement pass
// across all distinct owners and using a single combined removal
// pass for tiles no longer on any boundary.
//
// tile_to_owner is {tile -> company_id}. Tiles in this dict get
// markers placed under the matching company's CompanyMode. Tiles
// already on the boundary stay; tiles that were on the boundary but
// are no longer (existing in boundary_signs but absent from
// tile_to_owner) get scheduled for fade-out.
function MainGS::ApplyBoundaryByOwner(tile_to_owner) {
    if (tile_to_owner == null) tile_to_owner = {};

    // Group new boundary tiles by owner.
    local by_owner = {};
    foreach (t, owner in tile_to_owner) {
        if (!(owner in by_owner)) by_owner[owner] <- {};
        by_owner[owner][t] <- true;
    }
    if (Config.verbose_logging) {
        local parts = [];
        foreach (owner, dict in by_owner) parts.append("co" + owner + "=" + dict.len());
        GSLog.Info("[border] ApplyBoundaryByOwner: " + tile_to_owner.len() +
                   " boundary tiles, by_owner: [" + _Join(parts, ", ") +
                   "], existing markers=" + this.boundary_signs.len());
    }

    // Placement: per-company sub-boundary. ApplyBoundary handles the
    // placement loop, marker tracking, and CompanyMode wrapping for
    // a SINGLE owner; the removal pass inside it iterates
    // boundary_signs and schedules anything NOT in this owner's
    // boundary for removal. To avoid tearing down OTHER companies'
    // markers we temporarily extend the boundary the inner call sees
    // to the UNION of all new boundary tiles. That way only tiles
    // truly absent from the new global boundary get scheduled.
    local union_boundary = {};
    foreach (t, _ in tile_to_owner) union_boundary[t] <- true;

    // Inline placement loop (cannot reuse ApplyBoundary because its
    // removal pass would tear down other companies' markers each
    // iteration). Skip tiles already in boundary_signs UNLESS the
    // previous owner differs — in which case re-stamp under the new
    // owner's CompanyMode so the colour updates.
    foreach (owner, sub_boundary in by_owner) {
        foreach (t, _ in sub_boundary) {
            local prev_owner = (t in this.boundary_signs_owner)
                                   ? this.boundary_signs_owner[t] : -1;
            if (t in this.boundary_signs && prev_owner == owner) {
                // Same owner re-confirms — just cancel any pending fade.
                if (t in this.pending_removal) delete this.pending_removal[t];
                continue;
            }
            // Tile flipped owner. Demolish the OLD marker under the
            // OLD owner's CompanyMode (OBJ_FLAG_IRREMOVABLE on the
            // border_flag object requires owner-match to succeed)
            // then re-place under the NEW owner's CompanyMode so the
            // 2CC tint matches the new territory's company colour.
            if (t in this.boundary_signs) {
                local old_m = this.boundary_signs[t];
                {
                    local old_cm = GSCompanyMode(prev_owner);
                    this.RemoveBoundaryMarker(t, old_m);
                }
                delete this.boundary_signs[t];
            }
            // Record owner up-front so subsequent removal sweeps use
            // the correct CompanyMode even if PlaceBoundaryMarker
            // fails for this tick.
            this.boundary_signs_owner[t] <- owner;
            local cm = GSCompanyMode(owner);
            local m = this.PlaceBoundaryMarker(t);
            if (m > 0) {
                this.boundary_signs[t] <- m;
            }
        }
    }

    // After all per-owner placements, do a UNION-aware removal sweep.
    // Re-derive removal candidates: anything in boundary_signs not in
    // union_boundary.
    local max_ttl = _max(1, Config.border_sign_decay_weeks_max);
    local to_remove_now = [];
    foreach (t, sid in this.boundary_signs) {
        if (t in union_boundary) continue;
        if (t in this.pending_removal) continue;
        local ttl = GSBase.RandRange(max_ttl);
        if (ttl == 0) to_remove_now.append(t);
        else this.pending_removal[t] <- ttl;
    }
    foreach (t in to_remove_now) {
        local m = this.boundary_signs[t];
        local owner = (t in this.boundary_signs_owner)
                          ? this.boundary_signs_owner[t]
                          : this.human_company;
        local cm = GSCompanyMode(owner);
        this.RemoveBoundaryMarker(t, m);
        delete this.boundary_signs[t];
        if (t in this.boundary_signs_owner) delete this.boundary_signs_owner[t];
    }
}

function MainGS::ApplyBoundary(boundary, owner_company) {
    local text = this.BorderSignText();
    local placed    = 0;
    local revived   = 0;
    local scheduled = 0;

    // Cap TTLs at >=1 so a freshly scheduled sign never goes in the
    // same week.
    local max_ttl = _max(1, Config.border_sign_decay_weeks_max);

    // Pass 1 — PLACEMENT under owner CompanyMode.
    //
    // Signs are placed under a CompanyMode for the owner so OpenTTD
    // renders the sign text (legacy mode) or the OBJ_FLAG_2CC border
    // flag (Stage 1.8+ object mode) in that company's primary
    // colour. Colour changes from the company-window propagate
    // automatically — no re-stamp needed.
    //
    // Stage 1.8 v2: placement is scoped inside its own block so the
    // CompanyMode falls out before the REMOVAL pass below. Border
    // flags ship OBJ_FLAG_IRREMOVABLE — only deity (no CompanyMode)
    // can demolish them. If removal ran under the owner's
    // CompanyMode, IRREMOVABLE would block our own DemolishTile.
    local skipped = 0;
    {
        local cm = GSCompanyMode(owner_company);
        foreach (t, _ in boundary) {
            if (t in this.boundary_signs) {
                if (t in this.pending_removal) {
                    delete this.pending_removal[t];
                    revived++;
                }
            } else {
                local m = this.PlaceBoundaryMarker(t);
                if (m > 0) {
                    this.boundary_signs[t] <- m;
                    this.boundary_signs_owner[t] <- owner_company;
                    placed++;
                } else if (m == 0) {
                    skipped++;   // tile carries player infra; intentional skip
                }
            }
        }
    }   /* CompanyMode goes out of scope here — back to deity. */

    // Pass 2 — schedule + execute REMOVALS in deity scope.
    //
    // Tiles that used to have a marker but aren't in the new
    // boundary — schedule for fade-out. TTL is uniform over
    // 0..max_ttl-1: TTL=0 means "fade NOW in this same boundary
    // sync", giving the player an immediate cue that the border
    // has moved. On average 1 in max_ttl obsolete tiles drops
    // on the tick the border changes; the rest spread over the
    // following 1..max_ttl-1 weeks via the weekly decay pass.
    local to_remove_now = [];
    foreach (t, sid in this.boundary_signs) {
        if (t in boundary) continue;
        if (t in this.pending_removal) continue;
        local ttl = GSBase.RandRange(max_ttl); // 0..max_ttl-1
        if (ttl == 0) {
            to_remove_now.append(t);
        } else {
            this.pending_removal[t] <- ttl;
            scheduled++;
        }
    }
    // Apply the immediate-removal batch outside the foreach so we
    // aren't mutating boundary_signs while iterating it.
    //
    // Stage 1.9 fix: the earlier comment claimed "deity scope lets
    // DemolishTile bypass OBJ_FLAG_IRREMOVABLE" — that turned out
    // to be wrong. ClearTile_Object (object_cmd.cpp:544) runs
    // CheckTileOwnership which only passes when the current
    // company OWNS the tile; OWNER_DEITY never matches the flag's
    // owner so the demolish silently failed and flags stayed on
    // the map indefinitely.
    //
    // Correct path: wrap removal in the owner's CompanyMode.
    // CheckTileOwnership then passes, and OBJ_FLAG_AUTOREMOVE
    // (added to the border_flag spec in warworks.nml) makes the
    // engine skip the CannotRemove block (the check is
    // `CannotRemove && !Autoremove`, so both flags set = pass).
    local removed_now = 0;
    {
        local cm = GSCompanyMode(owner_company);
        foreach (t in to_remove_now) {
            local m = this.boundary_signs[t];
            this.RemoveBoundaryMarker(t, m);
            delete this.boundary_signs[t];
            removed_now++;
        }
    }

    // 3. Defensive sweep over stray dot-signs. Only runs in legacy
    //    sign mode — object-mode perimeters cannot leave orphan signs
    //    because the GS never placed any. Skipping the sweep also
    //    avoids a needless GSSignList scan when object mode is
    //    active.
    //
    // Older revisions of this GS placed border signs with a leading
    // SCC colour-code (e.g. "\xEE\x81\x91.") before we switched to
    // owner-coloured signs. Strip any leading SCC bytes before the
    // text comparison so those old signs are still recognised.
    local adopted = 0;
    local adopted_now = 0;
    local scanned = 0;
    local all_signs = this.boundary_use_objects ? {} : GSSignList();
    foreach (sid, _ in all_signs) {
        if (!GSSign.IsValidSign(sid)) continue;
        scanned++;
        local name = GSSign.GetName(sid);
        if (name == null) continue;
        local body = _StripLeadingSCC(name);
        if (body != Config.sign_character) continue;
        local tile = GSSign.GetLocation(sid);
        if (tile in boundary) continue;
        if (tile in this.pending_removal) continue;
        local ttl = GSBase.RandRange(max_ttl); // 0..max_ttl-1
        if (ttl == 0) {
            // Remove the stray sign on this same tick.
            GSSign.RemoveSign(sid);
            // Don't add to boundary_signs; ensure we don't leave
            // a dangling entry for this tile either.
            if (tile in this.boundary_signs) delete this.boundary_signs[tile];
            adopted_now++;
        } else {
            this.boundary_signs[tile] <- sid;
            this.pending_removal[tile] <- ttl;
            adopted++;
        }
    }

    local kind = this.boundary_use_objects ? "fence object" : "sign";
    GSLog.Info("[boundary] Border " + kind + " sync this month:");
    GSLog.Info("  - " + placed      + " new " + kind + "(s) placed");
    GSLog.Info("  - " + skipped     + " tile(s) skipped (player infra; " +
               "object mode only)");
    GSLog.Info("  - " + revived     + " " + kind + "(s) revived (border returned)");
    GSLog.Info("  - " + removed_now + " " + kind + "(s) removed immediately " +
               "(TTL=0 — instant fade cue)");
    GSLog.Info("  - " + scheduled   + " " + kind + "(s) scheduled for fade-out");
    GSLog.Info("  - defensive sweep: scanned " + scanned +
               " sign(s) on the map, adopted " + adopted +
               ", removed-now " + adopted_now);
    GSLog.Info("  - " + this.boundary_signs.len() +
               " " + kind + "(s) currently on the map " +
               "(" + this.pending_removal.len() + " pending fade-out)");
}

// Weekly tick: decrement pending TTLs and remove signs whose TTL has
// hit zero. Called from the main day-loop when a game-week has
// passed since the last decay run.
function MainGS::ApplyBorderDecay() {
    if (this.pending_removal == null || this.pending_removal.len() == 0) {
        return;
    }
    // Both modes need the owner's CompanyMode for removal:
    //   - Legacy sign mode: GSSign.IsValidSign / RemoveSign only
    //     succeed for the owning company.
    //   - Object mode: ClearTile_Object runs CheckTileOwnership
    //     which only passes for the owning company; the OBJECT
    //     also carries OBJ_FLAG_AUTOREMOVE so the engine's
    //     CannotRemove gate (`CannotRemove && !Autoremove`)
    //     skips. The Stage 1.8 v2 deity-scope path was wrong
    //     (silently failed CheckTileOwnership) — fixed Stage 1.9.
    local removed = 0;
    local to_finish = [];
    foreach (t, ttl in this.pending_removal) {
        local new_ttl = ttl - 1;
        if (new_ttl <= 0) {
            to_finish.append(t);
        } else {
            this.pending_removal[t] = new_ttl;
        }
    }
    foreach (t in to_finish) {
        if (t in this.boundary_signs) {
            local m = this.boundary_signs[t];
            local owner = (t in this.boundary_signs_owner)
                              ? this.boundary_signs_owner[t]
                              : this.human_company;
            local cm = GSCompanyMode(owner);
            this.RemoveBoundaryMarker(t, m);
            delete this.boundary_signs[t];
            if (t in this.boundary_signs_owner) delete this.boundary_signs_owner[t];
            removed++;
        }
        delete this.pending_removal[t];
    }
    if (removed > 0) {
        local kind = this.boundary_use_objects ? "fence" : "sign";
        GSLog.Info("[decay] Weekly " + kind + " decay: " + removed +
                   " " + kind + "(s) faded out; " +
                   this.pending_removal.len() + " still pending.");
    }
}

function MainGS::LogOutpostInventory(outposts, in_grace) {
    local n = outposts.list.len();
    if (n == 0) {
        GSLog.Info("[inventory] No Outposts on the map.");
        return;
    }
    local cap = Config.defense_cap_units;
    GSLog.Info("[inventory] " + n + " Outpost(s) on the map " +
               "(cap = " + cap + ", P = " + Config.radius_plateau_P +
               (in_grace ? ", GRACE active — radius pinned at max" : "") + "):");
    foreach (op in outposts.list) {
        local cx  = GSMap.GetTileX(op.claim_centre);
        local cy  = GSMap.GetTileY(op.claim_centre);
        local pct = (cap > 0 ? (op.stockpile * 100) / cap : 0);
        // altitude_bonus may be 0 even when altitude_level > 0 if
        // the Outpost is starved — print both so the gating is
        // visible in the log.
        GSLog.Info("  - Outpost #" + op.id +
                   " at (" + cx + "," + cy + ")" +
                   " stockpile=" + op.stockpile + "/" + cap +
                   " (" + pct + "%)" +
                   " def_component=" + op.defensive_component +
                   " off_component=" + op.offensive_component +
                   " (troops_this_month=" + op.troops_this_month +
                   " ->next=" + op.offense_next_month + ")" +
                   " altitude_level=" + op.altitude_level +
                   " (+" + op.altitude_bonus + ")" +
                   " def_mult=" + op.defense_multiplier +
                   " off_mult=" + op.offense_multiplier +
                   " radius=" + op.radius);
    }
}

// BuildClaimMatrix was removed 2026-06-13. The single-bool, r>0-only
// `claim` it produced was a parallel record to the M2 ownership_matrix
// (concept §S2-2) and let an empty outpost's sticky-retained
// territory get demolished by ScanAndDemolish post-grace (backlog
// #100). Callers now consult `ownership_matrix` directly. The
// per-tile geometry that BuildClaimMatrix did is now baked into
// BuildPerCompanyClaims + ApplyM2Transitions, which write the master.

