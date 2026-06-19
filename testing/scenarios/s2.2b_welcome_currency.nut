/*
 * s2.2b_welcome_currency.nut
 *
 * Backlog #118 — V1.12 port. Welcome briefing wires
 * Config.hq_placement_reward into STR_WARWORKS_BRIEFING via
 * {CURRENCY_SHORT}, so the player's chosen Game Options currency
 * (GBP / USD / EUR / JPY) renders correctly instead of the
 * hardcoded £ from V1.10.
 *
 * Direct rendered-text inspection is not exposed by the GS API.
 * The contract we pin in-process:
 *   1. STR_WARWORKS_BRIEFING is reachable in the GSText table when
 *      lang/english.txt ships with the GS package.
 *   2. STR_HQ_REMINDER is reachable (the new reminder string).
 *   3. Building a GSText for the briefing with the four expected
 *      parameters does not throw.
 */
require("modgs.nut");

function RunTests(t) {
    // --- Sub-test 1: lang keys reachable ------------------------------
    t.Case("str_warworks_briefing_in_GSText");
    t.AssertTrue("STR_WARWORKS_BRIEFING" in GSText,
                 "STR_WARWORKS_BRIEFING missing — lang/english.txt " +
                 "not shipped with GS package?");
    t.Case("str_hq_reminder_in_GSText");
    t.AssertTrue("STR_HQ_REMINDER" in GSText,
                 "STR_HQ_REMINDER missing — V1.12 lang port incomplete");

    // --- Sub-test 2: GSText constructor accepts 4 args ----------------
    t.Case("briefing_GSText_constructs");
    local threw = false;
    try {
        local body = GSText(GSText.STR_WARWORKS_BRIEFING,
                            2050, 60,
                            Config.hq_placement_reward,
                            Config.outpost_free_count);
    } catch (e) {
        threw = true;
        GSLog.Warning("briefing GSText constructor threw: " + e);
    }
    t.AssertTrue(!threw,
                 "GSText(STR_WARWORKS_BRIEFING, year, vict_pct, reward, " +
                 "free_count) must not throw");

    // --- Sub-test 3: reminder constructs with the reward --------------
    t.Case("reminder_GSText_constructs");
    threw = false;
    try {
        local body = GSText(GSText.STR_HQ_REMINDER,
                            Config.hq_placement_reward);
    } catch (e) {
        threw = true;
        GSLog.Warning("reminder GSText constructor threw: " + e);
    }
    t.AssertTrue(!threw,
                 "GSText(STR_HQ_REMINDER, reward) must not throw");
}
