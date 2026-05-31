#!/usr/bin/env python3
"""
chroma-extract.py — turn a magenta-backdrop OpenTTD screenshot into a
transparent NewGRF-ready sprite.

The chroma backdrop object (in warworks.grf, class "Chroma key", item
"Chroma Pink Backdrop") renders solid magenta tiles you can place
around a target sprite for clean keying. This script:

  1. Reads the input PNG.
  2. Masks every pixel whose RGB is (212, 0, 212) — the runtime
     magenta after OpenTTD's blitter clamps the DOS-palette index 226
     (255, 0, 255 in source) slightly below 255.
  3. Sets those pixels' alpha to 0; everything else keeps its RGB and
     alpha 255.
  4. Crops to the tight bounding box around the remaining opaque
     pixels.
  5. Writes an 8-bit RGBA PNG.

Usage:
    scripts/chroma-extract.py <input.png> <output.png>
    scripts/chroma-extract.py <input.png> <output.png> --tolerance 8

A small RGB tolerance (default 4) catches the anti-aliased edges where
the magenta bleeds into adjacent pixels by 1-2 levels.

Tip for cleanest extraction: place chroma tiles in a ring AROUND the
target, including the tiles BEHIND it along the camera-up axis. The
tile under the target itself can't be chroma-keyed (the target's own
sprite occupies it) — paint that out manually in an image editor if
the target's footprint is visible in the cropped output.
"""
from __future__ import annotations

import argparse
import sys
from pathlib import Path

from PIL import Image
import numpy as np


# Default chroma: runtime magenta after OpenTTD's blitter clamp on
# DOS palette index 226. Source-image PNGs cut out of a sprite sheet
# directly (rather than captured from a running game) come in several
# shades depending on the editor used.
CHROMA_RGB = (212, 0, 212)
CHROMA_PRESETS = {
    "magenta":     (212, 0, 212),    # runtime / screenshot chroma
    "pink":        (255, 0, 255),    # source-PNG chroma (pre-blitter)
    "pink-cutout": (234, 63, 247),   # AuzObjects SpritesCutOut/ shade
    "black":       (0, 0, 0),        # SpritesCutOut/ inter-sprite gap +
                                     # in-game sprite-id text caption
}

# Path to the DOS palette source. We pull it out of build_sprites.py so
# the chroma extractor stays in lockstep with the rest of the pipeline.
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
    OpenTTD DOS palette. Transparent pixels (alpha 0) map to palette
    index 0 (marker blue → transparent at runtime)."""
    h, w = arr.shape[:2]
    rgb = arr[:, :, :3].astype(int)
    pal_arr = np.array(palette).reshape(-1, 3)
    # For every pixel, find the nearest palette index by Euclidean RGB.
    # Reshape pixels for broadcasting.
    px = rgb.reshape(-1, 3)
    # Compute squared distance to every palette colour.
    # Result shape: (N pixels, 256 palette).
    dists = ((px[:, None, :] - pal_arr[None, :, :]) ** 2).sum(axis=2)
    indices = dists.argmin(axis=1).astype(np.uint8)
    # Override pixels that are fully transparent → index 0.
    alpha = arr[:, :, 3].reshape(-1)
    indices[alpha == 0] = 0
    indexed = indices.reshape(h, w)
    out = Image.fromarray(indexed, mode="P")
    out.putpalette(palette)
    return out


def extract(in_path: Path, out_path: Path, tolerance: int = 4,
            scale: int = 1,
            chroma_rgbs: list[tuple[int, int, int]] | None = None,
            detect_anchor: bool = False,
            anchor_rgbs: list[tuple[int, int, int]] | None = None,
            anchor_from_opaque: bool = False,
            strip_cycling: bool = False,
            keep_anim: list[int] | None = None) -> None:
    if chroma_rgbs is None or len(chroma_rgbs) == 0:
        chroma_rgbs = [CHROMA_RGB]
    if anchor_rgbs is None or len(anchor_rgbs) == 0:
        anchor_rgbs = chroma_rgbs
    if keep_anim is None:
        keep_anim = []
    src = Image.open(in_path).convert("RGBA")
    # Downscale by `scale` before keying (NEAREST keeps the pixel-art
    # crispness; chroma stays uniformly magenta after a nearest-
    # neighbour downsample). Screenshots taken with OpenTTD zoomed
    # IN by 4x — or 2x interface scale on a Retina display — come
    # out 4x larger than the 1:1 sprite would be. Default scale=4
    # matches the captures shipped by the project.
    if scale > 1:
        new_w = max(1, src.size[0] // scale)
        new_h = max(1, src.size[1] // scale)
        src = src.resize((new_w, new_h), Image.NEAREST)
    arr = np.array(src)

    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]
    mask = np.zeros(arr.shape[:2], dtype=bool)
    per_chroma_counts: list[tuple[tuple[int, int, int], int]] = []
    for chroma_rgb in chroma_rgbs:
        this_mask = (
            (np.abs(r.astype(int) - chroma_rgb[0]) <= tolerance)
            & (np.abs(g.astype(int) - chroma_rgb[1]) <= tolerance)
            & (np.abs(b.astype(int) - chroma_rgb[2]) <= tolerance)
        )
        per_chroma_counts.append((chroma_rgb, int(this_mask.sum())))
        mask |= this_mask

    # Anchor detection (before keying the chroma away).
    #
    # Two modes:
    #   - default (anchor_from_opaque=False): use the pink iso-tile
    #     floor as the anchor mask. The LOWEST pink pixel is the south
    #     vertex of the tile diamond; LEFTMOST pink in that row is the
    #     bottom point of the iso projection. Works when the cutout's
    #     pink diamond spans the full tile bottom.
    #   - --anchor-from-opaque: use the SPRITE CONTENT itself. Find
    #     the LOWEST row containing any non-chroma pixel, then the
    #     LEFTMOST such pixel in that row. Works when the pink diamond
    #     doesn't reach the actual sprite base (e.g. small troops /
    #     huts where the artist trimmed the iso-tile beneath the
    #     silhouette).
    anchor_src_xy: tuple[int, int] | None = None
    if detect_anchor:
        if anchor_from_opaque:
            # Opaque-source-pixel anchor: lowest non-chroma + non-alpha-0
            # pixel, leftmost in that row.
            opaque_src = (~mask) & (arr[:, :, 3] > 0)
            rows_with = np.where(opaque_src.any(axis=1))[0]
            if len(rows_with):
                ay = int(rows_with.max())
                cols_with = np.where(opaque_src[ay])[0]
                ax = int(cols_with.min())
                anchor_src_xy = (ax, ay)
        else:
            anchor_mask = np.zeros(arr.shape[:2], dtype=bool)
            for arb in anchor_rgbs:
                anchor_mask |= (
                    (np.abs(r.astype(int) - arb[0]) <= tolerance)
                    & (np.abs(g.astype(int) - arb[1]) <= tolerance)
                    & (np.abs(b.astype(int) - arb[2]) <= tolerance)
                )
            rows_with = np.where(anchor_mask.any(axis=1))[0]
            if len(rows_with):
                ay = int(rows_with.max())
                cols_with = np.where(anchor_mask[ay])[0]
                ax = int(cols_with.min())
                anchor_src_xy = (ax, ay)

    chroma_count = int(mask.sum())
    if chroma_count == 0:
        sys.stderr.write(
            f"WARN: no chroma pixels matched (targets "
            f"{chroma_rgbs} ±{tolerance}) "
            f"in {in_path}. Did you give the right source PNG?\n"
        )

    # Preserve pre-existing transparency in the source PNG (the cut-out
    # PNGs already have alpha=0 around the sprite silhouette); clear
    # alpha additionally on chroma-matched pixels.
    arr[:, :, 3] = np.where(mask, 0, arr[:, :, 3])

    # Crop to bounding box of pixels that remain opaque (alpha > 0).
    # Looks at the final alpha so pre-transparent borders get cropped
    # away too — important for source PNGs cut from sprite sheets.
    opaque = arr[:, :, 3] > 0
    if not opaque.any():
        sys.stderr.write(f"ERR: every pixel is transparent. Nothing to extract.\n")
        sys.exit(1)
    ys, xs = np.where(opaque)
    y0, y1 = int(ys.min()), int(ys.max()) + 1
    x0, x1 = int(xs.min()), int(xs.max()) + 1
    cropped = arr[y0:y1, x0:x1]

    # Convert to 8bpp DOS-paletted PNG so NML compiles it directly,
    # matching the pipeline used by build_sprites.py / FIRS sprites.
    palette = load_dos_palette()
    out = rgba_to_8bpp_dos(cropped, palette)

    # Optionally strip cycling palette indices (227-255) to transparent.
    # Some Auz cutouts include scattered cycling-colour pixels in
    # lattice / shadow regions that look like flashing colour drift
    # in-game. Wiping them to idx 0 removes the flicker. `keep_anim`
    # whitelists specific indices (e.g. 240 for the tower-tip glow).
    cycling_removed = 0
    if strip_cycling:
        a = np.array(out)
        keep_set = set(int(k) for k in keep_anim)
        for idx in range(227, 256):
            if idx in keep_set:
                continue
            n = int((a == idx).sum())
            if n > 0:
                a[a == idx] = 0
                cycling_removed += n
        out = Image.fromarray(a, mode='P')
        out.putpalette(palette)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    out.save(out_path, optimize=False)

    print(f"input:  {in_path}  ({src.size[0]}×{src.size[1]})")
    print(f"output: {out_path}  ({out.size[0]}×{out.size[1]}, 8bpp DOS palette)")
    print(f"  chroma pixels removed: {chroma_count}")
    for c, n in per_chroma_counts:
        if len(per_chroma_counts) > 1:
            print(f"    {c}: {n}")
    print(f"  crop bbox: x={x0}..{x1}, y={y0}..{y1}")
    if strip_cycling:
        print(f"  cycling-palette pixels stripped: {cycling_removed}"
              + (f"  (kept anim idx: {sorted(keep_anim)})" if keep_anim else ""))
    if detect_anchor:
        if anchor_src_xy is not None:
            ax_src, ay_src = anchor_src_xy
            ax_crop = ax_src - x0
            ay_crop = ay_src - y0
            xrel = -ax_crop
            yrel = 31 - ay_crop
            print(f"  anchor (source): ({ax_src}, {ay_src})")
            print(f"  anchor (cropped): ({ax_crop}, {ay_crop})")
        else:
            # No anchor chroma found in source → fall back to the
            # canonical Auz centred-at-bottom formula. That assumes
            # the sprite content sits ON the tile diamond with no
            # vertical gap (correct for cutouts where the artist
            # cropped flush to the building base).
            w_out, h_out = out.size
            xrel = -(w_out // 2) - 1
            yrel = -(h_out - 32) - 1
            print(f"  anchor: NOT FOUND (no pink in source); "
                  f"using canonical (-w/2-1, -(h-32)-1)")
        print(f"  spriteset coords: [0, 0, {out.size[0]}, {out.size[1]}, "
              f"{xrel}, {yrel}]")


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("input", type=Path, help="screenshot PNG with magenta backdrop")
    ap.add_argument("output", type=Path, help="output transparent PNG")
    ap.add_argument("--tolerance", type=int, default=12,
                    help="RGB tolerance per channel (default 12, catches the "
                         "magenta gradient at backdrop-tile edges)")
    ap.add_argument("--scale", type=int, default=4,
                    help="downscale factor (NEAREST) before chroma keying. "
                         "Default 4 matches typical OpenTTD-4x-zoom or "
                         "Mac-Retina+OTTD-2x screenshots. Pass 1 for "
                         "source PNGs already at game scale.")
    ap.add_argument("--chroma", action="append", default=[],
                    help="chroma colour preset or 'R,G,B'. May be "
                         "repeated to key multiple colours in one "
                         "pass. Presets: " + ", ".join(CHROMA_PRESETS) +
                         ". Default: magenta (when no --chroma is "
                         "given).")
    ap.add_argument("--detect-anchor", action="store_true",
                    help="detect the south-vertex anchor from the "
                         "lowest pink pixel (leftmost in that row), "
                         "and print the spriteset coords to copy into "
                         "warworks.nml.")
    ap.add_argument("--anchor-chroma", action="append", default=[],
                    help="restrict anchor detection to specific "
                         "chroma colour(s). Defaults to all --chroma "
                         "values (i.e. the pink iso-tile floor). "
                         "Useful when chroma includes both pink AND "
                         "black (anchor wants pink only).")
    ap.add_argument("--anchor-from-opaque", action="store_true",
                    help="anchor on the LOWEST non-chroma pixel "
                         "(LEFTMOST in that row) instead of the pink "
                         "tile floor. Use this for sprites whose pink "
                         "diamond doesn't reach the sprite base "
                         "(small troops / huts).")
    ap.add_argument("--strip-cycling", action="store_true",
                    help="zero out cycling palette indices (227-255) "
                         "in the output → transparent. Stops the "
                         "in-game flicker on lattice / shadow noise.")
    ap.add_argument("--keep-anim", action="append", default=[], type=int,
                    help="palette index to preserve when "
                         "--strip-cycling is on (e.g. 240 for the "
                         "tower-tip glow). May be repeated.")
    args = ap.parse_args()
    def parse_chroma_list(items):
        out = []
        for c in items:
            if c in CHROMA_PRESETS:
                out.append(CHROMA_PRESETS[c])
            else:
                try:
                    rgb = tuple(int(x) for x in c.split(","))
                    if len(rgb) != 3:
                        raise ValueError
                    out.append(rgb)
                except ValueError:
                    sys.stderr.write(
                        f"ERR: --chroma must be one of "
                        f"{list(CHROMA_PRESETS)} or 'R,G,B'; got {c!r}\n")
                    sys.exit(2)
        return out

    chroma_rgbs = parse_chroma_list(args.chroma)
    anchor_rgbs = parse_chroma_list(args.anchor_chroma)
    extract(args.input, args.output, args.tolerance, args.scale,
            chroma_rgbs,
            detect_anchor=args.detect_anchor,
            anchor_rgbs=anchor_rgbs,
            anchor_from_opaque=args.anchor_from_opaque,
            strip_cycling=args.strip_cycling,
            keep_anim=args.keep_anim)
    return 0


if __name__ == "__main__":
    sys.exit(main())
