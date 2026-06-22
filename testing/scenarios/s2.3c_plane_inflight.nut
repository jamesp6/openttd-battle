/*
 * s2.3c_plane_inflight.nut — Stage 2.3c Phase 5.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3c_tasks.md Phase 5.
 *
 * An airborne plane carries no foreign infra tile, so the Phase 4
 * post-pass takes no action on it (it only matches planes physically ON
 * a recorded airport's tiles). The GS does nothing to the plane itself.
 *
 * EMPIRICAL FINDING (2026-06-22, verified here): an airport CANNOT be
 * removed while any aircraft is BOUND to it — even one that is airborne
 * with the airport as its order destination / home base. RemoveAirport
 * refuses with err=265 ERR_VEHICLE_IN_THE_WAY for the whole footprint.
 * This contradicts the concept §S2-5 Phase 5 wording ("airport
 * demolished mid-flight; vanilla lost-orders fires on arrival") — you
 * cannot demolish the airport out from under a bound plane. The real
 * behaviour: the airport demolition DEFERS; once the plane lands it is
 * sold from the hangar by the Phase 3 pre-pass (which removes the
 * binding), and the next monthly pass then clears the now-unbound
 * airport. The genuine vanilla "lost" state only arises when a plane's
 * home airport is a DIFFERENT airport that an earlier pass removed.
 *
 * Asserts the deferral: with the plane airborne+bound when the sweep
 * runs, RemoveAirport refuses (airport persists, recorded for retry),
 * the plane is untouched (valid, not routed/sold by the GS), and no
 * plane post-pass action fired.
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

	// Order to its own airport station so it takes off and circles
	// (a bare-tile order is rejected and the plane never leaves).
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

	// Poll until the plane is airborne: off all airport tiles and not in
	// a hangar.
	local airborne = false;
	for (local i = 0; i < 1200; i++) {
		local loc = GSVehicle.GetLocation(plane);
		if (!GSVehicle.IsStoppedInDepot(plane) && !GSAirport.IsAirportTile(loc)) {
			airborne = true; break;
		}
		GSController.Sleep(5);
	}
	t.Case("plane_airborne");
	t.AssertTrue(airborne, "plane left the airport footprint (in flight)");
	if (!airborne) return;

	for (local fx = 0; fx < aw; fx++) {
		for (local fy = 0; fy < ah; fy++) {
			SweepMarkTileForeign(gs, GSMap.GetTileIndex(ax + fx, ay + fy), B);
		}
	}
	gs.ProcessForeignInfraSweep();

	// Airport demolition DEFERS: the airborne plane is still bound to
	// this airport, so RemoveAirport refuses and the footprint persists.
	t.Case("airport_demolition_deferred");
	t.AssertTrue(GSAirport.IsAirportTile(hangar_tile),
		"airport persists (RemoveAirport refused while plane is bound)");

	local s = (A in gs.last_sweep_stats) ? gs.last_sweep_stats[A] : null;
	t.Case("airport_refused_recorded");
	t.AssertTrue(s != null && s.refused >= 1 && s.foreign_airports.len() >= 1,
		"airport recorded for retry (refused=" + (s ? s.refused : "?") +
		" recorded=" + (s ? s.foreign_airports.len() : "?") + ")");

	t.Case("inflight_plane_untouched");
	t.AssertTrue(GSVehicle.IsValidVehicle(plane),
		"airborne plane still valid (GS takes no action on it)");

	t.Case("inflight_no_gs_action");
	t.AssertTrue(s != null && s.planes_routed == 0 && s.planes_sold == 0,
		"no GS plane action for the in-flight plane (routed=" +
		(s ? s.planes_routed : "?") + " sold=" + (s ? s.planes_sold : "?") + ")");
}
