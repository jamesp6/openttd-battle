/*
 * s2.3a_grace_skip.nut — Stage 2.3a Phase 3.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3a_tasks.md Phase 3.
 *
 * Asserts the per-company grace skip:
 *   Pass 1 — A's company_founding is pinned to "today" (in-grace).
 *            sweep runs but logs A's slot as in_grace; rail row
 *            survives.
 *   Pass 2 — bump A's company_founding to far past
 *            (Config.grace_months + extra); sweep clears rail row.
 */
require("modgs.nut");
require("builder.nut");
require("sweep_fixture.nut");

function RunTests(t) {
	local fx = SweepFixtureSetup(t, false);
	if (fx == null) return;

	local gs = fx.gs;
	local A  = fx.A;
	local B  = fx.B;
	local b  = fx.b;

	// Override: pin A's founding to "today" so A is in grace.
	gs.company_founding[A] = GSDate.GetCurrentDate();
	// B stays old so its slot is processed (but it has no engine tiles).

	// Confirm grace prerequisite.
	t.Case("A_in_grace_pre_sweep");
	t.AssertTrue(gs.InGracePeriod(A),
		"A is in grace after company_founding pinned to today");

	local probe = b.track_middle;
	t.Case("pre_sweep_gap_is_rail");
	t.AssertTrue(GSRail.IsRailTile(probe), "gap tile is rail pre-sweep");

	gs.ProcessForeignInfraSweep();

	// Pass 1: A skipped → rail row survives.
	t.Case("pass1_gap_rail_preserved_under_grace");
	t.AssertTrue(GSRail.IsRailTile(probe),
		"gap rail tile survives sweep while A is in grace");

	t.Case("pass1_stats_A_in_grace_flag_set");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].in_grace == true,
		"last_sweep_stats[A].in_grace == true under grace pass");

	t.Case("pass1_stats_A_cleared_zero");
	t.AssertEq(gs.last_sweep_stats[A].cleared, 0,
		"no tiles cleared under grace pass");

	// Bump A out of grace.
	gs.company_founding[A] = GSDate.GetCurrentDate() - 365 * 10;
	t.Case("A_out_of_grace_post_bump");
	t.AssertTrue(!gs.InGracePeriod(A),
		"A is OUT of grace after company_founding rewound");

	gs.ProcessForeignInfraSweep();

	// Pass 2: A no longer in grace → rail row swept.
	t.Case("pass2_gap_rail_cleared_post_grace");
	t.AssertTrue(!GSRail.IsRailTile(probe),
		"gap rail tile cleared after grace lifted");

	t.Case("pass2_stats_in_grace_flag_false");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].in_grace == false,
		"last_sweep_stats[A].in_grace == false on second pass");
}
