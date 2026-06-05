/*
 * s2.0_simultaneous.nut — Stage 2.0 Phase 4 simultaneous damage.
 * @requires-grf
 * Source: design/stage2.0_tasks.md Phase 4.
 *
 * Mod-only refactor (2026-06-05): pulse damage no longer mutates the
 * engine's stockpile. The GS tracks signed damage in
 * outpost_mate_damage[iid] and EffectiveStockpile(iid) returns
 * max(0, engine_stockpile - damage). To seed an Outpost to a known
 * effective value of N without a real cargo flow, set
 * outpost_mate_damage[iid] = -N (giving effective = 0 - (-N) = N).
 *
 * Locks the §S2-4 step-3 invariant: "Apply all pulse damages
 * simultaneously; clamp each defender's stockpile at 0 after summing
 * inbound damages."
 */
require("modgs.nut");

function _at(x, y) { return GSMap.GetTileIndex(x, y); }

function RunTests(t) {
	local gs = MainGS();

	local mate = gs.FindDefenseCargo();
	local op_type = gs.FindOutpostType();
	t.Case("mate_cargo_present");   t.AssertNeq(mate, -1, "MATE cargo present");
	t.Case("outpost_type_present"); t.AssertNeq(op_type, -1, "Outpost type present");
	if (mate == -1 || op_type == -1) return;

	// Mod-state init (constructor leaves these null).
	gs.outpost_mate_in     = {};
	gs.outpost_owner       = {};
	gs.ownership_matrix    = {};
	gs.outpost_mate_damage = {};
	gs.defense_cargo       = mate;
	gs.outpost_type        = op_type;
	gs.human_company       = 0;

	// --- Build two Outposts at known relative positions. -------------
	local cx = GSMap.GetMapSizeX() / 2;
	local cy = GSMap.GetMapSizeY() / 2;
	local anchor_a = gs.NearestLand(_at(cx - 15, cy), 40);
	local anchor_b = gs.NearestLand(_at(cx + 15, cy), 40);
	t.Case("anchors_found");
	t.AssertTrue(anchor_a != GSMap.TILE_INVALID && anchor_b != GSMap.TILE_INVALID,
		"two land anchors east + west of centre");
	if (anchor_a == GSMap.TILE_INVALID || anchor_b == GSMap.TILE_INVALID) return;

	local tile_a = gs.BuildIndustryNear(op_type, anchor_a, 25);
	t.Case("outpost_a_built");
	t.AssertNeq(tile_a, GSMap.TILE_INVALID, "Outpost A placed");
	if (tile_a == GSMap.TILE_INVALID) return;

	local tile_b = gs.BuildIndustryNear(op_type, anchor_b, 25);
	t.Case("outpost_b_built");
	t.AssertNeq(tile_b, GSMap.TILE_INVALID, "Outpost B placed");
	if (tile_b == GSMap.TILE_INVALID) return;

	local iids = [];
	foreach (i, _ in GSIndustryList()) {
		if (GSIndustry.GetIndustryType(i) == op_type) iids.append(i);
	}
	iids.sort();
	t.Case("two_outposts_listed");
	t.AssertTrue(iids.len() >= 2, "at least two Outposts on the map");
	if (iids.len() < 2) return;
	local id_a = iids[0];
	local id_b = iids[1];

	gs.outpost_owner[id_a] <- 0;
	gs.outpost_owner[id_b] <- 1;

	// Seed BOTH to effective=1000 via shadow damage = -1000.
	gs.outpost_mate_damage[id_a] <- -1000;
	gs.outpost_mate_damage[id_b] <- -1000;
	t.Case("seed_a"); t.AssertEq(gs.EffectiveStockpile(id_a), 1000, "A effective = 1000");
	t.Case("seed_b"); t.AssertEq(gs.EffectiveStockpile(id_b), 1000, "B effective = 1000");

	local ca = gs.OutpostClaimCentre(id_a);
	local cb = gs.OutpostClaimCentre(id_b);
	local d = GSMap.DistanceMax(ca, cb);
	t.Case("distance_in_range");
	t.AssertTrue(d > 0 && d <= Config.pulse_auto_range,
		"d=" + d + " within range cap " + Config.pulse_auto_range);

	local synth = { list = [
		{ id = id_a, claim_centre = ca, mate_delivered = 200 },
		{ id = id_b, claim_centre = cb, mate_delivered = 200 },
	], seen = {} };

	gs.RunPulsePipeline(synth);

	local expected_dmg = gs.ComputePulseDamage(200, d);
	local expected_post = 1000 - expected_dmg;
	local post_a = gs.EffectiveStockpile(id_a);
	local post_b = gs.EffectiveStockpile(id_b);

	t.Case("symmetric_drain");
	t.AssertTrue(post_a == post_b,
		"A and B effective stockpiles drop equally (A=" + post_a + " B=" + post_b + ")");

	t.Case("expected_post_value");
	t.AssertEq(post_a, expected_post,
		"post-pulse effective stockpile = 1000 - ComputePulseDamage(200, d=" + d + ")");

	// --- Clamp to 0 on overshoot ------------------------------------
	// Reset damage to seed effective = 30 (damage = -30); fire 200
	// MATE pulses. dmg = min(200*10/d, 100); both will overshoot 30
	// and the EffectiveStockpile must clamp at 0.
	gs.outpost_mate_damage[id_a] = -30;
	gs.outpost_mate_damage[id_b] = -30;
	t.Case("low_seed_a"); t.AssertEq(gs.EffectiveStockpile(id_a), 30, "A re-seeded to 30");
	t.Case("low_seed_b"); t.AssertEq(gs.EffectiveStockpile(id_b), 30, "B re-seeded to 30");

	gs.RunPulsePipeline(synth);

	t.Case("clamp_a_to_zero");
	t.AssertEq(gs.EffectiveStockpile(id_a), 0, "A effective clamps to 0");
	t.Case("clamp_b_to_zero");
	t.AssertEq(gs.EffectiveStockpile(id_b), 0, "B effective clamps to 0");

	// --- Attacker-with-zero-delivery fires nothing ------------------
	gs.outpost_mate_damage[id_a] = -1000;
	gs.outpost_mate_damage[id_b] = -1000;
	local synth2 = { list = [
		{ id = id_a, claim_centre = ca, mate_delivered =   0 },
		{ id = id_b, claim_centre = cb, mate_delivered = 200 },
	], seen = {} };
	gs.RunPulsePipeline(synth2);

	t.Case("a_damaged_by_b_only");
	t.AssertEq(gs.EffectiveStockpile(id_a), expected_post,
		"A took dmg from B");
	t.Case("b_untouched");
	t.AssertEq(gs.EffectiveStockpile(id_b), 1000,
		"B took no damage (A had 0 MATE delivered)");
}
