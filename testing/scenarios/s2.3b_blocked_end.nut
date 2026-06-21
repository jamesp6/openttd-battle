/*
 * s2.3b_blocked_end.nut — Stage 2.3b reachable-end depot placement.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: playtest bug 2026-06-21 (screenshot). A stranded foreign
 * train sat on a captured rail segment with the CONQUEROR'S STATION on
 * one end. The eviction built the sacrificial depot beyond that station
 * — unreachable, because the train cannot travel over another
 * company's station. Correct behaviour: build the depot at the OTHER
 * (own-track) end of the segment, which the train can reach.
 *
 * Fixture: company A owns a straight rail segment. Company B (the
 * conqueror) owns a station butting the WEST end of it. The trapped
 * tile is an A-owned rail tile in the middle. The depot-site finder
 * must:
 *   - NOT walk through B's station to the blocked west end;
 *   - return a depot at the EAST end, reachable over A's own rail.
 *
 * Asserts the returned site is east of the train and every tile on the
 * train -> depot_front path is owned by A (reachable).
 */
require("modgs.nut");
require("builder.nut");
require("sweep_fixture.nut");

function _flat_rect(cx, cy, w, h, maxr) {
	for (local r = 0; r <= maxr; r++)
		for (local dx = -r; dx <= r; dx++)
			for (local dy = -r; dy <= r; dy++) {
				if (r > 0 && dx > -r && dx < r && dy > -r && dy < r) continue;
				local ox = cx + dx, oy = cy + dy;
				if (ox < 3 || oy < 3) continue;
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
	local B  = fx.B;
	local railtype = GSRail.GetRailType(fx.b.track_middle);
	local NE_SW = GSRail.RAILTRACK_NE_SW;

	// Cash for B so it can build its blocking station.
	GSCompany.ChangeBankBalance(B, 100000000, GSCompany.EXPENSES_OTHER,
		GSMap.TILE_INVALID);

	// Scratch strip wide enough: clear west margin, B station, A rail
	// run, clear east margin.  layout along x (NW corner = nw):
	//   x0..x1 : B station (conqueror, blocks)
	//   x2..x6 : A rail (train segment)
	//   x7     : clear east end (depot should land here, front x6)
	local nw = _flat_rect(fx.b.base_x, fx.b.base_y - 18, 9, 1, 30);
	t.Case("strip_found");
	t.AssertTrue(nw != -1, "found scratch strip");
	if (nw == -1) return;
	local bx = GSMap.GetTileX(nw), by = GSMap.GetTileY(nw);
	local t0 = GSMap.GetTileIndex(bx + 0, by);
	local t1 = GSMap.GetTileIndex(bx + 1, by);
	local t2 = GSMap.GetTileIndex(bx + 2, by);
	local t4 = GSMap.GetTileIndex(bx + 4, by);
	local t6 = GSMap.GetTileIndex(bx + 6, by);

	// B builds a blocking station at the west end (x0..x1).
	local st_ok;
	{
		local cm = GSCompanyMode(B);
		GSRail.SetCurrentRailType(railtype);
		st_ok = GSRail.BuildRailStation(t0, NE_SW, 1, 2, GSStation.STATION_NEW);
	}
	t.Case("conqueror_station_built");
	t.AssertTrue(st_ok && GSTile.GetOwner(t1) == B,
		"B station built at west end (owner=" + GSTile.GetOwner(t1) +
		" B=" + B + " err=" + GSError.GetLastError() + ")");

	// A builds the rail segment x2..x6.
	{
		local cm = GSCompanyMode(A);
		GSRail.SetCurrentRailType(railtype);
		for (local i = 2; i <= 6; i++) {
			GSRail.BuildRailTrack(GSMap.GetTileIndex(bx + i, by), NE_SW);
		}
	}
	t.Case("A_segment_built");
	t.AssertTrue(GSRail.IsRailTile(t2) && GSRail.IsRailTile(t6) &&
		GSTile.GetOwner(t4) == A,
		"A rail segment x2..x6 built (owner mid=" + GSTile.GetOwner(t4) + ")");

	local trapped = t4;   // train sits here (A-owned)

	// Finder must avoid the west (B-blocked) end and return the east end.
	t.Case("site_found");
	local site = gs._SweepFindAdjacentDepotSite(trapped);
	t.AssertTrue(site != null,
		"finder returns a reachable site " +
		(site == null ? "(null)" :
		 "(front=" + site.depot_front + " depot=" + site.depot_tile + ")"));
	if (site == null) return;

	t.Case("site_on_east_reachable_end");
	t.AssertTrue(GSMap.GetTileX(site.depot_front) >= GSMap.GetTileX(trapped),
		"depot_front is on the east (own-track) side of the train " +
		"(front_x=" + GSMap.GetTileX(site.depot_front) +
		" trapped_x=" + GSMap.GetTileX(trapped) + ")");

	// Every tile from the train to depot_front must be A-owned (the
	// path the train will actually traverse to reach the depot).
	t.Case("path_all_owned_by_A");
	local step = (GSMap.GetTileX(site.depot_front) >= GSMap.GetTileX(trapped)) ? 1 : -1;
	local all_A = true;
	local cur = trapped;
	for (local i = 0; i < 20; i++) {
		if (GSTile.GetOwner(cur) != A) { all_A = false; break; }
		if (cur == site.depot_front) break;
		cur += step;
	}
	t.AssertTrue(all_A,
		"train -> depot_front path is entirely A-owned (reachable)");

	// depot tile is one unit step beyond depot_front (colinear).
	t.Case("depot_adjacent_to_front");
	local diff = site.depot_tile - site.depot_front;
	t.AssertTrue(diff == 1 || diff == -1,
		"depot one step past front along the line (diff=" + diff + ")");
}
