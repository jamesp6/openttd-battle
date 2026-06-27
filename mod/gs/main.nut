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
// Codepoints U+E042..U+E052 (SCC_BLUE..SCC_DKBLUE then SCC_BLACK in
// `src/table/control_codes.h`), UTF-8-encoded. Each is three bytes.
// Stage 2.2B (2026-06-16 playtest fix): SCC_BLACK was previously
// set to "\xEE\x81\x81" = U+E041, which is actually SCC_SWITCH_CASE
// in OpenTTD's control_codes.h — that code consumes following bytes
// as case operands and corrupted everything after the colour-reset
// in goal text + sign labels. SCC_BLACK is U+E052, UTF-8 "\xEE\x81\x92".
// V1.12 had the same wrong value; this is a fork-local correction.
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
SCC_BLACK    <- "\xEE\x81\x92";   // U+E052 — true SCC_BLACK (V2.2B fix)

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

    // Stage 2.2B (backlog #121, 2026-06-16) — one-shot guard for
    // DryTheMap (Config.dry_map_terraform). Persisted via Save/Load
    // so old saves predating this field re-terraform on first
    // reload (Load default false).
    map_dried        = false;

    // Per-company facility counts ("<company>:M" / ":B") — the first
    // Munitions Works / Barracks a company funds is free; the rest cost £500k.
    facility_count   = null;

    // Stage 1.5: GSGoal id showing % territory owned (-1 = not created).
    // [LEGACY] Single-company goal id; retained for save back-compat.
    // Stage 1.7 (#75) replaces it with the per-company table below.
    territory_goal   = -1;

    // Stage 2.2B (backlog #114/#115, 2026-06-15) — one-shot flag for
    // SeedTerritoryGoalOnce. Flips true once the day-1 placeholder
    // entry has been emitted; UpdateTerritoryGoal is idempotent so a
    // post-grace re-call only updates text in place. Persisted (Save
    // / Load) so a reload mid-game does not re-seed.
    territory_goal_seeded          = false;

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

    // Stage 2.0 — pulse system state.
    //   outpost_mate_in   : industry_id -> MATE units delivered to this
    //     Outpost during the most-recently-polled month. Polled once
    //     per ProcessMonthEnd via GSCargoMonitor.GetIndustryDelivery-
    //     Amount(owner, MATE, iid, true) — same windowing pattern as
    //     the existing Troops poll. Pre-pulse: this is the T_alloc the
    //     pulse formula reads. Reset implicitly each month by the
    //     keep_monitoring=true reset on the call.
    //   outpost_owner     : industry_id -> company_id. Stage 1 falls
    //     back to this.human_company when an entry is missing.
    //     Multi-company tests set this directly after building an
    //     Outpost under GSCompanyMode(c). Stage 2.4+ will derive this
    //     from the territory matrix at the Outpost's claim_centre tile
    //     (per the user's design call: "owner = tile owner under the
    //     Outpost"). The fallback keeps every Stage 1 test green.
    //   ownership_matrix  : tile_index -> company_id. Built in Phase 5;
    //     read by OutpostOwner when populated. Persisted across
    //     monthly ticks (this is the M2 sticky record), rebuilt at
    //     post-load tick.
    outpost_mate_in                = null;
    outpost_owner                  = null;
    ownership_matrix               = null;

    // Stage 2.0 — per-Outpost damage book for the industry-window
    // readout. dealt_lm = total pulse damage this Outpost SENT in
    // the most recently completed monthly tick; received_lm = total
    // pulse damage TAKEN in that same tick. Cleared (set to 0) for
    // every Outpost at the start of each pulse pipeline, then summed
    // as pulses fire. Written into the industry window via
    // GSIndustry.SetText each month so the player sees combat
    // activity per defender / attacker.
    outpost_dmg_dealt_lm           = null;
    outpost_dmg_received_lm        = null;

    // Stage 2.0 — manual combat test "training dummy" state.
    //   training_dummy_iid       : industry id of the auto-spawned enemy
    //                              Outpost when Config.training_dummy_
    //                              enabled is true. -1 until spawned (or
    //                              if disabled).
    //   training_dummy_company   : company id of the Warworks Dummy AI
    //                              once detected by RegisterCompany via
    //                              name match. -1 until detected. Owns
    //                              the rail rig + train; also the
    //                              Outpost's logical owner (via
    //                              outpost_owner override).
    //   training_dummy_rig_built : true once BuildTrainingDummyRig has
    //                              completed for the dummy company.
    //                              Stops re-runs.
    training_dummy_iid             = -1;
    training_dummy_company         = -1;
    training_dummy_rig_built       = false;

    // autopilot_human + BuildAutopilotHumanRig removed 2026-06-13.
    // Player now gets Config.starting_cash and builds their own rig.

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
    // Stage 2.0 — per-tile owner of each boundary marker so the
    // monthly placement runs SetProductionLevel etc. under the
    // correct company colour. boundary_signs maps tile -> sign_id;
    // boundary_signs_owner maps tile -> company_id (the company
    // whose CompanyMode the marker was placed in). Cleared on Load.
    boundary_signs_owner           = null;
    pending_removal                = null;
    last_known_company_colour      = null;
    last_decay_day                 = -1;

    // Stage 2.3a — last foreign-infrastructure sweep telemetry.
    // Filled by ProcessForeignInfraSweep; consumed only by scripted
    // tests (production never reads these). Not persisted on Save —
    // each monthly sweep overwrites them.
    last_sweep_stats               = null;
    last_sweep_order               = null;

    // Stage 1.1 label tracking. 2026-06-13 redesign:
    //   outpost_labels       : industry_id -> "Red-3" string
    //   outpost_label_signs  : industry_id -> sign_id of the label
    //                          sign. Sign is hoisted ONE tile north
    //                          of the NW anchor by OutpostLabelTile,
    //                          unless the anchor is already on the
    //                          top map edge (y <= 1).
    //   outpost_label_number : industry_id -> integer N. Minted ONCE
    //                          on first sight from the GLOBAL counter
    //                          below. Never re-minted, even on
    //                          ownership transfer — the number is the
    //                          outpost's permanent identity, only the
    //                          colour part of the label changes hands.
    //   outpost_label_owner  : industry_id -> company_id of CURRENT
    //                          owner. Refreshed every SyncLabels pass
    //                          so the colour-restamp + cleanup code
    //                          uses the right CompanyMode. Does NOT
    //                          gate re-mint (kept for back-compat with
    //                          the brief 14:30-build attempt that did).
    //   global_label_counter : single int. Increments on every new
    //                          Outpost. Industries are not destroyed
    //                          by the engine, so this only ever moves
    //                          up. Replaces the per-company dict
    //                          (company_label_counter) — collisions
    //                          impossible by construction.
    outpost_labels                 = null;
    outpost_label_signs            = null;
    outpost_label_number           = null;
    outpost_label_owner            = null;
    global_label_counter           = null;

    // Stage 2.2 Phase 3 — per-Outpost audit row. Recorded on first
    // sight (industry-open event OR first SyncLabels pass for save-
    // loaded Outposts the GS missed the event for) and updated each
    // month when ProcessMonthEnd detects an X → Y ownership flip.
    //   outpost_audit[iid] = {
    //       founder           : company_id at first sight; immutable.
    //       last_capture_tick : GSDate day-of-game at the last
    //                           non-neutral X → Y transition; -1 until
    //                           the first capture.
    //       capture_count     : integer number of non-neutral X → Y
    //                           transitions seen; 0 until first capture.
    //   }
    // Founder is the source of truth for the displayed "<Colour>-<N>"
    // label (Phase 4 — bare-founder Option A: label colour reflects
    // founder's livery, never the current owner). Used by S2-7 fine
    // attribution too (Phase 5 charges the founder).
    outpost_audit                  = null;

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
    // Stage 2.4 — resolved GSObjectType id for the on-water perimeter
    // flag (border_flag_water). -1 until the GRF resolves; water
    // frontier corners get no marker while unresolved.
    water_flag_type                = -1;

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
    // Stage 2.2B (2026-06-16) — split into:
    //   global_goal       : header row "Sudden-death victory at N%..."
    //   global_standings  : cid -> goal_id; one row per company so
    //                       each gets its own coloured line (engine
    //                       renders one DrawString per goal → vertical
    //                       list of correctly-coloured names without
    //                       fragile \n embedding).
    global_goal                    = -1;
    global_standings               = null;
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
    // V1.13 §4 port (Stage 2.2B, 2026-06-18) — total free-quota
    // refunds CREDITED per company. ReconcileOutpostRefunds keeps
    // it in step with outpost_count so a burst of Fund clicks
    // doesn't skip a refund. Persisted; Load() back-fills
    // pre-v14 saves to min(outpost_count[c], free_quota) so the
    // reconciler doesn't double-pay.
    outpost_refunded               = null;

    /* `compound_fence_type` (Stage 1.8 compound-ring fence) was
     * removed 2026-05-30 along with PlaceCompoundFence — see the
     * commented-out hook in HandleIndustryOpen. Kept as a comment
     * so anyone reading save/load code knows the field never
     * existed in shipped savegames. */
    // claim_matrix was removed 2026-06-13. Every caller now reads the
    // M2 ownership_matrix (persisted, sticky-while-active). One master
    // record, one source of truth (concept §S2-2 + backlog #100).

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

// --- module wiring (Stage 2.0B) ------------------------------------
//
// `class MainGS` is declared above. The per-domain modules below
// attach methods via `function MainGS::Foo()`, which requires the
// class to already exist — hence these require() lines come AFTER
// the class block and BEFORE MainGS::Start() / MainGS::Tick().
//
// See design/stage2.0b_tasks.md for the module layout and
// design/stage2.0b_notes.md for the always-require decision on
// testharness.nut.
require("util.nut");
require("events.nut");
require("victory.nut");
require("hq.nut");
require("industries.nut");
require("territory.nut");
require("setup.nut");
require("testharness.nut");
require("combat.nut");
require("sweep.nut");
require("sweep_trains.nut");
require("sweep_ships.nut");
require("sweep_planes.nut");
require("sweep_rv.nut");
require("lifecycle.nut");


// --- entry point ----------------------------------------------------

function MainGS::Start() {
    GSLog.Info("============================================================");
    GSLog.Info("  Warworks Game Script — Stage 2.4 (WIP)");
    GSLog.Info("  Started at " + _FormatDate(GSDate.GetCurrentDate()));
    GSLog.Info("  Config: grace=" + Config.grace_months +
               " months, radius=" + Config.territory_radius +
               ", victory ratio=" + Config.victory_tile_ratio);
    // Build stamp — AUTO-MAINTAINED. The sync script rewrites the whole
    GSLog.Info("  BUILD #33  2026-06-27");  // @BUILD-STAMP
    // each time mod content changes, so the running GS always announces
    // exactly which build it is. If this shows "#0 unstamped", the GS was
    // built without going through ~/scripts/sync-openttd-battle.
    GSLog.Info("  BUILD #33  2026-06-27");  // @BUILD-STAMP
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
    if (this.outpost_label_owner        == null) this.outpost_label_owner        = {};
    if (this.global_label_counter       == null) this.global_label_counter       = 1;
    if (this.outpost_warned             == null) this.outpost_warned             = {};
    if (this.boundary_signs             == null) this.boundary_signs             = {};
    if (this.boundary_signs_owner       == null) this.boundary_signs_owner       = {};
    if (this.pending_removal            == null) this.pending_removal            = {};
    if (this.last_known_company_colour  == null) this.last_known_company_colour  = {};
    if (this.prev_marked_for_demolition == null) this.prev_marked_for_demolition = {};
    if (this.facility_count             == null) this.facility_count             = {};
    if (this.outpost_offense_component  == null) this.outpost_offense_component  = {};
    if (this.outpost_troops_last_month  == null) this.outpost_troops_last_month  = {};
    // Stage 2.0 — pulse + ownership.
    if (this.outpost_mate_in            == null) this.outpost_mate_in            = {};
    if (this.outpost_owner              == null) this.outpost_owner              = {};
    if (this.ownership_matrix           == null) this.ownership_matrix           = {};
    if (this.outpost_dmg_dealt_lm       == null) this.outpost_dmg_dealt_lm       = {};
    if (this.outpost_dmg_received_lm    == null) this.outpost_dmg_received_lm    = {};
    // Stage 2.0 manual-test dummy: -1 sentinel = not yet spawned /
    // not yet detected. All three are idempotent on this slot.
    if (this.training_dummy_iid       == null) this.training_dummy_iid       = -1;
    if (this.training_dummy_company   == null) this.training_dummy_company   = -1;
    if (this.training_dummy_rig_built == null) this.training_dummy_rig_built = false;
    if (this.hq_current_tile            == null) this.hq_current_tile            = {};
    if (this.hq_relocation              == null) this.hq_relocation              = {};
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
    if (this.outpost_refunded             == null) this.outpost_refunded             = {};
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
    // EnableFoundTown removed 2026-06-14 — corner-town founding dropped.

    // Phase 3 — apply the engine terraform rate-limit once at match
    // start (idempotent; guarded by terraform_configured).
    this.ConfigureTerraformBudget();

    while (true) {
        // 2026-06-14: catch Squirrel exceptions in Tick so a single
        // missing API symbol or bad cargo lookup doesn't take the
        // whole GS down. The 1.10 lang-file packaging slip surfaced
        // this — GSText.STR_WARWORKS_BRIEFING threw on tick 1 and
        // every Stage-1 feature (HQ bonus, Outpost cost, territory
        // borders, sign labels) silently went dark.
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

    // Stage 2.2B (backlog #121) — one-shot corner-zone terraform
    // pass. Idempotent via map_dried; defers until human_company
    // adopted. Runs BEFORE RunPostGenSetup so EnsureResourceCoverage
    // sees dry land in the corner zones.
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
    // Stage 2.4 — resolve the on-water perimeter flag object.
    if (this.water_flag_type == -1) {
        this.water_flag_type = this.FindWaterFlagType();
        if (this.water_flag_type != -1) {
            GSLog.Info("[boundary] Water border flag resolved — water " +
                       "frontier corners get a company-coloured flag.");
        }
    }

    // Stage 2.2B (backlog #114) — day-1 Goals window visibility.
    // Idempotent; flips territory_goal_seeded on first successful run.
    this.SeedTerritoryGoalOnce();

    this.MaybeProcessMonth();
    this.MaybeProcessWeek();
    this.PollHQRelocation();   // Stage 1.6 — daily HQ relocation poll
    this.PollWelcomeBriefing();// Stage 1.10 — first-time briefing trigger
    this.MaybeBuildTrainingDummy(); // Stage 2.0 — manual-test dummy spawn
    // V1.13 §4 port (Stage 2.2B) — daily reconciler safety net for
    // free-quota refunds. Idempotent; converges even if every
    // ET_INDUSTRY_OPEN got dropped. Cheap (one GSIndustryList scan).
    this.ReconcileOutpostRefunds();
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
