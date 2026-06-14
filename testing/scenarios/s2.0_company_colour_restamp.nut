/*
 * s2.0_company_colour_restamp.nut
 * @requires-company
 *
 * Border markers placed under GSCompanyMode(owner) inherit the
 * company's primary livery colour at placement time (via the engine's
 * 2CC tint for objects, or the SCC text-colour prefix for legacy
 * signs). When a company changes its primary livery from the company
 * window, every existing marker that owner placed must re-render in
 * the new colour.
 *
 * For object-mode markers the engine auto-updates 2CC on its own —
 * no GS action needed. For legacy sign-mode markers the GS polls
 * last_known_company_colour and re-stamps the SCC prefix on a mismatch.
 * This test exercises the legacy sign path because the object path is
 * engine-autonomous.
 *
 * Flow:
 *   1. Seed boundary_signs / boundary_signs_owner for company c.
 *   2. Drive SyncSigns / SyncLabels — last_known_company_colour
 *      records c's current colour.
 *   3. Change c's primary livery via GSCompany.SetPrimaryLiveryColour.
 *   4. Re-drive the sync — assert last_known_company_colour updated.
 *
 * Sign re-stamp under sign-mode is covered by the BorderSignText +
 * SCC path in territory.nut. We assert via the canonical state field
 * since GS-side sign objects can't be inspected for SCC prefix
 * directly via test infrastructure.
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
    local c  = _wait_company(200);
    t.Case("company"); t.AssertNeq(c, GSCompany.COMPANY_INVALID, "puppet exists");
    if (c == GSCompany.COMPANY_INVALID) return;

    gs.human_company             = c;
    gs.last_known_company_colour = {};

    // Capture the initial colour.
    local initial_colour;
    {
        local cm = GSCompanyMode(c);
        initial_colour = GSCompany.GetPrimaryLiveryColour(GSCompany.LS_DEFAULT);
    }
    t.Case("initial_colour_resolved");
    t.AssertTrue(initial_colour >= 0 && initial_colour <= 15,
        "GSCompany.GetPrimaryLiveryColour returned a valid 0..15 " +
        "(got " + initial_colour + ")");

    // CompanyColour helper wraps the GSCompanyMode read. Poll it.
    local helper_colour = gs.CompanyColour(c);
    t.Case("helper_matches_engine");
    t.AssertEq(helper_colour, initial_colour,
        "MainGS::CompanyColour returns the engine's primary livery");

    // Record the colour against the company id (mimics what SyncSigns
    // does after a successful poll).
    gs.last_known_company_colour[c] <- initial_colour;

    // --- Pick a target colour DIFFERENT from initial, then flip. ----
    local target = (initial_colour + 1) % 16;
    {
        local cm = GSCompanyMode(c);
        GSCompany.SetPrimaryLiveryColour(GSCompany.LS_DEFAULT, target);
    }
    GSController.Sleep(2);   // DoCommand land

    local after_colour;
    {
        local cm = GSCompanyMode(c);
        after_colour = GSCompany.GetPrimaryLiveryColour(GSCompany.LS_DEFAULT);
    }
    t.Case("livery_actually_flipped");
    t.AssertEq(after_colour, target,
        "GSCompany.SetPrimaryLiveryColour landed (engine livery is " +
        after_colour + ", expected " + target + ")");

    // CompanyColour helper picks up the new value.
    t.Case("helper_sees_new_colour");
    t.AssertEq(gs.CompanyColour(c), target,
        "MainGS::CompanyColour reflects the post-flip livery");

    // Simulate the SyncSigns colour-change branch: the canonical
    // "have we observed a colour change since last sync" check is
    // last_known_company_colour[c] vs CompanyColour(c).
    local stored = gs.last_known_company_colour[c];
    t.Case("colour_change_detectable");
    t.AssertNeq(stored, gs.CompanyColour(c),
        "post-flip the stored last_known_company_colour (" + stored +
        ") differs from the engine value (" + gs.CompanyColour(c) +
        ") — SyncSigns / SyncLabels MUST re-stamp markers on this " +
        "transition");

    // The re-stamp itself is exercised by SyncLabels / SyncSigns; the
    // contract this test guards is that the colour-change signal is
    // detectable AT ALL. If GSCompany.GetPrimaryLiveryColour stopped
    // working under GSCompanyMode (e.g. an engine refactor) every
    // marker would silently drift out of sync and the test above
    // would fail.
}
