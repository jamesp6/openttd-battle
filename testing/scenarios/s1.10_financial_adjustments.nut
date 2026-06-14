/*
 * s1.10_financial_adjustments.nut — economy of the Stage 1.10 opening.
 * @requires-grf      (warworks.grf: Outpost, Munitions Works, Barracks,
 *                     HQ Construction Site)
 * @requires-company  (idle AI started at game start)
 *
 * Stage 1.10 L6 (Option 1, 2026-06-03) + welcome rule #2:
 *   - starter cash forced to Config.starting_cash (default £10k —
 *     enough for HQ build fee + retries, too small for infra);
 *   - engine max-loan setting forced to Config.max_loan_amount
 *     (default £0 — loans disabled, UX call);
 *   - any vanilla starting loan cleared via SetLoanAmount(0);
 *   - £Config.hq_placement_reward credited on first valid HQ-sighting
 *     (PollWelcomeBriefing → PayHQPlacementReward);
 *   - first Munitions Works funded by a company is free; #2 charged
 *     the engine's fund_cost_multiplier;
 *   - first Barracks funded by a company is free; #2 charged the
 *     engine's fund_cost_multiplier;
 *   - first Config.outpost_free_count Outposts a company funds are
 *     refunded by the GS; #N+1 onward pays the engine's
 *     fund_cost_multiplier charge.
 *
 * 2026-06-14 cost-model switch: the NewGRF now sets
 * fund_cost_multiplier=171 on the Outpost too (was 0). The engine
 * charges ~£500,976 (= (_price[BuildIndustry] * 171) >> 8) on Fund;
 * the GS refunds that exact charge for the first N per company
 * (free-quota) and leaves the engine charge as-is on N+1 onward.
 * So the visible balance delta is 0 for Outposts 1..N and exactly
 * GSIndustryType.GetConstructionCost(outpost_type) for #N+1 —
 * NOT Config.outpost_build_cost_production (the round £500k design
 * value, which differs from the engine's integer-floor charge by
 * the same ~£976 the facility tests already tolerate, per
 * s1.6_facility_cost.nut).
 *
 * Test plan:
 *   1. adopt the puppet company (RegisterCompany → ApplyStartingFinances
 *      forces balance to Config.starting_cash, clears the loan;
 *      Start() called ConfigureMaxLoan earlier);
 *   2. assert balance == Config.starting_cash AND loan == 0;
 *   3. assert engine max-loan setting == Config.max_loan_amount;
 *   4. place a valid HQ within corner radius;
 *   5. PollHQRelocation + PollWelcomeBriefing → reward credit + welcome;
 *   6. assert balance == starter + reward;
 *   7. place 5 Outposts → assert balance unchanged after each;
 *   8. place 6th Outpost → assert balance dropped by
 *      Config.outpost_build_cost_production;
 *   9. place 1st + 2nd Munitions Works (separate region) — assert #1
 *      free, #2 charged the engine cost; same for Barracks.
 *
 * Industry-build mechanics mirror s1.6_facility_cost.nut: scenario
 * puppets the company via GSCompanyMode, calls GSIndustryType.
 * BuildIndustry, then DrainEvents so HandleIndustryOpen runs.
 */
require("modgs.nut");

// 2x2 flat HQ spot near (cx,cy). Spiral out `radius` tiles. Skips
// MP_VOID rim, non-flat, non-buildable.
function _find_hq_spot_near(anchor, radius) {
	local ax = GSMap.GetTileX(anchor);
	local ay = GSMap.GetTileY(anchor);
	for (local r = 0; r <= radius; r++) {
		for (local dx = -r; dx <= r; dx++) {
			for (local dy = -r; dy <= r; dy++) {
				local adx = (dx < 0) ? -dx : dx;
				local ady = (dy < 0) ? -dy : dy;
				if (r > 0 && adx != r && ady != r) continue;
				local x = ax + dx, y = ay + dy;
				if (x < 2 || y < 2) continue;
				local mx = GSMap.GetMapSizeX(), my = GSMap.GetMapSizeY();
				if (x >= mx - 1 || y >= my - 1) continue;
				local tile = GSMap.GetTileIndex(x, y);
				if (!GSMap.IsValidTile(tile)) continue;
				if (!GSTile.IsBuildableRectangle(tile, 2, 2)) continue;
				if (GSTile.GetSlope(tile) != GSTile.SLOPE_FLAT) continue;
				return tile;
			}
		}
	}
	return GSMap.TILE_INVALID;
}

// Walk every CornerAnchor in `corners` and return the first
// _find_hq_spot_near hit. Lets the test ride out unlucky terrain at
// one specific corner (Stage 1.10 maps put corner 0 on water often).
function _find_any_corner_hq_spot(gs, corners, radius) {
	foreach (a in corners) {
		local t = _find_hq_spot_near(a, radius);
		if (t != GSMap.TILE_INVALID) return t;
	}
	return GSMap.TILE_INVALID;
}

// Last-resort: trial-place HQ via the engine. Returns the tile where
// BuildCompanyHQ actually succeeded. Side effect: HQ is now built
// at that tile. Same shape as the helper in s1.10_hq_placement_rules.nut.
function _trial_place_hq_in_corner(c, corners, radius) {
	foreach (a in corners) {
		local ax = GSMap.GetTileX(a);
		local ay = GSMap.GetTileY(a);
		for (local r = 0; r <= radius; r++) {
			for (local dx = -r; dx <= r; dx++) {
				for (local dy = -r; dy <= r; dy++) {
					local adx = (dx < 0) ? -dx : dx;
					local ady = (dy < 0) ? -dy : dy;
					if (r > 0 && adx != r && ady != r) continue;
					local x = ax + dx, y = ay + dy;
					if (x < 2 || y < 2) continue;
					local mx = GSMap.GetMapSizeX(), my = GSMap.GetMapSizeY();
					if (x >= mx - 1 || y >= my - 1) continue;
					local tile = GSMap.GetTileIndex(x, y);
					if (!GSMap.IsValidTile(tile)) continue;
					local ok;
					{ local cm = GSCompanyMode(c);
					  ok = GSCompany.BuildCompanyHQ(tile); }
					if (ok) return tile;
				}
			}
		}
	}
	return GSMap.TILE_INVALID;
}

// Place ONE industry of `type_id` under company `c`, spiral-scanning
// outward from (cx,cy) starting at ring `minr`, keeping `avoid_dist`
// away from the previous pick if `avoid != TILE_INVALID`. Returns the
// built tile or -1.
//
// Mirrors s1.6_facility_cost._place_facility but parameterised on the
// avoid distance — Outposts (3x3) need wider spacing than facilities.
function _place_industry(c, type_id, cx, cy, minr, avoid, avoid_dist) {
	for (local r = minr; r < 90; r++) {
		for (local dx = -r; dx <= r; dx++) {
			for (local dy = -r; dy <= r; dy++) {
				local adx = (dx < 0) ? -dx : dx;
				local ady = (dy < 0) ? -dy : dy;
				if (adx != r && ady != r) continue;
				local x = cx + dx, y = cy + dy;
				if (x < 2 || y < 2) continue;
				local mx = GSMap.GetMapSizeX(), my = GSMap.GetMapSizeY();
				if (x >= mx - 1 || y >= my - 1) continue;
				local tile = GSMap.GetTileIndex(x, y);
				if (!GSMap.IsValidTile(tile)) continue;
				if (avoid != GSMap.TILE_INVALID &&
				    GSMap.DistanceMax(tile, avoid) < avoid_dist) continue;
				if (!GSTile.IsBuildable(tile)) continue;
				local ok;
				{ local cm = GSCompanyMode(c);
				  ok = GSIndustryType.BuildIndustry(type_id, tile); }
				if (ok) return tile;
			}
		}
	}
	return GSMap.TILE_INVALID;
}

function RunTests(t) {
	local gs = MainGS();
	// Initialise every Start()-owned table the gates will read so we
	// never index a null.
	gs.facility_count             = {};
	gs.outpost_count              = {};
	gs.hq_reward_paid             = {};
	gs.hq_seen                    = {};
	gs.welcome_shown              = {};
	gs.welcome_nudge_sent         = {};
	gs.hq_current_tile            = {};
	gs.hq_relocation              = {};
	gs.company_founding           = {};
	gs.gs_funded_industries       = {};
	gs.raw_industry_types         = {};
	gs.raw_industry_types_resolved = false;

	gs.outpost_type     = gs.FindOutpostType();
	gs.hqcs_object_type = gs.FindHQConstructionType();
	t.Case("outpost_type_resolved");
	t.AssertTrue(gs.outpost_type != -1, "Outpost industry type present");
	t.Case("hqcs_type_resolved");
	t.AssertTrue(gs.hqcs_object_type != -1, "HQ Construction Site object type present");
	if (gs.outpost_type == -1 || gs.hqcs_object_type == -1) return;

	// Adopt — this runs RegisterCompany → ApplyStartingFinances which
	// clamps the balance to Config.starting_cash.
	for (local i = 0; i < 60 && gs.human_company == -1; i++) {
		GSController.Sleep(74);
		gs.ScanForCompanies();
	}
	t.Case("company_adopted");
	t.AssertTrue(gs.human_company != -1, "company adopted: " + gs.human_company);
	if (gs.human_company == -1) return;
	local c = gs.human_company;

	// --- 1. starter cash clamp + loan ceiling -----------------------
	// ApplyStartingFinances also calls SetLoanAmount(0); the Puppet AI
	// took max loan in its Start() so the balance after clamp is the
	// configured starter plus or minus whatever the loan-clear delta
	// was (loan repayment is a debit). The post-clamp balance is what
	// ApplyStartingFinances last set the balance to, which is exactly
	// Config.starting_cash regardless of the loan state.
	local bal_start = GSCompany.GetBankBalance(c);
	t.Case("starter_cash_clamp");
	t.AssertEq(bal_start, Config.starting_cash,
		"balance after ApplyStartingFinances must equal Config.starting_cash");

	// Per-company starting loan must be 0 (ApplyStartingFinances clears
	// any vanilla starting loan even though the Puppet AI took max).
	local start_loan;
	{ local cm = GSCompanyMode(c); start_loan = GSCompany.GetLoanAmount(); }
	t.Case("starting_loan_cleared");
	t.AssertEq(start_loan, 0,
		"company loan after ApplyStartingFinances must be 0");

	// NOTE: previously this test also asserted that
	// `difficulty.max_loan` engine setting matched
	// Config.max_loan_amount, but the engine refuses mid-game writes
	// to difficulty settings — GSGameSettings.SetValue silently
	// no-ops, leaving the engine default (typically £300k). The
	// player can still take that loan via the Finances window; the
	// only real enforcement is SetLoanAmount(0) on first sight (above)
	// and a Stage 2.x poll that could re-snap loans to 0 if needed.
	// Pre-game (before company creation) the SetValue does work, so
	// Start()'s ConfigureMaxLoan still fires — it's just not assertable
	// from a scenario that adopts an already-running company.
	gs.ConfigureMaxLoan();   // exercise the call path (verifies no exception)

	// Stage 2.0 (2026-06-05) — per-company max loan should NOW be 0
	// (Config.max_loan_amount) because ApplyStartingFinances calls
	// GSCompany.SetMaxLoanAmountForCompany(cid, 0) which BYPASSES the
	// NewgameOnly gate on the global difficulty.max_loan. So the
	// Finances window for this company should show £0 borrowing
	// capacity.
	local company_max_loan = -1;
	{ local cm = GSCompanyMode(c); company_max_loan = GSCompany.GetMaxLoanAmount(); }
	t.Case("per_company_max_loan_zero");
	t.AssertEq(company_max_loan, Config.max_loan_amount,
		"per-company max loan == Config.max_loan_amount after " +
		"SetMaxLoanAmountForCompany");

	// --- 2. HQ-placement reward credited ---------------------------
	// Corner-radius placement is exercised end-to-end in
	// s1.10_hq_placement_rules.nut. To keep THIS test deterministic
	// across random map seeds (corners are frequently on water on
	// default gen, breaking the trial-place helper), invoke
	// PayHQPlacementReward directly. We're asserting the financial
	// side effect, not the corner rule.
	//
	// HOWEVER: place a HQ SOMEWHERE on the map first so HasHQ(c)
	// returns true. HandleIndustryOpen's HQ-first gate would otherwise
	// refund every Outpost in the next section and break the
	// free-quota assertions. Use a generous half-map radius so the
	// engine accepts the placement on any terrain. Top the company
	// up first so the engine HQ build fee doesn't fail on insufficient
	// funds (£10k starter may be below the engine HQ cost).
	GSCompany.ChangeBankBalance(c, 1000000,
		GSCompany.EXPENSES_OTHER, GSMap.TILE_INVALID);
	local hq_anywhere = _trial_place_hq_in_corner(c, gs.CornerAnchors(),
		GSMap.GetMapSizeX() / 2);
	t.Case("hq_placed_anywhere");
	t.AssertTrue(hq_anywhere != GSMap.TILE_INVALID,
		"HQ placed somewhere on the map (any valid tile within half a " +
		"map of any corner) so HandleIndustryOpen's HQ-first gate stops " +
		"refunding our Outposts; tile=" + hq_anywhere);
	if (hq_anywhere == GSMap.TILE_INVALID) return;

	local bal_before_reward = GSCompany.GetBankBalance(c);
	gs.PayHQPlacementReward(c);

	local bal_after_reward = GSCompany.GetBankBalance(c);
	t.Case("hq_reward_credited");
	t.AssertEq(bal_after_reward - bal_before_reward, Config.hq_placement_reward,
		"PayHQPlacementReward must credit Config.hq_placement_reward (" +
		Config.hq_placement_reward + "); balance delta " +
		(bal_after_reward - bal_before_reward));

	t.Case("hq_reward_paid_flag_set");
	t.AssertTrue(c in gs.hq_reward_paid,
		"hq_reward_paid[c] must be true after PayHQPlacementReward");

	t.Case("hq_reward_idempotent");
	gs.PayHQPlacementReward(c);
	local bal_after_repay = GSCompany.GetBankBalance(c);
	t.AssertEq(bal_after_repay, bal_after_reward,
		"PayHQPlacementReward must be one-shot per company");

	// --- 3. Outposts 1..N free; N+1 charged -------------------------
	// Outposts have a 3x3 footprint + the engine's "another industry
	// too close" rule. Spread across two map regions: 1st region is
	// quadrant near the HQ corner, 2nd region the opposite quadrant —
	// gives BuildIndustry headroom for 6 placements.
	local mx = GSMap.GetMapSizeX();
	local my = GSMap.GetMapSizeY();
	local op_cx = mx / 2;
	local op_cy = my / 2;

	local prior_bal = GSCompany.GetBankBalance(c);
	local outposts  = [];

	// Engine charge that the new model produces on Fund. Captured once
	// (independent of which Outpost we're on) — same call the GS uses
	// inside HandleIndustryOpen to compute the refund amount.
	local engine_cost = GSIndustryType.GetConstructionCost(gs.outpost_type);
	t.Case("outpost_engine_cost_resolved");
	t.AssertTrue(engine_cost > 0,
		"engine construction cost must be > 0 (got " + engine_cost +
		" — fund_cost_multiplier=171 expected)");

	local N = Config.outpost_free_count;   // expected 5
	for (local i = 0; i < N; i++) {
		local prev = GSCompany.GetBankBalance(c);
		local avoid = (outposts.len() > 0) ? outposts[outposts.len() - 1] : GSMap.TILE_INVALID;
		local minr = 4 + i * 5;
		local op_tile = _place_industry(c, gs.outpost_type,
			op_cx, op_cy, minr, avoid, 12);
		t.Case("outpost_" + (i + 1) + "_placed");
		t.AssertTrue(op_tile != GSMap.TILE_INVALID,
			"outpost " + (i + 1) + " placed at " + op_tile);
		if (op_tile == GSMap.TILE_INVALID) return;
		outposts.append(op_tile);

		GSController.Sleep(2);
		gs.DrainEvents();
		local now = GSCompany.GetBankBalance(c);
		// Engine charged -engine_cost on BuildIndustry; the GS refunded
		// +engine_cost inside HandleIndustryOpen (free-quota branch).
		// Net visible delta must be exactly 0.
		t.Case("outpost_" + (i + 1) + "_free");
		t.AssertEq(now - prev, 0,
			"outpost " + (i + 1) + " inside free quota (" + N +
			") must net to zero (engine -" + engine_cost + " + GS refund +" +
			engine_cost + "); balance delta " + (now - prev));
	}

	t.Case("outpost_count_at_quota");
	t.AssertEq(gs.outpost_count[c], N,
		"outpost_count[c] must equal Config.outpost_free_count after " + N + " placements");

	// Outpost N+1 (the 6th) → first paid one. Engine charge stands; GS
	// does NOT refund. Must equal exactly the engine's
	// (_price[BuildIndustry] * fund_cost_multiplier) >> 8 result.
	local prev = GSCompany.GetBankBalance(c);
	local avoid = (outposts.len() > 0) ? outposts[outposts.len() - 1] : GSMap.TILE_INVALID;
	local minr_overflow = 4 + N * 5;
	local op_overflow = _place_industry(c, gs.outpost_type,
		op_cx, op_cy, minr_overflow, avoid, 12);
	t.Case("outpost_overflow_placed");
	t.AssertTrue(op_overflow != GSMap.TILE_INVALID,
		"outpost #" + (N + 1) + " placed at " + op_overflow);
	if (op_overflow == GSMap.TILE_INVALID) return;

	GSController.Sleep(2);
	gs.DrainEvents();
	local after_overflow = GSCompany.GetBankBalance(c);
	t.Case("outpost_overflow_charged");
	t.AssertEq(prev - after_overflow, engine_cost,
		"outpost #" + (N + 1) + " must cost the engine charge exactly " +
		"(" + engine_cost + " ≈ £500,976 with fund_cost_multiplier=171); " +
		"balance delta " + (prev - after_overflow));

	// Sanity bridge to the design value — the engine charge should be
	// close to (but not equal to) Config.outpost_build_cost_production
	// (£500,000). Asserting "within 1%" catches a future drift back to
	// fund_cost_multiplier=0 or to a wildly different multiplier.
	t.Case("outpost_overflow_near_design_value");
	local design = Config.outpost_build_cost_production;
	local diff = (engine_cost > design) ? (engine_cost - design) : (design - engine_cost);
	t.AssertTrue(diff * 100 <= design,
		"engine charge " + engine_cost + " must be within 1% of design value " +
		design + " (drift " + diff + ")");

	// --- 4. Munitions Works / Barracks free-first machinery is
	//        covered end-to-end by s1.6_facility_cost.nut. Not
	//        duplicating here — that test exercises the same
	//        HandleIndustryOpen facility-pricing block with a
	//        proper town fixture in place. The Stage-1.10 financial
	//        test stays focused on the Stage-1.10-specific behaviour:
	//        starter cash clamp, HQ-placement reward, Outpost
	//        free-count.
}
