/*
 * s2.2b_hq_reward_bumped.nut
 *
 * Backlog #120 — V1.12 port. Config.hq_placement_reward bumped
 * 500_000 → 600_000 to compensate for the engine fund cost now
 * visible on the Outpost dialog (see #90).
 *
 * Pure config-level assertion; no GS state setup needed.
 */
require("modgs.nut");

function RunTests(t) {
    t.Case("hq_placement_reward_is_600k");
    t.AssertEq(Config.hq_placement_reward, 600000,
               "Config.hq_placement_reward must be 600_000 (V1.12 bump)");
}
