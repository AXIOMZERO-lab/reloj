"""Build an original bridge symbol ICO using only the Python standard library."""
import math
import struct
from pathlib import Path

BG=(16,23,34)
FG=(67,226,188)
WHITE=(240,247,252)

def segment_distance(px,py,x1,y1,x2,y2):
    dx,dy=x2-x1,y2-y1
    t=max(0,min(1,((px-x1)*dx+(py-y1)*dy)/(dx*dx+dy*dy)))
    return math.hypot(px-(x1+t*dx),py-(y1+t*dy))

def sample(x,y):
    # dark rounded tile; a bridge with two pillars and the arched span
    dx=max(abs(x-32)-21,0)
    dy=max(abs(y-32)-21,0)
    if math.hypot(dx,dy)>10: return (0,0,0,0)
    # subtle inset rim
    color=BG
    if math.hypot(dx,dy)>8.9: color=(38,53,69)
    rails=[(14,41,50,41),(19,40,19,20),(45,40,45,20),
           (19,24,25,31),(25,31,32,33),(32,33,39,31),(39,31,45,24)]
    if any(segment_distance(x,y,*s)<2.25 for s in rails): color=FG
    if math.hypot(x-32,y-48)<2.3: color=WHITE
    return (*color,255)

def image(size):
    # supersampled 32-bit DIB, bottom-up, with AND mask
    raw=bytearray()
    n=4
    for y in reversed(range(size)):
        for x in range(size):
            p=[sample((x+(i+.5)/n)*64/size,(y+(j+.5)/n)*64/size) for j in range(n) for i in range(n)]
            a=sum(q[3] for q in p)//len(p)
            valid=[q for q in p if q[3]]
            rgb=[sum(q[k] for q in valid)//len(valid) if valid else 0 for k in range(3)]
            raw+=bytes([rgb[2],rgb[1],rgb[0],a])
    mask=bytes(((size+31)//32)*4*size)
    header=struct.pack("<IiiHHIIiiII",40,size,size*2,1,32,0,len(raw)+len(mask),0,0,0,0)
    return header+raw+mask

sizes=[16,32,48,64]
blobs=[image(s) for s in sizes]
offset=6+16*len(sizes)
entries=[]
for s,b in zip(sizes,blobs):
    entries.append(struct.pack("<BBBBHHII",s,s,0,0,1,32,len(b),offset))
    offset+=len(b)
output=Path("build/WatchBridge.ico")
output.parent.mkdir(exist_ok=True)
output.write_bytes(struct.pack("<HHH",0,1,len(sizes))+b"".join(entries)+b"".join(blobs))
