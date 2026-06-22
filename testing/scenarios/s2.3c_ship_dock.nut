/*
 * s2.3c_ship_dock.nut — Stage 2.3c Phase 2 (ship-at-dock helpers).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3c_tasks.md Phase 2.
 *
 * The full ship-at-foreign-dock integration cannot be built headless:
 * GSMarine.BuildDock requires a sloped natural coastline (spike Phase 5
 * verified flat-canal-adjacent land refuses with ERR_SITE_UNSUITABLE),
 * which the seeded test terrain does not reliably provide. Per the
 * Stage 2.1 / 2.3b precedent we therefore UNIT-TEST the post-pass
 * machinery directly:
 *
 *   - _SweepFindShipDepotSite finds two connected open-water tiles near
 *     a ship for the transient depot.
 *   - _SweepIsPlainWater / _SweepSameWaterDepot predicates behave.
 *   - _SweepTrappedShips is a clean no-op when no foreign dock is
 *     recorded (the in-transit / nothing-to-do path).
 *
 * End-to-end dock eviction is exercised by the soak rig on live maps
 * with natural coastline.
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

	// --- carve a 5x5 canal so there is open water to site a depot in -----
	local water_nw = SweepFindFlatRect(b.base_x, b.base_y + 9, 5, 5, 30);
	t.Case("water_region_found");
	t.AssertTrue(water_nw != GSMap.TILE_INVALID, "flat 5x5 region for canal");
	if (water_nw == GSMap.TILE_INVALID) return;
	local sx = GSMap.GetTileX(water_nw);
	local sy = GSMap.GetTileY(water_nw);

	local canal_built = 0;
	{
		local cm = GSCompanyMode(A);
		for (local cx = 0; cx < 5; cx++) {
			for (local cy = 0; cy < 5; cy++) {
				if (GSMarine.BuildCanal(GSMap.GetTileIndex(sx + cx, sy + cy))) {
					canal_built++;
				}
			}
		}
	}
	t.Case("canal_built");
	t.AssertTrue(canal_built >= 18, "at least 18 of 25 canal tiles; got " + canal_built);

	local centre = GSMap.GetTileIndex(sx + 2, sy + 2);

	// --- _SweepIsPlainWater ----------------------------------------------
	t.Case("plain_water_true_on_canal");
	t.AssertTrue(gs._SweepIsPlainWater(centre), "canal tile is plain water");

	t.Case("plain_water_false_on_land");
	local land_tile = GSMap.GetTileIndex(b.base_x, b.base_y);
	t.AssertTrue(!gs._SweepIsPlainWater(land_tile),
		"a non-water land tile is not plain water");

	// --- _SweepFindShipDepotSite -----------------------------------------
	local site = gs._SweepFindShipDepotSite(centre, A);
	t.Case("depot_site_found");
	t.AssertTrue(site != null, "found a water-depot site near the canal centre");
	if (site != null) {
		t.Case("depot_site_two_water_halves");
		t.AssertTrue(gs._SweepIsPlainWater(site.depot_tile) &&
			gs._SweepIsPlainWater(site.depot_front),
			"both halves of the proposed depot site are open water");
		t.Case("depot_site_halves_connected");
		t.AssertTrue(GSMarine.AreWaterTilesConnected(site.depot_tile, site.depot_front),
			"the two halves are ship-connected");

		// The site must actually build (proves the geometry is real).
		local build_ok;
		{
			local cm = GSCompanyMode(A);
			build_ok = GSMarine.BuildWaterDepot(site.depot_tile, site.depot_front);
		}
		t.Case("depot_site_builds");
		t.AssertTrue(build_ok, "BuildWaterDepot accepts the found site: err=" +
			GSError.GetLastError());

		// --- _SweepSameWaterDepot on the freshly built 1x2 depot --------
		if (build_ok) {
			t.Case("same_water_depot_adjacent");
			t.AssertTrue(gs._SweepSameWaterDepot(site.depot_tile, site.depot_front),
				"the two depot halves are recognised as one depot");
			t.Case("same_water_depot_distant_false");
			t.AssertTrue(!gs._SweepSameWaterDepot(site.depot_tile, centre + 4),
				"distant tiles are not the same depot");
		}
	}

	// --- _SweepTrappedShips no-op with no foreign dock recorded ----------
	// Build a fresh stats row with an empty foreign_docks map.
	local stats = {
		ships_sold = 0, ships_evicted = 0, ships_deferred = 0,
		refunded_total = 0, foreign_docks = {},
	};
	gs._SweepTrappedShips(A, stats);
	t.Case("trapped_ships_noop_when_no_dock");
	t.AssertTrue(stats.ships_evicted == 0 && stats.ships_deferred == 0,
		"no ship action when foreign_docks is empty (evicted=" +
		stats.ships_evicted + " deferred=" + stats.ships_deferred + ")");
}
