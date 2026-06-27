/*
 * s2.4_water_marker.nut — Stage 2.4 Part C2 (water territory demarcation).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.4_tasks.md Part C2, backlog #59 + #148, plus the
 * 2026-06-25 playtest rework (buoys -> sparse company-coloured on-water
 * flag objects).
 *
 * Owned water frontier is demarcated with the company-coloured
 * border_flag_water OBJECT (adopts 2CC livery, no waypoint nametag),
 * placed only on convex CORNERS so straight runs stay open to ships.
 * Cases:
 *   - resolve:  FindWaterFlagType resolves the GRF object.
 *   - corners:  ComputeBoundaryByOwner over a 3x3 owned-water block
 *               emits exactly the 4 corners, NOT the 4 edge-midpoints
 *               (those stay open) nor the interior centre.
 *   - place:    PlaceBoundaryMarker on a water corner builds the object.
 *   - cleanup:  RemoveBoundaryMarker demolishes it; water returns.
 *
 * Carves a 3x3 canal patch in flat scratch land (same technique as
 * s2.3c_buoy_skipped) for owned water independent of the map seed.
 */
require("modgs.nut");
require("builder.nut");
require("sweep_fixture.nut");

function RunTests(t) {
	local env = SweepBareGS(t);
	if (env == null) return;
	local gs = env.gs;
	local A  = env.A;

	local b = SpikeBuilder(A, t, false);
	if (!b.BuildAll()) return;

	gs.human_company = A;

	// Carve a 3x3 canal patch.
	local water_nw = SweepFindFlatRect(b.base_x, b.base_y + 9, 3, 3, 30);
	t.Case("water_region_found");
	t.AssertTrue(water_nw != GSMap.TILE_INVALID, "flat 3x3 region for canal");
	if (water_nw == GSMap.TILE_INVALID) return;
	local sx = GSMap.GetTileX(water_nw);
	local sy = GSMap.GetTileY(water_nw);

	local canal_built = 0;
	{
		local cm = GSCompanyMode(A);
		for (local cx = 0; cx < 3; cx++) {
			for (local cy = 0; cy < 3; cy++) {
				if (GSMarine.BuildCanal(GSMap.GetTileIndex(sx + cx, sy + cy))) {
					canal_built++;
				}
			}
		}
	}
	t.Case("canal_built");
	t.AssertEq(canal_built, 9, "all 9 canal tiles built; got " + canal_built);
	if (canal_built < 9) return;

	local XY = GSMap.GetTileIndex;

	// --- resolve ------------------------------------------------------
	gs.water_flag_type = gs.FindWaterFlagType();
	t.Case("water_flag_type_resolves");
	t.AssertNeq(gs.water_flag_type, -1,
		"border_flag_water object resolved from the GRF");

	// --- corners ------------------------------------------------------
	// Stamp the 3x3 as company A's territory, then derive the boundary.
	gs.ownership_matrix = {};
	for (local cx = 0; cx < 3; cx++) {
		for (local cy = 0; cy < 3; cy++) {
			gs.ownership_matrix[XY(sx + cx, sy + cy)] <- A;
		}
	}
	local bnd = gs.ComputeBoundaryByOwner(gs.ownership_matrix);

	local corners   = [ XY(sx,   sy), XY(sx+2, sy), XY(sx, sy+2), XY(sx+2, sy+2) ];
	local edge_mids = [ XY(sx+1, sy), XY(sx, sy+1), XY(sx+2, sy+1), XY(sx+1, sy+2) ];
	local centre    = XY(sx+1, sy+1);

	local all_corners = true;
	foreach (c in corners) if (!(c in bnd)) all_corners = false;
	t.Case("corners_marked");
	t.AssertTrue(all_corners, "all 4 water corners are in the boundary set");

	local any_edge = false;
	foreach (e in edge_mids) if (e in bnd) any_edge = true;
	t.Case("straight_edges_open");
	t.AssertTrue(!any_edge,
		"no straight-edge water tile is marked (ship lanes stay open)");

	t.Case("centre_unmarked");
	t.AssertTrue(!(centre in bnd), "interior water tile is not marked");

	// --- place --------------------------------------------------------
	local corner = corners[0];
	local m;
	{
		local cm = GSCompanyMode(A);
		m = gs.PlaceBoundaryMarker(corner);
	}
	t.Case("water_marker_object_placed");
	t.AssertEq(m, 1,
		"PlaceBoundaryMarker built the on-water flag object (handle=" + m +
		", err=" + GSError.GetLastErrorString() + ")");
	if (m != 1) return;

	// The object replaces the water tile type, so IsWaterTile flips false.
	t.Case("water_tile_now_object");
	t.AssertTrue(!GSTile.IsWaterTile(corner),
		"corner tile is now an object tile (flag placed)");

	// --- cleanup ------------------------------------------------------
	local removed;
	{
		local cm = GSCompanyMode(A);
		removed = gs.RemoveBoundaryMarker(corner, m);
	}
	t.Case("water_marker_removed");
	t.AssertTrue(removed && GSTile.IsWaterTile(corner),
		"flag demolished and water returns (removed=" + removed + ")");
}
