/*
 * s2.2b_outpost_spacing.nut
 * @requires-grf
 * @requires-company
 *
 * V1.13 §6 — NewGRF outpost_location_ok callback now rejects any
 * candidate anchor within 10 Manhattan tiles of an existing Outpost
 * regardless of owner. industry_distance(outpost) returns 0xFFFF
 * when no Outposts exist, so the first Outpost is never blocked.
 *
 * End-to-end via GSIndustryType.BuildIndustry — the callback fires
 * at build time. Sequence:
 *   1. Build first Outpost at a flat anchor → must succeed.
 *   2. Try to build second Outpost 5 Manhattan tiles away → must
 *      fail with the engine's "site is not suitable" error.
 *   3. Try to build second Outpost 15 Manhattan tiles away → must
 *      succeed.
 */
require("modgs.nut");

function _wait_company(max_polls) {
    for (local i = 0; i < max_polls; i++) {
        for (local c = 0; c < 8; c++) {
            if (GSCompany.ResolveCompanyID(c) != GSCompany.COMPANY_INVALID) return c;
        }
        GSController.Sleep(10);
    }
    return GSCompany.COMPANY_INVALID;
}

function _at(x, y) { return GSMap.GetTileIndex(x, y); }

// Find a 3×3 flat patch within `radius` tiles of `start`. Returns
// the NW anchor or GSMap.TILE_INVALID. Mirrors the Outpost callback's
// flat-3×3 + same-height + not-water check.
function _find_flat_3x3(gs, start, radius) {
    local sx = GSMap.GetMapSizeX();
    local sy = GSMap.GetMapSizeY();
    local cx = GSMap.GetTileX(start);
    local cy = GSMap.GetTileY(start);
    for (local r = 0; r <= radius; r++) {
        for (local dx = -r; dx <= r; dx++) {
            for (local dy = -r; dy <= r; dy++) {
                local adx = (dx < 0) ? -dx : dx;
                local ady = (dy < 0) ? -dy : dy;
                if (r > 0 && adx != r && ady != r) continue;
                local x = cx + dx;
                local y = cy + dy;
                if (x < 1 || y < 1 || x + 2 >= sx - 1 || y + 2 >= sy - 1) continue;
                local ok = true;
                local h0 = -1;
                for (local ix = 0; ix < 3 && ok; ix++) {
                    for (local iy = 0; iy < 3 && ok; iy++) {
                        local tile = _at(x + ix, y + iy);
                        if (!GSMap.IsValidTile(tile)) { ok = false; break; }
                        if (GSTile.GetSlope(tile) != GSTile.SLOPE_FLAT) { ok = false; break; }
                        if (GSTile.IsWaterTile(tile)) { ok = false; break; }
                        local h = GSTile.GetMinHeight(tile);
                        if (h0 == -1) h0 = h;
                        else if (h != h0) { ok = false; break; }
                    }
                }
                if (ok) return _at(x, y);
            }
        }
    }
    return GSMap.TILE_INVALID;
}

function _manhattan(a, b) {
    local ax = GSMap.GetTileX(a); local ay = GSMap.GetTileY(a);
    local bx = GSMap.GetTileX(b); local by = GSMap.GetTileY(b);
    local dx = ax - bx; if (dx < 0) dx = -dx;
    local dy = ay - by; if (dy < 0) dy = -dy;
    return dx + dy;
}

function RunTests(t) {
    local gs = MainGS();
    local c = _wait_company(200);
    t.Case("company"); t.AssertNeq(c, GSCompany.COMPANY_INVALID, "puppet exists");
    if (c == GSCompany.COMPANY_INVALID) return;

    gs.outpost_type = gs.FindOutpostType();
    t.Case("outpost_type_resolved");
    t.AssertNeq(gs.outpost_type, -1, "warworks GRF must be loaded");
    if (gs.outpost_type == -1) return;

    // Find a generous flat zone in the map centre and place the
    // first Outpost there.
    local sx = GSMap.GetMapSizeX();
    local sy = GSMap.GetMapSizeY();
    local centre = _at(sx / 2, sy / 2);
    local anchor1 = _find_flat_3x3(gs, centre, 30);
    t.Case("first_anchor_found");
    t.AssertNeq(anchor1, GSMap.TILE_INVALID,
                "test needs a flat 3×3 within 30 tiles of map centre");
    if (anchor1 == GSMap.TILE_INVALID) return;

    local built1 = false;
    {
        local cm = GSCompanyMode(c);
        built1 = GSIndustryType.BuildIndustry(gs.outpost_type, anchor1);
    }
    t.Case("first_outpost_builds");
    t.AssertTrue(built1,
                 "first Outpost MUST build at " + anchor1 +
                 " — industry_distance returns 0xFFFF when none " +
                 "exist, so callback allows.");
    if (!built1) return;

    // Second anchor ~5 Manhattan tiles away — within the V1.13
    // 10-tile keepout. Find a flat 3×3 close enough.
    local anchor1_x = GSMap.GetTileX(anchor1);
    local anchor1_y = GSMap.GetTileY(anchor1);
    local close_seed = _at(anchor1_x + 4, anchor1_y + 1);
    local anchor2_close = _find_flat_3x3(gs, close_seed, 5);
    t.Case("close_anchor_found");
    if (anchor2_close == GSMap.TILE_INVALID) {
        t.AssertTrue(false,
                     "test needs a flat 3×3 within 5 tiles of " +
                     close_seed + " — terrain not co-operative");
        return;
    }
    local close_dist = _manhattan(anchor1, anchor2_close);
    t.AssertTrue(close_dist < 10,
                 "close anchor must be < 10 Manhattan from first " +
                 "Outpost (got " + close_dist + ")");

    local built2_close = false;
    {
        local cm = GSCompanyMode(c);
        built2_close = GSIndustryType.BuildIndustry(gs.outpost_type, anchor2_close);
    }
    t.Case("close_outpost_blocked_by_callback");
    t.AssertTrue(!built2_close,
                 "second Outpost at " + anchor2_close +
                 " (" + close_dist + " Manhattan from first) MUST be " +
                 "blocked by V1.13 §6 spacing callback");

    // Third anchor 15+ Manhattan tiles away — past the keepout.
    local far_seed = _at(anchor1_x + 20, anchor1_y);
    local anchor2_far = _find_flat_3x3(gs, far_seed, 5);
    t.Case("far_anchor_found");
    if (anchor2_far == GSMap.TILE_INVALID) {
        t.AssertTrue(false,
                     "test needs a flat 3×3 within 5 tiles of " +
                     far_seed + " — terrain not co-operative");
        return;
    }
    local far_dist = _manhattan(anchor1, anchor2_far);
    t.AssertTrue(far_dist >= 10,
                 "far anchor must be ≥ 10 Manhattan from first Outpost " +
                 "(got " + far_dist + ")");

    local built2_far = false;
    {
        local cm = GSCompanyMode(c);
        built2_far = GSIndustryType.BuildIndustry(gs.outpost_type, anchor2_far);
    }
    t.Case("far_outpost_allowed");
    t.AssertTrue(built2_far,
                 "second Outpost at " + anchor2_far +
                 " (" + far_dist + " Manhattan from first) MUST be allowed");
}
