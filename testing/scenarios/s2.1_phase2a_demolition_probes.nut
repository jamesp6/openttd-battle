/*
 * s2.1_phase2a_demolition_probes.nut — Stage 2.1 Phase 2a.
 * @long
 * @requires-grf
 * @requires-company:2
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.1_tasks.md Phase 2.
 *
 * Cross-company `GSTile.DemolishTile` probe matrix for the tile
 * classes the canonical Phase 1 fixture already provides. Two
 * companies are present:
 *   - c0 (the victim) owns the fixture — built it.
 *   - c1 (the conqueror) does NOT puppet directly; in the actual
 *     §S2-5 sweep the GS is omniscient and chooses which company to
 *     puppet. The §S2-5 mechanic puppets the OWNER of the foreign
 *     infrastructure (= c0, the victim of conquest) to make them
 *     clean up their own assets that now sit on c1's territory.
 *     Empirically: puppeting c1 directly REFUSES every cross-co
 *     DemolishTile call with `ERR_OWNED_BY_ANOTHER_COMPANY` (err=261)
 *     — recorded here as a documented negative result so the matrix
 *     captures "no direct-attack path exists".
 *
 * Fixture is built with `auto_start = false` so the train stays
 * parked in the depot and the rail row is empty when probed —
 * "REFUSED because foreign vehicle on tile" gets its own dedicated
 * case (the depot probe) and does not confound the rail/station
 * verdicts.
 *
 * Expected verdicts (per concept.md §S2-5 + §S2-9 locks):
 *
 *   class                     | puppet     | expected | reason
 *   --------------------------|------------|----------|---------------------------
 *   industry (supplier)       | victim     | REFUSED  | §S2-9 industry tiles
 *   industry (Outpost)        | victim     | REFUSED  | §S2-9 industry tiles
 *   rail depot (train inside) | victim     | REFUSED  | engine refuses occupied
 *   rail station tile (A)     | victim     | CAN-DO   | §S2-5 sweep depends on it
 *   rail station tile (B)     | victim     | CAN-DO   | same
 *   rail track tile (gap)     | victim     | CAN-DO   | §S2-5 sweep depends on it
 *   rail track tile (gap)     | conqueror  | REFUSED  | ERR_OWNED_BY_ANOTHER_CO
 *   rail station tile (A)     | conqueror  | REFUSED  | same
 *
 * Tile classes that require fixture extensions (signals, waypoints,
 * bridge/tunnel heads, bus/truck/dock stations, ship/road depots,
 * airport tiles, HQ) land in subsequent scenarios — phase 2b and 2c.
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

// Single probe. Switches to GSCompanyMode(puppet), attempts
// DemolishTile, captures GSError, asserts the verdict against
// `expect_refused`, and logs a one-line matrix-friendly record.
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
	t.AssertTrue(comps.len() >= 2, "two idle-AI companies present");
	if (comps.len() < 2) return;
	local victim     = comps[0];
	local conqueror  = comps[1];

	// Build the canonical fixture under c0, train parked in depot.
	// BuildAll opens its own per-step cases via the harness.
	local b = SpikeBuilder(victim, t, false);
	if (!b.BuildAll()) return;

	// Sanity: train is stopped, in depot.
	t.Case("train_in_depot_pre_probe");
	t.AssertTrue(GSVehicle.IsStoppedInDepot(b.loco),
		"loco is stopped inside the depot before demolition probes");

	// --- Pass 1: puppet = conqueror — runs FIRST on the intact fixture
	// so the same probe tiles get a clean reading. Documents the "no
	// direct cross-co attack" verdict. The 2.3 sweep must NEVER puppet
	// the conqueror against foreign tiles; these asserts pin the
	// behaviour so a future engine bump that loosens the rule gets
	// caught.

	// Probe-target tiles come from the SpikeBuilder fields populated
	// by _ComputeGeometry — anchor-relative, so the scenario keeps
	// working under the auto-locate refactor (2026-06-14) regardless
	// of which flat patch the scan picks.
	local track_probe   = b.track_middle;
	local stationA_mid  = b.station_a_middle;
	local stationB_mid  = b.station_b_middle;

	// 1. Rail track tile (29, 30) under conqueror. REFUSED expected.
	_probe(t, conqueror, track_probe,  true, "c_rail_track");

	// 2. Rail station tile A (25, 30) under conqueror. REFUSED expected.
	_probe(t, conqueror, stationA_mid, true, "c_rail_station_a");

	// 3. Rail station tile B (33, 30) under conqueror. REFUSED expected.
	_probe(t, conqueror, stationB_mid, true, "c_rail_station_b");

	// 4. Industry — supplier under conqueror. REFUSED expected.
	_probe(t, conqueror, b.supplier_tile, true, "c_industry_supplier");

	// 5. Industry — Outpost under conqueror. REFUSED expected.
	_probe(t, conqueror, b.outpost_tile,  true, "c_industry_outpost");

	// 6. Rail depot (train inside) under conqueror. REFUSED expected.
	_probe(t, conqueror, b.depot_tile, true, "c_rail_depot_occupied");

	// --- Pass 2: puppet = victim (the §S2-5 sweep mechanic). Same
	// probe tiles where applicable, so the matrix has paired readings.
	// Cases that MUST succeed for the sweep to work; cases that MUST
	// refuse per §S2-9 industry / occupied-depot rules.

	// 7. Industry — supplier under victim. REFUSED (§S2-9 lock).
	_probe(t, victim, b.supplier_tile, true, "v_industry_supplier");

	// 8. Industry — Outpost under victim. REFUSED (§S2-9 lock).
	_probe(t, victim, b.outpost_tile,  true, "v_industry_outpost");

	// 9. Rail depot (train still inside) under victim. REFUSED expected.
	_probe(t, victim, b.depot_tile,    true, "v_rail_depot_occupied");

	// 10. Rail station tile A under victim. CAN-DO expected.
	_probe(t, victim, stationA_mid, false, "v_rail_station_a");

	// 11. Rail station tile B under victim. CAN-DO expected.
	_probe(t, victim, stationB_mid, false, "v_rail_station_b");

	// 12. Rail track tile under victim. CAN-DO expected.
	_probe(t, victim, track_probe,  false, "v_rail_track");
}
