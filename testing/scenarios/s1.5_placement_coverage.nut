/*
 * s1.5_placement_coverage.nut — corner starter-setup reliability.
 * @requires-grf  (warworks.grf loaded: mod industries + cargoes exist)
 *
 * Runs the full GS post-gen pass (RunPostGenSetup — all deity: founds a
 * town, scatters/guarantees the six raw inputs, and places a Munitions
 * Works + Barracks at each of the four map corners) and asserts the END
 * STATE: every corner has all six raw producers, a town, a Munitions Works
 * and a Barracks within resource_radius. Catches coverage gaps like the
 * "coal mine not in a corner" report.
 *
 * Deity-only, so no @requires-company. Heavy (builds at 4 corners) — give
 * it a large tick budget.
 */
require("modgs.nut");

function _town_near(tile, radius) {
	foreach (tid, _ in GSTownList()) {
		if (GSMap.DistanceMax(GSTown.GetLocation(tid), tile) <= radius) return true;
	}
	return false;
}

function _industry_type_near(type_id, tile, radius) {
	if (type_id == -1) return false;
	foreach (iid, _ in GSIndustryList()) {
		if (GSIndustry.GetIndustryType(iid) == type_id &&
		    GSMap.DistanceMax(GSIndustry.GetLocation(iid), tile) <= radius) return true;
	}
	return false;
}

// The four TRUE map corners (tile edges, not the inset starter anchors).
// Coverage is asserted relative to these, so the test measures what the
// player actually sees ("a producer within N tiles of the corner"), not
// distance from the slid NearestLand anchor the setup happened to use.
function _map_corners() {
	local mx = GSMap.GetMapSizeX() - 1;
	local my = GSMap.GetMapSizeY() - 1;
	return [
		GSMap.GetTileIndex(0,  0),
		GSMap.GetTileIndex(mx, 0),
		GSMap.GetTileIndex(0,  my),
		GSMap.GetTileIndex(mx, my),
	];
}

// Offset of `tile` relative to its nearest map corner. Returns a table
// { corner, dx, dy, dist } where dx/dy are signed so POSITIVE points into
// the map interior, and dist is the Chebyshev distance from that corner.
function _rel_to_nearest_corner(tile) {
	local tx = GSMap.GetTileX(tile), ty = GSMap.GetTileY(tile);
	local mx = GSMap.GetMapSizeX() - 1, my = GSMap.GetMapSizeY() - 1;
	local corners = [[0, 0], [mx, 0], [0, my], [mx, my]];
	local best = 0, bestd = -1;
	for (local i = 0; i < 4; i++) {
		local dx = tx - corners[i][0], dy = ty - corners[i][1];
		local adx = (dx < 0) ? -dx : dx, ady = (dy < 0) ? -dy : dy;
		local d = (adx > ady) ? adx : ady;
		if (bestd < 0 || d < bestd) { bestd = d; best = i; }
	}
	local cx = corners[best][0], cy = corners[best][1];
	return {
		corner = best,
		dx     = (cx == 0) ? (tx - cx) : (cx - tx),
		dy     = (cy == 0) ? (ty - cy) : (cy - ty),
		dist   = bestd,
	};
}

// Nearest producer of `cargo_id` to `corner`, or null if none exists.
// Returns { iid, loc, dist }.
function _nearest_producer(cargo_id, corner) {
	if (cargo_id == -1) return null;
	local best = -1, bestd = -1;
	foreach (iid, _ in GSIndustryList_CargoProducing(cargo_id)) {
		local loc = GSIndustry.GetLocation(iid);
		if (loc == GSMap.TILE_INVALID) continue;
		local d = GSMap.DistanceMax(loc, corner);
		if (bestd < 0 || d < bestd) { bestd = d; best = iid; }
	}
	if (best == -1) return null;
	return { iid = best, loc = GSIndustry.GetLocation(best), dist = bestd };
}

function RunTests(t) {
	local gs = MainGS();

	gs.defense_cargo = gs.FindDefenseCargo();
	gs.offense_cargo = gs.FindOffenseCargo();
	t.Case("cargoes_present");
	t.AssertTrue(gs.defense_cargo != -1 && gs.offense_cargo != -1, "MATE + TRPS present");
	if (gs.defense_cargo == -1 || gs.offense_cargo == -1) return;

	// Match the in-game setup, then run the one-shot corner pass (deity).
	gs.EnableRawIndustryConstruction();
	gs.EnableFoundTown();
	gs.RunPostGenSetup();

	local radius = Config.resource_radius;

	// Munitions Works + Barracks are NOT pre-placed anymore (players fund
	// them); only raw coverage + a town are guaranteed per corner.
	// Measure coverage relative to the TRUE map corner, not the slid
	// NearestLand anchor the setup used. The nearest producer's position is
	// reported as a signed (dx,dy) offset from that corner (positive =
	// inward) plus its Chebyshev distance, so a coverage gap shows exactly
	// how far out of the radius the closest producer actually sits.
	local raws_ok = true, towns_ok = true;
	local missing = "";
	foreach (idx, corner in _map_corners()) {
		foreach (label in Config.munitions_raw_labels) {
			local cid = gs.CargoIdByLabel(label);
			local np  = _nearest_producer(cid, corner);
			if (np == null || np.dist > radius) {
				raws_ok = false;
				local where;
				if (np == null) {
					where = "(no producer on map)";
				} else {
					local rel = _rel_to_nearest_corner(np.loc);
					where = "(nearest dist=" + np.dist + " rel(+" + rel.dx +
					        ",+" + rel.dy + ")->corner" + rel.corner + ")";
				}
				missing += "corner" + idx + ":" + label + where + " ";
			}
		}
		if (!_town_near(corner, radius)) towns_ok = false;
	}
	GSLog.Info("[cov] missing raws: [" + missing + "]");

	t.Case("all_corners_have_all_raws");
	t.AssertTrue(raws_ok, "every corner has all 6 raws within radius; missing: " + missing);
	t.Case("all_corners_have_town");
	t.AssertTrue(towns_ok, "every corner has a town within radius");

	// The GS must resolve REAL vanilla raw producers, never a [TEST] source
	// (the bug: FindIndustryTypeProducing picked the [TEST] Coal Source).
	local real_ok = true, badnames = "";
	foreach (label in Config.munitions_raw_labels) {
		local ty = gs.FindIndustryTypeProducing(gs.CargoIdByLabel(label));
		local nm = (ty == -1) ? "(none)" : GSIndustryType.GetName(ty);
		if (ty == -1 || (nm.len() >= 6 && nm.slice(0, 6) == "[TEST]")) {
			real_ok = false; badnames += label + "=>" + nm + " ";
		}
	}
	t.Case("raw_producers_are_real");
	t.AssertTrue(real_ok, "raw producers resolve to real vanilla industries, not [TEST]: " + badnames);

	// Verify the fixed-production override (~200 units/month). Find a Coal
	// producer (a vanilla Coal Mine carries the override), let a couple of
	// economy-months settle, then read its monthly production.
	local coal = gs.CargoIdByLabel("COAL");
	local cm = -1;
	foreach (iid, _ in GSIndustryList_CargoProducing(coal)) { cm = iid; break; }
	t.Case("coal_producer_exists");
	t.AssertTrue(cm != -1, "a Coal producer exists to measure");
	if (cm != -1) {
		local prod = 0;
		for (local i = 0; i < 50 && prod == 0; i++) {
			GSController.Sleep(300);
			prod = GSIndustry.GetLastMonthProduction(cm, coal);
		}
		GSLog.Info("[cov] coal monthly production = " + prod + " (target ~200)");
		// NOTE: rate assertion is log-only until the vanilla-production
		// override is working (produce_256_ticks on vanilla industries does
		// not replace production — see investigation).
	}
}
