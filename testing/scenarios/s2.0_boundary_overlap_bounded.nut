/*
 * s2.0_boundary_overlap_bounded.nut — sparse markers in overlap.
 * @requires-grf
 *
 * Subclasses MainGS so PlaceBoundaryMarker injects sentinel marker
 * ids into boundary_signs without needing real GSCompanyMode + GRF
 * object placement. RemoveBoundaryMarker is also mocked: just clears
 * state. This lets the test observe real marker state across three
 * monthly cycles when the overlap area transitions from "neutral"
 * to "dummy owns" to "dummy keeps (sticky) + human claims around".
 *
 * Asserts:
 *   - markers_in_overlap <= overlap bbox perimeter
 *   - interior of overlap (4 cardinal neighbours all in overlap)
 *     carries ZERO markers
 *   - total markers > 0 (test is not vacuous)
 */
require("modgs.nut");

function _at(x, y) { return GSMap.GetTileIndex(x, y); }

function _square(cx, cy, r) {
	local s = {};
	for (local dx = -r; dx <= r; dx++)
		for (local dy = -r; dy <= r; dy++)
			s[_at(cx + dx, cy + dy)] <- true;
	return s;
}

function _intersect(a, b) {
	local out = {};
	foreach (t, _ in a) if (t in b) out[t] <- true;
	return out;
}

class TestGS extends MainGS {
	_next_sentinel = 1000;

	function PlaceBoundaryMarker(tile) {
		local id = this._next_sentinel;
		this._next_sentinel = id + 1;
		return id;
	}
	function RemoveBoundaryMarker(tile, marker) {
		return true;   // pretend the demolish succeeded
	}
}

function _run_month(gs, outposts) {
	local per_tile = gs.BuildPerCompanyClaims(outposts);
	gs.ownership_matrix = gs.ApplyM2Transitions(per_tile, gs.ownership_matrix);
	local boundary_owners = gs.ComputeBoundaryByOwner(gs.ownership_matrix);
	gs.ApplyBoundaryByOwner(boundary_owners);
}

function RunTests(t) {
	local gs = TestGS();
	gs.outpost_owner            = {};
	gs.ownership_matrix         = {};
	gs.boundary_signs           = {};
	gs.boundary_signs_owner     = {};
	gs.pending_removal          = {};
	gs.human_company            = 0;
	gs.boundary_use_objects     = false;
	gs.boundary_fence_type      = -1;

	local DUMMY = 99;
	local HUMAN = 0;
	local cxA = 120, cyA = 120, rA = 10;
	local cxB = 130, cyB = 120, rB = 10;

	gs.outpost_owner[1] <- DUMMY;
	gs.outpost_owner[2] <- HUMAN;

	local dummy_op = { id = 1, claim_centre = _at(cxA, cyA),
	                   centre = _at(cxA, cyA), radius = rA };
	local human_op = { id = 2, claim_centre = _at(cxB, cyB),
	                   centre = _at(cxB, cyB), radius = rB };

	// Month 0: dummy only.
	_run_month(gs, { list = [dummy_op], seen = {} });

	// Month 1: human joins (dummy keeps overlap via sticky).
	_run_month(gs, { list = [dummy_op, human_op], seen = {} });

	// Month 2: settle (both stable).
	_run_month(gs, { list = [dummy_op, human_op], seen = {} });

	// --- Overlap analysis. ---
	local sqA = _square(cxA, cyA, rA);
	local sqB = _square(cxB, cyB, rB);
	local overlap = _intersect(sqA, sqB);

	local lo_x = (cxA - rA > cxB - rB) ? cxA - rA : cxB - rB;
	local hi_x = (cxA + rA < cxB + rB) ? cxA + rA : cxB + rB;
	local lo_y = (cyA - rA > cyB - rB) ? cyA - rA : cyB - rB;
	local hi_y = (cyA + rA < cyB + rB) ? cyA + rA : cyB + rB;
	local w = hi_x - lo_x + 1;
	local h = hi_y - lo_y + 1;
	local perimeter = 2 * (w + h) - 4;

	local marks_in_overlap = 0;
	foreach (tile, _ in gs.boundary_signs) {
		if (tile in overlap) marks_in_overlap++;
	}

	local interior_marks = 0;
	local bad_tiles = [];
	foreach (tile, _ in gs.boundary_signs) {
		if (!(tile in overlap)) continue;
		local x = GSMap.GetTileX(tile);
		local y = GSMap.GetTileY(tile);
		local interior = (_at(x-1, y) in overlap) &&
		                 (_at(x+1, y) in overlap) &&
		                 (_at(x, y-1) in overlap) &&
		                 (_at(x, y+1) in overlap);
		if (interior) {
			interior_marks++;
			if (bad_tiles.len() < 6) bad_tiles.append("(" + x + "," + y + ")");
		}
	}

	GSLog.Info("[ovl] overlap=" + overlap.len() +
	           " bbox=" + w + "x" + h +
	           " perimeter=" + perimeter +
	           " markers_in_overlap=" + marks_in_overlap +
	           " interior=" + interior_marks +
	           " total_markers=" + gs.boundary_signs.len());

	t.Case("test_not_vacuous");
	t.AssertTrue(gs.boundary_signs.len() > 0,
		"boundary_signs has markers (count=" + gs.boundary_signs.len() + ")");

	t.Case("overlap_markers_bounded");
	t.AssertTrue(marks_in_overlap <= perimeter,
		"marks_in_overlap (" + marks_in_overlap +
		") <= overlap bbox perimeter (" + perimeter + ")");

	t.Case("overlap_interior_clean");
	t.AssertEq(interior_marks, 0,
		"no markers in true interior of overlap (got=" + interior_marks +
		" bad=" + (bad_tiles.len() > 0 ? bad_tiles[0] : "n/a") + ")");
}
