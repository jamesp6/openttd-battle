/*
 * s2.2b_depletion_news.nut
 *
 * Backlog #24 — Outpost depletion / demolition news must target the
 * FOUNDER (immutable, from outpost_audit) so an AI Outpost depleting
 * doesn't news the human, and a captured Outpost still alerts the
 * original founder rather than the new owner.
 *
 * OutpostNewsTarget fallback chain:
 *   1. outpost_audit[iid].founder        (canonical)
 *   2. OutpostOwner(iid)                 (audit row absent)
 *   3. this.human_company                (last resort)
 *
 * Verified directly by inspecting OutpostNewsTarget, AND end-to-end
 * by driving Announce* and capturing the (target, news_type) pair
 * the function actually emits via the _SendOutpostNews hook.
 */
require("modgs.nut");

class TestGS extends MainGS {
    captured = null;
    constructor() { this.captured = []; }
    function _SendOutpostNews(news_type, body, target, ref_type, ref_id) {
        this.captured.append({
            type = news_type, target = target, body = body,
            ref_id = ref_id,
        });
        return true;
    }
}

function RunTests(t) {
    local gs = TestGS();
    gs.human_company = 0;
    gs.outpost_audit = {};
    gs.outpost_owner = {};

    // --- Sub-test 1: OutpostNewsTarget direct branch coverage ---------
    // 1a. audit founder wins.
    gs.outpost_audit[999] <- { founder = 5, last_capture_tick = -1, capture_count = 0 };
    t.Case("target_audit_founder_wins");
    t.AssertEq(gs.OutpostNewsTarget(999), 5,
               "founder=5 must beat owner / human fallbacks");

    // 1b. owner fallback when audit absent.
    gs.outpost_audit = {};
    gs.outpost_owner[888] <- 6;
    t.Case("target_owner_fallback");
    t.AssertEq(gs.OutpostNewsTarget(888), 6,
               "owner=6 must be selected when audit row missing");

    // 1c. human fallback when both absent.
    gs.outpost_owner = {};
    t.Case("target_human_fallback");
    t.AssertEq(gs.OutpostNewsTarget(777), gs.human_company,
               "human_company must be last-resort target");

    // 1d. audit beats owner even when both are set.
    gs.outpost_audit[666] <- { founder = 3, last_capture_tick = -1, capture_count = 0 };
    gs.outpost_owner[666] <- 9;
    t.Case("target_audit_beats_owner");
    t.AssertEq(gs.OutpostNewsTarget(666), 3,
               "audit founder must win over owner when both present");

    // --- Sub-test 2: AnnounceDepletion uses the hook + correct target -
    gs.captured = [];
    try { gs.AnnounceDepletion(666); }
    catch (e) { GSLog.Info("[expected] GSIndustry.GetName threw for synthetic iid: " + e); }
    t.Case("depletion_captured");
    t.AssertEq(gs.captured.len(), 1,
               "AnnounceDepletion must emit exactly one news call");
    if (gs.captured.len() == 1) {
        t.AssertEq(gs.captured[0].target, 3,
                   "depletion news must target the founder (3), not the owner (9)");
        t.AssertEq(gs.captured[0].type, GSNews.NT_GENERAL,
                   "depletion uses NT_GENERAL");
    }

    // --- Sub-test 3: AnnounceDemolition uses the hook + correct target
    gs.captured = [];
    try { gs.AnnounceDemolition(666); }
    catch (e) { GSLog.Info("[expected] GSIndustry.GetName threw for synthetic iid: " + e); }
    t.Case("demolition_captured");
    t.AssertEq(gs.captured.len(), 1,
               "AnnounceDemolition must emit exactly one news call");
    if (gs.captured.len() == 1) {
        t.AssertEq(gs.captured[0].target, 3,
                   "demolition news must target the founder (3)");
        t.AssertEq(gs.captured[0].type, GSNews.NT_ACCIDENT,
                   "demolition uses NT_ACCIDENT for stronger framing");
    }
}
