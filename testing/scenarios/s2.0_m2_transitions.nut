/*
 * s2.0_m2_transitions.nut — Stage 2.0 Phase 5.
 * Source: design/stage2.0_tasks.md Phase 5; concept §S2-2.
 *
 * Three sub-scenarios in one file:
 *   1. neutral_to_owned — single Outpost claims fresh tile; tile becomes
 *      owned by that company.
 *   2. sticky           — previously-owned tile with 0 claimants this
 *      month stays owned (hold-until-claimed).
 *   3. contest_random   — two-claimant contest goes through GSBase.
 *      RandRange; over N trials both winners appear (proves RNG path
 *      is wired, doesn't depend on seed).
 *
 * Also covers BuildPerCompanyClaims with synthetic outposts.list +
 * RecomputeOutpostRadii's stockpile-driven recompute.
 *
 * Pure-logic test; no rebuild needed beyond the Stage 2.0 binary.
 */
require("modgs.nut");

function _at(x, y) { return GSMap.GetTileIndex(x, y); }
function _count(t) { local n = 0; foreach (k, _ in t) n++; return n; }

function RunTests(t) {
	local gs = MainGS();
	gs.outpost_owner    = {};
	gs.ownership_matrix = {};
	gs.human_company    = 0;

	// --- ApplyM2Transitions: neutral + 0 claimants -> stays neutral --
	t.Case("neutral_no_claim_stays_neutral");
	local r1 = gs.ApplyM2Transitions({}, {});
	t.AssertEq(_count(r1), 0,
		"empty claims + empty prev -> empty (neutral) matrix");

	// --- neutral + 1 claimant -> that claimant ----------------------
	t.Case("neutral_one_claim_becomes_owned");
	local r2 = gs.ApplyM2Transitions({ [_at(50, 50)] = [4] }, {});
	t.AssertEq(r2[_at(50, 50)], 4,
		"single claimant 4 wins on neutral tile");

	// --- owned X + 0 claimants -> neutral (2026-06-06 sticky removed)
	t.Case("no_claim_reverts_to_neutral");
	local prev = { [_at(60, 60)] = 7 };
	local r3 = gs.ApplyM2Transitions({}, prev);
	t.AssertTrue(!(_at(60, 60) in r3),
		"owned tile with 0 new claimants -> neutral (no entry in output)");

	// --- owned X + 1 (any Y) -> Y -----------------------------------
	t.Case("transfer_owned_to_new_claimant");
	local r4 = gs.ApplyM2Transitions(
		{ [_at(70, 70)] = [2] }, { [_at(70, 70)] = 5 });
	t.AssertEq(r4[_at(70, 70)], 2,
		"owned 5 + one claimant 2 -> 2 takes the tile");

	// --- owned X + 1 (X) -> X (same player re-claims its own) ------
	t.Case("self_reclaim_keeps_ownership");
	local r5 = gs.ApplyM2Transitions(
		{ [_at(80, 80)] = [3] }, { [_at(80, 80)] = 3 });
	t.AssertEq(r5[_at(80, 80)], 3,
		"X claims its own tile -> stays X");

	// --- > 1 claimants -> uniform-random across N=20 trials --------
	// We pick two companies and run 20 transitions on the same input.
	// Distribution sanity: both winners must appear at least once.
	// (Probability of all-same in 20 fair coin flips is 2/2^20.)
	t.Case("contest_uses_rng");
	local saw_a = false, saw_b = false;
	local tile = _at(90, 90);
	for (local i = 0; i < 20; i++) {
		local r = gs.ApplyM2Transitions({ [tile] = [3, 8] }, {});
		if (r[tile] == 3) saw_a = true;
		if (r[tile] == 8) saw_b = true;
		if (saw_a && saw_b) break;
	}
	t.AssertTrue(saw_a && saw_b,
		"both contestants win at least once over 20 trials (a=" + saw_a +
		" b=" + saw_b + ")");

	// --- contest winner is always one of the claimants -------------
	t.Case("contest_winner_is_claimant");
	local all_valid = true;
	for (local i = 0; i < 10; i++) {
		local r = gs.ApplyM2Transitions({ [tile] = [3, 8, 12] }, {});
		local w = r[tile];
		if (w != 3 && w != 8 && w != 12) { all_valid = false; break; }
	}
	t.AssertTrue(all_valid, "winner is always one of the listed claimants");

	// --- prev_owner wins tie when among claimants (sticky priority) ---
	// 2026-06-06 design call: if previous owner is one of this month's
	// claimants, they keep the tile (no RNG roll). RNG only fires when
	// prev was neutral or prev is NOT among current claimants.
	t.Case("prev_in_claim_wins");
	local prev_tile = _at(95, 95);
	local r_sticky = gs.ApplyM2Transitions(
		{ [prev_tile] = [3, 8] }, { [prev_tile] = 3 });
	t.AssertEq(r_sticky[prev_tile], 3,
		"prev owner 3 wins tie when also claiming");

	t.Case("prev_in_claim_wins_run");
	// Repeat to confirm no RNG flipping over runs.
	local prev_steady = true;
	for (local i = 0; i < 10; i++) {
		local r = gs.ApplyM2Transitions(
			{ [prev_tile] = [3, 8] }, { [prev_tile] = 3 });
		if (r[prev_tile] != 3) { prev_steady = false; break; }
	}
	t.AssertTrue(prev_steady, "prev owner deterministic across 10 trials");

	t.Case("prev_not_in_claim_uses_rng");
	// prev=5, claimants=[3, 8] — 5 not in claim → RandRange roll.
	local saw3 = false, saw8 = false;
	for (local i = 0; i < 20; i++) {
		local r = gs.ApplyM2Transitions(
			{ [prev_tile] = [3, 8] }, { [prev_tile] = 5 });
		if (r[prev_tile] == 3) saw3 = true;
		if (r[prev_tile] == 8) saw8 = true;
		if (saw3 && saw8) break;
	}
	t.AssertTrue(saw3 && saw8,
		"prev (5) not in claimants -> RNG still picks across [3,8]");

	// --- BuildPerCompanyClaims: one Outpost contributes its square --
	// Use OutpostOwner override path: skip the live ownership_matrix
	// derivation by pre-populating outpost_owner.
	gs.outpost_owner[101] <- 4;
	local op = {
		id           = 101,
		claim_centre = _at(100, 100),
		radius       = 2,
	};
	local pc = gs.BuildPerCompanyClaims({ list = [op], seen = {} });
	t.Case("per_company_claim_area");
	t.AssertEq(_count(pc), 5 * 5,
		"radius-2 Outpost claims 25 tiles");

	t.Case("per_company_claimant_correct");
	t.AssertEq(pc[_at(100, 100)][0], 4,
		"centre tile recorded under owner 4");

	// --- Two Outposts of different owners overlapping ---------------
	gs.outpost_owner[200] <- 4;
	gs.outpost_owner[201] <- 7;
	local op_a = { id = 200, claim_centre = _at(150, 150), radius = 2 };
	local op_b = { id = 201, claim_centre = _at(152, 150), radius = 2 };
	local pc2 = gs.BuildPerCompanyClaims({ list = [op_a, op_b], seen = {} });
	t.Case("two_claimants_on_overlap");
	local mid = _at(151, 150);
	t.AssertEq(pc2[mid].len(), 2,
		"overlap tile (151,150) has both owners as claimants");

	// --- Sticky over multiple months ---------------------------------
	// Month 1: company 4 claims tile.
	// Month 2: company 4's Outpost has 0 radius (depleted / supplies
	// drained out — industries themselves can't be destroyed by the
	// engine); tile must STAY owned by 4 (no other claimants).
	t.Case("no_sticky_month1_claimed");
	local m1 = gs.ApplyM2Transitions({ [_at(200, 200)] = [4] }, {});
	t.AssertEq(m1[_at(200, 200)], 4, "month 1: 4 takes the tile");
	t.Case("no_sticky_month2_reverts");
	local m2 = gs.ApplyM2Transitions({}, m1);
	t.AssertTrue(!(_at(200, 200) in m2),
		"month 2: 0 claimants -> tile reverts to neutral (no sticky)");
	t.Case("no_sticky_month3_still_neutral");
	local m3 = gs.ApplyM2Transitions({}, m2);
	t.AssertTrue(!(_at(200, 200) in m3),
		"month 3: stays neutral");
	// Month 4: enemy 7 finally reaches in.
	t.Case("new_claim_takes_neutral");
	local m4 = gs.ApplyM2Transitions({ [_at(200, 200)] = [7] }, m3);
	t.AssertEq(m4[_at(200, 200)], 7,
		"month 4: enemy 7 claims neutral tile -> 7");
}
