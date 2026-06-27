"""Composite 8 explosion frames (fire_0..7.png) above the Big Boy engine
row (big_boy_loco.png y=1, tmpl_loco cells) -> fire_eng_0..7.png.
Sheet 240x76: engine body at y=40..76, explosion band y=0..48 (overlaps).
Cell x/widths match tmpl_loco; explosion centred over each cell (clipped
to cell width on narrow head-on views — acceptable)."""
import os
from PIL import Image
HERE=os.path.dirname(__file__)
SRC=os.path.join(HERE,"big_boy_loco.png")
ENG_Y=1; CELL_H=36; LIFT=40; SHEET_W=240; H=CELL_H+LIFT
CELLS=[(1,8),(10,30),(41,48),(90,30),(121,8),(130,29),(161,48),(210,29)]
def bg(p):
    for i in range(256):
        if p[i*3:i*3+3]==[0,0,255]: return i
    return 0
def main():
    src=Image.open(SRC); pal=src.getpalette(); BG=bg(pal)
    for f in range(8):
        fire=Image.open(os.path.join(HERE,f"fire_{f}.png"))
        out=Image.new("P",(SHEET_W,H),BG); out.putpalette(pal)
        for x,w in CELLS:
            out.paste(src.crop((x,ENG_Y,x+w,ENG_Y+CELL_H)),(x,LIFT))
        px=out.load()
        for yy in range(H):
            for xx in range(SHEET_W):
                if px[xx,yy]==255: px[xx,yy]=BG
        # explosion centred over each cell, top band
        fpx=fire.load(); fw,fh=fire.size
        for x,w in CELLS:
            ox=x+(w-fw)//2; oy=0
            for fy in range(fh):
                for fx in range(fw):
                    c=fpx[fx,fy]
                    if c==BG: continue
                    tx,ty=ox+fx,oy+fy
                    if x<=tx<x+w and 0<=ty<H: px[tx,ty]=c
        out.save(os.path.join(HERE,f"fire_eng_{f}.png"))
    print("8 fire-engine composites written (240x76)")
main()
