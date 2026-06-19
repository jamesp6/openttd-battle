/*
 * hq.nut — Stage 2.0B per-domain module.
 *
 * Stage 1.6 + 1.10 HQ machinery: corner-rule placement gate, relocation poll + snap-back, welcome briefing, max-loan force, starting-cash + HQ placement reward.
 *
 * Pure refactor: every method below was lifted verbatim from
 * mod/gs/main.nut. See design/stage2.0b_tasks.md.
 */


// Stage 1.10 Option 1 — suppress the engine's "Construction of new
// <industry> is starting" news ticker. The Stage 1.5 corner-coverage
// post-gen funds ~6-8 vanilla raw industries per company at game
// start; each one fires an industry-open news entry that scrolls
// past before the player can even read the welcome briefing. Setting
// news_display.open to 0 disables that entire category. Idempotent.
function MainGS::ConfigureSuppressNews() {
    if (this.news_suppression_configured) return;
    local key = "news_display.open";
    if (!GSGameSettings.IsValid(key)) {
        GSLog.Warning("[news] Setting '" + key + "' not recognised " +
                      "by this build; industry-open ticker will keep firing.");
        return;
    }
    local cur = GSGameSettings.GetValue(key);
    if (cur == 0) {
        this.news_suppression_configured = true;
        GSLog.Info("[news] '" + key + "' already 0 — industry-open ticker " +
                   "already suppressed.");
        return;
    }
    if (GSGameSettings.SetValue(key, 0)) {
        this.news_suppression_configured = true;
        GSLog.Info("[news] '" + key + "' set " + cur + " -> 0 " +
                   "(industry-open ticker suppressed, Stage 1.10 Option 1).");
    } else {
        GSLog.Warning("[news] SetValue refused for '" + key +
                      "'; industry-open ticker may still fire.");
    }
}

// Stage 1.10 (revised 2026-06-02) — write the engine's max-loan
// setting to Config.max_loan_amount. Was ConfigureNoLoans (which
// hard-coded 0); the cap is now configurable so the Stage 1.10
// economy can split the £500k total spend across cash + loan.
// Idempotent. Called from Start() before any company is registered.
// Falls back loudly if the engine build does not recognise the key
// (older builds used "max_loan").
function MainGS::ConfigureMaxLoan() {
    local target = Config.max_loan_amount;
    local keys = ["difficulty.max_loan", "max_loan"];
    foreach (key in keys) {
        if (!GSGameSettings.IsValid(key)) continue;
        local cur = GSGameSettings.GetValue(key);
        if (cur == target) {
            GSLog.Info("[finances] '" + key + "' already " + target +
                       " (max-loan ceiling).");
            return;
        }
        if (GSGameSettings.SetValue(key, target)) {
            GSLog.Info("[finances] '" + key + "' set " + cur + " -> " +
                       target + " (Stage 1.10 L6 max-loan ceiling).");
            return;
        }
        GSLog.Warning("[finances] SetValue refused for '" + key + "'.");
    }
    GSLog.Warning("[finances] No max-loan key was settable; loan ceiling " +
                  "unchanged. The per-company SetLoanAmount(0) below " +
                  "still wipes the starting loan, but the Finances window " +
                  "will show the engine default.");
}

// Stage 1.10 Phase 6 — force the company's bank balance to exactly
// Config.starting_cash (default £1,000,000) and clear its loan. The
// vanilla start credits ~£100k cash + a default loan; we wipe both and
// then ChangeBankBalance by the delta to land on the target.
function MainGS::ApplyStartingFinances(cid) {
    local target = Config.starting_cash;

    // Clear any starting loan first. GSCompany.GetLoanAmount /
    // SetLoanAmount take no company arg — they read/write the
    // active GSCompanyMode's company. So we wrap the calls in a
    // GSCompanyMode(cid) scope.
    {
        local cm   = GSCompanyMode(cid);
        local loan = GSCompany.GetLoanAmount();
        if (loan > 0) {
            if (GSCompany.SetLoanAmount(0)) {
                GSLog.Info("[finances] Company " + cid + " loan " + loan +
                           " -> 0 (Stage 1.10 L6).");
            } else {
                GSLog.Warning("[finances] SetLoanAmount(0) refused for company " +
                              cid + " — " + GSError.GetLastErrorString());
            }
        }
    }

    // Stage 2.0 (2026-06-05) — the global Config.max_loan_amount is
    // applied to difficulty.max_loan via ConfigureMaxLoan, but that
    // setting is engine-flagged NewgameOnly (src/table/settings/
    // difficulty_settings.ini line 115), so the SetValue refuses to
    // change it once the game has started. The Finances window then
    // shows the engine default (£300k) regardless. Override per-
    // company via SetMaxLoanAmountForCompany (deity-only; not
    // NewgameOnly-gated; rounds down to LOAN_INTERVAL = £10k = 0).
    // Lifted out of GSCompanyMode because the call is deity-scoped.
    local target_max = Config.max_loan_amount;
    if (target_max >= 0) {
        if (GSCompany.SetMaxLoanAmountForCompany(cid, target_max)) {
            GSLog.Info("[finances] Company " + cid + " max loan ceiling " +
                       "-> " + target_max + " (per-company override; the " +
                       "engine NewgameOnly global setting cannot be " +
                       "changed in-game).");
        } else {
            GSLog.Warning("[finances] SetMaxLoanAmountForCompany(" + cid +
                          ", " + target_max + ") refused — " +
                          GSError.GetLastErrorString());
        }
    }

    local cur   = GSCompany.GetBankBalance(cid);
    local delta = target - cur;
    if (delta != 0) {
        GSCompany.ChangeBankBalance(cid, delta,
            GSCompany.EXPENSES_OTHER, GSMap.TILE_INVALID);
        GSLog.Info("[finances] Company " + cid + " balance " + cur +
                   " -> " + target + " (delta " + delta + ").");
    } else {
        GSLog.Info("[finances] Company " + cid + " balance already " + target + ".");
    }
}

// ════════════════════════════════════════════════════════════════
// Stage 1.10 — single-player opening helpers
//
// HQ-first gate, HQ-from-corner enforcement, raw-producer fund
// refusal, welcome briefing, £1M cash + zero-loan finances. See
// design/stage1.10_tasks.md (revised locks L1..L6) and CLAUDE.md §14.
// The first-Outpost-from-HQ proximity rule + GS-injected MATE
// supply originally planned were abandoned 2026-06-01 — see
// design/stage1.10_notes.md Phase 3.
// ════════════════════════════════════════════════════════════════

// True iff the company currently has a built HQ on the map.
function MainGS::HasHQ(company_id) {
    if (company_id < 0) return false;
    if (GSCompany.ResolveCompanyID(company_id) == GSCompany.COMPANY_INVALID) {
        return false;
    }
    local hq = GSCompany.GetCompanyHQ(company_id);
    return hq != null && hq != GSMap.TILE_INVALID;
}

// True if `tile` lies within Config.hq_corner_max_distance Chebyshev
// tiles of at least one map corner.
function MainGS::HQTileNearCorner(tile) {
    if (!GSMap.IsValidTile(tile)) return false;
    return this.DistanceToNearestCorner(tile) <=
           Config.hq_corner_max_distance;
}

// End-of-match year used by the welcome briefing wording. Computed
// from a company's founding date plus Config.match_months so the year
// text matches the company that opened the briefing (single-player
// will only have one). Falls back to the current year + 3 if the
// founding date hasn't been recorded yet.
// Stage 1.10 — credit the one-shot HQ-placement reward to `cid`.
// Idempotent: tracked in `hq_reward_paid` so subsequent polls (or a
// save/load round-trip) do not pay twice. No-op if the reward is
// zero or already paid.
function MainGS::PayHQPlacementReward(cid) {
    if (Config.hq_placement_reward <= 0) return;
    if (this.hq_reward_paid == null) this.hq_reward_paid = {};
    if (cid in this.hq_reward_paid) return;
    this.hq_reward_paid[cid] <- true;
    local hq = GSCompany.GetCompanyHQ(cid);
    GSCompany.ChangeBankBalance(cid, Config.hq_placement_reward,
        GSCompany.EXPENSES_OTHER,
        (hq != null && hq != GSMap.TILE_INVALID) ? hq : GSMap.TILE_INVALID);
    GSLog.Info("[finances] HQ-placement reward " +
               Config.hq_placement_reward + " credited to company " +
               cid + ".");
    // Stage 2.2B (backlog #119) — drop hardcoded £ from the player-
    // visible news string. The news ticker cannot consume
    // {CURRENCY_SHORT}; the engine's bank-balance UI surfaces the
    // amount in the player's chosen currency alongside this entry.
    GSNews.Create(GSNews.NT_GENERAL,
        "Headquarters established. Your startup grant has been " +
        "credited to your treasury (see your bank balance).",
        cid, (hq != null && hq != GSMap.TILE_INVALID)
                ? GSNews.NR_TILE : GSNews.NR_NONE,
        (hq != null && hq != GSMap.TILE_INVALID) ? hq : 0);
}

// Stage 2.2B (backlog #117, 2026-06-15, ported from V1.12) — monthly
// recurring reminder modal until the player has correctly placed
// their HQ (i.e. the placement reward has been credited). Fired from
// ProcessMonthEnd. Skips silently once hq_reward_paid[cid] is true.
//
// GSText.STR_HQ_REMINDER carries the briefing item-#1 wording in the
// same colour-coded style as the welcome popup with the reward
// rendered via {CURRENCY_SHORT}. Same defensive guard as
// ShowWelcomeFor: if the lang string is unavailable (older grf load),
// fall back to plain text rather than crash.
//
// QID must fit uint16 (script_goal.cpp:140 EnforcePrecondition
// uniqueid <= UINT16_MAX). Formula `4000 + cid + month_idx` already
// differs across consecutive months; safe for ~5000 years of play.
// Stage 2.2B (backlog #117) — pure predicate factored out for test
// coverage. Returns true iff the monthly HQ-placement reminder
// should fire for this company. Skips if the reward is already
// paid OR the company id is no longer valid.
function MainGS::_HQReminderShouldFire(cid) {
    if (this.hq_reward_paid != null && cid in this.hq_reward_paid) return false;
    if (GSCompany.ResolveCompanyID(cid) == GSCompany.COMPANY_INVALID) return false;
    return true;
}

function MainGS::RemindHQPlacementMonthly(cid) {
    if (!this._HQReminderShouldFire(cid)) {
        GSLog.Info("[hq-remind] Skip for company " + cid +
                   " — gate predicate refused (paid or invalid cid).");
        return;
    }

    local body = null;
    local lang_ok = false;
    try {
        if ("STR_HQ_REMINDER" in GSText) {
            body = GSText(GSText.STR_HQ_REMINDER,
                          Config.hq_placement_reward);
            lang_ok = true;
        }
    } catch (e) {
        GSLog.Warning("[hq-remind] GSText lookup threw: " + e);
    }
    if (!lang_ok) {
        body = "Reminder: place your HQ within " +
               Config.hq_corner_max_distance +
               " tiles of a map corner to claim your starting funds of " +
               Config.hq_placement_reward + ".";
    }

    local now = GSDate.GetCurrentDate();
    local month_idx = GSDate.GetYear(now) * 12 + GSDate.GetMonth(now);
    local QID = 4000 + cid + month_idx;
    if (QID > 65535 || QID < 0) {
        QID = 4000 + cid + (month_idx % 16384);
    }
    local fired = GSGoal.Question(QID, cid, body,
                                  GSGoal.QT_INFORMATION, GSGoal.BUTTON_OK);
    if (!fired) {
        GSLog.Info("[hq-remind] Question modal refused for company " +
                   cid + " — news fallback.");
        GSNews.Create(GSNews.NT_GENERAL, body, cid, GSNews.NR_NONE, 0);
    } else {
        GSLog.Info("[hq-remind] Reminder modal fired for company " + cid +
                   " (month_idx=" + month_idx + ", QID=" + QID + ").");
    }
}

// V1.13 §5 follow-up (Stage 2.2B, 2026-06-19) — monthly reminder for
// a company that has placed its HQ (reward credited) but funded no
// Outposts yet. Mirrors RemindHQPlacementMonthly: fires from
// ProcessMonthEnd, uses STR_INFRA_REMINDER with one {NUM} arg
// (Config.outpost_free_count), QID stays in uint16 range, news
// fallback if the Question modal is refused.
function MainGS::_OutpostReminderShouldFire(cid) {
    // Need HQ placed (reward credited).
    if (this.hq_reward_paid == null) return false;
    if (!(cid in this.hq_reward_paid)) return false;
    if (GSCompany.ResolveCompanyID(cid) == GSCompany.COMPANY_INVALID) return false;
    // Stop reminding once the company has at least one Outpost.
    // outpost_count is the monotonic high-watermark — even a
    // demolished-then-rebuilt Outpost counts as "they know how".
    if (this.outpost_count != null &&
        cid in this.outpost_count &&
        this.outpost_count[cid] > 0) return false;
    return true;
}

function MainGS::RemindOutpostFundingMonthly(cid) {
    if (!this._OutpostReminderShouldFire(cid)) {
        GSLog.Info("[outpost-remind] Skip for company " + cid +
                   " — gate predicate refused (no HQ, has Outpost, " +
                   "or invalid cid).");
        return;
    }

    local body = null;
    local lang_ok = false;
    try {
        if ("STR_INFRA_REMINDER" in GSText) {
            body = GSText(GSText.STR_INFRA_REMINDER,
                          Config.outpost_free_count);
            lang_ok = true;
        }
    } catch (e) {
        GSLog.Warning("[outpost-remind] GSText lookup threw: " + e);
    }
    if (!lang_ok) {
        body = "Reminder: build an outpost to protect your " +
               "territory. Use the Fund new industry menu. The " +
               "first " + Config.outpost_free_count +
               " outposts are refunded.";
    }

    local now = GSDate.GetCurrentDate();
    local month_idx = GSDate.GetYear(now) * 12 + GSDate.GetMonth(now);
    // Distinct QID range from RemindHQPlacementMonthly (which uses
    // 4000 + cid + month_idx). Use 20000 base so the spaces don't
    // collide. Engine uniqueid <= 65535.
    local QID = 20000 + cid + month_idx;
    if (QID > 65535 || QID < 0) {
        QID = 20000 + cid + (month_idx % 16384);
    }
    local fired = GSGoal.Question(QID, cid, body,
                                  GSGoal.QT_INFORMATION, GSGoal.BUTTON_OK);
    if (!fired) {
        GSLog.Info("[outpost-remind] Question modal refused for company " +
                   cid + " — news fallback.");
        GSNews.Create(GSNews.NT_GENERAL, body, cid, GSNews.NR_NONE, 0);
    } else {
        GSLog.Info("[outpost-remind] Reminder modal fired for company " + cid +
                   " (month_idx=" + month_idx + ", QID=" + QID + ").");
    }
}

// (Pre-HQ map-sweep was REMOVED 2026-06-01 — operator deemed the
// O(map_area) cost too high. Enforcement is now via the cash clamp:
// `Config.starting_cash` = £50,000 is too small to fund meaningful
// infrastructure or any Outpost (£500k each), and the £1M reward is
// only credited when the HQ is placed legitimately. See
// design/stage1.10_notes.md Q2 revision.)

// Stage 1.10 Option 1 (2026-06-03) — kept as a no-op for backward
// compatibility with the Tick() loop and any saved-game references.
// Both jobs that used to live here have moved:
//   - Welcome modal + story page creation → RegisterCompany (fires
//     at game start, not on first HQ sighting).
//   - HQ-placement reward → PollHQRelocationFor (gated on
//     HQTileNearCorner, fires when the player gets the placement
//     right, whether on first placement or after a relocation).
// Removing the function entirely would mean editing the Tick()
// caller too, which is harmless to leave as a no-op call.
function MainGS::PollWelcomeBriefing() {
    return;
}

// Author tag rendered into the welcome body.
WW_AUTHOR_TAG <- "YK7942";
// Display version string rendered into the welcome body. Bumped in
// lock-step with the GRF / info.nut version numbers.
WW_DISPLAY_VERSION <- "V1.10";

// Compose the welcome body for a given company. Centralised so the
// Story Page (persistent reference) and any other surface that wants
// the same wording can share one source of truth.
//
// User-composed copy (locked 2026-06-01). The two runtime
// substitutions are:
//   - {ver}  : warworks display version ("V1.10").
//   - {year} : end-of-match year, computed from company founding +
//              Config.match_months.
// Surface-specific line break for GSGoal.Question / GSNews bodies.
// OpenTTD's StrMakeValid (script_text.cpp:67) strips `\n` from GS
// RawText since AllowNewline isn't set on that path — `\n` becomes
// `?` in the rendered popup. U+2028 (LINE SEPARATOR, UTF-8 bytes
// E2 80 A8) passes IsPrintable and is rendered as a soft line
// break by the OpenTTD text layout. Use this whenever a Stage 1.10
// popup body needs a hard break the player will actually see.
WW_LB <- "\xE2\x80\xA8";

function MainGS::BuildWelcomeBody(cid) {
    // Join with U+2028 (line separator) so the modal honours the
    // breaks. Story Book takes the array form directly via
    // BuildWelcomeBodyLines / _FillWelcomeStoryPage.
    return _Join(this.BuildWelcomeBodyLines(cid), WW_LB);
}

// Array form of the welcome body. Each entry is one logical line.
// Empty strings render as paragraph spacers in the Story Book.
function MainGS::BuildWelcomeBodyLines(cid) {
    local ver  = WW_DISPLAY_VERSION;
    local year = this.EndOfMatchYear(cid);
    local pct  = (Config.victory_tile_ratio * 100.0).tointeger();
    local lines = [];
    lines.append("Welcome to Warworks (" + ver + ") by " + WW_AUTHOR_TAG + ".");
    lines.append("");
    lines.append("A conflict is arising in the region. Local powers are " +
                 "militarizing and claiming territory by placing outposts " +
                 "and stocking them with materiel and troops.");
    lines.append("Stake your own territory, place defences, push the " +
                 "opponents back. The victor will be decided on the first " +
                 "day of year " + year + " by territory majority, earlier " +
                 "if any company holds " + pct + "% of the map, or when " +
                 "only one company remains.");
    lines.append("");
    lines.append("1. HQ must be placed first within ten tiles of a corner.");
    lines.append("2. Outposts must be built and supplied with materiel to " +
                 "maintain your territory. The cost of the first " +
                 Config.outpost_free_count +
                 " outposts will be refunded.");
    lines.append("3. Materiel is made from any resource in the munitions " +
                 "works. The cost of your first munitions works will be " +
                 "refunded.");
    lines.append("4. Outpost stockpiles are consumed over time and when " +
                 "an opponent deploys troops to a nearby outpost.");
    lines.append("5. Troops are trained from brave civilians at a " +
                 "barracks. The cost of your first barracks will be " +
                 "refunded.");
    lines.append("6. When an outpost materiel stockpile is zero in two " +
                 "consecutive months, the territory it controls is lost. " +
                 "This is checked at the end of each month. Border " +
                 "markers on the lost tiles fade out; player " +
                 "infrastructure on those tiles is left in place. There " +
                 "is a nine month grace period before territory loss " +
                 "starts.");
    lines.append("7. If a HQ ever falls into enemy territory the player loses.");
    return lines;
}

// Build (or rebuild) the persistent "Warworks Briefing" story pages.
// Stage 1.10 (2026-06-03) creates TWO pages with the same body text:
//   - one GLOBAL page (`COMPANY_INVALID`) so the rules show in every
//     company's Story Book under the "All companies" tab;
//   - one per-company page so the player sees the same text under
//     their own tab.
// Idempotent: each page is created once per company and cached.
//
// 2026-06-04: the body is split into MULTIPLE SPET_TEXT elements
// (one per paragraph + one per rule), not a single multi-line block.
// Story Book rendered a single long-text element as title + date
// only; multiple single-line elements all show. SPET_TEXT goes
// through STR_JUST_RAW_STRING which renders one logical line per
// element — `\n` inside one RawText isn't honoured.
function MainGS::EnsureWelcomeStoryPages(cid) {
    local body_lines = this.BuildWelcomeBodyLines(cid);

    // Global page — created once for the whole match.
    if (this.welcome_story_page == -1 ||
        !GSStoryPage.IsValidStoryPage(this.welcome_story_page)) {
        local gpage = GSStoryPage.New(GSCompany.COMPANY_INVALID,
                                      "Warworks Briefing");
        if (GSStoryPage.IsValidStoryPage(gpage)) {
            this.welcome_story_page = gpage;
            this._FillWelcomeStoryPage(gpage, body_lines);
            GSLog.Info("[welcome] Global story page created (id=" +
                       gpage + ").");
        } else {
            GSLog.Warning("[welcome] Global GSStoryPage.New failed.");
        }
    }
    // Per-company page — created once for each registered company.
    if (this.welcome_story_page_company == null) {
        this.welcome_story_page_company = {};
    }
    if (!(cid in this.welcome_story_page_company) ||
        !GSStoryPage.IsValidStoryPage(this.welcome_story_page_company[cid])) {
        local pcpage = GSStoryPage.New(cid, "Warworks Briefing");
        if (GSStoryPage.IsValidStoryPage(pcpage)) {
            this.welcome_story_page_company[cid] <- pcpage;
            this._FillWelcomeStoryPage(pcpage, body_lines);
            GSLog.Info("[welcome] Per-company story page created (id=" +
                       pcpage + ", company=" + cid + ").");
        } else {
            GSLog.Warning("[welcome] Per-company GSStoryPage.New failed " +
                          "for company " + cid + ".");
        }
    }
    return this.welcome_story_page;
}

// Push one SPET_TEXT element per non-empty line in `lines`. Empty
// strings render as visual paragraph spacing.
function MainGS::_FillWelcomeStoryPage(page, lines) {
    local pushed = 0;
    foreach (line in lines) {
        // Story Book rejects empty strings (EnforcePreconditionEncoded
        // Text). Use a single non-breaking space for blank-line
        // spacing.
        local txt = (line == null || line == "") ? " " : line;
        local eid = GSStoryPage.NewElement(page, GSStoryPage.SPET_TEXT,
                                           0, txt);
        if (GSStoryPage.IsValidStoryPageElement(eid)) {
            pushed++;
        } else {
            GSLog.Warning("[welcome] NewElement refused for line: '" +
                          txt + "'");
        }
    }
    GSLog.Info("[welcome] Story page " + page + " filled with " +
               pushed + " element(s).");
}

// Backward-compat shim — older callers expect a single-page helper.
function MainGS::EnsureWelcomeStoryPage(cid) {
    return this.EnsureWelcomeStoryPages(cid);
}

// Fire the welcome modal for `cid`. Tries GSGoal.Question first; on
// failure (older engine or refused call) falls back to a GSNews ticker
// pointing at the Story Book toolbar. The modal body uses the same
// user-composed copy as the Story Page so there's a single canonical
// "what is this game" text.
function MainGS::ShowWelcomeFor(cid) {
    if (this.welcome_shown == null) this.welcome_shown = {};
    if (cid in this.welcome_shown) return;   // idempotent
    this.welcome_shown[cid] <- true;

    local page = this.EnsureWelcomeStoryPages(cid);
    local QID  = 1000 + cid;
    local mask = GSGoal.BUTTON_OK;

    // 2026-06-04: use GSText with a lang-file STR_xxx code so the
    // engine renders {} as a line break (the BTPro / CityBuilder
    // pattern). RawText goes through StrMakeValid which strips `\n`
    // to `?` (script_text.cpp:67), so the previous "\n in body"
    // approach rendered punctuation marks instead of breaks.
    // Substitutions match the order of placeholders in
    // mod/gs/lang/english.txt: end-of-match year, victory %,
    // HQ-placement reward via {CURRENCY_SHORT} (#118), free outpost
    // count.
    local year     = this.EndOfMatchYear(cid);
    local vict_pct = (Config.victory_tile_ratio * 100.0).tointeger();

    // 2026-06-14: defend against a missing GS lang file. If the
    // package was uploaded without lang/english.txt (the 1.10 footgun),
    // GSText.STR_WARWORKS_BRIEFING throws "the index '…' does not
    // exist", which kills the GS on the first Tick — taking HQ
    // bonus, territory borders, Outpost cost, and sign labels with
    // it. Guard the access; fall back to a plain-text modal so the
    // rest of the GS keeps working.
    local body = null;
    local lang_ok = false;
    try {
        if ("STR_WARWORKS_BRIEFING" in GSText) {
            body = GSText(GSText.STR_WARWORKS_BRIEFING,
                          year, vict_pct,
                          Config.hq_placement_reward,
                          Config.outpost_free_count);
            lang_ok = true;
        }
    } catch (e) {
        GSLog.Warning("[welcome] GSText lookup threw: " + e);
    }
    if (!lang_ok) {
        GSLog.Warning("[welcome] STR_WARWORKS_BRIEFING unavailable — " +
                      "lang/english.txt missing from GS package? " +
                      "Falling back to plain-text briefing.");
        body = "Welcome to Warworks. Place your HQ within " +
               Config.hq_corner_max_distance +
               " tiles of a map corner to claim the startup grant. " +
               "Match ends " + year + ", or earlier on " + vict_pct +
               "% territory. Open the Story Book for full rules.";
    }

    local fired = false;
    if (page != -1) {
        fired = GSGoal.Question(QID, cid, body,
                                GSGoal.QT_INFORMATION, mask);
    }
    if (!fired) {
        GSLog.Info("[welcome] Question modal not available; news fallback " +
                   "for company " + cid + ".");
        GSNews.Create(GSNews.NT_GENERAL,
            "Welcome to Warworks. Open the Story Book for the briefing.",
            cid, GSNews.NR_NONE, 0);
    } else {
        GSLog.Info("[welcome] Question modal fired for company " + cid + ".");
    }
}

// Company-coloured feedback news with no map reference.
function MainGS::RelocationFeedback(company, text) {
    GSNews.Create(GSNews.NT_GENERAL, text, company, GSNews.NR_NONE, 0);
    GSLog.Info("[hq-reloc] feedback to company " + company + ": " + text);
}

// Daily poll. Detect native relocations, snap back, service any active
// window — for EVERY registered company (multiplayer-ready). Safe to call
// before the GRF/companies exist (it no-ops).
function MainGS::PollHQRelocation() {
    if (this.hqcs_object_type == -1) {
        this.hqcs_object_type = this.FindHQConstructionType();
        if (this.hqcs_object_type == -1) return;   // GRF not ready / object missing
    }
    if (this.company_founding == null) return;
    // Snapshot the company ids first: PollHQRelocationFor may clean up
    // hq_relocation, and we must not mutate while iterating company_founding.
    local cids = [];
    foreach (c, _ in this.company_founding) cids.append(c);
    foreach (c in cids) this.PollHQRelocationFor(c);
}

// Per-company relocation servicing. hq_current_tile / hq_relocation are
// keyed by company id, so each company runs independently.
function MainGS::PollHQRelocationFor(c) {
    // Company gone (bankrupt / merged)? Tear down any in-flight window.
    if (GSCompany.ResolveCompanyID(c) == GSCompany.COMPANY_INVALID) {
        this.AbandonRelocation(c);
        return;
    }

    local hq = GSCompany.GetCompanyHQ(c);
    if (hq == null || hq == GSMap.TILE_INVALID) return;  // no HQ built yet

    // First sighting of this company's HQ. Stage 1.10 Option 1
    // (2026-06-03): the engine refuses to let the GS demolish the
    // HQ tile, so we cannot "undo" a misplaced HQ. Instead:
    //   - ALWAYS record a baseline so the detect-move branch can
    //     observe future relocations.
    //   - If corner-valid: pay the HQ placement reward.
    //   - If corner-invalid: fire ONE news entry (flagged) telling
    //     the player to relocate to claim the startup grant. Don't
    //     attempt demolition.
    if (!(c in this.hq_current_tile)) {
        this.hq_current_tile[c] <- hq;
        local d = this.DistanceToNearestCorner(hq);
        GSLog.Info("[hq-reloc] baseline HQ tile for company " + c +
                   " recorded as " + hq + " (corner distance " + d +
                   "/" + Config.hq_corner_max_distance + ").");
        if (this.HQTileNearCorner(hq)) {
            // Valid placement → reward immediately.
            this.PayHQPlacementReward(c);
        } else {
            this._SendHQCornerWarningOnce(c, hq, d);
        }
        return;
    }

    local active = (c in this.hq_relocation);

    // Detected move: the engine put the HQ somewhere other than the
    // last sanctioned tile. Stage 1.10 Option 1 forks here on whether
    // the HQ-placement reward has been paid yet.
    if (hq != this.hq_current_tile[c]) {
        local target = hq;
        local old    = this.hq_current_tile[c];
        local reward_paid = (this.hq_reward_paid != null &&
                             c in this.hq_reward_paid);
        GSLog.Info("[hq-reloc] native relocation detected for company " +
                   c + ": " + old + " -> " + target +
                   " (reward_paid=" + reward_paid + ")");

        if (!reward_paid) {
            // Player is still fixing their initial placement (reward
            // hasn't been claimed). Don't snap back, don't start a
            // construction-site delay — accept the move immediately
            // and re-evaluate corner validity at the new tile.
            //
            // Stage 2.2B (V1.13 bug 1, 2026-06-18): the engine-fee
            // refund used to fire UNCONDITIONALLY on every detected
            // relocation. The refund (Config.hq_relocation_refund_
            // approx, ~8000 base units) is fixed while the engine's
            // real charge varies (~6-7k early-game), so each invalid
            // retry netted the player a few hundred pounds. Over
            // 2-3 retries that compounded to ~£15k of free money.
            // Move the refund INSIDE the valid-placement branch so
            // it only fires when the new tile also unlocks the
            // PayHQPlacementReward path. Symmetry: refund and reward
            // both gated on HQTileNearCorner.
            this.hq_current_tile[c] <- target;
            local d = this.DistanceToNearestCorner(target);
            GSLog.Info("[hq-reloc] pre-reward relocation accepted; " +
                       "new baseline " + target + " (corner distance " +
                       d + "/" + Config.hq_corner_max_distance + ").");
            if (this.HQTileNearCorner(target)) {
                this._RefundEngineHQFee(c);
                this.PayHQPlacementReward(c);
            } else {
                this._SendHQCornerWarningOnce(c, target, d);
            }
            return;
        }

        // Post-reward path — standard Stage 1.6 snap-back + Stage 1.6
        // territory-rule check inside BeginRelocation.
        this.SnapBackHQ(c, old);   // resets hq_current_tile[c] = old

        // V1.13 §2 port (Stage 2.2B, 2026-06-18): if a relocation
        // is already in flight when the player clicks Build HQ at
        // a NEW tile, cancel the old countdown + construction site
        // and start fresh at the new target. Previously the second
        // click was silently ignored — engine charged the fee, the
        // old countdown continued, the player could not redirect.
        // The new engine fee is kept as the cost of changing mind.
        if (active) {
            this._CancelActiveRelocation(c);
            active = false;
            this.RelocationFeedback(c,
                "Headquarters relocation re-targeted to the new tile. " +
                "The previous countdown was cancelled and the relocation " +
                "fee was charged for the redirect.");
        }
        this.BeginRelocation(c, target, old);
        active = (c in this.hq_relocation);
    }

    if (active) this.ServiceRelocation(c);
}

// Stage 1.10 Option 1 — single-shot per-company news telling the
// player to relocate their misplaced HQ to claim the startup grant.
// Flag tracked in hq_corner_warning_sent so subsequent polls of the
// same invalid placement don't re-spam the ticker.
function MainGS::_SendHQCornerWarningOnce(c, hq, d) {
    if (this.hq_corner_warning_sent == null) {
        this.hq_corner_warning_sent = {};
    }
    if (c in this.hq_corner_warning_sent) return;
    this.hq_corner_warning_sent[c] <- true;
    // Stage 2.2B (backlog #119) — drop hardcoded £ amount; news
    // ticker cannot render {CURRENCY_SHORT}. Player sees the symbol
    // via the engine bank-balance UI when the reward actually
    // credits (PayHQPlacementReward path).
    GSNews.Create(GSNews.NT_GENERAL,
        "Headquarters at " + d + " tiles from the nearest map corner — " +
        "the rules require it within " + Config.hq_corner_max_distance +
        ". Use the Build HQ button to relocate within range to claim " +
        "your startup grant.",
        c, GSNews.NR_TILE, hq);
    GSLog.Info("[hq-corner] One-shot relocation prompt sent to company " +
               c + " (HQ at " + hq + ", distance " + d + ").");
}

// Stage 1.10 Option 1 — refund the engine's HQ build / relocation
// fee to a company that is still fixing its initial placement (reward
// not yet paid). Uses the same _price index the engine charges.
// Conservative: if the fee isn't computable, no refund.
function MainGS::_RefundEngineHQFee(c) {
    // Stage 2.2B (backlog #134, 2026-06-17) — central config value
    // Config.hq_relocation_refund_approx (base units). Engine HQ
    // build cost = _price[PR_BUILD_COMPANY_HQ] * build_object_size
    // (=4 for the 2x2 HQ); no GS API exposes the live value. If a
    // future API lands GetHQBuildCost(), read it here and fall back
    // to the Config value when unavailable.
    local approx = Config.hq_relocation_refund_approx;
    GSCompany.ChangeBankBalance(c, approx,
        GSCompany.EXPENSES_CONSTRUCTION, GSMap.TILE_INVALID);
    GSLog.Info("[hq-corner] Refunded approx " + approx +
               " HQ relocation fee to company " + c +
               " (pre-reward fix-up phase).");
}

// V1.13 §2 port (Stage 2.2B, 2026-06-18) — cancel an in-flight
// relocation in response to a player redirect, NOT a company
// disappearance. Demolishes the construction-site object at the
// old target tile under GSCompanyMode(company) (the object is a
// FEAT_OBJECTS owned by that company), removes both deity-owned
// countdown signs, and clears this.hq_relocation[company]. Caller
// then runs BeginRelocation at the new target with a fresh
// countdown. Distinct from AbandonRelocation below — that path
// assumes the company has gone and lets the engine reclaim the
// object via the standard ownership-release sweep.
function MainGS::_CancelActiveRelocation(company) {
    if (this.hq_relocation == null) return;
    if (!(company in this.hq_relocation)) return;
    local e = this.hq_relocation[company];
    {
        local cm = GSCompanyMode(company);
        if (GSMap.IsValidTile(e.target_tile)) {
            local ok = GSTile.DemolishTile(e.target_tile);
            if (!ok) {
                GSLog.Warning("[hq-reloc] cancel: DemolishTile(" +
                              e.target_tile + ") refused for company " +
                              company + " — " +
                              GSError.GetLastErrorString() +
                              " (relocation state cleared anyway).");
            }
        }
    }
    if (GSSign.IsValidSign(e.closes_sign)) GSSign.RemoveSign(e.closes_sign);
    if (GSSign.IsValidSign(e.opens_sign))  GSSign.RemoveSign(e.opens_sign);
    delete this.hq_relocation[company];
    GSLog.Info("[hq-reloc] cancelled in-flight relocation for company " +
               company + " (player redirect to new target).");
}

// Cancel an in-flight relocation (company disappeared): drop the signs and
// the window. The construction object is left to the engine's own cleanup
// when the company's tiles are released.
function MainGS::AbandonRelocation(company) {
    if (this.hq_relocation == null || !(company in this.hq_relocation)) return;
    local e = this.hq_relocation[company];
    if (GSSign.IsValidSign(e.closes_sign)) GSSign.RemoveSign(e.closes_sign);
    if (GSSign.IsValidSign(e.opens_sign))  GSSign.RemoveSign(e.opens_sign);
    delete this.hq_relocation[company];
    GSLog.Info("[hq-reloc] abandoned relocation for company " + company +
               " (company no longer exists).");
}

// Return the real HQ to `tile` under company impersonation and keep
// hq_current_tile in step so the next poll treats this as sanctioned.
function MainGS::SnapBackHQ(company, tile) {
    local cm = GSCompanyMode(company);
    local ok = GSCompany.BuildCompanyHQ(tile);
    this.hq_current_tile[company] <- tile;
    if (!ok) {
        GSLog.Warning("[hq-reloc] snap-back BuildCompanyHQ(" + tile +
                      ") failed for company " + company +
                      " — " + GSError.GetLastErrorString());
    }
}

// True while the company is inside its founding grace period (or before
// founding). During grace the HQ may be placed/relocated anywhere
// neutral; after grace it may only relocate into the company's own
// territory.
function MainGS::InGracePeriod(company) {
    local founded = (this.company_founding != null && company in this.company_founding)
        ? this.company_founding[company] : this.founding_date;
    if (founded == -1) return true;
    return (GSDate.GetCurrentDate() - founded) < Config.grace_months * 31;
}

// True if `tile` lies in the company's own territory per the master
// ownership_matrix (sticky-while-active record, persisted across
// save/load). Stage 1 is single-company; Stage 2.x callers can pass
// the relevant company id and the check still resolves to the same
// "is this tile owned by company X" question.
function MainGS::TileInOwnTerritory(company, tile) {
    if (this.ownership_matrix == null) return false;
    if (!(tile in this.ownership_matrix)) return false;
    return this.ownership_matrix[tile] == company;
}

// Validate the target and, if valid, spawn the construction object,
// start the countdown and place the two signs. Snap-back has already
// returned the real HQ to `old` before this runs.
function MainGS::BeginRelocation(company, target, old) {
    // Validation:
    //  - tile must be valid;
    //  - never into enemy territory (stub at Stage 1.6 — always false);
    //  - DURING grace: anywhere neutral is allowed;
    //  - AFTER grace: only into the company's own territory.
    if (!GSMap.IsValidTile(target)) {
        this.RelocationFeedback(company,
            "That headquarters site is not valid. The relocation was " +
            "cancelled; the relocation fee was charged.");
        return;
    }
    if (this.TileInEnemyTerritory(company, target)) {
        this.RelocationFeedback(company,
            "The headquarters cannot be relocated into enemy territory. " +
            "The relocation was cancelled; the relocation fee was charged.");
        return;
    }
    // 2026-06-19 playtest tightening (per user): relocation MUST
    // land in own territory, ALWAYS — grace bypass dropped. During
    // grace this means the player can only relocate once they
    // actually own a tile (i.e. after the first month's claim
    // applies a radius around the initial HQ). The previous bypass
    // let players relocate to neutral mid-grace and get stranded
    // when grace ended.
    if (!this.TileInOwnTerritory(company, target)) {
        this.RelocationFeedback(company,
            "Headquarters can only be relocated into a tile you own. " +
            "The chosen tile is neutral or enemy territory. The " +
            "relocation was cancelled; the relocation fee was charged.");
        GSLog.Info("[hq-reloc] rejected relocation for company " +
                   company + " to " + target +
                   " (outside own territory; grace status irrelevant).");
        return;
    }
    // (Stage 1.10 L2 corner-radius check used to live here. Removed
    // 2026-06-02: relocation is governed by the Stage 1.6 territory
    // rule above — post-grace HQ may only move into own territory —
    // and that is sufficient. The corner-radius rule applies to
    // INITIAL HQ placement only, enforced in PollHQRelocationFor's
    // first-sight branch.)

    // Spawn the 2x2 construction object on the target (now clear, since
    // snap-back moved the real HQ away from it). The CompanyMode scope is
    // closed straight after so the sign commands below run as deity.
    local built;
    {
        local cm = GSCompanyMode(company);
        built = GSObjectType.BuildObject(this.hqcs_object_type, 0, target);
    }
    if (!built) {
        this.RelocationFeedback(company,
            "Could not break ground on the new headquarters site. The " +
            "relocation was cancelled; the relocation fee was charged.");
        GSLog.Warning("[hq-reloc] BuildObject failed at " + target +
                      " — " + GSError.GetLastErrorString());
        return;
    }

    local today       = GSDate.GetCurrentDate();
    local target_date = this.DateAddMonths(today, Config.hq_relocation_months);
    local days        = target_date - today;

    // Two signs. Built as DEITY (a company-mode sign command run in the
    // same tick as the BuildObject above silently no-ops — verified), and
    // coloured to the company livery via an SCC text prefix instead.
    local scc = _ColourSCC(this.CompanyColourId(company));
    local closes_sign = GSSign.BuildSign(old,    scc + "Closes in " + days + " days");
    local opens_sign  = GSSign.BuildSign(target, scc + "Opens in "  + days + " days");

    this.hq_relocation[company] <- {
        target_tile = target,
        old_hq_tile = old,
        target_date = target_date,
        opens_sign  = opens_sign,
        closes_sign = closes_sign,
    };

    GSLog.Info("[hq-reloc] relocation started for company " + company +
               ": target " + target + ", completes on date " + target_date +
               " (" + days + " days, " + Config.hq_relocation_months +
               " months)");
    GSNews.Create(GSNews.NT_GENERAL,
        "Headquarters relocation begun. Construction will take " +
        Config.hq_relocation_months + " months.",
        company, GSNews.NR_TILE, target);
}

// Per-day servicing of an active window: refresh the two sign clocks
// and complete when the target date is reached.
function MainGS::ServiceRelocation(company) {
    local e     = this.hq_relocation[company];
    local today = GSDate.GetCurrentDate();
    local days  = e.target_date - today;

    if (days <= 0) {
        this.CompleteRelocation(company);
        return;
    }

    // Deity SetName + SCC colour prefix (signs are deity-owned; see
    // BeginRelocation).
    local scc = _ColourSCC(this.CompanyColourId(company));
    if (GSSign.IsValidSign(e.closes_sign)) {
        GSSign.SetName(e.closes_sign, scc + "Closes in " + days + " days");
    }
    if (GSSign.IsValidSign(e.opens_sign)) {
        GSSign.SetName(e.opens_sign, scc + "Opens in " + days + " days");
    }
}

// Target date reached: clear the object, move the real HQ onto the
// target, remove the signs, announce, and drop the window.
function MainGS::CompleteRelocation(company) {
    local e  = this.hq_relocation[company];

    // Company-mode commands (clear the construction object, move the real
    // HQ). Scope closed before the deity sign removals below. Set the
    // sanctioned tile to the target BEFORE moving the real HQ so the next
    // poll does not mistake this for a player relocation.
    this.hq_current_tile[company] <- e.target_tile;
    local ok;
    {
        local cm = GSCompanyMode(company);
        if (GSMap.IsValidTile(e.target_tile)) GSTile.DemolishTile(e.target_tile);
        ok = GSCompany.BuildCompanyHQ(e.target_tile);
    }
    if (!ok) {
        GSLog.Warning("[hq-reloc] completion BuildCompanyHQ(" +
                      e.target_tile + ") failed for company " + company +
                      " — " + GSError.GetLastErrorString());
    }

    // Deity-owned signs → remove without company mode.
    if (GSSign.IsValidSign(e.closes_sign)) GSSign.RemoveSign(e.closes_sign);
    if (GSSign.IsValidSign(e.opens_sign))  GSSign.RemoveSign(e.opens_sign);

    delete this.hq_relocation[company];

    GSLog.Info("[hq-reloc] relocation complete for company " + company +
               ": HQ now at " + e.target_tile);
    GSNews.Create(GSNews.NT_GENERAL,
        "Headquarters relocation complete.",
        company, GSNews.NR_TILE, e.target_tile);
}

// ── Phase 6 — HQ-in-enemy-territory loss (stub at Stage 1.6) ──────
//
// Run monthly, AFTER the territory recompute (called at the end of
// ProcessMonthEnd, once the claim matrix + boundary are up to date).
// A company is shut down if EITHER HQ site (the real HQ, plus the
// construction site during a relocation window) sits in ENEMY
// territory. Own + neutral land are always safe (concept §11 "build
// freely on neutral"; DECIDED 2026-05-24).
//
// At Stage 1.6 there is no enemy, so TileInEnemyTerritory is a stub
// that always returns false and no company is ever lost here. Stage
// 2.4 implements the stub against the per-company enemy claim matrices
// and wires TriggerCompanyLoss to the real bankruptcy / surrender
// path. The `claim` argument (the current company's own claim matrix)
// is passed through for that future implementation.
// `claim` parameter dropped 2026-06-13 — never used (the stub
// TileInEnemyTerritory always returned false, and the eventual
// multi-company replacement will consult ownership_matrix directly).
function MainGS::CheckHQEnemyTerritoryLoss() {
    local c = this.human_company;
    if (c < 0) return;

    local sites = [];
    local hq = GSCompany.GetCompanyHQ(c);
    if (hq != null && hq != GSMap.TILE_INVALID) sites.append(hq);
    if (c in this.hq_relocation) sites.append(this.hq_relocation[c].target_tile);

    foreach (site in sites) {
        if (this.TileInEnemyTerritory(c, site)) {
            GSLog.Info("[hq-loss] company " + c + " HQ site " + site +
                       " is in enemy territory — triggering loss.");
            this.TriggerCompanyLoss(c);
            return;
        }
    }
}

// STUB (Stage 1.6): no enemy exists, so no tile is ever enemy-owned.
// Own + neutral tiles correctly return false. Stage 2.4 replaces this
// with a lookup against the enemy companies' claim matrices.
function MainGS::TileInEnemyTerritory(company, tile) {
    return false;
}
