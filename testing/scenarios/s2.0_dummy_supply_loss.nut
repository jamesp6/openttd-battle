/*
 * s2.0_dummy_supply_loss.nut — dummy outpost loses supply, flags die.
 * @requires-grf
 *
 * Subclasses MainGS so PlaceBoundaryMarker writes sentinel ids into
 * boundary_signs (no real GRF object placement needed). Then:
 *   1. Dummy outpost claims a square for 2 months (active).
 *   2. Supply cut — dummy radius drops to 0 (no claims).
 *   3. 3 monthly cycles pass with no dummy claim.
 *   4. Assert zero dummy markers remain on map.
 *
 * Locks the 2026-06-06 design call: no sticky on 0 claimants. Tiles
 * revert to neutral, boundary_owners empties, ApplyBoundaryByOwner
 * schedules old markers for fade-out via pending_removal +
 * ApplyBorderDecay.
 */
require("modgs.nut");

function _at(x, y) { return GSMap.GetTileIndex(x, y); }

class TestGS extends MainGS {
	_next_sentinel = 1000;
	function PlaceBoundaryMarker(tile) {
		local id = this._next_sentinel;
		this._next_sentinel = id + 1;
		return id;
	}
	function RemoveBoundaryMarker(tile, marker) { return true; }
}

function _run_month(gs, outposts) {
	local per_tile = gs.BuildPerCompanyClaims(outposts);
	gs.ownership_matrix = gs.ApplyM2Transitions(per_tile, gs.ownership_matrix);
	local boundary_owners = gs.ComputeBoundaryByOwner(gs.ownership_matrix);
	gs.ApplyBoundaryByOwner(boundary_owners);
}

function _count_dummy_markers(gs, DUMMY) {
	local n = 0;
	foreach (t, owner in gs.boundary_signs_owner) {
		if (owner == DUMMY && (t in gs.boundary_signs)) n++;
	}
	return n;
}

function RunTests(t) {
	local gs = TestGS();
	gs.outpost_owner          = {};
	gs.ownership_matrix       = {};
	gs.boundary_signs         = {};
	gs.boundary_signs_owner   = {};
	gs.pending_removal        = {};
	gs.human_company          = 0;
	gs.boundary_use_objects   = false;
	gs.boundary_fence_type    = -1;

	local DUMMY = 99;
	local cx = 120, cy = 120, r = 8;

	gs.outpost_owner[1] <- DUMMY;
	local dummy_active = { id = 1, claim_centre = _at(cx, cy),
	                       centre = _at(cx, cy), radius = r };

	// Two months of full claim — dummy populates ownership_matrix and
	// boundary_signs gets the perimeter markers.
	_run_month(gs, { list = [dummy_active], seen = {} });
	_run_month(gs, { list = [dummy_active], seen = {} });

	local marks_active = _count_dummy_markers(gs, DUMMY);
	t.Case("active_markers_placed");
	t.AssertTrue(marks_active > 0,
		"dummy has markers while active (count=" + marks_active + ")");

	// Supply cut: radius drops to 0. Dummy outpost still in list but
	// contributes no claims.
	local dummy_dead = { id = 1, claim_centre = _at(cx, cy),
	                     centre = _at(cx, cy), radius = 0 };

	for (local m = 0; m < 4; m++) {
		_run_month(gs, { list = [dummy_dead], seen = {} });
		// Weekly decay also fires through the month — simulate enough
		// ticks to drain pending_removal.
		local guard = 0;
		while (gs.pending_removal.len() > 0 && guard < 30) {
			gs.ApplyBorderDecay();
			guard++;
		}
	}

	local marks_after = _count_dummy_markers(gs, DUMMY);
	GSLog.Info("[supply-loss] active_marks=" + marks_active +
	           " marks_after_4mo=" + marks_after +
	           " ownership_matrix=" + gs.ownership_matrix.len() +
	           " boundary_signs=" + gs.boundary_signs.len() +
	           " pending_removal=" + gs.pending_removal.len());

	t.Case("ownership_matrix_cleared");
	t.AssertEq(gs.ownership_matrix.len(), 0,
		"ownership_matrix empty after dummy stops claiming");

	t.Case("dummy_markers_zero");
	t.AssertEq(marks_after, 0,
		"zero dummy markers remain (count=" + marks_after + ")");

	t.Case("boundary_signs_empty");
	t.AssertEq(gs.boundary_signs.len(), 0,
		"boundary_signs fully drained (count=" + gs.boundary_signs.len() + ")");
}
