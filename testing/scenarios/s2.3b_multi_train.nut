/*
 * s2.3b_multi_train.nut — Stage 2.3b simultaneous multi-train eviction.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: playtest 2026-06-21 — "each train is handled one at a time;
 * can all be handled simultaneously?"
 *
 * _SweepTrappedTrains now dispatches EVERY trapped train first (build
 * depot if needed + SendVehicleToDepot, no waiting), then runs a single
 * shared poll loop that force-sells each as it parks. This test seeds
 * THREE trapped trains and asserts all three are evicted in one
 * _SweepTrappedTrains call.
 *
 * Each train is built in its own depot on its own short rail line, so
 * every train has a reachable depot (send-first path). They are seeded
 * into trapped_tiles and evicted in a single pass.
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
				for (local px = 0; px < w && ok; px++)
					for (local py = 0; py < h && ok; py++) {
						local tl = GSMap.GetTileIndex(ox + px, oy + py);
						if (!GSMap.IsValidTile(tl) || !GSTile.IsBuildable(tl) ||
						    GSTile.GetSlope(tl) != GSTile.SLOPE_FLAT) ok = false;
					}
				if (ok) return GSMap.GetTileIndex(ox, oy);
			}
	return -1;
}

function _find_loco(railtype) {
	foreach (e, _ in GSEngineList(GSVehicle.VT_RAIL)) {
		if (!GSEngine.IsBuildable(e)) continue;
		if (GSEngine.IsWagon(e)) continue;
		if (GSEngine.HasPowerOnRail(e, railtype)) return e;
	}
	return -1;
}

// Build a depot + 3-tile rail line + one loco for company A. Returns
// the loco vid (or -1). Layout from NW corner (nw), eastward:
//   x0 depot (front x1) | x1 x2 x3 rail
function _build_train(A, railtype, nw) {
	local bx = GSMap.GetTileX(nw), by = GSMap.GetTileY(nw);
	local depot = GSMap.GetTileIndex(bx, by);
	local front = GSMap.GetTileIndex(bx + 1, by);
	local loco_e = _find_loco(railtype);
	if (loco_e == -1) return -1;
	local vid = -1;
	{
		local cm = GSCompanyMode(A);
		GSRail.SetCurrentRailType(railtype);
		GSRail.BuildRailDepot(depot, front);
		for (local i = 1; i <= 3; i++) {
			GSRail.BuildRailTrack(GSMap.GetTileIndex(bx + i, by),
				GSRail.RAILTRACK_NE_SW);
		}
		vid = GSVehicle.BuildVehicle(depot, loco_e);
		// Launch it onto the track so it is NOT sitting in the depot
		// when seeded (a real stranded train is on foreign rail).
		if (GSVehicle.IsValidVehicle(vid)) GSVehicle.StartStopVehicle(vid);
	}
	return vid;
}

function RunTests(t) {
	local fx = SweepFixtureSetup(t, false);
	if (fx == null) return;
	local gs = fx.gs;
	local A  = fx.A;
	local railtype = GSRail.GetRailType(fx.b.track_middle);

	// Build three independent train+depot setups in scratch land.
	local locos = [];
	local rows = [-14, -18, -22];   // y-offsets from fixture base
	foreach (i, dy in rows) {
		local nw = _flat_rect(fx.b.base_x, fx.b.base_y + dy, 5, 1, 30);
		t.Case("train_area_" + i + "_found");
		t.AssertTrue(nw != -1, "found scratch strip " + i);
		if (nw == -1) return;
		local vid = _build_train(A, railtype, nw);
		t.Case("train_" + i + "_built");
		t.AssertTrue(GSVehicle.IsValidVehicle(vid),
			"loco " + i + " built (vid=" + vid + ")");
		if (!GSVehicle.IsValidVehicle(vid)) return;
		locos.append(vid);
	}

	// Wait until every loco has left its depot and is on the track.
	t.Case("all_trains_on_track");
	local all_out = false;
	for (local i = 0; i < 400 && !all_out; i++) {
		all_out = true;
		foreach (vid in locos) {
			if (GSVehicle.IsStoppedInDepot(vid)) all_out = false;
		}
		if (!all_out) GSController.Sleep(10);
	}
	t.AssertTrue(all_out, "all 3 locos departed their depots onto track");

	// Seed all three as trapped at their current on-track tiles.
	gs.last_sweep_stats = {};
	local trapped = [];
	foreach (vid in locos) {
		trapped.append({ tile = GSVehicle.GetLocation(vid), vid = vid });
	}
	gs.last_sweep_stats[A] <- {
		attempted = 0, cleared = 0, refused = 0, refunded_total = 0,
		rail = 0, signal_only = 0, waypoint = 0, station = 0,
		depot = 0, airport = 0, bridge = 0, tunnel = 0,
		cargo_news = 0, in_grace = false, detected = 3,
		cargo_news_for = {},
		trains_sold = 0, trains_crashed = 0, trains_evicted = 0,
		trains_deferred = 0, trapped_tiles = trapped,
	};

	// One call must evict ALL three.
	gs._SweepTrappedTrains(A, gs.last_sweep_stats[A]);

	local stats = gs.last_sweep_stats[A];
	GSLog.Info("[multi_train] evicted=" + stats.trains_evicted +
	           " deferred=" + stats.trains_deferred);

	t.Case("all_three_evicted_one_pass");
	t.AssertEq(3, stats.trains_evicted,
		"all 3 trains evicted in a single pass (got " +
		stats.trains_evicted + ")");

	t.Case("all_locos_sold");
	local all_gone = true;
	foreach (vid in locos) {
		if (GSVehicle.IsValidVehicle(vid)) all_gone = false;
	}
	t.AssertTrue(all_gone, "every loco vid force-sold (no longer valid)");

	// Cleanup phase: the original infrastructure each train was blocking
	// (its seeded tile) is demolished in the same pass once the train is
	// gone.
	t.Case("blocked_tiles_cleared");
	local all_cleared = true;
	local left = "";
	foreach (e in trapped) {
		if (GSRail.IsRailTile(e.tile)) {
			all_cleared = false;
			left += " " + e.tile;
		}
	}
	t.AssertTrue(all_cleared,
		"original blocked rail tiles demolished post-eviction (left:" +
		left + ")");
}
