"""
Composite the 41 numerals (numeral_00..numeral_40.png) onto 8-direction
GBL covered-wagon cells from shell_boxcar.png (Finnish Trainset, GPL v2).

Output: 41 PNGs numbered_wagon_00..numbered_wagon_40.png. Each is a
300x58 sheet: GBL body row at y=18..58, numeral billboard at y=8..22
(overlaps roof a few px). Cell x/widths match GBL template11.

Concept §5 LOCKED: same numeral every viewing angle, no per-angle paint.
Pre-composite because nml vehicle graphics don't layer at runtime.
"""

import os
from PIL import Image

HERE     = os.path.dirname(__file__)
BOXCAR   = os.path.join(HERE, "shell_boxcar.png")
SHEET_W  = 300
SHEET_H  = 40

# GBL template11 cells: (x_offset, width). Height 40, row at y=0 in source.
CELLS = [
    (0,   20),
    (20,  40),
    (60,  50),
    (110, 40),
    (150, 20),
    (170, 40),
    (210, 50),
    (260, 40),
]

SRC_BASE_X = 0
SRC_BASE_Y = 0

NUMERAL_W, NUMERAL_H = 16, 14
NUMERAL_LIFT = 18           # body shifted down this many px; numeral headroom


def chroma_bg_index(palette_bytes):
    for i in range(256):
        r, g, b = palette_bytes[i * 3 : i * 3 + 3]
        if r == 0 and g == 0 and b == 255:
            return i
    return 0


def main():
    src = Image.open(BOXCAR)
    assert src.mode == "P", "boxcar must be palette PNG"
    palette = src.getpalette()
    bg = chroma_bg_index(palette)

    composite_h = SHEET_H + NUMERAL_LIFT   # 58
    composite_y_for_numeral = 8
    composite_y_for_wagon   = NUMERAL_LIFT

    count = 0
    for n in range(41):
        numeral = Image.open(os.path.join(HERE, f"numeral_{n:02d}.png"))
        assert numeral.mode == "P", "numeral must be palette PNG"

        out = Image.new("P", (SHEET_W, composite_h), bg)
        out.putpalette(palette)

        for x_off, w in CELLS:
            wagon_cell = src.crop(
                (SRC_BASE_X + x_off, SRC_BASE_Y,
                 SRC_BASE_X + x_off + w, SRC_BASE_Y + SHEET_H),
            )
            out.paste(wagon_cell, (x_off, composite_y_for_wagon))

            num_x = x_off + (w - NUMERAL_W) // 2
            out.paste(numeral, (num_x, composite_y_for_numeral))

        out_path = os.path.join(HERE, f"numbered_wagon_{n:02d}.png")
        out.save(out_path, "PNG", optimize=False)
        count += 1

    print(f"Wrote {count} composite numbered-wagon PNGs ({SHEET_W}x{composite_h}).")


if __name__ == "__main__":
    main()
