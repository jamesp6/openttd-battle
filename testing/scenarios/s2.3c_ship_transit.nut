/*
 * s2.3c_ship_transit.nut — Stage 2.3c Phase 2 (ship in transit).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3c_tasks.md Phase 2.
 *
 * Asserts that a ship in transit on water is untouched by the sweep
 * (§S2-5 ship case 3: water is co-optable; in-transit ships carry no
 * foreign infra tile and are not tied to any foreign dock this pass).
 *
 * The ship's ORIGIN depot (now empty after the ship departs) is stamped
 * foreign so the company enters the main sweep branch and the ship
 * post-pass (_SweepTrappedShips) actually runs — with no foreign dock
 * recorded, it must be a clean no-op for the sailing ship.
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

	local b = SpikeBuilder(A, t, false);
	if (!b.BuildAll()) return;

	// --- carve a 6x3 canal -----------------------------------------------
	local water_nw = SweepFindFlatRect(b.base_x, b.base_y + 9, 6, 3, 30);
	t.Case("water_region_found");
	t.AssertTrue(water_nw != GSMap.TILE_INVALID, "flat 6x3 region for canal");
	if (water_nw == GSMap.TILE_INVALID) return;
	local sx = GSMap.GetTileX(water_nw);
	local sy = GSMap.GetTileY(water_nw);

	local canal_built = 0;
	{
		local cm = GSCompanyMode(A);
		for (local cx = 0; cx < 6; cx++) {
			for (local cy = 0; cy < 3; cy++) {
				if (GSMarine.BuildCanal(GSMap.GetTileIndex(sx + cx, sy + cy))) {
					canal_built++;
				}
			}
		}
	}
	t.Case("canal_built");
	t.AssertTrue(canal_built >= 12, "at least 12 of 18 canal tiles; got " + canal_built);

	local depot_a_tile  = GSMap.GetTileIndex(sx + 1, sy + 0);
	local depot_a_front = GSMap.GetTileIndex(sx + 1, sy + 1);
	local depot_b_tile  = GSMap.GetTileIndex(sx + 5, sy + 0);
	local depot_b_front = GSMap.GetTileIndex(sx + 5, sy + 1);
	local da_ok, db_ok;
	{
		local cm = GSCompanyMode(A);
		da_ok = GSMarine.BuildWaterDepot(depot_a_tile, depot_a_front);
		db_ok = GSMarine.BuildWaterDepot(depot_b_tile, depot_b_front);
	}
	t.Case("ship_depots_built");
	t.AssertTrue(da_ok && db_ok, "two ship depots built (a=" + da_ok +
		" b=" + db_ok + " err=" + GSError.GetLastError() + ")");
	if (!da_ok || !db_ok) return;

	local ship_engine = -1;
	foreach (e, _ in GSEngineList(GSVehicle.VT_WATER)) {
		if (!GSEngine.IsBuildable(e)) continue;
		ship_engine = e; break;
	}
	t.Case("ship_engine_resolved");
	t.AssertTrue(ship_engine != -1, "buildable ship engine");
	if (ship_engine == -1) return;

	local ship = -1;
	{
		local cm = GSCompanyMode(A);
		ship = GSVehicle.BuildVehicle(depot_a_tile, ship_engine);
		if (GSVehicle.IsValidVehicle(ship)) {
			GSOrder.AppendOrder(ship, depot_b_tile, GSOrder.OF_NONE);
			GSVehicle.StartStopVehicle(ship);
		}
	}
	t.Case("ship_built");
	t.AssertTrue(GSVehicle.IsValidVehicle(ship), "ship built + started");
	if (!GSVehicle.IsValidVehicle(ship)) return;

	// Wait until the ship leaves depot A (now in transit on water).
	local departed = false;
	for (local i = 0; i < 1200; i++) {
		if (!GSVehicle.IsStoppedInDepot(ship)) { departed = true; break; }
		GSController.Sleep(10);
	}
	t.Case("ship_in_transit");
	t.AssertTrue(departed, "ship departed depot A (in transit)");
	if (!departed) return;

	// Stamp the now-empty origin depot foreign so the company enters the
	// main sweep branch (so the ship post-pass runs). No dock is marked.
	SweepMarkTileForeign(gs, depot_a_tile, B);
	SweepMarkTileForeign(gs, depot_a_tile + GSMap.GetMapSizeX(), B);

	gs.ProcessForeignInfraSweep();

	t.Case("ship_untouched");
	t.AssertTrue(GSVehicle.IsValidVehicle(ship),
		"in-transit ship still valid after sweep");

	t.Case("ship_not_evicted");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].ships_evicted == 0 &&
		gs.last_sweep_stats[A].ships_sold == 0,
		"no ship eviction/sale for the in-transit ship (evicted=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].ships_evicted : "?") +
		" sold=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].ships_sold : "?") + ")");
}
