/*
 * s2.3c_plane_hangar.nut — Stage 2.3c Phase 3.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3c_tasks.md Phase 3.
 *
 * Asserts the hangar pre-pass (§S2-5 plane step 1):
 *   1. Plane parked in a foreign airport hangar before the sweep.
 *   2. ProcessForeignInfraSweep runs once.
 *   3. Plane sold (vid invalid), planes_sold counter >= 1.
 *   4. Airport removed (IsAirportTile false on the footprint).
 *   5. Refund applied (refunded_total > 0).
 *
 * Fixture: an AT_SMALL airport in scratch flat land under A, a plane
 * built in its hangar (parked). The whole airport footprint is stamped
 * B-owned in ownership_matrix.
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
	t.AssertTrue(airport_nw != GSMap.TILE_INVALID,
		"flat " + aw + "x" + ah + " region for AT_SMALL airport");
	if (airport_nw == GSMap.TILE_INVALID) return;

	local airport_built;
	{
		local cm = GSCompanyMode(A);
		airport_built = GSAirport.BuildAirport(airport_nw, at, GSStation.STATION_NEW);
	}
	t.Case("airport_built");
	t.AssertTrue(airport_built, "AT_SMALL airport: err=" + GSError.GetLastError() +
		" (" + GSError.GetLastErrorString() + ")");
	if (!airport_built) return;

	local ax = GSMap.GetTileX(airport_nw);
	local ay = GSMap.GetTileY(airport_nw);

	// Resolve hangar tile by footprint scan (GetHangarOfAirport unreliable).
	local hangar_tile = -1;
	for (local fx = 0; fx < aw && hangar_tile == -1; fx++) {
		for (local fy = 0; fy < ah && hangar_tile == -1; fy++) {
			local cand = GSMap.GetTileIndex(ax + fx, ay + fy);
			if (GSAirport.IsHangarTile(cand)) hangar_tile = cand;
		}
	}
	t.Case("hangar_resolved");
	t.AssertTrue(hangar_tile != -1, "hangar tile found by footprint scan");
	if (hangar_tile == -1) return;

	// Build a plane in the hangar (parked).
	local plane_engine = -1;
	foreach (e, _ in GSEngineList(GSVehicle.VT_AIR)) {
		if (!GSEngine.IsBuildable(e)) continue;
		plane_engine = e; break;
	}
	t.Case("plane_engine_resolved");
	t.AssertTrue(plane_engine != -1, "found a buildable VT_AIR engine");
	if (plane_engine == -1) return;

	local plane = -1;
	{
		local cm = GSCompanyMode(A);
		plane = GSVehicle.BuildVehicle(hangar_tile, plane_engine);
	}
	GSController.Sleep(10);
	t.Case("plane_built");
	t.AssertTrue(GSVehicle.IsValidVehicle(plane),
		"plane built in hangar: err=" + GSError.GetLastError());
	if (!GSVehicle.IsValidVehicle(plane)) return;

	t.Case("plane_parked_pre_sweep");
	t.AssertTrue(GSVehicle.IsStoppedInDepot(plane),
		"plane stopped in hangar pre-sweep");

	// Stamp the whole airport footprint as B-owned territory.
	for (local fx = 0; fx < aw; fx++) {
		for (local fy = 0; fy < ah; fy++) {
			SweepMarkTileForeign(gs, GSMap.GetTileIndex(ax + fx, ay + fy), B);
		}
	}

	gs.ProcessForeignInfraSweep();

	t.Case("post_sweep_plane_sold");
	t.AssertTrue(!GSVehicle.IsValidVehicle(plane),
		"plane vid invalid post-sweep (SellVehicle ran)");

	t.Case("post_sweep_planes_sold_counter");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].planes_sold >= 1,
		"planes_sold >= 1 (got=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].planes_sold : "missing") +
		")");

	t.Case("post_sweep_airport_cleared");
	t.AssertTrue(!GSAirport.IsAirportTile(hangar_tile),
		"airport footprint cleared post-sweep");

	t.Case("post_sweep_refund_positive");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].refunded_total > 0,
		"refunded_total > 0 (got=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].refunded_total : "missing") +
		")");
}
