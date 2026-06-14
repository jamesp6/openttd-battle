/*
 * s1.7_radius_centred.nut — Stage 1.7 #67 territory radius centring.
 * @requires-grf      (mod loaded so Outpost industry type resolves)
 * @requires-company  (one company so GatherOutposts has a human owner)
 *
 * Concept §11 + backlog #67: the territory claim square is centred on
 * the Outpost's visible watch tower, not the NW anchor that
 * GSIndustry.GetLocation returns. The Stage 1.7 fix computes
 *     claim_centre = anchor + (floor(w/2), floor(h/2))
 * from Config.outpost_footprint_w / outpost_footprint_h (both 3 for the
 * Stage 1 Medium Outpost → offset (1,1) = the tower tile).
 *
 * This scenario exercises the offset on BOTH the synthetic
 * BuildPerCompanyClaims path (so the offset semantics are pinned by a
 * unit-style assertion that doesn't depend on industry placement) AND
 * the real GatherOutposts path against a placed Outpost (so the field
 * is actually computed when an Outpost exists).
 *
 * Plus a tiny regression assertion that BuildPerCompanyClaims's
 * fallback still resolves `centre` for synthetic dicts that pre-date
 * the claim_centre field (s1.0 calls this with only `centre`).
 *
 * Pre-2026-06-13 these tests called BuildClaimMatrix, the single-bool
 * matrix that was deleted along with the parallel `claim_matrix`
 * field. The geometry behaviour transferred unchanged to the master
 * BuildPerCompanyClaims (concept §S2-2 + backlog #100).
 */
require("modgs.nut");

function RunTests(t) {
	local gs = MainGS();
	// BuildPerCompanyClaims calls OutpostOwner(id), which falls back
	// to ownership_matrix lookup then human_company. Seed the fallback
	// so synthetic outposts resolve to a real owner id.
	gs.outpost_owner    = {};
	gs.ownership_matrix = {};
	gs.human_company    = 0;

	// --- 1. Config knobs are present and sane. ------------------------
	t.Case("footprint_config_present");
	t.AssertTrue("outpost_footprint_w" in Config && "outpost_footprint_h" in Config,
		"outpost_footprint_w/h in Config");
	t.Case("footprint_3x3");
	t.AssertTrue(Config.outpost_footprint_w == 3 && Config.outpost_footprint_h == 3,
		"footprint = 3×3 at Stage 1 (w=" + Config.outpost_footprint_w +
		" h=" + Config.outpost_footprint_h + ")");

	// --- 2. BuildPerCompanyClaims uses claim_centre when present. ----
	// Synthesise an Outpost at a known anchor + claim_centre, radius 3.
	// The claim square must be centred on claim_centre, not on the
	// (different) anchor. We pick coordinates well away from the void
	// border so neither offset hits the [1..size-2] clamp.
	local map_x = GSMap.GetMapSizeX();
	local map_y = GSMap.GetMapSizeY();
	local ax = map_x / 4, ay = map_y / 4;             // arbitrary anchor
	local cx = ax + 1, cy = ay + 1;                   // tower tile (offset +1,+1)
	local anchor       = GSMap.GetTileIndex(ax, ay);
	local claim_centre = GSMap.GetTileIndex(cx, cy);

	local r = 3;
	local claim = gs.BuildPerCompanyClaims({
		list = [{ id = 9001, centre = anchor, claim_centre = claim_centre, radius = r }],
		seen = {}
	});

	// Centre of the claim square = claim_centre tile in claim.
	t.Case("claim_includes_claim_centre");
	t.AssertTrue(claim_centre in claim,
		"the claim_centre tile is inside the claim square");

	// Square area = (2r+1)² when fully within the map.
	local expected_area = (2 * r + 1) * (2 * r + 1);
	t.Case("claim_area_matches_radius");
	t.AssertEq(claim.len(), expected_area,
		"radius-" + r + " square covers " + expected_area + " tiles");

	// Distinguishing tiles: with claim_centre at anchor + (1,1) and
	// radius 3, the claim covers x in [ax-2..ax+4], y in [ay-2..ay+4].
	// A claim centred on the ANCHOR would have covered [ax-3..ax+3].
	// So:
	//   - (ax+4, ay+4) is ONLY in the claim_centre square (proves the
	//     square extends one tile further NE than the anchor would).
	//   - (ax-3, ay-3) is ONLY in the anchor square (proves the claim
	//     does NOT extend that far SW).
	local ne_only_claim_centre = GSMap.GetTileIndex(ax + 4, ay + 4);
	local sw_only_anchor       = GSMap.GetTileIndex(ax - 3, ay - 3);
	t.Case("claim_includes_ne_offset_tile");
	t.AssertTrue(ne_only_claim_centre in claim,
		"claim extends one tile NE beyond the anchor — proves offset");
	t.Case("claim_excludes_sw_anchor_tile");
	t.AssertTrue(!(sw_only_anchor in claim),
		"claim does NOT reach the anchor-radius SW tile — proves offset");

	// --- 3. Back-compat fallback: dict with ONLY `centre` still works.
	// s1.0 exercises BuildPerCompanyClaims with synthetic dicts that
	// pre-date the claim_centre field; the production code falls back
	// to centre so those unit tests keep working.
	local legacy_centre = GSMap.GetTileIndex(map_x / 2, map_y / 2);
	local legacy_claim = gs.BuildPerCompanyClaims({
		list = [{ id = 9002, centre = legacy_centre, radius = 2 }],
		seen = {}
	});
	t.Case("legacy_dict_falls_back_to_centre");
	t.AssertTrue(legacy_centre in legacy_claim,
		"BuildPerCompanyClaims falls back to .centre when .claim_centre absent");
	t.Case("legacy_claim_area_correct");
	t.AssertEq(legacy_claim.len(), 5 * 5,
		"radius-2 legacy claim is 25 tiles");

	// --- 4. Real GatherOutposts populates claim_centre = anchor+(1,1).
	// Build an actual Outpost via the GS so the engine assigns it an
	// industry_id; then GatherOutposts(in_grace=true) runs the live code
	// path that derives claim_centre from Config.outpost_footprint_*.
	//
	// Init the tables GatherOutposts writes into. Normally Start() does
	// this; we're constructing MainGS() bare for the unit-style path
	// above, so do it manually here.
	if (gs.outpost_offense_component == null) gs.outpost_offense_component = {};
	if (gs.outpost_troops_last_month == null) gs.outpost_troops_last_month = {};
	gs.outpost_type     = gs.FindOutpostType();
	gs.defense_cargo    = gs.FindDefenseCargo();
	t.Case("outpost_type_resolves");
	t.AssertNeq(gs.outpost_type, -1, "Outpost industry type present");
	if (gs.outpost_type == -1) return;

	// Need a buildable land tile in deity scope, and the GRF's
	// EnableRawIndustryConstruction so the funding path is unlocked.
	gs.EnableRawIndustryConstruction();
	local land = gs.NearestLand(GSMap.GetTileIndex(map_x / 2, map_y / 2), 60);
	local otile = gs.BuildIndustryNear(gs.outpost_type, land, 60);
	t.Case("outpost_builds");
	t.AssertNeq(otile, GSMap.TILE_INVALID, "Outpost placed at a buildable tile");
	if (otile == GSMap.TILE_INVALID) return;

	// Grace path so radius isn't gated on stockpile.
	local outposts = gs.GatherOutposts(true);
	t.Case("gather_finds_outpost");
	t.AssertEq(outposts.list.len(), 1, "GatherOutposts returns the one Outpost");
	if (outposts.list.len() != 1) return;

	local op = outposts.list[0];
	local op_anchor = op.centre;
	local op_claim  = op.claim_centre;
	local dx = GSMap.GetTileX(op_claim) - GSMap.GetTileX(op_anchor);
	local dy = GSMap.GetTileY(op_claim) - GSMap.GetTileY(op_anchor);
	t.Case("real_outpost_offset_is_1_1");
	t.AssertTrue(dx == 1 && dy == 1,
		"claim_centre offset from anchor = (1,1) for 3×3 footprint (got " +
		dx + "," + dy + ")");
}
