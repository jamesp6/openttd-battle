#!/usr/bin/env python3
"""
ih-prep.py — convert an Iron Horse source-graphics PNG into an
NML-ready 8-bit DOS-paletted PNG.

Iron Horse (andythenorth/iron-horse, GPLv2) ships its raw vehicle
graphics in `src/graphics/<gauge>/*.png` as 24-bit RGB sheets with
a pure-blue (0, 0, 255) chroma background between sprite cells.
The Iron Horse Python build pipeline runs additional compositing
on these (chassis + body + roof + cargo layers) before they reach
the game; for warworks's purposes — borrowing one half-length
passenger coach for Stage 1.9 Phase 4c — we just need the blue
keyed to transparent and the colours quantised to OpenTTD's DOS
palette, with no cropping so NML can index sub-rectangles.

Usage:
    scripts/ih-prep.py <input.png> <output.png>
    scripts/ih-prep.py <input.png> <output.png> --tolerance 4

Note: this script does NOT crop. The full input sheet is written
out so NML spritesets can address individual sprite cells by
(x, y, w, h, xrel, yrel). For per-sprite cropping use
`chroma-extract.py` instead.
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

from PIL import Image
import numpy as np

# Iron Horse's chroma colour — pure blue.
CHROMA_RGB = (0, 0, 255)

HERE = Path(__file__).resolve().parent
BUILD_SPRITES = HERE.parent / "mod/newgrf/sprites/build_sprites.py"


def load_dos_palette() -> list[int]:
    src = BUILD_SPRITES.read_text()
    start = src.find("DOS_PALETTE_FLAT: list[int] = [")
    end = src.find("]", start + 5_000) + 1
    ns: dict = {}
    exec(src[start:end], ns)
    return ns["DOS_PALETTE_FLAT"]


def rgba_to_8bpp_dos(arr: np.ndarray, palette: list[int]) -> Image.Image:
    """Quantise an RGBA numpy array into an 8bpp PIL image using the
    OpenTTD DOS palette. Pixels with alpha 0 map to index 0
    (transparent at runtime)."""
    h, w = arr.shape[:2]
    rgb = arr[:, :, :3].astype(int)
    pal_arr = np.array(palette).reshape(-1, 3)
    px = rgb.reshape(-1, 3)
    dists = ((px[:, None, :] - pal_arr[None, :, :]) ** 2).sum(axis=2)
    indices = dists.argmin(axis=1).astype(np.uint8)
    alpha = arr[:, :, 3].reshape(-1)
    indices[alpha == 0] = 0
    indexed = indices.reshape(h, w)
    out = Image.fromarray(indexed, mode="P")
    out.putpalette(palette)
    return out


def prep(in_path: Path, out_path: Path, tolerance: int = 4) -> None:
    src = Image.open(in_path).convert("RGBA")
    arr = np.array(src)

    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]
    mask = (
        (np.abs(r.astype(int) - CHROMA_RGB[0]) <= tolerance)
        & (np.abs(g.astype(int) - CHROMA_RGB[1]) <= tolerance)
        & (np.abs(b.astype(int) - CHROMA_RGB[2]) <= tolerance)
    )

    chroma_count = int(mask.sum())
    if chroma_count == 0:
        sys.stderr.write(
            f"WARN: no blue pixels (target {CHROMA_RGB}±{tolerance}) "
            f"found in {in_path}. Did you give the right source PNG?\n"
        )

    arr[:, :, 3] = np.where(mask, 0, 255)

    palette = load_dos_palette()
    out = rgba_to_8bpp_dos(arr, palette)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out.save(out_path, optimize=False)

    print(f"input:  {in_path}  ({src.size[0]}×{src.size[1]})")
    print(f"output: {out_path}  ({out.size[0]}×{out.size[1]}, 8bpp DOS palette)")
    print(f"  blue pixels keyed transparent: {chroma_count}")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("input", type=Path, help="Iron Horse source PNG (24-bit RGB, blue chroma)")
    ap.add_argument("output", type=Path, help="output 8bpp DOS-paletted PNG")
    ap.add_argument("--tolerance", type=int, default=4,
                    help="RGB tolerance per channel (default 4; "
                         "Iron Horse uses pure blue with no anti-aliasing)")
    args = ap.parse_args()
    prep(args.input, args.output, args.tolerance)
    return 0


if __name__ == "__main__":
    sys.exit(main())
