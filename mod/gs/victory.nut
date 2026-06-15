/*
 * victory.nut — Stage 2.0B per-domain module.
 *
 * Victory / loss orchestration: win popups, surrender, time-limit, tile-ratio threshold, per-company territory goal updates.
 *
 * Pure refactor: every method below was lifted verbatim from
 * mod/gs/main.nut. See design/stage2.0b_tasks.md.
 */


function MainGS::EndOfMatchYear(company_id) {
    local founded = -1;
    if (this.company_founding != null &&
        company_id in this.company_founding) {
        founded = this.company_founding[company_id];
    } else if (this.founding_date != -1) {
        founded = this.founding_date;
    }
    if (founded == -1) {
        return GSDate.GetYear(GSDate.GetCurrentDate()) + 3;
    }
    local end_date = this.DateAddMonths(founded, Config.match_months);
    return GSDate.GetYear(end_date);
}

// Fire a victory pop-up for `cid` with the given title + body text.
// Generic over win condition: CheckVictory's tile-ratio threshold
// calls this with the current map-coverage wording; Stage 2.x
// triggers (HQ engulfment, last-standing, time-limit winner) will
// call the same helper with their own wording.
//
// Modal goes via GSGoal.Question (QT_INFORMATION, OK button). Falls
// back to a GSNews ticker if Question refuses. The unique-id offset
// (2000+cid) keeps victory question events distinct from the welcome
// modal (1000+cid).
function MainGS::ShowVictoryPopup(cid, log_label, body) {
    local QID  = 2000 + cid;
    local fired = GSGoal.Question(QID, cid, body,
                                  GSGoal.QT_INFORMATION, GSGoal.BUTTON_OK);
    if (!fired) {
        GSLog.Info("[victory] Question modal refused; news fallback for " +
                   "company " + cid + " (" + log_label + ").");
        GSNews.Create(GSNews.NT_GENERAL, body, cid, GSNews.NR_NONE, 0);
    } else {
        GSLog.Info("[victory] Pop-up fired for company " + cid +
                   " (" + log_label + ").");
    }
}

// Loss pop-up — mirror of ShowVictoryPopup, used by every loss
// condition (HQ engulfment, voluntary surrender, time-limit
// non-winner, tile-ratio non-winner). QID offset (3000+cid) keeps
// it distinct from welcome (1000+cid) and victory (2000+cid).
function MainGS::ShowLossPopup(cid, log_label, body) {
    local QID  = 3000 + cid;
    local fired = GSGoal.Question(QID, cid, body,
                                  GSGoal.QT_INFORMATION, GSGoal.BUTTON_OK);
    if (!fired) {
        GSLog.Info("[loss] Question modal refused; news fallback for " +
                   "company " + cid + " (" + log_label + ").");
        GSNews.Create(GSNews.NT_GENERAL, body, cid, GSNews.NR_NONE, 0);
    } else {
        GSLog.Info("[loss] Pop-up fired for company " + cid +
                   " (" + log_label + ").");
    }
}

// ════════════════════════════════════════════════════════════════
// Win / loss orchestrators — one per concept §11 condition. Each
// generates appropriately-addressed pop-ups for every affected
// company (winner gets victory, every other live company gets the
// matching loss notification). Caller is responsible for the
// underlying state mutation (bankruptcy, victory_achieved flag,
// etc.); these helpers only handle the user-facing surface.
//
// Stage 1.10 only wires one of these (tile-ratio sudden-death,
// via CheckVictory). The other three are infrastructure for
// Stage 2.x — wire them from the matching trigger when it lands.
// ════════════════════════════════════════════════════════════════

// Return the list of company ids OTHER than `winner_cid` that are
// still alive. Used by the win-announcement helpers to address loss
// popups at the survivors of a sudden-death.
function MainGS::_LiveOpponents(winner_cid) {
    local out = [];
    if (this.company_founding == null) return out;
    foreach (cid, _ in this.company_founding) {
        if (cid == winner_cid) continue;
        if (GSCompany.ResolveCompanyID(cid) == GSCompany.COMPANY_INVALID) continue;
        out.append(cid);
    }
    return out;
}

// (a) Sudden-death tile-ratio win. `pct` is the winning share for
// the body wording. Winner gets victory; survivors get a loss notice
// telling them who hit the threshold.
function MainGS::AnnounceTileRatioVictory(winner_cid, pct) {
    local tgt_pct = (Config.victory_tile_ratio * 100.0).tointeger();
    local win_body = "Victory! Your Outposts now hold " + pct +
        "% of the map, meeting the " + tgt_pct +
        "% sudden-death threshold.\n\n" +
        "The match continues if you want to keep building, but the " +
        "Warworks rules consider the war won.";
    this.ShowVictoryPopup(winner_cid,
        "tile-ratio win at " + pct + "%", win_body);

    local loss_body = "Defeat. An opposing company has claimed " +
        tgt_pct + "% of the map and won the Warworks campaign by " +
        "sudden death.";
    foreach (op in this._LiveOpponents(winner_cid)) {
        this.ShowLossPopup(op, "tile-ratio loss", loss_body);
    }
}

// (b) HQ engulfed by enemy territory. The engulfed company loses;
// surviving opponents are notified separately when the engine's
// bankruptcy + last-standing detection fires their own announcement.
// Stage 1.6 wires this from CheckHQEnemyTerritoryLoss; the loss
// path is still stubbed (no enemy in Stage 1).
function MainGS::AnnounceHQEngulfment(loser_cid) {
    local body = "Defeat. Your headquarters has fallen inside enemy " +
        "territory. Your company has been disbanded.";
    this.ShowLossPopup(loser_cid, "HQ engulfment", body);
}

// (c) Voluntary surrender via Story Page button. The surrendering
// company gets a confirmation-style loss notification; survivors
// are not addressed here (the last-standing announcer handles that
// when only one remains).
function MainGS::AnnounceVoluntarySurrender(cid) {
    local body = "Surrender accepted. Your company has been disbanded " +
        "and removed from the match.";
    this.ShowLossPopup(cid, "voluntary surrender", body);
}

// (d) Last company standing. Fires after a bankruptcy / surrender
// reduces the live count to one. No loss popup — the eliminated
// company already saw its own loss popup when it fell.
function MainGS::AnnounceLastStanding(winner_cid) {
    local body = "Victory! Your last remaining opponent has fallen. " +
        "The Warworks campaign is yours.";
    this.ShowVictoryPopup(winner_cid, "last standing", body);
}

// (e) Time-limit expiry. Winner is the company with the largest
// territory at that moment. All other live companies get a loss
// popup naming the metric.
function MainGS::AnnounceTimeLimit(winner_cid) {
    local win_body = "Victory! The match clock has run out and your " +
        "territory is the largest. The Warworks campaign is yours.";
    this.ShowVictoryPopup(winner_cid, "time-limit win", win_body);

    local loss_body = "Defeat. The match clock has run out. An " +
        "opposing company held the largest territory.";
    foreach (op in this._LiveOpponents(winner_cid)) {
        this.ShowLossPopup(op, "time-limit loss", loss_body);
    }
}

// STUB (Stage 1.6): bankruptcy itself not wired until Stage 2.4 —
// no enemy can engulf an HQ in single-player so this only ever
// runs via test fixtures. Stage 1.10 added the user-facing pop-up:
// the loser sees a defeat modal even though the engine-side
// bankruptcy is still log-only. When Stage 2.4 wires the real
// CmdCompanyCtrl(Delete) path, leave the AnnounceHQEngulfment
// call in place ahead of the bankruptcy command so the popup
// reaches the player before their company is gone.
function MainGS::TriggerCompanyLoss(company) {
    this.AnnounceHQEngulfment(company);
    GSLog.Warning("[hq-loss] STUB TriggerCompanyLoss(" + company + ") — " +
                  "loss popup fired; bankruptcy path still stubbed until Stage 2.4.");
}

// Show each company's territory coverage in the Goals window, refreshed
// each monthly victory check. `shares` is an array of
// { company, pct } rows; the goal for each company is created once
// (keyed in this.territory_goals) then its text is updated in place.
// Written as a loop so it generalises to Stage 2's N-company game; at
// 1.7 the array carries a single (human) row.
function MainGS::UpdateTerritoryGoal(shares, tgt_pct) {
    if (this.territory_goals == null) this.territory_goals = {};

    // Per-company goals — visible to the owning company only. Text
    // shows just that company's current share.
    foreach (row in shares) {
        local company = (row.company == -1)
            ? GSCompany.COMPANY_INVALID : row.company;
        local label = (row.company == this.human_company || row.company == -1)
            ? "Your territory" : (this.ColourName(this.CompanyColour(row.company)) + " territory");
        local txt = label + ": " + row.pct + "%";
        local existing = (row.company in this.territory_goals)
            ? this.territory_goals[row.company] : -1;
        if (existing == -1 || !GSGoal.IsValidGoal(existing)) {
            local gid = GSGoal.New(company, txt, GSGoal.GT_NONE, 0);
            this.territory_goals[row.company] <- (gid == null ? -1 : gid);
            if (row.company == this.human_company) {
                this.territory_goal = this.territory_goals[row.company];
            }
        } else {
            GSGoal.SetText(existing, txt);
        }
    }

    // Global goal — visible to every company under the "Global" tab.
    // Shows the win threshold + current leader (single-player Stage
    // 1.10 = the only company; Stage 2.x extends to N companies).
    local leader_pct = 0;
    foreach (row in shares) {
        if (row.pct > leader_pct) leader_pct = row.pct;
    }
    local global_txt = "Sudden-death victory at " + tgt_pct +
        "% map coverage. Current leader: " + leader_pct + "%.";
    if (this.global_goal == -1 || !GSGoal.IsValidGoal(this.global_goal)) {
        local ggid = GSGoal.New(GSCompany.COMPANY_INVALID, global_txt,
                                GSGoal.GT_NONE, 0);
        this.global_goal = (ggid == null) ? -1 : ggid;
    } else {
        GSGoal.SetText(this.global_goal, global_txt);
    }
}

// Reads ownership_matrix (the master, persisted) to derive each
// company's claimed-tile share. Stage 2.2 Phase 6 — per-company:
// every distinct owner in the matrix contributes one share row, and
// the win check fires for whichever company crosses
// Config.victory_tile_ratio first. Tiebreak (multiple companies cross
// the threshold in the same monthly tick) = highest tile count, then
// lowest company id. The per-company goal lines are still rendered
// via UpdateTerritoryGoal; the global goal shows the current leader.
function MainGS::CheckVictory() {
    local map_x = GSMap.GetMapSizeX();
    local map_y = GSMap.GetMapSizeY();
    local buildable = (map_x - 2) * (map_y - 2);
    if (buildable <= 0) return;

    // Count tiles per distinct owner. Neutral (-1) is absent from the
    // matrix and contributes nothing.
    local per_owner = {};
    if (this.ownership_matrix != null) {
        foreach (t, owner in this.ownership_matrix) {
            if (owner == -1) continue;
            if (!(owner in per_owner)) per_owner[owner] <- 0;
            per_owner[owner] += 1;
        }
    }

    local target  = Config.victory_tile_ratio;
    local tgt_pct = (target * 100.0).tointeger();

    // Build the share rows. Include any active human/AI company even
    // if it owns zero tiles so its 0% goal-window row is present.
    local seen = {};
    foreach (cid, _ in per_owner) seen[cid] <- true;
    if (this.company_founding != null) {
        foreach (cid, _ in this.company_founding) {
            if (GSCompany.ResolveCompanyID(cid) == GSCompany.COMPANY_INVALID) continue;
            if (!(cid in seen)) seen[cid] <- true;
        }
    }
    local shares = [];
    foreach (cid, _ in seen) {
        local tiles = (cid in per_owner) ? per_owner[cid] : 0;
        local ratio = tiles.tofloat() / buildable.tofloat();
        local pct   = (ratio * 100.0).tointeger();
        shares.append({ company = cid, pct = pct, tiles = tiles });
    }
    this.UpdateTerritoryGoal(shares, tgt_pct);

    GSLog.Info("");
    GSLog.Info("[victory] Map coverage check (multi-company):");
    GSLog.Info("  - Buildable map tiles (excluding void border): " + buildable);
    foreach (row in shares) {
        GSLog.Info("  - Company " + row.company + ": " + row.tiles +
                   " tiles (" + row.pct + "%)");
    }
    GSLog.Info("  - Win threshold: " + tgt_pct + "%");

    if (this.victory_achieved) {
        GSLog.Info("  - Status: VICTORY already achieved earlier. Game continues.");
        return;
    }

    // Pick the leader: highest tile count, lowest company id on tie.
    // Among the leaders, the win triggers iff their ratio >= target.
    local winner_cid   = -1;
    local winner_tiles = -1;
    foreach (row in shares) {
        if (row.tiles > winner_tiles ||
            (row.tiles == winner_tiles && row.company < winner_cid)) {
            winner_cid   = row.company;
            winner_tiles = row.tiles;
        }
    }
    if (winner_cid == -1) return;

    local winner_ratio = winner_tiles.tofloat() / buildable.tofloat();
    if (winner_ratio < target) {
        local needed = (target * buildable).tointeger() - winner_tiles;
        if (needed > 0) {
            GSLog.Info("  - Status: Not yet. Leader is company " + winner_cid +
                       "; needs " + needed + " more tile(s) to win.");
        }
        return;
    }

    local winner_pct = (winner_ratio * 100.0).tointeger();
    this.victory_achieved = true;
    GSLog.Info("");
    GSLog.Info("************************************************************");
    GSLog.Info("                STAGE 2 VICTORY — TILE RATIO");
    GSLog.Info("************************************************************");
    GSLog.Info("  Winner: company " + winner_cid);
    GSLog.Info("  Tiles claimed: " + winner_tiles + " of " + buildable +
               " (" + winner_pct + "%)");
    GSLog.Info("  Target:        " + tgt_pct + "%");
    GSLog.Info("  Game continues; this flag will not fire again.");
    GSLog.Info("************************************************************");
    this.AnnounceTileRatioVictory(winner_cid, winner_pct);
}

// Stage 2.2 Phase 7 — match-end / time-limit fallback. At
// `founding_date + Config.match_months` (per concept §1.10 L5 / §11),
// end the match and award victory to the company with the largest
// territory at that moment. Tiebreak rule mirrors CheckVictory:
// highest tiles, then lowest company id. Single-shot — guarded by
// victory_achieved so the announcement does not repeat after
// AnnounceTimeLimit / AnnounceTileRatioVictory has already fired.
//
// Founding date used here is `this.founding_date` — the FIRST company
// the GS registered (Stage 1 single-company anchor). Multi-company
// games conventionally have all companies founded at the same start
// tick, so this matches the player's mental "30-month match clock"
// regardless of how many companies joined.
function MainGS::CheckTimeLimit() {
    if (this.victory_achieved) return;
    if (this.founding_date == -1) return;
    local map_x = GSMap.GetMapSizeX();
    local map_y = GSMap.GetMapSizeY();
    local buildable = (map_x - 2) * (map_y - 2);
    if (buildable <= 0) return;

    local end_date = this.DateAddMonths(this.founding_date, Config.match_months);
    local now = GSDate.GetCurrentDate();
    if (now < end_date) return;

    // Tally tiles per owner, same path as CheckVictory.
    local per_owner = {};
    if (this.ownership_matrix != null) {
        foreach (t, owner in this.ownership_matrix) {
            if (owner == -1) continue;
            if (!(owner in per_owner)) per_owner[owner] <- 0;
            per_owner[owner] += 1;
        }
    }
    // Seed every live company so a 0-tile leader is still picked over
    // a totally-empty matrix (winner is "least-bad survivor" rather
    // than "no winner at all").
    if (this.company_founding != null) {
        foreach (cid, _ in this.company_founding) {
            if (GSCompany.ResolveCompanyID(cid) == GSCompany.COMPANY_INVALID) continue;
            if (!(cid in per_owner)) per_owner[cid] <- 0;
        }
    }
    if (per_owner.len() == 0) return;

    local winner_cid   = -1;
    local winner_tiles = -1;
    foreach (cid, tiles in per_owner) {
        if (tiles > winner_tiles ||
            (tiles == winner_tiles && cid < winner_cid)) {
            winner_cid   = cid;
            winner_tiles = tiles;
        }
    }
    if (winner_cid == -1) return;

    this.victory_achieved = true;
    local pct = (winner_tiles.tofloat() / buildable.tofloat() * 100.0).tointeger();
    GSLog.Info("");
    GSLog.Info("************************************************************");
    GSLog.Info("                STAGE 2 MATCH END — TIME LIMIT");
    GSLog.Info("************************************************************");
    GSLog.Info("  Founding date:  " + _FormatDate(this.founding_date));
    GSLog.Info("  End date:       " + _FormatDate(end_date) +
               " (founding + " + Config.match_months + " months)");
    GSLog.Info("  Current date:   " + _FormatDate(now));
    GSLog.Info("  Winner: company " + winner_cid + " with " + winner_tiles +
               " tiles (" + pct + "%)");
    GSLog.Info("************************************************************");
    this.AnnounceTimeLimit(winner_cid);
}
