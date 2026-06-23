/*
 * combat.nut — Stage 2.0B per-domain module.
 *
 * Stage 2.0 §S2-3a pulse pipeline: eligible-enemy pick, damage formula, drain-signal emit + reset.
 *
 * Pure refactor: every method below was lifted verbatim from
 * mod/gs/main.nut. See design/stage2.0b_tasks.md.
 */


// Stage 2.0 §S2-3 / Phase 3 — pulse damage formula.
//
//   damage = min(int(t_alloc * k / d), t_alloc / 2)
//
// Integer math; truncate toward zero (Squirrel `/` on ints is C-style
// truncation, which is what the formula spec requires). Returns 0 for
// t_alloc <= 0 or d <= 0 (d=0 is the attacker hitting itself; caller
// is expected to filter, but defend in depth).
//
// Examples (k=10):
//   t=200, d=5  -> min(400, 100) = 100  (cap binds)
//   t=200, d=20 -> min(100, 100) = 100  (break-even)
//   t=200, d=40 -> min( 50, 100) =  50  (formula binds)
//   t=200, d=100-> min( 20, 100) =  20
//   t=0,   d=5  -> 0
function MainGS::ComputePulseDamage(t_alloc, d) {
    if (t_alloc <= 0 || d <= 0) return 0;
    local raw = (t_alloc * Config.pulse_constant_k) / d;
    local cap = t_alloc / 2;
    return (raw < cap) ? raw : cap;
}

// Stage 2.0 Phase 2 helper — pick the nearest candidate from a
// pre-filtered list, with deterministic id-tiebreak.
//
//   atk_centre : tile index of the attacker's claim_centre.
//   candidates : array of { id, centre } dicts (centre = tile index).
//                Caller is responsible for ALL eligibility filtering
//                (own/enemy, stockpile, range cap, etc.). This helper
//                is pure geometry.
//
// Returns the id of the nearest candidate (Chebyshev), with the
// LOWEST industry id winning a distance tie. Returns -1 on empty.
//
// Extracted from FindNearestEligibleEnemy so Phase 2 tests can
// exercise geometry/tie-break with synthetic data, no real Outposts
// required.
function MainGS::PickNearestFromCandidates(atk_centre, candidates) {
    if (candidates == null || candidates.len() == 0) return -1;
    local ax = GSMap.GetTileX(atk_centre);
    local ay = GSMap.GetTileY(atk_centre);
    local best_id   = -1;
    local best_dist = 0;
    foreach (c in candidates) {
        local tx = GSMap.GetTileX(c.centre);
        local ty = GSMap.GetTileY(c.centre);
        local ddx = ax - tx; if (ddx < 0) ddx = -ddx;
        local ddy = ay - ty; if (ddy < 0) ddy = -ddy;
        local d = (ddx > ddy) ? ddx : ddy;
        if (best_id == -1 || d < best_dist ||
            (d == best_dist && c.id < best_id)) {
            best_id   = c.id;
            best_dist = d;
        }
    }
    return best_id;
}

// Stage 2.0 §S2-3 / Phase 2 — pick the nearest eligible enemy Outpost
// for the attacker referenced by attacker_iid, using the auto-target
// "nearest" mode (the only mode in scope for 2.0).
//
// Eligibility filters (intersected — ALL must hold):
//   - target's owner is not the attacker's owner ("enemy"); owner -1
//     is "no resolved owner" — never targeted, attacker also never
//     fires.
//   - target's industry type is Outpost.
//   - target's MATE stockpile is strictly > 0 (pre-pulse "alive" rule).
//   - Chebyshev distance(attacker_centre, target_centre) <=
//     Config.pulse_auto_range.
//
// Tie-break (delegated to PickNearestFromCandidates): among candidates
// at the same minimum distance, the one with the LOWEST industry id
// wins. Deterministic, replay-safe, no RNG state consumed (user
// design call 2026-06-04).
//
// Returns the chosen target's industry id, or -1 if no eligible
// target exists.
// Defence-MATE stockpile of an Outpost. Overridable seam so targeting
// tests can mark a candidate eligible without a real cargo rig (the
// engine has no script-side stockpile writer). Production reads the
// live engine buffer. Mirrors the _MateDeliveredBy seam.
function MainGS::_OutpostStock(industry_id) {
    return GSIndustry.GetStockpiledCargo(industry_id, this.defense_cargo);
}

function MainGS::FindNearestEligibleEnemy(attacker_iid) {
    if (this.outpost_type == -1 || this.defense_cargo == -1) return -1;
    if (!GSIndustry.IsValidIndustry(attacker_iid))           return -1;

    // Stage 2.3d (§6 #11) — pulses fire from the LOGICAL owner. A
    // captured Outpost attacks on behalf of its captor and treats the
    // captor's enemies (not the founder's) as targets. LogicalOwner
    // falls back to OutpostOwner for never-captured Outposts, so this is
    // identity-preserving in the common case.
    local attacker_owner = this.LogicalOwner(attacker_iid);
    if (attacker_owner == -1) return -1;

    local atk_centre = this.OutpostClaimCentre(attacker_iid);
    if (atk_centre == GSMap.TILE_INVALID) return -1;
    local ax = GSMap.GetTileX(atk_centre);
    local ay = GSMap.GetTileY(atk_centre);
    local range = Config.pulse_auto_range;

    local candidates = [];
    local all = GSIndustryList();
    foreach (iid, _ in all) {
        if (iid == attacker_iid) continue;
        if (GSIndustry.GetIndustryType(iid) != this.outpost_type) continue;
        local tgt_owner = this.LogicalOwner(iid);
        if (tgt_owner == attacker_owner) continue;   // same captor → friendly
        if (tgt_owner == -1) continue;

        local stock = this._OutpostStock(iid);
        if (stock <= 0) continue;

        local tgt_centre = this.OutpostClaimCentre(iid);
        if (tgt_centre == GSMap.TILE_INVALID) continue;
        local tx = GSMap.GetTileX(tgt_centre);
        local ty = GSMap.GetTileY(tgt_centre);
        local ddx = ax - tx; if (ddx < 0) ddx = -ddx;
        local ddy = ay - ty; if (ddy < 0) ddy = -ddy;
        local d = (ddx > ddy) ? ddx : ddy;
        if (d > range) continue;

        candidates.append({ id = iid, centre = tgt_centre });
    }
    return this.PickNearestFromCandidates(atk_centre, candidates);
}

// Stage 2.0 §S2-4 steps 2-3 — pulse pipeline.
//
// For each Outpost A:
//   1. Pick A's target via FindNearestEligibleEnemy(A.id).
//   2. Compute damage = ComputePulseDamage(MATE_delivered_to_A, d).
//   3. Accumulate into pending[target_id].
// Once every attacker has been processed, apply ALL pending damages
// to defenders' stockpiles in one pass (clamp at 0, against the
// PRE-pulse stockpile value to honour §S2-4 step 3 simultaneity).
//
// Reads MATE_delivered from outposts.list[i].mate_delivered (mirror
// of outpost_mate_in[iid]), populated upstream by
// PollOutpostMateDeliveries. Stockpile READS go through
// GetStockpiledCargo on the pre-pulse engine state; stockpile WRITES
// go through GSIndustry.SetStockpiledCargo (the Stage 2 engine-patch
// API added in src/script/api/script_industry.{hpp,cpp}). The setter
// is deity-only; deity is the default GS scope so no GSCompanyMode
// switch is needed here.
//
// Determinism: the iteration order over outposts.list is the order
// GatherOutposts returned it, which is the natural iteration order
// of GSIndustryList — stable for a given save. Pending-damage map is
// keyed by integer iid; the apply pass iterates that map. Squirrel
// table iteration order is insertion order, which is deterministic
// within a single run.
function MainGS::RunPulsePipeline(outposts) {
    local pending  = {};   // target_iid -> total inbound damage units
    local dealt    = {};   // attacker_iid -> total outgoing damage units
    local fire_log = [];   // [{atk, tgt, d, dmg}] for the log line
    foreach (op in outposts.list) {
        // 2026-06-10 design call: TRPS (Troops) is the pulse fuel,
        // not MATE. MATE stockpile > 0 is a separate "alive" gate —
        // an outpost with no garrison cannot project damage.
        local t_alloc = ("troops_this_month" in op) ? op.troops_this_month : 0;
        if (t_alloc <= 0) continue;
        // Alive gate: attacker must have positive MATE stockpile.
        local atk_stock = ("stockpile" in op)
                              ? op.stockpile
                              : GSIndustry.GetStockpiledCargo(op.id, this.defense_cargo);
        if (atk_stock <= 0) continue;
        local target = this.FindNearestEligibleEnemy(op.id);
        if (target == -1) continue;
        // Chebyshev distance attacker_centre -> target_centre.
        local atk_centre = ("claim_centre" in op) ? op.claim_centre
                                                  : this.OutpostClaimCentre(op.id);
        local tgt_centre = this.OutpostClaimCentre(target);
        local ax = GSMap.GetTileX(atk_centre);
        local ay = GSMap.GetTileY(atk_centre);
        local tx = GSMap.GetTileX(tgt_centre);
        local ty = GSMap.GetTileY(tgt_centre);
        local ddx = ax - tx; if (ddx < 0) ddx = -ddx;
        local ddy = ay - ty; if (ddy < 0) ddy = -ddy;
        local d = (ddx > ddy) ? ddx : ddy;

        local dmg = this.ComputePulseDamage(t_alloc, d);
        if (dmg <= 0) continue;
        local prior = (target in pending) ? pending[target] : 0;
        pending[target] <- prior + dmg;
        fire_log.append({ atk = op.id, tgt = target, d = d, dmg = dmg, atk_id = op.id });
    }

    // Cap each defender's TOTAL pending damage at its pre-pulse
    // stockpile — anything above is wasted per §S2-3 ("Damage capped
    // at defender's CURRENT (pre-pulse) stockpile, excess wasted").
    // This is the value displayed as Damage received.
    local applied_per_target = {};   // target_iid -> applied damage
    foreach (tgt_iid, raw_dmg in pending) {
        applied_per_target[tgt_iid] <- this.CapDamageAgainstStockpile(tgt_iid, raw_dmg);
    }

    // Attribute the CAPPED damage back to each attacker proportional
    // to its share of the raw damage on each target. Then snapshot
    // dealt + received per Outpost for SyncDamageText.
    local applied_dealt = {};
    foreach (row in fire_log) {
        local tgt = row.tgt;
        local cap = (tgt in applied_per_target) ? applied_per_target[tgt] : 0;
        local raw = pending[tgt];
        local share = (raw > 0) ? (row.dmg * cap) / raw : 0;
        local prior = (row.atk_id in applied_dealt) ? applied_dealt[row.atk_id] : 0;
        applied_dealt[row.atk_id] <- prior + share;
    }

    // Reset EVERY known Outpost's counters to 0 then fill in this
    // month's actuals. Resetting all known ids (not just outposts.list)
    // covers Outposts removed from the live set since last month.
    foreach (iid, _ in this.outpost_dmg_dealt_lm) {
        this.outpost_dmg_dealt_lm[iid] = 0;
    }
    foreach (iid, _ in this.outpost_dmg_received_lm) {
        this.outpost_dmg_received_lm[iid] = 0;
    }
    foreach (op in outposts.list) {
        this.outpost_dmg_dealt_lm[op.id]    <- (op.id in applied_dealt)
                                                  ? applied_dealt[op.id] : 0;
        this.outpost_dmg_received_lm[op.id] <- (op.id in applied_per_target)
                                                  ? applied_per_target[op.id] : 0;
    }

    // Apply phase — §S2-3a signal-based drain.
    //
    // For each defender with positive pending damage, encode the
    // damage amount as a production_level signal:
    //
    //     signal = 4 + min(124, ceil(damage / drain_quantum_mate))
    //
    // The signal range 5..128 covers 9..1116 MATE per pulse with
    // drain_quantum_mate = 9. SetProductionLevel(iid, signal) marks
    // each defender simultaneously. We then sleep drain_sleep_ticks
    // (>= one 256-tick produce callback fire) so the Outpost NewGRF's
    // periodic callback observes the new prod_level, computes the
    // drain via (prod_level - 4) * 9, calls subtract_input(MATE)
    // (engine-clamped at the pre-pulse stockpile), and records the
    // signal in perm 0x04. After sleep we reset prod_level to 4 on
    // every touched defender so the next month's signal landing is
    // detectable (current != last_drain_signal at signal time).
    //
    // The simultaneity from §S2-4 step 3 is preserved by computing
    // ALL pulses against pre-pulse GetStockpiledCargo above, then
    // raising every defender's signal before sleeping.
    local touched = [];
    foreach (tgt_iid, dmg in pending) {
        if (!GSIndustry.IsValidIndustry(tgt_iid)) continue;
        if (dmg <= 0) continue;
        local steps = (dmg + Config.drain_quantum_mate - 1) / Config.drain_quantum_mate;
        if (steps < 1)   steps = 1;
        if (steps > 124) steps = 124;
        local signal = 4 + steps;
        if (GSIndustry.SetProductionLevel(tgt_iid, signal, false, null)) {
            touched.append(tgt_iid);
        } else {
            GSLog.Warning("[pulse] SetProductionLevel(#" + tgt_iid +
                          ", " + signal + ") refused — " +
                          GSError.GetLastErrorString());
        }
    }

    if (touched.len() > 0) {
        GSController.Sleep(Config.drain_sleep_ticks);
        foreach (tgt_iid in touched) {
            if (!GSIndustry.IsValidIndustry(tgt_iid)) continue;
            GSIndustry.SetProductionLevel(tgt_iid, 4, false, null);
        }
    }

    if (Config.verbose_logging) {
        GSLog.Info("[pulse] " + fire_log.len() + " pulse(s) fired, " +
                   touched.len() + " defender(s) signalled for drain");
        foreach (row in fire_log) {
            GSLog.Info("  - Outpost #" + row.atk + " -> #" + row.tgt +
                       " d=" + row.d + " dmg=" + row.dmg + " MATE");
        }
    }
}

// Stage 2.0 §S2-4 step 1 — per-Outpost monthly MATE delivery tally.
//
// For each Outpost, queries GSCargoMonitor.GetIndustryDeliveryAmount
// (owner, MATE, iid, keep_monitoring=true) to read the count of MATE
// units delivered to the Outpost since the previous poll. The
// keep_monitoring=true resets the window on each call, so the next
// month sees only the next month's deliveries — same one-month-
// rolling semantics as the Stage 1 Troops poll in GatherOutposts.
//
// Owner resolution goes through OutpostOwner(iid); Outposts whose
// owner is -1 (unresolved) get tallied as 0 and skipped — the
// cargo-monitor API is per-company and there's no useful query to
// make. This is consistent with how the Troops poll is gated on
// human_company != -1.
//
// Side effects:
//   - Writes outpost_mate_in[iid] = delivered (0 for unowned).
//   - Mutates each entry of outposts.list to set
//     entry.mate_delivered = the same value, so downstream pulse
//     code can read it without a second dict lookup.
//
// This is the only place that polls the MATE delivery monitor. The
// existing GatherOutposts already reads MATE *stockpile* via
// GSIndustry.GetStockpiledCargo — that's a separate read (stockpile
// is the integral; deliveries is the per-month delta) and the two
// are not interchangeable.
// MATE units delivered to `industry_id` by `company` since the last
// poll. keep_monitoring=true resets that company's per-industry window.
// Pulled out as an overridable seam so scenario tests can inject
// synthetic per-company deliveries without a real cargo rig (the engine
// cargo monitor has no script-side writer). Mirrors the _PushDamageText
// seam used by SyncDamageText.
function MainGS::_MateDeliveredBy(company, industry_id) {
    return GSCargoMonitor.GetIndustryDeliveryAmount(
        company, this.defense_cargo, industry_id, true);
}

function MainGS::PollOutpostMateDeliveries(outposts) {
    if (this.defense_cargo == -1) {
        // MATE cargo not yet resolved. ProcessMonthEnd already guards
        // this case, but defend in depth.
        return;
    }
    local total       = 0;
    local with_owner  = 0;
    foreach (op in outposts.list) {
        // Stage 2.3d (§6 #11) — deliveries are credited to the LOGICAL
        // owner only. The monitor is per-company, so reading just the
        // logical owner's window is the whole filter: any other
        // company's MATE is never queried and so never enters the GS
        // tally (outpost_mate_in). This replaces the pre-2.3d read that
        // keyed on OutpostOwner — for a captured Outpost the credit now
        // follows the captor.
        //
        // NOT enforced here: "no stockpile refill" for foreign
        // deliveries. The defence stockpile the radius reads is the
        // NewGRF's engine-filled incoming_cargo_waiting(MATE) buffer,
        // and the only GS lever to reduce it is the quantised pulse
        // signal-drain (SetStockpiledCargo does not exist in the engine
        // fork). Per the 2026-06-22 design call this is deliberately
        // IGNORED: an enemy who keeps railing MATE into an Outpost they
        // have already lost is feeding the captor at their own expense —
        // a rare, self-inflicted situation, not worth a monthly drain
        // pass. See design/stage2.3d_notes.md.
        local logical = this.LogicalOwner(op.id);
        local delivered = 0;
        if (logical != -1) {
            delivered = this._MateDeliveredBy(logical, op.id);
            if (delivered < 0) delivered = 0;
            with_owner++;
        }
        this.outpost_mate_in[op.id] <- delivered;
        op.mate_delivered <- delivered;
        total += delivered;
    }
    if (Config.verbose_logging) {
        GSLog.Info("[pulse/mate-in] " + outposts.list.len() +
                   " Outpost(s) polled (" + with_owner + " with owner), " +
                   "logical-owner MATE delivered=" + total);
    }
}
