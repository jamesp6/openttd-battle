/*
 * s1.6_facility_cost.nut — facility build-cost charging.
 * @requires-grf      (warworks.grf: Munitions Works + Barracks industries)
 * @requires-company  (a company to puppet + charge)
 *
 * Concept §11: the first Munitions Works and first Barracks a company
 * funds are free; every subsequent one costs the engine's
 * fund_cost_multiplier charge as-is (~£500,976 at game start, the
 * nearest supported value to £500k from (price * 171) >> 8). Stage 1.7
 * removed the GS true-up to a round design value — manual playtest
 * feedback: do not refund the integer-floor excess.
 *
 * Regression for the single-player "costs 0" bug: that was human_company
 * staying -1 (missed ET_COMPANY_NEW) so the charge guard skipped. Here we
 * adopt the company (scan), then for EACH facility type:
 *   - confirm a valid build location exists before placing;
 *   - place #1 → assert FREE (balance unchanged);
 *   - place #2 → assert the balance dropped by exactly the engine charge
 *               (GSIndustryType.GetConstructionCost), with no refund.
 *
 * The full real path is exercised: GSIndustryType.BuildIndustry (puppeted
 * via GSCompanyMode) → DrainEvents → HandleIndustryOpen charges.
 */
require("modgs.nut");

// Find a tile where `type_id` can actually be built (puppeted as `c`),
// validating buildability BEFORE committing. Returns the built tile or -1.
function _place_facility(gs, c, type_id, cx, cy, minr, avoid) {
	for (local r = minr; r < 70; r++) {
		for (local dx = -r; dx <= r; dx++) {
			for (local dy = -r; dy <= r; dy++) {
				local adx = (dx < 0) ? -dx : dx;
				local ady = (dy < 0) ? -dy : dy;
				if (adx != r && ady != r) continue;
				local x = cx + dx, y = cy + dy;
				if (x < 2 || y < 2) continue;
				local tile = GSMap.GetTileIndex(x, y);
				if (!GSMap.IsValidTile(tile)) continue;
				if (avoid != GSMap.TILE_INVALID && GSMap.DistanceMax(tile, avoid) < 8) continue;
				if (!GSTile.IsBuildable(tile)) continue;          // valid before beginning
				local ok;
				{ local cm = GSCompanyMode(c); ok = GSIndustryType.BuildIndustry(type_id, tile); }
				if (ok) return tile;
			}
		}
	}
	return GSMap.TILE_INVALID;
}

// Place two facilities of `type_id`, draining events after each so
// HandleIndustryOpen runs. Asserts #1 free, #2 costs exactly £500k.
function _check_facility(t, gs, c, type_id, label, cx, cy) {
	t.Case(label + "_type_resolved");
	t.AssertTrue(type_id != -1, label + " industry type present");
	if (type_id == -1) return;

	// #1 — must be free.
	local bal0 = GSCompany.GetBankBalance(c);
	local f1 = _place_facility(gs, c, type_id, cx, cy, 5, GSMap.TILE_INVALID);
	t.Case(label + "_1_location_valid");
	t.AssertTrue(f1 != GSMap.TILE_INVALID, "first " + label + " placed at a valid tile: " + f1);
	if (f1 == GSMap.TILE_INVALID) return;
	GSController.Sleep(74);
	gs.DrainEvents();
	local bal1 = GSCompany.GetBankBalance(c);
	t.Case(label + "_1_free");
	t.AssertTrue(bal0 - bal1 == 0, "first " + label + " free; balance delta=" + (bal0 - bal1));

	// #2 — must cost exactly the engine's fund_cost_multiplier charge.
	// Stage 1.7 retired the GS true-up; what the engine charges is what
	// the player pays (no refund of the integer-floor excess).
	local engine_cost = GSIndustryType.GetConstructionCost(type_id);
	local f2 = _place_facility(gs, c, type_id, cx, cy, 5, f1);
	t.Case(label + "_2_location_valid");
	t.AssertTrue(f2 != GSMap.TILE_INVALID, "second " + label + " placed at a valid tile: " + f2);
	if (f2 == GSMap.TILE_INVALID) return;
	GSController.Sleep(74);
	gs.DrainEvents();
	local bal2 = GSCompany.GetBankBalance(c);
	t.Case(label + "_2_costs_engine_charge");
	t.AssertTrue(bal1 - bal2 == engine_cost,
		"second " + label + " charged exactly " + engine_cost +
		" (engine charge, no true-up); balance delta=" + (bal1 - bal2));
}

function RunTests(t) {
	local gs = MainGS();
	gs.facility_count = {};   // Start() normally inits this

	// Adopt the idle-AI company (mirrors the Start() loop's scan fallback).
	for (local i = 0; i < 60 && gs.human_company == -1; i++) {
		GSController.Sleep(74);
		gs.ScanForHumanCompany();
	}
	t.Case("company_adopted");
	t.AssertTrue(gs.human_company != -1, "company adopted: " + gs.human_company);
	if (gs.human_company == -1) return;
	local c = gs.human_company;

	gs.outpost_type = gs.FindOutpostType();   // HandleIndustryOpen resolves this

	// Stage 1.10 — HandleIndustryOpen has an HQ-first gate that
	// refunds every player-funded industry while HasHQ(c) is false.
	// Place a HQ anywhere (corner-radius is tested elsewhere) so
	// this scenario can exercise its facility-cost contract without
	// the gate intercepting every BuildIndustry call. Top up the
	// company first so the engine HQ build fee doesn't fail.
	GSCompany.ChangeBankBalance(c, 1000000,
		GSCompany.EXPENSES_OTHER, GSMap.TILE_INVALID);
	{
		local cm = GSCompanyMode(c);
		local mx = GSMap.GetMapSizeX(), my = GSMap.GetMapSizeY();
		local placed = false;
		for (local r = 1; r < 60 && !placed; r++) {
			for (local dx = -r; dx <= r && !placed; dx++) {
				for (local dy = -r; dy <= r && !placed; dy++) {
					local adx = (dx < 0) ? -dx : dx;
					local ady = (dy < 0) ? -dy : dy;
					if (adx != r && ady != r) continue;
					local x = mx / 4 + dx, y = my / 4 + dy;
					if (x < 2 || y < 2) continue;
					if (x >= mx - 1 || y >= my - 1) continue;
					local tile = GSMap.GetTileIndex(x, y);
					if (!GSMap.IsValidTile(tile)) continue;
					if (GSCompany.BuildCompanyHQ(tile)) placed = true;
				}
			}
		}
	}

	local mx = GSMap.GetMapSizeX(), my = GSMap.GetMapSizeY();

	// Barracks in one region, Munitions Works in another (keep them apart).
	_check_facility(t, gs, c, gs.FindIndustryTypeByName("Barracks"),
		"barracks", mx / 3, my / 3);
	_check_facility(t, gs, c, gs.FindIndustryTypeByName("Munitions Works"),
		"muniworks", (mx * 2) / 3, (my * 2) / 3);
}
