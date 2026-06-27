/*
 * lifecycle.nut — Stage 2.0B per-domain module.
 *
 * Company registration, scan, weekly/monthly tick orchestration, save/load entry points.
 *
 * Pure refactor: every method below was lifted verbatim from
 * mod/gs/main.nut. See design/stage2.0b_tasks.md.
 */


// Run the weekly tasks (border-sign decay) if a game-week has
// passed since the last run. Day-cadence is good enough; we just
// gate on the date.
function MainGS::MaybeProcessWeek() {
    local now_days = GSDate.GetCurrentDate();
    if (this.last_decay_day == -1) {
        this.last_decay_day = now_days;
        return;
    }
    if (now_days - this.last_decay_day < 7) return;
    this.last_decay_day = now_days;
    this.ApplyBorderDecay();
}

// Register `cid` as the human company: record it, set the founding date,
// grant the one-off starter bonus. Called from the ET_COMPANY_NEW event
// AND from the startup scan below. Idempotent — no-op once a company is
// already adopted.
//
// `source` is "event" (caught ET_COMPANY_NEW) or "scan" (found by the
// startup fallback). The scan path is essential: in single-player the
// human company is created at world-init, BEFORE this GS instance starts
// draining events, so the ET_COMPANY_NEW never reaches us. Without the
// scan, human_company stays -1 and everything keyed on it silently dies
// (facility charges, HQ relocation poll, territory loss check).
function MainGS::RegisterCompany(cid, source) {
    if (this.company_founding == null) this.company_founding = {};
    local first_sight = !(cid in this.company_founding);
    if (first_sight) {
        this.company_founding[cid] <- GSDate.GetCurrentDate();
        GSLog.Info("[company] Registered company " + cid + " (via " + source +
                   "); founding " + _FormatDate(this.company_founding[cid]) +
                   ", grace " + Config.grace_months + " months.");
    }

    // Stage 2.0 manual-test — Warworks Dummy AI detection. Identified
    // by its company name (set in mod/ai/warworks_dummy/main.nut to
    // "Warworks Dummy"). Once detected we record the company id and
    // skip the Stage 1 first-sight ceremony (welcome modal, starter
    // cash, etc.) because the dummy is an opponent, not a player.
    // BuildTrainingDummyRig runs from MaybeProcessMonth once the GRF
    // cargoes are resolved + the dummy company is known.
    if (first_sight && Config.training_dummy_enabled &&
        this.training_dummy_company == -1) {
        local name = GSCompany.GetName(cid);
        if (name != null && name == Config.training_dummy_ai_name) {
            this.training_dummy_company = cid;
            GSLog.Info("[dummy] Detected " + Config.training_dummy_ai_name +
                       " AI as company " + cid + " — skipping Stage 1 " +
                       "first-sight setup for this slot.");
            return;
        }
    }

    // Stage 1.10 — first-sight setup for a company:
    //   1. Force balance to Config.starting_cash (£10k Option 1).
    //   2. Build / show the welcome story pages (one global, one
    //      per-company — same body).
    //   3. Fire the welcome modal (GSGoal.Question) immediately so
    //      the player reads the briefing BEFORE doing anything.
    //   4. Drop a single pre-HQ news entry as a fallback for players
    //      who dismiss the modal without reading.
    // All four are guarded so they only fire once per company even
    // under repeated registration scans / save reloads.
    if (first_sight) {
        this.ApplyStartingFinances(cid);
        this.EnsureWelcomeStoryPages(cid);
        this.ShowWelcomeFor(cid);
        if (this.welcome_nudge_sent == null) this.welcome_nudge_sent = {};
        if (!(cid in this.welcome_nudge_sent)) {
            this.welcome_nudge_sent[cid] <- true;
            // Stage 2.2B (backlog #119) — drop hardcoded £; the
            // welcome modal (STR_WARWORKS_BRIEFING) carries the
            // {CURRENCY_SHORT}-substituted amount, this is just the
            // backup news nudge.
            GSNews.Create(GSNews.NT_GENERAL,
                "Welcome to Warworks. Place your headquarters within " +
                Config.hq_corner_max_distance +
                " tiles of a map corner to claim your startup grant. " +
                "Open the Story Book for the full briefing.",
                cid, GSNews.NR_NONE, 0);
        }
    }

    // Legacy single-company hook: the FIRST company drives the Stage-1
    // single-company features (territory, victory, signs, offense, facility
    // cost). Multi-company generalisation of those is Stage 2; HQ
    // relocation below is already per-company.
    if (this.human_company == -1) {
        this.human_company = cid;
        this.founding_date = this.company_founding[cid];
        // Stage 1.10 — the £100M starter_cash_bonus path is superseded by
        // ApplyStartingFinances above (exact £1M cash, no loan). The
        // bonus_pending flag is cleared so an old save that still had it
        // set does not double-credit on load.
        this.bonus_pending = false;
    }
}

// Register every valid company. Essential because companies created before
// this GS starts draining events (the SP human company; the initial MP
// companies) never deliver ET_COMPANY_NEW to us. Cheap (≤15 probes); called
// every loop iteration so companies that join mid-game are also picked up
// (in addition to the event path).
function MainGS::ScanForCompanies() {
    for (local i = GSCompany.COMPANY_FIRST; i < GSCompany.COMPANY_LAST; i++) {
        if (GSCompany.ResolveCompanyID(i) != GSCompany.COMPANY_INVALID) {
            this.RegisterCompany(i, "scan");
        }
    }
}

// Back-compat alias (older callers / scenarios).
function MainGS::ScanForHumanCompany() { this.ScanForCompanies(); }

// --- monthly cycle --------------------------------------------------

function MainGS::MaybeProcessMonth() {
    local now = GSDate.GetCurrentDate();
    local mk = _MonthKey(now);
    if (this.last_processed_month == -1) {
        this.last_processed_month = mk;
        return;
    }
    if (mk > this.last_processed_month) {
        this.ProcessMonthEnd();
        this.last_processed_month = mk;
    }
}

function MainGS::ProcessMonthEnd() {
    local now = GSDate.GetCurrentDate();

    GSLog.Info("");
    GSLog.Info("============================================================");
    GSLog.Info("  END OF MONTH: " + _MonthName(GSDate.GetMonth(now)) +
               " " + GSDate.GetYear(now));
    GSLog.Info("============================================================");

    // Stage 2.2B (backlog #117) — monthly HQ-placement reminder.
    // Fires unconditionally until hq_reward_paid[human_company] is
    // true. Runs BEFORE every other gate (founding_date /
    // outpost_type / grace) so a player who hasn't placed HQ keeps
    // getting nudged even before NewGRF cargo resolution completes
    // and even during the 9-month grace window.
    if (this.human_company != -1) {
        this.RemindHQPlacementMonthly(this.human_company);
        // V1.13 §5 follow-up (Stage 2.2B, 2026-06-19) — once HQ is
        // placed, nudge the player every month until they fund their
        // first Outpost. Predicate inside the function guards both
        // sides (HQ paid AND no Outposts yet).
        this.RemindOutpostFundingMonthly(this.human_company);
    }

    if (this.founding_date == -1) {
        GSLog.Info("[skip] No company has been founded yet. No work to do.");
        return;
    }
    if (this.outpost_type == -1 || this.defense_cargo == -1) {
        GSLog.Info("[skip] Outpost industry type or Defense cargo (MATE)");
        GSLog.Info("       not yet resolved. Waiting until next month.");
        return;
    }

    local days_since = now - this.founding_date;
    local grace_days = Config.grace_months * 31;
    local in_grace   = (days_since < grace_days);
    local months_old = days_since / 31;

    GSLog.Info("[status] Company is approximately " + months_old +
               " month(s) old.");
    if (in_grace) {
        GSLog.Info("         Founding grace is ACTIVE " +
                   "(" + days_since + " of " + grace_days + " grace days used).");
        GSLog.Info("         While in grace: all Outposts are treated as");
        GSLog.Info("         stocked regardless of real stockpile; no");
        GSLog.Info("         demolition runs.");
    } else {
        GSLog.Info("         Founding grace has EXPIRED " +
                   "(" + days_since + " days since founding, " +
                   "grace was " + grace_days + " days).");
        GSLog.Info("         Enforcement is active.");
    }
    GSLog.Info("");

    // Stage 1.9 / backlog #79 — raw-output pinning RETIRED in 2.0C
    // (engine assertion crash under smooth economy). PinRawProduction
    // is now a no-op stub; the monthly re-pin step is gone. See
    // industries.nut for the full reasoning.
    this.PinRawProduction();

    // Stage 2.0 manual-test — re-stock the training dummy BEFORE the
    // monthly gather, so the dummy presents at full stockpile in the
    // pre-pulse snapshot. (No-op when Config.training_dummy_enabled
    // is false — training_dummy_iid stays -1.)
    this.TopUpTrainingDummy();

    // Step 1: gather Outposts, sync labels, run per-Outpost state
    // machine (which fires the depletion / demolition news).
    local outposts = this.GatherOutposts(in_grace);

    // Stage 2.0 §S2-4 step 1 — sum MATE delivered to every Outpost
    // during the month that just ended. Reads the per-Outpost,
    // per-owner GSCargoMonitor window (same pattern Stage 1 uses for
    // Troops in GatherOutposts) and stores into outpost_mate_in for
    // the pulse computation below. Pre-pulse: the formula consumes
    // these values directly as T_alloc.
    this.PollOutpostMateDeliveries(outposts);

    // Stage 2.0 §S2-4 steps 2-3 — pulse pipeline. Compute every pulse
    // against pre-pulse stockpiles, sum incoming damage per defender,
    // then apply all damages simultaneously (clamped at 0). No-op in
    // grace (combat is suspended for the bootstrap window) and no-op
    // when there are fewer than two Outposts (nothing to fire at).
    //
    // After this returns, the Outpost stockpile values written into
    // outposts.list[i].stockpile by GatherOutposts above are STALE
    // (engine stockpile has been mutated). RecomputeOutpostRadii
    // re-reads stockpile and rebuilds the radius numbers in-place so
    // the §S2-4 step 4 claim matrix sees the post-pulse world.
    if (!in_grace) {
        this.RunPulsePipeline(outposts);
        this.RecomputeOutpostRadii(outposts, in_grace);
    }
    // Push the per-Outpost damage book into the industry view text
    // every month (in or out of grace). In grace the damage values
    // stay at 0, so the readout shows "0 / 0" instead of being
    // missing — clearer for the player.
    this.SyncDamageText(outposts);

    this.LogOutpostInventory(outposts, in_grace);
    this.SyncLabels(outposts);
    this.SyncSigns(outposts, in_grace);

    // Step 2: build the per-company claim view + M2 sticky-while-
    // active ownership transitions. The resulting ownership_matrix
    // is the SINGLE master record of "who owns what" — consumed by
    // OutpostOwner, the boundary marker derivation, ScanAndDemolish,
    // CheckVictory, the HQ-relocation territory rule, and any
    // future foreign-infra sweep code. Persisted across save/load
    // (lifecycle.nut Save/Load) so it survives the entire game.
    GSLog.Info("");
    local per_tile = this.BuildPerCompanyClaims(outposts);
    // Active owners = companies with at least one Outpost on the
    // map. Tiles owned by these companies remain owned even when
    // their radius drops below the tile (sticky vs neutral).
    // Stockpile is NOT a gate here: a zero-MATE Outpost still
    // holds its territory. MATE=0 only disables OFFENCE (the
    // alive gate in RunPulsePipeline + offensive_component gate in
    // GatherOutposts) — not territory retention. Companies with
    // zero Outposts (all transferred to other owners) lose their
    // tiles to neutral.
    // active_owners = companies with at least one outpost on the map
    // AND that still exist in the engine. Bankrupt / removed companies
    // are excluded so their ownership_matrix entries decay to neutral
    // on the next ApplyM2Transitions pass (the sticky-while-active
    // rule needs prev_owner to be in active_owners to retain).
    local active_owners = {};
    foreach (op in outposts.list) {
        local own = this.OutpostOwner(op.id);
        if (own == -1) continue;
        if (GSCompany.ResolveCompanyID(own) == GSCompany.COMPANY_INVALID) continue;
        active_owners[own] <- true;
    }
    // Stage 2.2 Phase 3 — snapshot pre-M2 OutpostOwner per Outpost so
    // capture detection can see X → Y flips after the transition pass.
    local pre_tx_owner = this.SnapshotOutpostOwners(outposts);

    this.ownership_matrix = this.ApplyM2Transitions(per_tile, this.ownership_matrix,
                                                    active_owners);

    // Stage 2.2 Phase 3 — capture detection. Wraps the per-Outpost loop
    // so the test harness (_runner/helpers/cycle.nut::RunMonthCycle)
    // can drive the same code without duplicating it.
    this.DetectAndRecordCaptures(outposts, pre_tx_owner);

    // Border markers — placed only when a tile abuts neutral OR
    // foreign territory (per backlog #89). Interior tiles (all 4
    // cardinal neighbours share the same owner) get no marker.
    // Each marker is placed in its tile's OWNING company's livery
    // colour via ApplyBoundaryByOwner.
    local boundary_owners = this.ComputeBoundaryByOwner(this.ownership_matrix);
    this.ApplyBoundaryByOwner(boundary_owners);
    // Stage 2.4 (C1) — clear any marker the player has since built over.
    // No build-intent event exists (§S2-9); reconcile after the fact.
    this.ReconcileMarkersOverInfra();

    // Stage 1.6 Phase 6 — HQ-in-enemy-territory loss check. Runs here,
    // AFTER the territory recompute, so it reads fresh borders. Stub at
    // 1.6 (no enemy); see CheckHQEnemyTerritoryLoss.
    this.CheckHQEnemyTerritoryLoss();

    // (The Stage 1.10 MonthlyHQSupplyTick was removed along with the
    // HQ-MATE-supply mechanism on 2026-06-01.)

    // Stage 2.3a — §S2-5 foreign-infrastructure sweep. Runs every
    // monthly tick (the function's own per-company loop applies the
    // grace skip, so this call is unconditional here — a global
    // in_grace early-return would suppress sweeping for companies
    // whose grace has already expired in mixed-grace games). See
    // mod/gs/sweep.nut for the full mechanic.
    this.ProcessForeignInfraSweep();

    if (in_grace) {
        // Stage 2.2B (backlog #116, 2026-06-15) — refresh the Goals
        // window text during grace too, so the per-company % climbs
        // as Outposts stock up instead of being frozen at 0% for the
        // whole grace window. CheckVictory's win-test is short-
        // circuited by the in_grace flag at the top, so the only
        // side-effect of running it here is the UpdateTerritoryGoal
        // call inside (idempotent, just SetText on the existing goal).
        this.CheckVictory();
        GSLog.Info("");
        GSLog.Info("[done] In grace. Goals refreshed; no win check.");
        GSLog.Info("");
        return;
    }

    // Victory check reads ownership_matrix (the master).
    this.CheckVictory();
    // Stage 2.2 Phase 7 — match-end / time-limit fallback. Fires only
    // if CheckVictory above did NOT already award victory (guarded
    // inside CheckTimeLimit via this.victory_achieved).
    this.CheckTimeLimit();

    // ScanAndDemolish removed 2026-06-13 per user directive: player
    // infrastructure in neutral territory must NOT be cleared. The
    // demolition pass is gone; the only territory-loss penalty now
    // is the visible boundary shrink + the M2 ownership_matrix flip
    // to neutral (the rails / stations on the lost tiles stay).
    GSLog.Info("");
}

// --- save / load ----------------------------------------------------

function MainGS::Save() {
    local out = {
        founding_date                  = this.founding_date,
        human_company                  = this.human_company,
        bonus_pending                  = this.bonus_pending,
        last_processed_month           = this.last_processed_month,
        last_decay_day                 = this.last_decay_day,
        has_prev_marked_for_demolition = this.has_prev_marked_for_demolition,
        victory_achieved               = this.victory_achieved,
        terraform_configured           = this.terraform_configured,
        postgen_done                   = this.postgen_done,
        training_dummy_iid             = this.training_dummy_iid,
        training_dummy_company         = this.training_dummy_company,
        training_dummy_rig_built       = this.training_dummy_rig_built,
        territory_goal                 = this.territory_goal,
        // Stage 2.2B (backlog #115) — day-1 seed idempotency flag.
        territory_goal_seeded          = this.territory_goal_seeded,
        // Stage 2.2B (backlog #123) — DryTheMap one-shot guard.
        map_dried                      = this.map_dried,
        prev_marked_for_demolition     = {},
        outpost_signs                  = {},
        outpost_labels                 = {},
        outpost_label_number           = {},
        outpost_label_owner            = {},
        outpost_label_signs            = {},
        outpost_audit                  = {},
        global_label_counter           = this.global_label_counter,
        outpost_warned                 = {},
        boundary_signs                 = {},
        pending_removal                = {},
        last_known_company_colour      = {},
        outpost_offense_component      = {},
        outpost_troops_last_month      = {},
        hq_current_tile                = {},
        hq_relocation                  = {},
        company_founding               = {},
        territory_goals                = {},
        // Stage 1.10 — single-player opening state.
        welcome_shown                    = {},
        welcome_nudge_sent               = {},
        hq_seen                          = {},
        gs_funded_industries             = {},
        welcome_story_page               = this.welcome_story_page,
        welcome_story_page_company       = {},
        hq_reward_paid                   = {},
        outpost_count                    = {},
        outpost_refunded                 = {},
        hq_corner_warning_sent           = {},
        pre_hq_industry_warning_sent     = {},
        pre_hq_raw_warning_sent          = {},
        news_suppression_configured      = this.news_suppression_configured,
        global_goal                      = this.global_goal,
        global_standings                 = {},
    };
    if (this.global_standings != null) {
        foreach (cid, gid in this.global_standings) {
            out.global_standings[cid.tostring()] <- gid;
        }
    }
    if (this.prev_marked_for_demolition != null) {
        foreach (t, _ in this.prev_marked_for_demolition) {
            out.prev_marked_for_demolition[t.tostring()] <- true;
        }
    }
    if (this.outpost_signs != null) {
        foreach (id, signs in this.outpost_signs) {
            out.outpost_signs[id.tostring()] <- signs;
        }
    }
    if (this.outpost_labels != null) {
        foreach (id, label in this.outpost_labels) {
            out.outpost_labels[id.tostring()] <- label;
        }
    }
    if (this.outpost_label_number != null) {
        foreach (id, n in this.outpost_label_number) {
            out.outpost_label_number[id.tostring()] <- n;
        }
    }
    if (this.outpost_label_owner != null) {
        foreach (id, owner in this.outpost_label_owner) {
            out.outpost_label_owner[id.tostring()] <- owner;
        }
    }
    if (this.outpost_label_signs != null) {
        foreach (id, sign in this.outpost_label_signs) {
            out.outpost_label_signs[id.tostring()] <- sign;
        }
    }
    // Stage 2.2 Phase 3 + Stage 2.3d — audit rows. Nested {founder,
    // logical_owner, last_capture_tick, capture_count} per industry id.
    // logical_owner (§6 #11) is the battle-layer owner; persisted so a
    // captured Outpost stays captured across save/load.
    if (this.outpost_audit != null) {
        foreach (id, row in this.outpost_audit) {
            out.outpost_audit[id.tostring()] <- {
                founder           = row.founder,
                logical_owner     = ("logical_owner" in row)
                                        ? row.logical_owner : row.founder,
                last_capture_tick = row.last_capture_tick,
                capture_count     = row.capture_count,
            };
        }
    }
    // company_label_counter removed 2026-06-13 — single global counter
    // (global_label_counter, scalar int) replaces it. Persisted above.
    if (this.outpost_warned != null) {
        foreach (id, v in this.outpost_warned) {
            out.outpost_warned[id.tostring()] <- v;
        }
    }
    if (this.boundary_signs != null) {
        foreach (t, sid in this.boundary_signs) {
            out.boundary_signs[t.tostring()] <- sid;
        }
    }
    // Stage 2.0B (2026-06-12) — persist boundary_signs_owner so the
    // first ApplyBoundaryByOwner pass after Load uses the SAME owner
    // for re-stamp decisions as the pre-save pass. Without this entry,
    // every tile's prev_owner becomes -1 → GSCompanyMode(-1) →
    // ERR_PRECONDITION_INVALID_COMPANY → DemolishTile refused → GS
    // state silently cleared and the marker drifts out of GS tracking.
    out.boundary_signs_owner <- {};
    if (this.boundary_signs_owner != null) {
        foreach (t, owner in this.boundary_signs_owner) {
            out.boundary_signs_owner[t.tostring()] <- owner;
        }
    }
    // Stage 2.0B — persist ownership_matrix (the M2 sticky record). It
    // is rebuilt every monthly tick from per_tile + active_owners +
    // PREV ownership, so without it the first post-load month sees
    // prev_owners = {} and every tile collapses to neutral (or its
    // current claimant). The user-reported bug "empty outpost loses
    // all border markers at grace-end" reproduces immediately after a
    // Save → Load when this dict is reset to empty; persisting it
    // keeps sticky-while-active intact across the save boundary.
    out.ownership_matrix <- {};
    if (this.ownership_matrix != null) {
        foreach (t, owner in this.ownership_matrix) {
            out.ownership_matrix[t.tostring()] <- owner;
        }
    }
    if (this.pending_removal != null) {
        foreach (t, ttl in this.pending_removal) {
            out.pending_removal[t.tostring()] <- ttl;
        }
    }
    if (this.last_known_company_colour != null) {
        foreach (cid, col in this.last_known_company_colour) {
            out.last_known_company_colour[cid.tostring()] <- col;
        }
    }
    // Stage 1.4 — offense state. Preserving outpost_offense_component
    // keeps the one-month-delay radius continuous across a save/load
    // (the GSCargoMonitor window itself is engine-persisted; the first
    // post-load monthly poll resumes from there).
    if (this.outpost_offense_component != null) {
        foreach (id, c in this.outpost_offense_component) {
            out.outpost_offense_component[id.tostring()] <- c;
        }
    }
    if (this.outpost_troops_last_month != null) {
        foreach (id, t in this.outpost_troops_last_month) {
            out.outpost_troops_last_month[id.tostring()] <- t;
        }
    }
    // Stage 1.6 — HQ relocation state.
    if (this.hq_current_tile != null) {
        foreach (cid, tile in this.hq_current_tile) {
            out.hq_current_tile[cid.tostring()] <- tile;
        }
    }
    if (this.company_founding != null) {
        foreach (cid, d in this.company_founding) {
            out.company_founding[cid.tostring()] <- d;
        }
    }
    // Stage 1.7 (#75) — per-company territory-% Goals window rows.
    if (this.territory_goals != null) {
        foreach (cid, gid in this.territory_goals) {
            out.territory_goals[cid.tostring()] <- gid;
        }
    }
    if (this.hq_relocation != null) {
        foreach (cid, e in this.hq_relocation) {
            out.hq_relocation[cid.tostring()] <- {
                target_tile = e.target_tile,
                old_hq_tile = e.old_hq_tile,
                target_date = e.target_date,
                opens_sign  = e.opens_sign,
                closes_sign = e.closes_sign,
            };
        }
    }
    // Stage 1.10 — single-player opening state.
    if (this.welcome_shown != null) {
        foreach (cid, v in this.welcome_shown) {
            out.welcome_shown[cid.tostring()] <- v;
        }
    }
    if (this.welcome_nudge_sent != null) {
        foreach (cid, v in this.welcome_nudge_sent) {
            out.welcome_nudge_sent[cid.tostring()] <- v;
        }
    }
    if (this.hq_seen != null) {
        foreach (cid, v in this.hq_seen) {
            out.hq_seen[cid.tostring()] <- v;
        }
    }
    if (this.gs_funded_industries != null) {
        foreach (iid, v in this.gs_funded_industries) {
            out.gs_funded_industries[iid.tostring()] <- v;
        }
    }
    if (this.hq_reward_paid != null) {
        foreach (cid, v in this.hq_reward_paid) {
            out.hq_reward_paid[cid.tostring()] <- v;
        }
    }
    if (this.outpost_count != null) {
        foreach (cid, n in this.outpost_count) {
            out.outpost_count[cid.tostring()] <- n;
        }
    }
    if (this.outpost_refunded != null) {
        foreach (cid, n in this.outpost_refunded) {
            out.outpost_refunded[cid.tostring()] <- n;
        }
    }
    if (this.hq_corner_warning_sent != null) {
        foreach (cid, v in this.hq_corner_warning_sent) {
            out.hq_corner_warning_sent[cid.tostring()] <- v;
        }
    }
    if (this.pre_hq_industry_warning_sent != null) {
        foreach (cid, v in this.pre_hq_industry_warning_sent) {
            out.pre_hq_industry_warning_sent[cid.tostring()] <- v;
        }
    }
    if (this.pre_hq_raw_warning_sent != null) {
        foreach (cid, v in this.pre_hq_raw_warning_sent) {
            out.pre_hq_raw_warning_sent[cid.tostring()] <- v;
        }
    }
    if (this.welcome_story_page_company != null) {
        foreach (cid, pid in this.welcome_story_page_company) {
            out.welcome_story_page_company[cid.tostring()] <- pid;
        }
    }
    return out;
}

function MainGS::Load(version, data) {
    this.founding_date                  = -1;
    this.human_company                  = -1;
    this.bonus_pending                  = true;
    this.last_processed_month           = -1;
    this.has_prev_marked_for_demolition = false;
    this.victory_achieved               = false;
    this.terraform_configured           = false;
    this.postgen_done                   = false;
    this.territory_goal                 = -1;
    // Stage 2.2B (backlog #115) — day-1 seed idempotency flag. Reset
    // to false so a fresh-loaded game re-seeds on next Tick if the
    // save predates this field (back-compat); the post-load
    // condition below pulls the persisted value when present.
    this.territory_goal_seeded          = false;
    // Stage 2.2B (backlog #123) — DryTheMap guard. Load default
    // false so saves predating this field re-terraform on first
    // reload; persisted value (when present) wins below.
    this.map_dried                      = false;
    this.prev_marked_for_demolition     = {};
    this.outpost_signs                  = {};
    this.outpost_labels                 = {};
    this.outpost_label_number           = {};
    this.outpost_label_owner            = {};
    this.outpost_label_signs            = {};
    this.outpost_audit                  = {};
    this.global_label_counter           = 1;
    this.outpost_warned                 = {};
    this.boundary_signs                 = {};
    this.boundary_signs_owner           = {};
    this.pending_removal                = {};
    this.last_known_company_colour      = {};
    this.outpost_offense_component      = {};
    this.outpost_troops_last_month      = {};
    // Stage 2.0 — rebuild at post-load tick per concept §S2 D-rule.
    this.outpost_mate_in                = {};
    this.outpost_owner                  = {};
    this.ownership_matrix               = {};
    this.outpost_dmg_dealt_lm           = {};
    this.outpost_dmg_received_lm        = {};
    // Training dummy state — persisted across save/load so the dummy
    // doesn't lose its identity (especially the rig_built guard).
    this.training_dummy_iid             = -1;
    this.training_dummy_company         = -1;
    this.training_dummy_rig_built       = false;
    this.last_decay_day                 = -1;
    this.hqcs_object_type               = -1;   // re-resolved lazily from the GRF
    this.hq_current_tile                = {};
    this.hq_relocation                  = {};
    this.company_founding               = {};
    this.territory_goals                = {};
    // Stage 1.10 — single-player opening state.
    this.welcome_shown                  = {};
    this.welcome_nudge_sent             = {};
    this.hq_seen                        = {};
    this.raw_industry_types             = {};   // re-resolved lazily after GRF load
    this.raw_industry_types_resolved    = false;
    this.gs_funded_industries           = {};
    this.welcome_story_page             = -1;
    this.welcome_story_page_company     = {};
    this.hq_reward_paid                 = {};
    this.outpost_count                  = {};
    this.outpost_refunded               = {};
    this.hq_corner_warning_sent         = {};
    this.pre_hq_industry_warning_sent   = {};
    this.pre_hq_raw_warning_sent        = {};
    this.news_suppression_configured    = false;
    this.global_goal                    = -1;
    this.global_standings               = {};

    if (typeof data != "table") {
        GSLog.Warning("Load v" + version + ": unexpected data shape, resetting");
        return;
    }
    if ("founding_date"        in data) this.founding_date        = data.founding_date;
    if ("human_company"        in data) this.human_company        = data.human_company;
    if ("bonus_pending"        in data) this.bonus_pending        = data.bonus_pending;
    if ("last_processed_month" in data) this.last_processed_month = data.last_processed_month;
    if ("has_prev_marked_for_demolition" in data) {
        this.has_prev_marked_for_demolition = data.has_prev_marked_for_demolition;
    }
    if ("victory_achieved" in data) this.victory_achieved = data.victory_achieved;
    if ("terraform_configured" in data) this.terraform_configured = data.terraform_configured;
    if ("postgen_done" in data) this.postgen_done = data.postgen_done;
    if ("training_dummy_iid"       in data) this.training_dummy_iid       = data.training_dummy_iid;
    if ("training_dummy_company"   in data) this.training_dummy_company   = data.training_dummy_company;
    if ("training_dummy_rig_built" in data) this.training_dummy_rig_built = data.training_dummy_rig_built;
    // Re-establish the outpost_owner tag for the dummy Outpost so the
    // post-load pulse pipeline still treats it as an enemy. The
    // outpost_owner dict is rebuilt fresh per the §S2 D-rule; the
    // dummy's tag we know how to re-apply.
    if (this.training_dummy_iid != -1) {
        local tag = (this.training_dummy_company != -1)
                        ? this.training_dummy_company
                        : Config.training_dummy_owner;
        this.outpost_owner[this.training_dummy_iid] <- tag;
    }
    if ("territory_goal" in data) this.territory_goal = data.territory_goal;
    if ("territory_goal_seeded" in data) {
        this.territory_goal_seeded = data.territory_goal_seeded;
    }
    if ("map_dried" in data) {
        this.map_dried = data.map_dried;
    }
    if ("territory_goals" in data && typeof data.territory_goals == "table") {
        foreach (k, v in data.territory_goals) {
            this.territory_goals[k.tointeger()] <- v;
        }
    } else if (this.territory_goal != -1 && this.human_company != -1) {
        // Back-compat: saves predating #75 only have the single human
        // goal; seed the table from it so we don't create a duplicate.
        this.territory_goals[this.human_company] <- this.territory_goal;
    }
    if ("prev_marked_for_demolition" in data &&
        typeof data.prev_marked_for_demolition == "table") {
        foreach (k, _ in data.prev_marked_for_demolition) {
            this.prev_marked_for_demolition[k.tointeger()] <- true;
        }
    }
    if ("outpost_signs" in data && typeof data.outpost_signs == "table") {
        foreach (k, v in data.outpost_signs) {
            this.outpost_signs[k.tointeger()] <- v;
        }
    }
    if ("outpost_labels" in data && typeof data.outpost_labels == "table") {
        foreach (k, v in data.outpost_labels) {
            this.outpost_labels[k.tointeger()] <- v;
        }
    }
    if ("outpost_label_number" in data &&
        typeof data.outpost_label_number == "table") {
        foreach (k, v in data.outpost_label_number) {
            this.outpost_label_number[k.tointeger()] <- v;
        }
    } else {
        // Backwards-compat for saves predating outpost_label_number:
        // parse the trailing integer from the rendered "Colour-N"
        // string so existing Outposts keep their numbers.
        foreach (id, label in this.outpost_labels) {
            local dash = label.find("-");
            if (dash != null) {
                local tail = label.slice(dash + 1);
                try { this.outpost_label_number[id] <- tail.tointeger(); }
                catch (e) { /* leave unset; next Sync will re-mint */ }
            }
        }
    }
    if ("outpost_label_owner" in data &&
        typeof data.outpost_label_owner == "table") {
        foreach (k, v in data.outpost_label_owner) {
            this.outpost_label_owner[k.tointeger()] <- v;
        }
    }
    // Saves pre-2026-06-13 lack outpost_label_owner. Leaving it empty
    // means the first post-load SyncLabels treats every Outpost as
    // "owner unknown" → re-mints under the CURRENT owner's counter.
    // That's the right behaviour (defends against pre-fix duplicates)
    // even though it bumps every Outpost's number by one on first
    // load of an older save.
    if ("outpost_label_signs" in data && typeof data.outpost_label_signs == "table") {
        foreach (k, v in data.outpost_label_signs) {
            this.outpost_label_signs[k.tointeger()] <- v;
        }
    }
    // Stage 2.2 Phase 3 — audit rows. Saves predating this field load
    // with an empty dict; the first SyncLabels pass after load re-seeds
    // each Outpost's founder via the same first-sight branch that
    // covers save-loaded Outposts under pre-2.2 behaviour. Existing
    // capture history for those Outposts is lost (acceptable — Stage
    // 2.0/2.1 saves predate the audit concept).
    if ("outpost_audit" in data && typeof data.outpost_audit == "table") {
        foreach (k, row in data.outpost_audit) {
            local fnd = ("founder" in row) ? row.founder : -1;
            // Stage 2.3d (§6 #11) migration — pre-#11 saves have no
            // logical_owner; default it to the founder (== the engine
            // owner at fund time), a no-op for never-captured Outposts.
            // The next end-of-month DetectAndRecordCaptures re-derives
            // it from the centre tile, so any pre-existing capture state
            // self-heals one month after load.
            local entry = {
                founder           = fnd,
                logical_owner     = ("logical_owner"     in row) ? row.logical_owner     : fnd,
                last_capture_tick = ("last_capture_tick" in row) ? row.last_capture_tick : -1,
                capture_count     = ("capture_count"     in row) ? row.capture_count     : 0,
            };
            this.outpost_audit[k.tointeger()] <- entry;
        }
    }
    if ("global_label_counter" in data) {
        this.global_label_counter = data.global_label_counter;
    }
    // Backwards-compat: saves predating 2026-06-13 carry the old
    // company_label_counter dict. Take the MAX value as the new
    // global counter so no in-flight outpost ever collides with a
    // future-minted one. Outposts loaded from such a save keep their
    // existing outpost_label_number entries; only NEW outposts get
    // numbers from the unified counter.
    if ("company_label_counter" in data &&
        typeof data.company_label_counter == "table") {
        local max_n = (this.global_label_counter != null)
                          ? this.global_label_counter : 1;
        foreach (k, v in data.company_label_counter) {
            if (v > max_n) max_n = v;
        }
        this.global_label_counter = max_n;
    }
    if ("outpost_warned" in data && typeof data.outpost_warned == "table") {
        foreach (k, v in data.outpost_warned) {
            this.outpost_warned[k.tointeger()] <- v;
        }
    }
    if ("boundary_signs" in data && typeof data.boundary_signs == "table") {
        foreach (k, v in data.boundary_signs) {
            this.boundary_signs[k.tointeger()] <- v;
        }
    }
    // Stage 2.0B (2026-06-12) — sibling to boundary_signs above.
    // Persisted to keep prev_owner valid on the first post-load
    // ApplyBoundaryByOwner pass. Saves predating this field load with
    // an empty dict (so the existing-marker re-stamp path falls back
    // to the prev_owner = -1 branch — same behaviour as before the fix,
    // which is the worst case we want to avoid going FORWARD).
    if ("boundary_signs_owner" in data &&
        typeof data.boundary_signs_owner == "table") {
        foreach (k, v in data.boundary_signs_owner) {
            this.boundary_signs_owner[k.tointeger()] <- v;
        }
    }
    // Stage 2.0B (2026-06-12) — M2 sticky record. Without restore the
    // first post-load monthly tick collapses every previously-owned
    // tile to neutral (or the current claimant) and an empty outpost
    // loses ALL of its border markers at grace-end (backlog #100).
    if ("ownership_matrix" in data &&
        typeof data.ownership_matrix == "table") {
        foreach (k, v in data.ownership_matrix) {
            this.ownership_matrix[k.tointeger()] <- v;
        }
    }
    if ("pending_removal" in data && typeof data.pending_removal == "table") {
        foreach (k, v in data.pending_removal) {
            this.pending_removal[k.tointeger()] <- v;
        }
    }
    if ("last_known_company_colour" in data &&
        typeof data.last_known_company_colour == "table") {
        foreach (k, v in data.last_known_company_colour) {
            this.last_known_company_colour[k.tointeger()] <- v;
        }
    }
    if ("outpost_offense_component" in data &&
        typeof data.outpost_offense_component == "table") {
        foreach (k, v in data.outpost_offense_component) {
            this.outpost_offense_component[k.tointeger()] <- v;
        }
    }
    if ("outpost_troops_last_month" in data &&
        typeof data.outpost_troops_last_month == "table") {
        foreach (k, v in data.outpost_troops_last_month) {
            this.outpost_troops_last_month[k.tointeger()] <- v;
        }
    }
    if ("last_decay_day" in data) this.last_decay_day = data.last_decay_day;
    // Stage 1.6 — HQ relocation state.
    if ("hq_current_tile" in data && typeof data.hq_current_tile == "table") {
        foreach (k, v in data.hq_current_tile) {
            this.hq_current_tile[k.tointeger()] <- v;
        }
    }
    if ("company_founding" in data && typeof data.company_founding == "table") {
        foreach (k, v in data.company_founding) {
            this.company_founding[k.tointeger()] <- v;
        }
    }
    if ("hq_relocation" in data && typeof data.hq_relocation == "table") {
        foreach (k, e in data.hq_relocation) {
            this.hq_relocation[k.tointeger()] <- {
                target_tile = e.target_tile,
                old_hq_tile = e.old_hq_tile,
                target_date = e.target_date,
                opens_sign  = e.opens_sign,
                closes_sign = e.closes_sign,
            };
        }
    }
    // Stage 1.10 — single-player opening state.
    if ("welcome_shown" in data && typeof data.welcome_shown == "table") {
        foreach (k, v in data.welcome_shown) {
            this.welcome_shown[k.tointeger()] <- v;
        }
    }
    if ("welcome_nudge_sent" in data &&
        typeof data.welcome_nudge_sent == "table") {
        foreach (k, v in data.welcome_nudge_sent) {
            this.welcome_nudge_sent[k.tointeger()] <- v;
        }
    }
    if ("hq_seen" in data && typeof data.hq_seen == "table") {
        foreach (k, v in data.hq_seen) {
            this.hq_seen[k.tointeger()] <- v;
        }
    }
    if ("gs_funded_industries" in data &&
        typeof data.gs_funded_industries == "table") {
        foreach (k, v in data.gs_funded_industries) {
            this.gs_funded_industries[k.tointeger()] <- v;
        }
    }
    if ("welcome_story_page" in data) {
        this.welcome_story_page = data.welcome_story_page;
    }
    if ("hq_reward_paid" in data &&
        typeof data.hq_reward_paid == "table") {
        foreach (k, v in data.hq_reward_paid) {
            this.hq_reward_paid[k.tointeger()] <- v;
        }
    }
    if ("outpost_count" in data &&
        typeof data.outpost_count == "table") {
        foreach (k, n in data.outpost_count) {
            this.outpost_count[k.tointeger()] <- n;
        }
    }
    // V1.13 §4 port (Stage 2.2B, 2026-06-18) — restore outpost_refunded
    // when persisted; for pre-v14 saves back-fill from outpost_count
    // capped by free_quota so ReconcileOutpostRefunds doesn't
    // double-pay refunds the player already received on the previous
    // GS version.
    if ("outpost_refunded" in data &&
        typeof data.outpost_refunded == "table") {
        foreach (k, n in data.outpost_refunded) {
            this.outpost_refunded[k.tointeger()] <- n;
        }
    } else {
        local fq = Config.outpost_free_count;
        foreach (cid, n in this.outpost_count) {
            local capped = (n < fq) ? n : fq;
            this.outpost_refunded[cid] <- capped;
        }
        if (this.outpost_count.len() > 0) {
            GSLog.Info("[refund] Load back-fill: pre-v14 save — set " +
                       "outpost_refunded = min(outpost_count, " + fq +
                       ") for " + this.outpost_count.len() +
                       " compan(y/ies).");
        }
    }
    if ("hq_corner_warning_sent" in data &&
        typeof data.hq_corner_warning_sent == "table") {
        foreach (k, v in data.hq_corner_warning_sent) {
            this.hq_corner_warning_sent[k.tointeger()] <- v;
        }
    }
    if ("pre_hq_industry_warning_sent" in data &&
        typeof data.pre_hq_industry_warning_sent == "table") {
        foreach (k, v in data.pre_hq_industry_warning_sent) {
            this.pre_hq_industry_warning_sent[k.tointeger()] <- v;
        }
    }
    if ("pre_hq_raw_warning_sent" in data &&
        typeof data.pre_hq_raw_warning_sent == "table") {
        foreach (k, v in data.pre_hq_raw_warning_sent) {
            this.pre_hq_raw_warning_sent[k.tointeger()] <- v;
        }
    }
    if ("welcome_story_page_company" in data &&
        typeof data.welcome_story_page_company == "table") {
        foreach (k, pid in data.welcome_story_page_company) {
            this.welcome_story_page_company[k.tointeger()] <- pid;
        }
    }
    if ("news_suppression_configured" in data) {
        this.news_suppression_configured = data.news_suppression_configured;
    }
    if ("global_goal" in data) {
        this.global_goal = data.global_goal;
    }
    if ("global_standings" in data && typeof data.global_standings == "table") {
        foreach (k, v in data.global_standings) {
            this.global_standings[k.tointeger()] <- v;
        }
    }

    // Stage 2.0B (2026-06-12) — post-Load reconciliation pass.
    //
    // The GS tracks boundary markers in two places:
    //   - boundary_signs[tile] = engine marker id (sign id or sentinel
    //     `1` for object mode), the GS-side record that a marker
    //     EXISTS at that tile.
    //   - the actual engine object on the map (an Auz Fences object
    //     or a sign), which is the only thing the player SEES.
    //
    // openttd persists the engine objects independently of the GS's
    // `out.boundary_signs` dict. If during play the GS state and the
    // engine objects drifted apart (e.g. the empty-outpost bug fixed
    // here by persisting ownership_matrix + boundary_signs_owner left
    // boundary_signs populated but caused the engine to demolish the
    // visible objects), the save can land with boundary_signs entries
    // for tiles whose engine object is already gone. After Load, the
    // first ApplyBoundaryByOwner pass would then SKIP those tiles
    // ("tile already in boundary_signs → no placement") and the
    // player keeps seeing a blank perimeter.
    //
    // Reconcile by clearing boundary_signs + pending_removal on Load
    // and letting the first post-load monthly tick re-derive both
    // from ownership_matrix (which IS persisted) via the normal
    // ComputeBoundaryByOwner + ApplyBoundaryByOwner flow. Existing
    // engine objects that DO still exist are re-tracked when their
    // tile is in the new boundary; orphan objects (boundary shrunk
    // mid-save) are demolished by the union-sweep removal pass.
    //
    // pending_removal is also cleared because its TTLs reference
    // boundary_signs entries that are now gone — without the matching
    // boundary_signs entry, ApplyBorderDecay would skip the tile and
    // the entries would stick around as dead weight. The first
    // ApplyBoundaryByOwner re-schedules anything that needs to fade.
    this.boundary_signs   = {};
    this.pending_removal  = {};

    GSLog.Info("");
    GSLog.Info("[load] Save file restored. Version recorded: " + version);
    GSLog.Info("  - Reconciled: boundary_signs + pending_removal cleared;");
    GSLog.Info("    first monthly tick will re-derive markers from ownership_matrix.");
    GSLog.Info("  - Founding date:    " +
               (this.founding_date == -1 ? "not yet (no company)" :
                _FormatDate(this.founding_date)));
    GSLog.Info("  - Human company id: " + this.human_company);
    GSLog.Info("  - Cash bonus pending: " + this.bonus_pending);
    GSLog.Info("  - Outposts with borders drawn: " + this.outpost_signs.len());
    GSLog.Info("  - Tiles in prev_marked_for_demolition: " +
               this.prev_marked_for_demolition.len());
    GSLog.Info("  - has_prev_marked_for_demolition: " +
               this.has_prev_marked_for_demolition);
    GSLog.Info("  - victory_achieved: " + this.victory_achieved);
    GSLog.Info("");
}
