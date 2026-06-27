"""
Build 41 numbered-tender composites (numbered_tender_00..40.png) from the
Big Boy tender row (big_boy_loco.png, tmpl_loco row y=128) with a shell-count
numeral painted above each of the 8 direction cells.

Self-contained: digits drawn directly in the Big Boy palette (black =
index 215), so no dependency on the GBL-palette numeral PNGs.

Sheet: 240x54. Tender cells copied to y=18..54; numeral band y=0..18.
Cell x/widths match tmpl_loco (engine/tender layout).
"""
import os
from PIL import Image

HERE = os.path.dirname(__file__)
SRC  = os.path.join(HERE, "big_boy_loco.png")
ROW_Y = 128          # tender row top in big_boy_loco.png
CELL_H = 36          # tallest cell; copy this many rows (blue fills shorter)
LIFT = 18            # numeral headroom
BLACK = 215          # (16,16,16) in big_boy palette

# tmpl_loco cells: (x, width)
CELLS = [(1,8),(10,30),(41,48),(90,30),(121,8),(130,29),(161,48),(210,29)]
SHEET_W = 240

DIGITS = {
 "0":["XXXXX","X...X","X...X","X...X","X...X","X...X","XXXXX"],
 "1":["..X..",".XX..","..X..","..X..","..X..","..X..",".XXX."],
 "2":["XXXXX","....X","....X","XXXXX","X....","X....","XXXXX"],
 "3":["XXXXX","....X","....X","XXXXX","....X","....X","XXXXX"],
 "4":["X...X","X...X","X...X","XXXXX","....X","....X","....X"],
 "5":["XXXXX","X....","X....","XXXXX","....X","....X","XXXXX"],
 "6":["XXXXX","X....","X....","XXXXX","X...X","X...X","XXXXX"],
 "7":["XXXXX","....X","...X.","..X..",".X...",".X...",".X..."],
 "8":["XXXXX","X...X","X...X","XXXXX","X...X","X...X","XXXXX"],
 "9":["XXXXX","X...X","X...X","XXXXX","....X","....X","XXXXX"],
}
DW,DH,GAP = 5,7,1

def bg_index(pal):
    for i in range(256):
        if pal[i*3:i*3+3]==[0,0,255]: return i
    return 0

def main():
    src = Image.open(SRC); assert src.mode=="P"
    pal = src.getpalette(); bg = bg_index(pal)
    H = CELL_H + LIFT
    for n in range(41):
        out = Image.new("P",(SHEET_W,H),bg); out.putpalette(pal)
        # tender cells
        for x,w in CELLS:
            cell = src.crop((x,ROW_Y,x+w,ROW_Y+CELL_H))
            out.paste(cell,(x,LIFT))
        # numeral centred over each cell, in numeral band
        px = out.load()
        # remap pure-white (idx 255) -> transparent bg.  Source crop below
        # the tender body is white; would render as a solid white square.
        for yy in range(H):
            for xx in range(SHEET_W):
                if px[xx,yy]==255: px[xx,yy]=bg
        digs = str(n)
        tw = len(digs)*DW + (len(digs)-1)*GAP
        ny = 12
        # Clear a protective band down through the number rows so no tender
        # body / CC-stripe pixel sits beside the digits (was showing as
        # "stray pixels to the right of the number").  Below this stays.
        for yy in range(0, ny+DH+1):
            for xx in range(SHEET_W):
                if px[xx,yy]!=BLACK: px[xx,yy]=bg
        for x,w in CELLS:
            nx = x + (w - tw)//2
            for di,d in enumerate(digs):
                gx = nx + di*(DW+GAP)
                for ry,row in enumerate(DIGITS[d]):
                    for rx,ch in enumerate(row):
                        if ch=="X":
                            xx,yy = gx+rx, ny+ry
                            if 0<=xx<SHEET_W and 0<=yy<H: px[xx,yy]=BLACK
        out.save(os.path.join(HERE,f"numbered_tender_{n:02d}.png"),"PNG")
    print(f"Wrote 41 numbered-tender composites ({SHEET_W}x{H}).")

main()
