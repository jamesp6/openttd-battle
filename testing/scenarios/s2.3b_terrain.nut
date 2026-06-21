/*
 * s2.3b_terrain.nut — Stage 2.3b uneven-terrain handling.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: playtest 2026-06-21 — "no handling for uneven terrain."
 *
 * A rail depot needs a flat tile. Before this work the depot-site
 * finders required SLOPE_FLAT, so on hilly ground no site was found
 * and stranded trains were never evicted. The fix: the finders now
 * accept any buildable tile, and _SweepEvacuateTrapped flattens the
 * chosen depot tile (GSTile.LevelTiles) before building.
 *
 * These tests create slopes DETERMINISTICALLY with GSTile.RaiseTile on
 * scratch flat land (seed-independent) and verify:
 *   1. _SweepFlattenTile flattens every single-corner slope type
 *      (N / S / E / W) and the two-corner combinations.
 *   2. A rail depot can be built on a tile that started sloped, after
 *      the flatten step.
 *   3. End-to-end: a rail stub whose only depot candidate is sloped
 *      still yields an aligned, buildable depot site (finder returns
 *      it; flatten + BuildRailDepot succeed).
 */
require("modgs.nut");
require("builder.nut");
require("sweep_fixture.nut");

// Find a clear flat WxH rectangle (NW corner) near (cx,cy) or -1.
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
	local b  = fx.b;
	local railtype = GSRail.GetRailType(b.track_middle);
	local synth = { refunded_total = 0 };

	// Lift the per-company terraform throttle for the test so the many
	// deliberate RaiseTile + flatten operations below aren't starved by
	// the default 12-tile burst budget. (Production keeps the throttle;
	// _SweepFlattenTile simply defers a train to next month when the
	// budget is momentarily exhausted.)
	GSGameSettings.SetValue("construction.terraform_frame_burst", 65000);
	GSGameSettings.SetValue("construction.terraform_per_64k_frames", 65000);

	// ===== Part 1: flatten every slope type =========================
	// A roomy flat scratch field; raise a distinct tile per slope type,
	// keeping a 1-tile margin so neighbouring shared corners don't
	// interfere with the next case.
	local field = _flat_rect(b.base_x, b.base_y - 24, 12, 3, 30);
	t.Case("terrain_field_found");
	t.AssertTrue(field != -1, "found flat scratch field for terrain tests");
	if (field == -1) return;
	local fxx = GSMap.GetTileX(field), fyy = GSMap.GetTileY(field);

	local slopes = [
		{ name = "N", s = GSTile.SLOPE_N },
		{ name = "S", s = GSTile.SLOPE_S },
		{ name = "E", s = GSTile.SLOPE_E },
		{ name = "W", s = GSTile.SLOPE_W },
		{ name = "NW", s = GSTile.SLOPE_N | GSTile.SLOPE_W },
		{ name = "SE", s = GSTile.SLOPE_S | GSTile.SLOPE_E },
	];

	foreach (i, sp in slopes) {
		// Spread cases 2 tiles apart along the field's top row.
		local tile = GSMap.GetTileIndex(fxx + i * 2, fyy);
		local raised;
		{
			local cm = GSCompanyMode(A);
			raised = GSTile.RaiseTile(tile, sp.s);
		}
		t.Case("slope_" + sp.name + "_created");
		t.AssertTrue(raised && GSTile.GetSlope(tile) != GSTile.SLOPE_FLAT,
			"slope " + sp.name + " created (raised=" + raised +
			" slope=" + GSTile.GetSlope(tile) + ")");
		if (!raised) continue;

		local flat = gs._SweepFlattenTile(tile, A, synth);
		t.Case("slope_" + sp.name + "_flattened");
		t.AssertTrue(flat && GSTile.GetSlope(tile) == GSTile.SLOPE_FLAT,
			"slope " + sp.name + " flattened back (slope=" +
			GSTile.GetSlope(tile) + ")");
	}

	// ===== Part 2: depot builds on a once-sloped tile ===============
	// Lay a 1-tile rail stub, raise the adjacent depot candidate, run
	// the finder (must still return it despite the slope), flatten +
	// build the depot, assert it lands.
	local strip = _flat_rect(b.base_x, b.base_y - 30, 4, 1, 30);
	t.Case("terrain_strip_found");
	t.AssertTrue(strip != -1, "found flat strip for sloped-depot test");
	if (strip != -1) {
		local sx = GSMap.GetTileX(strip), sy = GSMap.GetTileY(strip);
		local stub  = GSMap.GetTileIndex(sx + 1, sy);    // rail
		local depotc = GSMap.GetTileIndex(sx + 2, sy);   // depot candidate (east)
		{
			local cm = GSCompanyMode(A);
			GSRail.SetCurrentRailType(railtype);
			GSRail.BuildRailTrack(stub, GSRail.RAILTRACK_NE_SW);
			// Slope the depot candidate via its EAST corner — not shared
			// with the stub to its west, so the stub stays put. (Raising
			// the shared north corner left the candidate flat.)
			GSTile.LowerTile(depotc, GSTile.SLOPE_E);
		}
		t.Case("depot_candidate_sloped");
		t.AssertTrue(GSRail.IsRailTile(stub) &&
			GSTile.GetSlope(depotc) != GSTile.SLOPE_FLAT,
			"stub rail built + depot candidate is sloped (slope=" +
			GSTile.GetSlope(depotc) + ")");

		// Finder must return a site despite the slope (no SLOPE_FLAT gate).
		t.Case("finder_returns_sloped_site");
		local site = gs._SweepFindAdjacentDepotSite(stub);
		t.AssertTrue(site != null,
			"finder returns a candidate over sloped ground " +
			(site == null ? "(null)" : "(depot=" + site.depot_tile + ")"));

		if (site != null) {
			// Flatten + build, mirroring the eviction build step.
			local flat = gs._SweepFlattenTile(site.depot_tile, A, synth);
			t.Case("sloped_depot_flattened");
			t.AssertTrue(flat, "depot tile flattened before build");

			local built;
			{
				local cm = GSCompanyMode(A);
				GSRail.SetCurrentRailType(railtype);
				built = GSRail.BuildRailDepot(site.depot_tile, site.depot_front);
			}
			t.Case("depot_built_on_flattened_terrain");
			t.AssertTrue(built && GSRail.IsRailDepotTile(site.depot_tile),
				"rail depot built on the flattened tile (err=" +
				GSError.GetLastError() + ")");
		}
	}
}
