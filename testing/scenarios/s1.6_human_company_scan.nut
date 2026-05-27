/*
 * s1.6_human_company_scan.nut — human-company adoption fallback.
 * @requires-company  (an idle AI company is started at game start)
 *
 * Regression for the single-player bug: the human company is created
 * before the GS starts, so ET_COMPANY_NEW is never delivered and
 * human_company stays -1 — silently disabling facility charges, the HQ
 * relocation poll, and the territory-loss check.
 *
 * The harness's idle AI is created asynchronously (start_ai), so we poll
 * a few game-days for it to appear — exactly what the real GS Start()
 * loop does (it re-scans every iteration). Once a company exists,
 * ScanForHumanCompany() must adopt it.
 */
require("modgs.nut");

function RunTests(t) {
	local gs = MainGS();

	t.Case("starts_unadopted");
	t.AssertTrue(gs.human_company == -1, "fresh GS has no company yet");

	// Wait for the idle AI company to be created, scanning each tick the
	// way the real loop does. Log raw ResolveCompanyID probes so a
	// deity-visibility problem (vs a timing one) is distinguishable.
	for (local i = 0; i < 60 && gs.human_company == -1; i++) {
		GSController.Sleep(74);   // ~1 game day
		gs.ScanForHumanCompany();
	}

	local probe = "";
	for (local c = GSCompany.COMPANY_FIRST; c < GSCompany.COMPANY_LAST; c++) {
		probe += c + "=>" + GSCompany.ResolveCompanyID(c) + " ";
	}
	GSLog.Info("[scan-test] ResolveCompanyID probe: " + probe);

	t.Case("scan_adopts_company");
	t.AssertTrue(gs.human_company != -1,
		"scan adopted the company; human_company=" + gs.human_company);

	t.Case("founding_date_set");
	t.AssertTrue(gs.founding_date != -1,
		"founding date recorded; founding_date=" + gs.founding_date);
}
