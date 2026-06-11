/*
 * s2.0_no_attacker_no_damage.nut — zero pulses = zero received.
 * @requires-grf
 *
 * Locks: outpost_dmg_received_lm reads 0 for an Outpost when no
 * attacker delivered MATE that month. Also verifies the carry-over
 * case: a defender that received damage last month gets reset to 0
 * this month when no attacker fires.
 *
 * User reported: "My outpost shows damage received. The dummy player
 * is not doing any damage!" — this test pins the absence-of-attacker
 * code path.
 */
require("modgs.nut");

function _at(x, y) { return GSMap.GetTileIndex(x, y); }

function RunTests(t) {
	local gs = MainGS();
	local mate    = gs.FindDefenseCargo();
	local trps    = gs.FindOffenseCargo();
	local op_type = gs.FindOutpostType();
	t.Case("mate"); t.AssertNeq(mate, -1, "MATE present");
	t.Case("op_type"); t.AssertNeq(op_type, -1, "Outpost type present");
	if (mate == -1 || op_type == -1) return;

	gs.outpost_mate_in           = {};
	gs.outpost_owner             = {};
	gs.ownership_matrix          = {};
	gs.outpost_dmg_dealt_lm      = {};
	gs.outpost_dmg_received_lm   = {};
	gs.outpost_offense_component = {};
	gs.outpost_troops_last_month = {};
	gs.defense_cargo             = mate;
	gs.offense_cargo             = trps;
	gs.outpost_type              = op_type;
	gs.human_company             = 0;
	gs.training_dummy_iid        = -1;

	// Two real Outposts so FindNearestEligibleEnemy + GetStockpiledCargo
	// have real targets.
	local cx = GSMap.GetMapSizeX() / 2;
	local cy = GSMap.GetMapSizeY() / 2;
	local anchor_a = gs.NearestLand(_at(cx - 12, cy), 40);
	local anchor_b = gs.NearestLand(_at(cx + 12, cy), 40);
	gs.BuildIndustryNear(op_type, anchor_a, 25);
	gs.BuildIndustryNear(op_type, anchor_b, 25);
	local iids = [];
	foreach (i, _ in GSIndustryList()) {
		if (GSIndustry.GetIndustryType(i) == op_type) iids.append(i);
	}
	iids.sort();
	t.Case("two_outposts"); t.AssertTrue(iids.len() >= 2, "two outposts");
	if (iids.len() < 2) return;
	local id_atk = iids[0];
	local id_def = iids[1];
	gs.outpost_owner[id_atk] <- 0;
	gs.outpost_owner[id_def] <- 1;

	// Pre-seed received_lm[id_def] = 50 to simulate last-month damage.
	gs.outpost_dmg_received_lm[id_def] <- 50;

	// Run pulse pipeline with attacker delivering 0 TRPS (offense
	// fuel). MATE stockpile (alive gate) set positive to isolate
	// the TRPS gate as the reason no pulse fires.
	local synth = { list = [
		{ id = id_atk, claim_centre = gs.OutpostClaimCentre(id_atk),
		  troops_this_month = 0, stockpile = 500 },
		{ id = id_def, claim_centre = gs.OutpostClaimCentre(id_def),
		  troops_this_month = 0, stockpile = 500 },
	], seen = {} };
	gs.RunPulsePipeline(synth);

	t.Case("received_resets_to_zero");
	t.AssertEq(gs.outpost_dmg_received_lm[id_def], 0,
		"defender received_lm resets to 0 when no attacker fired");
	t.Case("dealt_zero");
	t.AssertEq(gs.outpost_dmg_dealt_lm[id_atk], 0,
		"attacker dealt_lm = 0 with zero troops_this_month");
	t.Case("defender_dealt_zero");
	t.AssertEq(gs.outpost_dmg_dealt_lm[id_def], 0,
		"defender dealt_lm = 0 (didn't fire either)");

	// Second iteration: still zero. Catches state-leakage bug.
	gs.RunPulsePipeline(synth);
	t.Case("received_still_zero_second_run");
	t.AssertEq(gs.outpost_dmg_received_lm[id_def], 0,
		"received_lm stays 0 across repeated zero-TRPS months");

	// Alive-gate check: even with TRPS > 0, if MATE stockpile == 0
	// the attacker cannot fire.
	local synth_dead = { list = [
		{ id = id_atk, claim_centre = gs.OutpostClaimCentre(id_atk),
		  troops_this_month = 500, stockpile = 0 },
		{ id = id_def, claim_centre = gs.OutpostClaimCentre(id_def),
		  troops_this_month = 0, stockpile = 500 },
	], seen = {} };
	gs.RunPulsePipeline(synth_dead);
	t.Case("alive_gate_zero_mate_no_fire");
	t.AssertEq(gs.outpost_dmg_dealt_lm[id_atk], 0,
		"attacker with TRPS>0 but MATE stockpile=0 does NOT fire");
}
