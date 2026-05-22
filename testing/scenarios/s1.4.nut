/*
 * s1.4.nut — Stage 1.4 offense / Troops invariants.
 * Source: design/stage1.4_tasks.md + design/stage1.4_notes.md.
 *
 * Tests real mod code, no live state needed:
 *   - Offense config knobs (k = 0.1, altitude coefficients)
 *   - Offensive component = floor(k * sqrt(troops)) built from _isqrt,
 *     checked at the threshold boundaries the NewGRF window ladder uses
 *     (component n at troops >= 100*n^2)
 *   - Altitude multipliers gate on Materiel stockpile (re-confirmed for
 *     the Stage 1.4 wiring; coefficients now sourced from Config)
 *
 * GAP: the offensive component AND the "Materiel stockpile > 0" gate are
 * INLINE in MainGS::GatherOutposts, which iterates live industries and
 * polls GSCargoMonitor. The APPLIED radius, the one-month delay, and the
 * monthly Troops reset therefore need a funded-Outpost fixture savegame
 * (deferred — see testing/scripted-tests.md §6). The checks below lock
 * the formula building blocks + config inputs that those behaviours
 * depend on, and guard against the GS<->NewGRF ladder drifting out of
 * sync (design/stage1.4_notes.md "two-place duplication").
 */
require("modgs.nut");

// Mirror of the offensive-component expression in MainGS::GatherOutposts:
//   next_off = (Config.radius_offense_k * _isqrt(troops)).tointeger()
function _off_component(troops) {
	return (Config.radius_offense_k * _isqrt(troops)).tointeger();
}

function RunTests(t) {
	local gs = MainGS();

	// --- offense / altitude config knobs -----------------------------
	t.Case("offense_k_is_tenth");
	t.AssertEq(Config.radius_offense_k, 0.1, "radius_offense_k = 0.1");

	t.Case("defense_alt_coef_is_005");
	t.AssertEq(Config.defense_alt_coef, 0.05, "defense_alt_coef = 0.05");

	t.Case("offense_alt_coef_is_010");
	t.AssertEq(Config.offense_alt_coef, 0.10, "offense_alt_coef = 0.10");

	// --- offensive component ladder: floor(0.1 * sqrt(troops)) -------
	// Component increments to n at troops >= 100*n^2. These boundaries
	// MUST match the NewGRF threshold ladder in sw_outpost_more_text.
	t.Case("off_zero_below_100");
	t.AssertEq(_off_component(99), 0, "99 troops -> 0 tiles");

	t.Case("off_one_at_100");
	t.AssertEq(_off_component(100), 1, "100 troops -> +1 tile");

	t.Case("off_one_just_below_400");
	t.AssertEq(_off_component(399), 1, "399 troops -> +1 (not yet 2)");

	t.Case("off_two_at_400");
	t.AssertEq(_off_component(400), 2, "400 troops -> +2 tiles");

	t.Case("off_three_at_900");
	t.AssertEq(_off_component(900), 3, "900 troops -> +3 tiles");

	t.Case("off_five_at_2500");
	t.AssertEq(_off_component(2500), 5, "2500 troops -> +5 tiles");

	t.Case("off_zero_troops");
	t.AssertEq(_off_component(0), 0, "0 troops -> 0 tiles");

	// --- altitude multipliers gate on Materiel (not Troops) ----------
	t.Case("def_mult_gated_on_materiel");
	t.AssertEq(gs.DefenseAbsorptionMultiplier(10, 0), 1.0,
		"zero Materiel => multiplier 1.0 regardless of altitude");

	t.Case("off_mult_one_unit_unlocks");
	t.AssertEq(gs.OffensePulseMultiplier(5, 1),
		1.0 + Config.offense_alt_coef * 5,
		"a single Materiel unit unlocks the full pulse multiplier");

	t.Case("def_mult_uses_config_coef");
	t.AssertEq(gs.DefenseAbsorptionMultiplier(4, 500),
		1.0 + Config.defense_alt_coef * 4,
		"absorption multiplier = 1 + defense_alt_coef * altitude");
}
