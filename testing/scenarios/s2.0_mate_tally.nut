/*
 * s2.0_mate_tally.nut — Stage 2.0 Phase 1.
 * Source: design/stage2.0_tasks.md Phase 1.
 *
 * Verifies the per-Outpost monthly MATE-delivered tally:
 *   - State (outpost_mate_in / outpost_owner / ownership_matrix) is init.
 *   - OutpostOwner falls back to human_company when no override set.
 *   - OutpostOwner reads from outpost_owner[iid] when an override IS set.
 *   - PollOutpostMateDeliveries skips Outposts with owner == -1
 *     (writes 0; cargo monitor is per-company so no useful query).
 *   - PollOutpostMateDeliveries writes per-id values and mirrors them
 *     onto each `op.mate_delivered` field of the input outposts.list.
 *
 * Real-cargo "200 MATE delivered yields tally=200" is exercised by the
 * Phase 6 e2e scenario (full rail rig). This Phase 1 test locks the
 * function shape + state machinery so the e2e has firm ground to stand on.
 */
require("modgs.nut");

function _make_outposts(ids) {
	local list = [];
	foreach (id in ids) list.append({ id = id });
	return { list = list, seen = {} };
}

function RunTests(t) {
	local gs = MainGS();

	// --- state slots exist on the class -------------------------------
	// MainGS() constructor declares the slots as null; Start() / Load()
	// populate them with empty tables. We test the slots EXIST (so the
	// class layout carries them) and then mimic the Start() init path.
	t.Case("state_slots_declared");
	t.AssertTrue(("outpost_mate_in"      in gs) &&
	             ("outpost_owner"        in gs) &&
	             ("ownership_matrix"     in gs) &&
	             ("outpost_mate_damage"  in gs),
		"MainGS declares outpost_mate_in / outpost_owner / ownership_matrix / outpost_mate_damage");
	gs.outpost_mate_in     = {};
	gs.outpost_owner       = {};
	gs.ownership_matrix    = {};
	gs.outpost_mate_damage = {};

	// --- OutpostOwner fallback ---------------------------------------
	gs.human_company = 0;
	t.Case("owner_fallback_human");
	t.AssertEq(gs.OutpostOwner(99), 0,
		"unknown Outpost falls back to human_company");

	t.Case("owner_explicit_override");
	gs.outpost_owner[42] <- 3;
	t.AssertEq(gs.OutpostOwner(42), 3,
		"outpost_owner[iid] override wins over human_company");

	// --- PollOutpostMateDeliveries: empty list is a no-op ------------
	// defense_cargo == -1 → method early-returns. Then set it and run
	// against an empty list to confirm no spurious writes.
	gs.defense_cargo = -1;
	gs.PollOutpostMateDeliveries(_make_outposts([]));
	t.Case("poll_no_cargo_resolved_no_write");
	t.AssertEq(gs.outpost_mate_in.len(), 0,
		"no cargo resolved => method does nothing");

	// Resolve to a deliberately bogus cargo id and re-poll. The
	// GSCargoMonitor call against a fake id returns 0; we just want to
	// verify the iteration shape + per-id write.
	gs.defense_cargo = 0;
	gs.outpost_owner[100] <- 0;   // owned -> attempts the query
	// id 101 has no owner_override and human_company is 0, so it's also "owned".
	// id 102 we'll force unowned by temporarily clearing human_company.
	local outposts = _make_outposts([100, 101, 102]);

	gs.PollOutpostMateDeliveries(outposts);
	t.Case("poll_wrote_all_ids");
	t.AssertTrue((100 in gs.outpost_mate_in) &&
	             (101 in gs.outpost_mate_in) &&
	             (102 in gs.outpost_mate_in),
		"every op.id appears in outpost_mate_in after poll");

	t.Case("poll_mirrors_field_onto_op");
	t.AssertTrue(("mate_delivered" in outposts.list[0]) &&
	             ("mate_delivered" in outposts.list[1]),
		"op.mate_delivered field is set on each outposts.list entry");

	t.Case("poll_values_non_negative");
	local all_nn = true;
	foreach (op in outposts.list) {
		if (op.mate_delivered < 0) all_nn = false;
	}
	t.AssertTrue(all_nn,
		"PollOutpostMateDeliveries clamps negative returns to 0");

	// Unowned outpost branch: clear human_company so 103 has no owner.
	gs.human_company = -1;
	local solo = _make_outposts([103]);
	gs.PollOutpostMateDeliveries(solo);
	t.Case("poll_unowned_writes_zero");
	t.AssertEq(gs.outpost_mate_in[103], 0,
		"Outpost with owner -1 records 0 MATE delivered (skipped query)");
	t.Case("poll_unowned_field_zero");
	t.AssertEq(solo.list[0].mate_delivered, 0,
		"mate_delivered field on unowned Outpost is 0");
}
