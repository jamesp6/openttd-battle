/*
 * s2.3b_extension_path.nut — Stage 2.3b depot placement, no signal gap.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3b_tasks.md Phase 4 + playtest 2026-06-21.
 *
 * History: this scenario formerly verified that the extension-rail
 * fallback laid a connecting tile when the track ended at the train,
 * leaving a one-tile gap for the (now-removed) divider signal. With
 * the crash mechanic gone, no gap is needed — the depot fronts the
 * train's track end DIRECTLY (depot_front == trapped tile), so no
 * extra "unnecessary piece of track" is built.
 *
 * Fixture: a single plain-rail stub in scratch flat land with clear
 * land on both sides. The track ends at the stub tile, so the depot
 * site finder returns a depot on the immediately-adjacent clear tile,
 * fronting the stub itself, with zero extension tiles laid.
 */
require("modgs.nut");
require("builder.nut");
require("sweep_fixture.nut");

// Aligned-site predicate (matches s2.3b_crash_geometry). depot_front
// may equal the trapped tile (direct front, no gap).
function _aligned(info, trapped) {
	if (info == null) return false;
	local mx = GSMap.GetMapSizeX();
	local f = info.depot_front, d = info.depot_tile;
	local fd = d - f;
	if (fd != 1 && fd != -1 && fd != mx && fd != -mx) return false;
	local toward = -fd;
	local cur = f;
	for (local i = 0; i < 40; i++) {
		if (cur == trapped) return true;
		if (!GSRail.IsRailTile(cur)) return false;
		cur += toward;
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

	// Scratch strip: build a single plain rail at the middle so both
	// neighbours are clear (track ends at the stub).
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

	// Adjacent finder returns a depot on the immediately-adjacent clear
	// tile, fronting the stub directly — no intermediate track.
	t.Case("adjacent_site_found");
	local adj = gs._SweepFindAdjacentDepotSite(trapped_tile);
	t.AssertTrue(adj != null && _aligned(adj, trapped_tile),
		"adjacent finder returns aligned site " +
		(adj == null ? "(null)" :
		 "(front=" + adj.depot_front + " depot=" + adj.depot_tile + ")"));

	t.Case("no_unnecessary_track");
	t.AssertTrue(adj != null && adj.depot_front == trapped_tile &&
		adj.extension_tiles.len() == 0,
		"depot fronts the train's track end directly, zero extension " +
		"tiles laid (front=" + (adj == null ? "?" : adj.depot_front) +
		" trapped=" + trapped_tile + ")");

	// depot tile is immediately adjacent to the stub (one unit step).
	t.Case("depot_adjacent_to_stub");
	if (adj != null) {
		local diff = adj.depot_tile - adj.depot_front;
		t.AssertTrue(diff == 1 || diff == -1 ||
			diff == GSMap.GetMapSizeX() || diff == -GSMap.GetMapSizeX(),
			"depot one unit step from its front (diff=" + diff + ")");
	}
}
