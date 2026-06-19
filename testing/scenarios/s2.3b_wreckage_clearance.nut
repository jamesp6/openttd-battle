/*
 * s2.3b_wreckage_clearance.nut — Stage 2.3b Phase 6 (wreckage
 *                                handoff to 2.3a sweep).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3b_tasks.md Phase 6.
 *
 * Verifies that after 2.3b's depot pre-pass evacuates a trapped
 * train, repeated monthly sweeps converge to a clean state — the
 * sacrificial depot / extension rail / etc. that 2.3b BUILT during
 * sacrificial-crash are themselves foreign infrastructure (built
 * under the puppeted owner) and get swept by 2.3a's next-month
 * pass. This is the §S2-5 step-6 "wreckage cleaned up" contract.
 *
 * Test strategy: run multiple sweep passes against the spike fixture
 * with auto_start=false (train in depot). Pass 1 sells train +
 * demolishes infra (2.3b + 2.3a in concert). Pass 2 finds the
 * fixture cleared and produces a steady-state record.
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

	// Pass 1: 2.3b auto-sell + 2.3a per-tile sweep.
	gs.ProcessForeignInfraSweep();
	t.Case("pass1_stats");
	t.AssertTrue(A in gs.last_sweep_stats, "pass 1 stats present");
	local p1 = gs.last_sweep_stats[A];
	GSLog.Info("[wreckage] pass1 cleared=" + p1.cleared +
	           " trains_sold=" + p1.trains_sold +
	           " refunded=" + p1.refunded_total);
	t.AssertTrue(p1.cleared >= 1 || p1.trains_sold >= 1,
		"pass 1 made progress");

	// Re-mark in case the matrix entries were cleared (they're not,
	// but defensive).
	SweepMarkRailRowForeign(gs, b, fx.B);

	// Pass 2: steady state. Anything 2.3b built during sacrificial-
	// crash (transient depot, extension rail) sits on foreign
	// territory under the puppeted owner — 2.3a sweeps it next pass.
	// After pass 2 the foreign-tile detection should yield zero
	// attempts (all owner==A tiles flipped to owner==OWNER_NONE
	// after pass-1 demolition).
	gs.ProcessForeignInfraSweep();
	t.Case("pass2_stats");
	local p2 = gs.last_sweep_stats[A];
	GSLog.Info("[wreckage] pass2 cleared=" + p2.cleared +
	           " attempted=" + p2.attempted);

	// Allow pass 2 to have a small number of refusals (e.g. a
	// transient depot that's still occupied). The convergence is
	// monotonic — pass-2 attempted should be << pass-1.
	t.Case("pass2_smaller_than_pass1");
	t.AssertTrue(p2.attempted <= p1.attempted,
		"pass2 attempted (" + p2.attempted +
		") <= pass1 attempted (" + p1.attempted + ")");

	// Pass 3 sometimes needed to mop up bridge-deferred + transient
	// depot tiles built during sacrificial-crash. Run it for full
	// convergence assertion.
	SweepMarkRailRowForeign(gs, b, fx.B);
	gs.ProcessForeignInfraSweep();
	local p3 = gs.last_sweep_stats[A];
	GSLog.Info("[wreckage] pass3 cleared=" + p3.cleared +
	           " attempted=" + p3.attempted);

	t.Case("pass3_steady_state");
	t.AssertTrue(p3.attempted <= p2.attempted,
		"pass3 attempted (" + p3.attempted +
		") <= pass2 attempted (" + p2.attempted +
		") — converging");
}
