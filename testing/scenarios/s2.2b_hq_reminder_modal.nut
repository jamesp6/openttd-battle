/*
 * s2.2b_hq_reminder_modal.nut
 * @requires-company
 *
 * Backlog #117 — RemindHQPlacementMonthly gating predicate.
 *
 * Predicate _HQReminderShouldFire(cid) is the canonical gate. The
 * full function also assembles the body + QID + GSGoal.Question +
 * news-fallback, none of which are observable from the GS — so the
 * predicate is what this test pins. The QID-formula uint16 sweep
 * lives in s2.2b_hq_reminder_qid_uint16.nut.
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

    gs.hq_reward_paid = {};

    // --- Sub-test 1: unpaid + valid cid → fires -----------------------
    t.Case("predicate_fires_unpaid_valid");
    t.AssertTrue(gs._HQReminderShouldFire(c),
                 "predicate must return true for an unpaid, valid cid");

    // --- Sub-test 2: paid → skips -------------------------------------
    gs.hq_reward_paid[c] <- true;
    t.Case("predicate_skips_paid");
    t.AssertTrue(!gs._HQReminderShouldFire(c),
                 "predicate must return false once hq_reward_paid[c]=true");

    // --- Sub-test 3: invalid cid → skips ------------------------------
    t.Case("predicate_skips_invalid");
    t.AssertTrue(!gs._HQReminderShouldFire(99),
                 "predicate must return false for an INVALID cid");

    // --- Sub-test 4: null hq_reward_paid + valid cid → fires ----------
    local gs2 = MainGS();
    gs2.hq_reward_paid = null;
    t.Case("predicate_fires_null_paid_dict");
    t.AssertTrue(gs2._HQReminderShouldFire(c),
                 "predicate must fire when hq_reward_paid is null " +
                 "(fresh-game pre-init state)");

    // --- Sub-test 5: end-to-end RemindHQPlacementMonthly no-throw -----
    // The function calls GSText / GSGoal.Question / GSNews.Create
    // which can refuse legitimately; assert only that it doesn't
    // throw past those engine calls.
    t.Case("remind_no_throw_unpaid");
    gs2.hq_reward_paid = {};
    local threw = false;
    try { gs2.RemindHQPlacementMonthly(c); }
    catch (e) { threw = true; GSLog.Warning("threw: " + e); }
    t.AssertTrue(!threw,
                 "RemindHQPlacementMonthly must not throw for unpaid");

    t.Case("remind_no_throw_paid");
    gs2.hq_reward_paid[c] <- true;
    threw = false;
    try { gs2.RemindHQPlacementMonthly(c); }
    catch (e) { threw = true; GSLog.Warning("threw: " + e); }
    t.AssertTrue(!threw,
                 "RemindHQPlacementMonthly must not throw for paid");
}
