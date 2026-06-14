/*
 * s2.0_territory_retain_and_flip.nut — sticky vs neutral, flip vs enemy.
 * @long
 * @requires-grf
 * @requires-company
 *
 * Two scenarios on the same map:
 *
 *   A. Sticky territory while alive.
 *      Build an attacker Outpost + a rail rig delivering MATE for
 *      6 in-game months. Snapshot border-marker count. Stop the
 *      train, wait for the stockpile to drain to a LOW but still
 *      positive value (not 0 — alive gate must hold). Snapshot
 *      again. Assert the count is unchanged: tiles that drop off
 *      the live claim square still belong to the owner because the
 *      owner is "active" (stockpile > 0).
 *
 *   B. Territory flip vs enemy claim.
 *      After Phase A, inject a second Outpost belonging to a
 *      different company that claims tiles previously held by the
 *      attacker. Verify those tiles transfer to the enemy and the
 *      marker count reflects the new owner.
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

// Mock marker placement to keep test independent of GRF object
// availability + company-mode tile-ownership checks. Real game uses
// GSObjectType.BuildObject; this test counts state instead.
class TestGS extends MainGS {
	_next_sentinel = 1000;
	function PlaceBoundaryMarker(tile) {
		local id = this._next_sentinel;
		this._next_sentinel = id + 1;
		return id;
	}
	function RemoveBoundaryMarker(tile, marker) { return true; }
}

function _count_markers_for(gs, owner) {
	local n = 0;
	foreach (t, o in gs.boundary_signs_owner) {
		if (o == owner && (t in gs.boundary_signs)) n++;
	}
	return n;
}

function _run_month_cycle(gs) {
	local outposts = gs.GatherOutposts(false);
	gs.PollOutpostMateDeliveries(outposts);
	gs.RunPulsePipeline(outposts);
	// Build the per-tile claim from the live outposts, then the
	// per-company claim view + M2 transitions + boundary placement.
	local per_tile = gs.BuildPerCompanyClaims(outposts);
	local active_owners = {};
	foreach (op in outposts.list) {
		if (op.stockpile <= 0) continue;
		local own = gs.OutpostOwner(op.id);
		if (own != -1) active_owners[own] <- true;
	}
	gs.ownership_matrix = gs.ApplyM2Transitions(per_tile, gs.ownership_matrix,
	                                            active_owners);
	local boundary_owners = gs.ComputeBoundaryByOwner(gs.ownership_matrix);
	gs.ApplyBoundaryByOwner(boundary_owners);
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
	t.Case("mate"); t.AssertNeq(mate, -1, "MATE present");
	t.Case("op_type"); t.AssertNeq(op_type, -1, "Outpost type present");
	t.Case("src_type"); t.AssertNeq(src_type, -1, "[TEST] All Supplies present");
	if (mate == -1 || op_type == -1 || src_type == -1) return;

	gs.outpost_mate_in           = {};
	gs.outpost_owner             = {};
	gs.ownership_matrix          = {};
	gs.outpost_dmg_dealt_lm      = {};
	gs.outpost_dmg_received_lm   = {};
	gs.outpost_offense_component = {};
	gs.outpost_troops_last_month = {};
	gs.boundary_signs            = {};
	gs.boundary_signs_owner      = {};
	gs.pending_removal           = {};
	gs.defense_cargo             = mate;
	gs.offense_cargo             = -1;
	gs.outpost_type              = op_type;
	gs.human_company             = company;
	gs.training_dummy_iid        = -1;
	gs.boundary_use_objects      = false;
	gs.boundary_fence_type       = -1;

	gs.EnableRawIndustryConstruction();

	// --- Build rig: 14x7 flat region, stations FIRST then industries.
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
	local opT    = XY(bx + 10, R + 2);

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
	local op_ok  = GSIndustryType.BuildIndustry(op_type, opT);
	t.Case("industries_built");
	t.AssertTrue(src_ok && op_ok, "src=" + src_ok + " op=" + op_ok);
	if (!(src_ok && op_ok)) return;

	local id_atk = -1;
	foreach (i, _ in GSIndustryList()) {
		if (GSIndustry.GetIndustryType(i) != op_type) continue;
		if (i > id_atk) id_atk = i;
	}
	t.Case("attacker_id"); t.AssertNeq(id_atk, -1, "attacker id resolved");
	gs.outpost_owner[id_atk] <- company;

	// Train: loco + 3 MATE-refit wagons. OF_FULL_LOAD at source.
	local lv = -1, veh_ok = false;
	{
		local cm = GSCompanyMode(company);
		local rt = _working_railtype();
		local loco = -1, mwag = -1;
		foreach (e, _ in GSEngineList(GSVehicle.VT_RAIL)) {
			if (!GSEngine.IsBuildable(e)) continue;
			if (GSEngine.IsWagon(e)) {
				if (mwag == -1 && GSEngine.CanRefitCargo(e, mate)
				              && GSEngine.CanRunOnRail(e, rt)) mwag = e;
			} else if (loco == -1 && GSEngine.HasPowerOnRail(e, rt)) {
				loco = e;
			}
		}
		if (loco != -1 && mwag != -1) {
			lv = GSVehicle.BuildVehicle(depotT, loco);
			if (GSVehicle.IsValidVehicle(lv)) {
				for (local i = 0; i < 3; i++) {
					GSController.Sleep(1);
					local w = GSVehicle.BuildVehicleWithRefit(depotT, mwag, mate);
					if (GSVehicle.IsValidVehicle(w)) GSVehicle.MoveWagon(w, 0, lv, 0);
				}
				GSOrder.AppendOrder(lv, stSrc, GSOrder.OF_FULL_LOAD);
				GSOrder.AppendOrder(lv, stDst, GSOrder.OF_UNLOAD | GSOrder.OF_NO_LOAD);
				veh_ok = GSVehicle.StartStopVehicle(lv);
			}
		}
	}
	t.Case("train_started");
	t.AssertTrue(veh_ok, "train started");
	if (!veh_ok) return;

	// --- Phase A: 6 months of supply. ---------------------------------
	local last_month = -1;
	local months_A = 0;
	local stock_peak = 0;
	for (local i = 0; i < 350 && months_A < 6; i++) {
		GSController.Sleep(200);
		local m = _absmonth();
		if (m == last_month) continue;
		last_month = m;
		months_A++;
		_run_month_cycle(gs);
		local s = GSIndustry.GetStockpiledCargo(id_atk, mate);
		if (s > stock_peak) stock_peak = s;
		GSLog.Info("[retain] phaseA m=" + m + " stock=" + s +
		           " markers=" + _count_markers_for(gs, company) +
		           " ownership=" + gs.ownership_matrix.len());
	}
	t.Case("phaseA_stock_grew");
	t.AssertTrue(stock_peak > 50,
		"stockpile grew during 6 months of supply (peak=" + stock_peak + ")");
	local count_A = _count_markers_for(gs, company);
	t.Case("phaseA_markers_placed");
	t.AssertTrue(count_A > 0,
		"attacker has border markers after Phase A (count=" + count_A + ")");

	// --- Phase B: stop train, wait for stockpile to drop low. ---------
	GSVehicle.StartStopVehicle(lv);
	GSLog.Info("[retain] phase B: train stopped (count_A=" + count_A + ")");

	local count_B = -1;
	local final_stock = -1;
	for (local i = 0; i < 350; i++) {
		GSController.Sleep(200);
		local m = _absmonth();
		if (m == last_month) continue;
		last_month = m;
		_run_month_cycle(gs);
		final_stock = GSIndustry.GetStockpiledCargo(id_atk, mate);
		local mc = _count_markers_for(gs, company);
		GSLog.Info("[retain] phaseB m=" + m + " stock=" + final_stock +
		           " markers=" + mc);
		// Wait until stockpile dropped to LOW but still > 0 (alive
		// gate must hold for the sticky rule to apply).
		if (final_stock > 0 && final_stock < 100) {
			count_B = mc;
			break;
		}
		if (final_stock == 0) {
			// Overshot — stockpile reached 0. Sticky no longer applies.
			// Record count at this point but flag the case.
			count_B = mc;
			break;
		}
	}
	t.Case("phaseB_stock_low_but_positive");
	t.AssertTrue(final_stock > 0,
		"final stockpile > 0 (alive gate holds; final=" + final_stock + ")");
	t.Case("phaseB_marker_count_unchanged");
	t.AssertEq(count_B, count_A,
		"marker count unchanged after train stops while stockpile " +
		"stays > 0 (A=" + count_A + " B=" + count_B + ")");

	// --- Phase C: territory FLIP — enemy claims overlap. --------------
	// Inject a synthetic second Outpost belonging to a different
	// company by registering its id in outpost_owner + feeding it via
	// outposts.list. Real engine-side industry not built; instead, we
	// hand-roll the outposts.list for one ApplyM2Transitions cycle and
	// verify ownership flips at the overlap.
	local enemy_owner = 99;
	local enemy_iid   = 9999;   // synthetic id, not a real industry
	gs.outpost_owner[enemy_iid] <- enemy_owner;

	// Find a player-owned tile to use as a flip reference. Choose the
	// south-east-most tile of the attacker's current claim — that's
	// likely covered by both A and B if we centre the enemy outpost
	// nearby.
	local some_player_tile = -1;
	foreach (tile, owner in gs.ownership_matrix) {
		if (owner == company) { some_player_tile = tile; break; }
	}
	t.Case("phaseC_have_player_tile");
	t.AssertNeq(some_player_tile, -1, "attacker still owns at least one tile");
	if (some_player_tile == -1) return;

	// Place enemy outpost centred at some_player_tile so its claim
	// square (radius derived from MAX_radius - we use a synthetic
	// large radius) overlaps the player.
	local enemy_centre = some_player_tile;
	local atk_centre = gs.OutpostClaimCentre(id_atk);

	// Synthesize outposts.list for one cycle. Attacker: real outpost
	// with REAL gathered values (radius shrinking as MATE drains).
	// Enemy: synthetic.
	local atk_outposts = gs.GatherOutposts(false);
	local atk_op = null;
	foreach (op in atk_outposts.list) {
		if (op.id == id_atk) { atk_op = op; break; }
	}
	t.Case("phaseC_atk_op_present");
	t.AssertTrue(atk_op != null, "attacker still in outposts.list");
	if (atk_op == null) return;

	local enemy_op = { id = enemy_iid, claim_centre = enemy_centre,
	                   centre = enemy_centre, radius = 10,
	                   stockpile = 1000, stocked = true };
	local list = { list = [atk_op, enemy_op], seen = {} };
	local per_tile = gs.BuildPerCompanyClaims(list);
	local active_owners = { [company] = true, [enemy_owner] = true };
	gs.ownership_matrix = gs.ApplyM2Transitions(per_tile, gs.ownership_matrix,
	                                            active_owners);
	local boundary_owners = gs.ComputeBoundaryByOwner(gs.ownership_matrix);
	gs.ApplyBoundaryByOwner(boundary_owners);

	local count_enemy = _count_markers_for(gs, enemy_owner);
	t.Case("phaseC_enemy_has_markers");
	t.AssertTrue(count_enemy > 0,
		"enemy now has border markers after claiming overlap (count=" +
		count_enemy + ")");

	// Check that at least one previously-player tile flipped to enemy.
	// Specifically: a tile in enemy's claim but NOT in attacker's
	// current claim (atk_op.radius). Should be enemy-owned in
	// ownership_matrix.
	local flipped = 0;
	local atk_r = atk_op.radius;
	local atk_cx = GSMap.GetTileX(atk_centre);
	local atk_cy = GSMap.GetTileY(atk_centre);
	local en_cx = GSMap.GetTileX(enemy_centre);
	local en_cy = GSMap.GetTileY(enemy_centre);
	for (local dx = -10; dx <= 10; dx++) {
		for (local dy = -10; dy <= 10; dy++) {
			local x = en_cx + dx;
			local y = en_cy + dy;
			local t_idx = GSMap.GetTileIndex(x, y);
			if (!(t_idx in gs.ownership_matrix)) continue;
			if (gs.ownership_matrix[t_idx] != enemy_owner) continue;
			// Verify NOT in attacker's current claim square.
			local adx = x - atk_cx; if (adx < 0) adx = -adx;
			local ady = y - atk_cy; if (ady < 0) ady = -ady;
			if (adx <= atk_r && ady <= atk_r) continue;
			flipped++;
		}
	}
	t.Case("phaseC_tiles_flipped_to_enemy");
	t.AssertTrue(flipped > 0,
		"at least one tile outside attacker's current claim is now " +
		"owned by enemy (count=" + flipped + ")");
}
