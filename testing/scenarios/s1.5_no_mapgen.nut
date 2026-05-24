/*
 * s1.5_no_mapgen.nut — Stage 1.5 hand-placed-only invariant.
 * @requires-grf   (runner loads warworks.grf so the mod industries exist)
 *
 * §11 lock: the Warworks industries (Munitions Works, Barracks) are
 * hand-placed only — prob_map_gen = 0. They must NEVER appear from world
 * generation; they exist only where the GS pre-places them or a player
 * funds them.
 *
 * This scenario scans a freshly generated map (the runner's own GS does
 * NOT run the Warworks placement pass) and asserts ZERO Munitions Works
 * and ZERO Barracks. Any result is a failure — it would mean prob_map_gen
 * regressed and the industries are leaking into world-gen.
 */
require("modgs.nut");

function _count_of_type(type_id) {
	if (type_id == -1) return 0;
	local n = 0;
	foreach (iid, _ in GSIndustryList()) {
		if (GSIndustry.GetIndustryType(iid) == type_id) n++;
	}
	return n;
}

function RunTests(t) {
	local gs = MainGS();

	local mw = gs.FindIndustryTypeByName("Munitions Works");
	local bk = gs.FindIndustryTypeByName("Barracks");

	// Types must exist (grf loaded) — otherwise the zero-count below would
	// pass vacuously and hide a regression.
	t.Case("muni_type_resolves");
	t.AssertNeq(mw, -1, "Munitions Works industry type exists (grf loaded)");
	t.Case("barracks_type_resolves");
	t.AssertNeq(bk, -1, "Barracks industry type exists");

	// The actual invariant: none on a freshly generated map.
	t.Case("no_muniworks_from_mapgen");
	t.AssertEq(_count_of_type(mw), 0,
		"no Munitions Works spawned by world-gen (prob_map_gen must be 0)");
	t.Case("no_barracks_from_mapgen");
	t.AssertEq(_count_of_type(bk), 0,
		"no Barracks spawned by world-gen (prob_map_gen must be 0)");
}
