/*
 * s2.0_boundary_capture_removal.nut — flag fade on captured tiles.
 * @requires-grf
 *
 * User reported: "Flags in captured territory are not getting
 * deleted." When tile flips from owner X to owner Y (M2 transition)
 * AND tile becomes interior to Y's territory (no longer on Y's
 * boundary), the old X-coloured flag should fade out within
 * Config.border_sign_decay_weeks_max weeks via the pending_removal
 * TTL + ApplyBorderDecay sweep.
 *
 * Locks:
 *   1. Tile no longer on union boundary => scheduled into
 *      pending_removal by ApplyBoundaryByOwner's removal sweep.
 *   2. ApplyBorderDecay walks pending_removal under the recorded
 *      OWNER'S CompanyMode (not human_company default).
 *   3. Eventually boundary_signs[t] + boundary_signs_owner[t] are
 *      cleared.
 */
require("modgs.nut");

function _at(x, y) { return GSMap.GetTileIndex(x, y); }

function RunTests(t) {
	local gs = MainGS();
	gs.boundary_signs        = {};
	gs.boundary_signs_owner  = {};
	gs.pending_removal       = {};
	gs.ownership_matrix      = {};
	gs.human_company         = 0;
	gs.boundary_use_objects  = false;   // sign-mode keeps test GRF-free
	gs.boundary_fence_type   = -1;

	// --- Sub-test 1: scheduling on captured tile -----------------------
	// Pre-state: tile T marked as owned by company A (boundary in
	// month N-1).
	local T = _at(80, 80);
	gs.boundary_signs[T]       <- 1;     // sentinel sign id
	gs.boundary_signs_owner[T] <- 0;     // company 0 owned it

	// Month N: A's neighbour B captures T. T is interior to B (all 4
	// cardinal neighbours of T owned by B), so it is NOT on B's
	// boundary. tile_to_owner passed to ApplyBoundaryByOwner is empty
	// for T.
	local boundary_owners = {};   // no tile is on a boundary right now

	gs.ApplyBoundaryByOwner(boundary_owners);

	t.Case("scheduled_or_removed");
	t.AssertTrue((T in gs.pending_removal) || !(T in gs.boundary_signs),
		"T scheduled for fade OR removed immediately (ttl=0 path)");

	// --- Sub-test 2: ApplyBorderDecay drains pending_removal -----------
	// If TTL > 0, simulate weekly decay until expiry.
	local max_iter = Config.border_sign_decay_weeks_max + 2;
	for (local i = 0; i < max_iter; i++) {
		if (!(T in gs.pending_removal) && !(T in gs.boundary_signs)) break;
		gs.ApplyBorderDecay();
	}
	t.Case("fade_out_completed");
	t.AssertTrue(!(T in gs.boundary_signs),
		"T removed from boundary_signs after " + max_iter + " decay ticks");

	t.Case("owner_cleared");
	t.AssertTrue(!(T in gs.boundary_signs_owner),
		"T removed from boundary_signs_owner");

	t.Case("pending_drained");
	t.AssertTrue(!(T in gs.pending_removal),
		"T no longer in pending_removal");

	// --- Sub-test 3: ApplyBorderDecay uses per-tile owner, not human ---
	// Stash a tile owned by company id 7 (non-human) into
	// boundary_signs + pending_removal with TTL=1. Run decay. Verify
	// removal happens (i.e., GSCompanyMode(7) used, not
	// GSCompanyMode(human_company)).
	local T2 = _at(81, 80);
	gs.boundary_signs[T2]       <- 2;
	gs.boundary_signs_owner[T2] <- 7;
	gs.pending_removal[T2]      <- 1;   // expires this tick

	gs.ApplyBorderDecay();
	t.Case("non_human_owner_removed");
	t.AssertTrue(!(T2 in gs.boundary_signs),
		"T2 owned by company 7 removed under correct CompanyMode " +
		"(human_company hardcoded path would have left it)");

	// --- Sub-test 4: tile that flips owner mid-boundary re-stamps ------
	// If tile WAS owner 0's boundary marker, then owner 1 takes it
	// (still on boundary because it abuts neutral), ApplyBoundaryByOwner
	// should swap the marker to owner 1's colour. Verify via
	// boundary_signs_owner[t] update.
	local T3 = _at(82, 80);
	gs.boundary_signs[T3]       <- 3;
	gs.boundary_signs_owner[T3] <- 0;
	local newmap = { [T3] = 1 };
	gs.ApplyBoundaryByOwner(newmap);
	t.Case("re_stamp_owner_update");
	t.AssertEq(gs.boundary_signs_owner[T3], 1,
		"after flip ApplyBoundaryByOwner records new owner 1");
}
