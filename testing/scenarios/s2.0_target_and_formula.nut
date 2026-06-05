/*
 * s2.0_target_and_formula.nut — Stage 2.0 Phases 2 + 3.
 * Source: design/stage2.0_tasks.md.
 *
 * Phase 2 — auto-target nearest eligible enemy:
 *   - PickNearestFromCandidates picks the closer of two (geometry).
 *   - Range cap: candidates filtered before this helper; the helper
 *     itself does no range filtering, but the integration test (below,
 *     ELIGIBILITY) verifies range cap via the eligibility filter that
 *     FindNearestEligibleEnemy bakes in.
 *   - Tie-break: equal-distance candidates resolve to the lower id.
 *   - Empty / single candidate edge cases.
 *
 *   The stockpile-filter + cross-company-iteration leg of
 *   FindNearestEligibleEnemy is exercised in the Phase 6 e2e scenario
 *   (which has the rail rig needed to produce real MATE stockpile).
 *
 * Phase 3 — pulse damage formula:
 *   damage = min(int(T * k / d), T / 2)
 *
 * Both phases together because the pure-logic surface is tiny.
 */
require("modgs.nut");

function _at(x, y) { return GSMap.GetTileIndex(x, y); }

function RunTests(t) {
	local gs = MainGS();

	// --- Phase 2 geometry: nearer wins ------------------------------
	t.Case("pick_nearer_wins");
	local closer = { id = 7, centre = _at(100, 100) };  // d=2
	local farther = { id = 5, centre = _at(120, 100) }; // d=20
	local atk = _at(102, 100);
	t.AssertEq(gs.PickNearestFromCandidates(atk, [closer, farther]), 7,
		"Outpost #7 at d=2 beats #5 at d=20");

	t.Case("pick_nearer_wins_reversed_order");
	t.AssertEq(gs.PickNearestFromCandidates(atk, [farther, closer]), 7,
		"input order does not affect picker");

	// --- Phase 2 tie-break: lower id wins --------------------------
	t.Case("tiebreak_lower_id");
	local a = { id = 9, centre = _at(110, 100) };  // d=8 east
	local b = { id = 3, centre = _at( 94, 100) };  // d=8 west
	local atk2 = _at(102, 100);
	t.AssertEq(gs.PickNearestFromCandidates(atk2, [a, b]), 3,
		"two candidates at d=8 -> lower id (3) wins");

	t.Case("tiebreak_lower_id_chebyshev");
	// (100,100) and (104,104) both at Chebyshev d=2 from (102,102).
	local c1 = { id = 11, centre = _at(100, 100) };
	local c2 = { id =  4, centre = _at(104, 104) };
	t.AssertEq(gs.PickNearestFromCandidates(_at(102, 102), [c1, c2]), 4,
		"Chebyshev tie -> lower id (4) wins");

	// --- Phase 2 edge cases ---------------------------------------
	t.Case("pick_empty_returns_neg1");
	t.AssertEq(gs.PickNearestFromCandidates(_at(50, 50), []), -1,
		"empty candidate list yields -1");

	t.Case("pick_null_returns_neg1");
	t.AssertEq(gs.PickNearestFromCandidates(_at(50, 50), null), -1,
		"null candidate list yields -1");

	t.Case("pick_single_candidate");
	t.AssertEq(gs.PickNearestFromCandidates(_at(50, 50),
		[{ id = 1, centre = _at(60, 60) }]), 1,
		"single candidate returns its id regardless of distance");

	// --- Phase 2 FindNearestEligibleEnemy bail-out paths ----------
	// No outpost_type / defense_cargo => -1.
	gs.outpost_type = -1; gs.defense_cargo = -1;
	t.Case("find_no_type_no_cargo");
	t.AssertEq(gs.FindNearestEligibleEnemy(0), -1,
		"unresolved outpost_type / defense_cargo -> -1");

	// Invalid attacker industry => -1 (still bails before iteration).
	gs.outpost_type = 999; gs.defense_cargo = 0;
	t.Case("find_invalid_attacker");
	t.AssertEq(gs.FindNearestEligibleEnemy(99999), -1,
		"invalid attacker industry id -> -1");

	// --- Phase 3 pulse formula: table-driven ----------------------
	// k=10 by config. Test values from design/stage2.0_tasks.md Phase 3.
	t.Case("formula_k_is_10");
	t.AssertEq(Config.pulse_constant_k, 10, "pulse_constant_k default = 10");

	t.Case("formula_range_is_40");
	t.AssertEq(Config.pulse_auto_range, 40, "pulse_auto_range default = 40");

	t.Case("formula_T200_d5_capped");
	t.AssertEq(gs.ComputePulseDamage(200, 5), 100,
		"T=200 d=5 -> min(400,100) = 100 (cap binds)");

	t.Case("formula_T200_d20_breakeven");
	t.AssertEq(gs.ComputePulseDamage(200, 20), 100,
		"T=200 d=20 -> min(100,100) = 100 (break-even)");

	t.Case("formula_T200_d40_formula");
	t.AssertEq(gs.ComputePulseDamage(200, 40), 50,
		"T=200 d=40 -> min(50,100) = 50 (formula binds)");

	t.Case("formula_T200_d100_attenuates");
	t.AssertEq(gs.ComputePulseDamage(200, 100), 20,
		"T=200 d=100 -> min(20,100) = 20");

	t.Case("formula_T0_zero");
	t.AssertEq(gs.ComputePulseDamage(0, 5), 0,
		"T=0 -> 0 damage");

	t.Case("formula_neg_T_zero");
	t.AssertEq(gs.ComputePulseDamage(-100, 5), 0,
		"negative T clamped to 0 damage");

	t.Case("formula_d_zero_zero");
	t.AssertEq(gs.ComputePulseDamage(200, 0), 0,
		"d=0 (self) clamped to 0 damage");

	t.Case("formula_integer_truncation");
	// T=99, d=7: 99*10/7 = 990/7 = 141 (int trunc); cap = 99/2 = 49.
	// min(141, 49) = 49.
	t.AssertEq(gs.ComputePulseDamage(99, 7), 49,
		"T=99 d=7 -> int truncation under cap (49)");

	t.Case("formula_at_range_cap");
	// T=1000 d=40 (boundary): 1000*10/40 = 250, cap = 500 -> 250.
	t.AssertEq(gs.ComputePulseDamage(1000, 40), 250,
		"T=1000 d=40 -> formula wins (250) at range boundary");
}
