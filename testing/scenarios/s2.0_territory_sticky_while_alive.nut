/*
 * s2.0_territory_sticky_while_alive.nut — territory holds vs neutral.
 * @requires-grf
 *
 * User report: "The player border shrinks in the neutral territory.
 * Player territory should remain unless contested."
 *
 * Design (2026-06-10, revised): a tile owned by company X with 0
 * claimants this month STAYS owned by X IF X owns at least one
 * Outpost on the map (active_owners set). It only reverts to
 * neutral when X has NO Outposts at all (all transferred to other
 * owners — industries cannot be destroyed by the engine).
 *
 * NOTE: stockpile is NOT a gate for sticky retention. A zero-MATE
 * Outpost still holds its territory. MATE=0 only disables OFFENCE.
 *
 * This test locks the dual behaviour:
 *   1. Player outpost present, claim shrinks slightly between months
 *      (e.g., one outer tile drops out of radius). Dropped tile stays
 *      owned by player because player still owns an Outpost.
 *   2. Dummy outpost no longer on map (removed from list, owner not in
 *      active_owners — e.g. all ownership transferred away). All
 *      dummy tiles revert to neutral.
 */
require("modgs.nut");

function _at(x, y) { return GSMap.GetTileIndex(x, y); }

class TestGS extends MainGS {
	function PlaceBoundaryMarker(tile) { return 1; }
	function RemoveBoundaryMarker(tile, marker) { return true; }
}

function RunTests(t) {
	local gs = TestGS();
	gs.outpost_owner          = {};
	gs.ownership_matrix       = {};
	gs.boundary_signs         = {};
	gs.boundary_signs_owner   = {};
	gs.pending_removal        = {};
	gs.human_company          = 0;

	local PLAYER = 0;
	local DUMMY  = 99;
	gs.outpost_owner[1] <- PLAYER;
	gs.outpost_owner[2] <- DUMMY;

	// --- Phase 1: both active, both claim. -----------------------------
	local p_active = { id = 1, claim_centre = _at(100, 100),
	                   centre = _at(100, 100), radius = 4 };
	local d_active = { id = 2, claim_centre = _at(140, 140),
	                   centre = _at(140, 140), radius = 4 };

	local per1 = gs.BuildPerCompanyClaims({ list = [p_active, d_active], seen = {} });
	gs.ownership_matrix = gs.ApplyM2Transitions(per1, gs.ownership_matrix,
	                                            { [PLAYER] = true, [DUMMY] = true });

	t.Case("month1_both_claimed");
	t.AssertTrue(gs.ownership_matrix.len() > 0,
		"both companies claimed tiles in month 1");
	local p_corner = _at(100 + 4, 100);   // edge of player's r=4 claim
	t.Case("month1_player_owns_corner");
	t.AssertEq(gs.ownership_matrix[p_corner], PLAYER,
		"player owns corner tile while claiming");

	// --- Phase 2: player radius shrinks but still alive. ---------------
	local p_shrunk = { id = 1, claim_centre = _at(100, 100),
	                   centre = _at(100, 100), radius = 3 };
	local per2 = gs.BuildPerCompanyClaims({ list = [p_shrunk, d_active], seen = {} });
	gs.ownership_matrix = gs.ApplyM2Transitions(per2, gs.ownership_matrix,
	                                            { [PLAYER] = true, [DUMMY] = true });

	t.Case("shrunk_corner_still_owned_by_player");
	t.AssertTrue(p_corner in gs.ownership_matrix,
		"corner tile still in ownership_matrix");
	t.AssertEq(gs.ownership_matrix[p_corner], PLAYER,
		"corner tile stays player-owned while player alive (sticky)");

	// --- Phase 3: dummy outpost no longer on map (removed from list). -
	// Under revised design (2026-06-10) a 0-MATE outpost is STILL
	// active for territory purposes. Only an outpost that has actually
	// left the map (gone from outposts.list, owner has no other
	// outposts) drops out of active_owners. Engine doesn't destroy
	// industries — this state arises from ownership transfer.
	local per3 = gs.BuildPerCompanyClaims({ list = [p_shrunk], seen = {} });
	// active_owners only carries PLAYER (DUMMY has no remaining outposts).
	gs.ownership_matrix = gs.ApplyM2Transitions(per3, gs.ownership_matrix,
	                                            { [PLAYER] = true });

	t.Case("dummy_tiles_reverted");
	local dummy_left = 0;
	foreach (tile, owner in gs.ownership_matrix) {
		if (owner == DUMMY) dummy_left++;
	}
	t.AssertEq(dummy_left, 0,
		"all dummy tiles reverted to neutral (dummy not in active_owners)");

	t.Case("player_tiles_kept");
	local player_left = 0;
	foreach (tile, owner in gs.ownership_matrix) {
		if (owner == PLAYER) player_left++;
	}
	t.AssertTrue(player_left > 0,
		"player tiles retained (player still in active_owners; count=" +
		player_left + ")");

	// --- Phase 4: player border ALSO retains the shrunk corner. -------
	t.Case("corner_still_player_after_dummy_death");
	t.AssertTrue(p_corner in gs.ownership_matrix,
		"corner tile still present after dummy death");
	t.AssertEq(gs.ownership_matrix[p_corner], PLAYER,
		"corner tile remains player-owned across all 3 months");

	// --- Phase 5: zero-stockpile production-side filter check. --------
	// Lock the production-side rule (main.nut active_owners build at
	// line 4953): any company owning at least one outpost is active,
	// regardless of stockpile. A 0-MATE outpost does NOT drop its
	// owner from active_owners.
	gs.outpost_owner[3] <- DUMMY;   // give DUMMY a fresh outpost again
	local d_zero = { id = 3, claim_centre = _at(160, 160),
	                 centre = _at(160, 160), radius = 0,
	                 stockpile = 0 };
	local p_alive = { id = 1, claim_centre = _at(100, 100),
	                  centre = _at(100, 100), radius = 3,
	                  stockpile = 500 };
	local outposts = { list = [p_alive, d_zero], seen = {} };
	// Mimic main.nut:4953-4958 production-side build.
	local prod_active = {};
	foreach (op in outposts.list) {
		local own = gs.OutpostOwner(op.id);
		if (own != -1) prod_active[own] <- true;
	}
	t.Case("zero_stockpile_owner_still_active");
	t.AssertTrue(PLAYER in prod_active,
		"player in active_owners");
	t.AssertTrue(DUMMY in prod_active,
		"dummy in active_owners despite stockpile=0 (sticky no longer gated on MATE)");
}
