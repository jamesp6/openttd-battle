/*
 * s2.3c_buoy_skipped.nut — Stage 2.3c-fix (#155).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: backlog #155 (playtest 2026-06-23).
 *
 * Buoys are shared navigation aids (engine: wp->owner = OWNER_NONE; any
 * company may remove any buoy). The sweep must SKIP them entirely —
 * never demolish a foreign-territory buoy and never take the waterway
 * with it. Previously a buoy on owned CANAL was swept (the canal tile
 * carried the builder's ownership) while a buoy on OWNER_NONE sea was
 * not — an inconsistency this fix removes by excluding buoys from the
 * candidate set.
 *
 * Asserts: _SweepIsCandidate(buoy) is false, and a buoy on owned canal
 * stamped foreign survives the sweep (detected counts it as 0).
 */
require("modgs.nut");
require("builder.nut");
require("sweep_fixture.nut");

function RunTests(t) {
	local env = SweepBareGS(t);
	if (env == null) return;
	local gs = env.gs;
	local A  = env.A;
	local B  = env.B;

	local b = SpikeBuilder(A, t, false);
	if (!b.BuildAll()) return;

	// Carve a small canal patch in flat scratch land and drop a buoy on it.
	local water_nw = SweepFindFlatRect(b.base_x, b.base_y + 9, 3, 3, 30);
	t.Case("water_region_found");
	t.AssertTrue(water_nw != GSMap.TILE_INVALID, "flat 3x3 region for canal");
	if (water_nw == GSMap.TILE_INVALID) return;
	local sx = GSMap.GetTileX(water_nw);
	local sy = GSMap.GetTileY(water_nw);

	local canal_built = 0;
	{
		local cm = GSCompanyMode(A);
		for (local cx = 0; cx < 3; cx++) {
			for (local cy = 0; cy < 3; cy++) {
				if (GSMarine.BuildCanal(GSMap.GetTileIndex(sx + cx, sy + cy))) {
					canal_built++;
				}
			}
		}
	}
	t.Case("canal_built");
	t.AssertTrue(canal_built >= 6, "at least 6 of 9 canal tiles; got " + canal_built);

	local buoy_tile = GSMap.GetTileIndex(sx + 1, sy + 1);
	local buoy_ok;
	{
		local cm = GSCompanyMode(A);
		buoy_ok = GSMarine.BuildBuoy(buoy_tile);
	}
	t.Case("buoy_built");
	t.AssertTrue(buoy_ok && GSMarine.IsBuoyTile(buoy_tile),
		"buoy built on canal: err=" + GSError.GetLastError() +
		" (" + GSError.GetLastErrorString() + ")");
	if (!GSMarine.IsBuoyTile(buoy_tile)) return;

	// Core of the fix: a buoy tile is NOT a sweep candidate.
	t.Case("buoy_not_a_candidate");
	t.AssertTrue(!gs._SweepIsCandidate(buoy_tile),
		"_SweepIsCandidate(buoy) is false (buoys excluded)");

	// Stamp the buoy tile foreign (it sits on owned canal, so pre-fix it
	// would have been swept) and run the sweep.
	SweepMarkTileForeign(gs, buoy_tile, B);

	gs.ProcessForeignInfraSweep();

	t.Case("buoy_survives");
	t.AssertTrue(GSMarine.IsBuoyTile(buoy_tile),
		"buoy on foreign-marked canal survives the sweep (skipped)");

	t.Case("buoy_not_detected");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].detected == 0,
		"buoy tile not counted as foreign infrastructure; detected==0 (got=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].detected : "missing") +
		")");
}
