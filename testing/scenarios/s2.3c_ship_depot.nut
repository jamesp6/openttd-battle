/*
 * s2.3c_ship_depot.nut — Stage 2.3c Phase 1.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3c_tasks.md Phase 1.
 *
 * Asserts the ship-depot pre-pass (§S2-5 ship step 1):
 *   1. Ship parked in a foreign ship depot before the sweep.
 *   2. ProcessForeignInfraSweep runs once.
 *   3. Ship sold (vid invalid), ships_sold counter >= 1.
 *   4. Depot tile cleared (IsWaterDepotTile false).
 *   5. Refund applied (refunded_total > 0).
 *
 * Fixture: a small canal carved in scratch flat land south of the
 * SpikeBuilder rig, a water depot on it, a ship built in the depot
 * (parked). The two depot tiles are stamped B-owned in ownership_matrix
 * so they read as foreign infrastructure from A's perspective.
 */
require("modgs.nut");
require("builder.nut");
require("sweep_fixture.nut");

function RunTests(t) {
	local env = SweepBareGS(t);
	if (env == null) return;
	local gs = env.gs;
	local A  = env.A;
	local B  = env.B;

	// SpikeBuilder anchors us near map centre and gives a stable origin
	// for the scratch search; we only use it for geometry, not the rail
	// rig itself.
	local b = SpikeBuilder(A, t, false);
	if (!b.BuildAll()) return;

	local mx = GSMap.GetMapSizeX();

	// --- carve a 3x3 canal in flat scratch land --------------------------
	local water_nw = SweepFindFlatRect(b.base_x, b.base_y + 9, 3, 3, 30);
	t.Case("water_region_found");
	t.AssertTrue(water_nw != GSMap.TILE_INVALID, "flat 3x3 region for canal");
	if (water_nw == GSMap.TILE_INVALID) return;
	local sx = GSMap.GetTileX(water_nw);
	local sy = GSMap.GetTileY(water_nw);

	local canal_built = 0;
	{
		local cm = GSCompanyMode(A);
		for (local cx = 0; cx < 3; cx++) {
			for (local cy = 0; cy < 3; cy++) {
				if (GSMarine.BuildCanal(GSMap.GetTileIndex(sx + cx, sy + cy))) {
					canal_built++;
				}
			}
		}
	}
	t.Case("canal_built");
	t.AssertTrue(canal_built >= 6, "at least 6 of 9 canal tiles; got " + canal_built);

	// --- water depot on the canal (1x2 towards +Y) -----------------------
	local depot_tile  = GSMap.GetTileIndex(sx + 1, sy + 0);
	local depot_front = GSMap.GetTileIndex(sx + 1, sy + 1);
	local depot_ok;
	{
		local cm = GSCompanyMode(A);
		depot_ok = GSMarine.BuildWaterDepot(depot_tile, depot_front);
	}
	t.Case("ship_depot_built");
	t.AssertTrue(depot_ok, "water depot at (" + (sx + 1) + "," + sy +
		"): err=" + GSError.GetLastError() + " (" +
		GSError.GetLastErrorString() + ")");
	if (!depot_ok) return;

	// --- build a ship in the depot (parked, no order) --------------------
	local ship_engine = -1;
	foreach (e, _ in GSEngineList(GSVehicle.VT_WATER)) {
		if (!GSEngine.IsBuildable(e)) continue;
		ship_engine = e; break;
	}
	t.Case("ship_engine_resolved");
	t.AssertTrue(ship_engine != -1, "found a buildable ship engine");
	if (ship_engine == -1) return;

	local ship = -1;
	{
		local cm = GSCompanyMode(A);
		ship = GSVehicle.BuildVehicle(depot_tile, ship_engine);
	}
	GSController.Sleep(10);
	t.Case("ship_built");
	t.AssertTrue(GSVehicle.IsValidVehicle(ship),
		"ship built in depot: err=" + GSError.GetLastError());
	if (!GSVehicle.IsValidVehicle(ship)) return;

	t.Case("ship_parked_pre_sweep");
	t.AssertTrue(GSVehicle.IsStoppedInDepot(ship),
		"ship stopped in depot pre-sweep");

	// --- stamp both depot tiles as B-owned territory ---------------------
	SweepMarkTileForeign(gs, depot_tile, B);
	SweepMarkTileForeign(gs, depot_tile + mx, B);

	// --- run the sweep ---------------------------------------------------
	gs.ProcessForeignInfraSweep();

	t.Case("post_sweep_ship_sold");
	t.AssertTrue(!GSVehicle.IsValidVehicle(ship),
		"ship vid invalid post-sweep (SellVehicle ran)");

	t.Case("post_sweep_ships_sold_counter");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].ships_sold >= 1,
		"ships_sold >= 1 (got=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].ships_sold : "missing") +
		")");

	t.Case("post_sweep_depot_cleared");
	t.AssertTrue(!GSMarine.IsWaterDepotTile(depot_tile),
		"ship depot tile cleared post-sweep");

	t.Case("post_sweep_refund_positive");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].refunded_total > 0,
		"refunded_total > 0 (got=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].refunded_total : "missing") +
		")");
}
