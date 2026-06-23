/*
 * s2.3d_logical_owner_save_load.nut — Stage 2.3d Phase 1.
 * @requires-company
 *
 * Source: design/stage2.3d_tasks.md Phase 1.
 *
 * The per-Outpost logical_owner (§6 #11) lives on the outpost_audit
 * row. This test sets a captured row (logical_owner != founder), runs a
 * Save → fresh-MainGS → Load round-trip, and asserts founder,
 * logical_owner, capture_count and last_capture_tick all survive intact.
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

function _seed(gs, c) {
    gs.outpost_audit                  = {};
    gs.outpost_label_number           = {};
    gs.outpost_label_owner            = {};
    gs.global_label_counter           = 1;
    gs.ownership_matrix               = {};
    gs.outpost_owner                  = {};
    gs.human_company                  = c;
    gs.founding_date                  = GSDate.GetCurrentDate();
}

function RunTests(t) {
    local c = _wait_company(200);
    t.Case("company"); t.AssertNeq(c, GSCompany.COMPANY_INVALID, "puppet exists");
    if (c == GSCompany.COMPANY_INVALID) return;

    local FOUNDER = c;
    local CAPTOR  = (c == 0) ? 1 : 0;   // a distinct sentinel company id

    // --- Phase 1: seed a captured audit row + Save(). ----------------
    local src = MainGS();
    _seed(src, c);
    src.outpost_audit[77] <- {
        founder           = FOUNDER,
        logical_owner     = CAPTOR,   // captured: logical != founder
        last_capture_tick = 12345,
        capture_count     = 3,
    };
    // An un-captured row to confirm logical_owner == founder survives too.
    src.outpost_audit[88] <- {
        founder           = FOUNDER,
        logical_owner     = FOUNDER,
        last_capture_tick = -1,
        capture_count     = 0,
    };
    local data = src.Save();
    t.Case("save_returned_table");
    t.AssertTrue(typeof data == "table", "Save() returned a table");

    // --- Phase 2: FRESH instance + Load(). ---------------------------
    local dst = MainGS();
    dst.Load(dst.GetVersion(), data);

    // --- Phase 3: assert the captured row survived. ------------------
    t.Case("captured_row_present");
    t.AssertTrue(77 in dst.outpost_audit, "audit row 77 round-tripped");

    t.Case("founder_intact");
    t.AssertEq(dst.outpost_audit[77].founder, FOUNDER,
        "founder is immutable across save/load");

    t.Case("logical_owner_intact");
    t.AssertEq(dst.outpost_audit[77].logical_owner, CAPTOR,
        "logical_owner (captor) round-tripped");

    t.Case("capture_count_intact");
    t.AssertEq(dst.outpost_audit[77].capture_count, 3,
        "capture_count round-tripped");

    t.Case("last_capture_tick_intact");
    t.AssertEq(dst.outpost_audit[77].last_capture_tick, 12345,
        "last_capture_tick round-tripped");

    t.Case("uncaptured_row_intact");
    t.AssertEq(dst.outpost_audit[88].logical_owner, FOUNDER,
        "un-captured row keeps logical_owner == founder");

    // --- Phase 4: LogicalOwner() reads the cached field. -------------
    t.Case("logical_owner_accessor");
    t.AssertEq(dst.LogicalOwner(77), CAPTOR,
        "LogicalOwner(77) returns the cached captor, not the founder");
    t.AssertEq(dst.LogicalOwner(88), FOUNDER,
        "LogicalOwner(88) returns the founder for an un-captured Outpost");
}
