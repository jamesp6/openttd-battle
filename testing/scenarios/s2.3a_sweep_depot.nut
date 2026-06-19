/*
 * s2.3a_sweep_depot.nut — Stage 2.3a Phase 2 (rail depot).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3a_tasks.md Phase 2.
 *
 * Two-pass assertion:
 *
 *   Pass 1 — train parked in depot. The depot tile demolition REFUSES
 *            with ERR_VEHICLE_IN_THE_WAY (verified by 2.1 phase2a).
 *            The sweep records the refusal in stats.refused.
 *
 *   Pass 2 — sell the trapped train (puppet A, SellVehicle), re-run
 *            the sweep, depot tile now CLEARED.
 *
 * This is the 2.3a slice of §S2-5 step 1 (sell-then-demolish for
 * trains in foreign rail depots). 2.3b will add the depot-found-train
 * detection + automatic sell. For 2.3a we sell manually in the test
 * to verify the unblocked path works.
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

	// Pass 1: sweep with vehicle blocking.
	gs.ProcessForeignInfraSweep();

	t.Case("pass1_depot_still_present");
	t.AssertTrue(GSRail.IsRailDepotTile(depot),
		"depot tile survives pass 1 (vehicle in the way)");

	t.Case("pass1_stats_refused_at_least_one");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].refused >= 1,
		"at least one tile refused under vehicle-block (s.refused=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].refused : "missing") +
		")");

	// Sell the train under A's mode — 2.3b will automate this step, for
	// 2.3a we just confirm pass 2 unblocks.
	local sell_ok;
	{
		local cm = GSCompanyMode(A);
		sell_ok = GSVehicle.SellVehicle(b.loco);
	}
	t.Case("manual_train_sell_ok");
	t.AssertTrue(sell_ok, "trapped train sold under puppet=A");

	// Re-mark the rail row foreign in case earlier sweep cleared
	// adjacent rail tiles (and any defensive owner re-check stripped
	// matrix entries on now-cleared tiles).
	SweepMarkRailRowForeign(gs, b, fx.B);

	// Pass 2: sweep again.
	gs.ProcessForeignInfraSweep();

	t.Case("pass2_depot_cleared");
	t.AssertTrue(!GSRail.IsRailDepotTile(depot),
		"depot tile cleared on second sweep pass after train sold");

	t.Case("pass2_stats_depot_class_recorded");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].depot >= 1,
		"depot-class sweep recorded on pass 2 (s.depot=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].depot : "missing") +
		")");
}
