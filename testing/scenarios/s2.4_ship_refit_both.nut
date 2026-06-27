/*
 * s2.4_ship_refit_both.nut — Stage 2.4 Part B1 (boats carry both cargoes).
 * @requires-grf
 *
 * Source: design/stage2.4_tasks.md Part B1, backlog #158.
 *
 * Boats must carry BOTH mod cargoes — Materiel (MATE, CC_PIECE_GOODS +
 * CC_COVERED) for defence supply and Troops (TRPS, CC_PASSENGERS) for
 * projection. The mod ships no bespoke ship vehicles; it relies on
 * vanilla water engines auto-refitting via cargo class, exactly like
 * the wagons do (Passenger Carriage carries TRPS, Goods Van carries
 * MATE). This asserts that across the buildable water engines, at least
 * one can refit MATE and at least one can refit TRPS — they need not be
 * the same hull, mirroring the land carrier split.
 */
require("modgs.nut");

function _CargoByLabel(label) {
	foreach (cid, _ in GSCargoList()) {
		if (GSCargo.GetCargoLabel(cid) == label) return cid;
	}
	return -1;
}

function RunTests(t) {
	local mate = _CargoByLabel("MATE");
	local trps = _CargoByLabel("TRPS");

	t.Case("mate_resolves");
	t.AssertNeq(mate, -1, "MATE cargo present (GRF loaded)");
	t.Case("trps_resolves");
	t.AssertNeq(trps, -1, "TRPS cargo present (GRF loaded)");
	if (mate == -1 || trps == -1) return;

	local mate_hull = -1;
	local trps_hull = -1;
	local n_water   = 0;
	foreach (e, _ in GSEngineList(GSVehicle.VT_WATER)) {
		if (!GSEngine.IsBuildable(e)) continue;
		n_water++;
		if (mate_hull == -1 && GSEngine.CanRefitCargo(e, mate)) mate_hull = e;
		if (trps_hull == -1 && GSEngine.CanRefitCargo(e, trps)) trps_hull = e;
	}
	GSLog.Info("[s2.4 B1] buildable water engines=" + n_water +
		" mate_hull=" + mate_hull + " trps_hull=" + trps_hull);

	t.Case("water_engines_available");
	t.AssertTrue(n_water > 0, "at least one buildable water engine in base set");

	t.Case("ship_refits_mate");
	t.AssertNeq(mate_hull, -1,
		"a water engine refits MATE (CC_PIECE_GOODS+CC_COVERED)");

	t.Case("ship_refits_trps");
	t.AssertNeq(trps_hull, -1,
		"a water engine refits TRPS (CC_PASSENGERS)");
}
