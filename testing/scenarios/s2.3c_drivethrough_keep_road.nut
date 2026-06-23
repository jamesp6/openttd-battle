/*
 * s2.3c_drivethrough_keep_road.nut — Stage 2.3c-fix (#152).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: backlog #152 (playtest 2026-06-23).
 *
 * A drive-through road stop in foreign territory must be removed with
 * GSRoad.RemoveRoadStation (stop overlay only), KEEPING the road beneath
 * it for safe routing. The old generic DemolishTile took the road too,
 * severing the carriageway. Asserts the stop is gone but the road tile
 * survives, and the removal counted as cleared + refunded.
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

	// Flat 4x1 strip for a short road with a drive-through stop on it.
	local road_nw = SweepFindFlatRect(b.base_x - 14, b.base_y - 8, 4, 1, 30);
	t.Case("road_region_found");
	t.AssertTrue(road_nw != GSMap.TILE_INVALID, "flat 4x1 region for road");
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

	// Build a 4-tile road row; put a drive-through bus stop on the middle
	// tile (so road continues through it on both sides).
	local stop_tile  = GSMap.GetTileIndex(rx + 1, ry);
	local stop_front = GSMap.GetTileIndex(rx + 2, ry);   // orientation along the row
	local dt_ok;
	{
		local cm = GSCompanyMode(A);
		GSRoad.SetCurrentRoadType(road_type);
		for (local x = rx; x <= rx + 2; x++) {
			GSRoad.BuildRoad(GSMap.GetTileIndex(x, ry),
			                 GSMap.GetTileIndex(x + 1, ry));
		}
		dt_ok = GSRoad.BuildDriveThroughRoadStation(stop_tile, stop_front,
			GSRoad.ROADVEHTYPE_BUS, GSStation.STATION_NEW);
	}
	t.Case("drive_through_stop_built");
	t.AssertTrue(dt_ok, "drive-through bus stop: err=" + GSError.GetLastError() +
		" (" + GSError.GetLastErrorString() + ")");
	if (!dt_ok) return;

	t.Case("stop_and_road_present_pre_sweep");
	t.AssertTrue(GSRoad.IsRoadStationTile(stop_tile), "stop tile is a road station");
	t.AssertTrue(GSRoad.IsRoadTile(stop_tile), "stop tile also carries road");

	// Stamp the stop tile foreign.
	SweepMarkTileForeign(gs, stop_tile, B);

	// Reproduce the LIVE condition: the monthly sweep runs WITHOUT setting
	// a road type, so GSRoad.IsRoadStationTile / RemoveRoadStation (which
	// test the CURRENT road type) mis-fire unless the sweep re-syncs.
	// Force a wrong current road type (a different available one, else an
	// unavailable one) so the test fails if the sweep's internal sync
	// regresses. Restored after the sweep for the road-type-sensitive
	// assertions.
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
	t.AssertTrue(!GSRoad.IsRoadStationTile(stop_tile),
		"under the wrong current road type, IsRoadStationTile mis-reads " +
		"the stop as non-road (this is what the live sweep faced)");

	gs.ProcessForeignInfraSweep();

	GSRoad.SetCurrentRoadType(road_type);   // restore for the asserts below

	t.Case("stop_removed");
	t.AssertTrue(!GSRoad.IsRoadStationTile(stop_tile),
		"drive-through stop removed by the sweep");

	t.Case("road_kept");
	t.AssertTrue(GSRoad.IsRoadTile(stop_tile),
		"road UNDER the stop survives (RemoveRoadStation, not DemolishTile)");

	t.Case("cleared_counter");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].cleared >= 1,
		"sweep counted the stop removal as cleared (got=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].cleared : "missing") + ")");

	t.Case("refund_positive");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].refunded_total > 0,
		"refunded_total > 0 (got=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].refunded_total : "missing") +
		")");
}
