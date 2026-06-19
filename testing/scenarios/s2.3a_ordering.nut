/*
 * s2.3a_ordering.nut — Stage 2.3a Phase 3.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3a_tasks.md Phase 3.
 *
 * Asserts ascending engine company id sweep order. The fixture has A
 * owning the rail row (marked B-territory). We additionally build a
 * single rail tile under B in a flat region away from the rail row,
 * mark that tile as A-territory, and verify ProcessForeignInfraSweep
 * processes A's slot strictly before B's slot in last_sweep_order.
 *
 * Ascending-id determinism is structural (the outer loop iterates
 * GSCompany.COMPANY_FIRST..COMPANY_LAST), but the assertion locks
 * the order so a future refactor that switches to keyed iteration
 * (which would lose determinism) gets caught.
 */
require("modgs.nut");
require("builder.nut");
require("sweep_fixture.nut");

function _flat(tile) {
	return GSMap.IsValidTile(tile) && GSTile.IsBuildable(tile) &&
	       GSTile.GetSlope(tile) == GSTile.SLOPE_FLAT;
}

function _find_flat(cx, cy, max_r) {
	for (local r = 0; r <= max_r; r++) {
		for (local dx = -r; dx <= r; dx++) {
			for (local dy = -r; dy <= r; dy++) {
				local adx = (dx < 0) ? -dx : dx;
				local ady = (dy < 0) ? -dy : dy;
				if (r > 0 && adx != r && ady != r) continue;
				local ox = cx + dx, oy = cy + dy;
				if (ox < 2 || oy < 2) continue;
				local t = GSMap.GetTileIndex(ox, oy);
				if (_flat(t)) return t;
			}
		}
	}
	return GSMap.TILE_INVALID;
}

function RunTests(t) {
	local fx = SweepFixtureSetup(t, false);
	if (fx == null) return;

	local gs = fx.gs;
	local A  = fx.A;
	local B  = fx.B;
	local b  = fx.b;

	// Build one B-owned rail tile far from the fixture so we don't
	// disturb the painted rail row.
	local tile_b = _find_flat(b.base_x + 20, b.base_y + 10, 25);
	t.Case("b_tile_region_found");
	t.AssertTrue(tile_b != GSMap.TILE_INVALID,
		"flat tile available to seat B's rail");
	if (tile_b == GSMap.TILE_INVALID) return;

	local b_built;
	{
		local cm = GSCompanyMode(B);
		GSRail.SetCurrentRailType(b.railtype);
		b_built = GSRail.BuildRailTrack(tile_b, GSRail.RAILTRACK_NE_SW);
	}
	t.Case("b_rail_built");
	t.AssertTrue(b_built, "B's rail tile built ok at " + tile_b);
	if (!b_built) return;

	// Mark B's rail tile as A-territory.
	gs.ownership_matrix[tile_b] <- A;

	gs.ProcessForeignInfraSweep();

	t.Case("both_companies_in_order_array");
	t.AssertTrue(A in gs.last_sweep_stats && B in gs.last_sweep_stats,
		"both A and B have last_sweep_stats entries");
	t.AssertTrue(gs.last_sweep_order.len() >= 2,
		"last_sweep_order recorded >= 2 entries (got " +
		gs.last_sweep_order.len() + ")");

	t.Case("ascending_id_order");
	// A is companies[0] in SweepWaitCompanies → lower engine id than B.
	local idx_A = -1, idx_B = -1;
	for (local i = 0; i < gs.last_sweep_order.len(); i++) {
		if (gs.last_sweep_order[i] == A) idx_A = i;
		if (gs.last_sweep_order[i] == B) idx_B = i;
	}
	t.AssertTrue(idx_A != -1 && idx_B != -1,
		"both A (idx=" + idx_A + ") and B (idx=" + idx_B +
		") found in last_sweep_order");
	t.AssertTrue(idx_A < idx_B,
		"A processed BEFORE B in last_sweep_order " +
		"(idx_A=" + idx_A + " < idx_B=" + idx_B + ")");

	t.Case("both_sweeps_did_work");
	t.AssertTrue(gs.last_sweep_stats[A].cleared >= 1,
		"A cleared at least one tile (" + gs.last_sweep_stats[A].cleared + ")");
	t.AssertTrue(gs.last_sweep_stats[B].cleared >= 1,
		"B cleared at least one tile (" + gs.last_sweep_stats[B].cleared + ")");
}
