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
 * ProcessForeignInfraSweep on the painted fixture converge to zero
 * foreign infrastructure.
 *
 * History: pre-2.3b, the depot tile refused on pass 1 (vehicle in the
 * way) and stayed in the foreign list until a manual SellVehicle
 * unblocked it. After Stage 2.3b Phase 1 (2026-06-20) landed depot
 * pre-pass auto-sell, the depot now clears on pass 1 along with the
 * rest of the rail row. Steady state is reached one pass earlier.
 *
 * Train is parked in depot (auto_start=false). Pass 1 clears gap rail
 * + station tiles + the depot (via 2.3b auto-sell). Pass 2 reaches
 * steady state: detected == 0 (or all remaining matrix entries point
 * at neutral land), attempted == 0, cleared == 0.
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
	           " cleared=" + p1.cleared + " refused=" + p1.refused +
	           " trains_sold=" + p1.trains_sold);
	t.AssertTrue(p1.cleared >= 1, "pass 1 cleared something");
	t.Case("pass1_depot_cleared");
	t.AssertTrue(!GSRail.IsRailDepotTile(b.depot_tile),
		"depot cleared on pass 1 (2.3b auto-sell)");
	t.Case("pass1_trains_sold");
	t.AssertTrue(p1.trains_sold >= 1,
		"pass 1 sold the trapped train (trains_sold=" + p1.trains_sold + ")");

	// Re-paint matrix entries — defensive; cleared tiles flipped to
	// OWNER_NONE but their matrix entries are still ours.
	SweepMarkRailRowForeign(gs, b, fx.B);

	// --- Pass 2 — steady state. The cleared tiles now have GetOwner
	// != A so the detection filter excludes them; only A-owned tiles
	// inside B's matrix remain, and after pass 1 cleared the rail row
	// there should be none.
	gs.ProcessForeignInfraSweep();
	t.Case("pass2_recorded");
	t.AssertTrue(A in gs.last_sweep_stats,
		"pass 2 produced stats for A");
	local p2 = gs.last_sweep_stats[A];
	GSLog.Info("[multi_month] pass2: detected=" + p2.detected +
	           " cleared=" + p2.cleared + " refused=" + p2.refused);
	t.Case("pass2_steady_state_cleared_zero");
	t.AssertEq(p2.cleared, 0,
		"steady state: pass 2 cleared zero (got " + p2.cleared + ")");
	t.Case("pass2_steady_state_attempted_zero");
	t.AssertEq(p2.attempted, 0,
		"steady state: pass 2 attempted zero (got " + p2.attempted + ")");
}
