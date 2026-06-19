/*
 * s2.2b_dry_the_map_x20.nut
 * @requires-grf
 * @requires-company
 * @long
 *
 * V1.13 §3 follow-up — verify DryTheMap completes 20 times in a
 * row with:
 *   1. every iteration leaves no tile in the corner boxes with
 *      GetMinHeight <= 0 (no half-submerged coast vertices),
 *   2. every iteration leaves no IsWaterTile in the boxes,
 *   3. every iteration restores the human company's bank balance
 *      to the pre-pass snapshot (1bn pre-credit fully refunded),
 *   4. map_dried flag flips true on every successful iteration and
 *      can be reset to false to drive the next iteration.
 *
 * Playtest 2026-06-18: a Squirrel exception mid-pass (the 'half'
 * lookup) prevented the restore phase from running. Fix added a
 * try/catch wrapper. This test asserts the restore phase always
 * runs by checking balance per iteration.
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

function _derive_boxes(sx, sy, side) {
    if (side < 1) side = 1;
    local nx0 = 1;             local nx1 = side;
    local ex1 = sx - 2;        local ex0 = sx - 1 - side;
    local ny0 = 1;             local ny1 = side;
    local ey1 = sy - 2;        local ey0 = sy - 1 - side;
    if (nx1 > sx - 2) nx1 = sx - 2;
    if (ex0 < 1)      ex0 = 1;
    if (ny1 > sy - 2) ny1 = sy - 2;
    if (ey0 < 1)      ey0 = 1;
    return [
        { x0 = nx0, y0 = ny0, x1 = nx1, y1 = ny1 },
        { x0 = ex0, y0 = ny0, x1 = ex1, y1 = ny1 },
        { x0 = nx0, y0 = ey0, x1 = nx1, y1 = ey1 },
        { x0 = ex0, y0 = ey0, x1 = ex1, y1 = ey1 },
    ];
}

function _scan(boxes) {
    local water = 0;
    local low_height = 0;
    foreach (b in boxes) {
        for (local x = b.x0; x <= b.x1; x++) {
            for (local y = b.y0; y <= b.y1; y++) {
                if (GSController.GetOpsTillSuspend() < 2000) {
                    GSController.Sleep(1);
                }
                local tile = GSMap.GetTileIndex(x, y);
                if (!GSMap.IsValidTile(tile)) continue;
                if (GSTile.IsWaterTile(tile)) water++;
                if (GSTile.GetMinHeight(tile) <= 0) low_height++;
            }
        }
    }
    return { water = water, low_height = low_height };
}

function RunTests(t) {
    local gs = MainGS();
    local c = _wait_company(200);
    t.Case("company"); t.AssertNeq(c, GSCompany.COMPANY_INVALID, "puppet exists");
    if (c == GSCompany.COMPANY_INVALID) return;

    gs.human_company = c;
    local sx = GSMap.GetMapSizeX();
    local sy = GSMap.GetMapSizeY();
    local boxes = _derive_boxes(sx, sy, Config.dry_map_side);

    local ITERS = 20;
    local fails_water     = 0;
    local fails_height    = 0;
    local fails_balance   = 0;
    local fails_map_dried = 0;
    local first_fail_iter = -1;

    for (local i = 0; i < ITERS; i++) {
        gs.map_dried = false;
        local bal_before = GSCompany.GetBankBalance(c);

        local threw = false;
        try { gs.DryTheMap(); }
        catch (e) { threw = true; GSLog.Warning("iter " + i + " threw: " + e); }

        local bal_after = GSCompany.GetBankBalance(c);
        local scan = _scan(boxes);

        local iter_ok = true;
        if (threw)                  { iter_ok = false; }
        if (!gs.map_dried)          { fails_map_dried++; iter_ok = false; }
        if (scan.water != 0)        { fails_water++;     iter_ok = false; }
        if (scan.low_height != 0)   { fails_height++;    iter_ok = false; }
        if (bal_after != bal_before){ fails_balance++;   iter_ok = false; }

        if (!iter_ok && first_fail_iter == -1) first_fail_iter = i;

        GSLog.Info("[x20] iter " + i + ": water=" + scan.water +
                   " low_height=" + scan.low_height +
                   " bal_delta=" + (bal_after - bal_before) +
                   " map_dried=" + gs.map_dried);
    }

    t.Case("20_iters_no_water");
    t.AssertEq(fails_water, 0,
               "20 DryTheMap iterations: water-tile failures = 0 " +
               "(got " + fails_water + "; first fail iter=" +
               first_fail_iter + ")");

    t.Case("20_iters_no_low_height");
    t.AssertEq(fails_height, 0,
               "20 DryTheMap iterations: low-height failures = 0 " +
               "(got " + fails_height + ")");

    t.Case("20_iters_balance_restored");
    t.AssertEq(fails_balance, 0,
               "20 DryTheMap iterations: balance-restore failures = 0 " +
               "(got " + fails_balance + ") — the 1bn pre-credit must " +
               "be fully refunded on EVERY iteration");

    t.Case("20_iters_map_dried_flag");
    t.AssertEq(fails_map_dried, 0,
               "20 DryTheMap iterations: map_dried-flag failures = 0 " +
               "(got " + fails_map_dried + ")");
}
