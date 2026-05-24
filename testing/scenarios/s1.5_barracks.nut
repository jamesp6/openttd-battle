/*
 * s1.5_barracks.nut — Barracks storage + conversion validation.
 * @requires-grf       (warworks.grf: industries + cargoes exist)
 * @requires-company   (idle AI creates a company the GS puppets to build rail)
 *
 * Validates the §11 Barracks Materiel-reserve model:
 *   - Materiel STOCKPILES at the Barracks, capped at 1000 (overflow wasted).
 *   - Civilians convert on arrival: 1 Civilian + 1 stored Materiel -> 1 Troop.
 *
 * Rig: a single [TEST] Supply Source produces BOTH Materiel and Civilians
 * (Materiel-heavy). One train (loco + Materiel wagon + Civilian coach) hauls
 * both down one line to the Barracks. The GS puppets the idle AI's company
 * to build it. Reads:
 *   GetStockpiledCargo(barracks, MATE)      -> the live Materiel reserve
 *   GetLastMonthProduction(barracks, TRPS)  -> Troops produced
 *
 * Asserts: reserve accumulates, never exceeds 1000 (cap), Troops are made.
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

	local mate = gs.FindDefenseCargo();           // MATE
	local trps = gs.FindOffenseCargo();            // TRPS
	local civ  = gs.CargoIdByLabel("PASS");        // Civilians
	local bk_type  = gs.FindIndustryTypeByName("Barracks");
	local src_type = gs.FindIndustryTypeByName("[TEST] Supply Source");
	t.Case("mate_cargo_present");   t.AssertNeq(mate, -1, "MATE present");
	t.Case("trps_cargo_present");   t.AssertNeq(trps, -1, "TRPS present");
	t.Case("civ_cargo_present");    t.AssertNeq(civ, -1, "Civilians (PASS) present");
	t.Case("barracks_type_present");t.AssertNeq(bk_type, -1, "Barracks type present");
	t.Case("supply_src_present");   t.AssertNeq(src_type, -1, "[TEST] Supply Source present");
	if (bk_type == -1 || src_type == -1 || mate == -1 || trps == -1 || civ == -1) return;

	// Flat strip. Stations length 3 (loco + Materiel wagon + Civilian coach).
	// The source is Materiel-heavy (255 vs 5), so the Materiel wagon fills
	// while the coach trickles -> reserve climbs to the 1000 cap.
	// Region is 14 wide: the Barracks footprint is 4 tiles wide (the hut
	// layout), so at bx+10 it needs columns bx+10..13.
	local base = _flat_region(14, 7, 90);
	t.Case("flat_region_found");
	t.AssertNeq(base, GSMap.TILE_INVALID, "a flat 14x7 region exists near centre");
	if (base == GSMap.TILE_INVALID) return;
	local bx = GSMap.GetTileX(base), by = GSMap.GetTileY(base);
	local R = by + 2, PLEN = 3;
	local depotT = XY(bx + 0, R), depotF = XY(bx + 1, R);
	local stSrc  = XY(bx + 2, R);            // supply pickup (bx+2..4)
	local stBar  = XY(bx + 10, R);           // barracks dropoff (bx+10..12)
	local srcT   = XY(bx + 2, R + 2);        // supply source (below stSrc)
	local barT   = XY(bx + 10, R + 2);       // barracks (below stBar)

	gs.EnableRawIndustryConstruction();
	local src_ok = GSIndustryType.BuildIndustry(src_type, srcT);
	local bk_ok  = GSIndustryType.BuildIndustry(bk_type, barT);
	t.Case("supply_source_built"); t.AssertTrue(src_ok, "supply source placed");
	t.Case("barracks_built");      t.AssertTrue(bk_ok,  "barracks placed");
	if (!src_ok || !bk_ok) return;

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
			if (x >= bx + 2 && x <= bx + 4) continue;          // stSrc platform (len 3)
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

	// Run; track the Materiel reserve and Troops output.
	local max_stock = 0, over_cap = false, troops = 0;
	for (local i = 0; i < 90; i++) {
		GSController.Sleep(200);
		local stock = GSIndustry.GetStockpiledCargo(barracks, mate);
		if (stock > max_stock) max_stock = stock;
		if (stock > 1000) over_cap = true;
		troops = GSIndustry.GetLastMonthProduction(barracks, trps);
		if (i % 15 == 0) {
			GSLog.Info("[barr] i=" + i + " mate_reserve=" + stock +
			           " civ_waiting=" + GSIndustry.GetStockpiledCargo(barracks, civ) +
			           " mate_delivered_lm=" + GSIndustry.GetLastMonthTransported(src, mate) +
			           " civ_delivered_lm=" + GSIndustry.GetLastMonthTransported(src, civ) +
			           " troops_lm=" + troops);
		}
		if (max_stock > 500 && troops > 0) break;
	}
	GSLog.Info("[barr] FINAL max_reserve=" + max_stock + " over_cap=" + over_cap +
	           " troops_lm=" + troops);

	// Storage: Materiel accumulates as a meaningful reserve...
	t.Case("materiel_reserve_accumulates");
	t.AssertTrue(max_stock > 100, "Materiel stockpiles at the Barracks (reserve grows past 100)");

	// ...and never exceeds the 1000 cap.
	t.Case("reserve_capped_at_1000");
	t.AssertTrue(!over_cap, "Materiel reserve never exceeds the 1000 cap");

	// Conversion: Civilians + reserve produce Troops.
	t.Case("conversion_produces_troops");
	t.AssertTrue(troops > 0, "Barracks converts Materiel + Civilians into Troops");
}
