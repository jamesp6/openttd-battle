/*
 * s2.4_marker_no_block.nut — Stage 2.4 Part C1 (build-through markers).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.4_tasks.md Part C1, backlog #59 + #148.
 *
 * A perimeter marker must NEVER block player construction. In object
 * mode the border_flag carries OBJ_FLAG_ANYTHING_REMOVE (engine
 * Autoremove), so laying rail on a marker tile auto-clears the flag
 * without a manual bulldoze; in legacy sign mode the sign floats above
 * infra and never blocks at all. Either way the rail build must succeed
 * on a tile that already carries a marker.
 *
 * The GS resolves the border_flag object if it can (object mode, the
 * build-over path under test); otherwise it falls back to sign mode and
 * the same assertion holds trivially.
 */
require("modgs.nut");
require("builder.nut");
require("sweep_fixture.nut");

function _working_railtype() {
	for (local cand = 0; cand < 64; cand++) {
		GSRail.SetCurrentRailType(cand);
		if (GSRail.GetCurrentRailType() == cand) return cand;
	}
	return 0xFF;
}

function RunTests(t) {
	local env = SweepBareGS(t);
	if (env == null) return;
	local gs = env.gs;
	local A  = env.A;

	local b = SpikeBuilder(A, t, false);
	if (!b.BuildAll()) return;

	// Resolve the border_flag object so the GS uses object mode (the
	// build-over autoremove path) when available; else legacy sign mode.
	gs.boundary_fence_type  = gs.FindBoundaryFenceType();
	gs.boundary_use_objects = (gs.boundary_fence_type != -1);
	gs.human_company        = A;
	GSLog.Info("[s2.4 C1] boundary_use_objects=" + gs.boundary_use_objects +
		" fence_type=" + gs.boundary_fence_type);

	// A flat land tile clear of the fixture.
	local land = SweepFindFlatRect(b.base_x, b.base_y + 13, 1, 1, 30);
	t.Case("land_tile_found");
	t.AssertTrue(land != GSMap.TILE_INVALID, "flat land tile for marker");
	if (land == GSMap.TILE_INVALID) return;

	// Place a perimeter marker on it under A's CompanyMode.
	local m;
	{
		local cm = GSCompanyMode(A);
		m = gs.PlaceBoundaryMarker(land);
	}
	t.Case("marker_placed");
	t.AssertTrue(m > 0, "marker placed on land tile (handle=" + m + ")");
	if (m <= 0) return;

	// The player now builds rail straight across the marker tile.
	local built;
	{
		local cm = GSCompanyMode(A);
		_working_railtype();
		built = GSRail.BuildRailTrack(land, GSRail.RAILTRACK_NE_SW);
	}
	t.Case("rail_build_succeeds_over_marker");
	t.AssertTrue(built && GSRail.IsRailTile(land),
		"rail built on marker tile (marker non-blocking): built=" + built +
		" err=" + GSError.GetLastErrorString());
}
