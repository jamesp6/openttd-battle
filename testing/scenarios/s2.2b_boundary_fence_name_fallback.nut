/*
 * s2.2b_boundary_fence_name_fallback.nut
 * @requires-grf
 *
 * Backlog #111 — V1.12 port. FindBoundaryFenceType must resolve the
 * 'Border Flag' object by name even when ResolveNewGRFID misses
 * (engine byteswaps the grfid → 0x4A500101 probes 0x0101504A and
 * returns INVALID_OBJECT_TYPE).
 *
 * Strategy: poison Config.border_fence_grfid to a value that cannot
 * match anything, then call FindBoundaryFenceType. The function must
 * still return a valid GSObjectType id via the name-match path. This
 * isolates the fallback from the (buggy) ResolveNewGRFID path.
 *
 * Also exercises the happy path: with the genuine config the lookup
 * must succeed.
 */
require("modgs.nut");

function RunTests(t) {
    local gs = MainGS();

    // --- Sub-test 1: happy path (genuine grfid in config) -----------
    t.Case("happy_path_returns_valid_id");
    local id_a = gs.FindBoundaryFenceType();
    t.AssertTrue(id_a >= 0, "expected valid object type id, got " + id_a);
    t.AssertTrue(GSObjectType.IsValidObjectType(id_a),
                 "GSObjectType.IsValidObjectType must accept the returned id");

    // --- Sub-test 2: name-match fallback isolates from ResolveNewGRFID -
    // Poison the grfid + local_id so ResolveNewGRFID cannot succeed.
    // The name-match loop must still return the same id as sub-test 1.
    t.Case("name_match_when_resolvenewgrfid_misses");
    local saved_grfid    = Config.border_fence_grfid;
    local saved_local_id = Config.border_fence_object_local_id;
    Config.border_fence_grfid             = 0xDEADBEEF;
    Config.border_fence_object_local_id   = 0xFFFF;
    local id_b = gs.FindBoundaryFenceType();
    Config.border_fence_grfid             = saved_grfid;
    Config.border_fence_object_local_id   = saved_local_id;

    t.AssertTrue(id_b >= 0,
                 "name-match fallback must return valid id even when " +
                 "ResolveNewGRFID is poisoned (got " + id_b + ")");
    t.AssertEq(id_a, id_b,
               "happy path + poisoned path must resolve the SAME id " +
               "(name-match owns both)");
}
