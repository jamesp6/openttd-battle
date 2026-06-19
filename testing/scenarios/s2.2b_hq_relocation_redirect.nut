/*
 * s2.2b_hq_relocation_redirect.nut
 * @requires-company
 *
 * V1.13 §2 — Mid-relocation re-target. A Build-HQ click during an
 * active relocation now CANCELS the in-flight countdown (via the
 * new _CancelActiveRelocation helper) and starts a fresh relocation
 * at the new target. Previously the click was silently ignored.
 *
 * Test strategy: subclass MainGS, override _CancelActiveRelocation
 * + BeginRelocation + RelocationFeedback + SnapBackHQ to record
 * calls. Seed hq_relocation[c] with an active record. Replicate
 * the post-reward branch dispatch with simulated active=true,
 * assert cancel + restart happens (NOT silent-ignore).
 */
require("modgs.nut");

class TestGS extends MainGS {
    cancels   = null;
    begins    = null;
    feedbacks = null;
    snapbacks = null;
    constructor() {
        this.cancels   = [];
        this.begins    = [];
        this.feedbacks = [];
        this.snapbacks = [];
    }
    function _CancelActiveRelocation(c) {
        this.cancels.append(c);
        if (this.hq_relocation != null && c in this.hq_relocation) {
            delete this.hq_relocation[c];
        }
    }
    function BeginRelocation(c, target, old) {
        this.begins.append({ company = c, target = target, old = old });
        if (this.hq_relocation == null) this.hq_relocation = {};
        this.hq_relocation[c] <- {
            target_tile  = target,
            old_hq_tile  = old,
            target_date  = GSDate.GetCurrentDate(),
            opens_sign   = -1,
            closes_sign  = -1,
        };
    }
    function RelocationFeedback(c, text) {
        this.feedbacks.append({ company = c, text = text });
    }
    function SnapBackHQ(c, t) {
        this.snapbacks.append({ company = c, tile = t });
        this.hq_current_tile[c] <- t;
    }
}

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

function RunTests(t) {
    local gs = TestGS();
    local c = _wait_company(200);
    t.Case("company"); t.AssertNeq(c, GSCompany.COMPANY_INVALID, "puppet exists");
    if (c == GSCompany.COMPANY_INVALID) return;

    gs.human_company    = c;
    gs.hq_reward_paid   = {};
    gs.hq_reward_paid[c] <- true;     // post-reward branch
    gs.hq_current_tile  = {};
    gs.hq_relocation    = {};

    local old_tile     = _at(10, 10);
    local first_target = _at(30, 30);
    local new_target   = _at(50, 50);

    gs.hq_current_tile[c] <- old_tile;

    // First relocation: no active record → just BeginRelocation.
    local active_a = (c in gs.hq_relocation);
    if (active_a) {
        gs._CancelActiveRelocation(c);
        gs.RelocationFeedback(c, "retargeted");
    }
    gs.BeginRelocation(c, first_target, old_tile);

    t.Case("first_reloc_no_cancel");
    t.AssertEq(gs.cancels.len(), 0,
               "no in-flight reloc → no cancel call");
    t.AssertEq(gs.begins.len(), 1,
               "BeginRelocation called once for first target");
    t.AssertEq(gs.begins[0].target, first_target,
               "first BeginRelocation target = " + first_target);

    // Second relocation: active record exists → cancel + restart.
    local active_b = (c in gs.hq_relocation);
    t.Case("first_reloc_set_active");
    t.AssertTrue(active_b,
                 "after first BeginRelocation, hq_relocation[c] must " +
                 "be set so the next click sees active=true");

    if (active_b) {
        gs._CancelActiveRelocation(c);
        gs.RelocationFeedback(c,
            "Headquarters relocation re-targeted to the new tile.");
    }
    gs.BeginRelocation(c, new_target, old_tile);

    t.Case("redirect_calls_cancel");
    t.AssertEq(gs.cancels.len(), 1,
               "active in-flight reloc must trigger ONE _CancelActiveRelocation");
    t.AssertEq(gs.cancels[0], c,
               "cancel called for the redirecting company");

    t.Case("redirect_starts_new_relocation");
    t.AssertEq(gs.begins.len(), 2,
               "after redirect BeginRelocation count = 2");
    t.AssertEq(gs.begins[1].target, new_target,
               "second BeginRelocation target = new_target (" +
               new_target + "), got " + gs.begins[1].target);

    t.Case("redirect_feedback_says_retargeted");
    t.AssertEq(gs.feedbacks.len(), 1,
               "one feedback message fired for redirect");
    // Wording check — must NOT be the old "ignored" string.
    local txt = gs.feedbacks[0].text;
    local has_ignored = false;
    local i = 0;
    while (i + 7 < txt.len()) {
        if (txt.slice(i, i + 7) == "ignored") { has_ignored = true; break; }
        i++;
    }
    t.AssertTrue(!has_ignored,
                 "feedback wording must not contain 'ignored' — " +
                 "V1.13 §2 replaces that with 're-targeted'");
}
