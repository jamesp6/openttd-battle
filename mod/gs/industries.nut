/*
 * industries.nut — Stage 2.0B per-domain module.
 *
 * Industry funding, raw-producer pinning, Outpost build cost & free-quota, refund + wreck, find-by-name / by-cargo helpers, terraform-budget cfg, industry-news suppression bridge.
 *
 * Pure refactor: every method below was lifted verbatim from
 * mod/gs/main.nut. See design/stage2.0b_tasks.md.
 */


// --- events ---------------------------------------------------------

function MainGS::EnableMultipleIndustryPerTown() {
    local key = "economy.multiple_industry_per_town";
    if (!GSGameSettings.IsValid(key)) {
        GSLog.Warning("[setup] Game setting '" + key + "' not recognised by " +
                      "this OpenTTD build; cannot auto-enable. Player may need " +
                      "to enable it manually from Advanced Settings if multiple " +
                      "Outposts per town are wanted.");
        return;
    }
    local cur = GSGameSettings.GetValue(key);
    GSLog.Info("[setup] Game setting '" + key + "' was " + cur);
    if (cur == 1) {
        GSLog.Info("        Already enabled — no change.");
        return;
    }
    if (GSGameSettings.SetValue(key, 1)) {
        GSLog.Info("        Forced to 1 (enabled) so the player can place");
        GSLog.Info("        multiple Outposts in the same town.");
    } else {
        GSLog.Warning("        SetValue refused. Player may need to enable " +
                      "the setting manually in Advanced Settings.");
    }
}

// Allow the GS to found towns (needed for FoundCornerTown). 2 = allowed
// with custom layout.
function MainGS::EnableFoundTown() {
    local key = "economy.found_town";
    if (!GSGameSettings.IsValid(key)) {
        GSLog.Warning("[setup] Game setting '" + key + "' not recognised.");
        return;
    }
    if (GSGameSettings.GetValue(key) >= 1) {
        GSLog.Info("[setup] found_town already enabled.");
        return;
    }
    if (GSGameSettings.SetValue(key, 2)) {
        GSLog.Info("[setup] found_town enabled (2 = custom layout).");
    } else {
        GSLog.Warning("[setup] Could not enable found_town.");
    }
}

// ════════════════════════════════════════════════════════════════
// Raw-industry construction setting (production — Phase 5 support).
//
// The post-gen resource-coverage pass (EnsureResourceCoverage) funds
// missing vanilla raw industries via GSIndustry.BuildIndustry on a
// chosen tile. That requires the engine setting that allows raw
// (primary) industries to be built at a picked location:
//   0 = None        (no raw-industry construction)
//   1 = As other industries (build at a chosen tile — what we need)
//   2 = Prospecting (build triggers a RANDOM placement)
// We force 1 so coverage industries land where the GS chooses, not
// at a random prospect spot.
// ════════════════════════════════════════════════════════════════
function MainGS::EnableRawIndustryConstruction() {
    local key = "construction.raw_industry_construction";
    if (!GSGameSettings.IsValid(key)) {
        GSLog.Warning("[setup] Game setting '" + key + "' not recognised; " +
                      "GS raw-resource coverage may fail to fund missing " +
                      "industries. Set it to 'as other industries' manually.");
        return;
    }
    local cur = GSGameSettings.GetValue(key);
    GSLog.Info("[setup] Game setting '" + key + "' was " + cur);
    if (cur == 1) {
        GSLog.Info("        Already 'as other industries' — no change.");
        return;
    }
    if (GSGameSettings.SetValue(key, 1)) {
        GSLog.Info("        Forced to 1 ('as other industries') so the GS can " +
                   "fund coverage industries at chosen tiles.");
    } else {
        GSLog.Warning("        SetValue refused. Set it manually from Advanced " +
                      "Settings ('as other industries').");
    }
}

// --- Stage 1.3: build cost, terraform budget, demolition ----------

// Effective Outpost build cost for the active mode. "production" =
// the configured baseline (£500k by Stage 1.10); anything else
// (default "testing") is free. Stage 2.2B (backlog #134, 2026-06-17)
// reverted cost authority to the ENGINE: NewGRF
// fund_cost_multiplier = 128 → engine charges exactly 500_000 base
// units year-0 + inflates over time. This helper is now a design-
// value reference only — kept for tests / docs that compare against
// the year-0 figure. HandleIndustryOpen no longer calls it for the
// actual charge.
function MainGS::OutpostBuildCost() {
    if (Config.outpost_cost_mode == "production") {
        return Config.outpost_build_cost_production;
    }
    return 0;
}

// Fires on ScriptEventIndustryOpen for every industry. We only care
// about Outposts of the player company: charge the build cost (the
// NewGRF dialog is free; the GS is the sole cost authority). Labels
// and signs are still drawn by the monthly Gather/Sync pass — no GS
// polling for build completion (the Outpost is functional the moment
// the engine finishes its build animation).
//
// Stage 1.10 gating order (do these BEFORE the cost / first-facility
// machinery below):
//   - Phase 2: hard-block any player-funded industry while the funder
//     has no HQ — refund + best-effort demolish + news.
//   - Phase 5: raw producers (Coal Mine etc.) cannot be player-funded
//     at all — refund + best-effort demolish + news. World gen +
//     EnsureResourceCoverage still spawn them (those are GS-owned).
//
// (The Stage 1.10 planning session also explored a "first Outpost
// within 10 tiles of the HQ" gate paired with GS-injected MATE
// supply. Both were ABANDONED 2026-06-01 because the supply-cut
// interaction with HQ relocation was clumsy. The 10-tile rule was
// re-aimed at HQ-from-corner — enforced in PollHQRelocationFor and
// BeginRelocation rather than here.)
function MainGS::HandleIndustryOpen(industry_id) {
    if (this.outpost_type == -1) {
        this.outpost_type = this.FindOutpostType();
    }
    if (!GSIndustry.IsValidIndustry(industry_id)) return;

    // GS-funded industries (resource coverage + corner setup) carry an
    // entry in this.gs_funded_industries. Skip every gate for them so
    // the GS does not demolish its own spawns.
    local gs_owned = (this.gs_funded_industries != null &&
                      industry_id in this.gs_funded_industries);

    // Resolve the vanilla raw-producer type ids on first call after
    // industry types are loaded (cached thereafter).
    this.ResolveRawIndustryTypes();

    if (!gs_owned) {
        local itype_g = GSIndustry.GetIndustryType(industry_id);
        local owner_g = this.OutpostOwner(industry_id);

        // Phase 5 — refuse player-funded raw producers. Refund the
        // build cost; engine refuses to demolish the industry tile
        // so the building stays standing. News fires once per
        // company (flag in pre_hq_raw_warning_sent).
        if (this.raw_industry_types != null &&
            itype_g in this.raw_industry_types) {
            local nm = GSIndustryType.GetName(itype_g);
            GSLog.Info("[gate/raw] Player funded raw producer '" + nm +
                       "' (#" + industry_id + ") — refunded.");
            if (this.pre_hq_raw_warning_sent == null) {
                this.pre_hq_raw_warning_sent = {};
            }
            local txt = null;
            if (owner_g != -1 && !(owner_g in this.pre_hq_raw_warning_sent)) {
                this.pre_hq_raw_warning_sent[owner_g] <- true;
                txt = "Raw producers (Coal Mine, Oil Wells/Rig, Iron Ore " +
                      "Mine, Farm, Forest, Power Station) cannot be funded " +
                      "directly. They appear via world generation; you can " +
                      "only TRANSPORT from existing ones. Cost refunded.";
            }
            this.RefundIndustryFunding(industry_id, owner_g, txt);
            return;
        }

        // Phase 2 — HQ-first gate. Refund + one-shot news. The engine
        // refuses to demolish the industry tile so the building
        // stays standing; the cash refund + low starter is the real
        // enforcement.
        if (owner_g != -1 && !this.HasHQ(owner_g)) {
            GSLog.Info("[gate/hq] Player funded industry #" + industry_id +
                       " before placing HQ — refunded.");
            if (this.pre_hq_industry_warning_sent == null) {
                this.pre_hq_industry_warning_sent = {};
            }
            local txt = null;
            if (!(owner_g in this.pre_hq_industry_warning_sent)) {
                this.pre_hq_industry_warning_sent[owner_g] <- true;
                txt = "Build your headquarters before funding industries. " +
                      "Cost refunded.";
            }
            this.RefundIndustryFunding(industry_id, owner_g, txt);
            return;
        }
    }

    // Munitions Works / Barracks pricing (Stage 1.6 model, refined 1.7):
    // the NewGRF fund_cost_multiplier makes the ENGINE charge ~£500k at
    // the fund dialog (so the dialog + shift-click show the real price).
    // Concept §11 "first of each type is free" is preserved by REFUNDING
    // the first facility of each type. For 2nd+ the engine's charge
    // stands as-is — no GS true-up to a round £500k design value; the
    // small (~£976) integer-floor remainder from
    // (_price[BuildIndustry] * 171) >> 8 is left on the player's bill
    // (manual playtest feedback: do not refund the excess).
    local itype = GSIndustry.GetIndustryType(industry_id);
    local mw_type = this.FindIndustryTypeByName("Munitions Works");
    local bk_type = this.FindIndustryTypeByName("Barracks");
    if (itype == mw_type || itype == bk_type) {
        if (this.facility_count == null) this.facility_count = {};
        local label = (itype == mw_type) ? "Munitions Works" : "Barracks";
        local key   = this.human_company + ":" + (itype == mw_type ? "M" : "B");
        local n = (key in this.facility_count) ? this.facility_count[key] : 0;
        this.facility_count[key] <- n + 1;
        local tile = GSIndustry.GetLocation(industry_id);
        local engine_cost = GSIndustryType.GetConstructionCost(itype);
        if (this.human_company != -1) {
            if (n == 0) {
                GSCompany.ChangeBankBalance(this.human_company,
                    engine_cost, GSCompany.EXPENSES_CONSTRUCTION, tile);
                GSLog.Info("[event] First " + label + " #" + industry_id +
                           " — free (refunded engine charge £" + engine_cost + ").");
            } else {
                GSLog.Info("[event] " + label + " #" + industry_id + " (#" + (n + 1) +
                           " for company) — net £" + engine_cost +
                           " (engine charge, no true-up).");
            }
        }
        return;   // facilities handled; not an Outpost
    }

    if (itype != this.outpost_type) return;

    local owner = this.OutpostOwner(industry_id);
    if (owner == -1) return;

    local tile = GSIndustry.GetLocation(industry_id);

    // V1.13 §4 port (Stage 2.2B, 2026-06-18): inline refund stripped
    // from this branch. Refunds are now driven by
    // ReconcileOutpostRefunds() which scans GSIndustryList from
    // scratch every Tick + on every Outpost-open event, computes the
    // shortfall vs Config.outpost_free_count per owner, and credits
    // the difference. Burst-funding races where ET_INDUSTRY_OPEN
    // coalesces or arrives out-of-order no longer skip refunds —
    // the reconciler always converges to "min(alive, free_quota)
    // refunds paid per company".
    local engine_cost = GSIndustryType.GetConstructionCost(itype);
    GSLog.Info("");
    GSLog.Info("[event] Outpost funded — industry #" + industry_id +
               " at tile " + tile + " (engine_cost=" + engine_cost +
               "). Refund decision deferred to reconciler.");

    // Stage 2.2 Phase 3 — seed the per-Outpost audit row at first
    // sight. Founder = the company that funded the Outpost (owner at
    // event time). EnsureAudit no-ops if already recorded.
    this.EnsureAudit(industry_id, owner);

    // Stage 2.2 Phase 5 — foreign-Outpost fine (concept §S2-7). If the
    // territory at the Outpost's footprint centre is owned by a
    // DIFFERENT company at the moment of placement, charge the founder
    // an additional 1× engine fund cost as the §S2-7 penalty and fire
    // a one-shot news item. Neutral / un-claimed ground does NOT
    // trigger the fine. The captured Outpost itself stands; the
    // territory-owner stays whoever owns the tile (M2 transitions in
    // ProcessMonthEnd decide whether the new Outpost's claim later
    // flips the tile).
    {
        local centre_tile = this.OutpostClaimCentre(industry_id);
        // Stage 2.2B (backlog #134, 2026-06-17) — scale fine by
        // engine_cost again. With fund_cost_multiplier=128 the
        // engine charges ~500k year-0 and inflates over time; the
        // fine inherits the same inflation curve.
        local fine = this.ForeignOutpostFineAmount(centre_tile, owner, engine_cost);
        if (fine > 0) {
            local terr_owner = this.ownership_matrix[centre_tile];
            GSCompany.ChangeBankBalance(owner, -fine,
                GSCompany.EXPENSES_CONSTRUCTION, tile);
            GSLog.Info("        Foreign-territory fine: tile owned by " +
                       "company " + terr_owner + " — \xC2\xA3" + fine +
                       " charged to founder (company " + owner + ").");
            // Stage 2.2B (backlog #119) — drop hardcoded £; engine
            // bank-balance UI shows the deducted amount in the
            // player's chosen currency alongside this news entry.
            GSNews.Create(GSNews.NT_GENERAL,
                "Outpost founded on enemy ground — penalty charged " +
                "(see your bank balance).",
                owner, GSNews.NR_TILE, tile);
        }
    }

    this.EnsureNoClosure(industry_id);

    // V1.13 §4 port — reconcile refunds NOW so burst-fund events
    // settle into the per-owner free-quota credit before the next
    // event fires. Reconciler is idempotent + cheap (O(industries)
    // per call).
    this.ReconcileOutpostRefunds();

    /* Stage 1.8 (2026-05-30): compound-fence ring around the
     * 3×3 was tried + reverted per playtest. The chain-link
     * panels on the 1-tile-out ring read as "messy clutter"
     * rather than "fenced compound". Storage-display redesign
     * (materiel/troops on perimeter tiles) is the new direction
     * — see design/art_notes.md "Outpost storage display" and
     * design/stage1.9_tasks.md Phase 1/2. Future fence work, if
     * any, will likely use the auz_fence_* sprites inline on
     * perimeter tiles via multi-building spritelayouts rather
     * than the GS-ring approach. */
}

// Prevent engine auto-closure on an Outpost. A Processing industry
// that never produces a cargo trips the "abandoned" closure path
// after PROCESSING_INDUSTRY_ABANDONMENT_YEARS (=5) economy years
// (industry_cmd.cpp ChangeIndustryProduction, ~line 2995): the gate
// is `year - last_prod_year >= 5`, and last_prod_year only advances
// on nonzero PRODUCED cargo. The Outpost only accepts Materiel and
// produces nothing, so the gate opens regardless of how well it is
// supplied, after which a per-month random roll can close it.
// INDCTL_NO_CLOSURE is the engine's purpose-built switch to disable
// that.
//
// Idempotent: re-asserting the flag is harmless, so this is called
// both on ScriptEventIndustryOpen (new Outposts) AND on first-sight
// in the monthly label pass (covers Outposts loaded from a save or
// otherwise present before the open-event was seen).
//
// SetControlFlags is deity-only — MUST be called OUTSIDE any
// GSCompanyMode. All callers honour that.
// V1.13 §4 port (Stage 2.2B, 2026-06-18) — authoritative free-quota
// refund pass. Scans GSIndustryList for every live Outpost, tallies
// per owner, and credits the shortfall between
// min(monotonic_max_seen, Config.outpost_free_count) refunds owed
// and outpost_refunded[owner] refunds already paid. Side-by-side
// with HandleIndustryOpen's per-event call AND a daily Tick call
// the reconciler converges regardless of:
//   * ET_INDUSTRY_OPEN bursts coalescing in the engine queue,
//   * events arriving out-of-order across companies,
//   * Outposts pre-existing on a loaded save (no event will fire),
//   * outpost_count getting desynced for any other reason.
//
// outpost_count is the monotonic high-watermark (alive vs prior max);
// demolitions do NOT free up refund slots. outpost_refunded is the
// total credit ever paid per owner.
function MainGS::ReconcileOutpostRefunds() {
    if (this.outpost_type == -1) return;          // type not resolved yet
    local engine_cost = GSIndustryType.GetConstructionCost(this.outpost_type);
    if (engine_cost <= 0) return;                  // skip if zero or unknown

    if (this.outpost_count    == null) this.outpost_count    = {};
    if (this.outpost_refunded == null) this.outpost_refunded = {};

    // Tally alive Outposts per owner via the per-Outpost owner.
    local alive_per_owner = {};
    foreach (i, _ in GSIndustryList()) {
        if (GSIndustry.GetIndustryType(i) != this.outpost_type) continue;
        local owner = this.OutpostOwner(i);
        if (owner == -1) continue;
        if (!(owner in alive_per_owner)) alive_per_owner[owner] <- 0;
        alive_per_owner[owner] += 1;
    }

    local free_quota = Config.outpost_free_count;
    foreach (owner, alive in alive_per_owner) {
        local prior = (owner in this.outpost_count) ? this.outpost_count[owner] : 0;
        local hwm   = (alive > prior) ? alive : prior;
        if (hwm != prior) this.outpost_count[owner] <- hwm;

        local owed = (hwm < free_quota) ? hwm : free_quota;
        local paid = (owner in this.outpost_refunded) ? this.outpost_refunded[owner] : 0;
        local short = owed - paid;
        if (short > 0) {
            local credit = short * engine_cost;
            GSCompany.ChangeBankBalance(owner, credit,
                GSCompany.EXPENSES_CONSTRUCTION, GSMap.TILE_INVALID);
            this.outpost_refunded[owner] <- paid + short;
            GSLog.Info("[refund] Reconcile: company " + owner + " alive=" +
                       alive + " hwm=" + hwm + " owed=" + owed +
                       " paid->" + (paid + short) + " (credited " +
                       short + " × " + engine_cost + " = " + credit + ").");
        }
    }
}

function MainGS::EnsureNoClosure(industry_id) {
    if (!GSIndustry.IsValidIndustry(industry_id)) return;
    local flags = GSIndustry.GetControlFlags(industry_id);
    if (flags & GSIndustry.INDCTL_NO_CLOSURE) return;   // already set
    if (GSIndustry.SetControlFlags(
            industry_id, flags | GSIndustry.INDCTL_NO_CLOSURE)) {
        GSLog.Info("        NO_CLOSURE set on Outpost #" + industry_id +
                   " (engine auto-close disabled).");
    } else {
        GSLog.Warning("        Failed to set NO_CLOSURE on Outpost #" +
                      industry_id + " — it may self-close after ~5 years.");
    }
}

// Resolve the set of vanilla raw-producer industry type ids by name
// match. Cached in this.raw_industry_types; safe to call from every
// HandleIndustryOpen until the resolve succeeds.
//
// The list matches Concept §11: vanilla raws that the Munitions Works
// chain consumes (Coal, Oil, Iron Ore, Farm cargoes, Lumber from
// Forest) plus Power Plant (a consumer of raws, but listed in the
// brief as a fund-list exclusion). Names match the engine's English
// labels; matched by GetName so we don't need cargo introspection.
function MainGS::ResolveRawIndustryTypes() {
    if (this.raw_industry_types_resolved) return;
    if (this.raw_industry_types == null) this.raw_industry_types = {};
    // Squirrel table literals require identifier keys, NOT string
    // keys — `{ "Coal Mine": true }` is a parse error. Build the
    // wanted-set via slot-insertion (`<-`) which does accept arbitrary
    // string keys.
    local wanted = {};
    wanted["Coal Mine"]     <- true;
    wanted["Oil Wells"]     <- true;
    wanted["Oil Rig"]       <- true;
    wanted["Iron Ore Mine"] <- true;
    wanted["Farm"]          <- true;
    wanted["Forest"]        <- true;
    wanted["Power Station"] <- true;    // temperate name
    wanted["Power Plant"]   <- true;    // alt label (paranoia)
    local n = 0;
    foreach (type_id, _ in GSIndustryTypeList()) {
        local nm = GSIndustryType.GetName(type_id);
        if (nm != null && (nm in wanted)) {
            this.raw_industry_types[type_id] <- true;
            n++;
        }
    }
    if (n > 0) {
        this.raw_industry_types_resolved = true;
        GSLog.Info("[raw-filter] Resolved " + n + " vanilla raw-producer " +
                   "industry types — player funding will be refused " +
                   "(world-gen + GS coverage paths unaffected).");
    }
}

// Refund the engine's build charge to `owner` and emit one news
// entry. Stage 1.10 Option 1: we do NOT attempt to demolish the
// industry or label it as wrecked. OpenTTD's GS API refuses
// GSTile.DemolishTile on industry tiles, and SetText("DECOMMISSIONED…")
// just leaves a confusing label on the building. The player keeps
// their money; the industry sits as a small consolation prize until
// natural engine cleanup. The pre-HQ industry gate is enforced via
// the cash-clamp (£10k starter — too small to fund anything once the
// HQ build cost has been paid).
//
// `news_text` is a single per-company news entry; the caller is
// responsible for one-shot guarding via flags (e.g. pre_hq_industry_
// warning_sent) so the ticker doesn't repeat on every refusal.
function MainGS::RefundIndustryFunding(industry_id, owner, news_text) {
    if (!GSIndustry.IsValidIndustry(industry_id)) return;
    local tile = GSIndustry.GetLocation(industry_id);
    local itype = GSIndustry.GetIndustryType(industry_id);

    // Refund the engine's construction charge. GetConstructionCost
    // reads the same _price index the engine just charged on Fund.
    local cost = (itype != -1)
               ? GSIndustryType.GetConstructionCost(itype) : 0;
    if (owner != -1 && cost > 0) {
        GSCompany.ChangeBankBalance(owner, cost,
            GSCompany.EXPENSES_CONSTRUCTION, tile);
        GSLog.Info("[gate] Refunded \xC2\xA3" + cost + " to company " + owner +
                   " for refused industry #" + industry_id + ".");
    }

    // Per-company news (NR_TILE → click-target points at the
    // industry tile). Caller decides whether to actually fire by
    // passing news_text or null.
    if (owner != -1 && news_text != null) {
        GSNews.Create(GSNews.NT_GENERAL, news_text, owner,
                      GSNews.NR_TILE, tile);
    }
}

// Back-compat alias for any test scenario or comment that still
// references the older name; the body is the new behaviour.
function MainGS::RefundAndWreck(industry_id, owner, news_text) {
    this.RefundIndustryFunding(industry_id, owner, news_text);
}

// Phase 3 — write the engine's native per-company terraform limiter
// once at match start. Burst = reservoir cap; per-64k-frames = regen.
// All terraform draws (explicit toolbar + implicit infra placement)
// share this pool; the engine raises STR_ERROR_TERRAFORM_LIMIT_
// REACHED on its own. If SetValue is refused, log loudly — the
// documented fallback is to ship a scenario with the settings baked
// in (record in design/stage1.3_notes.md if it had to be used).
function MainGS::ConfigureTerraformBudget() {
    if (this.terraform_configured) return;
    local pairs = [
        ["construction.terraform_frame_burst",    Config.terraform_frame_burst],
        ["construction.terraform_per_64k_frames", Config.terraform_per_64k_frames],
    ];
    local all_ok = true;
    foreach (kv in pairs) {
        local key = kv[0];
        local val = kv[1];
        if (!GSGameSettings.IsValid(key)) {
            GSLog.Warning("[terraform] Setting '" + key + "' not recognised " +
                          "by this build. FALLBACK REQUIRED: ship a scenario " +
                          "with terraform settings baked in. Note it in " +
                          "design/stage1.3_notes.md.");
            all_ok = false;
            continue;
        }
        local cur = GSGameSettings.GetValue(key);
        if (cur == val) {
            GSLog.Info("[terraform] '" + key + "' already " + val + ".");
            continue;
        }
        if (GSGameSettings.SetValue(key, val)) {
            GSLog.Info("[terraform] '" + key + "' set " + cur + " -> " + val + ".");
        } else {
            GSLog.Warning("[terraform] SetValue refused for '" + key +
                          "'. FALLBACK REQUIRED (scenario-baked settings). " +
                          "Note it in design/stage1.3_notes.md.");
            all_ok = false;
        }
    }
    if (all_ok) {
        this.terraform_configured = true;
        GSLog.Info("[terraform] Rate-limit active: burst=" +
                   Config.terraform_frame_burst + " tiles, regen=" +
                   Config.terraform_per_64k_frames + "/64k frames " +
                   "(~12 tiles per game month).");
    }
}

// --- lookups --------------------------------------------------------

function MainGS::FindOutpostType() {
    local types = GSIndustryTypeList();
    foreach (type_id, _ in types) {
        local name = GSIndustryType.GetName(type_id);
        if (name == "Outpost") {
            GSLog.Info("[setup] Outpost industry type resolved: type id = " +
                       type_id + " (name match)");
            return type_id;
        }
    }
    return -1;
}

function MainGS::FindDefenseCargo() {
    local list = GSCargoList();
    foreach (cargo_id, _ in list) {
        if (GSCargo.GetCargoLabel(cargo_id) == "MATE") {
            GSLog.Info("[setup] Defense cargo resolved: cargo id = " + cargo_id +
                       " (label 'MATE' — Materiel)");
            return cargo_id;
        }
    }
    return -1;
}

function MainGS::FindOffenseCargo() {
    local list = GSCargoList();
    foreach (cargo_id, _ in list) {
        if (GSCargo.GetCargoLabel(cargo_id) == "TRPS") {
            GSLog.Info("[setup] Offense cargo resolved: cargo id = " + cargo_id +
                       " (label 'TRPS' — Troops)");
            return cargo_id;
        }
    }
    return -1;
}

// ════════════════════════════════════════════════════════════════
// Stage 1.6 — HQ relocation (native button trigger + snap-back)
//
// Concept §11 (LOCKED). The player triggers a relocation with the
// vanilla company-window "Relocate HQ" button. The engine moves the
// real HQ immediately; this GS watches the result on the DAILY poll
// (the main loop sleeps ~1 game day) and:
//   1. snaps the real HQ back to its old tile (BuildCompanyHQ);
//   2. validates the chosen target;
//   3. on success, spawns the HQConstructionSite object at the target
//      and starts a date-based countdown (Config.hq_relocation_months);
//   4. drops two map signs ("Closes in N days" at the old HQ, "Opens
//      in N days" at the target) and refreshes them daily;
//   5. at the target date, removes the object and moves the real HQ
//      onto the target tile.
//
// The countdown is authoritative and lives entirely in the GS, NOT in
// the construction object. There is no GS API to query "is my object
// still on this tile", and the object is deliberately removable (the
// IRREMOVABLE NewGRF flag would also block the GS from clearing it at
// completion — see warworks.nml). Concept §11 "no cancellation" is
// satisfied regardless: if the player demolishes the cosmetic object
// mid-window, the timer keeps running and the relocation completes on
// schedule. The signs carry the clock in the meantime.
//
// Snap-back also blocks unsanctioned moves: any HQ move with no valid
// relocation window is reverted, and a second move while a window is
// already running is ignored (the player just ate another engine
// relocate fee — the fee is the deterrent, concept §11).
//
// GS-initiated HQ moves (snap-back + completion) update
// hq_current_tile BEFORE/at the BuildCompanyHQ call, so the next poll
// sees no change and does not mistake them for a player relocation.
//
// Stage 1 is single-company; the poll services this.human_company.
// The structure loops trivially to all companies in Stage 2.
// ════════════════════════════════════════════════════════════════

// Resolve the HQConstructionSite FEAT_OBJECTS type id by name match
// (mirrors FindOutpostType). Returns -1 until the GRF is loaded.
function MainGS::FindHQConstructionType() {
    local types = GSObjectTypeList();
    foreach (type_id, _ in types) {
        local name = GSObjectType.GetName(type_id);
        if (name == "HQ Construction Site") {
            GSLog.Info("[setup] HQ Construction Site object type resolved: " +
                       "type id = " + type_id + " (name match)");
            return type_id;
        }
    }
    return -1;
}

// First buildable industry type whose produced-cargo set contains
// cargo_id. Used to resolve both the mod industries (Munitions Works
// produces MATE, Barracks produces TRPS) and the vanilla raw producers
// by the cargo they yield — no fragile name matching.
function MainGS::FindIndustryTypeProducing(cargo_id) {
    if (cargo_id == -1) return -1;
    foreach (type_id, _ in GSIndustryTypeList()) {
        if (!GSIndustryType.CanBuildIndustry(type_id)) continue;
        // Never pick a [TEST] source (they also produce these cargoes) — we
        // want the real vanilla raw producer (Coal Mine, Oil Wells, etc.).
        local nm = GSIndustryType.GetName(type_id);
        if (nm != null && nm.len() >= 6 && nm.slice(0, 6) == "[TEST]") continue;
        local produced = GSIndustryType.GetProducedCargo(type_id);
        if (produced.HasItem(cargo_id)) return type_id;
    }
    return -1;
}

// Resolve an industry type by its exact display name. Used for the mod
// facilities so we pick the REAL "Munitions Works" / "Barracks" and not
// the [TEST] cheat plants, which also produce MATE/TRPS and would win a
// produced-cargo lookup.
function MainGS::FindIndustryTypeByName(want) {
    foreach (type_id, _ in GSIndustryTypeList()) {
        if (GSIndustryType.GetName(type_id) == want) return type_id;
    }
    return -1;
}

// True if some industry producing cargo_id already sits within
// `radius` Chebyshev tiles of `anchor`.
function MainGS::HasProducerNear(cargo_id, anchor, radius) {
    if (cargo_id == -1) return false;
    local producers = GSIndustryList_CargoProducing(cargo_id);
    foreach (iid, _ in producers) {
        local loc = GSIndustry.GetLocation(iid);
        if (loc != GSMap.TILE_INVALID &&
            GSMap.DistanceMax(loc, anchor) <= radius) {
            return true;
        }
    }
    return false;
}

// Try to build `type_id` on a tile near `anchor`, scanning outward in
// an expanding square. Returns the industry's tile on success, or
// GSMap.TILE_INVALID. BuildIndustry validates the tile itself, so we
// just probe candidates until one takes.
function MainGS::BuildIndustryNear(type_id, anchor, max_ring) {
    if (type_id == -1) return GSMap.TILE_INVALID;
    local ax = GSMap.GetTileX(anchor);
    local ay = GSMap.GetTileY(anchor);
    local w = GSMap.GetMapSizeX(), h = GSMap.GetMapSizeY();

    // Stage 2.2B (backlog #127, 2026-06-15, ported from V1.12) —
    // scatter pass. Pick random tiles inside the (2*max_ring + 1)²
    // bounding box around the anchor and try to build there. Cap
    // attempts so a fully unbuildable area still falls through to
    // the spiral pass instead of looping forever.
    //
    // Why: the spiral approach below picks the FIRST valid tile at
    // ring 0, then ring 1, etc. — so successive BuildIndustryNear
    // calls from EnsureResourceCoverage all cluster against the
    // anchor and the corner industries end up touching each other.
    // Random-first decorrelates the picks and spreads industries
    // across the radius square. Spiral stays as the last-ditch
    // fallback so failure modes don't regress.
    //
    // Determinism note: GSBase.RandRange is seeded from the world-
    // gen seed, so a given seed still produces the same corner
    // layout run-to-run. The Stage 1.9 / backlog #80 determinism
    // guarantee is preserved as long as nothing else perturbs the
    // RNG between game start and RunPostGenSetup.
    local SCATTER_ATTEMPTS = 50;
    local span = 2 * max_ring + 1;
    for (local n = 0; n < SCATTER_ATTEMPTS; n++) {
        local dx = GSBase.RandRange(span) - max_ring;
        local dy = GSBase.RandRange(span) - max_ring;
        local x = ax + dx;
        local y = ay + dy;
        if (x < 0 || y < 0 || x >= w || y >= h) continue;
        local tile = GSMap.GetTileIndex(x, y);
        if (!GSMap.IsValidTile(tile)) continue;
        if (GSIndustryType.BuildIndustry(type_id, tile)) {
            local iid = GSIndustry.GetIndustryID(tile);
            if (GSIndustry.IsValidIndustry(iid)) {
                if (this.gs_funded_industries == null) {
                    this.gs_funded_industries = {};
                }
                this.gs_funded_industries[iid] <- true;
            }
            return tile;
        }
    }

    // Spiral fallback — original V1.10 behaviour. Reached when 50
    // random picks couldn't find a buildable spot (heavily-watered
    // area, slope, town congestion, etc.). Iterates outward from
    // the anchor ring by ring.
    for (local r = 0; r <= max_ring; r++) {
        for (local dx = -r; dx <= r; dx++) {
            for (local dy = -r; dy <= r; dy++) {
                // Only the perimeter of ring r (interior already tried).
                local adx = (dx < 0) ? -dx : dx;
                local ady = (dy < 0) ? -dy : dy;
                if (r > 0 && adx != r && ady != r) continue;
                local x = ax + dx;
                local y = ay + dy;
                // Bounds-check before GetTileIndex (negative/overflow coords
                // wrap to the opposite edge — wrong at corner anchors).
                if (x < 0 || y < 0 || x >= w || y >= h) continue;
                local tile = GSMap.GetTileIndex(x, y);
                if (!GSMap.IsValidTile(tile)) continue;
                if (GSIndustryType.BuildIndustry(type_id, tile)) {
                    // Stage 1.10 — flag the spawned industry as
                    // GS-funded so HandleIndustryOpen skips the
                    // HQ-first / raw-filter gates for it.
                    local iid = GSIndustry.GetIndustryID(tile);
                    if (GSIndustry.IsValidIndustry(iid)) {
                        if (this.gs_funded_industries == null) {
                            this.gs_funded_industries = {};
                        }
                        this.gs_funded_industries[iid] <- true;
                    }
                    return tile;
                }
            }
        }
    }
    return GSMap.TILE_INVALID;
}

// Stage 1.9 / backlog #79 — raw-output pinning. RETIRED in Stage 2.0C.
//
// History:
//   Stage 1.5 tried NewGRF produce_256_ticks override on vanilla types
//   (ignored by engine). Stage 1.9 replaced it with the GS-side clamp
//   below: call GSIndustry.SetProductionLevel on every raw producer
//   each month to peg production around raw_production_level.
//
// Why retired (2026-06-14):
//   The current engine's CmdIndustrySetProduction unconditionally calls
//   Industry::RecomputeProductionMultipliers, which asserts
//   `indspec->UsesOriginalEconomy()`. That returns true only when the
//   game is in Original economy OR the industry carries a production
//   callback. The default game economy is Smooth, and vanilla raws
//   (Coal Mine, Oil Wells, Iron Ore, Farm, Livestock, Forest) carry no
//   callbacks — so this call CRASHES the binary (assertion abort) under
//   default smooth economy with our NewGRF loaded. The crash was the
//   root cause of the s1.5_placement_coverage failure in 2.0C baseline.
//
// Decision: the anti-slump backstop is not load-bearing. Vanilla
// industries' natural drift is acceptable for now; the player-feel
// alternative (flip to Original economy → monthly ±25/50% news
// torrents) is worse. Discussed with user 2026-06-14, no follow-up
// backlog. Future work, if a high-volume / variance-reduction tool is
// wanted again, would be to ship NewGRF substitutes for the six
// vanilla raws so they carry a produce_256_ticks callback — that puts
// them on the SetProductionLevel-eligible side of UsesOriginalEconomy.
//
// Stub kept (rather than deleted) so ProcessMonthEnd / RunPostGenSetup
// call sites compile during a graceful removal across modules; remove
// when those call sites are scrubbed.
function MainGS::PinRawProduction() {
    /* no-op — retired 2026-06-14, see comment above */
}

// Found a town near the corner anchor so each start area has a Civilian
// (Passenger) source for the Barracks. Tries the anchor then a few nearby
// land tiles. Needs economy.found_town enabled (done in setup).
function MainGS::FoundCornerTown(anchor) {
    local radius = Config.resource_radius;
    // If a town already sits close to this corner, it's covered — don't
    // try to cram another one next to it (the engine would refuse anyway).
    foreach (tid, _ in GSTownList()) {
        if (GSMap.DistanceMax(GSTown.GetLocation(tid), anchor) <= 20) {
            GSLog.Info("[postgen] Corner already has a town near tile " + anchor);
            return true;
        }
    }
    // Otherwise scan the whole corner square outward and found at the first
    // tile the engine accepts (mandatory: keep trying across the square).
    local ax = GSMap.GetTileX(anchor), ay = GSMap.GetTileY(anchor);
    for (local r = 0; r <= radius; r++) {
        for (local dx = -r; dx <= r; dx++) {
            for (local dy = -r; dy <= r; dy++) {
                local adx = (dx < 0) ? -dx : dx;
                local ady = (dy < 0) ? -dy : dy;
                if (r > 0 && adx != r && ady != r) continue;   // ring perimeter
                local t = GSMap.GetTileIndex(ax + dx, ay + dy);
                if (!GSMap.IsValidTile(t) || !GSTile.IsBuildable(t)) continue;
                if (GSTown.FoundTown(t, GSTown.TOWN_SIZE_SMALL, false,
                                     GSTown.ROAD_LAYOUT_ORIGINAL, null)) {
                    GSLog.Info("[postgen] Founded corner town at tile " + t);
                    return true;
                }
            }
        }
    }
    GSLog.Warning("[postgen] Could NOT found a town anywhere in the corner square " + anchor);
    return false;
}

// Stage 2.2B (backlog #24) — resolve the news target for Outpost
// state-machine notifications. Founder (audit row, immutable) wins;
// falls back to the current owner, then this.human_company as last
// resort. Factored out so tests can verify each branch without
// shelling out to GSNews.Create.
function MainGS::OutpostNewsTarget(industry_id) {
    if (this.outpost_audit != null && industry_id in this.outpost_audit) {
        return this.outpost_audit[industry_id].founder;
    }
    local own = this.OutpostOwner(industry_id);
    if (own != -1) return own;
    return this.human_company;
}

// Test hook — wraps the engine's static GSNews.Create so a TestGS
// subclass can intercept and capture (target, body, type) for
// assertions. Production impl simply forwards.
function MainGS::_SendOutpostNews(news_type, body, target, ref_type, ref_id) {
    return GSNews.Create(news_type, body, target, ref_type, ref_id);
}

function MainGS::AnnounceDemolition(industry_id) {
    local raw_name = GSIndustry.GetName(industry_id);
    local name = (raw_name == null) ? ("Outpost #" + industry_id) : raw_name;

    local SCC_RED  = "\xEE\x81\x85";
    local WARN_SYM = "\xE2\x9A\xA0";

    // 2.x removed ScanAndDemolish (2026-06-13), so the wording no
    // longer talks about demolition — only territory loss.
    local text = SCC_RED + WARN_SYM + " " + name +
        " has been unsupplied for two months. Its territory has " +
        "collapsed to neutral.";

    local target = this.OutpostNewsTarget(industry_id);

    local ok = this._SendOutpostNews(
        GSNews.NT_ACCIDENT,
        text,
        target,
        GSNews.NR_INDUSTRY,
        industry_id
    );
    if (ok) {
        GSLog.Info("    > Demolition warning (accident-class news) " +
                   "created for " + name);
    } else {
        GSLog.Warning("    > GSNews.Create failed for Outpost #" + industry_id);
    }
    return ok;
}

function MainGS::AnnounceDepletion(industry_id) {
    local raw_name = GSIndustry.GetName(industry_id);
    local name = (raw_name == null) ? ("Outpost #" + industry_id) : raw_name;

    // SCC_RED (U+E045 -> UTF-8 EE 81 85) switches the news text to red.
    // U+26A0 (UTF-8 E2 9A A0) is the warning triangle. Both render inline
    // in the OpenTTD news ticker / popup.
    local SCC_RED  = "\xEE\x81\x85";
    local WARN_SYM = "\xE2\x9A\xA0";

    local text = SCC_RED + WARN_SYM + " " + name +
        " is out of supplies. Without immediate action " +
        "territory may be lost next month.";
    // Stage 2.2B (backlog #24) — target via OutpostNewsTarget so the
    // founder fallback chain matches AnnounceDemolition. _SendOutpost-
    // News is the test-overridable hook.
    local target = this.OutpostNewsTarget(industry_id);
    local ok = this._SendOutpostNews(
        GSNews.NT_GENERAL,
        text,
        target,
        GSNews.NR_INDUSTRY,
        industry_id
    );
    if (ok) {
        GSLog.Info("    > Newspaper warning (red, with warning symbol) " +
                   "created for " + name);
    } else {
        GSLog.Warning("    > GSNews.Create failed for Outpost #" + industry_id);
    }
    return ok;
}
