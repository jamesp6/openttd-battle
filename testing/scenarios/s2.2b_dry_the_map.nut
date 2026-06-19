/*
 * s2.2b_dry_the_map.nut
 * @requires-grf
 * @requires-company
 * @long
 *
 * Backlog #121 + #123 — DryTheMap (V1.12 port). At game start, the
 * GS raises every water tile inside the four corner zones
 * (each 2 * Config.resource_radius half-side around each
 * CornerAnchor) so raw-resource placement isn't blocked by
 * coastline / lakes.
 *
 * Contract: after DryTheMap completes, EVERY tile inside each
 * corner box must NOT be a water tile. We use GSTile.IsWaterTile
 * (the same predicate DryTheMap iterates against). Edge-of-map
 * tiles (x=0, y=0, sx-1, sy-1) are excluded by the box-clip in
 * DryTheMap (x0 >= 1, x1 <= sx-2), so the assertion respects that
 * clip.
 *
 * Also asserts map_dried flag flips true and the balance is
 * restored to its pre-pass snapshot.
 *
 * @long because the terraform pass on a 256×256 map can take
 * several seconds wall-clock.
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

function RunTests(t) {
    local gs = MainGS();
    local c = _wait_company(200);
    t.Case("company"); t.AssertNeq(c, GSCompany.COMPANY_INVALID, "puppet exists");
    if (c == GSCompany.COMPANY_INVALID) return;

    gs.human_company = c;
    gs.map_dried     = false;

    // --- Sub-test 1: guard — disabled config skips ------------------
    t.Case("disabled_config_short_circuits");
    local saved = Config.dry_map_terraform;
    Config.dry_map_terraform = false;
    gs.map_dried = false;
    gs.DryTheMap();
    Config.dry_map_terraform = saved;
    t.AssertTrue(gs.map_dried,
                 "Config.dry_map_terraform=false must still set map_dried " +
                 "= true (one-shot guard) so the pass doesn't retry");

    // --- Sub-test 2: real pass with config enabled -------------------
    t.Case("config_enabled");
    t.AssertTrue(Config.dry_map_terraform,
                 "test relies on default Config.dry_map_terraform=true");

    gs.map_dried = false;
    local bal_before = GSCompany.GetBankBalance(c);

    t.Case("dry_the_map_runs_no_throw");
    local threw = false;
    try { gs.DryTheMap(); }
    catch (e) { threw = true; GSLog.Warning("threw: " + e); }
    t.AssertTrue(!threw,
                 "DryTheMap must not throw");

    t.Case("map_dried_flag_set");
    t.AssertTrue(gs.map_dried,
                 "map_dried must flip true after a real DryTheMap pass");

    // --- Sub-test 3: no water in any corner box ----------------------
    // V1.13 §3 port (2026-06-18): boxes are anchored at the LITERAL
    // map corners (NW / NE / SW / SE), each Config.dry_map_side per
    // axis, clipped to [1, size-2]. Earlier 2.2B geometry used
    // CornerAnchors ± resource_radius — that's no longer the
    // contract. Re-derive the new geometry to inspect.
    local sx = GSMap.GetMapSizeX();
    local sy = GSMap.GetMapSizeY();
    local side = Config.dry_map_side;
    if (side < 1) side = 1;
    local nx0 = 1;             local nx1 = side;
    local ex1 = sx - 2;        local ex0 = sx - 1 - side;
    local ny0 = 1;             local ny1 = side;
    local ey1 = sy - 2;        local ey0 = sy - 1 - side;
    if (nx1 > sx - 2) nx1 = sx - 2;
    if (ex0 < 1)      ex0 = 1;
    if (ny1 > sy - 2) ny1 = sy - 2;
    if (ey0 < 1)      ey0 = 1;
    local boxes = [
        { x0 = nx0, y0 = ny0, x1 = nx1, y1 = ny1 },   // NW
        { x0 = ex0, y0 = ny0, x1 = ex1, y1 = ny1 },   // NE
        { x0 = nx0, y0 = ey0, x1 = nx1, y1 = ey1 },   // SW
        { x0 = ex0, y0 = ey0, x1 = ex1, y1 = ey1 },   // SE
    ];

    // Geometry sanity — boxes must hug the corners, not the centre.
    t.Case("box_geometry_hugs_corners");
    t.AssertEq(boxes[0].x0, 1, "NW.x0 must be 1 (literal corner)");
    t.AssertEq(boxes[0].y0, 1, "NW.y0 must be 1");
    t.AssertEq(boxes[3].x1, sx - 2, "SE.x1 must be sx-2");
    t.AssertEq(boxes[3].y1, sy - 2, "SE.y1 must be sy-2");
    t.Case("box_side_matches_config");
    t.AssertEq(boxes[0].x1 - boxes[0].x0 + 1, side,
               "box span on x axis must equal Config.dry_map_side (" +
               side + ")");
    t.AssertEq(boxes[0].y1 - boxes[0].y0 + 1, side,
               "box span on y axis must equal Config.dry_map_side");

    local total_tiles       = 0;
    local water_remaining   = 0;
    local min_height_zero   = 0;
    local water_examples    = [];
    local low_examples      = [];
    foreach (b in boxes) {
        for (local x = b.x0; x <= b.x1; x++) {
            for (local y = b.y0; y <= b.y1; y++) {
                if (GSController.GetOpsTillSuspend() < 2000) {
                    GSController.Sleep(1);
                }
                local tile = GSMap.GetTileIndex(x, y);
                if (!GSMap.IsValidTile(tile)) continue;
                total_tiles++;
                if (GSTile.IsWaterTile(tile)) {
                    water_remaining++;
                    if (water_examples.len() < 5) {
                        water_examples.append("(" + x + "," + y + ")");
                    }
                }
                // GetMinHeight (NOT GetMaxHeight) is the right predicate
                // for "all four tile corners above sea level". GetMax
                // allows a half-water coast tile (one corner raised,
                // opposite still at sea) which IsWaterTile=false but
                // still has a wet edge.
                if (GSTile.GetMinHeight(tile) <= 0) {
                    min_height_zero++;
                    if (low_examples.len() < 5) {
                        low_examples.append("(" + x + "," + y + ")");
                    }
                }
            }
        }
    }

    t.Case("no_water_remaining_in_corner_boxes");
    t.AssertEq(water_remaining, 0,
               "DryTheMap must leave zero water tiles in the four " +
               "corner boxes (scanned " + total_tiles +
               " tiles, found " + water_remaining +
               " water remaining; first 5: " +
               _Join(water_examples, ", ") + ")");

    t.Case("every_tile_min_height_gt_zero");
    t.AssertEq(min_height_zero, 0,
               "every tile in the corner boxes must have " +
               "GSTile.GetMinHeight > 0 (all four corners above sea); " +
               "got " + min_height_zero + " offenders, first 5: " +
               _Join(low_examples, ", "));

    // --- Sub-test 4: balance restored to snapshot --------------------
    local bal_after = GSCompany.GetBankBalance(c);
    t.Case("balance_restored");
    t.AssertEq(bal_after, bal_before,
               "DryTheMap must restore the human company's balance to " +
               "the pre-pass snapshot (before=" + bal_before +
               ", after=" + bal_after + ")");

    // --- Sub-test 5: idempotent ---------------------------------------
    t.Case("idempotent_second_call_noop");
    threw = false;
    try { gs.DryTheMap(); }
    catch (e) { threw = true; GSLog.Warning("threw: " + e); }
    t.AssertTrue(!threw,
                 "second DryTheMap call must short-circuit on map_dried " +
                 "and not throw");
}
