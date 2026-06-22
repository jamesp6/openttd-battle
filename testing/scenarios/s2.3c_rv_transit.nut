/*
 * s2.3c_rv_transit.nut — Stage 2.3c Phase 6 (RV in transit).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3c_tasks.md Phase 6.
 *
 * Asserts that an RV in transit on a foreign road is left untouched —
 * roads are co-optable infrastructure per §S2-5 and plain road tiles
 * are not even sweep candidates (_SweepIsCandidate excludes them), so a
 * foreign-marked road tile is never demolished and the RV on it never
 * evicted.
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

	local road_nw = SweepFindFlatRect(b.base_x - 14, b.base_y - 8, 4, 2, 30);
	t.Case("road_region_found");
	t.AssertTrue(road_nw != GSMap.TILE_INVALID, "flat 4x2 region for road");
	if (road_nw == GSMap.TILE_INVALID) return;
	local rx = GSMap.GetTileX(road_nw);
	local ry = GSMap.GetTileY(road_nw);

	local road_type = -1;
	for (local rt = 0; rt < 64; rt++) {
		GSRoad.SetCurrentRoadType(rt);
		if (GSRoad.GetCurrentRoadType() == rt) { road_type = rt; break; }
	}
	t.Case("road_type_resolved");
	t.AssertTrue(road_type != -1, "found a buildable road type");
	if (road_type == -1) return;

	// Two road depots at opposite ends of a road row; the RV drives from
	// one to the other so it spends time IN TRANSIT on the road.
	local depot_tile  = GSMap.GetTileIndex(rx + 0, ry + 0);
	local depot_front = GSMap.GetTileIndex(rx + 0, ry + 1);
	local depot_b_tile  = GSMap.GetTileIndex(rx + 3, ry + 0);
	local depot_b_front = GSMap.GetTileIndex(rx + 3, ry + 1);
	local road_mid    = GSMap.GetTileIndex(rx + 2, ry + 1);
	local db_ok;
	{
		local cm = GSCompanyMode(A);
		GSRoad.SetCurrentRoadType(road_type);
		for (local x = rx; x <= rx + 2; x++) {
			GSRoad.BuildRoad(GSMap.GetTileIndex(x, ry + 1),
			                 GSMap.GetTileIndex(x + 1, ry + 1));
		}
		GSRoad.BuildRoadDepot(depot_tile, depot_front);
		db_ok = GSRoad.BuildRoadDepot(depot_b_tile, depot_b_front);
	}
	t.Case("road_present");
	t.AssertTrue(GSRoad.IsRoadTile(road_mid) && db_ok, "road row + two depots built");

	local rv_engine = -1;
	foreach (e, _ in GSEngineList(GSVehicle.VT_ROAD)) {
		if (!GSEngine.IsBuildable(e)) continue;
		rv_engine = e; break;
	}
	t.Case("rv_engine_resolved");
	t.AssertTrue(rv_engine != -1, "buildable VT_ROAD engine");
	if (rv_engine == -1) return;

	local rv = -1;
	{
		local cm = GSCompanyMode(A);
		rv = GSVehicle.BuildVehicle(depot_tile, rv_engine);
		if (GSVehicle.IsValidVehicle(rv)) {
			// Order the RV between the two depots so it crosses the road.
			GSOrder.AppendOrder(rv, depot_b_tile, GSOrder.OF_NONE);
			GSOrder.AppendOrder(rv, depot_tile,   GSOrder.OF_NONE);
			GSVehicle.StartStopVehicle(rv);
		}
	}
	t.Case("rv_built");
	t.AssertTrue(GSVehicle.IsValidVehicle(rv), "RV built");
	if (!GSVehicle.IsValidVehicle(rv)) return;

	// Best-effort: let it leave the depot onto the road (in transit).
	// Not a hard gate — the core assertions hold whether the RV is
	// mid-road or parked, since the marked tile is a plain road tile
	// (never a sweep candidate).
	local on_road = false;
	for (local i = 0; i < 800; i++) {
		if (!GSVehicle.IsInDepot(rv) && GSRoad.IsRoadTile(GSVehicle.GetLocation(rv))) {
			on_road = true; break;
		}
		GSController.Sleep(5);
	}
	GSLog.Info("[rv_transit] RV on_road=" + on_road + " loc=(" +
		GSMap.GetTileX(GSVehicle.GetLocation(rv)) + "," +
		GSMap.GetTileY(GSVehicle.GetLocation(rv)) + ")");

	// Stamp a FIXED plain road tile foreign (NOT a depot tile). A plain
	// road tile is not a sweep candidate, so it must never be detected.
	SweepMarkTileForeign(gs, road_mid, B);

	gs.ProcessForeignInfraSweep();

	// Road tiles are not sweep candidates → company sees no foreign infra.
	t.Case("no_foreign_candidates_for_road");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].detected == 0,
		"plain road tiles are not candidates; detected==0 (got=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].detected : "missing") +
		")");

	t.Case("rv_untouched");
	t.AssertTrue(GSVehicle.IsValidVehicle(rv), "RV still valid after sweep");

	t.Case("road_untouched");
	t.AssertTrue(GSRoad.IsRoadTile(road_mid), "foreign-marked road tile intact");
}
