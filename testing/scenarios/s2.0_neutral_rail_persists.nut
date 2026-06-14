/*
 * s2.0_neutral_rail_persists.nut
 * @long
 * @requires-grf
 * @requires-company
 *
 * ScanAndDemolish was removed 2026-06-13 (user directive: no
 * infrastructure clearing in neutral territory). s2.0_real_marker_capture
 * already proves that rail INSIDE a sticky-retained ownership_matrix
 * tile stays intact. This test covers the orthogonal case: rail
 * planted on tiles that are NEVER in any company's ownership_matrix
 * (truly neutral / unclaimed land) also stays intact across 24 months.
 *
 * Build:
 *   - One empty outpost owned by the puppet, at map centre. Its
 *     grace-period claim covers (cx-19..cx+21, cy-19..cy+21).
 *   - Rail tiles WELL OUTSIDE that radius (cy + 60) so they're never
 *     in ownership_matrix at any point in the run.
 *
 * Assert:
 *   - Rail still owned by puppet every month for 24 months.
 *   - Those tiles are NOT in ownership_matrix at any point — proves
 *     the test is exercising the neutral-territory path, not the
 *     sticky-retention path.
 */
require("modgs.nut");
require("cycle.nut");

function _at(x, y) { return GSMap.GetTileIndex(x, y); }

function _wait_company(max_polls) {
    for (local i = 0; i < max_polls; i++) {
        for (local c = 0; c < 8; c++) {
            if (GSCompany.ResolveCompanyID(c) != GSCompany.COMPANY_INVALID) return c;
        }
        GSController.Sleep(10);
    }
    return GSCompany.COMPANY_INVALID;
}

function RunTests(t) {
    local gs = MainGS();
    local c  = _wait_company(200);
    t.Case("company"); t.AssertNeq(c, GSCompany.COMPANY_INVALID, "puppet exists");
    if (c == GSCompany.COMPANY_INVALID) return;

    local mate    = gs.FindDefenseCargo();
    local op_type = gs.FindOutpostType();
    t.Case("setup");
    t.AssertTrue(mate != -1 && op_type != -1, "MATE + Outpost type resolved");
    if (mate == -1 || op_type == -1) return;

    // Minimal state init.
    gs.outpost_owner             = {};
    gs.ownership_matrix          = {};
    gs.outpost_label_owner       = {};
    gs.outpost_label_number      = {};
    gs.global_label_counter      = 1;
    gs.outpost_signs             = {};
    gs.outpost_labels            = {};
    gs.outpost_label_signs       = {};
    gs.outpost_warned            = {};
    gs.boundary_signs            = {};
    gs.boundary_signs_owner      = {};
    gs.pending_removal           = {};
    gs.outpost_offense_component = {};
    gs.outpost_troops_last_month = {};
    gs.outpost_mate_in           = {};
    gs.outpost_dmg_dealt_lm      = {};
    gs.outpost_dmg_received_lm   = {};
    gs.last_known_company_colour = {};
    gs.defense_cargo             = mate;
    gs.offense_cargo             = -1;
    gs.outpost_type              = op_type;
    gs.human_company             = c;

    local cx = GSMap.GetMapSizeX() / 2;
    local cy = GSMap.GetMapSizeY() / 2;
    local anchor = gs.NearestLand(_at(cx, cy), 40);
    gs.BuildIndustryNear(op_type, anchor, 25);
    local iid = -1;
    foreach (i, _ in GSIndustryList()) {
        if (GSIndustry.GetIndustryType(i) == op_type) { iid = i; break; }
    }
    t.Case("outpost_built"); t.AssertNeq(iid, -1, "outpost placed");
    if (iid == -1) return;
    gs.outpost_owner[iid] <- c;

    // Plant 10 rail tiles at cy + 60 — outside any claim radius
    // (territory_radius defaults 20; 60 tiles south puts them far
    // beyond sticky-retention range).
    local neutral_y = cy + 60;
    local planted = [];
    {
        local cm = GSCompanyMode(c);
        local rt = -1;
        foreach (r, _ in GSRailTypeList()) { rt = r; break; }
        if (rt != -1) {
            GSRail.SetCurrentRailType(rt);
            for (local dx = 0; dx < 10; dx++) {
                local rt_tile  = GSMap.GetTileIndex(cx + dx, neutral_y);
                local prev     = GSMap.GetTileIndex(cx + dx - 1, neutral_y);
                local next     = GSMap.GetTileIndex(cx + dx + 1, neutral_y);
                if (!GSMap.IsValidTile(rt_tile)) continue;
                if (!GSTile.IsBuildable(rt_tile)) continue;
                if (GSRail.BuildRail(prev, rt_tile, next)) planted.append(rt_tile);
            }
        }
    }
    t.Case("rail_planted");
    t.AssertTrue(planted.len() > 0,
        "planted at least one rail tile on neutral land " +
        "(got " + planted.len() + ")");

    // --- 24 monthly cycles --------------------------------------------
    foreach (m in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10,
                   11, 12, 13, 14, 15, 16, 17, 18, 19, 20,
                   21, 22, 23, 24]) {
        local in_grace = (m <= 9);
        RunMonthCycle(gs, in_grace);

        // Sanity: neutral tiles never enter ownership_matrix.
        local first_neutral = planted[0];
        if (first_neutral in gs.ownership_matrix) {
            t.Case("month" + m + "_neutral_not_in_matrix");
            t.AssertTrue(false,
                "neutral tile " + first_neutral +
                " unexpectedly entered ownership_matrix at month " + m +
                " — test is no longer exercising the neutral-territory " +
                "path; move rail farther from outpost or shrink radius");
            return;
        }

        // Rail must remain owned by the puppet.
        local alive = 0;
        foreach (rt_tile in planted) {
            if (GSTile.GetOwner(rt_tile) == c) alive++;
        }
        t.Case("month" + m + "_rail_intact_on_neutral");
        t.AssertEq(alive, planted.len(),
            "month " + m + ": rail on neutral land must stay engine-" +
            "owned by puppet. With ScanAndDemolish removed (2026-06-13), " +
            "GS must not demolish neutral-territory infrastructure. " +
            "Drop = the demolition pass was silently re-introduced.");
    }
}
