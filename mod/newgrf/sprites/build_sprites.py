#!/usr/bin/env python3
"""
Sprite generator for the openttd-battle Outpost NewGRF.

Produces 8bpp indexed PNG sprites in the OpenTTD DOS palette. The
palette itself is loaded from the canonical .act file in the
OpenTTD source tree, so company-colour zones (indices 198..205) are
recoloured per-company at render time without any extra plumbing.

Run from anywhere:
    python3 mod/newgrf/sprites/build_sprites.py

Outputs (under mod/newgrf/sprites/):
    outpost.png   — sprite sheet referenced by warworks.nml

Design reference: design/art_notes.md
"""
from __future__ import annotations

from pathlib import Path
from PIL import Image, ImageDraw

# ── Paths ────────────────────────────────────────────────────────
HERE = Path(__file__).resolve().parent
# mod/newgrf/sprites → mod/newgrf → mod → repo root
REPO = HERE.parent.parent.parent
SOURCE_DIR = HERE / "_source"
OUTPUT_PNG = HERE / "outpost.png"

# ── OpenTTD DOS source palette ──────────────────────────────────
# This is the palette nmlc expects to see embedded in source PNGs
# (taken verbatim from nml/palette.py, the "DOS palette" entry).
# It differs from the runtime palette only at index 0, which here
# is "marker blue" (0, 0, 255) instead of transparent black — NML
# treats marker-blue pixels as the chroma key.
DOS_PALETTE_FLAT: list[int] = [
      0,   0, 255,    16,  16,  16,    32,  32,  32,    48,  48,  48,
     64,  64,  64,    80,  80,  80,   100, 100, 100,   116, 116, 116,
    132, 132, 132,   148, 148, 148,   168, 168, 168,   184, 184, 184,
    200, 200, 200,   216, 216, 216,   232, 232, 232,   252, 252, 252,
     52,  60,  72,    68,  76,  92,    88,  96, 112,   108, 116, 132,
    132, 140, 152,   156, 160, 172,   176, 184, 196,   204, 208, 220,
     48,  44,   4,    64,  60,  12,    80,  76,  20,    96,  92,  28,
    120, 120,  64,   148, 148, 100,   176, 176, 132,   204, 204, 168,
     72,  44,   4,    88,  60,  20,   104,  80,  44,   124, 104,  72,
    152, 132,  92,   184, 160, 120,   212, 188, 148,   244, 220, 176,
     64,   0,   4,    88,   4,  16,   112,  16,  32,   136,  32,  52,
    160,  56,  76,   188,  84, 108,   204, 104, 124,   220, 132, 144,
    236, 156, 164,   252, 188, 192,   252, 208,   0,   252, 232,  60,
    252, 252, 128,    76,  40,   0,    96,  60,   8,   116,  88,  28,
    136, 116,  56,   156, 136,  80,   176, 156, 108,   196, 180, 136,
     68,  24,   0,    96,  44,   4,   128,  68,   8,   156,  96,  16,
    184, 120,  24,   212, 156,  32,   232, 184,  16,   252, 212,   0,
    252, 248, 128,   252, 252, 192,    32,   4,   0,    64,  20,   8,
     84,  28,  16,   108,  44,  28,   128,  56,  40,   148,  72,  56,
    168,  92,  76,   184, 108,  88,   196, 128, 108,   212, 148, 128,
      8,  52,   0,    16,  64,   0,    32,  80,   4,    48,  96,   4,
     64, 112,  12,    84, 132,  20,   104, 148,  28,   128, 168,  44,
     28,  52,  24,    44,  68,  32,    60,  88,  48,    80, 104,  60,
    104, 124,  76,   128, 148,  92,   152, 176, 108,   180, 204, 124,
     16,  52,  24,    32,  72,  44,    56,  96,  72,    76, 116,  88,
     96, 136, 108,   120, 164, 136,   152, 192, 168,   184, 220, 200,
     32,  24,   0,    56,  28,   0,    72,  40,   4,    88,  52,  12,
    104,  64,  24,   124,  84,  44,   140, 108,  64,   160, 128,  88,
     76,  40,  16,    96,  52,  24,   116,  68,  40,   136,  84,  56,
    164,  96,  64,   184, 112,  80,   204, 128,  96,   212, 148, 112,
    224, 168, 128,   236, 188, 148,    80,  28,   4,   100,  40,  20,
    120,  56,  40,   140,  76,  64,   160, 100,  96,   184, 136, 136,
     36,  40,  68,    48,  52,  84,    64,  64, 100,    80,  80, 116,
    100, 100, 136,   132, 132, 164,   172, 172, 192,   212, 212, 224,
     40,  20, 112,    64,  44, 144,    88,  64, 172,   104,  76, 196,
    120,  88, 224,   140, 104, 252,   160, 136, 252,   188, 168, 252,
      0,  24, 108,     0,  36, 132,     0,  52, 160,     0,  72, 184,
      0,  96, 212,    24, 120, 220,    56, 144, 232,    88, 168, 240,
    128, 196, 252,   188, 224, 252,    16,  64,  96,    24,  80, 108,
     40,  96, 120,    52, 112, 132,    80, 140, 160,   116, 172, 192,
    156, 204, 220,   204, 240, 252,   172,  52,  52,   212,  52,  52,
    252,  52,  52,   252, 100,  88,   252, 144, 124,   252, 184, 160,
    252, 216, 200,   252, 244, 236,    72,  20, 112,    92,  44, 140,
    112,  68, 168,   140, 100, 196,   168, 136, 224,   200, 176, 248,
    208, 184, 255,   232, 208, 252,    60,   0,   0,    92,   0,   0,
    128,   0,   0,   160,   0,   0,   196,   0,   0,   224,   0,   0,
    252,   0,   0,   252,  80,   0,   252, 108,   0,   252, 136,   0,
    252, 164,   0,   252, 192,   0,   252, 220,   0,   252, 252,   0,
    204, 136,   8,   228, 144,   4,   252, 156,   0,   252, 176,  48,
    252, 196, 100,   252, 216, 152,     8,  24,  88,    12,  36, 104,
     20,  52, 124,    28,  68, 140,    40,  92, 164,    56, 120, 188,
     72, 152, 216,   100, 172, 224,    92, 156,  52,   108, 176,  64,
    124, 200,  76,   144, 224,  92,   224, 244, 252,   200, 236, 248,
    180, 220, 236,   132, 188, 216,    88, 152, 172,   244,   0, 244,
    245,   0, 245,   246,   0, 246,   247,   0, 247,   248,   0, 248,
    249,   0, 249,   250,   0, 250,   251,   0, 251,   252,   0, 252,
    253,   0, 253,   254,   0, 254,   255,   0, 255,    76,  24,   8,
    108,  44,  24,   144,  72,  52,   176, 108,  84,   210, 146, 126,
    252,  60,   0,   252,  84,   0,   252, 104,   0,   252, 124,   0,
    252, 148,   0,   252, 172,   0,   252, 196,   0,    64,   0,   0,
    255,   0,   0,    48,  48,   0,    64,  64,   0,    80,  80,   0,
    255, 255,   0,    32,  68, 112,    36,  72, 116,    40,  76, 120,
     44,  80, 124,    48,  84, 128,    72, 100, 144,   100, 132, 168,
    216, 244, 252,    96, 128, 164,    68,  96, 140,   255, 255, 255,
]
assert len(DOS_PALETTE_FLAT) == 768

# OpenTTD WINDOWS source palette — what some third-party GRFs (e.g.
# openttd-military-grf) ship their PNGs in. Differs from DOS at 37
# indices, mainly: the grey scale 1..9 (WIN has magenta markers,
# DOS has greys) and a few specific colour indices (32, 33, 40, 88,
# 106, 136, 215..223 etc.). Used to build a remap when lifting WIN
# sprites into our DOS-palette output PNG.
WIN_PALETTE_FLAT: list[int] = [
      0,   0, 255,   238,   0, 238,   239,   0, 239,   240,   0, 240,
    241,   0, 241,   242,   0, 242,   243,   0, 243,   244,   0, 244,
    245,   0, 245,   246,   0, 246,   168, 168, 168,   184, 184, 184,
    200, 200, 200,   216, 216, 216,   232, 232, 232,   252, 252, 252,
     52,  60,  72,    68,  76,  92,    88,  96, 112,   108, 116, 132,
    132, 140, 152,   156, 160, 172,   176, 184, 196,   204, 208, 220,
     48,  44,   4,    64,  60,  12,    80,  76,  20,    96,  92,  28,
    120, 120,  64,   148, 148, 100,   176, 176, 132,   204, 204, 168,
    100, 100, 100,   116, 116, 116,   104,  80,  44,   124, 104,  72,
    152, 132,  92,   184, 160, 120,   212, 188, 148,   244, 220, 176,
    132, 132, 132,    88,   4,  16,   112,  16,  32,   136,  32,  52,
    160,  56,  76,   188,  84, 108,   204, 104, 124,   220, 132, 144,
    236, 156, 164,   252, 188, 192,   252, 208,   0,   252, 232,  60,
    252, 252, 128,    76,  40,   0,    96,  60,   8,   116,  88,  28,
    136, 116,  56,   156, 136,  80,   176, 156, 108,   196, 180, 136,
     68,  24,   0,    96,  44,   4,   128,  68,   8,   156,  96,  16,
    184, 120,  24,   212, 156,  32,   232, 184,  16,   252, 212,   0,
    252, 248, 128,   252, 252, 192,    32,   4,   0,    64,  20,   8,
     84,  28,  16,   108,  44,  28,   128,  56,  40,   148,  72,  56,
    168,  92,  76,   184, 108,  88,   196, 128, 108,   212, 148, 128,
      8,  52,   0,    16,  64,   0,    32,  80,   4,    48,  96,   4,
     64, 112,  12,    84, 132,  20,   104, 148,  28,   128, 168,  44,
     64,  64,  64,    44,  68,  32,    60,  88,  48,    80, 104,  60,
    104, 124,  76,   128, 148,  92,   152, 176, 108,   180, 204, 124,
     16,  52,  24,    32,  72,  44,    56,  96,  72,    76, 116,  88,
     96, 136, 108,   120, 164, 136,   152, 192, 168,   184, 220, 200,
     32,  24,   0,    56,  28,   0,    80,  80,  80,    88,  52,  12,
    104,  64,  24,   124,  84,  44,   140, 108,  64,   160, 128,  88,
     76,  40,  16,    96,  52,  24,   116,  68,  40,   136,  84,  56,
    164,  96,  64,   184, 112,  80,   204, 128,  96,   212, 148, 112,
    224, 168, 128,   236, 188, 148,    80,  28,   4,   100,  40,  20,
    120,  56,  40,   140,  76,  64,   160, 100,  96,   184, 136, 136,
     36,  40,  68,    48,  52,  84,    64,  64, 100,    80,  80, 116,
    100, 100, 136,   132, 132, 164,   172, 172, 192,   212, 212, 224,
     48,  48,  48,    64,  44, 144,    88,  64, 172,   104,  76, 196,
    120,  88, 224,   140, 104, 252,   160, 136, 252,   188, 168, 252,
      0,  24, 108,     0,  36, 132,     0,  52, 160,     0,  72, 184,
      0,  96, 212,    24, 120, 220,    56, 144, 232,    88, 168, 240,
    128, 196, 252,   188, 224, 252,    16,  64,  96,    24,  80, 108,
     40,  96, 120,    52, 112, 132,    80, 140, 160,   116, 172, 192,
    156, 204, 220,   204, 240, 252,   172,  52,  52,   212,  52,  52,
    252,  52,  52,   252, 100,  88,   252, 144, 124,   252, 184, 160,
    252, 216, 200,   252, 244, 236,    72,  20, 112,    92,  44, 140,
    112,  68, 168,   140, 100, 196,   168, 136, 224,   200, 176, 248,
    208, 184, 255,   232, 208, 252,    60,   0,   0,    92,   0,   0,
    128,   0,   0,   160,   0,   0,   196,   0,   0,   224,   0,   0,
    252,   0,   0,   252,  80,   0,   252, 108,   0,   252, 136,   0,
    252, 164,   0,   252, 192,   0,   252, 220,   0,   252, 252,   0,
    204, 136,   8,   228, 144,   4,   252, 156,   0,   252, 176,  48,
    252, 196, 100,   252, 216, 152,     8,  24,  88,    12,  36, 104,
     20,  52, 124,    28,  68, 140,    40,  92, 164,    56, 120, 188,
     72, 152, 216,   100, 172, 224,    92, 156,  52,   108, 176,  64,
    124, 200,  76,   144, 224,  92,   224, 244, 252,   200, 236, 248,
    180, 220, 236,   132, 188, 216,    88, 152, 172,    16,  16,  16,
     32,  32,  32,    32,  68, 112,    36,  72, 116,    40,  76, 120,
     44,  80, 124,    48,  84, 128,    72, 100, 144,   100, 132, 168,
    216, 244, 252,    96, 128, 164,    68,  96, 140,    76,  24,   8,
    108,  44,  24,   144,  72,  52,   176, 108,  84,   210, 146, 126,
    252,  60,   0,   252,  84,   0,   252, 104,   0,   252, 124,   0,
    252, 148,   0,   252, 172,   0,   252, 196,   0,    64,   0,   0,
    255,   0,   0,    48,  48,   0,    64,  64,   0,    80,  80,   0,
    255, 255,   0,   148, 148, 148,   247,   0, 247,   248,   0, 248,
    249,   0, 249,   250,   0, 250,   251,   0, 251,   252,   0, 252,
    253,   0, 253,   254,   0, 254,   255,   0, 255,   255, 255, 255,
]
assert len(WIN_PALETTE_FLAT) == 768


def build_win_to_dos_remap() -> list[int]:
    """
    Build a 256-entry table that maps each WIN palette index to its
    equivalent DOS palette index.

    The WIN palette encodes indices 1..9 as `(X, 0, X)` magenta
    sentinels — the engine substitutes the actual shadow/grey shades
    at render time. The DOS palette puts the same greys at the same
    indices 1..9 directly (no sentinel). So the semantic mapping is
    IDENTITY for indices 1..9: a WIN-palette sprite using idx 7 for
    shadow should end up at DOS idx 7 (which is the correct shadow
    grey), NOT at DOS idx 215 (which happens to share the magenta
    RGB but means something entirely different).

    WIN idx 255 = pure white (255, 255, 255) is used by the FIRS
    sprite sheets as filler/padding around real sprites. It would
    otherwise render as pure white in the GRF, which (a) looks like
    a white background behind the building and (b) is a reserved
    animation-cycle index in OpenTTD. Map it to TRANS (idx 0) so
    those padding pixels disappear. Legitimate near-white highlights
    inside the sprite use idx 15 (RGB 252, 252, 252) — those are
    preserved unchanged.

    For every other index we do an RGB lookup so the few differing
    colours (WIN 32/33/40/88/106/136/... etc.) land on the correct
    DOS index.
    """
    dos_lookup: dict[tuple[int, int, int], int] = {}
    for i in range(256):
        rgb = (DOS_PALETTE_FLAT[i * 3],
               DOS_PALETTE_FLAT[i * 3 + 1],
               DOS_PALETTE_FLAT[i * 3 + 2])
        dos_lookup.setdefault(rgb, i)
    remap = list(range(256))
    for i in range(256):
        # WIN indices 1..9 are the sentinel grey range — semantic
        # identity mapping, not RGB lookup.
        if 1 <= i <= 9:
            remap[i] = i
            continue
        # WIN idx 255 = pure-white sprite-sheet padding → transparent.
        if i == 255:
            remap[i] = TRANS
            continue
        win_rgb = (WIN_PALETTE_FLAT[i * 3],
                   WIN_PALETTE_FLAT[i * 3 + 1],
                   WIN_PALETTE_FLAT[i * 3 + 2])
        if win_rgb in dos_lookup:
            remap[i] = dos_lookup[win_rgb]
    return remap


def lift_win_sprite(source_path: Path,
                    crop: tuple[int, int, int, int]) -> Image.Image:
    """
    Open a Windows-palette PNG, crop the given region, and return a
    new Image with the crop remapped into the DOS palette. The
    returned image is in mode "P" with the DOS palette attached so
    it can be composited into our output canvas directly.
    """
    src = Image.open(source_path)
    if src.mode != "P":
        raise RuntimeError(f"{source_path} is not an indexed PNG")
    cropped = src.crop(crop)
    remap = build_win_to_dos_remap()
    # Apply remap via Image.point. Pillow's .point on mode P
    # operates per-index 0..255 and returns mode P.
    remapped = cropped.point(remap)
    # Reattach the DOS palette so NML accepts it.
    remapped.putpalette(DOS_PALETTE_FLAT)
    remapped.info["transparency"] = TRANS
    return remapped

# ── Palette indices used in this script ──────────────────────────
# Verified against the DOS source palette above. Where shown, the RGB
# is the source-palette value (what nmlc sees in the PNG); at render
# time the engine substitutes the runtime palette which is the same
# except at index 0 (transparent).
TRANS        = 0    # marker blue in source; transparent at runtime
BLACK        = 1    # ( 16, 16, 16)
GREY_DARK    = 4    # ( 64, 64, 64)
GREY_MID     = 7    # (116,116,116)
GREY_LIGHT   = 10   # (168,168,168)
# Brown/wood family — verified from the embedded palette:
#   index 60 = (68, 24, 0)    very dark wood
#   index 61 = (96, 44, 4)
#   index 62 = (128, 68, 8)
#   index 63 = (156, 96, 16)
#   index 64 = (184, 120, 24) mid wood, warm
#   index 65 = (212, 156, 32)
WOOD_DARKEST = 60
WOOD_DARK    = 61
WOOD_MID     = 62
WOOD_WARM    = 63
WOOD_LIGHT   = 64
# Canvas/khaki family — used for the command tent:
#   index 32 = (72, 44, 4)      darkest brown
#   index 33 = (88, 60, 20)
#   index 34 = (104, 80, 44)
#   index 35 = (124, 104, 72)   shadow side of tent
#   index 36 = (152, 132, 92)   tent darker side / canvas in shadow
#   index 37 = (184, 160, 120)  tent main canvas
#   index 38 = (212, 188, 148)  tent highlight
#   index 39 = (244, 220, 176)  brightest beige
CANVAS_DARK     = 35
CANVAS_SHADOW   = 36
CANVAS_MAIN     = 37
CANVAS_LIGHT    = 38
CANVAS_HIGHLIGHT = 39
# Company-colour-1 source range. The roof uses these indices; the
# NML spritelayout applies a recolour palette (PALETTE_CC_* + founder
# colour) that remaps this range to the owning company's primary
# colour at render time. The literal values here are blue shades but
# the engine never displays them — they are pure remap markers.
#   index 198 = ( 8, 24, 88)   darkest
#   index 205 = (100,172,224)  lightest
CC1_DARKEST  = 198
CC1_DARK     = 199
CC1_MID_DARK = 200
CC1_MID      = 201
CC1_MID_LIGHT = 202
CC1_LIGHT    = 203
CC1_LIGHTER  = 204
CC1_LIGHTEST = 205

# ── Geometry ────────────────────────────────────────────────────
# OpenTTD's tile sprite is a 2:1 dimetric diamond, 64 wide × 31 tall.
# Vertices, with (0,0) at top-left of the bounding rect:
#     North = (32,  0)
#     East  = (63, 15)
#     South = (32, 30)
#     West  = ( 0, 15)
# Building sprites extend above the diamond. 1 height level = 8 px.
TILE_W = 64
TILE_H = 31
Z_PX = 8

# ── Palette loader ──────────────────────────────────────────────
def load_palette() -> tuple[list[int], int]:
    """
    Returns (flat_palette_768_bytes, transparent_index).

    Uses the embedded DOS source palette (above) — NML validates the
    PNG's palette byte-for-byte against this exact sequence, so any
    deviation (including using palette.act, which has a different
    index-0 RGB) is rejected.
    """
    return list(DOS_PALETTE_FLAT), TRANS


# ── Drawing helpers ─────────────────────────────────────────────
def new_canvas(w: int, h: int, palette: list[int]) -> Image.Image:
    img = Image.new("P", (w, h), TRANS)
    img.putpalette(palette)
    # Mark index 0 as transparent in the saved PNG.
    img.info["transparency"] = TRANS
    return img


# Dimetric world→screen projection.
# World coordinates inside one tile are (wx, wy) in [0, 1] × [0, 1],
# with (0, 0) at the tile's NORTH corner. Z is height in pixels
# (z=0 at the ground plane).
#
# Tile north corner sits at PNG position (TILE_N_PX_X, TILE_N_PX_Y).
# A world delta (dwx, dwy, dz) maps to a screen delta of:
#     dx = +32·dwx - 32·dwy
#     dy = +16·dwx + 16·dwy - dz
# i.e. each unit east goes (+32, +16), each unit south-west of the
# north corner (i.e. world +y) goes (-32, +16), and +Z is straight up.
#
# Canvas H = 96, TILE_N_PX_Y = 65 leaves room for a building up to
# 75 px tall above the tile centre — enough for the AFB control
# tower we lifted from openttd-military-grf.
TILE_N_PX_X = 32
TILE_N_PX_Y = 65   # tile diamond fills y=65..95

def w2p(wx: float, wy: float, z: float = 0) -> tuple[int, int]:
    """World (wx, wy, z) → PNG (px, py)."""
    px = TILE_N_PX_X + int(round(32 * wx - 32 * wy))
    py = TILE_N_PX_Y + int(round(16 * wx + 16 * wy - z))
    return px, py


# ── Geometry helpers ────────────────────────────────────────────
def _box_corners(fp_N: tuple[float, float], fp_E: tuple[float, float],
                 fp_S: tuple[float, float], fp_W: tuple[float, float],
                 z_lo: int, z_hi: int) -> dict:
    """
    Project an axis-aligned box's eight corners into PNG coords.
    Returns a dict with keys 'top_N','top_E','top_S','top_W' and
    matching 'bot_*' for the lower face.
    """
    return {
        "top_N": w2p(*fp_N, z_hi), "bot_N": w2p(*fp_N, z_lo),
        "top_E": w2p(*fp_E, z_hi), "bot_E": w2p(*fp_E, z_lo),
        "top_S": w2p(*fp_S, z_hi), "bot_S": w2p(*fp_S, z_lo),
        "top_W": w2p(*fp_W, z_hi), "bot_W": w2p(*fp_W, z_lo),
    }


# ── Centre-tile sprite (Phase 1) — lifted AFB control tower ─────
# The procedural compound below (`make_compound_sprite_procedural`)
# is preserved for reference and for future use if we ever need to
# regenerate the previous look; it is no longer the default output.
def make_centre_sprite(palette: list[int]) -> Image.Image:
    """
    Centre-tile building sprite, sourced from openttd-military-grf
    (`air_airport_afb.png`, bottom-left control tower).

    Canvas: 64 × 96. Tile diamond at PNG y=65..95 (handled by NML's
    GROUNDSPRITE_CLEARED so the canvas itself stays transparent in
    that region). Tower occupies the upper portion of the canvas
    with its base row at y=80 (tile-centre row) and top at y=6.

    NML spriteset offset: xrel=-32, yrel=-65 — anchors the canvas's
    (32, 65) at the tile's world-space north corner.

    Roof and corner markers of the tower are remapped from the
    AFB's grey/red into the CC1 palette range (198..205) so the
    tower carries the owning company's primary colour. Body of the
    tower remains the original light-concrete grey.
    """
    W, H = 64, 96
    img = new_canvas(W, H, palette)

    # Lift the tower from the AFB sprite sheet. Bounding box of the
    # tower's non-transparent pixels in the source, found via
    # connected-component analysis:
    #     x = 15..48 (inclusive)  →  width 34
    #     y = 315..389 (inclusive) → height 75
    tower = lift_win_sprite(
        SOURCE_DIR / "air_airport_afb.png",
        crop=(15, 315, 49, 390),   # PIL crop right/bottom are exclusive
    )
    # Centre the tower horizontally on the canvas (tile-centre x=32).
    # Place its bottom row at y=83 — 3 px below the tile-centre row
    # (y=80). The AFB tower has its visible "ground line" near the
    # bottom of the sprite but with a small concrete plinth; planting
    # the plinth into the south half of the tile diamond seats the
    # building flush with the ground sprite at default zoom, matching
    # how vanilla industries (factory, warehouse) sit on their tiles.
    paste_x = (W - tower.width) // 2          # 15
    paste_y = 83 - tower.height + 1           # 83 − 75 + 1 = 9
    img.paste(tower, (paste_x, paste_y),
              mask=tower.point(lambda v: 255 if v != TRANS else 0,
                               mode="L"))

    # CC1 marking: the AFB tower has small RED corner markers at the
    # top of the observation deck (single-pixel posts that read as
    # "marker lights"). Remap those pure-red pixels to a mid CC1
    # index so they recolour to the company's primary colour. This
    # gives a visible company-identity accent at the top of the
    # silhouette without repainting the whole roof.
    #
    # The AFB sprite uses DOS palette index 240 (pure red, RGB
    # 255, 0, 0) for those markers — verified by probing the
    # remapped sprite.
    px = img.load()
    red_accent_indices = {240}
    cc1_replacement    = CC1_LIGHT
    for y in range(paste_y, paste_y + tower.height):
        for x in range(paste_x, paste_x + tower.width):
            if px[x, y] in red_accent_indices:
                px[x, y] = cc1_replacement

    return img


# Back-compat alias kept so older NML / callers referencing the
# procedural compound still work if they're around.
def make_compound_sprite_procedural(palette: list[int]) -> Image.Image:
    """
    Single industry tile sprite: command compound.
      • Small guard tower in the NE quarter (~4 height levels tall).
        Flat roof in company colour (CC1 palette range).
      • Large command tent (marquee) in the SW half of the tile
        (~2 height levels tall, canvas-coloured pyramid roof).

    Scale: total silhouette ≤ ~32 px tall, comparable to OpenGFX
    medium houses / the theater building. The tower is the visual
    anchor for company identity; the tent gives the "temporary field
    encampment" feel without dominating.

    Drawing order: tower first (in the back, NE), then tent in
    front of it (SW). The two footprints don't overlap on the tile.

    Canvas: 64 × 80. Tile diamond fills the bottom 31 rows
    (y=49..79). Tower roof top at ~y=27. Spriteset offset in NML is
    xrel=-32, yrel=-49 so the sprite's top-left projects 32 px west
    and 49 px north of the tile's world-space north corner.
    """
    W, H = 64, 80
    img = new_canvas(W, H, palette)
    d = ImageDraw.Draw(img)

    # ──────────────────────────────────────────────────────────────
    # 1. Guard tower — NE quarter of the tile.
    # Footprint ~0.35 × 0.35 in the NE corner area.
    # ──────────────────────────────────────────────────────────────
    tw_fp_N = (0.55, 0.10)
    tw_fp_E = (0.90, 0.10)
    tw_fp_S = (0.90, 0.45)
    tw_fp_W = (0.55, 0.45)

    z_tw_cabin_bot = 8     # 1 height level of legs
    z_tw_cabin_top = 24    # 2 height levels of cabin
    z_tw_roof_top  = 32    # 1 height level of roof slab. Tower cap.

    # Legs at the four footprint corners — 1 px wide.
    def _draw_leg(wxwy: tuple[float, float], z_top: int, colour: int) -> None:
        x_top, y_top = w2p(*wxwy, z_top)
        x_bot, y_bot = w2p(*wxwy, 0)
        d.line([(x_top, y_top), (x_bot, y_bot)], fill=colour)

    # Back legs first; cabin overdraws what should be hidden.
    _draw_leg(tw_fp_N, z_tw_cabin_bot, WOOD_DARKEST)
    _draw_leg(tw_fp_E, z_tw_cabin_bot, WOOD_DARK)
    _draw_leg(tw_fp_W, z_tw_cabin_bot, WOOD_DARK)

    # Cabin box.
    tw_cabin = _box_corners(tw_fp_N, tw_fp_E, tw_fp_S, tw_fp_W,
                            z_tw_cabin_bot, z_tw_cabin_top)
    # SE face (right side of cabin)
    d.polygon([tw_cabin["top_E"], tw_cabin["top_S"],
               tw_cabin["bot_S"], tw_cabin["bot_E"]],
              fill=WOOD_MID, outline=BLACK)
    # SW face (left side of cabin) — slightly lighter
    d.polygon([tw_cabin["top_W"], tw_cabin["top_S"],
               tw_cabin["bot_S"], tw_cabin["bot_W"]],
              fill=WOOD_LIGHT, outline=BLACK)

    # Front (S) leg, drawn over cabin's bottom front corner so it
    # reads as being in front of the cabin's lower edge.
    _draw_leg(tw_fp_S, z_tw_cabin_bot, WOOD_WARM)

    # Roof slab — flat, CC1.
    tw_roof = _box_corners(tw_fp_N, tw_fp_E, tw_fp_S, tw_fp_W,
                           z_tw_cabin_top, z_tw_roof_top)
    # Roof SE thin face
    d.polygon([tw_roof["top_E"], tw_roof["top_S"],
               tw_roof["bot_S"], tw_roof["bot_E"]],
              fill=CC1_DARK, outline=BLACK)
    # Roof SW thin face
    d.polygon([tw_roof["top_W"], tw_roof["top_S"],
               tw_roof["bot_S"], tw_roof["bot_W"]],
              fill=CC1_DARKEST, outline=BLACK)
    # Roof top diamond
    d.polygon([tw_roof["top_N"], tw_roof["top_E"],
               tw_roof["top_S"], tw_roof["top_W"]],
              fill=CC1_MID, outline=BLACK)

    # ──────────────────────────────────────────────────────────────
    # 2. Command tent (marquee) — SW half of the tile.
    # Footprint ~0.50 × 0.50 in the SW corner area.
    # Pyramid-roof tent: rectangular base + 4-sided pyramidal roof
    # meeting at a centre apex.
    # ──────────────────────────────────────────────────────────────
    tn_fp_N = (0.05, 0.40)
    tn_fp_E = (0.55, 0.40)
    tn_fp_S = (0.55, 0.95)
    tn_fp_W = (0.05, 0.95)

    z_tn_wall_top = 6      # short canvas walls
    z_tn_apex     = 14     # pyramid apex — total tent height 14 px

    # Walls box.
    tn_walls = _box_corners(tn_fp_N, tn_fp_E, tn_fp_S, tn_fp_W,
                            0, z_tn_wall_top)
    # Wall SE face
    d.polygon([tn_walls["top_E"], tn_walls["top_S"],
               tn_walls["bot_S"], tn_walls["bot_E"]],
              fill=CANVAS_SHADOW, outline=BLACK)
    # Wall SW face — slightly lighter
    d.polygon([tn_walls["top_W"], tn_walls["top_S"],
               tn_walls["bot_S"], tn_walls["bot_W"]],
              fill=CANVAS_MAIN, outline=BLACK)

    # Pyramid roof.
    # Apex at the geometric centre of the footprint, lifted to
    # z=z_tn_apex.
    apex_wx = (tn_fp_N[0] + tn_fp_S[0]) / 2
    apex_wy = (tn_fp_N[1] + tn_fp_S[1]) / 2
    apex = w2p(apex_wx, apex_wy, z_tn_apex)
    # Eave corners (top of the walls).
    eave_N = tn_walls["top_N"]
    eave_E = tn_walls["top_E"]
    eave_S = tn_walls["top_S"]
    eave_W = tn_walls["top_W"]
    # Visible roof faces (the two facing south): SE pitch + SW pitch.
    # SE pitch: triangle apex-eave_E-eave_S
    d.polygon([apex, eave_E, eave_S], fill=CANVAS_LIGHT, outline=BLACK)
    # SW pitch: triangle apex-eave_S-eave_W
    d.polygon([apex, eave_S, eave_W], fill=CANVAS_HIGHLIGHT, outline=BLACK)
    # NE and NW pitches face away from the viewer — partly visible at
    # the top edges. Draw thin slivers so the silhouette reads as a
    # full pyramid, not a triangle.
    # NE pitch: apex-eave_N-eave_E (back-right)
    d.polygon([apex, eave_N, eave_E], fill=CANVAS_SHADOW)
    # NW pitch: apex-eave_W-eave_N (back-left)
    d.polygon([apex, eave_W, eave_N], fill=CANVAS_DARK)
    # Re-outline the visible silhouette of the roof so the front
    # pitches keep their crisp edges after the back pitches were
    # drawn over them above (we drew apex→eave_E/eave_S/eave_W
    # earlier with outline=BLACK, but the back pitches re-fill
    # apex→eave_N→eave_E and apex→eave_W→eave_N, which can clobber
    # the apex pixel and the ridge lines from apex to eave_E/eave_W).
    d.line([apex, eave_E], fill=BLACK)
    d.line([apex, eave_S], fill=BLACK)
    d.line([apex, eave_W], fill=BLACK)

    return img


# Back-compat alias so older callers (and the NML spriteset which
# names `spr_tower`) keep working unchanged.
make_tower_sprite = make_centre_sprite


# ── Stockpile assets (lifted from FIRS, GPL-2.0) ────────────────
def tight_crop(img: Image.Image) -> Image.Image:
    """Crop transparent borders off an indexed image."""
    import numpy as np
    arr = np.array(img)
    mask = arr != 0
    ys = np.where(mask.any(axis=1))[0]
    xs = np.where(mask.any(axis=0))[0]
    if len(ys) == 0:
        return img
    return img.crop((int(xs.min()), int(ys.min()),
                     int(xs.max()) + 1, int(ys.max()) + 1))


def make_crates_sprite() -> Image.Image:
    """A — crates + I-beams pile from FIRS builders_yard."""
    return tight_crop(lift_win_sprite(
        SOURCE_DIR / "builders_yard.png", (0, 0, 75, 80)))


def make_pallets_sprite() -> Image.Image:
    """
    C — two-pallet stack from FIRS timber_yard.png at source
    (152, 100)-(187, 120). Previous crop at (270..320, 100..150)
    only caught the right edge of a wider two-stack composition at
    x=292..351 and looked badly truncated in-game; this region
    contains a complete single stack of two pallets side-by-side
    with no padding or neighbours to worry about.
    """
    return tight_crop(lift_win_sprite(
        SOURCE_DIR / "timber_yard.png", (152, 100, 188, 121)))


def make_hut_full_sprite() -> Image.Image:
    """D-full — Nissen hut with closed grey door, from FIRS supply_yard."""
    return tight_crop(lift_win_sprite(
        SOURCE_DIR / "supply_yard.png", (83, 20, 140, 75)))


def make_hut_full_mirror_sprite() -> Image.Image:
    """
    D-full mirrored — the closed-door Nissen hut flipped left-right so
    its door faces the opposite direction. Used by the Barracks for the
    far row of huts, so both rows' doors face the central parade ground
    (Stage 1.5 §11 Barracks layout). No new external source — a flip of
    make_hut_full_sprite().
    """
    return make_hut_full_sprite().transpose(Image.Transpose.FLIP_LEFT_RIGHT)


def make_hut_empty_sprite() -> Image.Image:
    """
    D-empty — same hut as `make_hut_full_sprite` but with the
    front-left arched door panel repainted near-black so it reads
    as an open doorway with a dark interior.

    The hut's door (the big arched end-wall on the front-left of
    the silhouette) shares palette indices 17..20 with several
    small "window slits" along the long facade. We restrict the
    repaint to the x ≤ ~17 region so only the door is touched and
    the front-facing windows keep their crisp dark-blue look.

    Coordinates are calibrated for the current tight crop size
    (about 57 wide × 38 tall after filtering pure-white padding);
    the bounds are intentionally a bit generous in case the source
    shifts by a pixel or two when the crop is re-derived.
    """
    import numpy as np
    full = make_hut_full_sprite()
    arr = np.array(full)
    H, W = arr.shape
    door_panel_indices = {17, 18, 19, 20}
    # Tight rectangle around the door (left end of the hut),
    # excluding the window slits which sit on the long facade
    # further right.
    door_x_lo, door_x_hi = 0, 18
    door_y_lo, door_y_hi = 10, 32
    for y in range(door_y_lo, min(door_y_hi, H)):
        for x in range(door_x_lo, min(door_x_hi, W)):
            if int(arr[y, x]) in door_panel_indices:
                arr[y, x] = BLACK
    out = Image.fromarray(arr, mode="P")
    out.putpalette(DOS_PALETTE_FLAT)
    out.info["transparency"] = TRANS
    return out


# ── Sprite-sheet packing ────────────────────────────────────────
SHEET_GAP = 4  # px of transparent gutter between sprites in the sheet


def offset_for_anchor(sprite_w: int, sprite_h: int,
                      anchor_screen_y: int = 30) -> tuple[int, int]:
    """
    Compute NML spriteset (xrel, yrel) so the sprite's BOTTOM ROW
    lines up with screen Y = (tile-north-corner-y + anchor_screen_y).

    Useful anchor values:
       0  →  tile-NORTH corner   (the very top of the tile diamond)
      15  →  tile centre         (where horizontal centre line lives)
      30  →  tile-SOUTH corner   (default — standard OpenTTD industry
                                  building anchoring; the foundation
                                  of the building plants on the
                                  southernmost point of the tile)

    The horizontal centre is anchored to the tile's vertical centre
    line (x = -sprite_w / 2 from the tile reference point), which
    matches how vanilla industry buildings centre on their tile.
    """
    xrel = -(sprite_w // 2)
    yrel = anchor_screen_y - sprite_h + 1
    return xrel, yrel


def pack_sprite_sheet(sprites: list[tuple[str, Image.Image, int]],
                       palette: list[int]) -> tuple[Image.Image, dict]:
    """
    Lay sprites out in a single horizontal row with a gap between
    them. Returns the packed sheet plus a metadata dict mapping
    each sprite's name to a tuple of NML spriteset parameters:
        (xpos, ypos, xsize, ysize, xrel, yrel)
    which is exactly the 6-tuple inside a spriteset [..] block.

    The third element of each `(name, image, anchor_y)` tuple says
    where on the tile (in screen Y, relative to the tile's north
    corner) the sprite's BOTTOM ROW should sit:
       0  = tile north (top of diamond)
      15  = tile centre
      30  = tile south corner   (default — vanilla industry-style)
    """
    total_w = sum(im.width for _, im, _ in sprites) + \
              SHEET_GAP * (len(sprites) + 1)
    total_h = max(im.height for _, im, _ in sprites) + SHEET_GAP * 2
    sheet = new_canvas(total_w, total_h, palette)
    metadata: dict[str, tuple[int, int, int, int, int, int]] = {}
    cursor_x = SHEET_GAP
    for name, im, anchor_y in sprites:
        y = total_h - SHEET_GAP - im.height
        mask = im.point(lambda v: 255 if v != TRANS else 0, mode="L")
        sheet.paste(im, (cursor_x, y), mask=mask)
        xrel, yrel = offset_for_anchor(im.width, im.height, anchor_y)
        metadata[name] = (cursor_x, y, im.width, im.height, xrel, yrel)
        cursor_x += im.width + SHEET_GAP
    return sheet, metadata


# ── Main ────────────────────────────────────────────────────────
def main() -> None:
    palette, _ = load_palette()
    # Order: tower first (legacy first sprite), then the three
    # stockpile types in {A, C, D_full, D_empty} order.
    sprites = [
        # name              image                                    anchor_screen_y
        # Tower: bottom planted at tile-centre + 3 (user-confirmed
        # "perfectly centered"). 18 = 15 + 3, where 15 is tile centre.
        ("spr_tower",       tight_crop(make_centre_sprite(palette)),  18),
        # Perimeter buildings: anchor to tile south corner — the
        # standard placement for vanilla-style industry buildings.
        # The concrete pad / pile base sits flush with the bottom of
        # the tile diamond rather than floating mid-tile.
        #
        # Crates / pallets are pile-shaped — no foundation, bottom
        # row is the lowest piece sitting on the ground. Anchoring
        # them at the tile-south corner makes them visually sit too
        # far down on the tile diamond. Lifted slightly upward so
        # the centre of the pile lands near the tile centre.
        ("spr_crates",      make_crates_sprite(),                     24),
        ("spr_pallets",     make_pallets_sprite(),                    22),
        # Huts have a concrete pad baked into the sprite that already
        # represents the tile footprint — anchor flush with tile south.
        ("spr_hut_full",    make_hut_full_sprite(),                   30),
        ("spr_hut_empty",   make_hut_empty_sprite(),                  30),
        # Mirrored closed-door hut for the Barracks far row (Stage 1.5).
        ("spr_hut_full_mirror", make_hut_full_mirror_sprite(),        30),
    ]
    sheet, metadata = pack_sprite_sheet(sprites, palette)

    OUTPUT_PNG.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(OUTPUT_PNG, transparency=TRANS, optimize=False)
    print(f"wrote {OUTPUT_PNG.relative_to(REPO)} "
          f"({sheet.width}×{sheet.height})")

    # Print the NML spriteset declarations so they can be pasted
    # straight into warworks.nml after any sprite resize.
    print("\nNML spriteset declarations:")
    for name, (x, y, w, h, dx, dy) in metadata.items():
        print(f'  spriteset (' + name + ', "sprites/outpost.png") {{')
        print(f'      [{x}, {y}, {w}, {h}, {dx}, {dy}]')
        print(f'  }}')


if __name__ == "__main__":
    main()
