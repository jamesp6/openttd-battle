/*
 * s2.0_label_tile_nw_diagonal.nut
 *
 * Locks the OutpostLabelTile contract (2026-06-14): the label sign
 * sits one tile NW of the anchor (x-1, y-1) when both axes have
 * room. Each axis falls back independently when the anchor sits on
 * the corresponding void-border row (x <= 1 or y <= 1).
 *
 * Pure-logic test — no industries built, no companies needed,
 * exercises only the geometry helper.
 */
require("modgs.nut");

function RunTests(t) {
    local gs = MainGS();

    // --- Interior anchor: full NW diagonal shift -----------------------
    local interior = GSMap.GetTileIndex(50, 60);
    local lt_int   = gs.OutpostLabelTile(interior);
    t.Case("interior_x_shifted");
    t.AssertEq(GSMap.GetTileX(lt_int), 49,
        "interior anchor (x=50) → label x=49");
    t.Case("interior_y_shifted");
    t.AssertEq(GSMap.GetTileY(lt_int), 59,
        "interior anchor (y=60) → label y=59");

    // --- Top-edge anchor: only x shifts --------------------------------
    local top = GSMap.GetTileIndex(50, 1);
    local lt_top = gs.OutpostLabelTile(top);
    t.Case("top_x_shifted");
    t.AssertEq(GSMap.GetTileX(lt_top), 49,
        "top-edge anchor (y=1) still shifts x → label x=49");
    t.Case("top_y_pinned");
    t.AssertEq(GSMap.GetTileY(lt_top), 1,
        "top-edge anchor pins y at 1 (no void-row label)");

    // --- Left-edge anchor: only y shifts -------------------------------
    local left = GSMap.GetTileIndex(1, 60);
    local lt_left = gs.OutpostLabelTile(left);
    t.Case("left_x_pinned");
    t.AssertEq(GSMap.GetTileX(lt_left), 1,
        "left-edge anchor (x=1) pins x at 1");
    t.Case("left_y_shifted");
    t.AssertEq(GSMap.GetTileY(lt_left), 59,
        "left-edge anchor still shifts y → label y=59");

    // --- NW corner anchor: no shift ------------------------------------
    local nw = GSMap.GetTileIndex(1, 1);
    local lt_nw = gs.OutpostLabelTile(nw);
    t.Case("nw_corner_pinned_x");
    t.AssertEq(GSMap.GetTileX(lt_nw), 1,
        "NW-corner anchor: x stays at 1");
    t.Case("nw_corner_pinned_y");
    t.AssertEq(GSMap.GetTileY(lt_nw), 1,
        "NW-corner anchor: y stays at 1");
}
