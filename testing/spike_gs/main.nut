/*
 * main.nut — Stage 2.1 spike GS entry point (STANDALONE mode).
 *
 * Loaded only when the operator selects "Warworks Spike (2.1)" in the
 * GS dialog at new-game time. Waits for the IdleTestAI company to
 * appear, puppets it via GSCompanyMode, runs SpikeBuilder.BuildAll()
 * to materialise the canonical fixture, then idles forever so the
 * operator can hand-probe cross-company demolition primitives against
 * a known state.
 *
 * The scripted-test path does NOT load this file — `scenario.nut`
 * acts as the GS in that runner. See `s2.1_spike_fixture.nut`.
 */
require("builder.nut");

class SpikeMain extends GSController {
	constructor() {}

	function Start() {
		GSLog.Info("[spike] SpikeGS standalone start; waiting for company");

		// Wait up to ~30s for the first non-deity company to exist.
		// In standalone mode this should be the IdleTestAI (or the
		// human company if the operator didn't add an AI slot).
		local target = -1;
		for (local i = 0; i < 300 && target == -1; i++) {
			for (local c = 0; c < 15; c++) {
				if (GSCompany.ResolveCompanyID(c) != GSCompany.COMPANY_INVALID) {
					target = c;
					break;
				}
			}
			if (target == -1) this.Sleep(74);
		}

		if (target == -1) {
			GSLog.Error("[spike] no company appeared within 30s; idling");
			while (true) this.Sleep(74000);
		}

		GSLog.Info("[spike] puppeting company " + target);
		local builder = SpikeBuilder(target, null);
		local ok = builder.BuildAll();
		GSLog.Info("[spike] BuildAll() -> " + ok + " (see prior log lines)");

		// Idle forever — the operator drives the probes from the GUI
		// debug console / external scripts. Long sleeps so the GS
		// doesn't burn ticks.
		while (true) this.Sleep(74000);
	}
}
