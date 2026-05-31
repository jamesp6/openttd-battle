#!/usr/bin/env python3
"""
regen-auz-spritesets.py — rewrite every `spr_auz_*` spriteset block
in `mod/newgrf/warworks.nml` from the actual on-disk PNG dimensions.

Use after running `scripts/process-captures.sh` to (re-)extract Auz
sprites from screenshots — this saves you from hand-editing the
[x, y, w, h, xrel, yrel] tuple in every spriteset declaration.

Anchor formula (Stage 1.8 playtest-tuned):
    xrel = -(w // 2) - 1
    yrel = -(h - 32) - 1
    # Flags get an extra 16 px lift:
    if name starts with "spr_auz_flag_":
        yrel -= 16

The `-1` nudge compensates for a half-pixel rounding error
introduced by the 4× NEAREST downscale that scripts/chroma-extract.py
does on captured screenshots. The flag override keeps the pole
standing on the tile diamond instead of half-buried in it.

Run from anywhere:
    scripts/regen-auz-spritesets.py
        # default — rewrite warworks.nml in place

    scripts/regen-auz-spritesets.py --dry-run
        # show what would change without writing.

Re-run after any of:
  * scripts/chroma-extract.py changed scale or cropping behaviour;
  * scripts/process-captures.sh added new captures;
  * an Auz sprite PNG was re-extracted at a different size.
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SPRITES = ROOT / "mod/newgrf/sprites"
NML = ROOT / "mod/newgrf/warworks.nml"

# Set name prefix that this rewriter handles.
SET_PREFIX = "spr_auz_"
# Sub-prefix that gets the extra half-tile lift (flagpole stands on,
# not in, the tile).
FLAG_PREFIX = "spr_auz_flag_"


def anchor(w: int, h: int, is_flag: bool) -> tuple[int, int]:
    """Compute xrel / yrel for a (w, h) Auz sprite.

    Half-pixel rounding correction (-1 px on both axes) is baked in
    because the 4× NEAREST downscale shipped by chroma-extract.py
    introduces a consistent half-pixel offset visible in-game.
    """
    xrel = -(w // 2) - 1
    yrel = -(h - 32) - 1
    if is_flag:
        yrel -= 16
    return xrel, yrel


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--dry-run", action="store_true",
                    help="print intended changes without rewriting warworks.nml")
    args = ap.parse_args()

    nml = NML.read_text()
    rx = re.compile(
        r'spriteset\s*\(('
        + re.escape(SET_PREFIX) + r'[a-z0-9_]+),\s*\n?\s*"sprites/([^"]+)"\)'
        r'\s*\{\s*\[\s*0,\s*0,\s*\d+,\s*\d+,\s*-?\d+,\s*-?\d+\s*\]\s*\}',
        re.DOTALL,
    )

    updates = {}
    missing = []
    for m in rx.finditer(nml):
        set_name = m.group(1)
        fname = m.group(2)
        png = SPRITES / fname
        if not png.exists():
            missing.append((set_name, fname))
            continue
        im = Image.open(png)
        w, h = im.size
        is_flag = set_name.startswith(FLAG_PREFIX)
        xrel, yrel = anchor(w, h, is_flag)
        new_block = (
            f'spriteset ({set_name},\n'
            f'            "sprites/{fname}") {{\n'
            f'    [0, 0, {w}, {h}, {xrel}, {yrel}]\n'
            f'}}'
        )
        if m.group(0) != new_block:
            updates[m.group(0)] = (new_block, set_name, w, h, xrel, yrel, is_flag)

    if missing:
        print(f"WARN: {len(missing)} spriteset(s) reference PNGs that aren't on disk:",
              file=sys.stderr)
        for n, f in missing:
            print(f"  {n} → {f}", file=sys.stderr)

    if not updates:
        print("nothing to update — every spriteset matches its PNG already.")
        return 0

    if args.dry_run:
        print(f"would rewrite {len(updates)} spritesets:")
        for _, (_, name, w, h, xr, yr, flag) in updates.items():
            tag = " [flag]" if flag else ""
            print(f"  {name}: {w}×{h} xrel={xr} yrel={yr}{tag}")
        return 0

    new_nml = nml
    for old, (new, *_) in updates.items():
        new_nml = new_nml.replace(old, new, 1)
    NML.write_text(new_nml)
    print(f"rewrote {len(updates)} spriteset(s) in {NML.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
