/*
 * s2.3a_sweep_airport.nut — Stage 2.3a Phase 2 (airport).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3a_tasks.md Phase 2.
 *
 * Builds a SpikeBuilder fixture under A for the 2-company setup, then
 * builds an AT_SMALL airport under A in a flat region away from the
 * rail row. Marks every airport tile as B-territory in
 * ownership_matrix. Runs ProcessForeignInfraSweep. Asserts:
 *   - airport tiles cleared (none remain).
 *   - A is refunded (balance > before).
 *   - stats.airport >= 1.
 *
 * Whole-airport clear is handled by _SweepAirport calling
 * GSAirport.RemoveAirport once per detected airport tile (subsequent
 * tiles of the same footprint are squashed by the defensive owner
 * re-check in the outer loop).
 */
require("modgs.nut");
require("builder.nut");
require("sweep_fixture.nut");

function _flat(tile) {
	return GSMap.IsValidTile(tile) && GSTile.IsBuildable(tile) &&
	       GSTile.GetSlope(tile) == GSTile.SLOPE_FLAT;
}

function _find_flat_rect(cx, cy, w, h, max_r) {
	for (local r = 0; r <= max_r; r++) {
		for (local dx = -r; dx <= r; dx++) {
			for (local dy = -r; dy <= r; dy++) {
				local adx = (dx < 0) ? -dx : dx;
				local ady = (dy < 0) ? -dy : dy;
				if (r > 0 && adx != r && ady != r) continue;
				local ox = cx + dx, oy = cy + dy;
				if (ox < 2 || oy < 2) continue;
				local ok = true;
				for (local x = 0; x < w && ok; x++) {
					for (local y = 0; y < h && ok; y++) {
						if (!_flat(GSMap.GetTileIndex(ox + x, oy + y))) {
							ok = false;
						}
					}
				}
				if (ok) return GSMap.GetTileIndex(ox, oy);
			}
		}
	}
	return GSMap.TILE_INVALID;
}

function RunTests(t) {
	local fx = SweepFixtureSetup(t, true);
	if (fx == null) return;

	local gs = fx.gs;
	local A  = fx.A;
	local B  = fx.B;
	local b  = fx.b;

	local at = GSAirport.AT_SMALL;
	local aw = GSAirport.GetAirportWidth(at);
	local ah = GSAirport.GetAirportHeight(at);

	// Place the airport SOUTH of the rail row, well away from the
	// fixture rectangle.
	local nw = _find_flat_rect(b.base_x, b.base_y + 8, aw, ah, 30);
	t.Case("airport_region_found");
	t.AssertTrue(nw != GSMap.TILE_INVALID,
		"flat " + aw + "x" + ah + " region for AT_SMALL airport");
	if (nw == GSMap.TILE_INVALID) return;

	local airport_built;
	{
		local cm = GSCompanyMode(A);
		airport_built = GSAirport.BuildAirport(nw, at, GSStation.STATION_NEW);
	}
	t.Case("airport_built");
	t.AssertTrue(airport_built, "AT_SMALL airport built under A: err=" +
		GSError.GetLastError() + " (" + GSError.GetLastErrorString() + ")");
	if (!airport_built) return;

	// Mark every airport tile in ownership_matrix as B-owned.
	local ax = GSMap.GetTileX(nw);
	local ay = GSMap.GetTileY(nw);
	local airport_tiles_count = 0;
	for (local dx = 0; dx < aw; dx++) {
		for (local dy = 0; dy < ah; dy++) {
			local at_tile = GSMap.GetTileIndex(ax + dx, ay + dy);
			if (GSAirport.IsAirportTile(at_tile)) {
				gs.ownership_matrix[at_tile] <- B;
				airport_tiles_count += 1;
			}
		}
	}
	t.Case("airport_tiles_painted");
	t.AssertTrue(airport_tiles_count >= 1,
		"painted at least one airport tile as B-territory");

	local bal_before = GSCompany.GetBankBalance(A);

	gs.ProcessForeignInfraSweep();

	// Post-sweep: no airport tile remains in the footprint.
	local remaining = 0;
	for (local dx = 0; dx < aw; dx++) {
		for (local dy = 0; dy < ah; dy++) {
			local at_tile = GSMap.GetTileIndex(ax + dx, ay + dy);
			if (GSAirport.IsAirportTile(at_tile)) remaining += 1;
		}
	}
	t.Case("airport_completely_cleared");
	t.AssertEq(remaining, 0,
		"no airport tiles remain in footprint after sweep");

	t.Case("refund_credited_to_A");
	local bal_after = GSCompany.GetBankBalance(A);
	t.AssertTrue(bal_after > bal_before,
		"A balance after > before (" + bal_before + " -> " + bal_after + ")");

	t.Case("stats_airport_clears_at_least_one");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].airport >= 1,
		"at least one airport-class tile processed (s.airport=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].airport : "missing") +
		")");
}
