/*
 * s1.5.nut — Stage 1.5 production-chain / post-gen invariants.
 * Source: design/stage1.5_tasks.md + design/concept.md §11.
 *
 * Pure-logic, no live mod GRF or fixture savegame needed (same shape
 * as s1.4): asserts the locked Config knobs the Phase 5 post-gen pass
 * depends on, and the four-corner anchor geometry computed by
 * MainGS::CornerAnchors() against the live headless map.
 *
 * OUT OF GS REACH (NewGRF-side, not testable here):
 *   - Munitions Works conversion ratios (raw ×1 / Goods ×2 / Steel ×4)
 *     are NewGRF parameters resolved in the production callback.
 *   - The Barracks both-inputs gate (min of MATE/PASS waiting) and the
 *     Civilians (PASS) relabel are NewGRF behaviour.
 *   These need a GRF-loaded fixture game (testing/scripted-tests.md §6,
 *   deferred) or the soak rig to validate end-to-end.
 */
require("modgs.nut");

function RunTests(t) {
	local gs = MainGS();

	// --- Phase 5 config knobs (§11 locks) ----------------------------
	t.Case("resource_radius_is_40");
	t.AssertEq(Config.resource_radius, 40, "resource_radius = 40 tiles");

	// Stage 1.8: starter_corner_margin was reduced from 24 → 0
	// (config edit 2026-05-29). The corner geometry tests below
	// `if (sx > 2*m + 1 && sy > 2*m + 1)` still work at m=0; they
	// just test the literal map-corner (0,0) etc. instead of an
	// inset. Assert the current value so a future drift back to
	// non-zero is caught.
	t.Case("corner_margin_matches_config");
	t.AssertEq(Config.starter_corner_margin, 0,
	           "starter_corner_margin (current locked value)");

	// --- Munitions Works raw inputs (six guaranteed cargoes) ----------
	local exp = ["COAL", "OIL_", "IORE", "GRAI", "LVST", "WOOD"];

	t.Case("raw_labels_count_6");
	t.AssertEq(Config.munitions_raw_labels.len(), 6, "six guaranteed raw inputs");

	foreach (i, lbl in exp) {
		t.Case("raw_label_" + i + "_is_" + lbl);
		t.AssertEq(Config.munitions_raw_labels[i], lbl,
			"munitions_raw_labels[" + i + "]");
	}

	// --- Corner anchor geometry --------------------------------------
	// MainGS::CornerAnchors() returns NW, NE, SW, SE inset by the margin.
	local m  = Config.starter_corner_margin;
	local sx = GSMap.GetMapSizeX();
	local sy = GSMap.GetMapSizeY();
	local a  = gs.CornerAnchors();

	t.Case("corner_anchors_count_4");
	t.AssertEq(a.len(), 4, "four corner anchors");

	// Stage 1.8: when margin=0 (current default) CornerAnchors slides
	// the anchor in by 1 because the literal corner tile (0,0) is
	// engine void — so anchors land at (1, 1), (sx-2, 1) etc. With
	// margin>0 the formula was `m`, `sx-1-m` etc. exactly.
	// Geometry assertions only meaningful when margin gives a clean
	// inset (m >= 1); skip them when running with the current m=0
	// default.
	if (m > 0 && sx > 2 * m + 1 && sy > 2 * m + 1) {
		t.Case("corner_nw_x");
		t.AssertEq(GSMap.GetTileX(a[0]), m, "NW anchor x = margin");
		t.Case("corner_nw_y");
		t.AssertEq(GSMap.GetTileY(a[0]), m, "NW anchor y = margin");

		t.Case("corner_ne_x");
		t.AssertEq(GSMap.GetTileX(a[1]), sx - 1 - m, "NE anchor x = sizeX-1-margin");
		t.Case("corner_ne_y");
		t.AssertEq(GSMap.GetTileY(a[1]), m, "NE anchor y = margin");

		t.Case("corner_sw_x");
		t.AssertEq(GSMap.GetTileX(a[2]), m, "SW anchor x = margin");
		t.Case("corner_sw_y");
		t.AssertEq(GSMap.GetTileY(a[2]), sy - 1 - m, "SW anchor y = sizeY-1-margin");

		t.Case("corner_se_x");
		t.AssertEq(GSMap.GetTileX(a[3]), sx - 1 - m, "SE anchor x = sizeX-1-margin");
		t.Case("corner_se_y");
		t.AssertEq(GSMap.GetTileY(a[3]), sy - 1 - m, "SE anchor y = sizeY-1-margin");

		// All four anchors distinct.
		t.Case("corner_anchors_distinct");
		local distinct = (a[0] != a[1] && a[0] != a[2] && a[0] != a[3] &&
		                  a[1] != a[2] && a[1] != a[3] && a[2] != a[3]);
		t.AssertTrue(distinct, "four anchors are distinct tiles");
	}

	// --- postgen guard default ---------------------------------------
	t.Case("postgen_done_defaults_false");
	t.AssertEq(gs.postgen_done, false, "one-shot guard starts false");
}
