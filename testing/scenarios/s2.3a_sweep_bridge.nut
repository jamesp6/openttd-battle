/*
 * s2.3a_sweep_bridge.nut — Stage 2.3a Phase 2 (rail bridge).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3a_tasks.md Phase 2.
 *
 * Builds a 3-tile rail bridge in a flat region south of the canonical
 * fixture (same topology setup the 2.1 phase2b2 probe used). Flips
 * both bridge head tiles to B-territory in ownership_matrix, runs
 * sweep, asserts the whole bridge clears and the per-class stats
 * record at least one bridge clear.
 *
 * Whole-bridge clearing falls out of vanilla DemolishTile behaviour:
 * demolishing either head removes the entire span. The defensive
 * owner re-check in the outer loop squashes the still-enumerated
 * second head on the same pass.
 */
require("modgs.nut");
require("builder.nut");
require("sweep_fixture.nut");

function _slope_all() {
	return GSTile.SLOPE_N | GSTile.SLOPE_S | GSTile.SLOPE_W | GSTile.SLOPE_E;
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
	local fx = SweepFixtureSetup(t, true);
	if (fx == null) return;

	local gs = fx.gs;
	local A  = fx.A;
	local B  = fx.B;
	local b  = fx.b;

	// Place the bridge SOUTH of the canonical fixture so it doesn't
	// clash with the rail row (the fixture occupies rows by-4..by+2).
	local nw = _find_flat_rect(b.base_x, b.base_y + 5, 6, 1, 30);
	t.Case("bridge_region_found");
	t.AssertTrue(nw != GSMap.TILE_INVALID,
		"flat 6x1 region for the bridge near (" + b.base_x +
		"," + (b.base_y + 5) + ")");
	if (nw == GSMap.TILE_INVALID) return;

	local bx = GSMap.GetTileX(nw);
	local by = GSMap.GetTileY(nw);
	local head_a = GSMap.GetTileIndex(bx + 0, by);
	local head_b = GSMap.GetTileIndex(bx + 3, by);
	local mid1   = GSMap.GetTileIndex(bx + 1, by);
	local mid2   = GSMap.GetTileIndex(bx + 2, by);

	// Lower mid tiles to create a depression for the bridge.
	{
		local cm = GSCompanyMode(A);
		GSTile.LowerTile(mid1, _slope_all());
		GSTile.LowerTile(mid2, _slope_all());
	}

	local bridge_type = -1;
	foreach (bt, _ in GSBridgeList_Length(3)) {
		bridge_type = bt; break;
	}
	t.Case("bridge_type_resolved");
	t.AssertTrue(bridge_type != -1, "found a VT_RAIL bridge type for 3-tile span");
	if (bridge_type == -1) return;

	local built;
	{
		local cm = GSCompanyMode(A);
		GSRail.SetCurrentRailType(b.railtype);
		built = GSBridge.BuildBridge(GSVehicle.VT_RAIL, bridge_type,
		                             head_a, head_b);
	}
	t.Case("bridge_built");
	t.AssertTrue(built,
		"bridge built from " + head_a + " to " + head_b + ": err=" +
		GSError.GetLastError() + " (" + GSError.GetLastErrorString() + ")");
	if (!built) return;

	t.Case("pre_sweep_heads_are_bridge");
	t.AssertTrue(GSBridge.IsBridgeTile(head_a) && GSBridge.IsBridgeTile(head_b),
		"both bridge heads recognised as bridge tiles pre-sweep");

	// Mark both heads as foreign.
	gs.ownership_matrix[head_a] <- B;
	gs.ownership_matrix[head_b] <- B;

	local bal_before = GSCompany.GetBankBalance(A);

	gs.ProcessForeignInfraSweep();

	t.Case("bridge_heads_cleared");
	t.AssertTrue(!GSBridge.IsBridgeTile(head_a) &&
	             !GSBridge.IsBridgeTile(head_b),
		"both bridge heads cleared after sweep (head_a=" +
		GSBridge.IsBridgeTile(head_a) + ", head_b=" +
		GSBridge.IsBridgeTile(head_b) + ")");

	t.Case("refund_credited_to_A");
	local bal_after = GSCompany.GetBankBalance(A);
	t.AssertTrue(bal_after > bal_before,
		"A balance after > before (" + bal_before + " -> " + bal_after + ")");

	t.Case("stats_bridge_clears_at_least_one");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].bridge >= 1,
		"at least one bridge-class tile processed (s.bridge=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].bridge : "missing") +
		")");
}
