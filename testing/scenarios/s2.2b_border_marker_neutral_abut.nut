/*
 * s2.2b_border_marker_neutral_abut.nut
 *
 * Backlog #89 — ComputeBoundaryByOwner places a marker on a tile
 * only when ANY of its 4 cardinal neighbours has a different owner
 * (neutral OR foreign company). Interior tiles (all 4 neighbours
 * share the tile's owner) get no marker. Off-map neighbour counts
 * as foreign so map-edge tiles always retain markers.
 *
 * Already implemented in territory.nut::ComputeBoundaryByOwner.
 * This scenario locks the contract against future refactor drift.
 */
require("modgs.nut");

function _at(x, y) { return GSMap.GetTileIndex(x, y); }

function RunTests(t) {
    local gs = MainGS();

    // --- Sub-test 1: single-company 3x3 patch in centre, neutral all
    // around.   Boundary = the 8 outer tiles (NW, N, NE, W, E, SW, S, SE).
    // Interior (centre tile) = no marker.
    local cx = 80; local cy = 80;
    local ownership = {};
    local owner = 0;
    for (local dx = -1; dx <= 1; dx++) {
        for (local dy = -1; dy <= 1; dy++) {
            ownership[_at(cx + dx, cy + dy)] <- owner;
        }
    }

    local boundary = gs.ComputeBoundaryByOwner(ownership);

    t.Case("interior_tile_no_marker");
    t.AssertTrue(!(_at(cx, cy) in boundary),
                 "centre tile (all 4 cardinal neighbours same owner) " +
                 "must NOT be on boundary");

    // The 4 cardinal-edge tiles each have a neutral neighbour outside
    // the 3x3 plus 3 same-owner neighbours inside — must be boundary.
    foreach (off in [[-1, 0], [1, 0], [0, -1], [0, 1]]) {
        local et = _at(cx + off[0], cy + off[1]);
        t.Case("edge_tile_" + off[0] + "_" + off[1] + "_on_boundary");
        t.AssertTrue(et in boundary,
                     "cardinal-edge tile (one neutral neighbour) " +
                     "must be on boundary");
    }

    // --- Sub-test 2: foreign-abut also triggers boundary --------------
    // Single-tile owner-A patch adjacent to single-tile owner-B patch.
    local ownership2 = {};
    ownership2[_at(50, 50)] <- 0;     // A
    ownership2[_at(51, 50)] <- 1;     // B (east neighbour)

    local boundary2 = gs.ComputeBoundaryByOwner(ownership2);
    t.Case("foreign_abut_A_on_boundary");
    t.AssertTrue(_at(50, 50) in boundary2,
                 "A tile abutting foreign B must be on boundary");
    t.Case("foreign_abut_B_on_boundary");
    t.AssertTrue(_at(51, 50) in boundary2,
                 "B tile abutting foreign A must be on boundary");
    t.Case("foreign_abut_A_owner_correct");
    t.AssertEq(boundary2[_at(50, 50)], 0,
               "A's boundary entry must carry owner=A");
    t.Case("foreign_abut_B_owner_correct");
    t.AssertEq(boundary2[_at(51, 50)], 1,
               "B's boundary entry must carry owner=B");
}
