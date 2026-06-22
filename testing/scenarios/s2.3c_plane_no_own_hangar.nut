/*
 * s2.3c_plane_no_own_hangar.nut — Stage 2.3c Phase 4 (edge case).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3c_tasks.md Phase 4 (edge case / §S2-5 step 5).
 *
 * Edge case: a plane on a foreign airport tile is issued
 * SendVehicleToDepot but has NO reachable own hangar — it becomes a
 * vanilla "lost" vehicle, with no further GS refund/handling. The sweep
 * must NOT crash, must NOT sell or refund it, and counts it under
 * planes_deferred when the engine refuses the depot order.
 *
 * Forcing "no reachable own hangar" deterministically in headless mode
 * is impractical (a plane's own airport is the one being swept, so its
 * hangar is normally reachable; the genuine no-hangar state arises on
 * live maps once an earlier pass has already torn the plane's only
 * airport down). Per the Stage 2.1 / 2.3b precedent we therefore
 * UNIT-TEST the post-pass's no-op + counter wiring here and rely on the
 * soak rig to sample the live "lost" branch:
 *
 *   - _SweepPlanesOnAirport is a clean no-op when foreign_airports is
 *     empty (no recorded airport → nothing to route).
 *   - The deferred counter exists and stays 0 when nothing is routed.
 *   - With a recorded airport but no owner-plane physically on it, the
 *     pass still does nothing (no spurious routes/sales).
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

	// --- no-op when no airport recorded ----------------------------------
	local stats_empty = {
		planes_sold = 0, planes_routed = 0, planes_deferred = 0,
		refunded_total = 0, foreign_airports = {},
	};
	gs._SweepPlanesOnAirport(A, stats_empty);
	t.Case("noop_when_no_airport");
	t.AssertTrue(stats_empty.planes_routed == 0 &&
		stats_empty.planes_deferred == 0 &&
		stats_empty.planes_sold == 0,
		"no plane action when foreign_airports is empty (routed=" +
		stats_empty.planes_routed + " deferred=" + stats_empty.planes_deferred + ")");

	// --- recorded airport but no owner plane physically on it ------------
	// Build an airport so a valid station_id exists, but leave it empty
	// (no plane). The post-pass should scan, find no owner plane on the
	// recorded airport's tiles, and do nothing.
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
	local sid = GSStation.STATION_INVALID;
	for (local fx = 0; fx < aw && sid == GSStation.STATION_INVALID; fx++) {
		for (local fy = 0; fy < ah && sid == GSStation.STATION_INVALID; fy++) {
			local cand = GSMap.GetTileIndex(ax + fx, ay + fy);
			local s2 = GSStation.GetStationID(cand);
			if (s2 != GSStation.STATION_INVALID) sid = s2;
		}
	}
	t.Case("airport_station_resolved");
	t.AssertTrue(sid != GSStation.STATION_INVALID, "airport station id resolved");
	if (sid == GSStation.STATION_INVALID) return;

	local stats_rec = {
		planes_sold = 0, planes_routed = 0, planes_deferred = 0,
		refunded_total = 0, foreign_airports = {},
	};
	stats_rec.foreign_airports[sid] <- airport_nw;
	gs._SweepPlanesOnAirport(A, stats_rec);

	t.Case("noop_when_airport_empty_of_planes");
	t.AssertTrue(stats_rec.planes_routed == 0 &&
		stats_rec.planes_deferred == 0 &&
		stats_rec.refunded_total == 0,
		"empty airport → no routes, no deferrals, no refund (routed=" +
		stats_rec.planes_routed + " deferred=" + stats_rec.planes_deferred +
		" refund=" + stats_rec.refunded_total + ")");
}
