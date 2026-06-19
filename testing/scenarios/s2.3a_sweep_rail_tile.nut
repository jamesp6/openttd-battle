/*
 * s2.3a_sweep_rail_tile.nut — Stage 2.3a Phase 2 (rail).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3a_tasks.md Phase 2.
 *
 * After ProcessForeignInfraSweep runs on the cross-co fixture (rail
 * row owned by A, territory flagged as B), the gap rail tiles between
 * the two stations must be CLEARED, A must be refunded (balance
 * delta > 0), and the per-company stats must record at least one
 * rail-class clear.
 *
 * Train is parked in the depot (auto_start = false), so:
 *   - Depot tile: REFUSED (vehicle in the way) — covered by
 *     s2.3a_sweep_depot.nut.
 *   - Station-A tiles: CAN-DO if the train hasn't moved onto them
 *     (it hasn't — still in depot).
 *   - Gap rail tiles: CAN-DO unconditionally.
 *
 * This scenario is rail-specific and only asserts the gap-tile
 * behaviour, keeping the cases independent.
 */
require("modgs.nut");
require("builder.nut");
require("sweep_fixture.nut");

function RunTests(t) {
	local fx = SweepFixtureSetup(t, false);
	if (fx == null) return;

	local gs = fx.gs;
	local A  = fx.A;
	local b  = fx.b;

	// Pre-sweep ground truth: gap tiles are rail, owned by A.
	local probe = b.track_middle;
	t.Case("pre_sweep_gap_is_rail");
	t.AssertTrue(GSRail.IsRailTile(probe), "gap tile is rail before sweep");
	t.Case("pre_sweep_gap_owned_by_A");
	t.AssertEq(GSTile.GetOwner(probe), A, "gap tile owned by A pre-sweep");

	local bal_before = GSCompany.GetBankBalance(A);

	gs.ProcessForeignInfraSweep();

	// Post-sweep: gap rail tile cleared.
	t.Case("gap_rail_tile_cleared");
	t.AssertTrue(!GSRail.IsRailTile(probe),
		"gap tile is no longer rail after sweep");

	// Balance went up by some positive amount (refund > 0). Strict ">"
	// rather than ">=" because gap-tile demolition always charges
	// something under owner mode, and the default refund multiplier
	// (5x) is strictly positive.
	local bal_after = GSCompany.GetBankBalance(A);
	t.Case("refund_credited_to_A");
	t.AssertTrue(bal_after > bal_before,
		"A's balance after sweep > before (before=" + bal_before +
		" after=" + bal_after + ")");

	// Stats present + rail-class clear count >= 1.
	t.Case("stats_recorded_for_A");
	t.AssertTrue(A in gs.last_sweep_stats,
		"last_sweep_stats has an entry for A");
	if (A in gs.last_sweep_stats) {
		local s = gs.last_sweep_stats[A];
		t.Case("stats_rail_clears_at_least_one");
		t.AssertTrue(s.rail >= 1,
			"at least one rail-class tile attempted (got s.rail=" +
			s.rail + ")");
		t.Case("stats_cleared_positive");
		t.AssertTrue(s.cleared >= 1,
			"at least one tile actually cleared (got s.cleared=" +
			s.cleared + ")");
		t.Case("stats_refunded_total_positive");
		// Refunded total > 0 confirms ChangeBankBalance fired. The
		// exact balance delta = refunded_total - sum_of_demo_costs
		// (refund multiplier > 1 means A nets positive, but the
		// engine ALSO debits A for the demolition itself before the
		// refund applies). Asserting just the positive direction.
		t.AssertTrue(s.refunded_total > 0,
			"stats.refunded_total > 0 (got " + s.refunded_total + ")");
	}
}
