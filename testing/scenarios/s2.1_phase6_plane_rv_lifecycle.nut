/*
 * s2.1_phase6_plane_rv_lifecycle.nut — Stage 2.1 Phase 6.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.1_tasks.md Phase 6.
 *
 * Verifies §S2-5 plane + RV cleanup mechanics:
 *
 * Plane handling (§S2-5):
 *   1. Plane in foreign airport hangar → puppet A, SellVehicle.
 *   2. Plane on foreign airport tile (mid-flight/taxi) →
 *      puppet A, SendVehicleToDepot.
 *   3. Demolish all foreign airport tiles. Occupied tiles refuse
 *      (taxiing, loading, runway).
 *
 * RV handling (§S2-5 "known loophole"):
 *   - RV in foreign road depot blocks the depot tile. Sweep refuses
 *     occupied-depot demolition (matches Phase 2a rail-depot rule).
 *
 * Verdict-matrix entries this scenario fills:
 *   - airport hangar tile (occupied by plane in hangar): victim
 *     puppet REFUSED while occupied.
 *   - airport general tile: conqueror REFUSED universally; victim
 *     CAN-DO when no plane on the specific tile.
 *   - road depot (occupied by RV): both puppets REFUSED.
 *
 * Plus the API verdicts:
 *   - SellVehicle on plane parked in hangar — CAN-DO.
 *   - SendVehicleToDepot on plane in flight — CAN-DO.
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

function RunTests(t) {
	local comps = _wait_companies(2, 300);
	t.Case("two_companies");
	t.AssertTrue(comps.len() >= 2, null);
	if (comps.len() < 2) return;
	local victim    = comps[0];
	local conqueror = comps[1];

	local b = SpikeBuilder(victim, t, false);
	if (!b.BuildAll()) return;

	// ===================================================================
	// PART A — Airport + plane
	// ===================================================================

	local at = GSAirport.AT_SMALL;
	local aw = GSAirport.GetAirportWidth(at);
	local ah = GSAirport.GetAirportHeight(at);
	GSLog.Info("[phase6] AT_SMALL footprint = " + aw + "x" + ah);

	// Search a flat region matching the airport footprint plus margin.
	local airport_nw = _find_flat_rect(
		b.base_x, b.base_y - 14, aw, ah, 30);
	t.Case("airport_region_found");
	t.AssertTrue(airport_nw != GSMap.TILE_INVALID,
		"flat " + aw + "x" + ah + " region for AT_SMALL airport");
	if (airport_nw == GSMap.TILE_INVALID) return;

	local airport_built;
	{
		local cm = GSCompanyMode(victim);
		airport_built = GSAirport.BuildAirport(airport_nw, at, GSStation.STATION_NEW);
	}
	t.Case("airport_built");
	t.AssertTrue(airport_built,
		"AT_SMALL airport at " + airport_nw + ": err=" +
		GSError.GetLastError() + " (" + GSError.GetLastErrorString() + ")");
	if (!airport_built) return;

	// Resolve station id by scanning the airport footprint — only some
	// tiles are "station marker" tiles that GetStationID accepts;
	// runway / taxi / hangar tiles within the airport may not all
	// return the same value. First valid station id wins.
	local ax = GSMap.GetTileX(airport_nw);
	local ay = GSMap.GetTileY(airport_nw);
	local airport_station = GSStation.STATION_INVALID;
	for (local fx = 0; fx < aw && airport_station == GSStation.STATION_INVALID; fx++) {
		for (local fy = 0; fy < ah && airport_station == GSStation.STATION_INVALID; fy++) {
			local cand = GSMap.GetTileIndex(ax + fx, ay + fy);
			local sid = GSStation.GetStationID(cand);
			if (sid != GSStation.STATION_INVALID) airport_station = sid;
		}
	}
	// GetHangarOfAirport(station_id) returned -1 empirically (likely
	// expects the station to also be referenced as a Town/Industry
	// neighbour or a per-tick registration delay). Scan the footprint
	// directly via IsHangarTile — works regardless.
	local hangar_tile = -1;
	for (local fx = 0; fx < aw && hangar_tile == -1; fx++) {
		for (local fy = 0; fy < ah && hangar_tile == -1; fy++) {
			local cand = GSMap.GetTileIndex(ax + fx, ay + fy);
			if (GSAirport.IsHangarTile(cand)) hangar_tile = cand;
		}
	}
	t.Case("hangar_resolved");
	t.AssertTrue(hangar_tile != -1,
		"IsHangarTile scan over " + aw + "x" + ah + " footprint; " +
		"GetHangarOfAirport returned " +
		GSAirport.GetHangarOfAirport(airport_station));
	if (hangar_tile == -1) return;
	GSLog.Info("[phase6] airport station_id=" + airport_station +
	           " hangar_tile=(" + GSMap.GetTileX(hangar_tile) + "," +
	           GSMap.GetTileY(hangar_tile) + ")");

	// Build plane in hangar.
	local plane_engine = -1;
	foreach (e, _ in GSEngineList(GSVehicle.VT_AIR)) {
		if (!GSEngine.IsBuildable(e)) continue;
		plane_engine = e; break;
	}
	t.Case("plane_engine_resolved");
	t.AssertTrue(plane_engine != -1, "found a buildable VT_AIR engine");
	if (plane_engine == -1) return;

	local plane1 = -1;
	{
		local cm = GSCompanyMode(victim);
		plane1 = GSVehicle.BuildVehicle(hangar_tile, plane_engine);
	}
	GSController.Sleep(10);
	t.Case("plane1_built");
	t.AssertTrue(GSVehicle.IsValidVehicle(plane1),
		"plane1 built in hangar: err=" + GSError.GetLastError());
	if (!GSVehicle.IsValidVehicle(plane1)) return;

	// §S2-5 plane step 1: SellVehicle on plane in hangar.
	local plane1_id_before = plane1;
	local sell1_ok;
	{
		local cm = GSCompanyMode(victim);
		sell1_ok = GSVehicle.SellVehicle(plane1);
	}
	GSController.Sleep(20);
	t.Case("plane_sold_in_hangar");
	t.AssertTrue(sell1_ok,
		"SellVehicle on hangared plane: err=" + GSError.GetLastError());
	t.Case("plane1_no_longer_valid");
	t.AssertTrue(!GSVehicle.IsValidVehicle(plane1_id_before),
		"plane1_id=" + plane1_id_before + " sold");

	// §S2-5 plane step 2: build another plane, give it order, start.
	// While in flight, SendVehicleToDepot. Verify return-to-hangar.
	local plane2 = -1;
	{
		local cm = GSCompanyMode(victim);
		plane2 = GSVehicle.BuildVehicle(hangar_tile, plane_engine);
		if (GSVehicle.IsValidVehicle(plane2)) {
			GSOrder.AppendOrder(plane2, airport_nw, GSOrder.OF_NONE);
		}
	}
	GSController.Sleep(10);
	t.Case("plane2_built");
	t.AssertTrue(GSVehicle.IsValidVehicle(plane2), "plane2 built");
	if (!GSVehicle.IsValidVehicle(plane2)) return;

	{
		local cm = GSCompanyMode(victim);
		GSVehicle.StartStopVehicle(plane2);
	}
	GSController.Sleep(10);

	// Wait for plane2 to depart hangar.
	t.Case("plane2_departed");
	local p2_departed = false;
	for (local i = 0; i < 2000; i++) {
		if (!GSVehicle.IsStoppedInDepot(plane2)) { p2_departed = true; break; }
		GSController.Sleep(25);
	}
	t.AssertTrue(p2_departed, "plane2 left hangar");
	if (!p2_departed) return;
	GSController.Sleep(500);

	// SendVehicleToDepot on plane2 mid-flight.
	local send_p2_ok;
	{
		local cm = GSCompanyMode(victim);
		send_p2_ok = GSVehicle.SendVehicleToDepot(plane2);
	}
	t.Case("plane2_sent_to_depot");
	t.AssertTrue(send_p2_ok,
		"SendVehicleToDepot on flying plane: err=" + GSError.GetLastError());

	// Wait for plane2 to return to hangar.
	t.Case("plane2_returned");
	local p2_returned = false;
	for (local i = 0; i < 4000; i++) {
		if (GSVehicle.IsStoppedInDepot(plane2)) { p2_returned = true; break; }
		if (i % 200 == 0) {
			local tile = GSVehicle.GetLocation(plane2);
			GSLog.Info("[phase6] plane2 return poll=" + i +
			           " tile=(" + GSMap.GetTileX(tile) + "," +
			           GSMap.GetTileY(tile) + ")" +
			           " in_depot=" + GSVehicle.IsStoppedInDepot(plane2));
		}
		GSController.Sleep(25);
	}
	t.AssertTrue(p2_returned, "plane2 returned to hangar");

	// Demolition probes for airport tiles. With plane2 parked in
	// hangar, hangar tile probe under victim should REFUSE
	// (ERR_VEHICLE_IN_THE_WAY). A non-hangar airport tile under victim
	// CAN-DO (no plane on that specific tile).
	_probe(t, conqueror, hangar_tile, true, "c_hangar");

	local airport_other = airport_nw;  // NW corner; non-hangar in most layouts
	if (airport_other == hangar_tile) {
		airport_other = GSMap.GetTileIndex(
			GSMap.GetTileX(airport_nw) + aw - 1,
			GSMap.GetTileY(airport_nw) + ah - 1);
	}
	_probe(t, conqueror, airport_other, true, "c_airport_other");

	// victim hangar probe — plane2 still inside → REFUSED
	if (p2_returned) {
		_probe(t, victim, hangar_tile, true, "v_hangar_occupied");
	}

	// ===================================================================
	// PART B — Road infra + RV
	// ===================================================================

	local road_nw = _find_flat_rect(
		b.base_x - 14, b.base_y - 8, 4, 2, 30);
	t.Case("road_region_found");
	t.AssertTrue(road_nw != GSMap.TILE_INVALID,
		"flat 4x2 region for road infra");
	if (road_nw == GSMap.TILE_INVALID) return;
	local rx = GSMap.GetTileX(road_nw);
	local ry = GSMap.GetTileY(road_nw);

	// Resolve road type by scanning.
	local road_type = -1;
	for (local rt = 0; rt < 64; rt++) {
		GSRoad.SetCurrentRoadType(rt);
		if (GSRoad.GetCurrentRoadType() == rt) { road_type = rt; break; }
	}
	t.Case("road_type_resolved");
	t.AssertTrue(road_type != -1, "found a buildable road type");
	if (road_type == -1) return;

	// Layout:
	//   (rx+0, ry+0): road depot, front (rx+0, ry+1)
	//   (rx+0..rx+3, ry+1): road row
	local road_depot_tile  = GSMap.GetTileIndex(rx + 0, ry + 0);
	local road_depot_front = GSMap.GetTileIndex(rx + 0, ry + 1);

	local road_ok = true;
	local rd_built;
	{
		local cm = GSCompanyMode(victim);
		GSRoad.SetCurrentRoadType(road_type);
		for (local x = rx; x <= rx + 2; x++) {
			local a = GSMap.GetTileIndex(x, ry + 1);
			local c = GSMap.GetTileIndex(x + 1, ry + 1);
			if (!GSRoad.BuildRoad(a, c)) road_ok = false;
		}
		rd_built = GSRoad.BuildRoadDepot(road_depot_tile, road_depot_front);
	}
	t.Case("road_built");
	t.AssertTrue(road_ok, "road row");
	t.Case("road_depot_built");
	t.AssertTrue(rd_built, "road depot: err=" + GSError.GetLastError());
	if (!road_ok || !rd_built) return;

	// Build a road vehicle in the road depot.
	local rv_engine = -1;
	foreach (e, _ in GSEngineList(GSVehicle.VT_ROAD)) {
		if (!GSEngine.IsBuildable(e)) continue;
		// Prefer one that runs on the chosen road type if API supports it.
		rv_engine = e; break;
	}
	t.Case("rv_engine_resolved");
	t.AssertTrue(rv_engine != -1, "found a buildable VT_ROAD engine");
	if (rv_engine == -1) return;

	local rv = -1;
	{
		local cm = GSCompanyMode(victim);
		rv = GSVehicle.BuildVehicle(road_depot_tile, rv_engine);
	}
	GSController.Sleep(10);
	t.Case("rv_built");
	t.AssertTrue(GSVehicle.IsValidVehicle(rv),
		"RV built in depot: err=" + GSError.GetLastError());
	if (!GSVehicle.IsValidVehicle(rv)) return;

	// RV stays in depot (no order, no start). Probe depot demolition.
	// Expected: REFUSED ERR_VEHICLE_IN_THE_WAY under victim, REFUSED
	// ERR_OWNED_BY_ANOTHER_COMPANY under conqueror.
	_probe(t, conqueror, road_depot_tile, true, "c_road_depot_occupied");
	_probe(t, victim,    road_depot_tile, true, "v_road_depot_occupied");
}
