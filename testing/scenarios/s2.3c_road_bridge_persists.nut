/*
 * s2.3c_road_bridge_persists.nut — Stage 2.3c-fix (#A).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: backlog (playtest 2026-06-23).
 *
 * Bridges and tunnels are swept ONLY when they carry RAIL. A ROAD bridge
 * (and likewise an aqueduct / canal bridge) is co-optable like plain
 * road / water and must PERSIST through the sweep. Builds a 3-tile road
 * bridge, flips both heads to foreign territory, runs the sweep, and
 * asserts the bridge survives and was never even a candidate
 * (detected == 0). Mirror of s2.3a_sweep_bridge (which asserts the
 * opposite for a RAIL bridge).
 */
require("modgs.nut");
require("builder.nut");
require("sweep_fixture.nut");

function _slope_all() {
	return GSTile.SLOPE_N | GSTile.SLOPE_S | GSTile.SLOPE_W | GSTile.SLOPE_E;
}

function RunTests(t) {
	local env = SweepBareGS(t);
	if (env == null) return;
	local gs = env.gs;
	local A  = env.A;
	local B  = env.B;

	local b = SpikeBuilder(A, t, false);
	if (!b.BuildAll()) return;

	local nw = SweepFindFlatRect(b.base_x, b.base_y + 5, 6, 1, 30);
	t.Case("bridge_region_found");
	t.AssertTrue(nw != GSMap.TILE_INVALID, "flat 6x1 region for the bridge");
	if (nw == GSMap.TILE_INVALID) return;

	local bx = GSMap.GetTileX(nw);
	local by = GSMap.GetTileY(nw);
	local head_a = GSMap.GetTileIndex(bx + 0, by);
	local head_b = GSMap.GetTileIndex(bx + 3, by);
	local mid1   = GSMap.GetTileIndex(bx + 1, by);
	local mid2   = GSMap.GetTileIndex(bx + 2, by);

	// Resolve a road type for the bridge.
	local road_type = -1;
	for (local rt = 0; rt < 64; rt++) {
		GSRoad.SetCurrentRoadType(rt);
		if (GSRoad.GetCurrentRoadType() == rt) { road_type = rt; break; }
	}
	t.Case("road_type_resolved");
	t.AssertTrue(road_type != -1, "found a buildable road type");
	if (road_type == -1) return;

	// Depression for the bridge span.
	{
		local cm = GSCompanyMode(A);
		GSTile.LowerTile(mid1, _slope_all());
		GSTile.LowerTile(mid2, _slope_all());
	}

	local bridge_type = -1;
	foreach (bt, _ in GSBridgeList_Length(3)) { bridge_type = bt; break; }
	t.Case("bridge_type_resolved");
	t.AssertTrue(bridge_type != -1, "found a bridge type for a 3-tile span");
	if (bridge_type == -1) return;

	local built;
	{
		local cm = GSCompanyMode(A);
		GSRoad.SetCurrentRoadType(road_type);
		built = GSBridge.BuildBridge(GSVehicle.VT_ROAD, bridge_type, head_a, head_b);
	}
	t.Case("road_bridge_built");
	t.AssertTrue(built, "road bridge built: err=" + GSError.GetLastError() +
		" (" + GSError.GetLastErrorString() + ")");
	if (!built) return;

	t.Case("pre_sweep_is_road_bridge");
	t.AssertTrue(GSBridge.IsBridgeTile(head_a) &&
		GSTile.HasTransportType(head_a, GSTile.TRANSPORT_ROAD) &&
		!GSTile.HasTransportType(head_a, GSTile.TRANSPORT_RAIL),
		"head_a is a ROAD bridge (not rail)");

	// Mark both heads foreign.
	gs.ownership_matrix[head_a] <- B;
	gs.ownership_matrix[head_b] <- B;

	gs.ProcessForeignInfraSweep();

	t.Case("road_bridge_persists");
	t.AssertTrue(GSBridge.IsBridgeTile(head_a) && GSBridge.IsBridgeTile(head_b),
		"both road-bridge heads survive the sweep");

	t.Case("road_bridge_not_a_candidate");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].detected == 0,
		"road bridge is not a sweep candidate; detected==0 (got=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].detected : "missing") + ")");

	t.Case("no_bridge_cleared");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].bridge == 0,
		"no bridge clear recorded (got=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].bridge : "missing") + ")");
}
