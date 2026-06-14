/*
 * s2.0_border_decay_ttl.nut
 *
 * ApplyBorderDecay weekly tick: tiles in pending_removal with TTL>0
 * get decremented; TTL hitting 0 triggers RemoveBoundaryMarker +
 * delete from boundary_signs + boundary_signs_owner + pending_removal.
 *
 * Engine-free test: TestGS subclasses MainGS and stubs
 * RemoveBoundaryMarker so the test reads state directly from the
 * canonical dicts. No real Auz Fences objects involved.
 *
 * Pins the contract:
 *   - TTL N decrements N times before removal,
 *   - tiles with TTL>0 stay in pending_removal AND in boundary_signs,
 *   - on the call that drives TTL to 0: marker removed, dicts cleaned.
 */
require("modgs.nut");

class TestGS extends MainGS {
    remove_call_count = 0;
    function PlaceBoundaryMarker(tile) { return 1; }
    function RemoveBoundaryMarker(tile, marker) {
        this.remove_call_count = this.remove_call_count + 1;
        return true;
    }
}

function RunTests(t) {
    local gs = TestGS();
    gs.boundary_signs        = {};
    gs.boundary_signs_owner  = {};
    gs.pending_removal       = {};
    gs.human_company         = 0;
    gs.boundary_use_objects  = false;

    // Seed one tile scheduled for fade with TTL=3, owner=0.
    local T = 5000;
    gs.boundary_signs[T]        <- 1;
    gs.boundary_signs_owner[T]  <- 0;
    gs.pending_removal[T]       <- 3;

    // --- Week 1: TTL 3 -> 2 ------------------------------------------
    gs.ApplyBorderDecay();
    t.Case("week1_ttl_decrements");
    t.AssertEq(gs.pending_removal[T], 2,
        "TTL 3 -> 2 after one ApplyBorderDecay call");
    t.Case("week1_marker_intact");
    t.AssertTrue(T in gs.boundary_signs,
        "boundary_signs still has T while TTL>0");
    t.Case("week1_no_remove_call");
    t.AssertEq(gs.remove_call_count, 0, "RemoveBoundaryMarker not yet called");

    // --- Week 2: TTL 2 -> 1 ------------------------------------------
    gs.ApplyBorderDecay();
    t.Case("week2_ttl_decrements");
    t.AssertEq(gs.pending_removal[T], 1,
        "TTL 2 -> 1 after second ApplyBorderDecay");
    t.Case("week2_marker_intact");
    t.AssertTrue(T in gs.boundary_signs, "boundary_signs still has T");

    // --- Week 3: TTL 1 -> 0 → fire removal ---------------------------
    gs.ApplyBorderDecay();
    t.Case("week3_remove_called");
    t.AssertEq(gs.remove_call_count, 1,
        "RemoveBoundaryMarker fired exactly once on TTL=0 tick " +
        "(got " + gs.remove_call_count + ")");
    t.Case("week3_boundary_signs_cleaned");
    t.AssertTrue(!(T in gs.boundary_signs),
        "boundary_signs[T] deleted after removal");
    t.Case("week3_owner_cleaned");
    t.AssertTrue(!(T in gs.boundary_signs_owner),
        "boundary_signs_owner[T] deleted after removal");
    t.Case("week3_pending_removal_cleaned");
    t.AssertTrue(!(T in gs.pending_removal),
        "pending_removal[T] deleted after removal");

    // --- Week 4: extra tick, no-op ----------------------------------
    gs.ApplyBorderDecay();
    t.Case("week4_no_double_remove");
    t.AssertEq(gs.remove_call_count, 1,
        "subsequent ApplyBorderDecay calls do NOT re-fire removal " +
        "for already-cleaned tiles");
}
