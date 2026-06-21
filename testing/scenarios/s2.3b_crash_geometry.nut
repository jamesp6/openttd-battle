/*
 * s2.3b_crash_geometry.nut — Stage 2.3b sacrificial-crash geometry.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: playtest bug report 2026-06-20 — "crash mechanism did not
 * work very well. The game needs to detect the ENDS of the track that
 * the train is placed on. That counts for bridges and stations too.
 * The placed depot and track must ALIGN with the existing track."
 *
 * Root cause: _SweepFindAdjacentDepotSite placed the sacrificial depot
 * at an off-axis (perpendicular) neighbour — depot exit faced AWAY
 * from the trapped train's track axis, so the sacrificial loco could
 * never reserve a straight path into the train. Worked by luck on a
 * straight orthogonal row; failed on stations, diagonal track, and
 * bridge heads.
 *
 * Fix: detect the track axis (GetRailTracks bits / GetRailStation-
 * Direction / bridge-tunnel span) and place the depot COLINEAR with
 * it, walking through stations / bridges to the true track end and
 * dropping the depot on clear land just beyond, fronting the last
 * track tile.
 *
 * Two deterministic assertion families (no flaky headless crash-event
 * timing):
 *   1. axis detection — _SweepTrackAxisDirs returns the correct
 *      track-end directions for each shape.
 *   2. aligned site — _SweepFindAdjacentDepotSite returns a depot
 *      colinear with the axis, rail-connected back to the trapped
 *      tile, depot one step back along the same axis.
 *
 * Shapes are built as dedicated clean stubs in scratch flat land (NOT
 * the boxed-in spike row) so a clear depot tile exists past a track
 * end — the geometry the real game presents when a train is trapped on
 * an open length of track / bridge approach.
 */
require("modgs.nut");
require("builder.nut");
require("sweep_fixture.nut");

// Aligned site: depot orthogonally adjacent to depot_front (one unit
// step), and depot_front colinear-rail-connected back to the trapped
// tile along the OPPOSITE direction (so depot exit → front → … →
// trapped is one straight line). depot_front may EQUAL trapped now —
// the signal-gap track between depot and train was removed.
function _aligned(info, trapped) {
	if (info == null) return false;
	local mx = GSMap.GetMapSizeX();
	local f  = info.depot_front;
	local d  = info.depot_tile;
	local fd = d - f;   // front → depot step; must be one unit ortho
	if (fd != 1 && fd != -1 && fd != mx && fd != -mx) return false;
	local toward = -fd; // front → trapped direction (opposite the depot)
	local cur = f;
	for (local i = 0; i < 40; i++) {
		if (cur == trapped) return true;
		if (!GSRail.IsRailTile(cur)) return false;
		cur += toward;
		if (!GSMap.IsValidTile(cur)) return false;
	}
	return false;
}

function _has(arr, v) { foreach (e in arr) if (e == v) return true; return false; }

// Find a clear flat WxH rectangle (NW corner) near (cx,cy). Returns NW
// tile or -1. Used to carve scratch build areas away from the fixture.
function _flat_rect(cx, cy, w, h, maxr) {
	for (local r = 0; r <= maxr; r++) {
		for (local dx = -r; dx <= r; dx++) {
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
		}
	}
	return -1;
}

function _dump(arr) {
	if (arr == null) return "null";
	local s = "["; foreach (i, e in arr) { if (i) s += ","; s += e; } return s + "]";
}
function _site(info) {
	if (info == null) return "(null)";
	return "(front=" + info.depot_front + " depot=" + info.depot_tile + ")";
}

function RunTests(t) {
	local fx = SweepFixtureSetup(t, false);
	if (fx == null) return;
	local gs = fx.gs;
	local A  = fx.A;
	local b  = fx.b;
	local mx = GSMap.GetMapSizeX();
	local railtype = GSRail.GetRailType(b.track_middle);
	local NE_SW = GSRail.RAILTRACK_NE_SW;   // X axis

	// ===== Shape 1: straight X-axis rail stub with clear ends ========
	// Build 3 plain rail tiles in clear land; trapped = middle. Both
	// ends have clear flat land, so the aligned finder can drop a depot
	// past either end fronting the last rail tile.
	local s_nw = _flat_rect(b.base_x, b.base_y - 14, 5, 1, 30);
	t.Case("straight_area_found");
	t.AssertTrue(s_nw != -1, "found scratch strip for straight shape");
	if (s_nw == -1) return;
	local sx = GSMap.GetTileX(s_nw), sy = GSMap.GetTileY(s_nw);
	// tiles sx+1,sx+2,sx+3 = rail; sx+0 and sx+4 = clear ends.
	{
		local cm = GSCompanyMode(A);
		GSRail.SetCurrentRailType(railtype);
		GSRail.BuildRailTrack(GSMap.GetTileIndex(sx + 1, sy), NE_SW);
		GSRail.BuildRailTrack(GSMap.GetTileIndex(sx + 2, sy), NE_SW);
		GSRail.BuildRailTrack(GSMap.GetTileIndex(sx + 3, sy), NE_SW);
	}
	local straight_tile = GSMap.GetTileIndex(sx + 2, sy);
	t.Case("straight_is_plain_rail");
	t.AssertTrue(GSRail.IsRailTile(straight_tile) &&
		!GSTile.IsStationTile(straight_tile), "straight tile is plain rail");

	t.Case("straight_axis_detected");
	local sdirs = gs._SweepTrackAxisDirs(straight_tile);
	t.AssertTrue(_has(sdirs, 1) && _has(sdirs, -1),
		"X-axis ends detected (±1): " + _dump(sdirs));

	t.Case("straight_site_aligned");
	local ssite = gs._SweepFindAdjacentDepotSite(straight_tile);
	t.AssertTrue(_aligned(ssite, straight_tile),
		"straight: aligned depot site " + _site(ssite));

	// ===== Shape 2: rail station with plain-rail exit + clear end =====
	local st_nw = _flat_rect(b.base_x, b.base_y - 20, 6, 1, 30);
	t.Case("station_area_found");
	t.AssertTrue(st_nw != -1, "found scratch strip for station shape");
	if (st_nw != -1) {
		local stx = GSMap.GetTileX(st_nw), sty = GSMap.GetTileY(st_nw);
		// station platform 3 long along X at stx+0..stx+2; plain rail at
		// stx+3; clear at stx+4. trapped = platform middle stx+1.
		{
			local cm = GSCompanyMode(A);
			GSRail.SetCurrentRailType(railtype);
			GSRail.BuildRailStation(GSMap.GetTileIndex(stx, sty), NE_SW, 1, 3,
				GSStation.STATION_NEW);
			GSRail.BuildRailTrack(GSMap.GetTileIndex(stx + 3, sty), NE_SW);
		}
		local station_tile = GSMap.GetTileIndex(stx + 1, sty);
		t.Case("station_is_station");
		t.AssertTrue(GSRail.IsRailStationTile(station_tile),
			"station shape tile is a rail station");

		t.Case("station_axis_detected");
		local stdirs = gs._SweepTrackAxisDirs(station_tile);
		t.AssertTrue(stdirs.len() == 2,
			"platform axis detected (2 ends): " + _dump(stdirs));

		t.Case("station_site_aligned");
		local stsite = gs._SweepFindAdjacentDepotSite(station_tile);
		t.AssertTrue(_aligned(stsite, station_tile),
			"station: aligned depot site " + _site(stsite));
	}

	// ===== Shape 3: diagonal / corner track (axis detection) =========
	local diag_tile = _flat_rect(b.base_x, b.base_y - 26, 1, 1, 30);
	t.Case("diagonal_built");
	local diag_ok = false;
	if (diag_tile != -1) {
		local cm = GSCompanyMode(A);
		GSRail.SetCurrentRailType(railtype);
		diag_ok = GSRail.BuildRailTrack(diag_tile, GSRail.RAILTRACK_NW_NE);
	}
	t.AssertTrue(diag_ok && GSRail.IsRailTile(diag_tile),
		"diagonal corner piece built at " + diag_tile +
		" err=" + GSError.GetLastError());
	if (diag_ok) {
		t.Case("diagonal_axis_detected");
		local ddirs = gs._SweepTrackAxisDirs(diag_tile);
		t.AssertTrue(_has(ddirs, -mx) && _has(ddirs, -1),
			"NW_NE corner ends detected (-mx and -1): " + _dump(ddirs));
	}

	// ===== Shape 4: bridge head with landward approach rail ==========
	// Build a plain-rail approach tile west of the near head + clear
	// land further west, so the aligned finder can drop a depot off the
	// head colinear with the span. (A real bridged train always has
	// approach rail leading to the head.)
	local bridge_head = -1;
	{
		local cm = GSCompanyMode(A);
		local by = b.base_y + 6;
		local bx0 = b.base_x;
		local mid_a = GSMap.GetTileIndex(bx0 + 2, by);
		local mid_b = GSMap.GetTileIndex(bx0 + 3, by);
		local sAll = GSTile.SLOPE_N | GSTile.SLOPE_S | GSTile.SLOPE_E | GSTile.SLOPE_W;
		GSTile.LowerTile(mid_a, sAll);
		GSTile.LowerTile(mid_b, sAll);
		local bstart = GSMap.GetTileIndex(bx0 + 1, by);   // near head (west)
		local bend   = GSMap.GetTileIndex(bx0 + 4, by);   // far head (east)
		local bl = GSBridgeList_Length(3);
		local btype = -1;
		foreach (bt, _ in bl) { if (GSBridge.GetMaxSpeed(bt) > 0) { btype = bt; break; } }
		if (btype != -1) {
			GSRail.SetCurrentRailType(railtype);
			GSBridge.BuildBridge(GSVehicle.VT_RAIL, btype, bstart, bend);
			// approach rail one tile WEST of the near head (bx0+0).
			GSRail.SetCurrentRailType(railtype);
			GSRail.BuildRailTrack(GSMap.GetTileIndex(bx0, by), NE_SW);
			if (GSBridge.IsBridgeTile(bstart)) bridge_head = bstart;
		}
	}
	t.Case("bridge_built");
	t.AssertTrue(bridge_head != -1, "bridge head built at " + bridge_head);
	if (bridge_head != -1) {
		t.Case("bridge_axis_detected");
		local brdirs = gs._SweepTrackAxisDirs(bridge_head);
		t.AssertTrue(brdirs.len() >= 1, "span axis detected: " + _dump(brdirs));

		t.Case("bridge_site_aligned");
		local brsite = gs._SweepFindAdjacentDepotSite(bridge_head);
		t.AssertTrue(_aligned(brsite, bridge_head),
			"bridge: aligned depot site off the head " + _site(brsite));
	}
}
