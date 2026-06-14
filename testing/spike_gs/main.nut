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
 *      Builds the fixture under the FIRST company found (train parked,
 *      auto_start=false), extends with a signal at (27,30) and a
 *      waypoint at (30,30), then runs the §S2-5 cross-company demolition
 *      probe matrix against every fixture tile class. Each probe drops
 *      a `GSSign.BuildSign` on the probed tile with a one-line verdict
 *      (`c=...` for conqueror puppet, `v=...` for victim puppet). User
 *      watches signs accumulate from the GUI. Idles forever after.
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

		// In probe mode the train must stay in the depot so the rail
		// row is empty when probed (matches the headless scenarios).
		// In fixture-only mode auto-start so the player sees movement.
		local b = SpikeBuilder(c0, null, !probe_mode);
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
		// s2.1_phase2b1_signal_waypoint_probes.nut.
		local signal_tile   = GSMap.GetTileIndex(27, 30);
		local signal_front  = GSMap.GetTileIndex(28, 30);
		local waypoint_tile = GSMap.GetTileIndex(30, 30);
		{
			local cm = GSCompanyMode(victim);
			GSRail.BuildSignal(signal_tile, signal_front,
				GSRail.SIGNALTYPE_NORMAL);
			GSRail.BuildRailWaypoint(waypoint_tile);
		}

		local track_tile    = GSMap.GetTileIndex(29, 30);
		local stationA_mid  = GSMap.GetTileIndex(25, 30);
		local stationB_mid  = GSMap.GetTileIndex(33, 30);

		// Pass 1: conqueror — intact fixture (no CAN-DO outcome will
		// remove anything, so signs paint a clean before/after).
		this._Probe(conqueror, track_tile,    "c_track");
		this._Probe(conqueror, stationA_mid,  "c_sta_A");
		this._Probe(conqueror, stationB_mid,  "c_sta_B");
		this._Probe(conqueror, signal_tile,   "c_signal");
		this._Probe(conqueror, waypoint_tile, "c_waypt");
		this._Probe(conqueror, b.supplier_tile, "c_supp");
		this._Probe(conqueror, b.outpost_tile,  "c_outp");
		this._Probe(conqueror, b.depot_tile,    "c_depot");

		// Pass 2: victim (§S2-5 mechanic). CAN-DO outcomes will remove
		// the probed tile — the sign stays on the resulting clear
		// ground / wreckage with the verdict frozen in.
		this._Probe(victim, b.supplier_tile, "v_supp");
		this._Probe(victim, b.outpost_tile,  "v_outp");
		this._Probe(victim, b.depot_tile,    "v_depot");
		this._Probe(victim, stationA_mid,    "v_sta_A");
		this._Probe(victim, stationB_mid,    "v_sta_B");
		this._Probe(victim, track_tile,      "v_track");
		this._Probe(victim, signal_tile,     "v_signal");
		this._Probe(victim, waypoint_tile,   "v_waypt");

		GSLog.Info("[spike] probe matrix complete; idling");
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
