/*
 * s1.6_corner_anchors.nut — corner anchoring is per-corner + edge-safe.
 *
 * Regression for the bug the coverage test MISSED: the literal map-corner
 * tiles (0,0) etc. are MP_VOID, so GetTileX returned -1 and NearestLand
 * spiralled from (-1,-1) — every corner collapsed to the SAME tile (and
 * earlier, coordinate-wrap sent it to the opposite edge). The coverage
 * test still passed because world-gen industries happened to cover each
 * true corner, masking the collapse.
 *
 * This asserts the actual anchoring: CornerAnchors() yields 4 valid tiles,
 * NearestLand resolves each to a DISTINCT land tile, and each resolved
 * anchor sits within resource_radius of the corner it came from. The
 * collapse bug fails "distinct"; the void/wrap bug fails "valid"/"near".
 *
 * Pure map logic — no GRF or company needed.
 */
require("modgs.nut");

function RunTests(t) {
	local gs = MainGS();

	local anchors = gs.CornerAnchors();
	t.Case("four_corner_anchors");
	t.AssertTrue(anchors.len() == 4, "CornerAnchors returns 4 (got " + anchors.len() + ")");
	if (anchors.len() != 4) return;

	local all_valid = true, vdetail = "";
	foreach (a in anchors) {
		if (!GSMap.IsValidTile(a)) { all_valid = false; vdetail += a + " "; }
	}
	t.Case("anchors_are_valid_tiles");
	t.AssertTrue(all_valid, "all corner anchors valid (invalid: " + vdetail + ")");

	local r = Config.resource_radius;
	local resolved = [];
	foreach (a in anchors) resolved.append(gs.NearestLand(a, r));
	GSLog.Info("[anchor-test] anchors=" + anchors[0] + "," + anchors[1] + "," +
	           anchors[2] + "," + anchors[3] + " resolved=" + resolved[0] + "," +
	           resolved[1] + "," + resolved[2] + "," + resolved[3]);

	local distinct = true, ddetail = "";
	for (local i = 0; i < 4; i++) {
		for (local j = i + 1; j < 4; j++) {
			if (resolved[i] == resolved[j]) { distinct = false; ddetail += i + "==" + j + " "; }
		}
	}
	t.Case("resolved_anchors_distinct");
	t.AssertTrue(distinct,
		"the 4 corner land-anchors must be distinct (collapse detected: " + ddetail + ")");

	local near = true, ndetail = "";
	for (local i = 0; i < 4; i++) {
		local d = GSMap.DistanceMax(resolved[i], anchors[i]);
		if (d > r) { near = false; ndetail += "corner" + i + " d=" + d + " "; }
	}
	t.Case("resolved_anchors_near_their_corner");
	t.AssertTrue(near,
		"each land-anchor within resource_radius (" + r + ") of its corner; " + ndetail);
}
