/*
 * main.nut — Stage 1 MainGS.
 *
 * Implements Phase 3 of design/stage1_tasks.md.
 *
 * Algorithm (executed only at end-of-month):
 *
 *   1. Determine which Outposts are "effectively stocked":
 *        - During founding grace (first N months): ALL company-owned
 *          Outposts behave as if stocked, regardless of real stockpile.
 *        - After grace: stocked iff GetStockpiledCargo > 0.
 *
 *   2. Sync signs: each effectively-stocked Outpost has its 41x41
 *      Chebyshev perimeter signs drawn; each non-stocked Outpost has
 *      its signs removed. Border state therefore changes only at
 *      monthly boundaries.
 *
 *   3. If still in grace: stop. No demolition, prev_marked untouched.
 *
 *   4. Build the claim matrix from effectively-stocked Outposts. (For
 *      "post-grace" runs, this means stocked = stockpile > 0.)
 *
 *   5. Scan the map. For every tile not in claim that's either:
 *        (a) owned by the human company, or
 *        (b) an Outpost industry tile,
 *      add it to current_marked_for_demolition.
 *
 *   6. For every tile in current_marked_for_demolition that was ALSO
 *      in prev_marked_for_demolition, demolish under a GSCompanyMode
 *      of the human company.
 *
 *   7. prev_marked_for_demolition = current_marked_for_demolition.
 *
 * Two-month grace per neutralisation falls out naturally: a tile
 * must be marked at two successive month-ends before it dies.
 */

require("config.nut");

// --- helpers --------------------------------------------------------

function _abs(v) { return v < 0 ? -v : v; }
function _max(a, b) { return a > b ? a : b; }

function _MonthKey(date) {
    return GSDate.GetYear(date) * 12 + GSDate.GetMonth(date);
}

function _MonthName(m) {
    local names = ["", "January", "February", "March", "April", "May", "June",
                   "July", "August", "September", "October", "November", "December"];
    if (m < 1 || m > 12) return "Month" + m;
    return names[m];
}

function _FormatDate(date) {
    // European long-form: "15 May 2026".
    return GSDate.GetDayOfMonth(date) + " " +
           _MonthName(GSDate.GetMonth(date)) + " " +
           GSDate.GetYear(date);
}

function _Pad(s, width) {
    local out = s.tostring();
    while (out.len() < width) out = out + " ";
    return out;
}

// --- MainGS ---------------------------------------------------------

class MainGS extends GSController {
    // NewGRF-resolved IDs
    outpost_type     = -1;
    goods_cargo      = -1;

    // Company / founding tracking
    human_company    = -1;
    founding_date    = -1;
    bonus_pending    = true;

    // Monthly tick boundary
    last_processed_month = -1;

    // Signs currently drawn: industry_id -> array of sign_id
    outpost_signs                  = null;

    // Warning-state machine per Outpost:
    //   1 = "out of supplies" first-news sent
    //   2 = "infrastructure being demolished" second-news sent
    // Reset to absent on revival or when Outpost vanishes.
    outpost_warned                 = null;

    // Demolition matrices
    prev_marked_for_demolition     = null;   // tile_index -> true
    has_prev_marked_for_demolition = false;

    // Victory state (one-shot; set true once threshold reached)
    victory_achieved               = false;
}

// --- entry point ----------------------------------------------------

function MainGS::Start() {
    GSLog.Info("============================================================");
    GSLog.Info("  Outpost Game Script — Stage 1 prototype");
    GSLog.Info("  Started at " + _FormatDate(GSDate.GetCurrentDate()));
    GSLog.Info("  Config: grace=" + Config.grace_months +
               " months, radius=" + Config.territory_radius +
               ", victory ratio=" + Config.victory_tile_ratio);
    GSLog.Info("============================================================");

    if (this.outpost_signs              == null) this.outpost_signs              = {};
    if (this.outpost_warned             == null) this.outpost_warned             = {};
    if (this.prev_marked_for_demolition == null) this.prev_marked_for_demolition = {};

    // Force the game setting that allows multiple industries of the
    // same type per town. Without this, OpenTTD's
    // FindTownForIndustry() rejects a second Outpost in any town
    // that already has one — and the rejection happens before our
    // location_check callback can override it.
    this.EnableMultipleIndustryPerTown();

    while (true) {
        this.DrainEvents();

        if (this.outpost_type == -1) {
            this.outpost_type = this.FindOutpostType();
            if (this.outpost_type != -1) {
                GSLog.Info("Outpost industry type id = " + this.outpost_type);
            }
        }
        if (this.goods_cargo == -1) {
            this.goods_cargo = this.FindGoodsCargo();
            if (this.goods_cargo != -1) {
                GSLog.Info("Goods cargo id = " + this.goods_cargo);
            }
        }

        this.MaybeProcessMonth();

        GSController.Sleep(74);   // ~1 game day
    }
}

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

function MainGS::DrainEvents() {
    while (GSEventController.IsEventWaiting()) {
        local e = GSEventController.GetNextEvent();
        if (e.GetEventType() != GSEvent.ET_COMPANY_NEW) continue;

        local ce  = GSEventCompanyNew.Convert(e);
        local cid = ce.GetCompanyID();
        this.human_company = cid;
        this.founding_date = GSDate.GetCurrentDate();
        GSLog.Info("");
        GSLog.Info("[event] New company created.");
        GSLog.Info("  Company ID:    " + cid);
        GSLog.Info("  Founding date: " + _FormatDate(this.founding_date));
        GSLog.Info("  Grace period:  " + Config.grace_months +
                   " months (ends approximately " +
                   _MonthName(((GSDate.GetMonth(this.founding_date) - 1 +
                                Config.grace_months) % 12) + 1) +
                   " " + (GSDate.GetYear(this.founding_date) +
                   ((GSDate.GetMonth(this.founding_date) - 1 + Config.grace_months) / 12)) +
                   ")");
        if (this.bonus_pending && Config.starter_cash_bonus > 0) {
            GSCompany.ChangeBankBalance(
                cid,
                Config.starter_cash_bonus,
                GSCompany.EXPENSES_OTHER,
                GSMap.TILE_INVALID
            );
            GSLog.Info("  Starter bonus granted: " + Config.starter_cash_bonus);
            this.bonus_pending = false;
        }
        GSLog.Info("");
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

function MainGS::FindGoodsCargo() {
    local list = GSCargoList();
    foreach (cargo_id, _ in list) {
        if (GSCargo.GetCargoLabel(cargo_id) == "GOOD") {
            GSLog.Info("[setup] Goods cargo resolved: cargo id = " + cargo_id +
                       " (label 'GOOD')");
            return cargo_id;
        }
    }
    return -1;
}

// Returns table { list = [{ id, centre, stockpile, stocked }], seen = {id:true} }.
// `stocked` is the "effective stocked" flag: true during grace for
// every Outpost regardless of stockpile, else stockpile > 0.
function MainGS::GatherOutposts(in_grace) {
    local list = [];
    local seen = {};
    local all  = GSIndustryList();
    foreach (industry_id, _ in all) {
        if (GSIndustry.GetIndustryType(industry_id) != this.outpost_type) continue;
        local s = GSIndustry.GetStockpiledCargo(industry_id, this.goods_cargo);
        list.append({
            id        = industry_id,
            centre    = GSIndustry.GetLocation(industry_id),
            stockpile = s,
            stocked   = in_grace || (s > 0),
        });
        seen[industry_id] <- true;
    }
    return { list = list, seen = seen };
}

// --- signs (monthly) -----------------------------------------------

function MainGS::SyncSigns(outposts, in_grace) {
    local drawn = 0;
    local removed = 0;
    local unchanged = 0;
    local vanished_cleaned = 0;
    local news_first = 0;
    local news_second = 0;

    foreach (op in outposts.list) {
        local has = (op.id in this.outpost_signs);
        if (op.stocked && !has) {
            // Newly stocked (or first draw after fund). Revival
            // clears the warning state.
            this.DrawSigns(op.id, op.centre);
            drawn++;
            if (op.id in this.outpost_warned) {
                delete this.outpost_warned[op.id];
            }
        } else if (!op.stocked && has) {
            // Just depleted. First-stage warning.
            this.RemoveSigns(op.id);
            removed++;
            if (!in_grace) {
                if (this.AnnounceDepletion(op.id)) news_first++;
                this.outpost_warned[op.id] <- 1;
            }
        } else if (!op.stocked && !has) {
            // Still empty. If the Outpost has had a first warning
            // (i.e. was stocked and then depleted), this is the
            // "infrastructure being demolished" event.
            unchanged++;
            if (!in_grace &&
                (op.id in this.outpost_warned) &&
                this.outpost_warned[op.id] == 1) {
                if (this.AnnounceDemolition(op.id)) news_second++;
                this.outpost_warned[op.id] = 2;
            }
        } else {
            // stocked && has — normal continuing operation.
            unchanged++;
        }
    }
    // Clean up signs for vanished Outposts.
    local gone = [];
    foreach (id, _ in this.outpost_signs) {
        if (!(id in outposts.seen)) gone.append(id);
    }
    foreach (id in gone) {
        this.RemoveSigns(id);
        vanished_cleaned++;
    }
    // Clean up warning state for vanished Outposts.
    local gone_w = [];
    foreach (id, _ in this.outpost_warned) {
        if (!(id in outposts.seen)) gone_w.append(id);
    }
    foreach (id in gone_w) delete this.outpost_warned[id];

    GSLog.Info("[border sync] Border updates this month:");
    GSLog.Info("  - " + drawn + " border(s) drawn (Outposts newly stocked)");
    GSLog.Info("  - " + removed + " border(s) removed (Outposts newly empty)");
    GSLog.Info("  - " + unchanged + " border(s) unchanged");
    if (vanished_cleaned > 0) {
        GSLog.Info("  - " + vanished_cleaned +
                   " orphan border(s) cleaned up (Outpost no longer exists)");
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

function MainGS::AnnounceDemolition(industry_id) {
    local raw_name = GSIndustry.GetName(industry_id);
    local name = (raw_name == null) ? ("Outpost #" + industry_id) : raw_name;

    local SCC_RED  = "\xEE\x81\x85";
    local WARN_SYM = "\xE2\x9A\xA0";

    local text = SCC_RED + WARN_SYM + " " + name +
        " has been unsupplied for two months. Infrastructure inside " +
        "its former territory is being demolished now.";

    // NT_ACCIDENT for the stronger framing — this is a "lost" event.
    local ok = GSNews.Create(
        GSNews.NT_ACCIDENT,
        text,
        this.human_company,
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
    local ok = GSNews.Create(
        GSNews.NT_GENERAL,
        text,
        this.human_company,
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

function MainGS::DrawSigns(industry_id, centre) {
    local cx = GSMap.GetTileX(centre);
    local cy = GSMap.GetTileY(centre);
    local map_x = GSMap.GetMapSizeX();
    local map_y = GSMap.GetMapSizeY();
    local r = Config.territory_radius;
    local sign_text = Config.sign_character;
    local signs = [];

    for (local dx = -r; dx <= r; dx++) {
        for (local dy = -r; dy <= r; dy++) {
            if (_max(_abs(dx), _abs(dy)) != r) continue;
            local x = cx + dx;
            local y = cy + dy;
            if (x < 1 || y < 1 || x >= map_x - 1 || y >= map_y - 1) continue;
            local t = GSMap.GetTileIndex(x, y);
            if (!GSMap.IsValidTile(t)) continue;
            local sid = GSSign.BuildSign(t, sign_text);
            if (GSSign.IsValidSign(sid)) signs.append(sid);
        }
    }
    this.outpost_signs[industry_id] <- signs;
    GSLog.Info("    > Drew border for Outpost #" + industry_id +
               " (" + signs.len() + " perimeter signs at " +
               "Chebyshev radius " + r + ")");
}

function MainGS::RemoveSigns(industry_id) {
    if (!(industry_id in this.outpost_signs)) return;
    local signs = this.outpost_signs[industry_id];
    local n = signs.len();
    foreach (s in signs) GSSign.RemoveSign(s);
    delete this.outpost_signs[industry_id];
    GSLog.Info("    > Removed border for Outpost #" + industry_id +
               " (" + n + " signs deleted)");
}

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

    if (this.founding_date == -1) {
        GSLog.Info("[skip] No company has been founded yet. No work to do.");
        return;
    }
    if (this.outpost_type == -1 || this.goods_cargo == -1) {
        GSLog.Info("[skip] Outpost industry type or Goods cargo not yet");
        GSLog.Info("       resolved. Waiting until next month.");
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

    // Step 1+2: gather Outposts, sync signs.
    local outposts = this.GatherOutposts(in_grace);
    this.LogOutpostInventory(outposts, in_grace);
    this.SyncSigns(outposts, in_grace);

    if (in_grace) {
        GSLog.Info("");
        GSLog.Info("[done] In grace. No demolition this month.");
        GSLog.Info("       prev_marked_for_demolition is unchanged.");
        GSLog.Info("");
        return;
    }

    // Step 4: claim matrix.
    GSLog.Info("");
    local claim = this.BuildClaimMatrix(outposts);

    // Victory check uses the same claim matrix.
    this.CheckVictory(claim);

    // Step 5+6: scan + demolish.
    GSLog.Info("");
    local current_marked_for_demolition = this.ScanAndDemolish(claim);

    // Step 7: rotate.
    GSLog.Info("");
    GSLog.Info("[bookkeeping] Rotating demolition lists for next month:");
    GSLog.Info("  - prev_marked_for_demolition now contains " +
               current_marked_for_demolition.len() + " tile(s)");
    GSLog.Info("  - these will be checked at the next month-end");
    this.prev_marked_for_demolition = current_marked_for_demolition;
    this.has_prev_marked_for_demolition = true;
    GSLog.Info("");
}

function MainGS::LogOutpostInventory(outposts, in_grace) {
    local n = outposts.list.len();
    if (n == 0) {
        GSLog.Info("[inventory] No Outposts on the map.");
        return;
    }
    GSLog.Info("[inventory] " + n + " Outpost(s) on the map:");
    foreach (op in outposts.list) {
        local cx = GSMap.GetTileX(op.centre);
        local cy = GSMap.GetTileY(op.centre);
        local status;
        if (in_grace) {
            status = (op.stockpile > 0 ?
                "STOCKED (grace also covers)" :
                "EMPTY but counts as stocked while in grace");
        } else {
            status = (op.stocked ? "STOCKED" : "EMPTY (no territory this month)");
        }
        GSLog.Info("  - Outpost #" + op.id + " at (" + cx + "," + cy +
                   "), stockpile = " + op.stockpile + " — " + status);
    }
}

function MainGS::CheckVictory(claim) {
    local map_x = GSMap.GetMapSizeX();
    local map_y = GSMap.GetMapSizeY();
    local buildable = (map_x - 2) * (map_y - 2);
    if (buildable <= 0) return;

    local claimed = claim.len();
    local ratio   = claimed.tofloat() / buildable.tofloat();
    local target  = Config.victory_tile_ratio;
    local pct     = (ratio * 100.0).tointeger();
    local tgt_pct = (target * 100.0).tointeger();

    GSLog.Info("");
    GSLog.Info("[victory] Map coverage check:");
    GSLog.Info("  - Buildable map tiles (excluding void border): " + buildable);
    GSLog.Info("  - Claimed by stocked Outposts this month:      " + claimed);
    GSLog.Info("  - Coverage: " + pct + "% (target for win: " + tgt_pct + "%)");

    if (this.victory_achieved) {
        GSLog.Info("  - Status: VICTORY already achieved earlier. Game continues.");
        return;
    }
    if (ratio < target) {
        local needed = (target * buildable).tointeger() - claimed;
        if (needed > 0) {
            GSLog.Info("  - Status: Not yet. Need " + needed +
                       " more tile(s) of claimed territory to win.");
        }
        return;
    }

    this.victory_achieved = true;
    GSLog.Info("");
    GSLog.Info("************************************************************");
    GSLog.Info("                STAGE 1 VICTORY ACHIEVED");
    GSLog.Info("************************************************************");
    GSLog.Info("  Tiles claimed: " + claimed + " of " + buildable +
               " (" + pct + "%)");
    GSLog.Info("  Target:        " + tgt_pct + "%");
    GSLog.Info("  Game continues; this flag will not fire again.");
    GSLog.Info("************************************************************");
    GSNews.Create(
        GSNews.NT_GENERAL,
        "Stage 1 victory: " + pct + "% of the map claimed by your Outposts.",
        this.human_company,
        GSNews.NR_NONE,
        0
    );
}

function MainGS::BuildClaimMatrix(outposts) {
    local claim = {};
    local map_x = GSMap.GetMapSizeX();
    local map_y = GSMap.GetMapSizeY();
    local r = Config.territory_radius;
    local stocked_count = 0;
    local raw_total = 0;   // total tile claims before overlap dedup

    foreach (op in outposts.list) {
        if (!op.stocked) continue;
        stocked_count++;
        local cx = GSMap.GetTileX(op.centre);
        local cy = GSMap.GetTileY(op.centre);
        for (local dx = -r; dx <= r; dx++) {
            for (local dy = -r; dy <= r; dy++) {
                local x = cx + dx;
                local y = cy + dy;
                if (x < 1 || y < 1 || x >= map_x - 1 || y >= map_y - 1) continue;
                local t = GSMap.GetTileIndex(x, y);
                if (!GSMap.IsValidTile(t)) continue;
                raw_total++;
                claim[t] <- true;
            }
        }
    }
    local overlap = raw_total - claim.len();
    GSLog.Info("[territory] Building claim matrix from stocked Outposts:");
    GSLog.Info("  - Stocked Outposts contributing: " + stocked_count);
    GSLog.Info("  - Footprint per Outpost: " + ((2*r+1) * (2*r+1)) +
               " tiles (" + (2*r+1) + "x" + (2*r+1) + " square)");
    GSLog.Info("  - Total tiles claimed (after overlap dedup): " + claim.len());
    if (overlap > 0) {
        GSLog.Info("  - Overlap saved " + overlap +
                   " duplicate claim(s) (Outposts close together)");
    }
    return claim;
}

function MainGS::ScanAndDemolish(claim) {
    local map_x = GSMap.GetMapSizeX();
    local map_y = GSMap.GetMapSizeY();

    local current_marked_for_demolition = {};

    local checked         = 0;
    local skipped_claimed = 0;
    local skipped_other   = 0;
    local marked_owner    = 0;
    local marked_outpost  = 0;
    local demolished_player  = 0;
    local demolished_outpost = 0;
    local demolish_failed = 0;
    local sleeps_taken    = 0;

    GSLog.Info("[demolition scan] Scanning the whole map for tiles in");
    GSLog.Info("                  neutral territory with player infrastructure");
    GSLog.Info("                  or Outpost industry buildings...");

    local cm = GSCompanyMode(this.human_company);

    for (local x = 1; x < map_x - 1; x++) {
        for (local y = 1; y < map_y - 1; y++) {
            if (GSController.GetOpsTillSuspend() < 2000) {
                GSController.Sleep(1);
                sleeps_taken++;
            }
            local t = GSMap.GetTileIndex(x, y);
            if (!GSMap.IsValidTile(t)) continue;
            checked++;
            if (t in claim) { skipped_claimed++; continue; }

            local is_player = (GSTile.GetOwner(t) == this.human_company);
            local is_outpost = false;
            if (!is_player) {
                local ind_id = GSIndustry.GetIndustryID(t);
                if (GSIndustry.IsValidIndustry(ind_id) &&
                    GSIndustry.GetIndustryType(ind_id) == this.outpost_type) {
                    is_outpost = true;
                }
            }
            if (!is_player && !is_outpost) { skipped_other++; continue; }

            current_marked_for_demolition[t] <- true;
            if (is_player)  marked_owner++;
            if (is_outpost) marked_outpost++;

            if (this.has_prev_marked_for_demolition &&
                (t in this.prev_marked_for_demolition)) {
                if (GSTile.DemolishTile(t)) {
                    if (is_player)  demolished_player++;
                    else            demolished_outpost++;
                } else {
                    demolish_failed++;
                }
            }
        }
    }

    GSLog.Info("  Scan results:");
    GSLog.Info("    - Tiles inspected:                    " + checked);
    GSLog.Info("    - Inside claimed territory (skipped): " + skipped_claimed);
    GSLog.Info("    - Neutral but irrelevant (skipped):   " + skipped_other);
    GSLog.Info("      (terrain, towns, non-Outpost industries, water, etc.)");
    GSLog.Info("    - Player-owned in neutral (marked):   " + marked_owner);
    GSLog.Info("    - Outpost building in neutral (marked):" + marked_outpost);
    GSLog.Info("    - Total marked this month:            " +
               current_marked_for_demolition.len());
    GSLog.Info("    (Sleeps taken to manage script ops budget: " + sleeps_taken + ")");

    GSLog.Info("");
    if (!this.has_prev_marked_for_demolition) {
        GSLog.Info("[demolition pass] This is the FIRST post-grace pass.");
        GSLog.Info("                  There is no previous month list to compare");
        GSLog.Info("                  against, so NO demolition runs this time.");
        GSLog.Info("                  This month's marks become next month's");
        GSLog.Info("                  candidates — anything still marked next");
        GSLog.Info("                  month will be demolished.");
    } else {
        local prev = this.prev_marked_for_demolition.len();
        local intersection = demolished_player + demolished_outpost + demolish_failed;
        GSLog.Info("[demolition pass] Comparing current marks (" +
                   current_marked_for_demolition.len() +
                   ") against last month (" + prev + "):");
        GSLog.Info("  - Tiles marked TWO months running (intersection): " +
                   intersection);
        GSLog.Info("  - Demolished (player infrastructure): " + demolished_player);
        GSLog.Info("  - Demolished (Outpost buildings):     " + demolished_outpost);
        if (demolish_failed > 0) {
            GSLog.Info("  - Demolition failed (game refused):   " + demolish_failed);
        }
        GSLog.Info("  Demolitions ran under company puppet of company #" +
                   this.human_company + ".");
    }

    return current_marked_for_demolition;
}

// --- save / load ----------------------------------------------------

function MainGS::Save() {
    local out = {
        founding_date                  = this.founding_date,
        human_company                  = this.human_company,
        bonus_pending                  = this.bonus_pending,
        last_processed_month           = this.last_processed_month,
        has_prev_marked_for_demolition = this.has_prev_marked_for_demolition,
        victory_achieved               = this.victory_achieved,
        prev_marked_for_demolition     = {},
        outpost_signs                  = {},
        outpost_warned                 = {},
    };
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
    if (this.outpost_warned != null) {
        foreach (id, v in this.outpost_warned) {
            out.outpost_warned[id.tostring()] <- v;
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
    this.prev_marked_for_demolition     = {};
    this.outpost_signs                  = {};
    this.outpost_warned                 = {};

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
    if ("outpost_warned" in data && typeof data.outpost_warned == "table") {
        foreach (k, v in data.outpost_warned) {
            this.outpost_warned[k.tointeger()] <- v;
        }
    }
    GSLog.Info("");
    GSLog.Info("[load] Save file restored. Version recorded: " + version);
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
