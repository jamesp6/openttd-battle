/*
 * util.nut — Stage 2.0B per-domain module.
 *
 * Leaf helpers — cargo lookup, distance / corner math, colour name, company-colour helpers, working-rail-type resolver.
 *
 * Pure refactor: every method below was lifted verbatim from
 * mod/gs/main.nut. See design/stage2.0b_tasks.md.
 */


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

// Helper — pick the first railtype the engine accepts as current.
// Equivalent to the _working_railtype() helper used in the s1.7
// test, lifted here as a method so the rig builder + future stage
// code can share.
function MainGS::_WorkingRailType() {
    for (local c = 0; c < 64; c++) {
        GSRail.SetCurrentRailType(c);
        if (GSRail.GetCurrentRailType() == c) return c;
    }
    return 0xFF;
}

// --- labels (monthly) ----------------------------------------------
//
// Each Outpost gets a per-company auto-assigned label of the form
// "<Colour>-<N>" — "Red-1", "Red-2", ... — placed as a single sign
// on the centre tile of the 3×3 compound. Numbering never reuses
// once an Outpost has transferred away from a company, so the player
// sees a stable identity across the life of the game. (Industries
// themselves cannot be destroyed by the engine — only ownership
// changes hands.)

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

// Returns the next GLOBAL outpost index N, then advances the
// counter. 2026-06-13: numbering is now global (one pool shared by
// all companies) and never re-minted on ownership transfer. An
// outpost born "Red-3" stays N=3 forever; if it changes hands to
// Green it renders as "Green-3", and Green's other outposts keep
// their own globally-unique numbers. Collisions impossible by
// construction.
function MainGS::NextLabelNumber() {
    if (this.global_label_counter == null) this.global_label_counter = 1;
    local n = this.global_label_counter;
    this.global_label_counter = n + 1;
    return n;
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

// Resolve a company's primary livery colour id (deity scope wrapper).
function MainGS::CompanyColour(company_id) {
    local cm = GSCompanyMode(company_id);
    return GSCompany.GetPrimaryLiveryColour(GSCompany.LS_DEFAULT);
}
