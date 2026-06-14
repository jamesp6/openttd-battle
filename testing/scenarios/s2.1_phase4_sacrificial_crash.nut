/*
 * s2.1_phase4_sacrificial_crash.nut — Stage 2.1 Phase 4.
 * @long
 * @requires-grf
 * @requires-company
 * @requires-spike-builder
 * @seed:17
 * @map:6
 *
 * Source: design/stage2.1_tasks.md Phase 4.
 *
 * Exit criterion (hardened 2026-06-14): the trapped train + sacrificial
 * loco MUST raise a captured GSEvent.ET_VEHICLE_CRASHED whose
 * GetVehicleID() matches one of them. Inferring crash from
 * "vehicle no longer valid" is rejected — a silent SellVehicle
 * fallback (or any other cleanup that just removes the vehicle) would
 * satisfy the weaker check.
 *
 * Mechanism under test (§S2-5 step 3):
 *   1. Trapped train sits on a foreign rail tile (the fixture's main
 *      rail row).
 *   2. Sweep puppets the owner, builds a sacrificial locomotive in
 *      the (already adjacent, this is the fixture's own depot) rail
 *      depot, points it at the rail row, starts it.
 *   3. Sacrificial loco exits depot east-bound, crosses station A,
 *      enters the gap, finds the paused trapped train, head-on collision.
 *   4. Engine raises ET_VEHICLE_CRASHED.
 *
 * The fixture's main train is paused (via StartStopVehicle) once it
 * reaches the gap so the collision point is deterministic — without
 * the pause, the trapped train would auto-reverse on the gap dead end
 * and the meeting point would drift.
 */
require("builder.nut");

function _wait_one_company(max_polls) {
	for (local i = 0; i < max_polls; i++) {
		for (local c = 0; c < 15; c++) {
			if (GSCompany.ResolveCompanyID(c) != GSCompany.COMPANY_INVALID) return c;
		}
		GSController.Sleep(10);
	}
	return -1;
}

function RunTests(t) {
	local victim = _wait_one_company(300);
	t.Case("victim_company");
	t.AssertTrue(victim != -1, "victim company present");
	if (victim == -1) return;

	local b = SpikeBuilder(victim, t, true);   // auto_start = true
	if (!b.BuildAll()) return;

	// --- wait for the original train to clear the depot -----------------
	t.Case("train_departed_depot");
	local departed = false;
	for (local i = 0; i < 400; i++) {
		if (!GSVehicle.IsStoppedInDepot(b.loco)) { departed = true; break; }
		GSController.Sleep(25);
	}
	t.AssertTrue(departed, "loco left depot within 400 polls");
	if (!departed) return;

	// --- wait until trapped train ENTERS STATION B so its tail clears
	// station A. The train is 1 loco + 5 wagons, ≈ 5 tiles long (each
	// vehicle ~6 sub-tiles = ~0.75 tile, total ~4.5 tiles, round up).
	// Tail must be at bx+3 or further to leave station A (bx..bx+2)
	// empty. With train head at bx+8 (station B first tile), tail
	// sits around bx+3 — clear. Poll quickly (Sleep(5)) so the
	// detector doesn't overshoot the brief window before vanilla
	// auto-reverses the trapped train at the terminus.
	local rail_y    = b.base_y - 4;
	local clear_x   = b.base_x + 8;
	t.Case("train_entered_station_b");
	local in_gap = false;
	for (local i = 0; i < 8000; i++) {
		local tile = GSVehicle.GetLocation(b.loco);
		local tx = GSMap.GetTileX(tile), ty = GSMap.GetTileY(tile);
		if (ty == rail_y && tx >= clear_x) {
			in_gap = true; break;
		}
		GSController.Sleep(5);
	}
	t.AssertTrue(in_gap,
		"trapped train head reached station B (>= bx+8 = " + clear_x + ")");
	if (!in_gap) return;

	// --- DO NOT pause the trapped train (un-pausing lets sacrificial
	// physically move; pausing kept it glued to the depot, see
	// design/stage2.1_notes.md Phase 4 finding). Both trains will
	// physically move but the signal-free rail row is a single block
	// and they alternate one-at-a-time. The hack below (per playtest
	// guidance 2026-06-14) breaks that:
	//   1. Place a signal at b.signal_tile to split the rail row into
	//      block A (depot + station A + bx+3) and block B (bx+4 ..
	//      station B). Sacrificial in block A can advance until
	//      signal RED; trapped in block B keeps moving.
	//   2. Build + start sacrificial; let it advance to the signal.
	//   3. REMOVE the signal. Block A and block B merge into one
	//      block already occupied by BOTH trains. Engine collision
	//      logic fires → ET_VEHICLE_CRASHED.
	local trapped_tile = GSVehicle.GetLocation(b.loco);
	GSLog.Info("[phase4] trapped train at tile=" +
	           GSMap.GetTileX(trapped_tile) + "," +
	           GSMap.GetTileY(trapped_tile) + " (NOT paused)");

	// --- place divider signal (block A / block B split) -----------------
	// Signal sits on the first gap tile (bx+3) facing east into bx+4.
	// SIGNALTYPE_NORMAL_TWOWAY so both directions see aspect (trapped
	// reserved block B from the east; sacrificial approaches from
	// block A — we want the signal RED for any direction). Distinct
	// from b.signal_tile / b.signal_front (which were flipped per
	// playtest to face west); Phase 4 needs an east-facing one-way
	// boundary, so we use our own coordinates.
	local div_tile  = GSMap.GetTileIndex(b.base_x + 3, b.base_y - 4);
	local div_front = GSMap.GetTileIndex(b.base_x + 4, b.base_y - 4);
	local signal_ok;
	{
		local cm = GSCompanyMode(victim);
		signal_ok = GSRail.BuildSignal(div_tile, div_front,
			GSRail.SIGNALTYPE_NORMAL_TWOWAY);
	}
	GSController.Sleep(5);
	t.Case("divider_signal_built");
	t.AssertTrue(signal_ok,
		"placed block-divider signal at (bx+3): err=" +
		GSError.GetLastError() + " (" + GSError.GetLastErrorString() + ")");
	if (!signal_ok) return;

	// --- build sacrificial loco in existing rail depot ------------------
	local sacrificial = -1;
	local loco_engine = -1;
	foreach (e, _ in GSEngineList(GSVehicle.VT_RAIL)) {
		if (!GSEngine.IsBuildable(e)) continue;
		if (GSEngine.IsWagon(e)) continue;
		if (GSEngine.HasPowerOnRail(e, b.railtype)) { loco_engine = e; break; }
	}
	t.Case("sacrificial_engine_resolved");
	t.AssertTrue(loco_engine != -1, "found a buildable rail loco engine");
	if (loco_engine == -1) return;

	{
		local cm = GSCompanyMode(victim);
		sacrificial = GSVehicle.BuildVehicle(b.depot_tile, loco_engine);
	}
	GSController.Sleep(10);   // let BuildVehicle commit before reading state
	t.Case("sacrificial_built");
	t.AssertTrue(GSVehicle.IsValidVehicle(sacrificial),
		"sacrificial loco built in depot: id=" + sacrificial +
		" err=" + GSError.GetLastError() + " (" + GSError.GetLastErrorString() + ")");
	if (!GSVehicle.IsValidVehicle(sacrificial)) return;

	// --- attach a single wagon to sacrificial loco. Hypothesis: a
	// solo loco can build fine but vanilla rail movement may treat it
	// as "no train" for departure (verified empirically — the earlier
	// no-wagon variant left the loco glued to the depot tile despite
	// IsStoppedInDepot reporting false). One wagon makes it a "real"
	// train. Refit doesn't matter — the loco is going to crash.
	local sac_wagon_engine = -1;
	foreach (e, _ in GSEngineList(GSVehicle.VT_RAIL)) {
		if (!GSEngine.IsBuildable(e)) continue;
		if (!GSEngine.IsWagon(e)) continue;
		if (GSEngine.CanRunOnRail(e, b.railtype)) { sac_wagon_engine = e; break; }
	}
	if (sac_wagon_engine != -1) {
		local sac_wagon;
		{
			local cm = GSCompanyMode(victim);
			sac_wagon = GSVehicle.BuildVehicle(b.depot_tile, sac_wagon_engine);
			GSController.Sleep(5);
			if (GSVehicle.IsValidVehicle(sac_wagon)) {
				GSVehicle.MoveWagon(sac_wagon, 0, sacrificial, 0);
			}
		}
		GSController.Sleep(10);
	}

	// --- order sacrificial to station B so it heads east into the gap ---
	local order_ok;
	{
		local cm = GSCompanyMode(victim);
		order_ok = GSOrder.AppendOrder(sacrificial, b.station_b, GSOrder.OF_NONE);
	}
	GSController.Sleep(10);   // let the order DoCommand commit
	t.Case("sacrificial_order_wired");
	t.AssertTrue(order_ok,
		"appended order to station B: err=" + GSError.GetLastError() +
		" wagons=" + GSVehicle.GetNumWagons(sacrificial));

	// --- start sacrificial. Drains existing event queue first so we
	// don't catch a stale crash event from earlier in the game.
	while (GSEventController.IsEventWaiting()) {
		GSEventController.GetNextEvent();
	}
	local start_ok;
	{
		local cm = GSCompanyMode(victim);
		start_ok = GSVehicle.StartStopVehicle(sacrificial);
	}
	GSController.Sleep(10);
	t.Case("sacrificial_started");
	t.AssertTrue(start_ok, "sacrificial loco started; order_count=" +
		GSOrder.GetOrderCount(sacrificial));

	// --- poll for ET_VEHICLE_CRASHED -----------------------------------
	// Phase A: wait for sacrificial to leave the depot AND reach (or
	// nearly reach) the divider signal at bx+3. Block A holds the
	// reservation while sacrificial advances within it; block B is
	// reserved by trapped.
	// Phase B: REMOVE the divider signal. Blocks merge. Engine
	// re-evaluates reservations — both trains now occupy a single
	// merged block. Collision detection fires → ET_VEHICLE_CRASHED.
	// Phase C: keep polling for the event so the harness can assert.
	t.Case("crash_event_captured");
	local crashed   = false;
	local crashed_ids = [];
	local signal_removed = false;
	GSLog.Info("[phase4] sacrificial IsStoppedInDepot right after start = " +
	           GSVehicle.IsStoppedInDepot(sacrificial));
	for (local i = 0; i < 4000 && !crashed; i++) {
		while (GSEventController.IsEventWaiting()) {
			local e = GSEventController.GetNextEvent();
			if (e == null) break;
			if (e.GetEventType() == GSEvent.ET_VEHICLE_CRASHED) {
				local crash = GSEventVehicleCrashed.Convert(e);
				local vid = crash.GetVehicleID();
				crashed_ids.append(vid);
				GSLog.Info("[crash] ET_VEHICLE_CRASHED vid=" + vid +
				           " (trapped=" + b.loco + " sacrificial=" + sacrificial + ")");
				if (vid == b.loco || vid == sacrificial) {
					crashed = true;
				}
			}
		}

		// Phase B trigger: once sacrificial has physically left the
		// depot tile (its location no longer equals depot_tile) AND
		// has advanced into block A toward the signal, remove the
		// signal. Generous check: sac_x >= bx+0 (station A entry).
		if (!signal_removed) {
			local sac_tile = GSVehicle.GetLocation(sacrificial);
			local sac_x = GSMap.GetTileX(sac_tile);
			local sac_y = GSMap.GetTileY(sac_tile);
			if (sac_y == rail_y && sac_x >= b.base_x) {
				GSLog.Info("[phase4] sacrificial at (" + sac_x + "," +
				           sac_y + "); removing divider signal");
				local removed;
				{
					local cm = GSCompanyMode(victim);
					removed = GSRail.RemoveSignal(div_tile, div_front);
				}
				GSLog.Info("[phase4] RemoveSignal -> " + removed +
				           " err=" + GSError.GetLastError());
				signal_removed = true;
			}
		}

		if (i % 200 == 0) {
			local sac_tile = GSVehicle.GetLocation(sacrificial);
			local trap_tile = GSVehicle.GetLocation(b.loco);
			GSLog.Info("[phase4] poll=" + i +
			           " sac_tile=(" + GSMap.GetTileX(sac_tile) + "," +
			           GSMap.GetTileY(sac_tile) + ")" +
			           " sig_removed=" + signal_removed +
			           " trap_tile=(" + GSMap.GetTileX(trap_tile) + "," +
			           GSMap.GetTileY(trap_tile) + ")");
		}
		if (!crashed) GSController.Sleep(25);
	}
	t.AssertTrue(crashed,
		"captured ET_VEHICLE_CRASHED for trapped or sacrificial vehicle; " +
		"events seen=" + crashed_ids.len() +
		" sig_removed=" + signal_removed +
		" (trapped=" + b.loco + " sacrificial=" + sacrificial + ")");
}
