/*
 * s2.3d_migration_default.nut — Stage 2.3d Phase 1.
 * @requires-company
 *
 * Source: design/stage2.3d_tasks.md Phase 1.
 *
 * A save written before §6 #11 has audit rows WITHOUT a logical_owner
 * field. Load() must default logical_owner to the row's founder (==
 * engine owner at fund time) — a no-op migration for never-captured
 * Outposts. We synthesise such a pre-field save dict by hand (mirroring
 * the old Save() shape, sans logical_owner) and Load it into a fresh
 * MainGS.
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
    local c = _wait_company(200);
    t.Case("company"); t.AssertNeq(c, GSCompany.COMPANY_INVALID, "puppet exists");
    if (c == GSCompany.COMPANY_INVALID) return;

    local FOUNDER = c;

    // Hand-built pre-#11 save: audit row carries founder /
    // last_capture_tick / capture_count but NO logical_owner key.
    // Keys are strings (Save serialises int industry ids via tostring).
    local data = {
        outpost_audit = {
            ["55"] = {
                founder           = FOUNDER,
                last_capture_tick = -1,
                capture_count     = 0,
            },
            // A row that had been captured pre-#11 (capture_count > 0)
            // but never carried a logical_owner — migration still
            // defaults to founder; the next month's capture detection
            // re-derives the true owner from the centre tile.
            ["66"] = {
                founder           = FOUNDER,
                last_capture_tick = 999,
                capture_count     = 2,
            },
        },
        global_label_counter = 5,
    };

    local dst = MainGS();
    dst.Load(dst.GetVersion(), data);

    t.Case("rows_loaded");
    t.AssertTrue((55 in dst.outpost_audit) && (66 in dst.outpost_audit),
        "both pre-#11 audit rows loaded");

    t.Case("logical_owner_defaults_to_founder");
    t.AssertEq(dst.outpost_audit[55].logical_owner, FOUNDER,
        "missing logical_owner defaults to founder (no-op migration)");
    t.AssertEq(dst.outpost_audit[66].logical_owner, FOUNDER,
        "captured-but-fieldless row also defaults logical_owner to founder");

    t.Case("other_fields_preserved");
    t.AssertEq(dst.outpost_audit[66].capture_count, 2,
        "capture_count preserved through migration");
    t.AssertEq(dst.outpost_audit[66].last_capture_tick, 999,
        "last_capture_tick preserved through migration");

    t.Case("logical_owner_accessor_post_migration");
    t.AssertEq(dst.LogicalOwner(55), FOUNDER,
        "LogicalOwner() reads the migrated default");
}
