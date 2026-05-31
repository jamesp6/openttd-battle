#!/usr/bin/env python3
"""
make_chroma_backdrop.py — regenerate `chroma_pink.png`.

Companion to `build_sprites.py`. The chroma-pink backdrop is a tiny
tool sprite — solid magenta ground diamond + tall magenta slab —
used as a chroma-key backdrop when extracting individual building
sprites from third-party NewGRFs (Auz Military, Auz Fences, etc.).

The on-screen RGB lands as `(212, 0, 212)` because OpenTTD's blitter
clamps the top of the bright magenta ramp slightly below 255. Image
editors should magic-wand that exact value.

Run from anywhere:
    python3 mod/newgrf/sprites/make_chroma_backdrop.py

Output:
    mod/newgrf/sprites/chroma_pink.png  (129 × 80, 8bpp DOS palette)

Layout inside the PNG matches the spritesets in `warworks.nml`:
    ground diamond at (  0, 49, 64, 31)
    tall slab    at  ( 65,  0, 64, 80)

If you need a different sprite (e.g. larger slab, multiple view
heights), tweak the constants at the top and re-run. Don't forget
to update the spritesets in `warworks.nml` if you change the
internal layout.
"""
from __future__ import annotations

import re
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
OUT  = HERE / "chroma_pink.png"
BUILD_SPRITES = HERE / "build_sprites.py"

# Brightest magenta in the OpenTTD DOS palette (verified at runtime —
# renders as (212, 0, 212) after the blitter clamp).
PINK_IDX  = 226
TRANS_IDX = 0   # marker blue → transparent at runtime

# Canvas + sprite-region layout.
#
# Stage 1.8 v2 — flat diamond only, no tall slab. The slab in v1 was
# visually oversized (occluded a much bigger region than the tile
# footprint). The diamond exactly fits one isometric tile; place
# multiple side-by-side to chroma-key a flat region around the
# target.
W, H            = 64, 31
GROUND_X, GROUND_Y, GROUND_W, GROUND_H = 0, 0, 64, 31


def load_dos_palette() -> list[int]:
    """Pull the canonical DOS palette out of `build_sprites.py` so we
    don't keep two copies in sync."""
    src = BUILD_SPRITES.read_text()
    start = src.find("DOS_PALETTE_FLAT: list[int] = [")
    if start < 0:
        raise RuntimeError("could not locate DOS_PALETTE_FLAT in build_sprites.py")
    end = src.find("]", start + 5_000) + 1
    ns: dict = {}
    exec(src[start:end], ns)
    return ns["DOS_PALETTE_FLAT"]


def draw_diamond(px, ox: int, oy: int) -> None:
    """Solid 64×31 isometric ground-tile diamond at (ox, oy)."""
    for y in range(GROUND_H):
        half = 2 * (y + 1) if y <= 15 else 2 * (GROUND_H - y)
        for x in range(32 - half, 32 + half):
            if 0 <= x < GROUND_W:
                px[ox + x, oy + y] = PINK_IDX


def main() -> None:
    pal = load_dos_palette()
    out = Image.new("P", (W, H), TRANS_IDX)
    out.putpalette(pal)
    px = out.load()
    draw_diamond(px, GROUND_X, GROUND_Y)
    out.save(OUT, optimize=False)
    print(f"wrote {OUT} ({W}×{H}, 8bpp DOS palette)")
    print(f"  ground diamond at ({GROUND_X}, {GROUND_Y}, {GROUND_W}, {GROUND_H})")
    print(f"  source pink index {PINK_IDX} → runtime RGB (212, 0, 212)")


if __name__ == "__main__":
    main()
