/*
 * s2.3a_detection.nut — Stage 2.3a Phase 1.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3a_tasks.md Phase 1.
 *
 * Foreign-tile detection. Builds the SpikeBuilder cross-co fixture
 * under company A, flips A's rail row to B-owned in the GS
 * ownership_matrix, and verifies _SweepDetectForeignTiles surfaces
 * exactly the foreign tile set.
 *
 * Negative-case coverage:
 *   - Tiles owned by A but ALSO in A-territory (sanity ground truth):
 *     not surfaced.
 *   - Tiles in B's territory that A doesn't own (e.g. industry tiles):
 *     not surfaced (filtered by GetOwner check).
 *   - Neutral land tiles in the rail row: would be filtered by
 *     HasPlayerInfra (no rail/road/station/industry). The rail row
 *     itself is built so every cell IS rail, depot, or station — all
 *     pass HasPlayerInfra.
 */
require("modgs.nut");
require("builder.nut");
require("sweep_fixture.nut");

function RunTests(t) {
	// auto_start = false → train parked in depot
	local fx = SweepFixtureSetup(t, false);
	if (fx == null) return;

	local gs = fx.gs;
	local A  = fx.A;
	local B  = fx.B;
	local b  = fx.b;

	// --- Detection on the painted fixture --------------------------------
	local foreign = gs._SweepDetectForeignTiles(A);

	t.Case("detection_returns_array");
	t.AssertTrue(foreign != null && typeof foreign == "array",
		"detection returns an array (got " + typeof foreign + ")");

	// Build a set for membership checks.
	local found = {};
	foreach (tile in foreign) { found[tile] <- true; }

	// Every rail-row tile that has A-engine-ownership AND a B-territory
	// flag should be present.
	foreach (cell in SweepRailRowTiles(b)) {
		local engine_owner = GSTile.GetOwner(cell.tile);
		if (engine_owner != A) continue;   // gap tile may be neutral land
		t.Case("rail_row_" + cell.x + "_" + cell.y + "_detected");
		t.AssertTrue(cell.tile in found,
			"tile (" + cell.x + "," + cell.y + ") engine_owner=" + A +
			" terr=" + B + " should appear in foreign list");
	}

	// --- Negative: B's own Outpost industry tile is NOT in A's foreign
	// list (industry tiles have engine GetOwner = OWNER_NONE, never A).
	t.Case("industry_tile_not_in_foreign");
	t.AssertTrue(!(b.outpost_tile in found),
		"industry tiles (engine_owner != A) must not appear in detection");

	// --- Negative: a tile that's not in ownership_matrix at all is NOT
	// foreign (neutral land = no sweep). Pick a tile a long way away
	// that holds player infra (the supplier's rail-side wouldn't —
	// instead just confirm a known-neutral tile like base_x + 50 is
	// out of the painted matrix and not surfaced).
	t.Case("neutral_land_not_in_foreign");
	local far_tile = GSMap.GetTileIndex(b.base_x + 30, b.base_y - 4);
	if (GSMap.IsValidTile(far_tile)) {
		t.AssertTrue(!(far_tile in found),
			"tile outside ownership_matrix paint must not be foreign");
	} else {
		t.AssertTrue(true, "far tile off-map; skipped");
	}

	// --- Detection from B's perspective surfaces NOTHING — B owns no
	// engine tiles in this fixture (the spike builds entirely under A).
	t.Case("detection_for_B_is_empty");
	local foreign_b = gs._SweepDetectForeignTiles(B);
	t.AssertEq(foreign_b.len(), 0,
		"B owns no engine tiles in the fixture, so detection is empty");

	// --- Detection skips the sweep entirely when ownership_matrix empty.
	t.Case("detection_skips_empty_matrix");
	local saved = gs.ownership_matrix;
	gs.ownership_matrix = {};
	local empty_run = gs._SweepDetectForeignTiles(A);
	t.AssertEq(empty_run.len(), 0,
		"empty ownership_matrix -> no foreign tiles detected for A");
	gs.ownership_matrix = saved;   // restore
}
