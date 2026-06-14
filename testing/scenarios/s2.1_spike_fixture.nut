/*
 * s2.1_spike_fixture.nut — Stage 2.1 Phase 1 fixture green-build test.
 * @long
 * @requires-grf
 * @requires-company
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.1_tasks.md Phase 1; spec in
 * design/stage2.1_spike_plan_draft.md.
 *
 * Drives `SpikeBuilder.BuildAll()` against the idle-AI company, then
 * asserts the canonical fixture materialised AND the train completed
 * at least one delivery cycle (supplier shipped MATE last month).
 *
 * @seed:17 + @map:6 locked 2026-06-14 after a 1..30 seed sweep on the
 * openttd-test VM. ottd-test reads the header and pins -G accordingly.
 *
 * If this scenario fails on a future engine bump, the failing step
 * is logged via SpikeBuilder._step + the harness Case() name (e.g.
 * "supplier_built", "rail_built"). Bump @seed:N and re-run.
 */
require("builder.nut");

function _wait_first_company(max_polls) {
	for (local i = 0; i < max_polls; i++) {
		for (local c = 0; c < 15; c++) {
			if (GSCompany.ResolveCompanyID(c) != GSCompany.COMPANY_INVALID) return c;
		}
		GSController.Sleep(10);
	}
	return -1;
}

function _absmonth() {
	local d = GSDate.GetCurrentDate();
	return GSDate.GetYear(d) * 12 + GSDate.GetMonth(d);
}

function RunTests(t) {
	local c = _wait_first_company(300);
	t.Case("idle_ai_company");
	t.AssertTrue(c != -1, "idle-AI company present");
	if (c == -1) return;

	// BuildAll() opens its own harness cases (`types_resolved`,
	// `supplier_built`, `outpost_built`, `rail_built`,
	// `train_built`, `orders_wired`, `train_started`). HQ is NOT
	// in the fixture (see builder.nut header; collides with rail row).
	local b = SpikeBuilder(c, t);
	local built = b.BuildAll();
	if (!built) {
		// First failing step already emitted FAIL via _step. Bail
		// before the orbit-poll burns more wall clock.
		return;
	}

	// --- Post-build geometry sanity ----------------------------------
	t.Case("supplier_at_24_34");
	t.AssertEq(b.supplier_tile, GSMap.GetTileIndex(24, 34), null);

	t.Case("outpost_at_32_34");
	t.AssertEq(b.outpost_tile, GSMap.GetTileIndex(32, 34), null);

	t.Case("station_a_at_24_30");
	t.AssertEq(b.station_a, GSMap.GetTileIndex(24, 30), null);

	t.Case("station_b_at_32_30");
	t.AssertEq(b.station_b, GSMap.GetTileIndex(32, 30), null);

	t.Case("depot_at_23_30");
	t.AssertEq(b.depot_tile, GSMap.GetTileIndex(23, 30), null);

	t.Case("train_shape");
	// GSVehicle.GetNumWagons reports total parts INCLUDING the loco
	// (verified empirically 2026-06-14 on seed 17). Loco + 5 wagons = 6.
	t.AssertEq(GSVehicle.GetNumWagons(b.loco), 6,
		"loco + 5 wagons (GetNumWagons counts the loco)");

	t.Case("loco_orders_count");
	t.AssertEq(GSOrder.GetOrderCount(b.loco), 2, "two orders: A=load, B=unload+noload");

	// --- Orbit verification ------------------------------------------
	// Wait up to ~30 game-months for the supplier to ship any MATE.
	// Steam-loco-on-vanilla-1950-rail moves slowly; loaded + return
	// orbit ≈ 2-3 months on this 64x64 fixture. Poll by absolute
	// month and break on first non-zero GetLastMonthTransported.
	local supplier_id = -1;
	foreach (i, _ in GSIndustryList()) {
		if (GSIndustry.GetIndustryType(i) == b.supplier_type) {
			supplier_id = i; break;
		}
	}
	t.Case("supplier_id_resolved");
	t.AssertTrue(supplier_id != -1, "supplier industry id resolved");
	if (supplier_id == -1) return;

	local started_month = _absmonth();
	local shipped = 0;
	local months_waited = 0;
	for (local i = 0; i < 600 && shipped == 0 && months_waited < 30; i++) {
		GSController.Sleep(200);
		local now = _absmonth();
		if (now == started_month) continue;
		months_waited = now - started_month;
		shipped = GSIndustry.GetLastMonthTransported(supplier_id, b.mate_cargo);
	}
	t.Case("supplier_shipped_mate");
	t.AssertTrue(shipped > 0,
		"supplier shipped MATE within 30 months; got " + shipped +
		" after " + months_waited + " months");
}
