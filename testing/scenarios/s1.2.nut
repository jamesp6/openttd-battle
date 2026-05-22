/*
 * s1.2.nut — Stage 1.2 continuous-radius invariants.
 * Source: design/stage1.2_tasks.md (continuous territory radius, defense
 * cap, altitude bonus, dormant altitude multipliers).
 *
 * Tests real mod code, no live state needed:
 *   - Config constants the radius formula depends on
 *   - MainGS::DefenseAbsorptionMultiplier / OffensePulseMultiplier (dormant)
 *   - _isqrt (integer sqrt used by the offensive component)
 *
 * GAP: the defensive-component formula
 *     def_component = floor(20 * min(1, stockpile / (P * cap)))
 * is INLINE in MainGS::GatherOutposts, not a standalone function, and
 * GatherOutposts iterates live industries. It cannot be unit-tested
 * without either (a) extracting it into a pure helper, or (b) a fixture
 * savegame with a stocked Outpost. Flagged in testing/scripted-tests.md
 * §6/§9. The config-constant checks below lock the formula's inputs in
 * the meantime.
 */
require("modgs.nut");

function RunTests(t) {
	local gs = MainGS();

	// --- Config inputs to the radius formula -------------------------
	t.Case("defense_cap_is_1000");
	t.AssertEq(Config.defense_cap_units, 1000, "defense stockpile cap");

	t.Case("plateau_P_is_quarter");
	t.AssertEq(Config.radius_plateau_P, 0.25, "radius plateau threshold P");

	t.Case("max_radius_is_20");
	t.AssertEq(Config.territory_radius, 20, "max defensive radius");

	// --- DefenseAbsorptionMultiplier = 1 + 0.05*alt (stockpile>0) ----
	t.Case("def_mult_starved_is_unity");
	t.AssertEq(gs.DefenseAbsorptionMultiplier(5, 0), 1.0,
		"zero stockpile => no altitude reward");

	t.Case("def_mult_alt3_stocked");
	t.AssertEq(gs.DefenseAbsorptionMultiplier(3, 500),
		1.0 + 0.05 * 3, "1 + 0.05*alt at altitude 3");

	// --- OffensePulseMultiplier = 1 + 0.10*alt (stockpile>0) ---------
	t.Case("off_mult_starved_is_unity");
	t.AssertEq(gs.OffensePulseMultiplier(4, 0), 1.0,
		"zero stockpile => no altitude reward");

	t.Case("off_mult_alt2_stocked");
	t.AssertEq(gs.OffensePulseMultiplier(2, 500),
		1.0 + 0.10 * 2, "1 + 0.10*alt at altitude 2");

	// --- _isqrt: floor(sqrt(n)), offensive component basis -----------
	t.Case("isqrt_perfect_square");
	t.AssertEq(_isqrt(100), 10, "isqrt(100)=10");

	t.Case("isqrt_floor");
	t.AssertEq(_isqrt(99), 9, "isqrt(99)=9 (floor)");

	t.Case("isqrt_zero");
	t.AssertEq(_isqrt(0), 0, "isqrt(0)=0");
}
