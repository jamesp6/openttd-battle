/*
 * s1.0.nut — Stage 1.0 territory geometry invariants.
 * Source: design/stage1_tasks.md (Phase 3 — Territory system).
 *
 * Tests real mod functions with synthetic inputs — no companies or
 * Outposts needed, runs in a fresh empty world:
 *   - MainGS::ComputeBoundaryTiles  (perimeter extraction)
 *   - MainGS::BuildPerCompanyClaims (per-Outpost square claim,
 *     per-tile owner aggregation — the master matrix builder)
 *
 * Pre-2026-06-13 this test also exercised BuildClaimMatrix, the
 * single-bool union of stocked-Outpost claims. That function was
 * deleted along with the parallel `claim_matrix` field — the M2
 * ownership_matrix is now the SINGLE master record (concept §S2-2 +
 * backlog #100). The geometry assertions migrated to
 * BuildPerCompanyClaims below.
 *
 * Map is 256x256 (cfg map_x=8 => 2^8). Keep centres away from edges
 * so void-border clipping (x<1 / x>=map-1) does not skew tile counts.
 */
require("modgs.nut");

// Build a filled Chebyshev square of radius r as a claim set {tile:true}.
function _square_claim(cx, cy, r) {
	local c = {};
	for (local dx = -r; dx <= r; dx++)
		for (local dy = -r; dy <= r; dy++)
			c[GSMap.GetTileIndex(cx + dx, cy + dy)] <- true;
	return c;
}

// Count entries in a table.
function _count(tbl) { local n = 0; foreach (k, v in tbl) n++; return n; }

// Wrap a list of {centre,radius,id} into the shape BuildPerCompanyClaims
// expects. Provides synthetic `id` so OutpostOwner can lookup against
// the gs.outpost_owner dict (assign owner=0 to each by default).
function _outposts(arr) {
	local list = [];
	local next_id = 1000;
	foreach (o in arr) {
		list.append({
			id     = next_id,
			centre = o.centre,
			radius = o.radius,
		});
		next_id++;
	}
	return { list = list, seen = {} };
}

function RunTests(t) {
	local gs = MainGS();
	// Seed minimal state BuildPerCompanyClaims + OutpostOwner read.
	gs.outpost_owner    = {};
	gs.ownership_matrix = {};
	gs.human_company    = 0;
	// Tag every synthetic outpost as owned by company 0 so the
	// returned per-tile dict carries a single-owner list.
	foreach (oid in [1000, 1001]) gs.outpost_owner[oid] <- 0;

	// --- ComputeBoundaryTiles: ring of a radius-3 square -------------
	local r = 3, cx = 128, cy = 128;
	local boundary = gs.ComputeBoundaryTiles(_square_claim(cx, cy, r));

	t.Case("boundary_ring_size");
	t.AssertEq(_count(boundary), 8 * r, "Chebyshev ring r=3 tile count");

	t.Case("boundary_excludes_centre");
	t.AssertTrue(!(GSMap.GetTileIndex(cx, cy) in boundary),
		"interior centre not on boundary");

	t.Case("boundary_includes_edge");
	t.AssertTrue((GSMap.GetTileIndex(cx + r, cy) in boundary),
		"tile at +r east is on boundary");

	t.Case("boundary_excludes_inner_ring");
	t.AssertTrue(!(GSMap.GetTileIndex(cx + (r - 1), cy) in boundary),
		"tile one inside ring not on boundary");

	// --- BuildPerCompanyClaims: single Outpost square ----------------
	// BuildPerCompanyClaims returns {tile -> [owner_id, ...]}. For a
	// single Outpost the list has exactly one entry per tile.
	local single = gs.BuildPerCompanyClaims(_outposts([
		{ centre = GSMap.GetTileIndex(128, 128), radius = 3 }]));
	t.Case("claim_single_square_area");
	t.AssertEq(_count(single), (2 * 3 + 1) * (2 * 3 + 1),
		"radius-3 square = 49 tiles");

	// --- BuildPerCompanyClaims: radius 0 contributes nothing ---------
	local zero = gs.BuildPerCompanyClaims(_outposts([
		{ centre = GSMap.GetTileIndex(128, 128), radius = 0 }]));
	t.Case("claim_radius_zero_empty");
	t.AssertEq(_count(zero), 0, "radius-0 Outpost claims no tiles");

	// --- BuildPerCompanyClaims: disjoint Outposts sum, no dedup ------
	local disjoint = gs.BuildPerCompanyClaims(_outposts([
		{ centre = GSMap.GetTileIndex(64, 64),   radius = 2 },
		{ centre = GSMap.GetTileIndex(192, 192), radius = 2 }]));
	t.Case("claim_disjoint_sum");
	t.AssertEq(_count(disjoint), 2 * (2 * 2 + 1) * (2 * 2 + 1),
		"two far radius-2 squares = 50 tiles");

	// --- BuildPerCompanyClaims: overlapping Outposts dedup -----------
	// Tiles in the overlap appear in the dict ONCE; their owner list
	// still has the single owner (same company). With same owner, the
	// per-tile owner list dedups within the function.
	local overlap = gs.BuildPerCompanyClaims(_outposts([
		{ centre = GSMap.GetTileIndex(128, 128), radius = 2 },
		{ centre = GSMap.GetTileIndex(129, 128), radius = 2 }]));
	t.Case("claim_overlap_dedup");
	t.AssertTrue(_count(overlap) < 2 * (2 * 2 + 1) * (2 * 2 + 1),
		"overlapping squares dedup below naive sum");
}
