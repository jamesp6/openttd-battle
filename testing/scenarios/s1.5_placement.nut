/*
 * s1.5_placement.nut — Stage 1.5 industry PLACEMENT test.
 * @requires-grf   (runner loads warworks.grf so the mod industries exist)
 *
 * Unlike the pure-logic s1.5.nut, this runs in a game with the Warworks
 * NewGRF loaded and exercises the real GS placement primitives:
 *   - the mod industry types resolve by name (Munitions Works / Barracks)
 *   - the resolver picks the REAL Munitions Works, NOT the [TEST] cheat
 *     plant (the bug seen on the laptop: GS spawned the cheat article)
 *   - BuildIndustryNear actually lands a Munitions Works, a Barracks and
 *     a raw producer (Coal) on buildable land, of the correct type
 *
 * Builds a handful of industries near map centre (deterministic enough on
 * the 256x256 test map; NearestLand slides off any central water). It does
 * NOT run the full 4-corner RunPostGenSetup — that would issue thousands
 * of BuildIndustry probes and blow the tick budget. The primitives tested
 * here are exactly what the corner pass calls.
 */
require("modgs.nut");

function RunTests(t) {
	local gs = MainGS();

	// Cargoes resolve only if the GRF is loaded — guards the runner wiring.
	gs.defense_cargo = gs.FindDefenseCargo();   // MATE
	gs.offense_cargo = gs.FindOffenseCargo();   // TRPS

	t.Case("mate_cargo_present");
	t.AssertNeq(gs.defense_cargo, -1, "MATE cargo present (warworks.grf loaded)");
	t.Case("trps_cargo_present");
	t.AssertNeq(gs.offense_cargo, -1, "TRPS cargo present");

	// Industry types resolve by name.
	local mw       = gs.FindIndustryTypeByName("Munitions Works");
	local bk       = gs.FindIndustryTypeByName("Barracks");
	local all_supp = gs.FindIndustryTypeByName("[TEST] All Supplies");

	t.Case("muni_type_resolves");
	t.AssertNeq(mw, -1, "Munitions Works industry type exists");
	t.Case("barracks_type_resolves");
	t.AssertNeq(bk, -1, "Barracks industry type exists");

	// Stage 1.8 cleanup: [TEST] Materiel Cheat Plant + [TEST] Troops
	// Cheat Plant were removed (the [TEST] All Supplies plant emits
	// both cargoes now). The old disambiguation test — "MATE-producing
	// name resolver must pick the real Munitions Works, not the cheat
	// plant" — is replaced by "must pick real MW, not the all-supplies
	// plant", same intent, current candidate.
	t.Case("muni_resolver_not_all_supplies");
	t.AssertNeq(mw, all_supp,
	            "name resolver picks the real Munitions Works, not [TEST] All Supplies");

	// Enable raw-industry funding (needed for the Coal producer).
	gs.EnableRawIndustryConstruction();

	// A land anchor near map centre.
	local cx = GSMap.GetMapSizeX() / 2;
	local cy = GSMap.GetMapSizeY() / 2;
	local land = gs.NearestLand(GSMap.GetTileIndex(cx, cy), 60);

	t.Case("found_land_anchor");
	t.AssertTrue(GSTile.IsBuildable(land), "a buildable land anchor exists near centre");

	// Build the Munitions Works and confirm the placed industry is that type.
	if (mw != -1) {
		local mtile = gs.BuildIndustryNear(mw, land, 30);
		t.Case("muni_builds");
		t.AssertNeq(mtile, GSMap.TILE_INVALID, "Munitions Works builds on land");
		if (mtile != GSMap.TILE_INVALID) {
			t.Case("muni_built_is_correct_type");
			local iid = GSIndustry.GetIndustryID(mtile);
			t.AssertEq(GSIndustry.GetIndustryType(iid), mw,
				"built industry at tile is the Munitions Works type");
		}
	}

	// Build a Barracks.
	if (bk != -1) {
		local btile = gs.BuildIndustryNear(bk, land, 30);
		t.Case("barracks_builds");
		t.AssertNeq(btile, GSMap.TILE_INVALID, "Barracks builds on land");
	}

	// Raw coverage: resolve and build a Coal producer.
	local coal = gs.CargoIdByLabel("COAL");
	t.Case("coal_cargo_present");
	t.AssertNeq(coal, -1, "COAL cargo present");
	local coal_type = gs.FindIndustryTypeProducing(coal);
	t.Case("coal_producer_type_found");
	t.AssertNeq(coal_type, -1, "an industry type produces Coal");
	if (coal_type != -1) {
		local ctile = gs.BuildIndustryNear(coal_type, land, 60);
		t.Case("coal_producer_builds");
		t.AssertNeq(ctile, GSMap.TILE_INVALID, "a Coal producer builds on land");
	}
}
