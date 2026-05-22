/*
 * s1.1.nut — Stage 1.1 label invariants.
 * Source: design/stage1.1_tasks.md (per-Outpost "<Colour>-<N>" labels).
 *
 * Tests real mod functions, no live state needed:
 *   - MainGS::ColourName       (company-colour id -> readable name)
 *   - MainGS::NextLabelNumber  (per-company counter, never reuses)
 *
 * NOTE: sprite-state, sign placement, and border NewGRF-object tests
 * from stage1.1_tasks.md are NOT here — they are either visual (not
 * GS-observable) or need a funded Outpost (fixture savegame, deferred).
 * See testing/scripted-tests.md §6.
 */
require("modgs.nut");

function RunTests(t) {
	local gs = MainGS();

	// --- ColourName: order matches COLOUR_* in script_company.hpp ----
	t.Case("colour_red_is_index_4");
	t.AssertEq(gs.ColourName(4), "Red", "colour id 4 = Red");

	t.Case("colour_darkblue_is_index_0");
	t.AssertEq(gs.ColourName(0), "DarkBlue", "colour id 0 = DarkBlue");

	t.Case("colour_white_is_index_15");
	t.AssertEq(gs.ColourName(15), "White", "colour id 15 = White");

	t.Case("colour_out_of_range_unknown");
	t.AssertEq(gs.ColourName(99), "Unknown", "out-of-range id = Unknown");

	// --- NextLabelNumber: starts at 1, increments, never reuses ------
	gs.company_label_counter = {};   // ensure clean counter table

	t.Case("label_first_is_one");
	t.AssertEq(gs.NextLabelNumber(0), 1, "first label for company 0 = 1");

	t.Case("label_second_is_two");
	t.AssertEq(gs.NextLabelNumber(0), 2, "second label for company 0 = 2");

	// --- counters are independent per company ------------------------
	t.Case("label_other_company_independent");
	t.AssertEq(gs.NextLabelNumber(1), 1, "company 1 starts its own at 1");

	t.Case("label_no_reuse_after_advance");
	gs.NextLabelNumber(0);            // -> 3
	t.AssertEq(gs.NextLabelNumber(0), 4,
		"counter never decrements; next is 4 not a reused value");
}
