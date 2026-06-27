/*
 * s2.4_marker_reconcile.nut — Stage 2.4 Part C1 (reconcile after build).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.4_tasks.md Part C1, backlog #59 + #148.
 *
 * No build-intent event exists (§S2-9), so a marker on a tile the
 * player later builds infra on cannot be cleared reactively. The GS
 * reconciles after the fact on the monthly territory pass:
 * ReconcileMarkersOverInfra() drops the marker (and its tracking) from
 * any tracked LAND tile that now carries player infrastructure.
 *
 * Forces sign mode so the placed marker is a real GSSign whose removal
 * is directly observable; the reconcile logic itself is mode-agnostic.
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

	// Force legacy sign mode so the marker is an observable GSSign.
	gs.boundary_use_objects = false;
	gs.human_company        = A;

	local land = SweepFindFlatRect(b.base_x, b.base_y + 13, 1, 1, 30);
	t.Case("land_tile_found");
	t.AssertTrue(land != GSMap.TILE_INVALID, "flat land tile for marker");
	if (land == GSMap.TILE_INVALID) return;

	// Place + track a marker, mimicking a frontier marker laid by
	// ApplyBoundaryByOwner in a prior month.
	local m;
	{
		local cm = GSCompanyMode(A);
		m = gs.PlaceBoundaryMarker(land);
	}
	t.Case("marker_placed_and_tracked");
	t.AssertTrue(m > 0 && GSSign.IsValidSign(m), "sign marker placed (handle=" + m + ")");
	if (m <= 0) return;
	gs.boundary_signs[land]       <- m;
	gs.boundary_signs_owner[land] <- A;

	// Player builds rail on the tracked tile — infra now present.
	local built;
	{
		local cm = GSCompanyMode(A);
		_working_railtype();
		built = GSRail.BuildRailTrack(land, GSRail.RAILTRACK_NE_SW);
	}
	t.Case("infra_appears_on_marker_tile");
	t.AssertTrue(built && gs.HasPlayerInfra(land),
		"rail present on the marker tile (built=" + built + ")");

	// Monthly reconcile pass.
	gs.ReconcileMarkersOverInfra();

	t.Case("tracking_dropped");
	t.AssertTrue(!(land in gs.boundary_signs),
		"marker tile removed from boundary_signs after reconcile");

	t.Case("sign_removed");
	t.AssertTrue(!GSSign.IsValidSign(m),
		"the floating sign was removed from over the new infra");
}
