/*
 * s2.3c_rv_depot_build.nut — Stage 2.3c-fix (round 4: rescue depot).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: playtest 2026-06-23 ("some buses were unable to find a depot").
 *
 * When the unified recall catch-all cannot SendVehicleToDepot an RV (the
 * company owns no reachable road depot), it builds one next to the bus
 * and recalls it. This drives an RV onto a road, DEMOLISHES its only
 * (birth) road depot to strand it, marks its tile foreign, runs the
 * sweep, and asserts a rescue depot was built, the RV was recalled and
 * KEPT, and it is now heading to a depot.
 *
 * Re-uses the s2.3c_rv_transit egress recipe (explicit depot<->front
 * link, engine-matched stop, through-tile depot — see those notes).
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

	local road_nw = SweepFindFlatRect(b.base_x - 16, b.base_y - 8, 7, 2, 30);
	t.Case("road_region_found");
	t.AssertTrue(road_nw != GSMap.TILE_INVALID, "flat 7x2 region for road");
	if (road_nw == GSMap.TILE_INVALID) return;
	local rx = GSMap.GetTileX(road_nw);
	local ry = GSMap.GetTileY(road_nw);

	local rv_engine = -1;
	local best_speed = -1;
	foreach (e, _ in GSEngineList(GSVehicle.VT_ROAD)) {
		if (!GSEngine.IsBuildable(e)) continue;
		local spd = GSEngine.GetMaxSpeed(e);
		if (spd > best_speed) { best_speed = spd; rv_engine = e; }
	}
	t.Case("rv_engine_resolved");
	t.AssertTrue(rv_engine != -1, "buildable VT_ROAD engine");
	if (rv_engine == -1) return;
	local road_type = GSEngine.GetRoadType(rv_engine);
	local rvtype = GSRoad.GetRoadVehicleTypeForCargo(GSEngine.GetCargoType(rv_engine));

	local row_w       = GSMap.GetTileIndex(rx + 0, ry + 1);
	local row_e       = GSMap.GetTileIndex(rx + 5, ry + 1);
	local depot_tile  = GSMap.GetTileIndex(rx + 2, ry + 0);
	local depot_front = GSMap.GetTileIndex(rx + 2, ry + 1);
	local stop_tile   = GSMap.GetTileIndex(rx + 4, ry + 1);
	local stop_front  = GSMap.GetTileIndex(rx + 5, ry + 1);
	local road_ok, da_ok, stop_ok;
	{
		local cm = GSCompanyMode(A);
		GSRoad.SetCurrentRoadType(road_type);
		road_ok = GSRoad.BuildRoad(row_w, row_e);
		da_ok   = GSRoad.BuildRoadDepot(depot_tile, depot_front);
		GSRoad.BuildRoad(depot_front, depot_tile);
		stop_ok = GSRoad.BuildDriveThroughRoadStation(stop_tile, stop_front,
			rvtype, GSStation.STATION_NEW);
	}
	t.Case("fixture_built");
	t.AssertTrue(road_ok && da_ok && stop_ok, "road + depot + stop built");
	if (!da_ok || !stop_ok) return;

	local rv = -1;
	{
		local cm = GSCompanyMode(A);
		rv = GSVehicle.BuildVehicle(depot_tile, rv_engine);
		if (GSVehicle.IsValidVehicle(rv)) {
			GSOrder.AppendOrder(rv, stop_tile, GSOrder.OF_NONE);
			GSVehicle.StartStopVehicle(rv);
		}
	}
	t.Case("rv_built");
	t.AssertTrue(GSVehicle.IsValidVehicle(rv), "RV built + started");
	if (!GSVehicle.IsValidVehicle(rv)) return;

	local mid_tiles = {};
	for (local x = rx + 1; x <= rx + 3; x++) {
		mid_tiles[GSMap.GetTileIndex(x, ry + 1)] <- true;
	}
	local rv_tile = GSMap.TILE_INVALID;
	for (local i = 0; i < 3000; i++) {
		local lc = GSVehicle.GetLocation(rv);
		if (!GSVehicle.IsInDepot(rv) && (lc in mid_tiles)) { rv_tile = lc; break; }
		GSController.Sleep(5);
	}
	t.Case("rv_on_mid_road");
	t.AssertTrue(rv_tile != GSMap.TILE_INVALID, "RV drove out onto the road");
	if (rv_tile == GSMap.TILE_INVALID) return;

	// Strand the RV: demolish its only (birth) road depot. Company A now
	// owns no road depot, so SendVehicleToDepot will fail and the rescue
	// path must build a fresh depot.
	{
		local cm = GSCompanyMode(A);
		GSTile.DemolishTile(depot_tile);
	}
	t.Case("birth_depot_removed");
	t.AssertTrue(!GSRoad.IsRoadDepotTile(depot_tile),
		"birth depot demolished (RV now has no reachable depot)");

	// Mark the RV's tile foreign + sweep. Recall fails → rescue depot.
	SweepMarkTileForeign(gs, rv_tile, B);
	gs.ProcessForeignInfraSweep();

	t.Case("rescue_depot_built");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].depots_built >= 1,
		"a rescue road depot was built (depots_built>=1, got=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].depots_built : "missing") + ")");

	t.Case("rv_recalled");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].recalled >= 1,
		"RV recalled into the rescue depot (recalled>=1, got=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].recalled : "missing") + ")");

	t.Case("rv_kept");
	t.AssertTrue(GSVehicle.IsValidVehicle(rv), "RV survives (recall + keep)");

	t.Case("rv_heading_to_depot");
	t.AssertTrue(GSOrder.IsGotoDepotOrder(rv, GSOrder.ORDER_CURRENT),
		"recalled RV's current order is goto-depot");
}
