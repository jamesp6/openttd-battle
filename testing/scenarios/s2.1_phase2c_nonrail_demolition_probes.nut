/*
 * s2.1_phase2c_nonrail_demolition_probes.nut — Stage 2.1 Phase 2c.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.1_tasks.md Phase 2.
 *
 * Demolition probe matrix extension: non-rail infrastructure tile
 * classes that the canonical fixture does NOT cover. Builds each
 * piece in a separate flat region north of the fixture (rail row at
 * by-4; non-rail infra goes at by-10..by-7).
 *
 * In scope here:
 *   - Road depot
 *   - Bus station
 *   - Truck station
 *   - Road tile (out-of-§S2-5-scope but worth recording)
 *   - HQ
 *
 * Out of scope here (need water / specific terrain — covered later):
 *   - Dock station, ship depot → Phase 5 (ship build-depot-and-sell).
 *   - Airport (with hangar/runway/taxi sub-tiles) → separate scenario.
 *
 * Expected verdicts (per concept.md §S2-5 + §S2-9 locks):
 *
 *   tile class       | puppet     | expected | reason
 *   -----------------|------------|----------|---------------------------
 *   road depot       | conqueror  | REFUSED  | universal foreign-tile NO
 *   bus station      | conqueror  | REFUSED  | same
 *   truck station    | conqueror  | REFUSED  | same
 *   road tile        | conqueror  | REFUSED  | same (out of §S2-5 scope)
 *   HQ tile          | conqueror  | REFUSED  | §S2-9 engine-blocked
 *   road depot       | victim     | CAN-DO   | §S2-5 sweep depends on it
 *   bus station      | victim     | CAN-DO   | same
 *   truck station    | victim     | CAN-DO   | same
 *   road tile        | victim     | CAN-DO   | trivial (own land)
 *   HQ tile          | victim     | REFUSED  | §S2-9 engine-blocked
 *                    |            |          | (even for own HQ)
 */
require("builder.nut");

function _wait_companies(n, max_polls) {
	for (local i = 0; i < max_polls; i++) {
		local found = [];
		for (local c = 0; c < 15; c++) {
			if (GSCompany.ResolveCompanyID(c) != GSCompany.COMPANY_INVALID) found.append(c);
		}
		if (found.len() >= n) return found;
		GSController.Sleep(10);
	}
	return [];
}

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

function _probe(t, puppet, tile, expect_refused, label) {
	local ok;
	{
		local cm = GSCompanyMode(puppet);
		ok = GSTile.DemolishTile(tile);
	}
	local err_id  = GSError.GetLastError();
	local err_str = GSError.GetLastErrorString();
	local verdict = ok ? "CAN-DO" : "REFUSED";
	local err_blob = ok ? "" : (" err=" + err_id + " err_str='" + err_str + "'");
	local tx = GSMap.GetTileX(tile), ty = GSMap.GetTileY(tile);
	GSLog.Info("[verdict] " + label + " puppet=" + puppet +
	           " tile=(" + tx + "," + ty + ") -> " + verdict + err_blob);

	t.Case("probe_" + label);
	if (expect_refused) {
		t.AssertTrue(!ok, "expected REFUSED; got " + verdict + err_blob);
	} else {
		t.AssertTrue(ok, "expected CAN-DO; got " + verdict + err_blob);
	}
}

// Pick the first usable road type by scanning the IDs 0..63 the same
// way SpikeBuilder picks a rail type.
function _resolve_road_type() {
	for (local rt = 0; rt < 64; rt++) {
		GSRoad.SetCurrentRoadType(rt);
		if (GSRoad.GetCurrentRoadType() == rt) return rt;
	}
	return -1;
}

function RunTests(t) {
	local comps = _wait_companies(2, 300);
	t.Case("two_companies");
	t.AssertTrue(comps.len() >= 2, null);
	if (comps.len() < 2) return;
	local victim    = comps[0];
	local conqueror = comps[1];

	// Use SpikeBuilder for cash top-up + auto-locate. We don't need
	// the rail fixture itself for Phase 2c, but BuildAll's resolution
	// of base coordinates anchors the non-rail layout. Train parked.
	local b = SpikeBuilder(victim, t, false);
	if (!b.BuildAll()) return;

	// --- Layout flat 12x4 region north of rail row -----------------------
	// Search anchored at (b.base_x, b.base_y - 10) — well north of the
	// rail row at by-4, clear of the canonical fixture's bounding box.
	local target_x = b.base_x;
	local target_y = b.base_y - 10;
	local road_nw = _find_flat_rect(target_x, target_y, 12, 4, 30);
	t.Case("road_region_found");
	t.AssertTrue(road_nw != GSMap.TILE_INVALID,
		"flat 12x4 region for road infra near (" + target_x + "," + target_y + ")");
	if (road_nw == GSMap.TILE_INVALID) return;
	local rx = GSMap.GetTileX(road_nw);
	local ry = GSMap.GetTileY(road_nw);
	GSLog.Info("[phase2c] road region NW=(" + rx + "," + ry + ")");

	// Layout inside the 12x4 region (NW corner at (rx, ry)):
	//   road row at y = ry+1, x = rx..rx+11
	//   road depot at (rx+0, ry) facing (rx+0, ry+1)
	//   bus station at (rx+2, ry) facing (rx+2, ry+1)
	//   truck station at (rx+4, ry) facing (rx+4, ry+1)
	//   road tile probe target = (rx+6, ry+1) (middle of road row)
	//   HQ at (rx+8, ry+2)..(rx+9, ry+3) — 2x2 south of road row,
	//   leaves the road row intact for road probe.

	local road_depot_tile  = GSMap.GetTileIndex(rx + 0, ry + 0);
	local road_depot_front = GSMap.GetTileIndex(rx + 0, ry + 1);
	local bus_station_tile = GSMap.GetTileIndex(rx + 2, ry + 0);
	local bus_station_front = GSMap.GetTileIndex(rx + 2, ry + 1);
	local truck_station_tile = GSMap.GetTileIndex(rx + 4, ry + 0);
	local truck_station_front = GSMap.GetTileIndex(rx + 4, ry + 1);
	local road_probe_tile  = GSMap.GetTileIndex(rx + 6, ry + 1);
	local hq_tile          = GSMap.GetTileIndex(rx + 8, ry + 2);

	// --- Build road infra under victim ----------------------------------
	local road_type = _resolve_road_type();
	t.Case("road_type_resolved");
	t.AssertTrue(road_type != -1, "found a buildable road type");
	if (road_type == -1) return;

	local road_built = true;
	local depot_built = false, bus_built = false, truck_built = false, hq_built = false;
	{
		local cm = GSCompanyMode(victim);
		GSRoad.SetCurrentRoadType(road_type);

		// Build the contiguous road row at y = ry+1.
		// BuildRoad(from, to) lays road from one tile to the next.
		// Iterate to ensure each adjacent segment connects properly.
		for (local x = rx; x <= rx + 11 - 1; x++) {
			local a = GSMap.GetTileIndex(x, ry + 1);
			local c = GSMap.GetTileIndex(x + 1, ry + 1);
			if (!GSRoad.BuildRoad(a, c)) {
				GSLog.Warning("[phase2c] BuildRoad(" + x + "->" + (x+1) +
				              ") failed: err=" + GSError.GetLastError());
				road_built = false;
			}
		}

		depot_built = GSRoad.BuildRoadDepot(road_depot_tile, road_depot_front);
		bus_built = GSRoad.BuildRoadStation(
			bus_station_tile, bus_station_front,
			GSRoad.ROADVEHTYPE_BUS, GSStation.STATION_NEW);
		truck_built = GSRoad.BuildRoadStation(
			truck_station_tile, truck_station_front,
			GSRoad.ROADVEHTYPE_TRUCK, GSStation.STATION_NEW);
		hq_built = GSCompany.BuildCompanyHQ(hq_tile);
	}

	t.Case("road_row_built");
	t.AssertTrue(road_built, "11 road segments connected on y=ry+1");
	t.Case("road_depot_built");
	t.AssertTrue(depot_built, "road depot at (rx, ry) facing south: err=" +
		GSError.GetLastError());
	t.Case("bus_station_built");
	t.AssertTrue(bus_built, "bus station at (rx+2, ry): err=" +
		GSError.GetLastError());
	t.Case("truck_station_built");
	t.AssertTrue(truck_built, "truck station at (rx+4, ry): err=" +
		GSError.GetLastError());
	t.Case("hq_built");
	t.AssertTrue(hq_built, "HQ at (rx+8, ry+2): err=" +
		GSError.GetLastError());
	if (!road_built || !depot_built || !bus_built || !truck_built || !hq_built) return;

	// --- Pass 1: conqueror — intact infra. Universal REFUSED. -----------
	_probe(t, conqueror, road_depot_tile,    true, "c_road_depot");
	_probe(t, conqueror, bus_station_tile,   true, "c_bus_station");
	_probe(t, conqueror, truck_station_tile, true, "c_truck_station");
	_probe(t, conqueror, road_probe_tile,    true, "c_road_tile");
	_probe(t, conqueror, hq_tile,            true, "c_hq");

	// --- Pass 2: victim — sweep mechanic + §S2-9 HQ lock ----------------
	_probe(t, victim, hq_tile,            true,  "v_hq");
	_probe(t, victim, road_depot_tile,    false, "v_road_depot");
	_probe(t, victim, bus_station_tile,   false, "v_bus_station");
	_probe(t, victim, truck_station_tile, false, "v_truck_station");
	_probe(t, victim, road_probe_tile,    false, "v_road_tile");
}
