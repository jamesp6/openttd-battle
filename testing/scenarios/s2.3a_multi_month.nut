/*
 * s2.3a_multi_month.nut — Stage 2.3a Phase 4.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3a_tasks.md Phase 4.
 *
 * Idempotency / multi-month steady state. Repeated invocations of
 * ProcessForeignInfraSweep on the painted fixture must converge to
 * zero foreign infrastructure (modulo the depot tile, which the train
 * blocks until 2.3b lands the auto-sell pre-pass).
 *
 * Train is parked in depot (auto_start=false). On the first call the
 * gap rail tiles + station tiles + foreign depot tile are detected.
 * Gap tiles + station tiles clear; depot tile refuses (vehicle in the
 * way). Re-paint matrix entries onto any still-foreign tile and call
 * again; the second pass finds only the depot tile (now there's no
 * other rail to detect because earlier passes cleared everything else
 * and the engine flipped GetOwner -> OWNER_NONE for cleared land).
 *
 * The assertion: after N passes, no NEW work happens (final stats
 * shows zero clears AND zero refusals on a still-blocked depot would
 * show stats.refused = 1 stable). Sell the train + run one more
 * pass — depot clears, fixture reaches absolute steady state (zero
 * foreign tiles detected on the subsequent pass).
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

	// --- Pass 1
	gs.ProcessForeignInfraSweep();
	t.Case("pass1_recorded");
	t.AssertTrue(A in gs.last_sweep_stats,
		"pass 1 produced stats for A");
	local p1 = gs.last_sweep_stats[A];
	GSLog.Info("[multi_month] pass1: detected=" + p1.detected +
	           " cleared=" + p1.cleared + " refused=" + p1.refused);
	t.AssertTrue(p1.cleared >= 1, "pass 1 cleared something");

	// Re-paint matrix entries that may have been invalidated by
	// cleared tiles flipping to OWNER_NONE. Even on the cleared tiles,
	// the matrix entry remains valid because we never delete keys.
	// (Defensive: in production, the sweep iterates a snapshot of
	// ownership_matrix at detect-time so monotonicity holds.)
	SweepMarkRailRowForeign(gs, b, fx.B);

	// --- Pass 2
	gs.ProcessForeignInfraSweep();
	t.Case("pass2_recorded");
	t.AssertTrue(A in gs.last_sweep_stats,
		"pass 2 produced stats for A");
	local p2 = gs.last_sweep_stats[A];
	GSLog.Info("[multi_month] pass2: detected=" + p2.detected +
	           " cleared=" + p2.cleared + " refused=" + p2.refused);

	// The depot is still blocked → pass 2 should still detect it as
	// foreign and refuse. The gap + stations cleared on pass 1, so
	// detected shrinks dramatically.
	t.Case("pass2_detected_shrunk");
	t.AssertTrue(p2.detected < p1.detected,
		"foreign-tile count strictly shrank pass1->pass2 (" +
		p1.detected + " -> " + p2.detected + ")");

	t.Case("pass2_depot_still_blocked");
	t.AssertTrue(GSRail.IsRailDepotTile(b.depot_tile),
		"depot tile still present after pass 2 (train still inside)");

	// Sell the train to unblock the depot.
	local sell_ok;
	{
		local cm = GSCompanyMode(A);
		sell_ok = GSVehicle.SellVehicle(b.loco);
	}
	t.Case("train_sold_for_pass3");
	t.AssertTrue(sell_ok, "trapped train sold ok");

	SweepMarkRailRowForeign(gs, b, fx.B);

	// --- Pass 3 — depot now clears.
	gs.ProcessForeignInfraSweep();
	t.Case("pass3_depot_cleared");
	t.AssertTrue(!GSRail.IsRailDepotTile(b.depot_tile),
		"depot tile cleared on pass 3");

	// --- Pass 4 — steady state. No new foreign tiles, nothing cleared.
	SweepMarkRailRowForeign(gs, b, fx.B);  // (no-op for cleared tiles —
	                                       // tile -> B still recorded
	                                       // but GetOwner != A filters)
	gs.ProcessForeignInfraSweep();
	t.Case("pass4_steady_state");
	local p4 = gs.last_sweep_stats[A];
	GSLog.Info("[multi_month] pass4: detected=" + p4.detected +
	           " cleared=" + p4.cleared + " refused=" + p4.refused);
	t.AssertEq(p4.cleared, 0,
		"steady state: pass 4 cleared zero (got " + p4.cleared + ")");
	t.AssertEq(p4.attempted, 0,
		"steady state: pass 4 attempted zero (got " + p4.attempted + ")");
}
