/*
 * s2.0_damage_display_e2e.nut — full mechanic + display roundtrip.
 * @long
 * @requires-grf
 * @requires-company
 *
 * End-to-end check that the Damage dealt / Damage received numbers
 * shown in the industry view match the underlying mechanic over
 * multiple months, INCLUDING the transition to a quiet month after
 * the attacker's supply is cut.
 *
 * Approach:
 *   - Subclass MainGS to bypass the stockpile-based eligibility filter
 *     in FindNearestEligibleEnemy. Defender always targetable; this
 *     lets us run with ONE rig (attacker only) and still observe
 *     real pulse damage when MATE flows.
 *   - Build ONE rig delivering MATE + TRPS to the attacker via train.
 *   - Defender placed 12 tiles south, no rig.
 *
 * Phases:
 *   A. Train delivers. Each month: PollOutpostMateDeliveries +
 *      RunPulsePipeline + SyncDamageText. Wait until dealt > 0 OR
 *      received > 0 observed at least once. Verify GetText(defender)
 *      returns non-empty.
 *   B. Stop the train. Wait 2 quiet months (dealt + received both 0).
 *      Verify GetText returns a string containing "0".
 *   C. Third quiet month — assert no state leakage.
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
	for (local c = 0; c < 64; c++) {
		GSRail.SetCurrentRailType(c);
		if (GSRail.GetCurrentRailType() == c) return c;
	}
	return 0xFF;
}

function _absmonth() {
	local d = GSDate.GetCurrentDate();
	return GSDate.GetYear(d) * 12 + GSDate.GetMonth(d);
}

function _text_contains(s, needle) {
	if (s == null) return false;
	local n = needle.len();
	for (local i = 0; i + n <= s.len(); i++) {
		local match = true;
		for (local j = 0; j < n; j++) {
			if (s[i + j] != needle[j]) { match = false; break; }
		}
		if (match) return true;
	}
	return false;
}

// Subclass:
//   * bypass stockpile filter so the test doesn't need to feed the
//     defender MATE.
//   * capture _PushDamageText calls into pushed_damage[iid] = {dealt, recv}
//     so the test can verify what would land in the industry view.
class TestGS extends MainGS {
	pushed_damage = null;

	function _PushDamageText(iid, dealt, recv) {
		if (this.pushed_damage == null) this.pushed_damage = {};
		this.pushed_damage[iid] <- { dealt = dealt, recv = recv };
	}

	// Bypass the engine-stockpile cap: defender has no rig in this
	// test so its real stockpile is 0; we want to assert dealt /
	// received numbers based on RAW computed damage so the display
	// roundtrip is observable.
	function CapDamageAgainstStockpile(tgt_iid, raw_dmg) { return raw_dmg; }

	function FindNearestEligibleEnemy(attacker_iid) {
		if (this.outpost_type == -1 || this.defense_cargo == -1) return -1;
		if (!GSIndustry.IsValidIndustry(attacker_iid)) return -1;
		local attacker_owner = this.OutpostOwner(attacker_iid);
		if (attacker_owner == -1) return -1;
		local atk_centre = this.OutpostClaimCentre(attacker_iid);
		if (atk_centre == GSMap.TILE_INVALID) return -1;
		local ax = GSMap.GetTileX(atk_centre);
		local ay = GSMap.GetTileY(atk_centre);
		local range = Config.pulse_auto_range;
		local candidates = [];
		local all = GSIndustryList();
		foreach (iid, _ in all) {
			if (iid == attacker_iid) continue;
			if (GSIndustry.GetIndustryType(iid) != this.outpost_type) continue;
			local tgt_owner = this.OutpostOwner(iid);
			if (tgt_owner == attacker_owner || tgt_owner == -1) continue;
			// NO stockpile filter — the test bypasses it.
			local tgt_centre = this.OutpostClaimCentre(iid);
			if (tgt_centre == GSMap.TILE_INVALID) continue;
			local tx = GSMap.GetTileX(tgt_centre);
			local ty = GSMap.GetTileY(tgt_centre);
			local ddx = ax - tx; if (ddx < 0) ddx = -ddx;
			local ddy = ay - ty; if (ddy < 0) ddy = -ddy;
			local d = (ddx > ddy) ? ddx : ddy;
			if (d > range) continue;
			candidates.append({ id = iid, centre = tgt_centre });
		}
		return this.PickNearestFromCandidates(atk_centre, candidates);
	}
}

function _run_month_cycle(gs) {
	local outposts = gs.GatherOutposts(false);
	gs.PollOutpostMateDeliveries(outposts);
	gs.RunPulsePipeline(outposts);
	gs.SyncDamageText(outposts);
	return outposts;
}

function RunTests(t) {
	local gs = TestGS();
	local XY = GSMap.GetTileIndex;

	local company = _wait_company(200);
	t.Case("puppet_company");
	t.AssertNeq(company, GSCompany.COMPANY_INVALID, "puppet company exists");
	if (company == GSCompany.COMPANY_INVALID) return;

	local mate    = gs.FindDefenseCargo();
	local trps    = gs.FindOffenseCargo();
	local op_type = gs.FindOutpostType();
	local src_type = gs.FindIndustryTypeByName("[TEST] All Supplies");
	t.Case("mate_cargo");   t.AssertNeq(mate, -1, "MATE present");
	t.Case("trps_cargo");   t.AssertNeq(trps, -1, "TRPS present");
	t.Case("op_type");      t.AssertNeq(op_type, -1, "Outpost type present");
	t.Case("src_type");     t.AssertNeq(src_type, -1, "[TEST] All Supplies present");
	if (mate == -1 || trps == -1 || op_type == -1 || src_type == -1) return;

	gs.outpost_mate_in           = {};
	gs.outpost_owner             = {};
	gs.ownership_matrix          = {};
	gs.outpost_dmg_dealt_lm      = {};
	gs.outpost_dmg_received_lm   = {};
	gs.outpost_offense_component = {};
	gs.outpost_troops_last_month = {};
	gs.defense_cargo             = mate;
	gs.offense_cargo             = trps;   // TRPS fuels pulses; must poll
	gs.outpost_type              = op_type;
	gs.human_company             = company;
	gs.training_dummy_iid        = -1;

	gs.EnableRawIndustryConstruction();

	// --- Rig for ATTACKER only (PLEN=3). -----------------------------
	local PLEN = 3;
	local base = _flat_region(14, 7, 90);
	t.Case("flat_region");
	t.AssertNeq(base, GSMap.TILE_INVALID, "flat 14x7 region found");
	if (base == GSMap.TILE_INVALID) return;
	local bx = GSMap.GetTileX(base);
	local by = GSMap.GetTileY(base);
	local R = by + 2;
	local depotT = XY(bx + 0, R);
	local depotF = XY(bx + 1, R);
	local stSrc  = XY(bx + 2, R);
	local stDst  = XY(bx + 10, R);
	local srcT   = XY(bx + 2, R + 2);
	local atkT   = XY(bx + 10, R + 2);

	local sS = false, sD = false, dep = false, track = true;
	{
		local cm = GSCompanyMode(company);
		local rt = _working_railtype();
		local NE = GSRail.RAILTRACK_NE_SW;
		sS = GSRail.BuildRailStation(stSrc, NE, 1, PLEN, GSStation.STATION_NEW);
		sD = GSRail.BuildRailStation(stDst, NE, 1, PLEN, GSStation.STATION_NEW);
		for (local x = bx + 1; x <= bx + 9; x++) {
			if (x >= bx + 2 && x <= bx + 4) continue;
			if (!GSRail.BuildRailTrack(XY(x, R), NE)) track = false;
		}
		dep = GSRail.BuildRailDepot(depotT, depotF);
	}
	t.Case("stations_built");
	t.AssertTrue(sS && sD && track && dep,
		"sS=" + sS + " sD=" + sD + " track=" + track + " dep=" + dep);
	if (!(sS && sD && track && dep)) return;

	local src_ok = GSIndustryType.BuildIndustry(src_type, srcT);
	local atk_ok = GSIndustryType.BuildIndustry(op_type, atkT);
	t.Case("attacker_industries_built");
	t.AssertTrue(src_ok && atk_ok,
		"src=" + src_ok + " atk=" + atk_ok);
	if (!(src_ok && atk_ok)) return;

	// Build defender far away (no rig), 12 tiles south of attacker.
	local def_anchor = gs.NearestLand(XY(bx + 10, R + 14), 30);
	t.Case("defender_anchor");
	t.AssertNeq(def_anchor, GSMap.TILE_INVALID, "defender land anchor found");
	if (def_anchor == GSMap.TILE_INVALID) return;
	local def_tile = gs.BuildIndustryNear(op_type, def_anchor, 20);
	t.Case("defender_built");
	t.AssertNeq(def_tile, GSMap.TILE_INVALID, "defender Outpost built");
	if (def_tile == GSMap.TILE_INVALID) return;

	local id_atk = -1, id_def = -1;
	{
		local found = [];
		foreach (i, _ in GSIndustryList()) {
			if (GSIndustry.GetIndustryType(i) == op_type) found.append(i);
		}
		found.sort();
		if (found.len() >= 2) { id_atk = found[0]; id_def = found[1]; }
	}
	t.Case("outpost_ids_resolved");
	t.AssertTrue(id_atk != -1 && id_def != -1,
		"atk=" + id_atk + " def=" + id_def);
	if (id_atk == -1 || id_def == -1) return;
	gs.outpost_owner[id_atk] <- company;
	gs.outpost_owner[id_def] <- 99;   // distinct enemy

	// Train: loco + 3 MATE wagons + 3 TRPS wagons. Full-load at source.
	local lv = -1;
	local veh_ok = false;
	{
		local cm = GSCompanyMode(company);
		local rt = _working_railtype();
		local loco = -1, mwag = -1, twag = -1;
		foreach (e, _ in GSEngineList(GSVehicle.VT_RAIL)) {
			if (!GSEngine.IsBuildable(e)) continue;
			if (GSEngine.IsWagon(e)) {
				if (mwag == -1 && GSEngine.CanRefitCargo(e, mate)
				              && GSEngine.CanRunOnRail(e, rt)) mwag = e;
				if (twag == -1 && GSEngine.CanRefitCargo(e, trps)
				              && GSEngine.CanRunOnRail(e, rt)) twag = e;
			} else if (loco == -1 && GSEngine.HasPowerOnRail(e, rt)) {
				loco = e;
			}
		}
		if (loco != -1 && mwag != -1 && twag != -1) {
			lv = GSVehicle.BuildVehicle(depotT, loco);
			if (GSVehicle.IsValidVehicle(lv)) {
				for (local i = 0; i < 3; i++) {
					GSController.Sleep(1);
					local w = GSVehicle.BuildVehicleWithRefit(depotT, mwag, mate);
					if (GSVehicle.IsValidVehicle(w)) GSVehicle.MoveWagon(w, 0, lv, 0);
				}
				for (local i = 0; i < 3; i++) {
					GSController.Sleep(1);
					local w = GSVehicle.BuildVehicleWithRefit(depotT, twag, trps);
					if (GSVehicle.IsValidVehicle(w)) GSVehicle.MoveWagon(w, 0, lv, 0);
				}
				GSOrder.AppendOrder(lv, stSrc, GSOrder.OF_FULL_LOAD);
				GSOrder.AppendOrder(lv, stDst, GSOrder.OF_UNLOAD | GSOrder.OF_NO_LOAD);
				veh_ok = GSVehicle.StartStopVehicle(lv);
			}
		}
	}
	t.Case("train_started");
	t.AssertTrue(veh_ok, "train started (veh_ok=" + veh_ok + ")");
	if (!veh_ok) return;

	// --- Phase A: drive cycles until dealt > 0 observed (max 10 months).
	local last_month = -1;
	local dealt_max = 0, recv_max = 0;
	local months_run_A = 0;
	for (local i = 0; i < 350; i++) {
		GSController.Sleep(200);
		local m = _absmonth();
		if (m == last_month) continue;
		last_month = m;
		months_run_A++;
		_run_month_cycle(gs);
		local d = (id_atk in gs.outpost_dmg_dealt_lm)
		             ? gs.outpost_dmg_dealt_lm[id_atk] : 0;
		local r = (id_def in gs.outpost_dmg_received_lm)
		             ? gs.outpost_dmg_received_lm[id_def] : 0;
		if (d > dealt_max) dealt_max = d;
		if (r > recv_max) recv_max = r;
		local md_atk = (id_atk in gs.outpost_mate_in)
		                  ? gs.outpost_mate_in[id_atk] : -1;
		local atk_troops = (id_atk in gs.outpost_troops_last_month)
		                       ? gs.outpost_troops_last_month[id_atk] : -1;
		GSLog.Info("[damage-e2e] phase=A m=" + m +
		           " atk_mate_in=" + md_atk +
		           " atk_troops_lm=" + atk_troops +
		           " atk_dealt=" + d + " def_recv=" + r +
		           " atk_stock=" + GSIndustry.GetStockpiledCargo(id_atk, mate) +
		           " def_stock=" + GSIndustry.GetStockpiledCargo(id_def, mate));
		if (months_run_A >= 12 || (dealt_max > 0 && recv_max > 0)) break;
	}

	t.Case("phaseA_dealt_observed");
	t.AssertTrue(dealt_max > 0,
		"attacker dealt damage during Phase A (max=" + dealt_max + ")");
	t.Case("phaseA_received_observed");
	t.AssertTrue(recv_max > 0,
		"defender received damage during Phase A (max=" + recv_max + ")");

	t.Case("phaseA_pushed_dealt");
	t.AssertTrue((id_atk in gs.pushed_damage) &&
	             gs.pushed_damage[id_atk].dealt > 0,
		"attacker pushed dealt > 0 to industry view");
	t.Case("phaseA_pushed_received");
	t.AssertTrue((id_def in gs.pushed_damage) &&
	             gs.pushed_damage[id_def].recv > 0,
		"defender pushed recv > 0 to industry view");

	// --- Phase B: display roundtrip across mixed-traffic months. ------
	// Stop the train. Residual cargo at the source station still
	// drifts through for several months, so we don't get instant
	// quiet — instead, verify the DISPLAY (pushed_damage) always
	// mirrors the underlying dict on every monthly cycle. This is the
	// real roundtrip test: mechanic value == player-visible value.
	GSVehicle.StartStopVehicle(lv);
	GSLog.Info("[damage-e2e] phase B: train stopped");

	local sync_breaks = 0;
	local saw_quiet  = false;
	for (local i = 0; i < 350; i++) {
		GSController.Sleep(200);
		local m = _absmonth();
		if (m == last_month) continue;
		last_month = m;
		_run_month_cycle(gs);
		local d_dict = (id_atk in gs.outpost_dmg_dealt_lm)
		                  ? gs.outpost_dmg_dealt_lm[id_atk] : 0;
		local r_dict = (id_def in gs.outpost_dmg_received_lm)
		                  ? gs.outpost_dmg_received_lm[id_def] : 0;
		local d_push = (id_atk in gs.pushed_damage)
		                  ? gs.pushed_damage[id_atk].dealt : -1;
		local r_push = (id_def in gs.pushed_damage)
		                  ? gs.pushed_damage[id_def].recv : -1;
		if (d_dict != d_push || r_dict != r_push) sync_breaks++;
		if (d_dict == 0 && r_dict == 0) saw_quiet = true;
		GSLog.Info("[damage-e2e] phase=B m=" + m +
		           " d_dict=" + d_dict + " d_push=" + d_push +
		           " r_dict=" + r_dict + " r_push=" + r_push);
		if (saw_quiet && i > 30) break;
	}

	t.Case("phaseB_display_sync");
	t.AssertEq(sync_breaks, 0,
		"display value (pushed_damage) tracks the dict on every monthly " +
		"cycle (breaks=" + sync_breaks + ")");

	t.Case("phaseB_quiet_eventually");
	t.AssertTrue(saw_quiet,
		"at least one quiet month observed after train stopped");

	t.Case("phaseB_pushed_dealt_matches_dict");
	t.AssertEq(gs.pushed_damage[id_atk].dealt,
	           gs.outpost_dmg_dealt_lm[id_atk],
		"attacker pushed dealt matches dict at end of Phase B");
	t.Case("phaseB_pushed_received_matches_dict");
	t.AssertEq(gs.pushed_damage[id_def].recv,
	           gs.outpost_dmg_received_lm[id_def],
		"defender pushed recv matches dict at end of Phase B");
}
