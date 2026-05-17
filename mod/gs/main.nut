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
function _min(a, b) { return a < b ? a : b; }

// Strip any leading SCC text-control codes from a string. SCC codes
// are UTF-8 encodings of codepoints in the U+E000..U+EFFF range —
// 3 bytes each, starting with 0xEE and a continuation byte (0x80..
// 0xBF). Stale border signs from older revisions had a colour SCC
// embedded in their text; comparing such names against the plain
// "." sign_character would otherwise miss them. We only ever strip
// from the FRONT, since SCC codes are always inserted as a leading
// formatter.
function _StripLeadingSCC(s) {
    while (s.len() >= 3 &&
           (s[0] & 0xFF) == 0xEE &&
           (s[1] & 0xFF) >= 0x80 && (s[1] & 0xFF) <= 0xBF) {
        s = s.slice(3);
    }
    return s;
}

// SCC text-colour codes, encoded as 3-byte UTF-8 strings. These are
// the in-string colour markers OpenTTD recognises; prepending one to
// a sign's text dyes the rendered glyphs. The list mirrors the
// SCC_* constants in src/strings_internal.h.
//
// Two notes:
//   - The text palette has fewer colours than the 16-entry company
//     palette, so the company-colour → SCC mapping below is a
//     best-fit (Pink and Mauve both fall back to PURPLE; DarkBlue
//     and Blue share the same blue tones, etc.).
//   - These are TEXT colours, not exact RGB matches of the company
//     livery. They're "close enough that the player can tell whose
//     border it is by glance".
// Codepoints U+E042..U+E051 (SCC_BLUE through SCC_DKBLUE in
// `src/table/control_codes.h`), UTF-8-encoded. Each is three bytes.
SCC_BLUE     <- "\xEE\x81\x82";
SCC_SILVER   <- "\xEE\x81\x83";
SCC_GOLD     <- "\xEE\x81\x84";
SCC_RED      <- "\xEE\x81\x85";
SCC_PURPLE   <- "\xEE\x81\x86";
SCC_LTBROWN  <- "\xEE\x81\x87";
SCC_ORANGE   <- "\xEE\x81\x88";
SCC_GREEN    <- "\xEE\x81\x89";
SCC_YELLOW   <- "\xEE\x81\x8A";
SCC_DKGREEN  <- "\xEE\x81\x8B";
SCC_CREAM    <- "\xEE\x81\x8C";
SCC_BROWN    <- "\xEE\x81\x8D";
SCC_WHITE    <- "\xEE\x81\x8E";
SCC_LTBLUE   <- "\xEE\x81\x8F";
SCC_GRAY     <- "\xEE\x81\x90";
SCC_DKBLUE   <- "\xEE\x81\x91";

// Map OpenTTD company colour (0..15) → closest text-colour SCC.
function _ColourSCC(colour_id) {
    local table = [
        SCC_DKBLUE,   // 0  DarkBlue
        SCC_GREEN,    // 1  PaleGreen
        SCC_PURPLE,   // 2  Pink   (no pink text colour)
        SCC_YELLOW,   // 3  Yellow
        SCC_RED,      // 4  Red
        SCC_LTBLUE,   // 5  LightBlue
        SCC_GREEN,    // 6  Green
        SCC_DKGREEN,  // 7  DarkGreen
        SCC_BLUE,     // 8  Blue
        SCC_CREAM,    // 9  Cream
        SCC_PURPLE,   // 10 Mauve
        SCC_PURPLE,   // 11 Purple
        SCC_ORANGE,   // 12 Orange
        SCC_BROWN,    // 13 Brown
        SCC_GRAY,     // 14 Grey
        SCC_WHITE,    // 15 White
    ];
    if (colour_id < 0 || colour_id >= table.len()) return SCC_WHITE;
    return table[colour_id];
}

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

    // Per-Outpost "was this Outpost contributing to the border last
    // month" flag (industry_id -> true). Drives the depletion /
    // demolition news state machine; the actual sign objects are
    // tracked globally in `boundary_signs` below.
    outpost_signs                  = null;

    // Global boundary sign book-keeping. The border of the UNION of
    // all stocked Outposts' territories is computed monthly from the
    // claim matrix; each tile on that boundary gets one sign.
    //   boundary_signs   : tile_index -> sign_id
    //   pending_removal  : tile_index -> weeks remaining before the
    //                       sign on that tile evaporates. Populated
    //                       when a tile drops off the boundary; the
    //                       weekly tick decrements and removes at 0.
    //   last_known_company_colour : company_id -> colour 0..15.
    //                       Polled monthly; if a company changes its
    //                       primary livery colour, every existing
    //                       boundary sign gets its SCC prefix
    //                       updated.
    //   last_decay_day   : game date (in days) of the most recent
    //                       weekly decay tick.
    boundary_signs                 = null;
    pending_removal                = null;
    last_known_company_colour      = null;
    last_decay_day                 = -1;

    // Stage 1.1 label tracking.
    //   outpost_labels       : industry_id   -> "Red-3" string
    //   outpost_label_signs  : industry_id   -> sign_id of the label
    //                          sign. The sign is anchored at the NW
    //                          corner of the 3×3 compound — that's
    //                          the tile directly NORTH of the tower
    //                          in screen space, so the floating
    //                          label appears above the tower
    //                          silhouette instead of overlapping it.
    //   company_label_counter: company_id    -> next integer to use
    //                          when minting a new label for this
    //                          company. Never decrements, so a
    //                          destroyed "Red-3" stays gone — the
    //                          next Red Outpost is "Red-4" or later.
    outpost_labels                 = null;
    outpost_label_signs            = null;
    company_label_counter          = null;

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
    if (this.outpost_labels             == null) this.outpost_labels             = {};
    if (this.outpost_label_signs        == null) this.outpost_label_signs        = {};
    if (this.company_label_counter      == null) this.company_label_counter      = {};
    if (this.outpost_warned             == null) this.outpost_warned             = {};
    if (this.boundary_signs             == null) this.boundary_signs             = {};
    if (this.pending_removal            == null) this.pending_removal            = {};
    if (this.last_known_company_colour  == null) this.last_known_company_colour  = {};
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
        this.MaybeProcessWeek();

        GSController.Sleep(74);   // ~1 game day
    }
}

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

// --- labels (monthly) ----------------------------------------------
//
// Each Outpost gets a per-company auto-assigned label of the form
// "<Colour>-<N>" — "Red-1", "Red-2", ... — placed as a single sign
// on the centre tile of the 3×3 compound. Numbering never reuses
// once an Outpost is destroyed, so the player sees a stable identity
// across the life of the game.

// Map OpenTTD company-colour ID (0..15) to a short readable name.
// Order matches the COLOUR_* constants in `script_company.hpp`.
function MainGS::ColourName(colour_id) {
    local names = [
        "DarkBlue",  "PaleGreen", "Pink",   "Yellow",
        "Red",       "LightBlue", "Green",  "DarkGreen",
        "Blue",      "Cream",     "Mauve",  "Purple",
        "Orange",    "Brown",     "Grey",   "White",
    ];
    if (colour_id >= 0 && colour_id < names.len()) return names[colour_id];
    return "Unknown";
}

// Returns the integer N to use for the next label of this company,
// then advances the counter. Counter never decrements — a destroyed
// Red-3 stays gone; the next Red is Red-4 or higher.
function MainGS::NextLabelNumber(company_id) {
    if (!(company_id in this.company_label_counter)) {
        this.company_label_counter[company_id] <- 1;
    }
    local n = this.company_label_counter[company_id];
    this.company_label_counter[company_id] = n + 1;
    return n;
}

// Determine which company "owns" an Outpost. In Stage 1.x there's
// only one human company, so we always return that. When multi-
// company arrives in Stage 2.x this is where founder-to-owner
// resolution will go.
function MainGS::OutpostOwner(industry_id) {
    return this.human_company;
}

// The tile to attach the Outpost's label sign to. Returns the NW
// corner of the 3×3 (which is what GSIndustry.GetLocation already
// returns) so that the sign floats DIRECTLY ABOVE the tower in
// screen space:
//
//      (0,0)  ← label sign anchored here
//   (1,0)    (0,1)
// (2,0) (1,1) (0,2)         (1,1) is the tower; relative to it,
//   (2,1)    (1,2)          the screen-space offset from (1,1)
//      (2,2)                 to (0,0) is (0, -32) px = straight up.
function MainGS::OutpostLabelTile(location_tile) {
    return location_tile;
}

// Build the visible text for an Outpost's label sign. In Stage 1.1
// it's just the assigned label; future stages will append targeting
// mode and other status hints. Centralised here so all callers go
// through one place.
function MainGS::BuildLabelText(industry_id) {
    if (!(industry_id in this.outpost_labels)) return "";
    return this.outpost_labels[industry_id];
}

// Assign labels to new Outposts, place/update label signs, and
// clean up vanished Outposts.
function MainGS::SyncLabels(outposts) {
    local labeled_new   = 0;
    local signs_placed  = 0;
    local signs_updated = 0;
    local signs_removed = 0;

    foreach (op in outposts.list) {
        // Mint a label the first time we see this Outpost.
        if (!(op.id in this.outpost_labels)) {
            local owner = this.OutpostOwner(op.id);
            // GSCompany.GetPrimaryLiveryColour operates on the
            // "current" company set by GSCompanyMode, not by
            // explicit ID — so wrap the query.
            local colour_id;
            {
                local cm = GSCompanyMode(owner);
                colour_id = GSCompany.GetPrimaryLiveryColour(
                                GSCompany.LS_DEFAULT);
            }
            local colour_name = this.ColourName(colour_id);
            local n           = this.NextLabelNumber(owner);
            this.outpost_labels[op.id] <- colour_name + "-" + n;
            labeled_new++;
        }

        local label_tile   = this.OutpostLabelTile(op.centre);
        local desired_text = this.BuildLabelText(op.id);

        // Place / update under the owner's CompanyMode so the sign
        // text renders in that company's primary colour and follows
        // future colour changes automatically.
        local owner = this.OutpostOwner(op.id);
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
// `boundary_signs`, not here). Fires news on transitions:
//   stocked → empty       : depletion news (first warning), warned=1
//   empty   → empty (w=1) : demolition news (second warning), warned=2
//   empty   → stocked     : warning state cleared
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

// --- boundary signs (the perimeter outline) ------------------------
//
// The border is the boundary of the UNION of all stocked Outposts'
// territories (their claim matrix). One sign per tile on the
// boundary. Computed monthly; obsolete signs decay over up to
// Config.border_sign_decay_weeks_max game weeks.

// Read the current primary livery colour of a given company.
// GSCompany.GetPrimaryLiveryColour reads the COMPANY MODE's company,
// not an explicit ID, so we wrap with GSCompanyMode.
function MainGS::CompanyColourId(company_id) {
    local cm = GSCompanyMode(company_id);
    return GSCompany.GetPrimaryLiveryColour(GSCompany.LS_DEFAULT);
}

// Body of a boundary sign — just the configured character. The
// sign's visible colour comes from its OWNER (wrap BuildSign in
// GSCompanyMode), not from inline SCC codes, so no prefix here.
// Bonus: when the player changes their company colour from the
// company window the engine auto-updates every owned sign on the
// map; we don't need to poll or re-stamp.
function MainGS::BorderSignText() {
    return Config.sign_character;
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

// Sync the on-map boundary-sign set to a freshly computed boundary.
//   - Tiles already in boundary_signs but no longer in the boundary
//     get scheduled for removal with a random 1..N week TTL.
//   - Tiles in boundary that have a pending removal get their
//     removal cancelled (the border came back to this tile).
//   - Tiles in boundary with no sign yet get a new sign placed
//     immediately, prefixed with the company's colour SCC code.
//   - If the company's primary livery colour has changed since the
//     last monthly tick, every existing sign is re-stamped.
function MainGS::ApplyBoundary(boundary, owner_company) {
    local text = this.BorderSignText();
    local placed    = 0;
    local revived   = 0;
    local scheduled = 0;

    // Cap TTLs at >=1 so a freshly scheduled sign never goes in the
    // same week.
    local max_ttl = _max(1, Config.border_sign_decay_weeks_max);

    // All new signs are placed under a CompanyMode for the owner so
    // OpenTTD renders the sign text in that company's primary
    // colour. Colour changes from the company-window are reflected
    // automatically — no re-stamp needed.
    local cm = GSCompanyMode(owner_company);

    // 1. Tiles in the new boundary.
    foreach (t, _ in boundary) {
        if (t in this.boundary_signs) {
            if (t in this.pending_removal) {
                delete this.pending_removal[t];
                revived++;
            }
        } else {
            local sid = GSSign.BuildSign(t, text);
            if (GSSign.IsValidSign(sid)) {
                this.boundary_signs[t] <- sid;
                placed++;
            }
        }
    }

    // 2. Tiles that used to have a sign but aren't in the new
    //    boundary — schedule for fade-out.
    foreach (t, sid in this.boundary_signs) {
        if (t in boundary) continue;
        if (t in this.pending_removal) continue;
        local ttl = (GSBase.RandRange(max_ttl) + 1); // 1..max_ttl
        this.pending_removal[t] <- ttl;
        scheduled++;
    }

    // 3. Defensive sweep: walk every sign currently on the map. Any
    //    sign whose text matches our border-sign character but
    //    whose tile is NOT in the current boundary is either
    //    untracked (orphan from a previous GS run / save migration)
    //    or already-tracked but somehow missed by the loops above.
    //    Adopt it into boundary_signs and schedule its removal so
    //    the weekly decay tidies it up.
    //
    // Older revisions of this GS placed border signs with a leading
    // SCC colour-code (e.g. "\xEE\x81\x91.") before we switched to
    // owner-coloured signs. Strip any leading SCC bytes before the
    // text comparison so those old signs are still recognised.
    local adopted = 0;
    local scanned = 0;
    local all_signs = GSSignList();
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
        this.boundary_signs[tile] <- sid;
        local ttl = (GSBase.RandRange(max_ttl) + 1);
        this.pending_removal[tile] <- ttl;
        adopted++;
    }

    GSLog.Info("[boundary] Border-sign sync this month:");
    GSLog.Info("  - " + placed    + " new sign(s) placed");
    GSLog.Info("  - " + revived   + " sign(s) revived (border returned)");
    GSLog.Info("  - " + scheduled + " sign(s) scheduled for fade-out");
    GSLog.Info("  - defensive sweep: scanned " + scanned +
               " sign(s) on the map, adopted " + adopted);
    GSLog.Info("  - " + this.boundary_signs.len() +
               " sign(s) currently on the map " +
               "(" + this.pending_removal.len() + " pending fade-out)");
}

// Weekly tick: decrement pending TTLs and remove signs whose TTL has
// hit zero. Called from the main day-loop when a game-week has
// passed since the last decay run.
function MainGS::ApplyBorderDecay() {
    if (this.pending_removal == null || this.pending_removal.len() == 0) {
        return;
    }
    // CRITICAL: signs we placed are owned by the human company
    // (we wrapped BuildSign in GSCompanyMode). GSSign.IsValidSign
    // only returns true for signs owned by the CURRENT company-mode
    // (or by deity) — outside the right mode, IsValidSign returns
    // false and RemoveSign is silently skipped. Wrap the whole
    // decay pass so the actual removal hits the map.
    local cm = GSCompanyMode(this.human_company);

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
            local sid = this.boundary_signs[t];
            if (GSSign.IsValidSign(sid)) GSSign.RemoveSign(sid);
            delete this.boundary_signs[t];
            removed++;
        }
        delete this.pending_removal[t];
    }
    if (removed > 0) {
        GSLog.Info("[decay] Weekly sign decay: " + removed +
                   " sign(s) faded out; " +
                   this.pending_removal.len() + " still pending.");
    }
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

    // Step 1: gather Outposts, sync labels, run per-Outpost state
    // machine (which fires the depletion / demolition news).
    local outposts = this.GatherOutposts(in_grace);
    this.LogOutpostInventory(outposts, in_grace);
    this.SyncLabels(outposts);
    this.SyncSigns(outposts, in_grace);

    // Step 2: build the claim matrix once (also used for demolition
    // post-grace) and derive the boundary of the union. New tiles
    // get signs; vanished tiles fade out over Config.border_sign_
    // decay_weeks_max game weeks via the weekly ApplyBorderDecay
    // pass on the main loop.
    GSLog.Info("");
    local claim    = this.BuildClaimMatrix(outposts);
    local boundary = this.ComputeBoundaryTiles(claim);
    this.ApplyBoundary(boundary, this.human_company);

    if (in_grace) {
        GSLog.Info("");
        GSLog.Info("[done] In grace. No demolition this month.");
        GSLog.Info("       prev_marked_for_demolition is unchanged.");
        GSLog.Info("");
        return;
    }

    // Victory check uses the same claim matrix.
    this.CheckVictory(claim);

    // Step 3: scan + demolish.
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
        last_decay_day                 = this.last_decay_day,
        has_prev_marked_for_demolition = this.has_prev_marked_for_demolition,
        victory_achieved               = this.victory_achieved,
        prev_marked_for_demolition     = {},
        outpost_signs                  = {},
        outpost_labels                 = {},
        outpost_label_signs            = {},
        company_label_counter          = {},
        outpost_warned                 = {},
        boundary_signs                 = {},
        pending_removal                = {},
        last_known_company_colour      = {},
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
    if (this.outpost_labels != null) {
        foreach (id, label in this.outpost_labels) {
            out.outpost_labels[id.tostring()] <- label;
        }
    }
    if (this.outpost_label_signs != null) {
        foreach (id, sign in this.outpost_label_signs) {
            out.outpost_label_signs[id.tostring()] <- sign;
        }
    }
    if (this.company_label_counter != null) {
        foreach (cid, n in this.company_label_counter) {
            out.company_label_counter[cid.tostring()] <- n;
        }
    }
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
    this.outpost_labels                 = {};
    this.outpost_label_signs            = {};
    this.company_label_counter          = {};
    this.outpost_warned                 = {};
    this.boundary_signs                 = {};
    this.pending_removal                = {};
    this.last_known_company_colour      = {};
    this.last_decay_day                 = -1;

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
    if ("outpost_labels" in data && typeof data.outpost_labels == "table") {
        foreach (k, v in data.outpost_labels) {
            this.outpost_labels[k.tointeger()] <- v;
        }
    }
    if ("outpost_label_signs" in data && typeof data.outpost_label_signs == "table") {
        foreach (k, v in data.outpost_label_signs) {
            this.outpost_label_signs[k.tointeger()] <- v;
        }
    }
    if ("company_label_counter" in data &&
        typeof data.company_label_counter == "table") {
        foreach (k, v in data.company_label_counter) {
            this.company_label_counter[k.tointeger()] <- v;
        }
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
    if ("last_decay_day" in data) this.last_decay_day = data.last_decay_day;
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
