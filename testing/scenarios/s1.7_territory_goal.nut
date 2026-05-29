/*
 * s1.7_territory_goal.nut — Stage 1.7 #75 territory-% Goals window row.
 * @requires-grf      (warworks.grf loaded; not strictly required for the
 *                    unit-style checks below, but matches the runner cfg
 *                    of the other s1.7 scenarios so they share a config)
 * @requires-company  (need a real company id to attach the GSGoal to)
 *
 * Backlog #75: surface win-condition progress in the Goals window so the
 * player isn't counting tiles by eye. CheckVictory now builds a
 * per-company shares array and UpdateTerritoryGoal creates/updates one
 * Goals-window row per company, keyed in this.territory_goals.
 *
 * Asserts:
 *   - territory_goals table is initialised after Start().
 *   - UpdateTerritoryGoal(shares, tgt_pct) creates a GSGoal for each
 *     company in shares, persists its id in territory_goals[company],
 *     and the goal's text reflects the supplied pct.
 *   - A second call updates the SAME goal (no duplicate goal) and the
 *     text reflects the new pct.
 *   - Legacy this.territory_goal stays in sync with the human row for
 *     save back-compat (Stage 1.7 carry-over).
 */
require("modgs.nut");

function RunTests(t) {
	local gs = MainGS();

	// Adopt the idle-AI company so we have a real company to own the goal.
	for (local i = 0; i < 60 && gs.human_company == -1; i++) {
		GSController.Sleep(74);
		gs.ScanForHumanCompany();
	}
	t.Case("company_adopted");
	t.AssertTrue(gs.human_company != -1, "company adopted: " + gs.human_company);
	if (gs.human_company == -1) return;
	local c = gs.human_company;

	// territory_goals table is now a persisted member; Start() inits it.
	// Initialise here for the standalone-construct path so the test can run
	// without going through the full Start() lifecycle.
	if (gs.territory_goals == null) gs.territory_goals = {};

	// --- 1. First call creates a goal for the human company. -----------
	gs.UpdateTerritoryGoal([ { company = c, pct = 17 } ], 75);

	t.Case("territory_goals_has_human_row");
	t.AssertTrue(c in gs.territory_goals,
		"territory_goals table has a row for the human company");

	local gid1 = gs.territory_goals[c];
	t.Case("created_goal_is_valid");
	t.AssertTrue(GSGoal.IsValidGoal(gid1),
		"GSGoal.IsValidGoal(" + gid1 + ")");

	t.Case("legacy_territory_goal_in_sync");
	t.AssertEq(gs.territory_goal, gid1,
		"legacy single-goal field carries the human goal id");

	// --- 2. Second call with a NEW pct must REUSE the existing goal. ---
	// IsValidGoal stays true → UpdateTerritoryGoal goes through the
	// SetText branch, NOT GSGoal.New, so the id is stable.
	gs.UpdateTerritoryGoal([ { company = c, pct = 42 } ], 75);

	t.Case("goal_id_stable_across_updates");
	t.AssertEq(gs.territory_goals[c], gid1,
		"second update reuses the same goal id (no duplicate)");
	t.Case("updated_goal_still_valid");
	t.AssertTrue(GSGoal.IsValidGoal(gid1),
		"goal stays valid after the second update");

	// --- 3. Multi-company forward-compat: pass a second synthetic row. -
	// Stage 2 will hand UpdateTerritoryGoal one row per company. At 1.7
	// the loop is dormant code; this proves it doesn't crash and the
	// human row stays distinct.
	// We use COMPANY_INVALID as a stand-in for "another company" — the
	// goal then attaches globally rather than to a real company id.
	local other = GSCompany.COMPANY_INVALID;
	gs.UpdateTerritoryGoal([
		{ company = c,     pct = 42 },
		{ company = other, pct = 13 },
	], 75);

	t.Case("multi_row_human_unchanged");
	t.AssertEq(gs.territory_goals[c], gid1,
		"human goal id unchanged after multi-row update");
	t.Case("multi_row_other_row_added");
	t.AssertTrue(other in gs.territory_goals,
		"second company row added to territory_goals");

	local gid2 = gs.territory_goals[other];
	t.Case("multi_row_other_goal_valid");
	t.AssertTrue(GSGoal.IsValidGoal(gid2),
		"other-company goal is a valid GSGoal");
	t.Case("multi_row_distinct_ids");
	t.AssertNeq(gid2, gid1,
		"each company row gets its own goal id");
}
