/*
 * s2.3b_extension_path.nut — Stage 2.3b Phase 4 (extension-rail
 *                            fallback, COLINEAR).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3b_tasks.md Phase 4 + playtest fix 2026-06-20.
 *
 * When the track ends right at the trapped train (no clear depot tile
 * with a rail tile already between), the adjacent-aligned finder
 * returns null and the extension fallback must lay connecting rail
 * COLINEAR with the track axis, then place the depot at the end —
 * depot exit, extension rail, and the train's track all on one
 * straight line.
 *
 * Fixture: a single plain-rail stub in scratch flat land with clear
 * land on both sides. The track "ends" at the stub tile itself, so:
 *   - _SweepFindAdjacentDepotSite returns null (no rail between a
 *     clear tile and the train).
 *   - _SweepFindExtensionDepotSite lays one rail tile outward and
 *     returns an aligned site (depot one step further, fronting the
 *     newly-laid rail).
 */
require("modgs.nut");
require("builder.nut");
require("sweep_fixture.nut");

// Aligned-site predicate (same as s2.3b_crash_geometry).
function _aligned(info, trapped) {
	if (info == null) return false;
	local mx = GSMap.GetMapSizeX();
	local f = info.depot_front, d = info.depot_tile;
	local fx = GSMap.GetTileX(f), fy = GSMap.GetTileY(f);
	local tx = GSMap.GetTileX(trapped), ty = GSMap.GetTileY(trapped);
	local dt;
	if (fy == ty && fx != tx)      dt = (tx > fx) ? 1 : -1;
	else if (fx == tx && fy != ty) dt = (ty > fy) ? mx : -mx;
	else return false;
	if (d != f - dt) return false;
	local cur = f;
	for (local i = 0; i < 40; i++) {
		if (cur == trapped) return true;
		if (!GSRail.IsRailTile(cur)) return false;
		cur += dt;
		if (!GSMap.IsValidTile(cur)) return false;
	}
	return false;
}

function _flat_rect(cx, cy, w, h, maxr) {
	for (local r = 0; r <= maxr; r++)
		for (local dx = -r; dx <= r; dx++)
			for (local dy = -r; dy <= r; dy++) {
				if (r > 0 && dx > -r && dx < r && dy > -r && dy < r) continue;
				local ox = cx + dx, oy = cy + dy;
				if (ox < 2 || oy < 2) continue;
				local ok = true;
				for (local x = 0; x < w && ok; x++)
					for (local y = 0; y < h && ok; y++) {
						local tl = GSMap.GetTileIndex(ox + x, oy + y);
						if (!GSMap.IsValidTile(tl) || !GSTile.IsBuildable(tl) ||
						    GSTile.GetSlope(tl) != GSTile.SLOPE_FLAT) ok = false;
					}
				if (ok) return GSMap.GetTileIndex(ox, oy);
			}
	return -1;
}

function RunTests(t) {
	local fx = SweepFixtureSetup(t, false);
	if (fx == null) return;
	local gs = fx.gs;
	local A  = fx.A;
	local b  = fx.b;
	local railtype = GSRail.GetRailType(b.track_middle);
	local NE_SW = GSRail.RAILTRACK_NE_SW;

	// Scratch strip: 5 wide, build a single plain rail at the middle so
	// both neighbours are clear (track ends at the stub).
	local nw = _flat_rect(b.base_x, b.base_y - 16, 5, 1, 30);
	t.Case("scratch_area_found");
	t.AssertTrue(nw != -1, "found scratch strip");
	if (nw == -1) return;
	local ox = GSMap.GetTileX(nw), oy = GSMap.GetTileY(nw);
	local trapped_tile = GSMap.GetTileIndex(ox + 2, oy);   // middle
	{
		local cm = GSCompanyMode(A);
		GSRail.SetCurrentRailType(railtype);
		GSRail.BuildRailTrack(trapped_tile, NE_SW);
	}
	t.Case("stub_is_isolated_rail");
	t.AssertTrue(GSRail.IsRailTile(trapped_tile) &&
		!GSRail.IsRailTile(GSMap.GetTileIndex(ox + 1, oy)) &&
		!GSRail.IsRailTile(GSMap.GetTileIndex(ox + 3, oy)),
		"single rail stub with clear neighbours");

	// Adjacent-aligned finder: track ends at the train, no rail between
	// a clear tile and the train → null (extension is required).
	t.Case("adjacent_returns_null");
	local adj = gs._SweepFindAdjacentDepotSite(trapped_tile);
	t.AssertTrue(adj == null,
		"adjacent finder returns null when track ends at the train " +
		(adj == null ? "" : "(got front=" + adj.depot_front + ")"));

	// Extension fallback: lays one colinear rail tile, returns aligned
	// site fronting it.
	t.Case("extension_produces_aligned_site");
	local synth = { refunded_total = 0 };
	local ext = gs._SweepFindExtensionDepotSite(trapped_tile, A, synth, 5);
	t.AssertTrue(ext != null && _aligned(ext, trapped_tile),
		"extension returns colinear aligned site " +
		(ext == null ? "(null)" :
		 "(front=" + ext.depot_front + " depot=" + ext.depot_tile +
		 " laid=" + ext.extension_tiles.len() + ")"));

	t.Case("extension_laid_rail");
	t.AssertTrue(ext != null && ext.extension_tiles.len() >= 1,
		"extension actually laid >= 1 connecting rail tile");
}
