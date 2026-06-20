/*
 * s2.3b_adjacent_depot.nut — Stage 2.3b Phase 3 (adjacent-buildable
 *                            depot path).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3b_tasks.md Phase 3.
 *
 * Mechanism under test (§S2-5 step 3a + step 4):
 *   1. A trapped train sits on a foreign rail tile.
 *   2. _SweepTrappedTrains is called with the (tile, vid) pair.
 *   3. The machinery finds an adjacent-buildable site, builds depot,
 *      builds cheapest loco + wagon, places SIGNALTYPE_NORMAL_TWOWAY
 *      divider signal, starts sacrificial, removes signal once
 *      sacrificial leaves depot, engine fires ET_VEHICLE_CRASHED.
 *
 * Test strategy: rather than rely on the per-tile sweep's
 * trapped_tiles recording (which races with the engine's
 * map-iteration tick advance, see s2.3b_rail_refused.nut for the
 * isolated lookup-helper test), this scenario PARKS the spike
 * fixture's train via a signal and DIRECTLY seeds the trapped_tiles
 * list, then calls _SweepTrappedTrains. That tests the sacrificial-
 * crash machinery in isolation — the integration with the per-tile
 * sweep is verified by the wreckage scenarios (Phase 6).
 *
 * Eviction approach (playtest revision 2026-06-20): the
 * signal-place-then-remove CRASH mechanic was too timing-sensitive to
 * fire reliably, so it is deferred. The trapped train is instead
 * routed to a freshly-built aligned depot (SendVehicleToDepot) and
 * force-sold, WITHOUT a train refund (rolling stock left on conquered
 * territory is forfeit). Only the forced depot construction is
 * refunded.
 *
 * Assertions:
 *   - machinery engaged: trains_evicted >= 1 OR trains_deferred >= 1.
 *   - refund matches outcome: evicted → refund > 0 (depot built);
 *     deferred → refund == 0 (no wasted spend).
 *   - evicted → trapped vid force-sold (no longer valid).
 */
require("modgs.nut");
require("builder.nut");
require("sweep_fixture.nut");

function RunTests(t) {
	local fx = SweepFixtureSetup(t, false);
	if (fx == null) return;
	local gs = fx.gs;
	local A  = fx.A;
	local b  = fx.b;
	local trapped_vid = b.loco;

	// Park train via signal at far east end of the gap.
	local park_target = GSMap.GetTileIndex(b.base_x + 5, b.base_y - 4);
	local sig_tile    = GSMap.GetTileIndex(b.base_x + 6, b.base_y - 4);
	local sig_front   = GSMap.GetTileIndex(b.base_x + 7, b.base_y - 4);
	local parked = SweepParkTrainAtSignal(t, b, park_target, sig_tile, sig_front);
	if (parked == null) return;

	// Remove orders so the train doesn't have a destination to chase.
	{
		local cm = GSCompanyMode(A);
		GSOrder.RemoveOrder(trapped_vid, 0);
		GSOrder.RemoveOrder(trapped_vid, 0);
	}

	// Read actual current location; this is the trapped tile for the
	// sacrificial-crash machinery to engage against.
	local actual_tile = GSVehicle.GetLocation(trapped_vid);
	t.Case("trapped_loco_on_rail_row");
	t.AssertEq(b.base_y - 4, GSMap.GetTileY(actual_tile),
		"trapped loco on rail row y=" + (b.base_y - 4));

	// Synthesize a per-company stats row and seed trapped_tiles with
	// our captured (tile, vid) pair. _SweepTrappedTrains reads it and
	// runs the §S2-5 step-3+4 mechanism.
	gs.last_sweep_stats = {};
	gs.last_sweep_stats[A] <- {
		attempted = 0, cleared = 0, refused = 0, refunded_total = 0,
		rail = 0, signal_only = 0, waypoint = 0, station = 0,
		depot = 0, airport = 0, bridge = 0, tunnel = 0,
		cargo_news = 0, in_grace = false, detected = 1,
		cargo_news_for = {},
		trains_sold = 0, trains_crashed = 0, trains_evicted = 0,
		trains_deferred = 0,
		trapped_tiles = [{ tile = actual_tile, vid = trapped_vid }],
	};

	gs._SweepTrappedTrains(A, gs.last_sweep_stats[A]);

	local stats = gs.last_sweep_stats[A];
	GSLog.Info("[adjacent_depot] trapped=" + stats.trapped_tiles.len() +
	           " evicted=" + stats.trains_evicted +
	           " deferred=" + stats.trains_deferred +
	           " refunded=" + stats.refunded_total);

	// Eviction machinery (playtest revision 2026-06-20): the trapped
	// train is routed to a freshly-built aligned depot and force-sold,
	// or — when no aligned depot is reachable (boxed-in track ends) —
	// deferred to next month. Both are valid outcomes; assert the path
	// ran without GS exception and that one of them occurred.
	t.Case("machinery_engaged");
	t.AssertTrue(stats.trains_evicted >= 1 || stats.trains_deferred >= 1,
		"eviction engaged: evicted=" + stats.trains_evicted +
		" deferred=" + stats.trains_deferred);

	// Outcome contract:
	//   - evicted  → train force-sold → vid no longer valid. (Refund
	//     may be 0 if it reached an existing depot with no build, or > 0
	//     if a fallback depot was built; the train itself is never
	//     refunded, so we don't tie the assertion to refund here.)
	//   - deferred → nothing reachable/buildable → refund == 0 (no
	//     wasted spend).
	if (stats.trains_evicted >= 1) {
		t.Case("evicted_loco_sold");
		t.AssertTrue(!GSVehicle.IsValidVehicle(trapped_vid),
			"evicted loco vid no longer valid (force-sold)");
	} else {
		t.Case("deferred_no_spend");
		t.AssertTrue(stats.refunded_total == 0,
			"deferred → refund == 0 (got " + stats.refunded_total + ")");
	}
}
