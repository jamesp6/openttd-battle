#!/usr/bin/env python3
"""extract-flag.py — chroma-extract + green-to-company-colour for flags.

Same as `chroma-extract.py` but with an extra pass that maps every
"green flag" pixel onto the OpenTTD CC1 palette ramp (indices
198..207), so the resulting NewGRF sprite tints to the owning
company's primary colour at render time (when paired with
OBJ_FLAG_2CC on the object).

The Auz flags arrive with a uniform `(34, 177, 76)` flag tone. We
map that to CC1 index 202 (mid-ramp) for a solid tinted flag.

Usage:
    scripts/extract-flag.py captures/Flag_ConcreteBase.png \
                            mod/newgrf/sprites/auz_flag_concrete.png
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

from PIL import Image
import numpy as np


CHROMA_RGB = (212, 0, 212)            # backdrop colour (post-blitter clamp)
GREEN_RGB  = (34, 177, 76)            # Auz flag fill
CC1_INDEX  = 202                      # mid-ramp of CC1 (indices 198..207)
CHROMA_TOL = 12
GREEN_TOL  = 30                       # generous — catches any anti-aliased edges

HERE = Path(__file__).resolve().parent
BUILD_SPRITES = HERE.parent / "mod/newgrf/sprites/build_sprites.py"


def load_dos_palette() -> list[int]:
    src = BUILD_SPRITES.read_text()
    start = src.find("DOS_PALETTE_FLAT: list[int] = [")
    end = src.find("]", start + 5_000) + 1
    ns: dict = {}
    exec(src[start:end], ns)
    return ns["DOS_PALETTE_FLAT"]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("input", type=Path)
    ap.add_argument("output", type=Path)
    ap.add_argument("--scale", type=int, default=4,
                    help="downscale factor (NEAREST) — matches the typical "
                         "OpenTTD-4x-zoom screenshot scale.")
    args = ap.parse_args()

    src = Image.open(args.input).convert("RGBA")
    # 4x NEAREST downscale by default — matches the screenshot scale
    # factor shipped by the project.
    if args.scale > 1:
        new_w = max(1, src.size[0] // args.scale)
        new_h = max(1, src.size[1] // args.scale)
        src = src.resize((new_w, new_h), Image.NEAREST)
    arr = np.array(src).astype(int)
    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]

    chroma_mask = (
        (np.abs(r - CHROMA_RGB[0]) <= CHROMA_TOL)
        & (np.abs(g - CHROMA_RGB[1]) <= CHROMA_TOL)
        & (np.abs(b - CHROMA_RGB[2]) <= CHROMA_TOL)
    )
    green_mask = (
        (np.abs(r - GREEN_RGB[0]) <= GREEN_TOL)
        & (np.abs(g - GREEN_RGB[1]) <= GREEN_TOL)
        & (np.abs(b - GREEN_RGB[2]) <= GREEN_TOL)
        & ~chroma_mask
    )

    # Quantise non-chroma, non-green pixels to DOS palette.
    palette = load_dos_palette()
    pal_arr = np.array(palette).reshape(-1, 3)
    px = arr[:, :, :3].reshape(-1, 3)
    dists = ((px[:, None, :] - pal_arr[None, :, :]) ** 2).sum(axis=2)
    indices = dists.argmin(axis=1).astype(np.uint8)

    # Chroma → 0 (transparent), green → CC1.
    chroma_flat = chroma_mask.reshape(-1)
    green_flat  = green_mask.reshape(-1)
    indices[chroma_flat] = 0
    indices[green_flat]  = CC1_INDEX

    h, w = arr.shape[:2]
    indexed = indices.reshape(h, w)

    # Crop to non-transparent bbox (anything that's not index 0).
    opaque = indexed != 0
    if not opaque.any():
        sys.stderr.write("ERR: image entirely transparent after keying.\n")
        return 1
    ys, xs = np.where(opaque)
    y0, y1 = int(ys.min()), int(ys.max()) + 1
    x0, x1 = int(xs.min()), int(xs.max()) + 1
    cropped = indexed[y0:y1, x0:x1]

    out = Image.fromarray(cropped, mode="P")
    out.putpalette(palette)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    out.save(args.output, optimize=False)

    print(f"input:  {args.input} ({src.size[0]}×{src.size[1]})")
    print(f"output: {args.output} ({out.size[0]}×{out.size[1]}, 8bpp DOS palette)")
    print(f"  chroma pixels removed: {int(chroma_mask.sum())}")
    print(f"  green pixels remapped to CC1 idx {CC1_INDEX}: {int(green_mask.sum())}")
    print(f"  crop bbox: x={x0}..{x1}, y={y0}..{y1}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
