/*
 * s2.2_m2_rows.nut — Stage 2.2 Phase 2.
 * Source: design/stage2.2_tasks.md Phase 2; concept §S2-2.
 *
 * §S2-2 transition table (one Case per row):
 *
 *   | Previous | This-month claimants | New owner       |
 *   |----------|----------------------|-----------------|
 *   | neutral  | 0                    | neutral         |
 *   | neutral  | 1                    | that claimant   |
 *   | neutral  | > 1                  | random claimant |
 *   | owned X  | 0 (X active)         | X (sticky)      |
 *   | owned X  | 0 (X NOT active)     | neutral         |
 *   | owned X  | 1 (any Y)            | Y               |
 *   | owned X  | > 1 (X among them)   | X (sticky tie)  |
 *   | owned X  | > 1 (X not among)    | random claimant |
 *
 * Why this scenario is intentionally pure-logic, not real-game:
 *
 *   Each row is a discrete (prev, claimants, active_owners) tuple
 *   mapped to a single output owner. A real-game cycle composes
 *   MULTIPLE rows simultaneously (one per tile) — there is no way
 *   to drive one row in isolation through GatherOutposts +
 *   BuildPerCompanyClaims without staging an entire geometric
 *   configuration per row and decoding which tiles exercised which
 *   case after the fact. That loses per-row attribution: a green
 *   "ownership_matrix matches expected" pass cannot tell you WHICH
 *   row of §S2-2 fired correctly.
 *
 *   The integration angle — that ApplyM2Transitions works end-to-end
 *   inside the production monthly pipeline — IS covered real-game by:
 *     - s2.2_multi_co_matrix.nut (multi-company territory layout)
 *     - s2.2_audit.nut           (capture detection over real flips)
 *     - s2.0_real_marker_capture.nut + family (long-horizon real
 *       monthly cycles)
 *
 *   This file covers the rule-table directly so the §S2-2 contract
 *   has 1:1 evidence per row. Pair with the real-game scenarios for
 *   integration coverage; do not delete one without the other.
 */
require("modgs.nut");

function _at(x, y) { return GSMap.GetTileIndex(x, y); }

function RunTests(t) {
	local gs = MainGS();
	gs.outpost_owner    = {};
	gs.ownership_matrix = {};
	gs.human_company    = 0;

	local tile = _at(50, 50);

	// Row 1 — neutral + 0 claimants -> neutral.
	t.Case("neutral_zero");
	local r1 = gs.ApplyM2Transitions({}, {});
	t.AssertTrue(!(tile in r1), "empty claims + empty prev -> neutral");

	// Row 2 — neutral + 1 claimant -> that claimant.
	t.Case("neutral_one");
	local r2 = gs.ApplyM2Transitions({ [tile] = [4] }, {});
	t.AssertEq(r2[tile], 4, "single claimant 4 wins neutral tile");

	// Row 3 — neutral + > 1 claimants -> random claimant (RandRange).
	t.Case("neutral_many");
	local saw3 = false, saw7 = false;
	for (local i = 0; i < 20; i++) {
		local r = gs.ApplyM2Transitions({ [tile] = [3, 7] }, {});
		if (r[tile] == 3) saw3 = true;
		if (r[tile] == 7) saw7 = true;
		if (saw3 && saw7) break;
	}
	t.AssertTrue(saw3 && saw7,
		"both contestants win at least once over 20 trials (3=" + saw3 +
		" 7=" + saw7 + ")");

	// Row 4 — owned X + 0 claimants WITH active X -> X (sticky).
	t.Case("owned_zero_sticky");
	local sticky_tile = _at(60, 60);
	local active = { [5] = true };
	local r4 = gs.ApplyM2Transitions({}, { [sticky_tile] = 5 }, active);
	t.AssertEq(r4[sticky_tile], 5,
		"active owner 5 with 0 claimants keeps tile (sticky-while-active)");

	// Row 5 — owned X + 0 claimants without active X -> neutral.
	t.Case("owned_zero_inactive_reverts");
	local r5 = gs.ApplyM2Transitions({}, { [sticky_tile] = 5 }, {});
	t.AssertTrue(!(sticky_tile in r5),
		"inactive owner 5 with 0 claimants -> tile reverts to neutral");

	// Row 6 — owned X + 1 (any Y) -> Y.
	t.Case("owned_one");
	local cap_tile = _at(70, 70);
	local r6 = gs.ApplyM2Transitions({ [cap_tile] = [9] }, { [cap_tile] = 2 });
	t.AssertEq(r6[cap_tile], 9, "owned 2 + sole claimant 9 -> 9 captures");

	// Row 7 — owned X + > 1 claimants (X among them) -> X (sticky tie).
	t.Case("owned_many_sticky_tie");
	local many_tile = _at(80, 80);
	local r7 = gs.ApplyM2Transitions(
		{ [many_tile] = [3, 8] }, { [many_tile] = 3 });
	t.AssertEq(r7[many_tile], 3,
		"prev owner 3 wins tie when also claiming (no RNG)");

	// Row 8 — owned X + > 1 claimants (X not among) -> random claimant.
	t.Case("owned_many_random");
	local rng_tile = _at(90, 90);
	local saw_a = false, saw_b = false;
	for (local i = 0; i < 20; i++) {
		local r = gs.ApplyM2Transitions(
			{ [rng_tile] = [3, 8] }, { [rng_tile] = 5 });
		if (r[rng_tile] == 3) saw_a = true;
		if (r[rng_tile] == 8) saw_b = true;
		if (saw_a && saw_b) break;
	}
	t.AssertTrue(saw_a && saw_b,
		"prev 5 not in claimants -> RNG picks across [3, 8]");
}
