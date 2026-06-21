/*
 * s2.3b_cleanup.nut — Stage 2.3b post-eviction cleanup helpers.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: playtest 2026-06-21 — "end the process by selling the depots
 * and the infrastructure that was blocked by the train."
 *
 * After a train is evicted, _SweepTrappedTrains' cleanup phase removes:
 *   - the temporary eviction depot + extension rail the sweep built
 *     (via _SweepRemoveBuilt — no refund, the build was already
 *     refunded), and
 *   - the original blocked infrastructure now that it is empty (via
 *     _SweepCleanupBlocked — demolish + refund, the 2.3a model).
 *
 * The end-to-end eviction + blocked-tile clearance is covered by
 * s2.3b_multi_train (blocked_tiles_cleared). This scenario unit-tests
 * the two cleanup helpers directly so both paths are verified
 * deterministically, including the owner guard.
 */
require("modgs.nut");
require("builder.nut");
require("sweep_fixture.nut");

function _flat_rect(cx, cy, w, h, maxr) {
	for (local r = 0; r <= maxr; r++)
		for (local dx = -r; dx <= r; dx++)
			for (local dy = -r; dy <= r; dy++) {
				if (r > 0 && dx > -r && dx < r && dy > -r && dy < r) continue;
				local ox = cx + dx, oy = cy + dy;
				if (ox < 3 || oy < 3) continue;
				local ok = true;
				for (local px = 0; px < w && ok; px++)
					for (local py = 0; py < h && ok; py++) {
						local tl = GSMap.GetTileIndex(ox + px, oy + py);
						if (!GSMap.IsValidTile(tl) || !GSTile.IsBuildable(tl) ||
						    GSTile.GetSlope(tl) != GSTile.SLOPE_FLAT) ok = false;
					}
				if (ok) return GSMap.GetTileIndex(ox, oy);
			}
	return -1;
}

function RunTests(t) {
	local fx = SweepFixtureSetup(t, false);
	if (fx == null) return;
	local gs = fx.gs;
	local A  = fx.A;
	local B  = fx.B;
	local railtype = GSRail.GetRailType(fx.b.track_middle);
	local NE_SW = GSRail.RAILTRACK_NE_SW;
	// Full-enough stats shape for _SweepDemolish (cleared/refused/
	// refunded_total/trapped_tiles).
	local synth = {
		cleared = 0, refused = 0, refunded_total = 0, trapped_tiles = [],
	};

	local nw = _flat_rect(fx.b.base_x, fx.b.base_y - 20, 9, 1, 30);
	t.Case("strip_found");
	t.AssertTrue(nw != -1, "found scratch strip");
	if (nw == -1) return;
	local bx = GSMap.GetTileX(nw), by = GSMap.GetTileY(nw);
	local t0 = GSMap.GetTileIndex(bx + 0, by);
	local t1 = GSMap.GetTileIndex(bx + 1, by);
	local t3 = GSMap.GetTileIndex(bx + 3, by);
	local t5 = GSMap.GetTileIndex(bx + 5, by);
	local t7 = GSMap.GetTileIndex(bx + 7, by);

	// --- _SweepRemoveBuilt removes a built depot (no refund) ---------
	{
		local cm = GSCompanyMode(A);
		GSRail.SetCurrentRailType(railtype);
		GSRail.BuildRailTrack(t1, NE_SW);               // depot front
		GSRail.BuildRailDepot(t0, t1);                  // eviction depot
	}
	t.Case("depot_pre_exists");
	t.AssertTrue(GSRail.IsRailDepotTile(t0), "test depot built");

	gs._SweepRemoveBuilt(t0, A);
	t.Case("removebuilt_clears_depot");
	t.AssertTrue(!GSRail.IsRailDepotTile(t0),
		"_SweepRemoveBuilt demolished the built depot");

	// --- _SweepRemoveBuilt removes built extension rail -------------
	{
		local cm = GSCompanyMode(A);
		GSRail.SetCurrentRailType(railtype);
		GSRail.BuildRailTrack(t3, NE_SW);
	}
	t.Case("ext_rail_pre_exists");
	t.AssertTrue(GSRail.IsRailTile(t3), "test extension rail built");
	gs._SweepRemoveBuilt(t3, A);
	t.Case("removebuilt_clears_rail");
	t.AssertTrue(!GSRail.IsRailTile(t3),
		"_SweepRemoveBuilt demolished the built rail");

	// --- _SweepCleanupBlocked demolishes original infra + refunds ---
	{
		local cm = GSCompanyMode(A);
		GSRail.SetCurrentRailType(railtype);
		GSRail.BuildRailTrack(t5, NE_SW);
	}
	t.Case("blocked_infra_pre_exists");
	t.AssertTrue(GSRail.IsRailTile(t5) && GSTile.GetOwner(t5) == A,
		"A-owned blocked rail built");
	local before = synth.refunded_total;
	gs._SweepCleanupBlocked(t5, A, synth);
	t.Case("cleanupblocked_clears_infra");
	t.AssertTrue(!GSRail.IsRailTile(t5),
		"_SweepCleanupBlocked demolished the blocked infra (refund delta=" +
		(synth.refunded_total - before) + ", may be 0 for cheap rail)");

	// --- owner guard: _SweepCleanupBlocked must NOT touch B's tile ---
	GSCompany.ChangeBankBalance(B, 100000000, GSCompany.EXPENSES_OTHER,
		GSMap.TILE_INVALID);
	{
		local cm = GSCompanyMode(B);
		GSRail.SetCurrentRailType(railtype);
		GSRail.BuildRailTrack(t7, NE_SW);
	}
	t.Case("foreign_infra_pre_exists");
	t.AssertTrue(GSRail.IsRailTile(t7) && GSTile.GetOwner(t7) == B,
		"B-owned rail built");
	// Call cleanup with owner=A — must skip B's tile.
	gs._SweepCleanupBlocked(t7, A, synth);
	t.Case("owner_guard_protects_foreign");
	t.AssertTrue(GSRail.IsRailTile(t7),
		"_SweepCleanupBlocked left B's tile intact (owner guard)");

	// Same guard for _SweepRemoveBuilt.
	gs._SweepRemoveBuilt(t7, A);
	t.Case("removebuilt_owner_guard");
	t.AssertTrue(GSRail.IsRailTile(t7),
		"_SweepRemoveBuilt left B's tile intact (owner guard)");
}
