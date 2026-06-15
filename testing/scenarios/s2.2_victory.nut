/*
 * s2.2_victory.nut — Stage 2.2 Phase 6.
 * @requires-grf
 * @requires-company:2
 *
 * Source: design/stage2.2_tasks.md Phase 6.
 *
 * Real-game multi-company victory check. Runs against a live engine
 * with two puppet companies; synthesises an ownership_matrix that
 * crosses the win threshold for ONE of them; calls CheckVictory and
 * asserts the production code path fires the win for the correct
 * company.
 *
 * The actual AnnounceTileRatioVictory popup goes through GSGoal.Question
 * (or its news fallback) — both are real engine calls that other Stage
 * 1 / 2 tests already exercise (s1.7_territory_goal, s1.6_hq_relocation).
 * The canonical observable here is `gs.victory_achieved`, set to true
 * exactly once when the threshold is crossed.
 *
 * Scenarios:
 *   1. No premature victory: leader is just SHORT of threshold.
 *   2. Single winner: leader crosses; victory_achieved set; winner = A.
 *   3. Idempotent: re-running CheckVictory does NOT re-fire.
 *   4. Tiebreak: two companies tied at-or-above threshold; lowest
 *      company id wins.
 */
require("modgs.nut");

function _at(x, y) { return GSMap.GetTileIndex(x, y); }

function _wait_companies(n, max_polls) {
	for (local i = 0; i < max_polls; i++) {
		local found = [];
		for (local c = 0; c < 15; c++) {
			if (GSCompany.ResolveCompanyID(c) != GSCompany.COMPANY_INVALID) {
				found.append(c);
			}
		}
		if (found.len() >= n) return found;
		GSController.Sleep(10);
	}
	return [];
}

// Subclass to capture the announce + suppress modal/news side effects
// — keeps the test focused on the policy. Production class itself is
// exercised down to AnnounceTileRatioVictory; we override that one
// method to avoid touching GSGoal.Question at every iteration.
class CapGS extends MainGS {
	captures = null;
	function UpdateTerritoryGoal(shares, tgt_pct) {}
	function AnnounceTileRatioVictory(winner_cid, pct) {
		if (this.captures == null) this.captures = [];
		this.captures.append({ winner = winner_cid, pct = pct });
	}
	function AnnounceTimeLimit(winner_cid) {}
}

function _fill_for(gs, owner, n_tiles) {
	local map_x = GSMap.GetMapSizeX();
	for (local i = 0; i < n_tiles; i++) {
		local tx = 1 + (i % (map_x - 2));
		local ty = 1 + (i / (map_x - 2));
		gs.ownership_matrix[_at(tx, ty)] <- owner;
	}
}

function RunTests(t) {
	local gs = CapGS();
	gs.captures = [];
	local companies = _wait_companies(2, 200);
	t.Case("two_companies");
	t.AssertTrue(companies.len() >= 2,
		"two puppet companies required (got " + companies.len() + ")");
	if (companies.len() < 2) return;
	local A = companies[0];
	local B = companies[1];

	gs.ownership_matrix = {};
	gs.company_founding = {
		[A] = GSDate.GetCurrentDate(),
		[B] = GSDate.GetCurrentDate(),
	};
	gs.human_company    = A;
	gs.victory_achieved = false;
	gs.territory_goals  = {};

	local map_x     = GSMap.GetMapSizeX();
	local map_y     = GSMap.GetMapSizeY();
	local buildable = (map_x - 2) * (map_y - 2);
	local target    = Config.victory_tile_ratio;
	local just_below = (target * buildable).tointeger() - 1;
	local just_at    = (target * buildable).tointeger() + 1;

	// --- 1. No premature victory ---------------------------------------
	t.Case("no_premature");
	gs.ownership_matrix = {};
	_fill_for(gs, A, just_below);
	gs.captures = [];
	gs.victory_achieved = false;
	gs.CheckVictory();
	t.AssertEq(gs.captures.len(), 0,
		"no victory fired when leader is below threshold (filled " +
		just_below + "/" + buildable + ")");
	t.AssertTrue(!gs.victory_achieved,
		"victory_achieved stays false short of threshold");

	// --- 2. Single winner crosses threshold ----------------------------
	t.Case("single_winner");
	gs.ownership_matrix = {};
	_fill_for(gs, A, just_at);
	gs.captures = [];
	gs.victory_achieved = false;
	gs.CheckVictory();
	t.AssertEq(gs.captures.len(), 1,
		"victory fired exactly once when A crosses threshold");
	t.AssertEq(gs.captures[0].winner, A,
		"winner is company A");
	t.AssertTrue(gs.victory_achieved,
		"victory_achieved set true on first fire");

	// --- 3. Idempotent re-check ----------------------------------------
	t.Case("idempotent_re_check");
	gs.captures = [];
	gs.CheckVictory();
	t.AssertEq(gs.captures.len(), 0,
		"second CheckVictory does NOT re-fire (guarded by " +
		"victory_achieved)");

	// --- 4. Tiebreak: two over-threshold leaders, lowest id wins -------
	t.Case("tiebreak_lowest_id");
	gs.ownership_matrix = {};
	// Fill A's half from the top, B's half from the bottom — separated
	// regions guarantee distinct tile keys.
	local half_at = (just_at / 2) + 1;
	for (local i = 0; i < half_at; i++) {
		local tx = 1 + (i % (map_x - 2));
		local ty = 1 + (i / (map_x - 2));
		gs.ownership_matrix[_at(tx, ty)] <- A;
	}
	for (local i = 0; i < half_at; i++) {
		local tx = 1 + (i % (map_x - 2));
		local ty = (map_y - 2) - (i / (map_x - 2));
		gs.ownership_matrix[_at(tx, ty)] <- B;
	}
	gs.captures = [];
	gs.victory_achieved = false;
	gs.CheckVictory();
	t.AssertEq(gs.captures.len(), 1,
		"victory fires once when both A and B are above threshold");
	// A and B are arbitrary; the rule is "lowest company id wins tie".
	local expected_winner = (A < B) ? A : B;
	t.AssertEq(gs.captures[0].winner, expected_winner,
		"lowest company id wins tie (A=" + A + ", B=" + B +
		", expected=" + expected_winner + ", got=" + gs.captures[0].winner + ")");
}
