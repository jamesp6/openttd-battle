/*
 * s2.1_phase2b1_signal_waypoint_probes.nut — Stage 2.1 Phase 2b1.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.1_tasks.md Phase 2.
 *
 * Demolition probe matrix extension: rail tile classes that need an
 * extra build on top of the canonical fixture — signals and
 * waypoints. Bridge / tunnel heads (Phase 2b2) need terrain topology
 * not present in the flat seed-17 fixture and land in a separate
 * scenario.
 *
 * Fixture extension:
 *   - Signal at the depot-side edge of the gap, tile (27, 30) facing
 *     east. Built under the victim's mode on the victim's own rail
 *     after BuildAll(auto_start=false).
 *   - Waypoint replacing rail at (30, 30), one of the middle gap
 *     tiles. Also built under the victim.
 *
 * Probe order matches Phase 2a: conqueror first (paired before-reading
 * on the same tile), then victim. Each call captures GSError.
 *
 * Expected verdicts (matching the §S2-5 mechanic + §S2-9 locks):
 *
 *   tile class         | puppet     | expected
 *   -------------------|------------|---------
 *   rail signal        | conqueror  | REFUSED (ERR_OWNED_BY_ANOTHER_COMPANY)
 *   rail waypoint      | conqueror  | REFUSED (same)
 *   rail signal        | victim     | CAN-DO
 *   rail waypoint      | victim     | CAN-DO
 */
require("builder.nut");

function _wait_companies(n, max_polls) {
	for (local i = 0; i < max_polls; i++) {
		local found = [];
		for (local c = 0; c < 15; c++) {
			if (GSCompany.ResolveCompanyID(c) != GSCompany.COMPANY_INVALID) found.append(c);
		}
		if (found.len() >= n) return found;
		GSController.Sleep(10);
	}
	return [];
}

function _probe(t, puppet, tile, expect_refused, label) {
	local ok;
	{
		local cm = GSCompanyMode(puppet);
		ok = GSTile.DemolishTile(tile);
	}
	local err_id  = GSError.GetLastError();
	local err_str = GSError.GetLastErrorString();
	local verdict = ok ? "CAN-DO" : "REFUSED";
	local err_blob = ok ? "" : (" err=" + err_id + " err_str='" + err_str + "'");
	local tx = GSMap.GetTileX(tile), ty = GSMap.GetTileY(tile);
	GSLog.Info("[verdict] " + label + " puppet=" + puppet +
	           " tile=(" + tx + "," + ty + ") -> " + verdict + err_blob);

	t.Case("probe_" + label);
	if (expect_refused) {
		t.AssertTrue(!ok, "expected REFUSED; got " + verdict + err_blob);
	} else {
		t.AssertTrue(ok, "expected CAN-DO; got " + verdict + err_blob);
	}
}

function RunTests(t) {
	local comps = _wait_companies(2, 300);
	t.Case("two_companies");
	t.AssertTrue(comps.len() >= 2, null);
	if (comps.len() < 2) return;
	local victim    = comps[0];
	local conqueror = comps[1];

	local b = SpikeBuilder(victim, t, false);
	if (!b.BuildAll()) return;

	// --- Extend the fixture under the victim ----------------------------
	// Signal at b.signal_tile facing b.signal_front (= rail tile just
	// east of station A's platform end, facing the next track tile).
	// Waypoint at b.waypoint_tile (replaces plain rail there).
	// Anchor-relative since the 2026-06-14 auto-locate refactor.

	local signal_tile   = b.signal_tile;
	local signal_front  = b.signal_front;
	local waypoint_tile = b.waypoint_tile;

	local signal_ok = false, waypoint_ok = false;
	{
		local cm = GSCompanyMode(victim);
		signal_ok = GSRail.BuildSignal(signal_tile, signal_front,
			GSRail.SIGNALTYPE_NORMAL);
		waypoint_ok = GSRail.BuildRailWaypoint(waypoint_tile);
	}
	t.Case("signal_built");
	t.AssertTrue(signal_ok,
		"victim built signal at b.signal_tile facing b.signal_front: err=" +
		GSError.GetLastError() + " str=" + GSError.GetLastErrorString());
	t.Case("waypoint_built");
	t.AssertTrue(waypoint_ok,
		"victim built waypoint at b.waypoint_tile: err=" +
		GSError.GetLastError() + " str=" + GSError.GetLastErrorString());
	if (!signal_ok || !waypoint_ok) return;

	// --- Pass 1: puppet = conqueror, intact extended fixture ------------

	_probe(t, conqueror, signal_tile,   true, "c_rail_signal");
	_probe(t, conqueror, waypoint_tile, true, "c_rail_waypoint");

	// --- Pass 2: puppet = victim, §S2-5 sweep mechanic ------------------

	_probe(t, victim, signal_tile,   false, "v_rail_signal");
	_probe(t, victim, waypoint_tile, false, "v_rail_waypoint");
}
