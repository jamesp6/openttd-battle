/*
 * s1.10_welcome_briefing.nut — welcome briefing surfaces.
 * @requires-grf      (warworks.grf: HQ Construction Site object exists)
 * @requires-company  (idle AI started at game start)
 *
 * Stage 1.10 L5 (Option 1, 2026-06-03): the welcome briefing fires
 * at COMPANY REGISTRATION (not on first HQ sighting). RegisterCompany
 * triggers three surfaces in one shot:
 *   - GSGoal.Question modal (ShowWelcomeFor → GSGoal.Question).
 *   - GLOBAL persistent GSStoryPage ("Warworks Briefing") visible
 *     under the "All companies" tab.
 *   - PER-COMPANY persistent GSStoryPage ("Warworks Briefing") with
 *     the same body, visible under the company's own tab.
 * The HQ-placement reward (Config.hq_placement_reward) is DECOUPLED
 * from this poll — it fires from PollHQRelocationFor when the HQ
 * passes the corner-radius check; see s1.10_hq_placement_rules.nut.
 *
 * Observable side effects this test asserts:
 *   - welcome_nudge_sent[cid] flips to true after first
 *     ScanForCompanies call;
 *   - welcome_story_page > -1 AND IsValidStoryPage (global);
 *   - welcome_story_page_company[cid] > -1 AND IsValidStoryPage
 *     (per-company);
 *   - re-scanning the same company does NOT re-fire (one-shot).
 */
require("modgs.nut");

function _find_hq_spot_near(anchor, radius) {
	local ax = GSMap.GetTileX(anchor);
	local ay = GSMap.GetTileY(anchor);
	for (local r = 0; r <= radius; r++) {
		for (local dx = -r; dx <= r; dx++) {
			for (local dy = -r; dy <= r; dy++) {
				local adx = (dx < 0) ? -dx : dx;
				local ady = (dy < 0) ? -dy : dy;
				if (r > 0 && adx != r && ady != r) continue;
				local x = ax + dx, y = ay + dy;
				if (x < 2 || y < 2) continue;
				local mx = GSMap.GetMapSizeX(), my = GSMap.GetMapSizeY();
				if (x >= mx - 1 || y >= my - 1) continue;
				local tile = GSMap.GetTileIndex(x, y);
				if (!GSMap.IsValidTile(tile)) continue;
				if (!GSTile.IsBuildableRectangle(tile, 2, 2)) continue;
				if (GSTile.GetSlope(tile) != GSTile.SLOPE_FLAT) continue;
				return tile;
			}
		}
	}
	return GSMap.TILE_INVALID;
}

function RunTests(t) {
	local gs = MainGS();
	gs.hq_current_tile             = {};
	gs.hq_relocation               = {};
	gs.company_founding            = {};
	gs.welcome_shown               = {};
	gs.welcome_nudge_sent          = {};
	gs.welcome_story_page          = -1;
	gs.welcome_story_page_company  = {};

	gs.hqcs_object_type = gs.FindHQConstructionType();
	t.Case("object_type_resolved");
	t.AssertTrue(gs.hqcs_object_type != -1, "HQ Construction Site object type present");
	if (gs.hqcs_object_type == -1) return;

	// Adopt the puppet company. RegisterCompany must fire the welcome
	// modal + both story pages + the news nudge in one shot.
	for (local i = 0; i < 60 && gs.human_company == -1; i++) {
		GSController.Sleep(74);
		gs.ScanForCompanies();
	}
	t.Case("company_adopted");
	t.AssertTrue(gs.human_company != -1, "company adopted: " + gs.human_company);
	if (gs.human_company == -1) return;
	local c = gs.human_company;

	// --- Starter cash clamp ----------------------------------------
	local bal_starter = GSCompany.GetBankBalance(c);
	t.Case("starter_cash_set");
	t.AssertEq(bal_starter, Config.starting_cash,
		"balance after ApplyStartingFinances must equal Config.starting_cash");

	// --- Welcome surfaces fire at registration (no HQ needed) -------
	t.Case("welcome_nudge_flag_set");
	t.AssertTrue(c in gs.welcome_nudge_sent,
		"welcome_nudge_sent[c] must be true after RegisterCompany " +
		"(pre-HQ news ticker)");

	t.Case("welcome_shown_flag_set");
	t.AssertTrue(c in gs.welcome_shown,
		"welcome_shown[c] must be true — modal fires at registration, " +
		"not on HQ sighting");

	t.Case("global_story_page_created");
	t.AssertTrue(gs.welcome_story_page != -1 &&
	             GSStoryPage.IsValidStoryPage(gs.welcome_story_page),
		"global Warworks Briefing page must exist (COMPANY_INVALID); got " +
		gs.welcome_story_page);

	t.Case("per_company_story_page_created");
	t.AssertTrue(c in gs.welcome_story_page_company &&
	             GSStoryPage.IsValidStoryPage(gs.welcome_story_page_company[c]),
		"per-company Warworks Briefing page must exist for company " + c);

	t.Case("story_pages_are_distinct");
	t.AssertNeq(gs.welcome_story_page, gs.welcome_story_page_company[c],
		"global and per-company pages must have different ids");

	// --- Idempotency: a second ScanForCompanies must NOT re-fire ---
	gs.ScanForCompanies();
	t.Case("nudge_flag_stays_after_rescan");
	t.AssertTrue(c in gs.welcome_nudge_sent,
		"welcome_nudge_sent stays set after re-scan");
	t.Case("welcome_shown_stays_after_rescan");
	t.AssertTrue(c in gs.welcome_shown,
		"welcome_shown stays set after re-scan");

	// Balance must not move on re-scan — ApplyStartingFinances + the
	// nudge + welcome modal are all first-sight only.
	local bal_after_rescan = GSCompany.GetBankBalance(c);
	t.Case("balance_unchanged_after_rescan");
	t.AssertEq(bal_after_rescan, bal_starter,
		"balance must not change on re-scan (welcome+register are " +
		"first-sight only); got delta " + (bal_after_rescan - bal_starter));
}
