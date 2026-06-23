/*
 * s2.3c_rv_transit.nut — Stage 2.3c-fix (#154 end-to-end eviction).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: backlog #154 + #D unified recall (playtest 2026-06-23).
 *
 * End-to-end: an RV driving on a foreign-territory road is detected by
 * the unified recall catch-all (_SweepRecallForeignVehicles), sent home
 * to its own depot (SendVehicleToDepot) and KEPT — no sale (design call
 * 2026-06-23: recall + keep). The road itself (co-optable) is untouched.
 *
 * Driving an RV out of a depot in the headless harness needs three
 * things, each of which silently fails otherwise (the RV just revs on
 * the depot tile, never advancing):
 *   1. The depot's front road must be EXPLICITLY connected back to the
 *      depot — GSRoad.BuildRoad(depot_front, depot_tile). BuildRoadDepot's
 *      auto-connect does not take here, leaving the depot isolated.
 *   2. The order destination must be reachable by THIS engine class — the
 *      stop is built to match the engine's bus/truck type (a truck cannot
 *      service a bus stop → no valid route → no egress).
 *   3. The depot hangs off a THROUGH (mid-row) road tile so the RV can
 *      turn either way on exit.
 *
 * This same egress fix exposed a production bug: the #154 RV post-pass
 * was gated on the company having foreign INFRA tiles, but an RV on a
 * co-optable road carries none — so it now runs for every non-grace
 * company (see sweep.nut ProcessForeignInfraSweep).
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

	// Fastest buildable RV engine (least pathological acceleration).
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

	// Through-road row on ry+1: (rx..rx+5). Depot hangs off a MIDDLE tile
	// (rx+2, ry) facing south onto the row, so its front (rx+2, ry+1) is a
	// THROUGH tile with road bits both east and west — the depot can
	// connect to it and the RV can turn either way on exit. (A depot
	// facing the road's END tile cannot connect: that tile only has a bit
	// facing away from the depot, so the RV oscillated in the depot.)
	local row_w       = GSMap.GetTileIndex(rx + 0, ry + 1);
	local row_e       = GSMap.GetTileIndex(rx + 5, ry + 1);
	local depot_tile  = GSMap.GetTileIndex(rx + 2, ry + 0);
	local depot_front = GSMap.GetTileIndex(rx + 2, ry + 1);
	local stop_tile   = GSMap.GetTileIndex(rx + 4, ry + 1);
	local stop_front  = GSMap.GetTileIndex(rx + 5, ry + 1);
	local road_mid    = GSMap.GetTileIndex(rx + 3, ry + 1);
	local road_ok, da_ok, stop_ok;
	{
		local cm = GSCompanyMode(A);
		GSRoad.SetCurrentRoadType(road_type);
		road_ok = GSRoad.BuildRoad(row_w, row_e);
		da_ok   = GSRoad.BuildRoadDepot(depot_tile, depot_front);
		// Explicitly forge the depot<->front connection. BuildRoadDepot's
		// auto-connect does not take in this scripted context, leaving the
		// depot isolated (the RV could not even reach its own front tile).
		GSRoad.BuildRoad(depot_front, depot_tile);
		stop_ok = GSRoad.BuildDriveThroughRoadStation(stop_tile, stop_front,
			rvtype, GSStation.STATION_NEW);
	}
	t.Case("road_present");
	t.AssertTrue(road_ok, "road built (err=" + GSError.GetLastError() + ")");
	t.AssertTrue(da_ok, "inline road depot built (err=" + GSError.GetLastError() + ")");
	t.AssertTrue(stop_ok, "drive-through stop built (err=" + GSError.GetLastError() + ")");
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

	// Gate: wait until the RV is on a plain mid-road tile (rx+1..rx+3).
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
	t.AssertTrue(rv_tile != GSMap.TILE_INVALID,
		"RV drove out onto a plain mid-road tile");
	if (rv_tile == GSMap.TILE_INVALID) return;

	// Stamp the RV's current plain-road tile foreign, sweep immediately
	// (no Sleep in between, so the RV stays on the marked tile).
	SweepMarkTileForeign(gs, rv_tile, B);
	gs.ProcessForeignInfraSweep();

	t.Case("road_not_a_candidate");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].detected == 0,
		"plain foreign road tile not a candidate; detected==0 (got=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].detected : "missing") + ")");

	t.Case("rv_recalled");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].recalled >= 1,
		"recalled >= 1 — RV sent home to its own depot (got=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].recalled : "missing") + ")");

	t.Case("rv_kept");
	t.AssertTrue(GSVehicle.IsValidVehicle(rv),
		"RV survives the sweep (recall + keep, not sold)");

	t.Case("rv_heading_to_depot");
	t.AssertTrue(GSOrder.IsGotoDepotOrder(rv, GSOrder.ORDER_CURRENT),
		"recalled RV's current order is goto-depot");

	t.Case("road_untouched");
	t.AssertTrue(GSRoad.IsRoadTile(road_mid), "foreign-marked road tile intact");
}
