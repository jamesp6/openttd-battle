"""
Generate 41 numeral PNGs (0..40) for the shell-count billboard overlay.

Per concept §5:
- Big, blocky, legible
- Drawn in CC palette band so PALETTE_CC_FIRST recolour swaps them to
  the train owner's company colour at render time
- One PNG per integer, sized to fit billboard above wagon top
- 8 angles share the same PNG (billboard style)

Palette source: big_boy_loco.png — donor uses the standard OpenTTD DOS
palette, so reusing its palette keeps every numeral PNG indexed in the
same palette nmlc expects.

CC indices in the DOS palette = 0xC6..0xCD (198..205). We draw the digit
pixels at index 0xC8 (a middle index) so the recolour mode maps them to
the train owner's company colour band cleanly.

Background = chroma blue (RGB 0,0,255). nmlc treats it as transparent.
We find the palette index that matches (0,0,255) in the donor palette
and use that as the BG; usually index 0xFF in OpenTTD's DOS palette.
"""

import os
from PIL import Image, ImageDraw, ImageFont

# Palette donor MUST match the palette used by the composite output
# (numbered_wagon_NN.png).  Composite is built from shell_boxcar.png,
# so we lift its palette here to avoid index drift — big_boy_loco.png
# and shell_boxcar.png both ship the OpenTTD DOS palette but with
# different orderings (e.g. RGB (16,16,16) sits at index 215 in the
# loco's palette but at index 1 in the boxcar's).
DONOR = os.path.join(os.path.dirname(__file__), "shell_boxcar.png")
OUT_DIR = os.path.dirname(__file__)
# Foreground colour: pure-black palette index 1 (RGB 16,16,16 in the
# boxcar donor's DOS palette ordering).  Was 0xC8 (mid CC1 band,
# recoloured to the train owner's colour at render); switched to a
# non-CC index on playtest feedback that company-coloured digits
# clashed with track / sky backgrounds.  Index 1 is outside the CC
# band so it stays black.
CC_INDEX = 1
W, H = 16, 14          # billboard sprite size (per numeral)

# Build a 5x7 pixel font for digits 0..9 — hand-drawn blocky digits.
# 'X' = foreground pixel, '.' = transparent.
DIGITS = {
    "0": ["XXXXX",
          "X...X",
          "X...X",
          "X...X",
          "X...X",
          "X...X",
          "XXXXX"],
    "1": ["..X..",
          ".XX..",
          "..X..",
          "..X..",
          "..X..",
          "..X..",
          ".XXX."],
    "2": ["XXXXX",
          "....X",
          "....X",
          "XXXXX",
          "X....",
          "X....",
          "XXXXX"],
    "3": ["XXXXX",
          "....X",
          "....X",
          "XXXXX",
          "....X",
          "....X",
          "XXXXX"],
    "4": ["X...X",
          "X...X",
          "X...X",
          "XXXXX",
          "....X",
          "....X",
          "....X"],
    "5": ["XXXXX",
          "X....",
          "X....",
          "XXXXX",
          "....X",
          "....X",
          "XXXXX"],
    "6": ["XXXXX",
          "X....",
          "X....",
          "XXXXX",
          "X...X",
          "X...X",
          "XXXXX"],
    "7": ["XXXXX",
          "....X",
          "...X.",
          "..X..",
          ".X...",
          ".X...",
          ".X..."],
    "8": ["XXXXX",
          "X...X",
          "X...X",
          "XXXXX",
          "X...X",
          "X...X",
          "XXXXX"],
    "9": ["XXXXX",
          "X...X",
          "X...X",
          "XXXXX",
          "....X",
          "....X",
          "XXXXX"],
}

DIGIT_W = 5
DIGIT_H = 7
DIGIT_GAP = 1


def find_bg_index(palette_bytes):
    """Find palette index whose RGB == (0,0,255) — OpenTTD chroma blue."""
    for i in range(256):
        r, g, b = palette_bytes[i * 3 : i * 3 + 3]
        if r == 0 and g == 0 and b == 255:
            return i
    # Fallback: index 0
    return 0


def draw_number(n, donor_palette, bg_index):
    img = Image.new("P", (W, H), bg_index)
    img.putpalette(donor_palette)

    digits = str(n)
    total_w = len(digits) * DIGIT_W + (len(digits) - 1) * DIGIT_GAP
    x0 = (W - total_w) // 2
    y0 = (H - DIGIT_H) // 2

    px = img.load()
    for di, d in enumerate(digits):
        glyph = DIGITS[d]
        dx = x0 + di * (DIGIT_W + DIGIT_GAP)
        for ry, row in enumerate(glyph):
            for rx, ch in enumerate(row):
                if ch == "X":
                    px[dx + rx, y0 + ry] = CC_INDEX
    return img


def main():
    donor = Image.open(DONOR)
    assert donor.mode == "P", f"donor PNG must be palette-mode, got {donor.mode}"
    palette_bytes = donor.getpalette()  # 768 bytes
    bg = find_bg_index(palette_bytes)
    print(f"BG (chroma blue) palette index = {bg}")
    print(f"CC foreground palette index    = {CC_INDEX}")

    count = 0
    for n in range(0, 41):
        img = draw_number(n, palette_bytes, bg)
        out = os.path.join(OUT_DIR, f"numeral_{n:02d}.png")
        img.save(out, "PNG", optimize=False)
        count += 1

    print(f"Wrote {count} numeral PNGs to {OUT_DIR}")


if __name__ == "__main__":
    main()
