/*
 * s2.1_phase2b3_occupied_bridge_probes.nut — Stage 2.1 Phase 2b3.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.1_tasks.md Phase 2 + playtest follow-up
 * 2026-06-14 (question "what happens when there is a train on the
 * bridge/tunnel?").
 *
 * Phase 2b2 confirmed bridge / tunnel head demolition under the
 * §S2-5 sweep mechanic (victim puppet → CAN-DO) when the span is
 * EMPTY. This scenario covers the corner case: a train sitting on
 * the bridge middle when the sweep attempts to demolish the head.
 *
 * The matrix entry tested is "rail bridge head, span occupied by
 * foreign vehicle". Expected verdict: REFUSED with err=265
 * ERR_VEHICLE_IN_THE_WAY, matching the established "rail depot
 * occupied by train" verdict from Phase 2a. The 2.3 sweep's
 * handling is the same as occupied depot: retry on next pass;
 * apply the Phase 4 sacrificial-crash mechanism to persistently
 * stranded trains.
 *
 * Tunnel-occupied is structurally similar but needs an explicit
 * hill the engine accepts AND a deterministic tunnel exit (so the
 * approach + departure rails align). Phase 2b2's per-corner
 * RaiseTile yields a sloped-but-not-mesa hill on which
 * GSTunnel.BuildTunnel succeeds, but driving a train through is
 * trickier. Deferred — verdict is INFERRED to match bridge.
 */
require("builder.nut");

function _slope_all() {
	return GSTile.SLOPE_N | GSTile.SLOPE_S | GSTile.SLOPE_W | GSTile.SLOPE_E;
}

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

	// Use SpikeBuilder only for cash top-up + type resolution; the
	// canonical rail row is irrelevant here, we build a self-contained
	// bridge segment with its own depot + stations.
	local b = SpikeBuilder(victim, t, false);
	if (!b.BuildAll()) return;

	// --- Self-contained bridge fixture in flat 9x1 region SE of fixture --
	local seg_nw = _find_flat_rect(b.base_x + 4, b.base_y + 8, 9, 1, 30);
	t.Case("bridge_seg_region_found");
	t.AssertTrue(seg_nw != GSMap.TILE_INVALID,
		"flat 9x1 region for bridge-with-train segment");
	if (seg_nw == GSMap.TILE_INVALID) return;
	local sx = GSMap.GetTileX(seg_nw);
	local sy = GSMap.GetTileY(seg_nw);

	// Layout (NE_SW = +X direction):
	//   sx+0: rail depot   (front sx+1)
	//   sx+1..sx+2: station A (length 2)
	//   sx+3: bridge head start
	//   sx+4..sx+5: bridge middle (depression)
	//   sx+6: bridge head end
	//   sx+7..sx+8: station B (length 2)
	local depot_tile  = GSMap.GetTileIndex(sx + 0, sy);
	local depot_front = GSMap.GetTileIndex(sx + 1, sy);
	local stA_tile    = GSMap.GetTileIndex(sx + 1, sy);
	local stB_tile    = GSMap.GetTileIndex(sx + 7, sy);
	local br_start    = GSMap.GetTileIndex(sx + 3, sy);
	local br_mid1     = GSMap.GetTileIndex(sx + 4, sy);
	local br_mid2     = GSMap.GetTileIndex(sx + 5, sy);
	local br_end      = GSMap.GetTileIndex(sx + 6, sy);

	// Lower the bridge depression
	{
		local cm = GSCompanyMode(victim);
		GSTile.LowerTile(br_mid1, _slope_all());
		GSTile.LowerTile(br_mid2, _slope_all());
	}

	// Pick rail type + bridge type
	local bridge_type = -1;
	foreach (bt, _ in GSBridgeList_Length(3)) {
		bridge_type = bt; break;
	}
	t.Case("bridge_type_resolved");
	t.AssertTrue(bridge_type != -1, "found a VT_RAIL bridge type");
	if (bridge_type == -1) return;

	// Build stations + depot + bridge
	local stA_ok, stB_ok, depot_ok, bridge_ok;
	{
		local cm = GSCompanyMode(victim);
		GSRail.SetCurrentRailType(b.railtype);
		local NE = GSRail.RAILTRACK_NE_SW;
		stA_ok = GSRail.BuildRailStation(stA_tile, NE, 1, 2, GSStation.STATION_NEW);
		stB_ok = GSRail.BuildRailStation(stB_tile, NE, 1, 2, GSStation.STATION_NEW);
		depot_ok = GSRail.BuildRailDepot(depot_tile, depot_front);
		bridge_ok = GSBridge.BuildBridge(GSVehicle.VT_RAIL, bridge_type,
			br_start, br_end);
	}
	t.Case("stA_built");    t.AssertTrue(stA_ok, "station A");
	t.Case("stB_built");    t.AssertTrue(stB_ok, "station B");
	t.Case("depot_built");  t.AssertTrue(depot_ok, "depot");
	t.Case("bridge_built"); t.AssertTrue(bridge_ok,
		"bridge: err=" + GSError.GetLastError());
	if (!(stA_ok && stB_ok && depot_ok && bridge_ok)) return;

	// --- Build loco + wagon, wire orders, start ---------------------------
	local loco_engine = -1, wagon_engine = -1;
	foreach (e, _ in GSEngineList(GSVehicle.VT_RAIL)) {
		if (!GSEngine.IsBuildable(e)) continue;
		if (GSEngine.IsWagon(e)) {
			if (wagon_engine == -1 &&
			    GSEngine.CanRefitCargo(e, b.mate_cargo) &&
			    GSEngine.CanRunOnRail(e, b.railtype)) {
				wagon_engine = e;
			}
		} else if (loco_engine == -1 &&
		           GSEngine.HasPowerOnRail(e, b.railtype)) {
			loco_engine = e;
		}
	}
	local loco = -1;
	{
		local cm = GSCompanyMode(victim);
		loco = GSVehicle.BuildVehicle(depot_tile, loco_engine);
		if (GSVehicle.IsValidVehicle(loco) && wagon_engine != -1) {
			local wagon = GSVehicle.BuildVehicleWithRefit(
				depot_tile, wagon_engine, b.mate_cargo);
			if (GSVehicle.IsValidVehicle(wagon)) {
				GSVehicle.MoveWagon(wagon, 0, loco, 0);
			}
		}
	}
	t.Case("loco_built");
	t.AssertTrue(GSVehicle.IsValidVehicle(loco), "loco built");
	if (!GSVehicle.IsValidVehicle(loco)) return;

	local orders_ok;
	{
		local cm = GSCompanyMode(victim);
		orders_ok = GSOrder.AppendOrder(loco, stA_tile, GSOrder.OF_NONE);
		orders_ok = orders_ok && GSOrder.AppendOrder(loco, stB_tile,
			GSOrder.OF_UNLOAD | GSOrder.OF_NO_LOAD);
	}
	t.Case("orders_wired");
	t.AssertTrue(orders_ok, "orders A then B appended");
	if (!orders_ok) return;

	{
		local cm = GSCompanyMode(victim);
		GSVehicle.StartStopVehicle(loco);
	}

	// --- wait until loco is on or near the bridge span -------------------
	// GSVehicle.GetLocation for a train crossing a bridge typically
	// reports the bridge HEAD tile (the middle tiles aren't ordinary
	// tile entities). Accept either head as "on bridge".
	t.Case("loco_reached_bridge");
	local on_bridge = false;
	for (local i = 0; i < 4000; i++) {
		local tile = GSVehicle.GetLocation(loco);
		if (tile == br_start || tile == br_end ||
		    tile == br_mid1  || tile == br_mid2) {
			on_bridge = true; break;
		}
		if (i % 200 == 0) {
			GSLog.Info("[phase2b3] poll=" + i +
			           " loco_tile=(" + GSMap.GetTileX(tile) + "," +
			           GSMap.GetTileY(tile) + ")" +
			           " in_depot=" + GSVehicle.IsStoppedInDepot(loco));
		}
		GSController.Sleep(5);
	}
	t.AssertTrue(on_bridge, "loco reached bridge within 4000 polls");
	if (!on_bridge) return;

	// Pause to keep loco on bridge middle for the probe
	{
		local cm = GSCompanyMode(victim);
		GSVehicle.StartStopVehicle(loco);
	}
	GSController.Sleep(20);
	local on_tile = GSVehicle.GetLocation(loco);
	GSLog.Info("[phase2b3] loco paused on bridge at tile=(" +
	           GSMap.GetTileX(on_tile) + "," + GSMap.GetTileY(on_tile) + ")");

	// --- probe both bridge heads under both puppets ----------------------
	_probe(t, conqueror, br_start, true, "c_bridge_start_occupied");
	_probe(t, conqueror, br_end,   true, "c_bridge_end_occupied");
	_probe(t, victim,    br_start, true, "v_bridge_start_occupied");
	_probe(t, victim,    br_end,   true, "v_bridge_end_occupied");
}
