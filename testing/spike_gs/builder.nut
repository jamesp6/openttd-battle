/*
 * builder.nut — Stage 2.1 SpikeBuilder. Canonical 2-company fixture
 *               authoring library, callable from BOTH the standalone
 *               SpikeGS (main.nut) AND the scripted-test scenario
 *               (testing/scenarios/s2.1_spike_fixture.nut), so the
 *               same geometry exercises both probe paths.
 *
 * Fixture geometry (locked in CLAUDE.md + design/stage2.1_tasks.md,
 * with the 2026-06-14 amendments: HQ dropped from the shared fixture
 * because it collides with the rail row and is not a Phase 1
 * dependency; coordinates expressed RELATIVE to the supplier's NW
 * corner (`base_x`, `base_y`) which `_ResolveBase` resolves either
 * from an explicit anchor or by scanning for the first flat 12×7
 * region near the map centre — the fixture floats on any seed):
 *
 *     Outpost industry               (bx+8, by+0)   3x3
 *     [TEST] All Supplies            (bx+0, by+0)   2x2   8 W of Outpost
 *     Station A (load, 3 plat NE_SW) (bx+0, by-4)         bx+0..bx+2
 *     Station B (unload, 3 plat)     (bx+8, by-4)         bx+8..bx+10
 *     Track                          bx+3..bx+7, by-4     5 straight tiles
 *     Rail depot                     (bx-1, by-4) front (bx+0, by-4)
 *
 * Caller-facing probe-target tiles (all on the rail row, y = by-4):
 *
 *     station_a_middle = bx+1   station_b_middle = bx+9
 *     track_middle     = bx+5
 *     signal_tile      = bx+4   signal_front     = bx+3  (faces west)
 *     waypoint_tile    = bx+6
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

	// Anchor of the fixture. base_x / base_y = the SUPPLIER's NW corner.
	// Resolved by _ResolveBase via a flat-region scan unless the caller
	// passes an explicit anchor to the constructor. All other geometry
	// is computed relative to (base_x, base_y) so the fixture floats on
	// any seed without coordinate-equality assertions breaking.
	base_x       = -1;
	base_y       = -1;

	// Materialised geometry (filled as steps complete). All are tile
	// indices, computed from the resolved base + the canonical offset
	// table in _ComputeGeometry().
	supplier_tile     = -1;   // base_x+0,  base_y+0  (NW of 2x2)
	outpost_tile      = -1;   // base_x+8,  base_y+0  (NW of 3x3)
	station_a         = -1;   // base_x+0,  base_y-4  (NW of 3 plat NE_SW)
	station_b         = -1;   // base_x+8,  base_y-4
	depot_tile        = -1;   // base_x-1,  base_y-4
	depot_front       = -1;   // base_x+0,  base_y-4  (= station_a NW)

	// Convenience tiles exposed for the demolition-probe matrix. Same
	// canonical offsets the scripted-test scenarios used to hard-code
	// at the absolute (25, 30) / (33, 30) / (29, 30) / (27, 30) /
	// (30, 30) coordinates pre-auto-locate.
	station_a_middle  = -1;   // base_x+1,  base_y-4   (middle of station A)
	station_b_middle  = -1;   // base_x+9,  base_y-4   (middle of station B)
	track_middle      = -1;   // base_x+5,  base_y-4   (middle of 5-tile gap)
	signal_tile       = -1;   // base_x+4,  base_y-4   (gap, station-A side
	                          //                        of the second gap tile)
	signal_front      = -1;   // base_x+3,  base_y-4   (signal faces WEST
	                          //                        toward station A / depot
	                          //                        — playtest feedback 2026-06-14
	                          //                        flagged the old east-facing
	                          //                        placement as the wrong way)
	waypoint_tile     = -1;   // base_x+6,  base_y-4   (gap, station-B side)

	loco         = -1;
	wagons       = null;   // array of vehicle ids

	// Optional explicit anchor — if non-null, used verbatim as
	// (base_x, base_y) instead of running the flat-region scan.
	// Useful for regression-locking the fixture to a known seed/tile.
	_anchor      = -1;

	constructor(company, harness, auto_start = true, anchor = -1) {
		this.company    = company;
		this.t          = harness;
		this.auto_start = auto_start;
		this._anchor    = anchor;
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

	// List of (dx, dy) offsets — relative to the bounding-box NW corner
	// — that must be SLOPE_FLAT for the fixture to build. The 5 track
	// gap tiles ((bx+3..bx+7, by-4) → offsets (4..8, 0)) are NOT in
	// this list because BuildRailTrack tolerates non-flat slopes.
	// Everything else (industries, depot, station platforms) demands flat.
	//
	// Bounding box NW corner = (base_x - 1, base_y - 4) so offsets:
	//   depot       = (0, 0)
	//   station_a   = (1, 0), (2, 0), (3, 0)
	//   station_b   = (9, 0), (10, 0), (11, 0)
	//   supplier    = (1, 4), (2, 4), (1, 5), (2, 5)
	//   outpost     = (9, 4)..(11, 4) × (9, 5)..(11, 5) × (9, 6)..(11, 6)
	function _required_flat_offsets() {
		return [
			[0, 0],
			[1, 0], [2, 0], [3, 0],
			[9, 0], [10, 0], [11, 0],
			[1, 4], [2, 4], [1, 5], [2, 5],
			[9, 4], [10, 4], [11, 4],
			[9, 5], [10, 5], [11, 5],
			[9, 6], [10, 6], [11, 6],
		];
	}

	// Spiral outward from (cx, cy) looking for an NW corner where every
	// `_required_flat_offsets()` position is flat + buildable. Tiles
	// between those positions are NOT checked (they're decorative
	// frontage or sloped track tiles).
	function _find_partial_flat_anchor(cx, cy, max_r) {
		local offsets = this._required_flat_offsets();
		for (local r = 0; r <= max_r; r++) {
			for (local dx = -r; dx <= r; dx++) {
				for (local dy = -r; dy <= r; dy++) {
					local adx = (dx < 0) ? -dx : dx;
					local ady = (dy < 0) ? -dy : dy;
					if (r > 0 && adx != r && ady != r) continue;
					local ox = cx + dx, oy = cy + dy;
					if (ox < 2 || oy < 2) continue;
					local ok = true;
					foreach (off in offsets) {
						if (!this._flat(this._xy(ox + off[0], oy + off[1]))) {
							ok = false;
							break;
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
		if (!this._ResolveBase())    return false;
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

	function _ResolveBase() {
		// Bounding box for the canonical fixture (NW corner at the
		// depot's tile, extending 12 east to the Outpost's east edge
		// and 7 south to the Outpost's south edge):
		//   NW = (base_x - 1, base_y - 4)         (depot tile)
		//   SE = (base_x + 10, base_y + 2)        (Outpost SE corner)
		// → 12 wide × 7 tall flat region needed.

		local W = 12, H = 7;

		// If the caller explicitly pinned an anchor, honour it
		// verbatim — useful for regression locking. Otherwise scan
		// outward from the map centre for the first flat W×H region
		// and derive (base_x, base_y) from its NW corner.
		local bx, by;
		if (this._anchor != -1 && GSMap.IsValidTile(this._anchor)) {
			bx = GSMap.GetTileX(this._anchor);
			by = GSMap.GetTileY(this._anchor);
		} else {
			local cx = GSMap.GetMapSizeX() / 2;
			local cy = GSMap.GetMapSizeY() / 2;

			// Pass 1: strict — require the FULL bounding box flat.
			// Fastest path; works on most seeds.
			local nw = this._find_flat_rect_near(cx - 1, cy - 4, W, H, 40);

			// Pass 2: relaxed — only the 20 tiles actually BUILT need
			// to be flat. The 5 track gap tiles and the unused frontage
			// can be sloped. Verified by sweep (seeds 5, 42) where the
			// strict pass fails but enough mandatory positions land
			// flat in a wider radius.
			if (nw == GSMap.TILE_INVALID) {
				this._say("strict flat scan failed; trying partial scan");
				nw = this._find_partial_flat_anchor(cx - 1, cy - 4, 50);
			}

			if (nw == GSMap.TILE_INVALID) {
				return this._step("base_resolved", false,
					"no anchor with required-flat tiles within radius 50 of centre");
			}
			// base_x / base_y = supplier NW = NW corner + (1, 4).
			bx = GSMap.GetTileX(nw) + 1;
			by = GSMap.GetTileY(nw) + 4;
		}

		this.base_x = bx;
		this.base_y = by;
		this._ComputeGeometry();

		return this._step("base_resolved", true,
			"supplier_NW=(" + bx + "," + by + ")");
	}

	function _ComputeGeometry() {
		local bx = this.base_x, by = this.base_y;
		this.supplier_tile    = this._xy(bx + 0, by + 0);
		this.outpost_tile     = this._xy(bx + 8, by + 0);
		this.station_a        = this._xy(bx + 0, by - 4);
		this.station_b        = this._xy(bx + 8, by - 4);
		this.depot_tile       = this._xy(bx - 1, by - 4);
		this.depot_front      = this._xy(bx + 0, by - 4);
		this.station_a_middle = this._xy(bx + 1, by - 4);
		this.station_b_middle = this._xy(bx + 9, by - 4);
		this.track_middle     = this._xy(bx + 5, by - 4);
		this.signal_tile      = this._xy(bx + 4, by - 4);
		this.signal_front     = this._xy(bx + 3, by - 4);
		this.waypoint_tile    = this._xy(bx + 6, by - 4);
	}

	function _BuildSupplier() {
		// Computed in _ResolveBase / _ComputeGeometry; placement is
		// exact-tile via BuildIndustry. If the flat-region scan picked
		// a region with a sub-tile obstruction (industry placement
		// has tighter rules than IsBuildable in some edge cases), the
		// scenario stops here.
		local ok = GSIndustryType.BuildIndustry(this.supplier_type, this.supplier_tile);
		return this._step("supplier_built", ok,
			"tile=(" + this.base_x + "," + this.base_y + ")");
	}

	function _BuildOutpost() {
		local ok = GSIndustryType.BuildIndustry(this.outpost_type, this.outpost_tile);
		return this._step("outpost_built", ok,
			"tile=(" + (this.base_x + 8) + "," + this.base_y + ")");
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
		local bx = this.base_x;
		local ry = this.base_y - 4;   // rail row y

		local sA_ok = false, sB_ok = false, track_ok = true, dep_ok = false;
		{
			local cm = GSCompanyMode(this.company);
			sA_ok = GSRail.BuildRailStation(this.station_a, NE, 1, 3, GSStation.STATION_NEW);
			sB_ok = GSRail.BuildRailStation(this.station_b, NE, 1, 3, GSStation.STATION_NEW);
			// Track gap: bx+3..bx+7 at rail row y. (Stations occupy
			// bx..bx+2 and bx+8..bx+10.)
			for (local x = bx + 3; x <= bx + 7; x++) {
				if (!GSRail.BuildRailTrack(this._xy(x, ry), NE)) track_ok = false;
			}
			dep_ok = GSRail.BuildRailDepot(this.depot_tile, this.depot_front);
		}

		// Geometry tiles already populated by _ComputeGeometry; clear
		// them on partial failure so the harness sees -1 rather than a
		// half-real coordinate.
		if (!sA_ok)  this.station_a   = -1;
		if (!sB_ok)  this.station_b   = -1;
		if (!dep_ok) { this.depot_tile = -1; this.depot_front = -1; }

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
