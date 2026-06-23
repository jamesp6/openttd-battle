/*
 * s2.3c_rv_blocking.nut — Stage 2.3c-fix (#153, supersedes the Phase-6
 * RV loophole).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: backlog #153 (playtest 2026-06-23). SUPERSEDES the original
 * "RV in a foreign depot blocks demolition, left untouched" loophole.
 *
 * New behaviour — the road-depot pre-pass (_SweepRoadVehiclesInDepot,
 * mirror of the rail/ship depot pre-passes):
 *   1. RV parked in a foreign road depot is SOLD (SellVehicle + full
 *      refund) BEFORE the demolish, so the depot is no longer blocked.
 *   2. rvs_sold counter >= 1; refund applied.
 *   3. The now-empty depot tile is cleared in the SAME pass.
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

	// --- flat 4x2 region for road + depot --------------------------------
	local road_nw = SweepFindFlatRect(b.base_x - 14, b.base_y - 8, 4, 2, 30);
	t.Case("road_region_found");
	t.AssertTrue(road_nw != GSMap.TILE_INVALID, "flat 4x2 region for road infra");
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

	local depot_tile  = GSMap.GetTileIndex(rx + 0, ry + 0);
	local depot_front = GSMap.GetTileIndex(rx + 0, ry + 1);
	local rd_built;
	{
		local cm = GSCompanyMode(A);
		GSRoad.SetCurrentRoadType(road_type);
		for (local x = rx; x <= rx + 2; x++) {
			GSRoad.BuildRoad(GSMap.GetTileIndex(x, ry + 1),
			                 GSMap.GetTileIndex(x + 1, ry + 1));
		}
		rd_built = GSRoad.BuildRoadDepot(depot_tile, depot_front);
	}
	t.Case("road_depot_built");
	t.AssertTrue(rd_built, "road depot: err=" + GSError.GetLastError());
	if (!rd_built) return;

	// Build an RV in the depot (parked).
	local rv_engine = -1;
	foreach (e, _ in GSEngineList(GSVehicle.VT_ROAD)) {
		if (!GSEngine.IsBuildable(e)) continue;
		rv_engine = e; break;
	}
	t.Case("rv_engine_resolved");
	t.AssertTrue(rv_engine != -1, "found a buildable VT_ROAD engine");
	if (rv_engine == -1) return;

	local rv = -1;
	{
		local cm = GSCompanyMode(A);
		rv = GSVehicle.BuildVehicle(depot_tile, rv_engine);
	}
	GSController.Sleep(10);
	t.Case("rv_built");
	t.AssertTrue(GSVehicle.IsValidVehicle(rv),
		"RV built in depot: err=" + GSError.GetLastError());
	if (!GSVehicle.IsValidVehicle(rv)) return;

	t.Case("rv_parked_pre_sweep");
	t.AssertTrue(GSVehicle.IsStoppedInDepot(rv), "RV stopped in depot pre-sweep");

	// Stamp the road depot tile foreign.
	SweepMarkTileForeign(gs, depot_tile, B);

	// Reproduce the LIVE condition: the monthly sweep runs WITHOUT setting
	// a road type, so GSRoad.IsRoadDepotTile (which tests the CURRENT road
	// type) returned false and the depot was never recognised — its bus
	// never sold. Force a wrong current road type so the test fails if the
	// sweep's internal road-type sync regresses. Restore after.
	local wrong_rt = -1;
	for (local rt = 0; rt < 64; rt++) {
		if (rt != road_type && GSRoad.IsRoadTypeAvailable(rt)) { wrong_rt = rt; break; }
	}
	if (wrong_rt == -1) {
		for (local rt = 63; rt >= 0; rt--) {
			if (!GSRoad.IsRoadTypeAvailable(rt)) { wrong_rt = rt; break; }
		}
	}
	if (wrong_rt != -1) GSRoad.SetCurrentRoadType(wrong_rt);
	t.Case("repro_condition_active");
	t.AssertTrue(!GSRoad.IsRoadDepotTile(depot_tile),
		"under the wrong current road type, IsRoadDepotTile mis-reads the " +
		"depot (this is what the live sweep faced)");

	// --- single pass: pre-pass sells the RV, then the depot clears -------
	gs.ProcessForeignInfraSweep();

	GSRoad.SetCurrentRoadType(road_type);   // restore for the asserts below

	t.Case("rv_sold");
	t.AssertTrue(!GSVehicle.IsValidVehicle(rv),
		"RV sold by the road-depot pre-pass (no longer valid)");

	t.Case("rvs_sold_counter");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].rvs_sold >= 1,
		"rvs_sold >= 1 (got=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].rvs_sold : "missing") +
		")");

	t.Case("depot_cleared_same_pass");
	t.AssertTrue(!GSRoad.IsRoadDepotTile(depot_tile),
		"road depot cleared in the same pass once the RV is sold");

	t.Case("refund_positive");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].refunded_total > 0,
		"refunded_total > 0 (got=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].refunded_total : "missing") +
		")");
}
