/*
 * s2.3b_depot_sell.nut — Stage 2.3b Phase 1.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3b_tasks.md Phase 1.
 *
 * Asserts the depot pre-pass mechanism (§S2-5 step 1):
 *
 *   1. Train parked in foreign rail depot before sweep.
 *   2. ProcessForeignInfraSweep runs once.
 *   3. Train was sold (IsValidVehicle returns false on the original
 *      vid), trains_sold stats counter >= 1.
 *   4. Depot tile cleared (IsRailDepotTile false).
 *   5. Refund applied (refunded_total > 0; includes both the
 *      SellVehicle top-up and the depot demolish refund).
 */
require("modgs.nut");
require("builder.nut");
require("sweep_fixture.nut");

function RunTests(t) {
	local fx = SweepFixtureSetup(t, false);   // auto_start=false: train parked
	if (fx == null) return;

	local gs = fx.gs;
	local A  = fx.A;
	local b  = fx.b;

	local depot   = b.depot_tile;
	local loco    = b.loco;

	t.Case("pre_sweep_train_in_depot");
	t.AssertTrue(GSVehicle.IsStoppedInDepot(loco),
		"trapped train parked in depot pre-sweep");
	t.Case("pre_sweep_loco_valid");
	t.AssertTrue(GSVehicle.IsValidVehicle(loco),
		"loco vid is a valid vehicle pre-sweep");

	gs.ProcessForeignInfraSweep();

	// Train evacuated.
	t.Case("post_sweep_loco_sold");
	t.AssertTrue(!GSVehicle.IsValidVehicle(loco),
		"loco vid invalid post-sweep (SellVehicle ran)");

	// Stats counter incremented.
	t.Case("post_sweep_trains_sold_counter");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].trains_sold >= 1,
		"trains_sold counter >= 1 (got=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].trains_sold : "missing") +
		")");

	// Depot demolished.
	t.Case("post_sweep_depot_cleared");
	t.AssertTrue(!GSRail.IsRailDepotTile(depot),
		"depot tile cleared post-sweep");

	// Refund applied. Includes SellVehicle top-up (~scrap×multiplier)
	// AND the depot demolish refund (~demo_cost×multiplier).
	t.Case("post_sweep_refund_positive");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].refunded_total > 0,
		"refunded_total > 0 (got=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].refunded_total : "missing") +
		")");
}
