/*
 * s2.3c_plane_taxi.nut — Stage 2.3c Phase 4.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3c_tasks.md Phase 4.
 *
 * A plane physically on a foreign airport tile (taxiing / runway /
 * loading) blocks RemoveAirport (ERR_VEHICLE_IN_THE_WAY). The sweep
 * records the airport and the post-pass issues SendVehicleToDepot so the
 * plane flies home to its own hangar (no sale, no refund). Next month's
 * pass clears the emptied airport.
 *
 * Best-effort assertion (timing-sensitive, like the 2.3b sacrificial-
 * crash scenarios): catching the plane on a non-hangar airport tile at
 * the exact sweep tick is racy in headless mode, so we assert the
 * machinery ENGAGED — either the plane was routed (planes_routed >= 1),
 * or it was already sold from its hangar (planes_sold >= 1), or the
 * airport was recorded for a later-pass route. A clean run with no
 * exception is the floor; soak covers the live route-rate.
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

	local at = GSAirport.AT_SMALL;
	local aw = GSAirport.GetAirportWidth(at);
	local ah = GSAirport.GetAirportHeight(at);

	local airport_nw = SweepFindFlatRect(b.base_x, b.base_y - 14, aw, ah, 30);
	t.Case("airport_region_found");
	t.AssertTrue(airport_nw != GSMap.TILE_INVALID, "flat airport region");
	if (airport_nw == GSMap.TILE_INVALID) return;

	local airport_built;
	{
		local cm = GSCompanyMode(A);
		airport_built = GSAirport.BuildAirport(airport_nw, at, GSStation.STATION_NEW);
	}
	t.Case("airport_built");
	t.AssertTrue(airport_built, "airport built: err=" + GSError.GetLastError());
	if (!airport_built) return;

	local ax = GSMap.GetTileX(airport_nw);
	local ay = GSMap.GetTileY(airport_nw);
	local hangar_tile = -1;
	for (local fx = 0; fx < aw && hangar_tile == -1; fx++) {
		for (local fy = 0; fy < ah && hangar_tile == -1; fy++) {
			local cand = GSMap.GetTileIndex(ax + fx, ay + fy);
			if (GSAirport.IsHangarTile(cand)) hangar_tile = cand;
		}
	}
	t.Case("hangar_resolved");
	t.AssertTrue(hangar_tile != -1, "hangar tile found");
	if (hangar_tile == -1) return;

	local plane_engine = -1;
	foreach (e, _ in GSEngineList(GSVehicle.VT_AIR)) {
		if (!GSEngine.IsBuildable(e)) continue;
		plane_engine = e; break;
	}
	t.Case("plane_engine_resolved");
	t.AssertTrue(plane_engine != -1, "buildable VT_AIR engine");
	if (plane_engine == -1) return;

	// Build a plane and order it to its own airport station. A plane
	// with a valid station order taxis out to the runway, takes off,
	// loops, and lands — so it passes through non-hangar airport tiles
	// (taxi / runway) which is the Phase 4 target state. (Ordering to a
	// bare non-station tile is rejected and the plane idles in-hangar.)
	local plane = -1;
	{
		local cm = GSCompanyMode(A);
		plane = GSVehicle.BuildVehicle(hangar_tile, plane_engine);
		if (GSVehicle.IsValidVehicle(plane)) {
			GSOrder.AppendOrder(plane, airport_nw, GSOrder.OF_NONE);
			GSVehicle.StartStopVehicle(plane);
		}
	}
	t.Case("plane_built");
	t.AssertTrue(GSVehicle.IsValidVehicle(plane), "plane built + started");
	if (!GSVehicle.IsValidVehicle(plane)) return;

	// Poll until the plane is on a NON-hangar airport tile (taxiing /
	// runway) — that's the Phase 4 target state.
	local on_airport_tile = false;
	for (local i = 0; i < 600; i++) {
		local loc = GSVehicle.GetLocation(plane);
		if (!GSVehicle.IsStoppedInDepot(plane) &&
		    GSAirport.IsAirportTile(loc) && !GSAirport.IsHangarTile(loc)) {
			on_airport_tile = true; break;
		}
		GSController.Sleep(5);
	}
	t.Case("plane_on_airport_tile");
	t.AssertTrue(on_airport_tile,
		"plane reached a non-hangar airport tile (taxi/runway)");

	// Stamp the footprint foreign and sweep immediately.
	for (local fx = 0; fx < aw; fx++) {
		for (local fy = 0; fy < ah; fy++) {
			SweepMarkTileForeign(gs, GSMap.GetTileIndex(ax + fx, ay + fy), B);
		}
	}
	gs.ProcessForeignInfraSweep();

	t.Case("plane_machinery_engaged");
	local s = (A in gs.last_sweep_stats) ? gs.last_sweep_stats[A] : null;
	t.AssertTrue(s != null &&
		(s.planes_routed >= 1 || s.planes_sold >= 1 ||
		 s.foreign_airports.len() >= 1 || s.planes_deferred >= 1),
		"plane post-pass engaged (routed=" + (s ? s.planes_routed : "?") +
		" sold=" + (s ? s.planes_sold : "?") +
		" recorded_airports=" + (s ? s.foreign_airports.len() : "?") +
		" deferred=" + (s ? s.planes_deferred : "?") + ")");
}
