/*
 * main.nut — Stage 1.2 MainGS.
 *
 * History:
 *   - Stage 1.0: fixed 41×41 Chebyshev territory + month-end
 *     stocked-vs-unstocked cliff.
 *   - Stage 1.1: per-Outpost labels, company-coloured border signs,
 *     weekly fade-out of obsolete signs.
 *   - Stage 1.2 (this file): continuous radius from the §11 formula
 *     (defensive_component = floor(20 × min(1, stockpile / (P × cap)))),
 *     no cliff event, Materiel cargo, Military Supplies Plant industry.
 *     Phase 4 adds altitude bonus, Phase 6 adds industry-window text.
 *
 * Algorithm (executed only at end-of-month):
 *
 *   1. Gather Outposts. For each one, compute its current radius
 *      from stockpile + P + cap. During grace, radius is pinned at
 *      Config.territory_radius regardless of real stockpile.
 *
 *   2. Sync the per-Outpost "contributing to border" state. Fire
 *      depletion / demolition news on transitions (radius>0 →
 *      radius=0 is the new "out of supplies" trigger).
 *
 *   3. Sync the boundary signs. Recompute the boundary of the UNION
 *      of all per-Outpost radius squares from the claim matrix.
 *
 *   4. If still in grace: stop. No demolition, prev_marked untouched.
 *
 *   5. Build the claim matrix from Outposts with radius > 0.
 *
 *   6. Scan the map. For every tile not in claim that's either:
 *        (a) owned by the human company, or
 *        (b) an Outpost industry tile,
 *      add it to current_marked_for_demolition.
 *
 *   7. For every tile in current_marked_for_demolition that was ALSO
 *      in prev_marked_for_demolition, demolish under a GSCompanyMode
 *      of the human company.
 *
 *   8. prev_marked_for_demolition = current_marked_for_demolition.
 *
 * Two-month grace per neutralisation falls out naturally: a tile
 * must be marked at two successive month-ends before it dies. Under
 * the continuous-radius rule there is no longer a sharp "month-end
 * cliff" — instead the radius shrinks gradually each month as the
 * stockpile drains, and tiles fall outside the new perimeter as
 * they go.
 */

require("config.nut");

// Optional per-match overlay (see testing/soak-rig.md §6).
//
// The soak rig writes a small overlay.nut into the GS dir before
// launching openttd, containing assignments like
//
//     Config.radius_offense_k <- 0.20;
//     Config.defense_cap_units <- 500;
//
// to override Config.x defaults for that single match. The file is
// optional; if missing, require() throws and we silently continue
// with the defaults.
try { require("overlay.nut"); _overlay_loaded <- true; }
catch (e) { _overlay_loaded <- false; }

// --- helpers --------------------------------------------------------

function _abs(v) { return v < 0 ? -v : v; }
function _max(a, b) { return a > b ? a : b; }
function _Join(arr, sep) {
    local s = ""; local first = true;
    foreach (e in arr) {
        if (!first) s += sep;
        s += e; first = false;
    }
    return s;
}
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
SCC_BLACK    <- "\xEE\x81\x81";   // V1.11 — added so goal text can reset to default colour after a coloured name segment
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
    defense_cargo    = -1;
    offense_cargo    = -1;   // Troops (TRPS) cargo id

    // Stage 1.5 Phase 5: one-shot corner starter setup guard.
    postgen_done     = false;

    // V1.11 — one-shot guard for DryTheMap (Config.dry_map_terraform).
    // Persisted via Save so a reload doesn't re-terraform the map.
    map_dried        = false;

    // Per-company facility counts ("<company>:M" / ":B") — the first
    // Munitions Works / Barracks a company funds is free; the rest cost £500k.
    facility_count   = null;

    // Stage 1.5: GSGoal id showing % territory owned (-1 = not created).
    // [LEGACY] Single-company goal id; retained for save back-compat.
    // Stage 1.7 (#75) replaces it with the per-company table below.
    territory_goal   = -1;

    // Stage 1.7 (#75): per-company territory-% Goals window rows.
    //   company_id -> GSGoal id. One row per company so the readout
    //   generalises to Stage 2's multi-company game. At 1.7 only the
    //   human company is populated. Persisted via Save()/Load().
    territory_goals  = null;

    // Stage 1.4 Offense tracking.
    //   outpost_offense_component : industry_id -> int. The offensive
    //     radius component derived from LAST month's Troops delivery,
    //     floor(k*sqrt(troops)). Applied to THIS month's radius (the
    //     one-month delay rule). Updated at the end of each month's
    //     GatherOutposts from the freshly-polled monthly total.
    //   outpost_troops_last_month : industry_id -> int. Raw Troops
    //     delivered in the most-recently-polled month, kept for the
    //     label-sign display.
    outpost_offense_component      = null;
    outpost_troops_last_month      = null;

    // Company / founding tracking
    human_company    = -1;     // FIRST company; drives Stage-1 single-company features
    founding_date    = -1;     // founding date of human_company (legacy)
    bonus_pending    = true;
    // Per-company founding dates (company_id -> date) for ALL companies.
    // Drives the multi-company HQ-relocation poll + per-company grace.
    company_founding = null;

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
    // Stage 1.3 bug-fix: store the per-Outpost integer N separately
    // from the rendered "Colour-N" string. The colour part is
    // re-derived from the current company colour on every SyncLabels
    // pass so changing your company colour live-updates every label.
    // outpost_label_number : industry_id -> integer N.
    outpost_label_number           = null;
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

    // --- Stage 1.6 — HQ relocation -----------------------------------
    //
    //   hqcs_object_type : resolved FEAT_OBJECTS type id for the
    //                      HQ Construction Site (-1 until GRF loaded).
    //   hq_current_tile  : company_id -> last SANCTIONED HQ tile. Kept
    //                      in sync by every GS-initiated HQ move so the
    //                      daily poll only reacts to player relocations.
    //   hq_relocation    : company_id -> { target_tile, old_hq_tile,
    //                      target_date, opens_sign, closes_sign } for
    //                      the one outstanding relocation window.
    hqcs_object_type               = -1;
    hq_current_tile                = null;
    hq_relocation                  = null;

    // --- Stage 1.8 — Auz Fences perimeter object --------------------
    //
    //   boundary_fence_type  : resolved GSObjectType id for
    //     Config.border_fence_object_local_id within
    //     Config.border_fence_grfid (Auz Fences). -1 until resolved.
    //   boundary_use_objects : true once the resolver succeeds. False
    //     means the Auz Fences pack is not installed and we fall
    //     back to the Stage-1.1 sign-based perimeter.
    //
    // `boundary_signs` (above) keeps its name + persisted shape; the
    // *value* stored under each tile key is either a GSSign id (when
    // boundary_use_objects is false — legacy meaning) or the sentinel
    // 1 (when boundary_use_objects is true — object placed on the
    // tile, no sign id to track). Removal goes through
    // GSTile.DemolishTile in the object path and GSSign.RemoveSign in
    // the legacy path.
    boundary_fence_type            = -1;
    boundary_use_objects           = false;

    // --- Stage 1.10 — single-player opening state -------------------
    //
    //   welcome_shown           : company_id -> true once the welcome
    //                             modal has fired for that company.
    //   welcome_nudge_sent      : company_id -> true once the pre-HQ
    //                             "build your headquarters first" news
    //                             entry has been sent (one-shot per
    //                             company at RegisterCompany).
    //   hq_seen                 : company_id -> true on first valid
    //                             GetCompanyHQ sighting (drives the
    //                             one-shot welcome trigger).
    //   raw_industry_types      : { type_id -> true } — vanilla raw
    //                             producers (Coal Mine, Oil Wells/Rig,
    //                             Iron Ore Mine, Farm, Forest, Power
    //                             Plant). Resolved lazily by name
    //                             match; players cannot fund these
    //                             (Phase 5 — refund + demolish-best-
    //                             effort + news).
    //   raw_industry_types_resolved : true once the resolver has run
    //                             at least once after the GRF + vanilla
    //                             industry types are loaded.
    //   gs_funded_industries    : { industry_id -> true } — populated
    //                             by RunPostGenSetup so HandleIndustry-
    //                             Open can distinguish GS-funded raws
    //                             from player-funded ones (the HQ-first
    //                             gate and Phase-5 raw filter both
    //                             skip GS-funded entries).
    //   welcome_story_page      : the GSStoryPage id for the persistent
    //                             "Warworks Briefing" page (-1 until
    //                             created).
    //
    // HQ-supply-MATE state (`first_outpost`, supply_active, etc.) was
    // explored during the Stage 1.10 planning session and ABANDONED —
    // the supply-cut on HQ-relocation interacted badly with the
    // existing HQ-relocation flow. The 10-tile proximity rule was
    // re-aimed at HQ-from-corner (see L2 in design/stage1.10_tasks.md
    // updated 2026-06-01).
    welcome_shown                  = null;
    welcome_nudge_sent             = null;
    hq_seen                        = null;
    raw_industry_types             = null;
    raw_industry_types_resolved    = false;
    gs_funded_industries           = null;
    welcome_story_page             = -1;   // global page (COMPANY_INVALID)
    welcome_story_page_company     = null; // per-company page; company_id -> page id
    // Stage 1.10 Option 1 — one-shot pre-reward news flags. Both
    // single-shot per company so the news ticker doesn't repeat.
    hq_corner_warning_sent         = null;
    pre_hq_industry_warning_sent   = null;
    pre_hq_raw_warning_sent        = null;
    // Stage 1.10 Option 1 — engine-side news suppression done once
    // at Start(). Tracks success so a save/load doesn't re-spam the
    // GSGameSettings.SetValue call (cheap, but tidy).
    news_suppression_configured    = false;
    // Stage 1.10 — global goal id (win-threshold readout visible to
    // every company). Per-company goals stay in `territory_goals`.
    global_goal                    = -1;
    // V1.11 — one-shot day-1 seed flag for SeedTerritoryGoalOnce. Set
    // true once the goal entry exists so subsequent Tick passes don't
    // re-create it. Reset to false on Load so reloaded saves re-seed
    // on the next Tick (cheap; UpdateTerritoryGoal is idempotent).
    territory_goal_seeded          = false;
    // Stage 1.10 (revised 2026-06-01) — one-shot HQ-placement reward
    // and per-company Outpost counter for the "first N free" rule.
    //   hq_reward_paid   : company_id -> true once Config.hq_placement_
    //                      reward has been credited (idempotent on
    //                      poll re-entry / save-reload).
    //   outpost_count    : company_id -> integer (Outposts opened for
    //                      that company over the match's lifetime).
    //                      Used to decide whether to refund the build
    //                      cost in HandleIndustryOpen.
    hq_reward_paid                 = null;
    outpost_count                  = null;

    /* `compound_fence_type` (Stage 1.8 compound-ring fence) was
     * removed 2026-05-30 along with PlaceCompoundFence — see the
     * commented-out hook in HandleIndustryOpen. Kept as a comment
     * so anyone reading save/load code knows the field never
     * existed in shipped savegames. */
    // Last monthly territory claim matrix (tile -> true), the union of all
    // stocked Outposts' claimed tiles. Used by the HQ-relocation territory
    // rule: after the founding grace, the HQ may only relocate into own
    // territory. Recomputed each ProcessMonthEnd; not persisted.
    claim_matrix                   = null;

    // --- Stage 1.3 ---------------------------------------------------

    // Terraform rate-limit applied once at match start (Phase 3).
    terraform_configured           = false;

    // NOTE: voluntary Outpost demolition (Phase 5) is DROPPED from
    // Stage 1.3. Vanilla industries cannot be removed by a Game
    // Script without an engine command (GSTile.DemolishTile is
    // refused on industry tiles), and the engine-patch route is out
    // of scope for the mod. A mod-only "fake demolish" (strip
    // radius/signs + refund, leave the building inert on the map) is
    // tracked in the backlog for a later stage. See backlog #57.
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

    // Effective-config dump (post-overlay). Scraped by the soak rig into
    // match-summary.json so post-hoc analysis can correlate config→outcome.
    // Line format MUST stay stable: `[overlay-effective] k=v k=v ...`.
    local _eff = "";
    foreach (k, v in Config) {
        // Stringify deterministically. Lists become JSON-ish bracket form.
        local sv;
        if (typeof v == "array") {
            local parts = []; foreach (e in v) parts.append(""+e);
            sv = "[" + _Join(parts, ",") + "]";
        } else if (typeof v == "string") {
            sv = "\"" + v + "\"";
        } else {
            sv = "" + v;
        }
        if (_eff.len() > 0) _eff += " ";
        _eff += k + "=" + sv;
    }
    GSLog.Info("[overlay-effective] loaded=" + _overlay_loaded + " " + _eff);

    if (this.outpost_signs              == null) this.outpost_signs              = {};
    if (this.outpost_labels             == null) this.outpost_labels             = {};
    if (this.outpost_label_signs        == null) this.outpost_label_signs        = {};
    if (this.outpost_label_number       == null) this.outpost_label_number       = {};
    if (this.company_label_counter      == null) this.company_label_counter      = {};
    if (this.outpost_warned             == null) this.outpost_warned             = {};
    if (this.boundary_signs             == null) this.boundary_signs             = {};
    if (this.pending_removal            == null) this.pending_removal            = {};
    if (this.last_known_company_colour  == null) this.last_known_company_colour  = {};
    if (this.prev_marked_for_demolition == null) this.prev_marked_for_demolition = {};
    if (this.facility_count             == null) this.facility_count             = {};
    if (this.outpost_offense_component  == null) this.outpost_offense_component  = {};
    if (this.outpost_troops_last_month  == null) this.outpost_troops_last_month  = {};
    if (this.hq_current_tile            == null) this.hq_current_tile            = {};
    if (this.hq_relocation              == null) this.hq_relocation              = {};
    if (this.claim_matrix               == null) this.claim_matrix               = {};
    if (this.company_founding           == null) this.company_founding           = {};
    if (this.territory_goals            == null) this.territory_goals            = {};
    // Stage 1.10 — single-player opening state init.
    if (this.welcome_shown                == null) this.welcome_shown                = {};
    if (this.welcome_nudge_sent           == null) this.welcome_nudge_sent           = {};
    if (this.hq_seen                      == null) this.hq_seen                      = {};
    if (this.raw_industry_types           == null) this.raw_industry_types           = {};
    if (this.gs_funded_industries         == null) this.gs_funded_industries         = {};
    if (this.hq_reward_paid               == null) this.hq_reward_paid               = {};
    if (this.outpost_count                == null) this.outpost_count                = {};
    if (this.hq_corner_warning_sent       == null) this.hq_corner_warning_sent       = {};
    if (this.pre_hq_industry_warning_sent == null) this.pre_hq_industry_warning_sent = {};
    if (this.pre_hq_raw_warning_sent      == null) this.pre_hq_raw_warning_sent      = {};
    if (this.welcome_story_page_company   == null) this.welcome_story_page_company   = {};

    // Stage 1.10 Option 1 — suppress engine industry-open news ticker
    // so the GS-funded coverage industries at game start don't flood
    // the player's news feed. Idempotent (tracked via flag).
    this.ConfigureSuppressNews();

    // Stage 1.10 (revised 2026-06-02) — set the engine's max-loan
    // setting to Config.max_loan_amount BEFORE company registration
    // so the Finances window advertises the right borrowing capacity.
    // Combined starting capacity = Config.starting_cash + max_loan.
    this.ConfigureMaxLoan();

    // Force the game setting that allows multiple industries of the
    // same type per town. Without this, OpenTTD's
    // FindTownForIndustry() rejects a second Outpost in any town
    // that already has one — and the rejection happens before our
    // location_check callback can override it.
    this.EnableMultipleIndustryPerTown();
    this.EnableRawIndustryConstruction();    // needed for GS raw-resource coverage (Phase 5)
    this.DisableBreakdowns();                // vehicles never break down (playtest feel)
    this.EnableFoundTown();                  // GS founds a town in each corner

    // Phase 3 — apply the engine terraform rate-limit once at match
    // start (idempotent; guarded by terraform_configured).
    this.ConfigureTerraformBudget();

    while (true) {
        // V1.11 (2026-06-14): catch Squirrel exceptions in Tick so a
        // single missing API symbol or bad cargo lookup doesn't take
        // the whole GS down. The V1.10 lang-file packaging slip
        // surfaced this — GSText.STR_WARWORKS_BRIEFING threw on
        // tick 1 and every Stage-1 feature (HQ bonus, Outpost cost,
        // territory borders, sign labels) silently went dark.
        try {
            this.Tick();
        } catch (e) {
            GSLog.Error("[tick] Uncaught exception: " + e +
                        " — continuing next tick.");
        }
        GSController.Sleep(74);   // ~1 game day
    }
}

// One iteration of the main loop. Factored out of Start() so scripted
// tests can drive the EXACT per-tick logic the live game runs (company
// registration, type resolution, post-gen, monthly/weekly work, and the
// HQ-relocation poll) instead of hand-calling individual methods.
function MainGS::Tick() {
    this.DrainEvents();

    // Register all companies. Companies created before this GS starts
    // (the SP human company; the initial MP companies) never deliver
    // ET_COMPANY_NEW, and MP companies can join mid-game, so scan every
    // iteration (cheap, idempotent) in addition to the event path.
    this.ScanForCompanies();

    if (this.outpost_type == -1) {
        this.outpost_type = this.FindOutpostType();
        if (this.outpost_type != -1) {
            GSLog.Info("Outpost industry type id = " + this.outpost_type);
        }
    }
    if (this.defense_cargo == -1) {
        this.defense_cargo = this.FindDefenseCargo();
        if (this.defense_cargo != -1) {
            GSLog.Info("Defense cargo id = " + this.defense_cargo +
                       " (label MATE — Materiel)");
        }
    }
    if (this.offense_cargo == -1) {
        this.offense_cargo = this.FindOffenseCargo();
        if (this.offense_cargo != -1) {
            GSLog.Info("Offense cargo id = " + this.offense_cargo +
                       " (label TRPS — Troops)");
        }
    }

    // V1.11 — one-shot full-map terraform pass (no water). Guarded
    // by its own map_dried flag; runs once per match (including the
    // first reload of an older save). Placed BEFORE RunPostGenSetup
    // so corner towns + raw industries see the post-terraform map.
    this.DryTheMap();

    // Stage 1.5 Phase 5: one-shot corner starter setup (runs once both
    // mod cargoes are resolved).
    this.RunPostGenSetup();

    if (this.boundary_fence_type == -1) {
        this.boundary_fence_type = this.FindBoundaryFenceType();
        if (this.boundary_fence_type != -1) {
            this.boundary_use_objects = true;
            GSLog.Info("[boundary] Auz Fences pack resolved — perimeter " +
                       "switched to GSObjectType.BuildObject path.");
        }
    }

    this.SeedTerritoryGoalOnce();  // V1.11 — day-1 Goals window visibility
    this.MaybeProcessMonth();
    this.MaybeProcessWeek();
    this.PollHQRelocation();   // Stage 1.6 — daily HQ relocation poll
    this.PollWelcomeBriefing();// Stage 1.10 — first-time briefing trigger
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

function MainGS::DrainEvents() {
    while (GSEventController.IsEventWaiting()) {
        local e  = GSEventController.GetNextEvent();
        local et = e.GetEventType();

        if (et == GSEvent.ET_INDUSTRY_OPEN) {
            local ie = GSEventIndustryOpen.Convert(e);
            this.HandleIndustryOpen(ie.GetIndustryID());
            continue;
        }
        if (et != GSEvent.ET_COMPANY_NEW) continue;

        local ce  = GSEventCompanyNew.Convert(e);
        this.RegisterCompany(ce.GetCompanyID(), "event");
    }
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
            // V1.11 — currency-agnostic; the amount + symbol come from
            // the welcome modal which uses {CURRENCY_SHORT} in the lang
            // file. News ticker just nudges, doesn't quote the amount.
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

// --- Stage 1.3: build cost, terraform budget, demolition ----------

// Effective Outpost build cost for the active mode. "production" =
// the configured £100k baseline; anything else (default "testing")
// is free. The 50% demolition refund is derived from the same value.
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

    // Stage 1.10 (revised 2026-06-01) — first `outpost_free_count`
    // Outposts per company are refunded. Increment-then-test so the
    // first Outpost is index 1 and the Nth is the last free one.
    if (this.outpost_count == null) this.outpost_count = {};
    local prior = (owner in this.outpost_count) ? this.outpost_count[owner] : 0;
    local n = prior + 1;
    this.outpost_count[owner] <- n;
    local free = (n <= Config.outpost_free_count);

    // V1.11 (2026-06-14) cost-model switch: the NewGRF now sets
    // fund_cost_multiplier=171 on the Outpost industry (was 0), so
    // the engine ALREADY charged ~£500,976 at the fund dialog
    // (matches the Munitions Works / Barracks pattern). The GS no
    // longer applies a second ChangeBankBalance(-OutpostBuildCost())
    // on 2nd+ Outposts — doing so would double-charge. Free-quota
    // Outposts get the engine charge refunded here instead of just
    // being skipped.
    local engine_cost = GSIndustryType.GetConstructionCost(itype);

    GSLog.Info("");
    GSLog.Info("[event] Outpost funded — industry #" + industry_id +
               " at tile " + tile + " (engine_cost=" + engine_cost +
               ", #" + n + " for company, free<=" +
               Config.outpost_free_count + ").");
    if (free) {
        GSCompany.ChangeBankBalance(owner, engine_cost,
            GSCompany.EXPENSES_CONSTRUCTION, tile);
        GSLog.Info("        Outpost #" + n + " for company " + owner +
                   " — within the free quota (" + Config.outpost_free_count +
                   "). Refunded engine charge \xC2\xA3" + engine_cost + ".");
    } else {
        GSLog.Info("        Outpost #" + n + " is past the free quota — " +
                   "engine charge \xC2\xA3" + engine_cost +
                   " stands (no GS true-up).");
    }

    this.EnsureNoClosure(industry_id);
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

// Stage 1.10 L2 — Chebyshev distance from `tile` to the nearest of
// the four map-corner anchors. Used to enforce the "HQ within 10
// tiles of a corner" rule. CornerAnchors() returns the inset corners
// the GS already uses for resource coverage; reusing them keeps the
// rule consistent with where industry coverage already exists.
function MainGS::DistanceToNearestCorner(tile) {
    local best = -1;
    foreach (a in this.CornerAnchors()) {
        local d = GSMap.DistanceMax(tile, a);
        if (best == -1 || d < best) best = d;
    }
    return best;
}

// Same, but also returns the corner tile itself. Returns
// { corner, distance }. Used by the snap-on-violation path so we
// know where to relocate the HQ to.
function MainGS::NearestCorner(tile) {
    local best_c = GSMap.TILE_INVALID;
    local best_d = -1;
    foreach (a in this.CornerAnchors()) {
        local d = GSMap.DistanceMax(tile, a);
        if (best_d == -1 || d < best_d) {
            best_d = d;
            best_c = a;
        }
    }
    return { corner = best_c, distance = best_d };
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
    // V1.11 — currency-agnostic. ChangeBankBalance above shows the
    // amount in the player's chosen currency in the finances window
    // and the corner-of-screen money delta; no need to re-quote here.
    GSNews.Create(GSNews.NT_GENERAL,
        "Headquarters established. Starting funds have been credited " +
        "to your treasury.",
        cid, (hq != null && hq != GSMap.TILE_INVALID)
                ? GSNews.NR_TILE : GSNews.NR_NONE,
        (hq != null && hq != GSMap.TILE_INVALID) ? hq : 0);
}

// V1.11 (2026-06-14) — monthly recurring reminder modal until the
// player has correctly placed their HQ (i.e. the placement reward
// has been credited). Fired from ProcessMonthEnd. Skips silently
// once hq_reward_paid[cid] is true.
//
// GSText.STR_HQ_REMINDER carries the briefing item-#1 wording in the
// same colour-coded style as the welcome popup. Same defensive
// guard as ShowWelcomeFor (V1.10's missing-lang bug): if the lang
// string is unavailable, fall back to plain text rather than crash.
//
// QID is unique per fire (4000 + cid + month_index * 16) so OpenTTD
// doesn't dedupe successive months' modals as the "same question".
function MainGS::RemindHQPlacementMonthly(cid) {
    // V1.11 diagnostic — explain every skip path so a missing modal
    // is debuggable from the capture log without re-instrumenting.
    if (this.hq_reward_paid != null && cid in this.hq_reward_paid) {
        GSLog.Info("[hq-remind] Skip for company " + cid +
                   " — reward already paid (HQ placed correctly).");
        return;
    }
    if (GSCompany.ResolveCompanyID(cid) == GSCompany.COMPANY_INVALID) {
        GSLog.Info("[hq-remind] Skip for company " + cid +
                   " — ResolveCompanyID says INVALID.");
        return;
    }

    // STR_HQ_REMINDER takes one parameter — the reward, rendered via
    // {CURRENCY_SHORT} so the player's chosen currency is honoured.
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
        // Plain-text fallback — no currency symbol; raw integer.
        body = "Reminder: place your HQ within " +
               Config.hq_corner_max_distance +
               " tiles of a map corner to claim your starting funds of " +
               Config.hq_placement_reward + ".";
    }

    // V1.11 fix — QID must fit in uint16 (script_goal.cpp:140
    // EnforcePrecondition uniqueid <= UINT16_MAX). The earlier
    // `4000 + cid + month_idx * 16` formula produced ~390k for a
    // 2026 start year, the precondition failed, Question returned
    // false, and the news fallback fired instead of the modal
    // (matches the "Question modal refused for company 0" log).
    // Plain month_idx already differs across consecutive months;
    // no multiplier needed. Safe for ~5000 years of play.
    local now = GSDate.GetCurrentDate();
    local month_idx = GSDate.GetYear(now) * 12 + GSDate.GetMonth(now);
    local QID = 4000 + cid + month_idx;
    if (QID > 65535 || QID < 0) {
        // Safety net for the year ~5000 edge case. Truncate to a
        // 14-bit space + 4000 offset so it stays in range.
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
                 "This is checked at the end of each month. Player " +
                 "infrastructure outside player territory will then get " +
                 "destroyed. There is a nine month grace period before any " +
                 "infrastructure gets demolished in this way.");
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
    // Substitutions match the order of {NUM} placeholders in
    // mod/gs/lang/english.txt: end-of-match year, victory %, free
    // outpost count.
    local year     = this.EndOfMatchYear(cid);
    local vict_pct = (Config.victory_tile_ratio * 100.0).tointeger();

    // V1.11 (2026-06-14): defend against a missing GS lang file. If
    // the package was uploaded without lang/english.txt (the V1.10
    // footgun), GSText.STR_WARWORKS_BRIEFING throws "the index '…'
    // does not exist", which kills the GS on the first Tick — taking
    // HQ bonus, territory borders, Outpost cost, and sign labels
    // with it. Guard the access; fall back to a plain-text modal so
    // the rest of the GS keeps working.
    //
    // Param order MUST match the placeholder order inside
    // lang/english.txt STR_WARWORKS_BRIEFING:
    //   1. {NUM}            end-of-match year   (opening paragraph)
    //   2. {NUM}             victory threshold % (opening paragraph)
    //   3. {CURRENCY_SHORT}  HQ placement reward (item 1)  ← V1.11 new
    //   4. {NUM}             outpost free count  (item 2)
    // CURRENCY_SHORT renders the reward in whatever currency the
    // player picked in Game Options (so "£600K" / "$600K" / "€600K"
    // etc.), with thousands magnitude suffix. Pre-V1.11 the briefing
    // hardcoded "£600k" which broke for non-GBP players.
    local body = null;
    local lang_ok = false;
    try {
        if ("STR_WARWORKS_BRIEFING" in GSText) {
            body = GSText(GSText.STR_WARWORKS_BRIEFING,
                          year, vict_pct, Config.hq_placement_reward,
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
        // Plain-text fallback: no currency symbol — just raw integer.
        // Lang-driven path is what should reach the player normally;
        // this branch only fires on a packaging bug, so currency-
        // localisation isn't worth a second formatting path.
        body = "Welcome to Warworks. Place your HQ within " +
               Config.hq_corner_max_distance +
               " tiles of a map corner to claim the startup grant of " +
               Config.hq_placement_reward + ". " +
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

// Add `n` whole months to a date, clamping the day-of-month to 28 so
// the result is always a valid calendar date regardless of month
// length. Date-based so calendar-length variance cannot drift the
// 18-month window.
function MainGS::DateAddMonths(date, n) {
    local y  = GSDate.GetYear(date);
    local m0 = GSDate.GetMonth(date) - 1 + n;   // 0-based month + offset
    local d  = GSDate.GetDayOfMonth(date);
    y += m0 / 12;
    local m = (m0 % 12) + 1;
    if (d > 28) d = 28;
    return GSDate.GetDate(y, m, d);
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
            // and refund the engine relocation fee so the player
            // can keep retrying within their £10k starter budget.
            // Re-evaluate corner validity at the new tile.
            this._RefundEngineHQFee(c);
            this.hq_current_tile[c] <- target;
            local d = this.DistanceToNearestCorner(target);
            GSLog.Info("[hq-reloc] pre-reward relocation accepted; " +
                       "new baseline " + target + " (corner distance " +
                       d + "/" + Config.hq_corner_max_distance + ").");
            if (this.HQTileNearCorner(target)) {
                this.PayHQPlacementReward(c);
            } else {
                this._SendHQCornerWarningOnce(c, target, d);
            }
            return;
        }

        // Post-reward path — standard Stage 1.6 snap-back + Stage 1.6
        // territory-rule check inside BeginRelocation.
        this.SnapBackHQ(c, old);   // resets hq_current_tile[c] = old

        if (active) {
            this.RelocationFeedback(c,
                "A headquarters relocation is already under way. The new " +
                "move was ignored, but the relocation fee was charged.");
        } else {
            this.BeginRelocation(c, target, old);
            active = (c in this.hq_relocation);
        }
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
    // V1.11 — currency-agnostic. The amount + symbol are quoted in the
    // welcome modal and the monthly reminder via {CURRENCY_SHORT};
    // the news ticker just describes the rule.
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
    // The engine HQ build cost = _price[PR_BUILD_COMPANY_HQ] *
    // build_object_size (= 4 for the 2x2 HQ). No GSGoal-style
    // API exposes the live price, so we approximate with a small
    // fixed amount the player can afford within Config.starting_cash.
    // If a future API lands GetHQBuildCost(), wire it in here.
    local approx = 8000;   // ~vanilla early-game HQ build cost ballpark
    GSCompany.ChangeBankBalance(c, approx,
        GSCompany.EXPENSES_CONSTRUCTION, GSMap.TILE_INVALID);
    GSLog.Info("[hq-corner] Refunded approx \xC2\xA3" + approx +
               " HQ relocation fee to company " + c +
               " (pre-reward fix-up phase).");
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

// True if `tile` lies in the company's own territory (the monthly claim
// matrix — union of stocked Outposts). Stage 1 is single-company, so the
// claim matrix IS the human company's territory.
function MainGS::TileInOwnTerritory(company, tile) {
    if (this.claim_matrix == null) return false;
    return (tile in this.claim_matrix);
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
    if (!this.InGracePeriod(company) && !this.TileInOwnTerritory(company, target)) {
        this.RelocationFeedback(company,
            "After the founding grace period the headquarters can only be " +
            "relocated within your own territory. The relocation was " +
            "cancelled; the relocation fee was charged.");
        GSLog.Info("[hq-reloc] rejected post-grace relocation for company " +
                   company + " to " + target + " (outside own territory).");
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
function MainGS::CheckHQEnemyTerritoryLoss(claim) {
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

// ════════════════════════════════════════════════════════════════
// Stage 1.5 Phase 5 — post-gen starter setup (corner-anchored).
//
// Runs ONCE at match start (guarded by postgen_done). For each of the
// four map corners — the company start positions — it guarantees raw-
// resource coverage and pre-places one Munitions Works + one Barracks.
// Anchored on corners because no company HQ exists yet at match start
// (§11 "HQ in their corner" → the corner is the anchor).
//
// NOTE: GS-side code is validated on the remote build, not locally
// (the .nut files are tarred, not compiled by nmlc).
// ════════════════════════════════════════════════════════════════
function MainGS::CargoIdByLabel(label) {
    foreach (cid, _ in GSCargoList()) {
        if (GSCargo.GetCargoLabel(cid) == label) return cid;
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

    // V1.11 — scatter pass. Pick random tiles inside the
    // (2 * max_ring + 1)² bounding box around the anchor and try to
    // build there. Cap attempts so a fully unbuildable area still
    // falls through to the spiral pass instead of looping forever.
    //
    // Why: V1.10's spiral approach below picks the FIRST valid tile
    // at ring 0, then ring 1, etc. — so successive
    // BuildIndustryNear calls from EnsureResourceCoverage all
    // cluster against the anchor and the corner industries end up
    // touching each other. Random-first decorrelates the picks and
    // spreads industries across the radius square. Spiral stays as
    // the last-ditch fallback so failure modes don't regress.
    //
    // Determinism note: GSBase.RandRange is seeded from the world-gen
    // seed, so a given seed still produces the same corner layout
    // run-to-run. The Stage 1.9 / backlog #80 determinism guarantee
    // is preserved as long as nothing else perturbs the RNG between
    // game start and RunPostGenSetup.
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

// Stage 1.9 / backlog #79 — raw-output pinning.
//
// The engine random-walks vanilla raw-industry production over time
// which can under-supply the Munitions Works. The earlier attempt
// (Stage 1.5) tried to override production via the NewGRF
// `produce_256_ticks` callback on vanilla types — confirmed IGNORED
// (the engine does not let an external GRF override vanilla industry
// production). The GS-side clamp is the only path the engine actually
// supports: call SetProductionLevel each month on every raw producer
// of a munitions_raw_labels cargo.
//
// API: SetProductionLevel(industry_id, prod_level, show_news, custom_news).
// `show_news = false` suppresses the per-industry news popup the engine
// would otherwise raise every month for every raw producer (would be a
// torrent). `custom_news = null` is the no-text variant. The level snap
// is immediate (no easing) — for our monthly re-pin that is the
// behaviour we want; the engine's monthly random walk still moves the
// level between our pins but the long-term mean is anchored.
//
// Must be called in deity mode (the GS default) — the engine refuses
// SetProductionLevel inside a GSCompanyMode block.
//
// Cached: the raw-cargo set + the raw-type set are recomputed on
// every call. Both lookups are cheap (≤ 6 cargoes × ≤ 64 types) and
// must re-run if a savegame is loaded with a different cargo subset.
function MainGS::PinRawProduction() {
    if (!Config.raw_production_pin) return;
    local target = Config.raw_production_level;
    // Set of raw cargo ids the Munitions Works actually consumes.
    local raw_cids = {};
    foreach (label in Config.munitions_raw_labels) {
        local cid = this.CargoIdByLabel(label);
        if (cid != -1) raw_cids[cid] <- true;
    }
    if (raw_cids.len() == 0) return;
    // Set of industry types that produce at least one of those cargoes.
    // Built from the type list (not the live-industry list) so the
    // membership test below is a single dict hit per industry.
    local raw_types = {};
    foreach (type_id, _ in GSIndustryTypeList()) {
        local produced = GSIndustryType.GetProducedCargo(type_id);
        foreach (cid, _ in raw_cids) {
            if (produced.HasItem(cid)) {
                raw_types[type_id] <- true;
                break;
            }
        }
    }
    // Pin every live raw industry of one of those types back to target.
    local pinned = 0;
    local skipped = 0;
    foreach (iid, _ in GSIndustryList()) {
        if (!GSIndustry.IsValidIndustry(iid)) continue;
        if (!(GSIndustry.GetIndustryType(iid) in raw_types)) continue;
        if (GSIndustry.SetProductionLevel(iid, target, false, null)) {
            pinned++;
        } else {
            skipped++;
        }
    }
    if (Config.verbose_logging) {
        GSLog.Info("[raw-pin] Re-pinned " + pinned + " raw industries to level " +
                   target + " (~" + (target * 100 / 16) + "% of vanilla)" +
                   (skipped > 0 ? "; " + skipped + " refused" : "") + ".");
    }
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

// A random tile within +/- spread of `anchor` (used to scatter the
// guaranteed raws across the corner area rather than clustering them).
function MainGS::RandomTileNear(anchor, spread) {
    if (spread < 1) spread = 1;
    local ax = GSMap.GetTileX(anchor) + GSBase.RandRange(2 * spread + 1) - spread;
    local ay = GSMap.GetTileY(anchor) + GSBase.RandRange(2 * spread + 1) - spread;
    local t = GSMap.GetTileIndex(ax, ay);
    return GSMap.IsValidTile(t) ? t : anchor;
}

// Nearest buildable LAND tile to `tile`, scanning outward in expanding
// rings up to max_r. Corners can fall on water; this slides the anchor
// onto land so coverage industries + facilities have somewhere to go.
// (The GS runs post-gen and cannot remove sea, so it adapts instead.)
function MainGS::NearestLand(tile, max_r) {
    if (GSTile.IsBuildable(tile)) return tile;
    local ax = GSMap.GetTileX(tile);
    local ay = GSMap.GetTileY(tile);
    local w = GSMap.GetMapSizeX(), h = GSMap.GetMapSizeY();
    for (local r = 1; r <= max_r; r++) {
        for (local dx = -r; dx <= r; dx++) {
            for (local dy = -r; dy <= r; dy++) {
                local adx = (dx < 0) ? -dx : dx;
                local ady = (dy < 0) ? -dy : dy;
                if (adx != r && ady != r) continue;       // ring perimeter only
                local x = ax + dx, y = ay + dy;
                // Bounds-check BEFORE GetTileIndex: negative / overflow coords
                // wrap to the opposite edge otherwise (breaks corner anchors).
                if (x < 0 || y < 0 || x >= w || y >= h) continue;
                local t = GSMap.GetTileIndex(x, y);
                if (GSMap.IsValidTile(t) && GSTile.IsBuildable(t)) return t;
            }
        }
    }
    return tile;   // give up — caller's build attempts will just fail/log
}

// The four map-corner anchors (inset by starter_corner_margin).
function MainGS::CornerAnchors() {
    local m = Config.starter_corner_margin;
    local w = GSMap.GetMapSizeX(), h = GSMap.GetMapSizeY();
    // The outermost row/col (x=0, y=0) and the far SE edge are MP_VOID —
    // GetTileIndex(0,0) is an INVALID tile, so anchoring there breaks
    // GetTileX/Y + NearestLand. Clamp into the valid playable area
    // [1 .. size-2]. margin=0 therefore means the literal usable corner
    // (1,1), not the void (0,0).
    local lo_x = (m < 1) ? 1 : m;
    local lo_y = (m < 1) ? 1 : m;
    local hi_x = w - 1 - m; if (hi_x > w - 2) hi_x = w - 2;
    local hi_y = h - 1 - m; if (hi_y > h - 2) hi_y = h - 2;
    return [
        GSMap.GetTileIndex(lo_x, lo_y),
        GSMap.GetTileIndex(hi_x, lo_y),
        GSMap.GetTileIndex(lo_x, hi_y),
        GSMap.GetTileIndex(hi_x, hi_y),
    ];
}

// One-shot match-start setup. Idempotent via postgen_done.
function MainGS::RunPostGenSetup() {
    if (this.postgen_done) return;
    // Need both mod cargoes resolved so the facility types can be found.
    if (this.defense_cargo == -1 || this.offense_cargo == -1) return;
    // V1.11 note: DryTheMap was previously called here, but
    // postgen_done is persisted, so an old save that pre-dates the
    // dry-map feature short-circuits past it. DryTheMap is now
    // driven directly from Tick with its own (map_dried) guard so
    // existing saves still terraform on first reload.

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
        local town_ok = this.FoundCornerTown(anchor);
        local covered = this.EnsureResourceCoverage(anchor);
        GSLog.Info("[postgen] Corner " + corner + "/4 @ tile " + anchor +
                   " (from " + raw_anchor + "): raws " + covered + "/" + total_raws +
                   ", town=" + (town_ok ? "yes" : "NO"));
    }
    // Stage 1.9 / backlog #79 — pin raw-industry output immediately so
    // the first month of play does not inherit a random fluctuation.
    // The monthly re-pin in ProcessMonthEnd handles drift after this.
    this.PinRawProduction();
    this.postgen_done = true;
    GSLog.Info("[postgen] Corner setup complete (4 corners processed).");
}

// V1.11 — Scan whole map; raise every water tile until none remain.
// Iterative because raising one tile may leave a sloped neighbour the
// engine refused to terraform in the same pass (height-continuity
// constraint). Caps at MAX_PASSES so a stuck pocket doesn't loop
// forever.
//
// Cost handling: GSTile.RaiseTile has EnforceCompanyModeValid(false)
// in script_tile.cpp:257, so deity scope is refused (the first V1.11
// attempt produced "raised 0 of Y" every pass — the bug). The
// terraform must run under a valid GSCompanyMode, which means it
// gets charged the engine's terraform cost. Workaround: snapshot the
// human company's bank balance before the pass, pre-credit a large
// buffer so the engine never hits insufficient-funds, then restore
// the snapshot after. Net wallet delta is zero.
//
// Gated by Config.dry_map_terraform (default true) AND requires
// human_company to be adopted (otherwise no valid CompanyMode is
// available). Persisted via map_dried so the pass runs once per
// match and survives save/load.
//
// Cost note: 256x256 map = 65k tiles. With max 8 passes worst-case
// that's 0.5M RaiseTile commands. In CompanyMode each command is
// charged but reimbursed via the snapshot; cost itself doesn't end
// up on the player's bill. Inner loop yields via GSController.Sleep
// when ops-budget runs low. Expect ~5-15s wall-clock at game start
// on a heavily-watered 256x256 map.
function MainGS::DryTheMap() {
    if (this.map_dried) return;
    if (!Config.dry_map_terraform) {
        this.map_dried = true;
        return;
    }
    if (this.human_company == -1) {
        // Not adopted yet — defer. RunPostGenSetup's caller retries
        // each Tick until cargo+company are ready, so deferring here
        // just delays one tick.
        GSLog.Info("[dry-map] Deferred — no human company adopted yet.");
        return;
    }

    local sx = GSMap.GetMapSizeX();
    local sy = GSMap.GetMapSizeY();
    // Slope mask = all four corners. Engine constants:
    //   SLOPE_W=1 SLOPE_S=2 SLOPE_E=4 SLOPE_N=8  →  all = 15.
    local SLOPE_ALL = 15;
    local MAX_PASSES = 8;

    // V1.11 (2026-06-14) — restrict the terraform area to the four
    // corner zones used by EnsureResourceCoverage so the rest of the
    // map keeps its vanilla coastline / shipping lanes. Per-corner
    // half-side = 2 * resource_radius matches the placement reach
    // (BuildIndustryNear's max_ring goes up to 2*radius via the
    // final-widen pass). Per-corner box is clipped to map bounds.
    // Overlap between adjacent corners (small maps) is fine — the
    // engine refuses to "raise" a tile that's already land, so a
    // duplicate pass is a cheap no-op.
    local half = 2 * Config.resource_radius;
    local boxes = [];
    foreach (anchor in this.CornerAnchors()) {
        local ax = GSMap.GetTileX(anchor);
        local ay = GSMap.GetTileY(anchor);
        local x0 = ax - half; if (x0 < 1)      x0 = 1;
        local x1 = ax + half; if (x1 > sx - 2) x1 = sx - 2;
        local y0 = ay - half; if (y0 < 1)      y0 = 1;
        local y1 = ay + half; if (y1 > sy - 2) y1 = sy - 2;
        boxes.append({ x0 = x0, y0 = y0, x1 = x1, y1 = y1 });
    }

    GSLog.Info("");
    GSLog.Info("[dry-map] Starting corner-zone terraform pass (no water).");
    GSLog.Info("          Map " + sx + " x " + sy +
               ", per-corner half-side " + half +
               " (2 * resource_radius), max " + MAX_PASSES +
               " iterative passes.");
    foreach (i, b in boxes) {
        GSLog.Info("[dry-map]   Box " + (i + 1) + "/4: (" +
                   b.x0 + "," + b.y0 + ") .. (" + b.x1 + "," + b.y1 +
                   ")  = " + ((b.x1 - b.x0 + 1) * (b.y1 - b.y0 + 1)) +
                   " tile(s).");
    }

    // Balance snapshot + huge pre-credit so the engine never refuses
    // on insufficient funds. £1bn is well above any plausible
    // map-wide terraform cost.
    local cid       = this.human_company;
    local bal_before = GSCompany.GetBankBalance(cid);
    local credit    = 1000000000;   // £1bn buffer
    GSCompany.ChangeBankBalance(cid, credit,
        GSCompany.EXPENSES_OTHER, GSMap.TILE_INVALID);
    GSLog.Info("[dry-map] Snapshot balance " + bal_before +
               "; pre-credited " + credit + " for terraform headroom.");

    // V1.11 — bypass the engine's per-company terraform rate limit
    // (construction.terraform_frame_burst defaults to 12 tiles, regen
    // 354/64k frames). DryTheMap needs to raise thousands of tiles in
    // one sweep, well past any sane burst budget — and is one-shot at
    // game start, so a momentary "GS terraform freely" mode is the
    // right answer. Snapshot the user-configured values, slam both to
    // the engine maximum for the duration of the pass, restore after.
    // The post-pass restore re-pins the Config-defined rate limit so
    // human terraform still respects whatever Stage 1.3's design
    // chose (12 tiles burst).
    local saved_burst = GSGameSettings.GetValue("construction.terraform_frame_burst");
    local saved_regen = GSGameSettings.GetValue("construction.terraform_per_64k_frames");
    local MAX_BURST   = 65535;
    local MAX_REGEN   = 65535;
    GSGameSettings.SetValue("construction.terraform_frame_burst",    MAX_BURST);
    GSGameSettings.SetValue("construction.terraform_per_64k_frames", MAX_REGEN);
    GSLog.Info("[dry-map] Bumped terraform_frame_burst " + saved_burst +
               " -> " + MAX_BURST + ", terraform_per_64k_frames " +
               saved_regen + " -> " + MAX_REGEN +
               " for the duration of this pass.");

    local total_raised = 0;
    local total_refused = 0;
    local pass_num = 0;
    {
        // Terraform must run under a valid CompanyMode. Block-scope
        // the GSCompanyMode handle so it drops at end of pass and the
        // post-pass balance-restore runs in deity scope.
        local cm = GSCompanyMode(cid);
        while (pass_num < MAX_PASSES) {
            pass_num++;
            local raised_this_pass  = 0;
            local refused_this_pass = 0;
            local still_water       = 0;
            foreach (b in boxes) {
                for (local x = b.x0; x <= b.x1; x++) {
                    for (local y = b.y0; y <= b.y1; y++) {
                        if (GSController.GetOpsTillSuspend() < 2000) {
                            GSController.Sleep(1);
                        }
                        local t = GSMap.GetTileIndex(x, y);
                        if (!GSMap.IsValidTile(t)) continue;
                        if (!GSTile.IsWaterTile(t)) continue;
                        still_water++;
                        if (GSTile.RaiseTile(t, SLOPE_ALL)) {
                            raised_this_pass++;
                        } else {
                            refused_this_pass++;
                        }
                    }
                }
            }
            GSLog.Info("[dry-map] Pass " + pass_num + " — raised " +
                       raised_this_pass + ", engine-refused " +
                       refused_this_pass + ", remaining water " +
                       still_water + " (across 4 corner boxes).");
            total_raised  += raised_this_pass;
            total_refused += refused_this_pass;
            if (raised_this_pass == 0) break;   // convergence
        }
    }   // CompanyMode falls out of scope

    // Restore the per-company terraform rate limit to whatever the
    // user-configured Stage-1.3 values were.
    GSGameSettings.SetValue("construction.terraform_frame_burst",    saved_burst);
    GSGameSettings.SetValue("construction.terraform_per_64k_frames", saved_regen);
    GSLog.Info("[dry-map] Restored terraform_frame_burst -> " + saved_burst +
               ", terraform_per_64k_frames -> " + saved_regen + ".");

    // Restore the pre-pass balance by zeroing out delta. Net wallet
    // impact is zero regardless of how much terraform cost.
    local bal_after = GSCompany.GetBankBalance(cid);
    local restore_delta = bal_before - bal_after;
    GSCompany.ChangeBankBalance(cid, restore_delta,
        GSCompany.EXPENSES_OTHER, GSMap.TILE_INVALID);
    GSLog.Info("[dry-map] Restored balance to snapshot (delta " +
               restore_delta + "). Final balance " +
               GSCompany.GetBankBalance(cid) + ".");

    GSLog.Info("[dry-map] Complete. Total tiles raised: " + total_raised +
               " (engine refused " + total_refused + ") over " +
               pass_num + " pass(es).");
    GSLog.Info("");
    this.map_dried = true;
}


// Integer square root (deterministic; avoids float sqrt and any
// Squirrel math-lib sandbox concerns). Returns floor(sqrt(n)) for
// n >= 0, 0 otherwise.
function _isqrt(n) {
    if (n <= 0) return 0;
    local x = n;
    local y = (x + 1) / 2;
    while (y < x) {
        x = y;
        y = (x + n / x) / 2;
    }
    return x;
}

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
        local s      = GSIndustry.GetStockpiledCargo(industry_id, this.defense_cargo);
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

// The tile to attach the Outpost's label sign to. V1.11
// (2026-06-14): shifted one tile NW (x-1, y-1) from the anchor so
// the sign floats clear of the tower silhouette in BOTH axes.
// Both-or-nothing: if the anchor is on either top map edge
// (x <= 1 or y <= 1 — i.e. shifting NW would land on the engine
// void rim) the sign stays at the unshifted anchor. Independent
// per-axis fallback was considered but produces a sign that "snaps
// flat" against the rim on one side of the north corner — the
// user-requested rule is to keep the original placement whole when
// near the top.
//
// Pre-V1.11 behaviour (anchor unshifted) is preserved exactly on
// the top edge case, so V1.10 saves load without sign drift there.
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

// Assign labels to new Outposts, place/update label signs, and
// clean up vanished Outposts.
function MainGS::SyncLabels(outposts) {
    local labeled_new   = 0;
    local signs_placed  = 0;
    local signs_updated = 0;
    local signs_removed = 0;

    foreach (op in outposts.list) {
        local owner = this.OutpostOwner(op.id);

        // Mint the per-Outpost integer N on first sight. The number
        // is stable for the life of the Outpost; only the colour part
        // is live.
        if (!(op.id in this.outpost_label_number)) {
            this.outpost_label_number[op.id] <- this.NextLabelNumber(owner);
            labeled_new++;
            // First time the GS has seen this Outpost this session —
            // covers save-loaded Outposts whose open-event we missed.
            // Called here (before the GSCompanyMode block below) so it
            // runs in deity scope as SetControlFlags requires.
            this.EnsureNoClosure(op.id);
        }

        // Re-derive the displayed label "Colour-N" from the OWNER's
        // CURRENT primary livery colour every pass, so changing your
        // company colour live-updates every Outpost label.
        // GSCompany.GetPrimaryLiveryColour reads the company set by
        // GSCompanyMode, not an explicit ID — so wrap the query.
        local colour_id;
        {
            local cm = GSCompanyMode(owner);
            colour_id = GSCompany.GetPrimaryLiveryColour(
                            GSCompany.LS_DEFAULT);
        }
        local fresh_label = this.ColourName(colour_id) + "-" +
                            this.outpost_label_number[op.id];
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

// Stage 1.8 — Resolve the configured Auz Fences object type. Returns
// the in-game GSObjectType id on success, -1 if the source NewGRF
// isn't loaded or the local object id isn't valid in this game.
// Re-called each tick from Tick() until it succeeds; once it succeeds
// the result is cached on `boundary_fence_type` and the GS switches
// the perimeter placer to the object path.
function MainGS::FindBoundaryFenceType() {
    // V1.11 (2026-06-14): V1.10 used GSObjectType.ResolveNewGRFID, which
    // applies a byteswap on the grfid before lookup
    // (src/script/api/script_objecttype.cpp:55 — `grfid =
    // std::byteswap(GB(grfid, 0, 32))`). For our grfid "JP\01\01" =
    // 0x4A500101 the lookup actually probes 0x0101504A, which silently
    // missed in real-world OpenTTD builds and left
    // boundary_fence_type = -1 forever — perimeter markers stayed as
    // GSSign rather than the in-grf `border_flag` object. The user
    // playtest at 2026-06-14 hit this on V1.10 and again on the V1.11
    // surgical patch before this change. Mirror FindHQConstructionType
    // and resolve by GSObjectType.GetName == "Border Flag" instead;
    // matches what nmlc emits for our `border_flag` item's `name:
    // string(STR_OBJ_BORDER_FLAG)` (see mod/newgrf/lang/english.lng).
    local types = GSObjectTypeList();
    foreach (type_id, _ in types) {
        local name = GSObjectType.GetName(type_id);
        if (name == "Border Flag") {
            GSLog.Info("[boundary] Resolved boundary fence object type id " +
                       type_id + " (name match: 'Border Flag').");
            return type_id;
        }
    }
    // Fallback: original ResolveNewGRFID path. Kept so a future engine
    // that fixes the byteswap convention (or a future config that
    // pre-byteswaps the grfid) still resolves cleanly.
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
    if (this.boundary_use_objects) return marker > 0;
    return GSSign.IsValidSign(marker);
}

// Remove a perimeter marker. In object mode we demolish the tile
// unconditionally (the engine no-ops if the object is already
// cleared). In legacy mode we remove the sign id. Both paths assume
// the caller has already entered the appropriate GSCompanyMode for
// ownership.
function MainGS::RemoveBoundaryMarker(tile, marker) {
    if (this.boundary_use_objects) {
        GSTile.DemolishTile(tile);
    } else {
        if (GSSign.IsValidSign(marker)) GSSign.RemoveSign(marker);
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
    local cm = GSCompanyMode(this.human_company);
    foreach (t in to_finish) {
        if (t in this.boundary_signs) {
            local m = this.boundary_signs[t];
            this.RemoveBoundaryMarker(t, m);
            delete this.boundary_signs[t];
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

    // V1.11 — monthly HQ-placement reminder. Fires unconditionally on
    // every month-end until hq_reward_paid[human_company] is true.
    // Runs BEFORE every other gate (founding_date / outpost_type /
    // grace) so a player who hasn't placed HQ keeps getting nudged
    // even before the NewGRF cargo resolution completes and even
    // during the 9-month grace window.
    if (this.human_company != -1) {
        this.RemindHQPlacementMonthly(this.human_company);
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

    // Stage 1.9 / backlog #79 — re-pin every raw producer back to the
    // configured level before any Outpost work, so the supply numbers
    // logged this month reflect the post-pin reality.
    this.PinRawProduction();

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
    this.claim_matrix = claim;   // for the HQ-relocation territory rule
    local boundary = this.ComputeBoundaryTiles(claim);
    this.ApplyBoundary(boundary, this.human_company);

    // Stage 1.6 Phase 6 — HQ-in-enemy-territory loss check. Runs here,
    // AFTER the territory recompute, so it reads fresh borders. Stub at
    // 1.6 (no enemy); see CheckHQEnemyTerritoryLoss.
    this.CheckHQEnemyTerritoryLoss(claim);

    // (The Stage 1.10 MonthlyHQSupplyTick was removed along with the
    // HQ-MATE-supply mechanism on 2026-06-01.)

    if (in_grace) {
        // V1.11 — keep the Goals window % in sync each month even
        // while enforcement is off, so the player watches their claim
        // grow during grace instead of seeing a frozen 0%. Skip the
        // win check itself (no enforcement until grace expires).
        local tgt_pct_grace  = (Config.victory_tile_ratio * 100.0).tointeger();
        local buildable_grace = (GSMap.GetMapSizeX() - 2) * (GSMap.GetMapSizeY() - 2);
        local pct_grace       = (buildable_grace > 0)
            ? ((claim.len().tofloat() / buildable_grace.tofloat()) * 100.0).tointeger()
            : 0;
        this.UpdateTerritoryGoal(
            [ { company = this.human_company, pct = pct_grace } ],
            tgt_pct_grace);

        GSLog.Info("");
        GSLog.Info("[done] In grace. No demolition this month.");
        GSLog.Info("       prev_marked_for_demolition is unchanged.");
        GSLog.Info("       Goals window refreshed (" + pct_grace + "% / " +
                   tgt_pct_grace + "%).");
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

// Show each company's territory coverage in the Goals window, refreshed
// each monthly victory check. `shares` is an array of
// { company, pct } rows; the goal for each company is created once
// (keyed in this.territory_goals) then its text is updated in place.
// Written as a loop so it generalises to Stage 2's N-company game; at
// 1.7 the array carries a single (human) row.
function MainGS::UpdateTerritoryGoal(shares, tgt_pct) {
    if (this.territory_goals == null) this.territory_goals = {};

    // Per-company goals — visible to the owning company only. Text
    // shows just that company's current share, with the company-name
    // portion rendered in that company's livery colour (V1.11):
    // {SCC_colour}<Colour> territory{SCC_BLACK}: N%
    // _ColourSCC + CompanyColourId is the same pair used by the
    // HQ-relocation sign text, so colour resolution stays consistent.
    foreach (row in shares) {
        local company = (row.company == -1)
            ? GSCompany.COMPANY_INVALID : row.company;
        local scc = (row.company == -1)
            ? "" : _ColourSCC(this.CompanyColourId(row.company));
        local name_part = (row.company == this.human_company || row.company == -1)
            ? "Your territory"
            : (this.ColourName(this.CompanyColour(row.company)) + " territory");
        local txt = scc + name_part + SCC_BLACK + ": " + row.pct + "%";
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
    // Leader's company name segment is rendered in their livery colour.
    local leader_pct = 0;
    local leader_cid = -1;
    foreach (row in shares) {
        if (row.pct >= leader_pct) {
            leader_pct = row.pct;
            leader_cid = row.company;
        }
    }
    local leader_segment = "";
    if (leader_cid != -1) {
        local lscc = _ColourSCC(this.CompanyColourId(leader_cid));
        local lname = (leader_cid == this.human_company)
            ? "You" : this.ColourName(this.CompanyColour(leader_cid));
        leader_segment = lscc + lname + SCC_BLACK + " (" + leader_pct + "%)";
    } else {
        leader_segment = "" + leader_pct + "%";
    }
    local global_txt = "Sudden-death victory at " + tgt_pct +
        "% map coverage. Current leader: " + leader_segment + ".";
    if (this.global_goal == -1 || !GSGoal.IsValidGoal(this.global_goal)) {
        local ggid = GSGoal.New(GSCompany.COMPANY_INVALID, global_txt,
                                GSGoal.GT_NONE, 0);
        this.global_goal = (ggid == null) ? -1 : ggid;
    } else {
        GSGoal.SetText(this.global_goal, global_txt);
    }
}

// V1.11 (2026-06-14) — seed the territory-goal entry once during the
// first Tick that has cargo + outpost-type resolved AND a human
// company. Previously the goal only appeared after the first post-
// grace ProcessMonthEnd (i.e. ~9 months in), because UpdateTerritory-
// Goal was called from CheckVictory which lives below the in_grace
// short-circuit. Now the player sees "Your territory: 0%" from day 1.
// Idempotent via territory_goal_seeded.
function MainGS::SeedTerritoryGoalOnce() {
    if (this.territory_goal_seeded) return;
    if (this.human_company == -1) return;
    if (this.outpost_type == -1) return;
    local tgt_pct = (Config.victory_tile_ratio * 100.0).tointeger();
    local shares = [ { company = this.human_company, pct = 0 } ];
    this.UpdateTerritoryGoal(shares, tgt_pct);
    this.territory_goal_seeded = true;
    GSLog.Info("[victory] Territory goal seeded for company " +
               this.human_company + " at 0% (day-1 visibility).");
}

// Resolve a company's primary livery colour id (deity scope wrapper).
function MainGS::CompanyColour(company_id) {
    local cm = GSCompanyMode(company_id);
    return GSCompany.GetPrimaryLiveryColour(GSCompany.LS_DEFAULT);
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

    // Per-company territory shares. At 1.7 there is a single claim
    // matrix (the human company's), so one row. Stage 2 will pass one
    // claim matrix per company and append a row each.
    local shares = [
        { company = this.human_company, pct = pct },
    ];
    this.UpdateTerritoryGoal(shares, tgt_pct);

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
    // Stage 1.10 — orchestrator fires a victory pop-up for the
    // winner AND loss popups for any other live companies (Stage 2.x
    // multi-company path; Stage 1 single-player has no opponents so
    // only the winner sees a popup).
    this.AnnounceTileRatioVictory(this.human_company, pct);
}

function MainGS::BuildClaimMatrix(outposts) {
    local claim = {};
    local map_x = GSMap.GetMapSizeX();
    local map_y = GSMap.GetMapSizeY();
    local contributing_count = 0;
    local raw_total = 0;   // total tile claims before overlap dedup

    // Stage 1.2 Phase 3: each Outpost contributes a square of its OWN
    // radius (continuous, derived from stockpile + P × cap in
    // GatherOutposts). Outposts with radius 0 contribute nothing.
    foreach (op in outposts.list) {
        if (op.radius <= 0) continue;
        contributing_count++;
        local r = op.radius;
        // Prefer claim_centre (centred on the tower, #67) when present;
        // fall back to centre for callers / unit-tests that hand in a
        // synthetic dict with only the legacy field (e.g. s1.0).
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
                raw_total++;
                claim[t] <- true;
            }
        }
    }
    local overlap = raw_total - claim.len();
    GSLog.Info("[territory] Building claim matrix from contributing Outposts:");
    GSLog.Info("  - Outposts with radius > 0: " + contributing_count);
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
    GSLog.Info("                  neutral territory with company infrastructure");
    GSLog.Info("                  (human OR AI competitor) or Outpost industry");
    GSLog.Info("                  buildings...");

    // V1.11 (2026-06-14): two-pass to fix AI-exemption bug.
    //   Pass A — MARK (deity scope): iterate every tile, mark anything
    //            owned by ANY valid company (not just human_company)
    //            or any non-owned Outpost building.
    //   Pass B — DEMOLISH (per-owner CompanyMode): for each tile that
    //            was also marked last month, switch to its owner's
    //            CompanyMode and DemolishTile.
    // V1.10 ran a single pass under human_company CompanyMode, which
    // (1) only checked GetOwner == human_company so AI tiles weren't
    // marked, and (2) couldn't demolish AI-owned tiles even if marked
    // because cross-company DemolishTile is refused. The user-reported
    // "AI infra outside its own territory never decays" symptom was
    // exactly this exemption.
    //
    // Note: Stage 1 has no AI Outposts, so every AI tile is by
    // definition "in neutral territory" from the GS's perspective.
    // After the grace window, AI roads / depots / signals / stations
    // / industries-built-by-AI all get the same demolition treatment
    // as human infra outside the player's claim.

    // tile -> owner_company_id (for Pass B). Outpost industry tiles
    // get owner = -1 (deity demolish suffices for industry tiles).
    local marked_owner_of = {};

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

            local owner = GSTile.GetOwner(t);
            local is_company_owned =
                (owner != GSCompany.COMPANY_INVALID &&
                 GSCompany.ResolveCompanyID(owner) != GSCompany.COMPANY_INVALID);

            local is_outpost = false;
            if (!is_company_owned) {
                local ind_id = GSIndustry.GetIndustryID(t);
                if (GSIndustry.IsValidIndustry(ind_id) &&
                    GSIndustry.GetIndustryType(ind_id) == this.outpost_type) {
                    is_outpost = true;
                }
            }
            if (!is_company_owned && !is_outpost) { skipped_other++; continue; }

            current_marked_for_demolition[t] <- true;
            marked_owner_of[t] <- is_company_owned ? owner : -1;
            if (is_company_owned) marked_owner++;
            if (is_outpost)       marked_outpost++;
        }
    }

    // Pass B — demolish anything marked TWO months running. Switch
    // CompanyMode per-tile because DemolishTile is owner-scoped: an
    // AI's road won't budge for a CompanyMode pointing at the human.
    // Outpost industry tiles (owner = -1) demolish under deity (no
    // CompanyMode wrapper) — ClearTile_Industry accepts that path.
    if (this.has_prev_marked_for_demolition) {
        foreach (t, _ in current_marked_for_demolition) {
            if (!(t in this.prev_marked_for_demolition)) continue;
            local o = marked_owner_of[t];
            local ok = false;
            if (o == -1) {
                ok = GSTile.DemolishTile(t);
                if (ok) demolished_outpost++;
            } else {
                local cm = GSCompanyMode(o);
                ok = GSTile.DemolishTile(t);
                if (ok) demolished_player++;
            }
            if (!ok) demolish_failed++;
        }
    }

    GSLog.Info("  Scan results:");
    GSLog.Info("    - Tiles inspected:                    " + checked);
    GSLog.Info("    - Inside claimed territory (skipped): " + skipped_claimed);
    GSLog.Info("    - Neutral but irrelevant (skipped):   " + skipped_other);
    GSLog.Info("      (terrain, towns, non-Outpost industries, water, etc.)");
    GSLog.Info("    - Company-owned in neutral (marked):   " + marked_owner);
    GSLog.Info("      (includes human AND every AI competitor)");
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
        GSLog.Info("  - Demolished (company infrastructure): " + demolished_player);
        GSLog.Info("  - Demolished (Outpost buildings):      " + demolished_outpost);
        if (demolish_failed > 0) {
            GSLog.Info("  - Demolition failed (game refused):    " + demolish_failed);
        }
        GSLog.Info("  Demolitions ran per-owner — each tile demolished under its");
        GSLog.Info("  own owner's CompanyMode (human + every AI competitor).");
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
        terraform_configured           = this.terraform_configured,
        postgen_done                   = this.postgen_done,
        map_dried                      = this.map_dried,
        territory_goal                 = this.territory_goal,
        prev_marked_for_demolition     = {},
        outpost_signs                  = {},
        outpost_labels                 = {},
        outpost_label_number           = {},
        outpost_label_signs            = {},
        company_label_counter          = {},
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
        hq_corner_warning_sent           = {},
        pre_hq_industry_warning_sent     = {},
        pre_hq_raw_warning_sent          = {},
        news_suppression_configured      = this.news_suppression_configured,
        global_goal                      = this.global_goal,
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
    if (this.outpost_label_number != null) {
        foreach (id, n in this.outpost_label_number) {
            out.outpost_label_number[id.tostring()] <- n;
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
    this.map_dried                      = false;
    this.territory_goal                 = -1;
    this.prev_marked_for_demolition     = {};
    this.outpost_signs                  = {};
    this.outpost_labels                 = {};
    this.outpost_label_number           = {};
    this.outpost_label_signs            = {};
    this.company_label_counter          = {};
    this.outpost_warned                 = {};
    this.boundary_signs                 = {};
    this.pending_removal                = {};
    this.last_known_company_colour      = {};
    this.outpost_offense_component      = {};
    this.outpost_troops_last_month      = {};
    this.last_decay_day                 = -1;
    this.hqcs_object_type               = -1;   // re-resolved lazily from the GRF
    this.hq_current_tile                = {};
    this.hq_relocation                  = {};
    this.claim_matrix                   = {};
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
    this.hq_corner_warning_sent         = {};
    this.pre_hq_industry_warning_sent   = {};
    this.pre_hq_raw_warning_sent        = {};
    this.news_suppression_configured    = false;
    this.global_goal                    = -1;
    this.territory_goal_seeded          = false;   // V1.11 — re-seed day-1 goal on next Tick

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
    if ("map_dried"    in data) this.map_dried    = data.map_dried;
    if ("territory_goal" in data) this.territory_goal = data.territory_goal;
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
