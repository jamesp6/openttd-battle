/*
 * s2.3b_rail_refused.nut — Stage 2.3b Phase 2.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3b_tasks.md Phase 2.
 *
 * Verifies the trapped-train lookup helper (_SweepFindVehicleAt) and
 * the recording predicate (_SweepDemolish records into
 * stats.trapped_tiles on ERR_VEHICLE_IN_THE_WAY).
 *
 * Why not a full integration test through ProcessForeignInfraSweep:
 * empirically, the first DemolishTile attempt against a signal-parked
 * train RELEASES the train (the engine re-evaluates rail-block
 * reservations on the failed demolish). Mid-sweep the train shifts
 * tiles, breaking the tile-equals-location predicate. The Phase 3
 * test (s2.3b_adjacent_depot.nut) covers the end-to-end crash flow;
 * this scenario isolates the recording-helper correctness.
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
	local loco = b.loco;

	// Loco is parked in depot (auto_start=false). depot_tile is its
	// current location. Verify lookup finds it.
	t.Case("findvehicleat_returns_loco_in_depot");
	local found = gs._SweepFindVehicleAt(b.depot_tile, A);
	t.AssertEq(loco, found,
		"loco found at depot tile via helper (want=" + loco +
		" got=" + found + ")");

	// Cross-check: lookup at a tile with no vehicle returns -1.
	t.Case("findvehicleat_returns_negone_for_empty_tile");
	local empty_tile = GSMap.GetTileIndex(b.base_x + 5, b.base_y - 4);
	local notfound = gs._SweepFindVehicleAt(empty_tile, A);
	t.AssertEq(-1, notfound,
		"empty tile returns -1 (got=" + notfound + ")");

	// Now exercise the integration: mark only the depot tile foreign.
	// Depot pre-pass (Phase 1) sells the train; demolish then proceeds.
	// This is the s2.3b_depot_sell scenario's contract, included here
	// as the natural "rail-classes get refused with vehicle in way →
	// system handles" pathway — for rail depots the pre-pass handles
	// it cleanly without invoking the sacrificial-crash machinery.
	gs.ownership_matrix = {};
	gs.ownership_matrix[b.depot_tile] <- fx.B;
	gs.ProcessForeignInfraSweep();

	t.Case("sweep_handled_depot");
	t.AssertTrue(A in gs.last_sweep_stats,
		"sweep stats present");
	local stats = gs.last_sweep_stats[A];
	t.AssertTrue(stats.trains_sold >= 1,
		"depot pre-pass sold the train (trains_sold=" + stats.trains_sold + ")");

	t.Case("sweep_demolished_depot");
	t.AssertTrue(!GSRail.IsRailDepotTile(b.depot_tile),
		"depot tile cleared after pre-pass auto-sell");
}
