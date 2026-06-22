/*
 * s2.3c_rv_blocking.nut — Stage 2.3c Phase 6 (RV loophole).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3c_tasks.md Phase 6.
 *
 * Asserts the documented RV loophole (§S2-5 "road-vehicle handling —
 * no sweep treatment"):
 *   1. RV parked in a foreign road depot blocks demolition — the sweep
 *      refuses the depot tile (ERR_VEHICLE_IN_THE_WAY), the RV is left
 *      untouched (no GS-side eviction; roads/RVs are out of scope).
 *   2. Move the RV (here: sell it directly), and the next sweep pass
 *      clears the now-empty depot.
 *
 * This encodes the accepted loophole: there is NO sacrificial /
 * send-to-depot eviction for RVs — they simply block the tile until the
 * player moves them.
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

	// Stamp the road depot tile foreign.
	SweepMarkTileForeign(gs, depot_tile, B);

	// --- pass 1: depot blocked by RV -------------------------------------
	gs.ProcessForeignInfraSweep();

	t.Case("pass1_depot_not_cleared");
	t.AssertTrue(GSRoad.IsRoadDepotTile(depot_tile),
		"road depot still present after pass 1 (RV blocks demolition)");

	t.Case("pass1_rv_untouched");
	t.AssertTrue(GSVehicle.IsValidVehicle(rv),
		"RV still valid after pass 1 (no GS-side eviction for RVs)");

	t.Case("pass1_refused_recorded");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].refused >= 1,
		"sweep recorded >= 1 refusal for the blocked depot (got=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].refused : "missing") +
		")");

	// No ship/plane-style eviction counters should have moved for the RV.
	t.Case("pass1_no_rv_eviction_counters");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].trains_evicted == 0 &&
		gs.last_sweep_stats[A].ships_evicted == 0,
		"no eviction machinery engaged for the RV");

	// --- player moves the RV (here: sell it) -----------------------------
	{
		local cm = GSCompanyMode(A);
		GSVehicle.SellVehicle(rv);
	}
	GSController.Sleep(10);
	t.Case("rv_removed");
	t.AssertTrue(!GSVehicle.IsValidVehicle(rv), "RV removed before pass 2");

	// --- pass 2: depot now clears ----------------------------------------
	gs.ProcessForeignInfraSweep();

	t.Case("pass2_depot_cleared");
	t.AssertTrue(!GSRoad.IsRoadDepotTile(depot_tile),
		"road depot cleared on pass 2 once the RV is gone");
}
