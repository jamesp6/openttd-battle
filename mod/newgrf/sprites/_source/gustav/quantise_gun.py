#!/usr/bin/env python3
"""
Quantise the 8 Blender render frames (render/gun_*.png, RGBA) into a
single 8bpp DOS-palette sprite sheet for the artillery gun, and print
the nml spriteset declarations.

Pipeline (per design/concept.artillerytrain.md §12.2):
    render_gun.py  ->  render/gun_<az>.png  ->  THIS  ->  gustav.png

Registration: all 8 frames are cropped to ONE shared union box (the
camera + model pivot are fixed across frames), so the model occupies
the same pixel grid in every direction -> the vehicle never "jumps"
when it turns, whatever the absolute on-rail offset.

Quantise target = static-safe DOS indices 1..197 only:
    0          marker-blue chroma key (transparent)
    198..215   company-colour ranges (reserved; CC paint is a later pass)
    227..255   palette-animated / cycling colours (would shimmer)

Run:
    python3 mod/newgrf/sprites/_source/gustav/quantise_gun.py
Output:
    mod/newgrf/sprites/gustav.png   (referenced by warworks.nml)
"""
from __future__ import annotations
import re
from pathlib import Path
from PIL import Image

HERE = Path(__file__).resolve().parent              # .../sprites/_source/gustav
RENDER = HERE / "render"
SPRITES_DIR = HERE.parent.parent                    # mod/newgrf/sprites (for build_sprites.py palette source)
BUILD_SPRITES = SPRITES_DIR / "build_sprites.py"
# Output now goes to the standalone artillery_train GRF dir, not warworks.
OUT_PNG = HERE.parent.parent.parent / "artillery_train" / "sprites" / "gustav.png"

DEGS = [0, 45, 90, 135, 180, 225, 270, 315]

# Final broadside (az=045) on-screen width in sprite pixels. One OpenTTD
# tile is ~64 px wide at 1x, so ~224 reads as a ~3.5-tile oversize gun.
# Tune here, re-run, eyeball in-game.
TARGET_BROADSIDE_W = 112   # halved from 224; user wanted smaller scale
ALPHA_THRESH = 128
GAP = 2  # px between packed frames

# ── Load the canonical DOS palette from build_sprites.py ─────────
def load_dos_palette() -> list[int]:
    src = BUILD_SPRITES.read_text()
    m = re.search(r"DOS_PALETTE_FLAT.*?=\s*\[(.*?)\]", src, re.S)
    if not m:
        raise RuntimeError("DOS_PALETTE_FLAT not found in build_sprites.py")
    vals = [int(x) for x in re.findall(r"-?\d+", m.group(1))]
    if len(vals) != 768:
        raise RuntimeError(f"expected 768 palette ints, got {len(vals)}")
    return vals

DOS = load_dos_palette()                       # 768 flat ints (256 RGB)
SAFE_LO, SAFE_HI = 1, 197                       # inclusive static-safe range

# Palette image holding only the safe colours (for Image.quantize).
safe_rgb = DOS[SAFE_LO*3:(SAFE_HI+1)*3]
n_safe = (SAFE_HI - SAFE_LO + 1)
pal_img = Image.new("P", (1, 1))
pal_img.putpalette(safe_rgb + [0, 0, 0] * (256 - n_safe))

# ── Frames: load, find shared union content box ──────────────────
frames = {d: Image.open(RENDER / f"gun_{d:03d}.png").convert("RGBA") for d in DEGS}
ux0 = uy0 = 10**9; ux1 = uy1 = -1
for im in frames.values():
    bb = im.getbbox()
    if bb:
        ux0, uy0 = min(ux0, bb[0]), min(uy0, bb[1])
        ux1, uy1 = max(ux1, bb[2]), max(uy1, bb[3])
union = (ux0, uy0, ux1, uy1)
uw, uh = ux1 - ux0, uy1 - uy0
print(f"[quantise] union box {union}  ({uw}x{uh})")

# Scale factor from the broadside frame's own content width.
bb45 = frames[45].getbbox()
broad_w = bb45[2] - bb45[0]
scale = TARGET_BROADSIDE_W / broad_w
sw, sh = max(1, round(uw * scale)), max(1, round(uh * scale))
print(f"[quantise] broadside content w={broad_w}  scale={scale:.4f}  "
      f"-> per-frame sprite {sw}x{sh}")

def process(im: Image.Image) -> Image.Image:
    """Crop to shared union box, scale uniformly, quantise to DOS palette."""
    c = im.crop(union).resize((sw, sh), Image.LANCZOS)
    a = c.getchannel("A").point(lambda v: 255 if v >= ALPHA_THRESH else 0)
    q = c.convert("RGB").quantize(palette=pal_img, dither=Image.Dither.NONE)
    q = q.point(lambda i: i + SAFE_LO)               # safe-index -> true DOS index
    out = Image.new("P", (sw, sh), 0)                # 0 = transparent marker
    out.paste(q, (0, 0), a)                          # only where opaque
    return out

processed = {d: process(frames[d]) for d in DEGS}

# ── Pack horizontally into one sheet ─────────────────────────────
sheet_w = (sw + GAP) * len(DEGS) - GAP
sheet = Image.new("P", (sheet_w, sh), 0)
sheet.putpalette(DOS)
coords = {}
x = 0
for d in DEGS:
    sheet.paste(processed[d], (x, 0))
    coords[d] = (x, 0, sw, sh)
    x += sw + GAP

# Mark index 0 transparent so previews show through (nmlc keys on blue).
sheet.info["transparency"] = 0
sheet.save(OUT_PNG)
print(f"[quantise] wrote {OUT_PNG}  ({sheet_w}x{sh}), 8 frames")

# ── Print nml spritesets (bottom-centre registration) ────────────
# yrel seats the sprite so its bottom sits near the tile centre row;
# xrel centres it. These are first-pass offsets, tune in-game.
xrel = -(sw // 2)
yrel = -(sh - sh // 6)   # lift so roughly the rail line sits under the body
print("\n// ---- paste into warworks.nml ----")
print("// gun_<az> frames; map az->OpenTTD direction slot when wiring the engine")
for d in DEGS:
    x, y, w, h = coords[d]
    print(f'spriteset (spr_gun_{d:03d}, "sprites/gustav.png") {{ [{x}, {y}, {w}, {h}, {xrel}, {yrel}] }}')
