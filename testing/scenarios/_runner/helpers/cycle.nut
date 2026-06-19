/*
 * cycle.nut — canonical RunMonthCycle helper shared across scenarios.
 *
 * Why it exists: prior to 2026-06-13, every territory test (s2.0_
 * territory_grace_boundary_retention, s2.0_dummy_grace_boundary_
 * retention, s2.0_grace_marker_count_long_horizon, s2.0_real_marker_
 * capture, s2.0_territory_retain_and_flip, s2.0_territory_sticky_
 * while_alive, etc.) re-implemented its own `_run_month_cycle(gs,
 * in_grace)` helper. Every copy stopped after ApplyBoundaryByOwner.
 * None drove ScanAndDemolish — the post-grace demolition path. So
 * when ScanAndDemolish silently demolished sticky-retained territory
 * (it walked the single-bool BuildClaimMatrix output and ignored
 * ownership_matrix), no test failed. The user caught it in real play
 * instead (backlog #100, 2026-06-12). BuildClaimMatrix was then
 * deleted 2026-06-13 so ownership_matrix is the single master record;
 * this helper drives ScanAndDemolish, which now reads it directly.
 *
 * Fix: ONE helper that mirrors ProcessMonthEnd's post-bootstrap
 * branch. Every territory/marker test calls this. Any future drift
 * between production ProcessMonthEnd and the test pipeline must be
 * reflected here — making the contract obvious in one place.
 *
 * Returns the `outposts` dict produced by GatherOutposts so callers
 * can inspect per-Outpost state (radius, stockpile, etc.).
 */

// Mirrors lifecycle.nut MainGS::ProcessMonthEnd (the post-bootstrap
// branch). Any change to that block MUST be reflected here. The
// off-topic steps (HQ relocation poll, HQ-enemy-territory loss check,
// victory check, raw-production pin, training dummy top-up, damage-
// text sync, label-sign sync) are deliberately skipped — territory
// tests don't care about them and pulling them in would couple every
// test to every Stage 1.x feature.
function RunMonthCycle(gs, in_grace) {
    // Defensive: SyncSigns + ScanAndDemolish + downstream code reads
    // several persisted dicts that MainGS leaves as `null` until
    // Start() runs. Tests that instantiate MainGS() directly skip
    // Start() and only init the dicts they explicitly touch, so any
    // additional dict the helper now reads must be guarded here.
    // Mirrors the `if (... == null) ... = {}` block in main.nut::Start.
    if (gs.outpost_signs              == null) gs.outpost_signs              = {};
    if (gs.outpost_warned             == null) gs.outpost_warned             = {};
    if (gs.outpost_dmg_dealt_lm       == null) gs.outpost_dmg_dealt_lm       = {};
    if (gs.outpost_dmg_received_lm    == null) gs.outpost_dmg_received_lm    = {};
    if (gs.outpost_mate_in            == null) gs.outpost_mate_in            = {};
    if (gs.outpost_owner              == null) gs.outpost_owner              = {};
    if (gs.outpost_offense_component  == null) gs.outpost_offense_component  = {};
    if (gs.outpost_troops_last_month  == null) gs.outpost_troops_last_month  = {};
    if (gs.ownership_matrix           == null) gs.ownership_matrix           = {};
    if (gs.boundary_signs             == null) gs.boundary_signs             = {};
    if (gs.boundary_signs_owner       == null) gs.boundary_signs_owner       = {};
    if (gs.pending_removal            == null) gs.pending_removal            = {};
    if (gs.prev_marked_for_demolition == null) gs.prev_marked_for_demolition = {};
    // Stage 2.2 Phase 3 — audit dict; tests that inspect outpost_audit
    // after the cycle assume it is at least an empty dict.
    if (gs.outpost_audit              == null) gs.outpost_audit              = {};

    // Step 1: gather Outposts + per-Outpost state machine.
    local outposts = gs.GatherOutposts(in_grace);
    gs.PollOutpostMateDeliveries(outposts);

    // Step 2: pulse pipeline (post-grace only) + post-pulse radius
    // recompute.
    if (!in_grace) {
        gs.RunPulsePipeline(outposts);
        gs.RecomputeOutpostRadii(outposts, in_grace);
    }

    // Step 3: per-Outpost outpost_signs transitions (newly_empty /
    // newly_stocked / unchanged). Mutates outpost_signs +
    // outpost_warned; territory tests can inspect those after.
    gs.SyncSigns(outposts, in_grace);

    // Step 4: M2 multi-company ownership matrix (the master record).
    // The pre-2026-06-13 single-bool BuildClaimMatrix is gone; every
    // territory query (HQ-relocation, victory, ScanAndDemolish, etc.)
    // now consults ownership_matrix directly.
    local per_tile = gs.BuildPerCompanyClaims(outposts);
    // Mirror lifecycle.nut ProcessMonthEnd: exclude owners whose
    // engine company id is no longer valid (bankrupt / removed) so
    // sticky-while-active fails for them on the next pass.
    local active_owners = {};
    foreach (op in outposts.list) {
        local own = gs.OutpostOwner(op.id);
        if (own == -1) continue;
        if (GSCompany.ResolveCompanyID(own) == GSCompany.COMPANY_INVALID) continue;
        active_owners[own] <- true;
    }
    // Stage 2.2 Phase 3 — snapshot pre-M2 OutpostOwner for capture
    // detection. Mirrors lifecycle.nut::ProcessMonthEnd.
    local pre_tx_owner = gs.SnapshotOutpostOwners(outposts);

    gs.ownership_matrix = gs.ApplyM2Transitions(per_tile, gs.ownership_matrix,
                                                active_owners);

    // Stage 2.2 Phase 3 — capture detection runs in the same place
    // ProcessMonthEnd has it. Tests inspecting outpost_audit after
    // RunMonthCycle see the updated capture_count + last_capture_tick.
    gs.DetectAndRecordCaptures(outposts, pre_tx_owner);

    // Step 6: boundary markers from per-tile owner.
    local boundary_owners = gs.ComputeBoundaryByOwner(gs.ownership_matrix);
    gs.ApplyBoundaryByOwner(boundary_owners);

    // Stage 2.3a — foreign-infrastructure sweep. The production
    // ProcessMonthEnd calls this just after ApplyBoundaryByOwner /
    // CheckHQEnemyTerritoryLoss; mirroring that order here so
    // scenarios driving the helper exercise the sweep alongside the
    // territory pipeline. (Per-company grace skip is internal to
    // ProcessForeignInfraSweep — callers pass no in_grace flag.)
    gs.ProcessForeignInfraSweep();

    // Step 7: ScanAndDemolish was removed 2026-06-13 (user directive:
    // player infrastructure in neutral territory must NOT be cleared).
    // No demolition pass. Rails/stations on lost-territory tiles
    // persist — only the ownership_matrix flip + boundary marker
    // shrink signal the territory loss.

    return outposts;
}
