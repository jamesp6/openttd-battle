/*
 * s2.1_phase3_construction_probes.nut — Stage 2.1 Phase 3.
 * @long
 * @requires-grf
 * @requires-company
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.1_tasks.md Phase 3.
 *
 * Verifies the rail-side construction + vehicle-management primitives
 * the §S2-5 sweep depends on, under the victim's GSCompanyMode:
 *
 *   - SendVehicleToDepot(vid) on a running train.
 *   - SellVehicle(vid) on a train parked in depot.
 *   - BuildRailDepot(tile, front) at an arbitrary flat tile far from
 *     the canonical fixture (proxy for "build adjacent depot on land
 *     the mod's territory matrix would consider foreign").
 *
 * Out of scope here:
 *   - BuildShipDepot, BuildDock — Phase 5 (need water).
 *   - BuildVehicle — implicitly verified by Phase 4's sacrificial loco.
 *   - StartStopVehicle — implicitly verified by Phase 1 and Phase 4.
 *   - The "build extension rail outward from trapped train" path
 *     (§S2-5 step-3 sub-case) — Phase 4's recipe handles it via the
 *     signal-place-then-remove hack on the existing depot's rail.
 *
 * Expected verdicts (per concept.md §S2-5):
 *   - All three primitives CAN-DO under victim's mode. Engine doesn't
 *     enforce mod-territory rules; victim can build / send / sell own
 *     assets regardless of where the tile sits in the §S2 ownership
 *     matrix.
 */
require("builder.nut");

function _wait_one_company(max_polls) {
	for (local i = 0; i < max_polls; i++) {
		for (local c = 0; c < 15; c++) {
			if (GSCompany.ResolveCompanyID(c) != GSCompany.COMPANY_INVALID) return c;
		}
		GSController.Sleep(10);
	}
	return -1;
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

function RunTests(t) {
	local victim = _wait_one_company(300);
	t.Case("victim_company");
	t.AssertTrue(victim != -1, null);
	if (victim == -1) return;

	local b = SpikeBuilder(victim, t, true);   // auto_start = true
	if (!b.BuildAll()) return;

	// --- wait for train to depart depot --------------------------------
	t.Case("train_departed_depot");
	local departed = false;
	for (local i = 0; i < 400; i++) {
		if (!GSVehicle.IsStoppedInDepot(b.loco)) { departed = true; break; }
		GSController.Sleep(25);
	}
	t.AssertTrue(departed, "loco left depot");
	if (!departed) return;
	GSController.Sleep(500);   // let train get clear of depot region

	// --- Phase 3a: SendVehicleToDepot under victim ---------------------
	local send_ok;
	{
		local cm = GSCompanyMode(victim);
		send_ok = GSVehicle.SendVehicleToDepot(b.loco);
	}
	t.Case("send_to_depot_under_victim");
	t.AssertTrue(send_ok,
		"GSVehicle.SendVehicleToDepot: err=" + GSError.GetLastError() +
		" (" + GSError.GetLastErrorString() + ")");
	if (!send_ok) return;

	// --- wait until train returns to depot ------------------------------
	t.Case("train_returned_to_depot");
	local returned = false;
	for (local i = 0; i < 4000; i++) {
		if (GSVehicle.IsStoppedInDepot(b.loco)) { returned = true; break; }
		if (i % 200 == 0) {
			local tile = GSVehicle.GetLocation(b.loco);
			GSLog.Info("[phase3] poll=" + i +
			           " loco_tile=(" + GSMap.GetTileX(tile) + "," +
			           GSMap.GetTileY(tile) + ")" +
			           " in_depot=" + GSVehicle.IsStoppedInDepot(b.loco));
		}
		GSController.Sleep(25);
	}
	t.AssertTrue(returned, "loco returned to depot within 4000 polls");
	if (!returned) return;

	local loco_id_before_sell = b.loco;
	GSLog.Info("[phase3] loco in depot at tile=" + b.depot_tile +
	           "; selling loco_id=" + loco_id_before_sell);

	// --- Phase 3b: SellVehicle under victim ----------------------------
	local sell_ok;
	{
		local cm = GSCompanyMode(victim);
		sell_ok = GSVehicle.SellVehicle(b.loco);
	}
	GSController.Sleep(20);
	t.Case("sell_vehicle_under_victim");
	t.AssertTrue(sell_ok,
		"GSVehicle.SellVehicle on parked loco: err=" + GSError.GetLastError() +
		" (" + GSError.GetLastErrorString() + ")");

	t.Case("sold_loco_no_longer_valid");
	t.AssertTrue(!GSVehicle.IsValidVehicle(b.loco),
		"loco_id=" + loco_id_before_sell + " no longer valid after SellVehicle");

	// --- Phase 3c: BuildRailDepot at arbitrary remote location ---------
	// Pick a flat 2x1 region 8 tiles east of the canonical fixture (well
	// past station B + depot). Proves the puppeted owner can build a
	// fresh depot anywhere — proxy for §S2-5 step-3 "build adjacent
	// depot, possibly via rail extension". Engine doesn't enforce
	// mod-territory rules; the build succeeds anywhere flat + buildable.
	local remote_nw = _find_flat_rect(
		b.base_x + 18, b.base_y - 4, 2, 1, 25);
	t.Case("remote_depot_region_found");
	t.AssertTrue(remote_nw != GSMap.TILE_INVALID,
		"flat 2x1 region for remote depot");
	if (remote_nw == GSMap.TILE_INVALID) return;

	local rx = GSMap.GetTileX(remote_nw);
	local ry = GSMap.GetTileY(remote_nw);
	local remote_depot_tile  = GSMap.GetTileIndex(rx + 0, ry);
	local remote_depot_front = GSMap.GetTileIndex(rx + 1, ry);

	local remote_ok;
	{
		local cm = GSCompanyMode(victim);
		GSRail.SetCurrentRailType(b.railtype);
		// Need a rail tile under the depot front for the depot's exit
		// ramp to connect. Build one inline.
		GSRail.BuildRailTrack(remote_depot_front, GSRail.RAILTRACK_NE_SW);
		remote_ok = GSRail.BuildRailDepot(remote_depot_tile, remote_depot_front);
	}
	t.Case("remote_rail_depot_built");
	t.AssertTrue(remote_ok,
		"BuildRailDepot at (" + rx + "," + ry + ") facing (" +
		(rx + 1) + "," + ry + "): err=" + GSError.GetLastError() +
		" (" + GSError.GetLastErrorString() + ")");
}
