/*
 * s2.2_time_limit.nut — Stage 2.2 Phase 7.
 * @requires-grf
 * @requires-company:2
 *
 * Source: design/stage2.2_tasks.md Phase 7.
 *
 * Real-game time-limit / match-end test. Runs against a live engine
 * with two puppet companies. Pre-dates the GS's `founding_date` so the
 * computed end-of-match (`founding + match_months`) has already passed,
 * synthesises an ownership_matrix that decides the winner, and calls
 * CheckTimeLimit. The end-of-match popup goes through
 * AnnounceTimeLimit -> ShowVictoryPopup -> GSGoal.Question (with a
 * news fallback). The canonical observable is `victory_achieved`; a
 * subclass captures the announce call so we can assert who won.
 *
 * Cases:
 *   1. Clock expired + winner has more tiles than rival -> fires for
 *      the leader. victory_achieved set.
 *   2. Re-call after victory_achieved -> no second fire.
 *   3. Tied tile counts -> lowest company id wins.
 *   4. Clock not yet up (founding_date = today) -> no fire.
 *   5. No founding_date (-1) -> CheckTimeLimit bails safely.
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

class CapGS extends MainGS {
	tl_captures = null;
	function AnnounceTimeLimit(winner_cid) {
		if (this.tl_captures == null) this.tl_captures = [];
		this.tl_captures.append(winner_cid);
	}
}

function RunTests(t) {
	local gs = CapGS();
	gs.tl_captures = [];
	local companies = _wait_companies(2, 200);
	t.Case("two_companies");
	t.AssertTrue(companies.len() >= 2,
		"two puppet companies required (got " + companies.len() + ")");
	if (companies.len() < 2) return;
	local A = companies[0];
	local B = companies[1];

	gs.ownership_matrix = {};
	gs.victory_achieved = false;

	local now = GSDate.GetCurrentDate();
	// Pre-date enough days that DateAddMonths(founding, match_months)
	// lies in the past. match_months * 32 + 10 covers month length
	// variance.
	local past_founding = now - (Config.match_months * 32) - 10;
	gs.founding_date = past_founding;
	gs.company_founding = {
		[A] = past_founding,
		[B] = past_founding,
	};

	// --- 1. Clock expired, B leads -> fires for B ----------------------
	t.Case("fires_at_end_for_leader");
	gs.ownership_matrix = {};
	gs.ownership_matrix[_at(10, 10)] <- A;
	gs.ownership_matrix[_at(11, 10)] <- A;
	gs.ownership_matrix[_at(20, 20)] <- B;
	gs.ownership_matrix[_at(21, 20)] <- B;
	gs.ownership_matrix[_at(22, 20)] <- B;
	gs.tl_captures = [];
	gs.victory_achieved = false;
	gs.CheckTimeLimit();
	t.AssertEq(gs.tl_captures.len(), 1,
		"CheckTimeLimit fires exactly once when clock has expired");
	t.AssertEq(gs.tl_captures[0], B,
		"winner is B (most tiles: B has 3, A has 2)");
	t.AssertTrue(gs.victory_achieved,
		"victory_achieved set true on time-limit fire");

	// --- 2. Re-call after fire -> no second fire -----------------------
	t.Case("guard_no_refire");
	gs.tl_captures = [];
	gs.CheckTimeLimit();
	t.AssertEq(gs.tl_captures.len(), 0,
		"second CheckTimeLimit does NOT re-fire (victory_achieved guard)");

	// --- 3. Tied tile counts -> lowest company id wins -----------------
	t.Case("tiebreak_lowest_id");
	gs.ownership_matrix = {};
	gs.ownership_matrix[_at(30, 30)] <- A;
	gs.ownership_matrix[_at(31, 30)] <- A;
	gs.ownership_matrix[_at(40, 40)] <- B;
	gs.ownership_matrix[_at(41, 40)] <- B;
	gs.tl_captures = [];
	gs.victory_achieved = false;
	gs.CheckTimeLimit();
	t.AssertEq(gs.tl_captures.len(), 1,
		"time-limit fires when clock has expired (post-reset)");
	local expected_winner = (A < B) ? A : B;
	t.AssertEq(gs.tl_captures[0], expected_winner,
		"lowest company id wins tie (A=" + A + ", B=" + B + ")");

	// --- 4. Clock not yet up -> no fire --------------------------------
	t.Case("no_fire_before_end");
	gs.founding_date = now;
	gs.victory_achieved = false;
	gs.tl_captures = [];
	gs.CheckTimeLimit();
	t.AssertEq(gs.tl_captures.len(), 0,
		"freshly-founded match does NOT fire before clock expires");
	t.AssertTrue(!gs.victory_achieved,
		"victory_achieved untouched when clock has not expired");

	// --- 5. No founding date -> bail -----------------------------------
	t.Case("bail_no_founding");
	gs.founding_date = -1;
	gs.victory_achieved = false;
	gs.tl_captures = [];
	gs.CheckTimeLimit();
	t.AssertEq(gs.tl_captures.len(), 0,
		"CheckTimeLimit no-ops when founding_date is -1");
}
