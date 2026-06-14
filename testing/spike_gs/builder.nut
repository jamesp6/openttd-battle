/*
 * builder.nut — Stage 2.1 SpikeBuilder. Canonical 2-company fixture
 *               authoring library, callable from BOTH the standalone
 *               SpikeGS (main.nut) AND the scripted-test scenario
 *               (testing/scenarios/s2.1_spike_fixture.nut), so the
 *               same geometry exercises both probe paths.
 *
 * Fixture (locked in CLAUDE.md + design/stage2.1_tasks.md, with the
 * 2026-06-14 amendment: HQ dropped from the shared fixture because it
 * collides with the rail row at y=30 and is not itself a Phase 1
 * dependency. Phase 2's HQ-refused probe builds its HQ ad-hoc):
 *
 *     Outpost industry               (32, 34)   3x3
 *     [TEST] All Supplies            (24, 34)   2x2   8 W of Outpost
 *     Station A (load, 3 plat NE_SW) (24, 30)         24..26, y=30
 *     Station B (unload, 3 plat)     (32, 30)         32..34, y=30
 *     Track                          27..31, y=30     5 straight tiles
 *     Rail depot                     (23, 30) front (24, 30)
 *
 * Train = 1 loco + 5 MATE-refit wagons. Orders: A=OF_NONE, B=OF_UNLOAD|
 * OF_NO_LOAD. Single platform at B forces vanilla auto-reverse.
 *
 * Everything is within Chebyshev 10 of the Outpost anchor (32,34) so a
 * second company founded anywhere near the corners will have its territory
 * trivially overlap the fixture once Stage 2.1 probes run.
 *
 * The class deliberately does NOT consult MainGS / mod state — the spike
 * fixture is independent of the production GS so its outcomes describe
 * raw engine + script-API behaviour, not the mod's policy layer.
 */

class SpikeBuilder {
	// Inputs
	company  = -1;     // company id (the puppet that owns the fixture)
	t        = null;   // optional Harness — if set, each step opens a
	                   // Case() and writes a PASS/FAIL via AssertTrue.
	auto_start = true; // when false, _StartTrain is skipped — train
	                   // built + orders wired but parked in depot.
	                   // Used by the Phase 2 demolition-probe scenario
	                   // so the rail row is empty when probed.

	// Resolved during _ResolveTypes
	mate_cargo  = -1;
	outpost_type = -1;
	supplier_type = -1;
	railtype     = -1;

	// Materialised geometry (filled as steps complete)
	supplier_tile = -1;
	outpost_tile  = -1;
	station_a    = -1;
	station_b    = -1;
	depot_tile   = -1;
	depot_front  = -1;
	loco         = -1;
	wagons       = null;   // array of vehicle ids

	constructor(company, harness, auto_start = true) {
		this.company    = company;
		this.t          = harness;
		this.auto_start = auto_start;
		this.wagons     = [];
	}

	// --- step helpers ------------------------------------------------

	function _say(s) {
		GSLog.Info("[spike] " + s);
	}

	// Open a harness case + record outcome. When `t == null` (standalone
	// mode) the harness is bypassed; only GSLog.Info traces remain.
	function _step(name, ok, detail) {
		this._say(name + " -> " + (ok ? "OK" : "FAIL") +
		          (detail == null ? "" : " (" + detail + ")"));
		if (this.t != null) {
			this.t.Case(name);
			this.t.AssertTrue(ok, detail == null ? name : detail);
		}
		return ok;
	}

	function _xy(x, y) {
		return GSMap.GetTileIndex(x, y);
	}

	function _flat(tile) {
		return GSMap.IsValidTile(tile) && GSTile.IsBuildable(tile) &&
		       GSTile.GetSlope(tile) == GSTile.SLOPE_FLAT;
	}

	function _find_flat_rect_near(cx, cy, w, h, max_r) {
		// Spiral outward from (cx,cy) looking for a w*h flat buildable
		// rectangle. Returns the NW corner tile or TILE_INVALID.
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
							if (!this._flat(this._xy(ox + x, oy + y))) ok = false;
						}
					}
					if (ok) return this._xy(ox, oy);
				}
			}
		}
		return GSMap.TILE_INVALID;
	}

	// --- pipeline ----------------------------------------------------

	function BuildAll() {
		this._TopUpCash();
		if (!this._ResolveTypes())   return false;
		if (!this._BuildSupplier())  return false;
		if (!this._BuildOutpost())   return false;
		if (!this._BuildRail())      return false;
		if (!this._BuildTrain())     return false;
		if (!this._WireOrders())     return false;
		if (this.auto_start) {
			if (!this._StartTrain()) return false;
		} else {
			this._say("auto_start=false; train parked in depot, no StartStopVehicle");
		}
		this._say("BuildAll() complete");
		return true;
	}

	function _TopUpCash() {
		// Belt-and-braces: ChangeBankBalance + SetLoanAmount(max). The
		// puppet AI calls SetLoanAmount in its own Start() but the GS
		// may beat it to the punch. Idempotent.
		local c = this.company;
		GSCompany.ChangeBankBalance(c, 100000000,
			GSCompany.EXPENSES_OTHER, GSMap.TILE_INVALID);
		{
			local cm = GSCompanyMode(c);
			GSCompany.SetLoanAmount(GSCompany.GetMaxLoanAmount());
		}
		this._say("topped up cash for company " + c);
	}

	function _ResolveTypes() {
		// MATE cargo by label.
		foreach (cg, _ in GSCargoList()) {
			if (GSCargo.GetCargoLabel(cg) == "MATE") { this.mate_cargo = cg; break; }
		}
		// Industry types by exact name. Vanilla 1950s temperate ships
		// the GRF's Outpost + [TEST] All Supplies once warworks.grf
		// loads (`@requires-grf`).
		foreach (it, _ in GSIndustryTypeList()) {
			local nm = GSIndustryType.GetName(it);
			if (nm == "Outpost")             this.outpost_type  = it;
			if (nm == "[TEST] All Supplies") this.supplier_type = it;
		}
		// Allow GS-driven raw-industry placement (Outpost is a raw
		// producer; without this the engine refuses BuildIndustry on it).
		GSGameSettings.SetValue("construction.raw_industry_construction", 2);

		local ok = (this.mate_cargo != -1) &&
		           (this.outpost_type != -1) &&
		           (this.supplier_type != -1);
		return this._step("types_resolved", ok,
			"mate=" + this.mate_cargo +
			" outpost=" + this.outpost_type +
			" supplier=" + this.supplier_type);
	}

	// BuildHQ removed (2026-06-14): the canonical "4 NW of Outpost"
	// position (28, 30) collides with the rail row at y=30. HQ is not
	// a Phase 1 dependency — the Phase 2 HQ-refused probe builds an
	// HQ ad-hoc on demand. Method intentionally absent so any caller
	// expecting it errors loudly rather than silently regressing.

	function _BuildSupplier() {
		// BuildIndustry is exact-tile placement; if (24,34) is unsuitable
		// the seed is wrong and the spike author has to bump @seed:N.
		local tile = this._xy(24, 34);
		local ok = GSIndustryType.BuildIndustry(this.supplier_type, tile);
		if (ok) this.supplier_tile = tile;
		return this._step("supplier_built", ok, "tile=(24,34)");
	}

	function _BuildOutpost() {
		local tile = this._xy(32, 34);
		local ok = GSIndustryType.BuildIndustry(this.outpost_type, tile);
		if (ok) this.outpost_tile = tile;
		return this._step("outpost_built", ok, "tile=(32,34)");
	}

	function _BuildRail() {
		// Pick the first usable rail type the engine reports — same
		// trick as testing/scenarios/s2.0_e2e_attack.nut::_working_railtype.
		for (local c = 0; c < 64; c++) {
			GSRail.SetCurrentRailType(c);
			if (GSRail.GetCurrentRailType() == c) { this.railtype = c; break; }
		}
		if (this.railtype == -1) {
			return this._step("railtype_resolved", false, "no usable rail type");
		}

		local NE = GSRail.RAILTRACK_NE_SW;
		local stA = this._xy(24, 30);   // station A NW corner; tiles 24..26
		local stB = this._xy(32, 30);   // station B NW corner; tiles 32..34
		local dep = this._xy(23, 30);
		local depF = this._xy(24, 30);

		local sA_ok = false, sB_ok = false, track_ok = true, dep_ok = false;
		{
			local cm = GSCompanyMode(this.company);
			sA_ok = GSRail.BuildRailStation(stA, NE, 1, 3, GSStation.STATION_NEW);
			sB_ok = GSRail.BuildRailStation(stB, NE, 1, 3, GSStation.STATION_NEW);
			// Track gap: x=27..31 at y=30.
			for (local x = 27; x <= 31; x++) {
				if (!GSRail.BuildRailTrack(this._xy(x, 30), NE)) track_ok = false;
			}
			dep_ok = GSRail.BuildRailDepot(dep, depF);
		}

		if (sA_ok) this.station_a = stA;
		if (sB_ok) this.station_b = stB;
		if (dep_ok) {
			this.depot_tile  = dep;
			this.depot_front = depF;
		}

		local ok = sA_ok && sB_ok && track_ok && dep_ok;
		return this._step("rail_built", ok,
			"sA=" + sA_ok + " sB=" + sB_ok +
			" track=" + track_ok + " depot=" + dep_ok);
	}

	function _BuildTrain() {
		// Pick loco + wagon. Vanilla 1950 temperate: first non-wagon
		// rail engine usable on the chosen railtype; first wagon that
		// can run on that railtype AND can refit to MATE.
		local loco_e = -1, wagon_e = -1;
		foreach (e, _ in GSEngineList(GSVehicle.VT_RAIL)) {
			if (!GSEngine.IsBuildable(e)) continue;
			if (GSEngine.IsWagon(e)) {
				if (wagon_e == -1 &&
				    GSEngine.CanRefitCargo(e, this.mate_cargo) &&
				    GSEngine.CanRunOnRail(e, this.railtype)) {
					wagon_e = e;
				}
			} else if (loco_e == -1 && GSEngine.HasPowerOnRail(e, this.railtype)) {
				loco_e = e;
			}
		}
		if (loco_e == -1 || wagon_e == -1) {
			return this._step("engines_resolved", false,
				"loco=" + loco_e + " wagon=" + wagon_e);
		}

		local lv = -1;
		{
			local cm = GSCompanyMode(this.company);
			lv = GSVehicle.BuildVehicle(this.depot_tile, loco_e);
			if (!GSVehicle.IsValidVehicle(lv)) {
				return this._step("loco_built", false, "BuildVehicle returned " + lv);
			}
			this.loco = lv;
			for (local w = 0; w < 5; w++) {
				local wv = GSVehicle.BuildVehicleWithRefit(
					this.depot_tile, wagon_e, this.mate_cargo);
				if (!GSVehicle.IsValidVehicle(wv)) {
					return this._step("wagon_built", false,
						"wagon " + w + " BuildVehicleWithRefit returned " + wv);
				}
				// MoveWagon(src_veh, src_wagon, dst_veh, dst_wagon):
				// move src_wagon of src_veh to AFTER dst_wagon of dst_veh.
				// w == current count of wagons already attached to lv.
				GSVehicle.MoveWagon(wv, 0, lv, w);
				this.wagons.append(wv);
			}
		}
		return this._step("train_built", true,
			"loco=" + this.loco + " wagons=" + this.wagons.len());
	}

	function _WireOrders() {
		local ok_a = false, ok_b = false;
		{
			local cm = GSCompanyMode(this.company);
			ok_a = GSOrder.AppendOrder(this.loco, this.station_a, GSOrder.OF_NONE);
			ok_b = GSOrder.AppendOrder(this.loco, this.station_b,
				GSOrder.OF_UNLOAD | GSOrder.OF_NO_LOAD);
		}
		return this._step("orders_wired", ok_a && ok_b,
			"A=" + ok_a + " B=" + ok_b);
	}

	function _StartTrain() {
		local ok;
		{
			local cm = GSCompanyMode(this.company);
			ok = GSVehicle.StartStopVehicle(this.loco);
		}
		return this._step("train_started", ok, "loco=" + this.loco);
	}
}
