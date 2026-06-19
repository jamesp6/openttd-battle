/*
 * s2.3a_sweep_depot.nut — Stage 2.3a Phase 2 (rail depot).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3a_tasks.md Phase 2 + 2.3b Phase 1.
 *
 * History: originally a TWO-PASS scenario (pass 1: depot refused due to
 * trapped train; pass 2: manual SellVehicle then depot cleared). After
 * Stage 2.3b Phase 1 landed (2026-06-20), depot pre-pass now sells the
 * trapped train automatically inside ProcessForeignInfraSweep, so the
 * depot clears in ONE pass. This scenario was simplified accordingly;
 * the trains_sold counter assertion lives in s2.3b_depot_sell.nut.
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

	local depot = b.depot_tile;
	t.Case("pre_sweep_depot_is_rail_depot");
	t.AssertTrue(GSRail.IsRailDepotTile(depot),
		"depot tile is rail-depot before sweep");
	t.Case("pre_sweep_train_in_depot");
	t.AssertTrue(GSVehicle.IsStoppedInDepot(b.loco),
		"trapped train parked in depot at pass 1");

	// Single pass: 2.3b's depot pre-pass auto-sells the train, then
	// 2.3a's per-tile sweep demolishes the now-empty depot.
	gs.ProcessForeignInfraSweep();

	t.Case("pass1_depot_cleared");
	t.AssertTrue(!GSRail.IsRailDepotTile(depot),
		"depot tile cleared on pass 1 (2.3b auto-sell + 2.3a demolish)");

	t.Case("pass1_stats_depot_class_recorded");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].depot >= 1,
		"depot-class sweep recorded (s.depot=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].depot : "missing") +
		")");
}
