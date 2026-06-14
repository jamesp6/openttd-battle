/*
 * main.nut — Stage 2.1 spike GS entry point (STANDALONE mode).
 *
 * Loaded only when the operator selects "Warworks Spike (2.1)" in the
 * GS dialog at new-game time.
 *
 * Two operation modes, picked automatically by company count:
 *
 *   1. Fixture-only (one non-deity company, e.g. solo singleplayer):
 *      Waits for the company, puppets it via GSCompanyMode, runs
 *      SpikeBuilder.BuildAll() (train AUTO-STARTED so the player can
 *      watch it shuttle), then idles forever. Useful for eyeballing
 *      the canonical layout in the GUI.
 *
 *   2. Probe-matrix (two non-deity companies, e.g. human + 1 IdleTestAI
 *      OR 2 IdleTestAIs):
 *      Builds the fixture under the FIRST company found (train AUTO-
 *      STARTED so it visibly departs the depot before anything
 *      demolishes), extends with a signal + waypoint, waits until the
 *      train is clear of the depot, then runs:
 *        - Pass 1 (conqueror puppet): one probe per tile class on the
 *          intact extended fixture. Every probe REFUSES; signs paint
 *          a "no direct-attack path" wall.
 *        - Pass 2 (victim puppet, §S2-5 sweep): FULL sweep across
 *          every rail-row tile from the depot through station B's
 *          last tile (12 tiles) plus both industries. Each sign
 *          labels its outcome. CAN-DO outcomes remove the tile under
 *          the sign; train-occupied tiles refuse with
 *          ERR_VEHICLE_IN_THE_WAY (the §S2-5 corner case that Phase 4
 *          will exercise via sacrificial-crash).
 *      User watches signs accumulate from the GUI. Idles forever.
 *
 * The probe matrix is the same logic the headless scripted-tests run
 * (testing/scenarios/s2.1_phase2a_*.nut + s2.1_phase2b1_*.nut); the
 * standalone GS is a visual mirror, not a regression check.
 */
require("builder.nut");

class SpikeMain extends GSController {
	constructor() {}

	function Start() {
		GSLog.Info("[spike] SpikeGS standalone start; waiting for first company");

		local c0 = -1;
		for (local i = 0; i < 300 && c0 == -1; i++) {
			for (local c = 0; c < 15; c++) {
				if (GSCompany.ResolveCompanyID(c) != GSCompany.COMPANY_INVALID) {
					c0 = c;
					break;
				}
			}
			if (c0 == -1) this.Sleep(74);
		}
		if (c0 == -1) {
			GSLog.Error("[spike] no company appeared within 30s; idling");
			while (true) this.Sleep(74000);
		}

		// Look for a second company over a shorter window. If absent
		// we stay in fixture-only mode.
		local c1 = -1;
		for (local i = 0; i < 200 && c1 == -1; i++) {
			for (local c = 0; c < 15; c++) {
				if (c == c0) continue;
				if (GSCompany.ResolveCompanyID(c) != GSCompany.COMPANY_INVALID) {
					c1 = c;
					break;
				}
			}
			if (c1 == -1) this.Sleep(74);
		}

		local probe_mode = (c1 != -1);
		GSLog.Info("[spike] c0=" + c0 + " c1=" + c1 +
		           " probe_mode=" + (probe_mode ? "YES" : "NO"));

		// In BOTH modes auto-start the train. Probe mode used to park
		// the train in the depot (so headless scenarios isolated tile-
		// class verdicts from "vehicle in the way" refusals), but for
		// the standalone OBSERVATION path the player wants to see the
		// train depart and travel before demolition fires (and to see
		// the §S2-5 corner case where a train-occupied tile refuses).
		// The headless regression scenarios still pass auto_start=false
		// explicitly via their `SpikeBuilder(victim, t, false)` call.
		local b = SpikeBuilder(c0, null, true);
		if (!b.BuildAll()) {
			GSLog.Error("[spike] BuildAll failed; see prior log lines; idling");
			while (true) this.Sleep(74000);
		}

		if (probe_mode) {
			this._RunProbeMatrix(b, c0, c1);
		} else {
			GSLog.Info("[spike] fixture-only mode; train running; idling");
		}

		while (true) this.Sleep(74000);
	}

	// --- probe-matrix driver -------------------------------------------

	function _RunProbeMatrix(b, victim, conqueror) {
		GSLog.Info("[spike] entering probe matrix; victim=" + victim +
		           " conqueror=" + conqueror);

		// Extend fixture with a signal + waypoint, same as
		// s2.1_phase2b1_signal_waypoint_probes.nut. Anchor-relative
		// since the auto-locate refactor (2026-06-14).
		{
			local cm = GSCompanyMode(victim);
			GSRail.BuildSignal(b.signal_tile, b.signal_front,
				GSRail.SIGNALTYPE_NORMAL);
			GSRail.BuildRailWaypoint(b.waypoint_tile);
		}

		// Wait for the train to depart the depot AND clear the depot
		// region so the player sees motion before demolition fires.
		// IsStoppedInDepot flips false on the first tick after the
		// loco starts moving; the extra Sleep gives the train time to
		// traverse a few tiles so it's visually "out on the rails".
		GSLog.Info("[spike] waiting for train to leave depot");
		for (local i = 0; i < 400; i++) {
			if (!GSVehicle.IsStoppedInDepot(b.loco)) break;
			this.Sleep(25);
		}
		GSLog.Info("[spike] train left depot; letting it travel before probes");
		this.Sleep(2000);

		// Pass 1: conqueror — one probe per fixture class. Every probe
		// REFUSES (ERR_OWNED_BY_ANOTHER_COMPANY for company-owned
		// infrastructure, ERR_UNKNOWN for the industry-tile lock).
		// Signs stay; nothing is removed.
		this._Probe(conqueror, b.track_middle,     "c_track");
		this._Probe(conqueror, b.station_a_middle, "c_sta_A");
		this._Probe(conqueror, b.station_b_middle, "c_sta_B");
		this._Probe(conqueror, b.signal_tile,      "c_signal");
		this._Probe(conqueror, b.waypoint_tile,    "c_waypt");
		this._Probe(conqueror, b.supplier_tile,    "c_supp");
		this._Probe(conqueror, b.outpost_tile,     "c_outp");
		this._Probe(conqueror, b.depot_tile,       "c_depot");

		// Pass 2: victim — FULL §S2-5 sweep across every rail-row tile
		// the fixture built on, plus the two industries. Walks the
		// entire rail row from the depot (bx-1) through station B's
		// last tile (bx+10) — 12 tiles inclusive — so no rail piece
		// is left untouched. CAN-DO outcomes demolish the tile under
		// the sign; train-occupied tiles refuse with ERR_VEHICLE_IN_THE_WAY
		// (the §S2-5 corner case Phase 4's sacrificial crash addresses).
		this._Probe(victim, b.supplier_tile, "v_supp");
		this._Probe(victim, b.outpost_tile,  "v_outp");

		local rail_y = b.base_y - 4;
		for (local dx = -1; dx <= 10; dx++) {
			local tile = GSMap.GetTileIndex(b.base_x + dx, rail_y);
			local idx = dx + 1;        // 0..11 across the rail row
			this._Probe(victim, tile, "sw" + idx);
		}

		GSLog.Info("[spike] probe matrix + full rail sweep complete; idling");
	}

	function _Probe(puppet, tile, label) {
		local ok;
		{
			local cm = GSCompanyMode(puppet);
			ok = GSTile.DemolishTile(tile);
		}
		local err = GSError.GetLastError();
		local verdict;
		if (ok) {
			verdict = label + " CAN-DO";
		} else {
			// Short form for sign legibility: just the error number,
			// since the err_str (e.g. ERR_OWNED_BY_ANOTHER_COMPANY) is
			// long and overflows the on-map sign render.
			verdict = label + " REF e=" + err;
		}
		GSSign.BuildSign(tile, verdict);
		GSLog.Info("[verdict] " + label + " puppet=" + puppet +
		           " -> " + (ok ? "CAN-DO" : "REFUSED err=" + err));
	}
}
