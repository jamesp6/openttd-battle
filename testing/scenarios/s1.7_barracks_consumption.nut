/*
 * s1.7_barracks_consumption.nut — Stage 1.7 #77 per-Troop Materiel drain.
 * @long
 * @requires-grf       (warworks.grf: Barracks + [TEST] All Supplies)
 * @requires-company   (idle AI creates a company the GS puppets to build rail)
 *
 * Concept §11 / backlog #77: the Barracks holds a Materiel reserve
 * (capped at 1000) that depletes 1:1 per Troop produced. The pre-1.7
 * model never drained the reserve per Troop, so Troops production was
 * not bounded by Materiel delivered; the fix moves the reserve into the
 * engine accepted-cargo waiting buffer via a snapshot-temps arrival
 * switch (`sw_barracks_arrival`) so the produce drain can subtract
 * `troops + max(0, snap_mate - 1000)` without the engine zeroing the
 * carried reserve.
 *
 * The original s1.5_barracks scenario was retired with the [TEST]
 * Supply Source. This is its successor, written against the new single
 * [TEST] All Supplies plant.
 *
 * Approach — BEHAVIOURAL:
 *   - PASS is abundant at the source (255/cycle vs MATE 255/cycle, but
 *     only one wagon worth of MATE travels per round trip while the
 *     coach trickles a smaller load → MATE-limited at the rig).
 *   - Per-Troop consumption signature: cumulative Troops produced can
 *     NEVER exceed cumulative Materiel delivered. Each Troop costs
 *     1 Materiel from the reserve; the reserve only grew from earlier
 *     deliveries, so cum_troops ≤ cum_mate is a strict invariant under
 *     the fix. The pre-1.7 non-depleting model could violate it under
 *     PASS-rich supply (reserve never depleted, Troops climbed toward
 *     the civilian rate).
 *
 * Rig:
 *   1. Protective Outpost first (grace pin → max radius; see §11 #67
 *      follow-up).
 *   2. [TEST] All Supplies + Barracks on a flat strip inside that range.
 *   3. Train = loco + Materiel wagon + Civilian coach.
 *   4. Per-month accumulator → assert cum_troops > 0 AND cum_troops ≤ cum_mate.
 */
require("modgs.nut");

function _wait_company(max_polls) {
	for (local i = 0; i < max_polls; i++) {
		for (local c = 0; c < 8; c++) {
			if (GSCompany.ResolveCompanyID(c) != GSCompany.COMPANY_INVALID) return c;
		}
		GSController.Sleep(10);
	}
	return GSCompany.COMPANY_INVALID;
}

function _flat(tile) {
	return GSMap.IsValidTile(tile) && GSTile.IsBuildable(tile) &&
	       GSTile.GetSlope(tile) == GSTile.SLOPE_FLAT;
}

function _flat_region(w, h, max_r) {
	local cx = GSMap.GetMapSizeX() / 2;
	local cy = GSMap.GetMapSizeY() / 2;
	for (local r = 0; r <= max_r; r++) {
		for (local dx = -r; dx <= r; dx++) {
			for (local dy = -r; dy <= r; dy++) {
				local adx = (dx < 0) ? -dx : dx;
				local ady = (dy < 0) ? -dy : dy;
				if (r > 0 && adx != r && ady != r) continue;
				local ok = true;
				local ox = cx + dx, oy = cy + dy;
				for (local x = 0; x < w && ok; x++)
					for (local y = 0; y < h && ok; y++)
						if (!_flat(GSMap.GetTileIndex(ox + x, oy + y))) ok = false;
				if (ok) return GSMap.GetTileIndex(ox, oy);
			}
		}
	}
	return GSMap.TILE_INVALID;
}

function _working_railtype() {
	for (local cand = 0; cand < 64; cand++) {
		GSRail.SetCurrentRailType(cand);
		if (GSRail.GetCurrentRailType() == cand) return cand;
	}
	return 0xFF;
}

function RunTests(t) {
	local gs = MainGS();
	local XY = GSMap.GetTileIndex;

	local company = _wait_company(200);
	t.Case("puppet_company_exists");
	t.AssertNeq(company, GSCompany.COMPANY_INVALID, "idle AI created a company");
	if (company == GSCompany.COMPANY_INVALID) return;

	local mate     = gs.FindDefenseCargo();       // MATE
	local trps     = gs.FindOffenseCargo();        // TRPS
	local civ      = gs.CargoIdByLabel("PASS");    // Civilians (relabelled)
	local bk_type  = gs.FindIndustryTypeByName("Barracks");
	local src_type = gs.FindIndustryTypeByName("[TEST] All Supplies");
	local op_type  = gs.FindOutpostType();
	t.Case("mate_cargo_present");    t.AssertNeq(mate, -1, "MATE present");
	t.Case("trps_cargo_present");    t.AssertNeq(trps, -1, "TRPS present");
	t.Case("civ_cargo_present");     t.AssertNeq(civ,  -1, "Civilians (PASS) present");
	t.Case("barracks_type_present"); t.AssertNeq(bk_type, -1, "Barracks type present");
	t.Case("all_supplies_present");  t.AssertNeq(src_type, -1, "[TEST] All Supplies type present");
	t.Case("outpost_type_present");  t.AssertNeq(op_type, -1, "Outpost type present");
	if (bk_type == -1 || src_type == -1 || op_type == -1 ||
	    mate == -1 || trps == -1 || civ == -1) return;

	gs.EnableRawIndustryConstruction();

	// --- 1. Protective Outpost. ---------------------------------------
	local map_cx = GSMap.GetMapSizeX() / 2;
	local map_cy = GSMap.GetMapSizeY() / 2;
	local op_anchor = gs.NearestLand(GSMap.GetTileIndex(map_cx, map_cy), 80);
	local op_tile = gs.BuildIndustryNear(op_type, op_anchor, 30);
	t.Case("protective_outpost_built");
	t.AssertNeq(op_tile, GSMap.TILE_INVALID, "Outpost placed inside which the rig will sit");
	if (op_tile == GSMap.TILE_INVALID) return;

	// --- 2. Flat strip + source/Barracks. -----------------------------
	// Region is 14 wide so the Barracks footprint (4 tiles) fits at bx+10.
	local base = _flat_region(14, 7, 90);
	t.Case("flat_region_found");
	t.AssertNeq(base, GSMap.TILE_INVALID, "a flat 14x7 region exists near centre");
	if (base == GSMap.TILE_INVALID) return;
	local bx = GSMap.GetTileX(base), by = GSMap.GetTileY(base);
	local R = by + 2, PLEN = 3;
	local depotT = XY(bx + 0, R), depotF = XY(bx + 1, R);
	local stSrc  = XY(bx + 2,  R);
	local stBar  = XY(bx + 10, R);
	local srcT   = XY(bx + 2,  R + 2);
	local barT   = XY(bx + 10, R + 2);

	local src_ok = GSIndustryType.BuildIndustry(src_type, srcT);
	local bk_ok  = GSIndustryType.BuildIndustry(bk_type,  barT);
	t.Case("supply_source_built"); t.AssertTrue(src_ok, "[TEST] All Supplies placed");
	t.Case("barracks_built");      t.AssertTrue(bk_ok,  "Barracks placed");
	if (!src_ok || !bk_ok) return;

	// --- 3. Rail rig: loco + Materiel wagon + Civilian coach. ---------
	local rig_ok = false;
	local lv = -1;
	{
		local cm = GSCompanyMode(company);
		local rt = _working_railtype();

		local loco = -1, mwagon = -1, cwagon = -1;
		foreach (e, _ in GSEngineList(GSVehicle.VT_RAIL)) {
			if (!GSEngine.IsBuildable(e)) continue;
			if (GSEngine.IsWagon(e)) {
				if (mwagon == -1 && GSEngine.CanRefitCargo(e, mate) && GSEngine.CanRunOnRail(e, rt)) mwagon = e;
				if (cwagon == -1 && GSEngine.CanRefitCargo(e, civ)  && GSEngine.CanRunOnRail(e, rt)) cwagon = e;
			} else if (loco == -1 && GSEngine.HasPowerOnRail(e, rt)) {
				loco = e;
			}
		}
		GSLog.Info("[barr] rt=" + rt + " loco=" + loco + " mwagon=" + mwagon + " cwagon=" + cwagon);

		local NE = GSRail.RAILTRACK_NE_SW;
		local sS = GSRail.BuildRailStation(stSrc, NE, 1, PLEN, GSStation.STATION_NEW);
		local sB = GSRail.BuildRailStation(stBar, NE, 1, PLEN, GSStation.STATION_NEW);
		local track = true;
		for (local x = bx + 1; x <= bx + 9; x++) {
			if (x >= bx + 2 && x <= bx + 4) continue;
			if (!GSRail.BuildRailTrack(XY(x, R), NE)) track = false;
		}
		local dep = GSRail.BuildRailDepot(depotT, depotF);

		local veh_ok = false;
		if (loco != -1 && mwagon != -1 && cwagon != -1 && dep) {
			lv = GSVehicle.BuildVehicle(depotT, loco);
			local wm = GSVehicle.BuildVehicleWithRefit(depotT, mwagon, mate);
			local wc = GSVehicle.BuildVehicleWithRefit(depotT, cwagon, civ);
			if (GSVehicle.IsValidVehicle(lv) && GSVehicle.IsValidVehicle(wm) &&
			    GSVehicle.IsValidVehicle(wc)) {
				GSVehicle.MoveWagon(wm, 0, lv, 0);
				GSVehicle.MoveWagon(wc, 0, lv, 0);
				GSOrder.AppendOrder(lv, stSrc, GSOrder.OF_NONE);
				GSOrder.AppendOrder(lv, stBar, GSOrder.OF_UNLOAD | GSOrder.OF_NO_LOAD);
				veh_ok = GSVehicle.StartStopVehicle(lv);
			}
			GSLog.Info("[barr] loco_veh=" + lv + " wm=" + wm + " wc=" + wc + " started=" + veh_ok);
		}
		GSLog.Info("[barr] sS=" + sS + " sB=" + sB + " track=" + track + " depot=" + dep);
		rig_ok = sS && sB && track && dep && veh_ok;
	}
	t.Case("rail_rig_built");
	t.AssertTrue(rig_ok, "stations + track + depot + 2-wagon train all built");
	if (!rig_ok) return;

	local barracks = -1, src = -1;
	foreach (iid, _ in GSIndustryList()) {
		local ty = GSIndustry.GetIndustryType(iid);
		if (ty == bk_type)  barracks = iid;
		if (ty == src_type) src = iid;
	}

	// --- 4. Monthly accumulator → cum_troops ≤ cum_mate invariant. ----
	local _absmonth = function() {
		local d = GSDate.GetCurrentDate();
		return GSDate.GetYear(d) * 12 + GSDate.GetMonth(d);
	};
	local cum_troops = 0, cum_mate = 0, months = 0;
	local last_month = -1;
	for (local i = 0; i < 140; i++) {
		GSController.Sleep(200);
		local m = _absmonth();
		if (m != last_month) {
			if (last_month != -1) {
				local tlm = GSIndustry.GetLastMonthProduction(barracks, trps);
				local mlm = GSIndustry.GetLastMonthTransported(src, mate);
				cum_troops += tlm;
				cum_mate   += mlm;
				months++;
				GSLog.Info("[barr] month=" + m + " troops_lm=" + tlm +
				           " mate_delivered_lm=" + mlm +
				           " civ_delivered_lm=" + GSIndustry.GetLastMonthTransported(src, civ) +
				           " | cum_troops=" + cum_troops + " cum_mate=" + cum_mate);
			}
			last_month = m;
		}
		if (cum_troops > 0 && cum_mate > 0 && months >= 4) break;
	}
	GSLog.Info("[barr] FINAL cum_troops=" + cum_troops + " cum_mate=" + cum_mate +
	           " months=" + months);

	t.Case("conversion_produces_troops");
	t.AssertTrue(cum_troops > 0, "Barracks converts Materiel + Civilians into Troops");
	t.Case("materiel_delivered");
	t.AssertTrue(cum_mate > 0, "Materiel was delivered to the Barracks");
	t.Case("troops_bounded_by_materiel");
	t.AssertTrue(cum_troops <= cum_mate,
		"cumulative Troops (" + cum_troops + ") <= cumulative Materiel delivered (" +
		cum_mate + ") — reserve is consumed per Troop");
}
