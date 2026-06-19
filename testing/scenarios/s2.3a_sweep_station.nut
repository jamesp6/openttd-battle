/*
 * s2.3a_sweep_station.nut — Stage 2.3a Phase 2 (station).
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.3a_tasks.md Phase 2.
 *
 * After ProcessForeignInfraSweep with the train parked in the depot
 * (auto_start = false), station-A tiles must be CLEARED (no vehicle
 * on them yet), the per-company stats must record at least one
 * station-class clear, and A must be refunded.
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

	local probe = b.station_a_middle;
	t.Case("pre_sweep_station_a_is_station");
	t.AssertTrue(GSTile.IsStationTile(probe),
		"station A middle tile is a station before sweep");
	t.Case("pre_sweep_station_a_owned_by_A");
	t.AssertEq(GSTile.GetOwner(probe), A,
		"station A middle owned by A pre-sweep");

	local bal_before = GSCompany.GetBankBalance(A);
	gs.ProcessForeignInfraSweep();

	t.Case("station_a_middle_cleared");
	t.AssertTrue(!GSTile.IsStationTile(probe),
		"station A middle no longer a station tile after sweep");

	local bal_after = GSCompany.GetBankBalance(A);
	t.Case("refund_credited_to_A");
	t.AssertTrue(bal_after > bal_before,
		"A balance after > before (" + bal_before + " -> " + bal_after + ")");

	t.Case("stats_station_clears_at_least_one");
	t.AssertTrue(A in gs.last_sweep_stats &&
		gs.last_sweep_stats[A].station >= 1,
		"at least one station-class tile attempted (s.station=" +
		(A in gs.last_sweep_stats ? gs.last_sweep_stats[A].station : "missing") +
		")");
}
