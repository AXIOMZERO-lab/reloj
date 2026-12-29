"""Download public Copernicus GLO-90 source COGs covering Colombia's land extent
and the islands of San Andrés and Providencia, with surrounding areas."""
import concurrent.futures
import pathlib
import re
import time
import urllib.request
import sys
BASE="https://copernicus-dem-90m.s3.amazonaws.com/"
PATTERN=re.compile(r"Copernicus_DSM_COG_30_([NS])(\d{2})_00_([EW])(\d{3})_00_DEM")
def select(raw):
    names=set()
    for m in PATTERN.finditer(raw):
        lat=int(m[2])*(-1 if m[1]=="S" else 1)
        lon=int(m[4])*(-1 if m[3]=="W" else 1)
        if -5<=lat<=13 and -82<=lon<=-66:
            names.add(m[0])
    return sorted(names)

def run(target):
    target.mkdir(parents=True,exist_ok=True)
    with urllib.request.urlopen(BASE+"tileList.txt",timeout=60) as response:
        names=select(response.read().decode())
    if len(names)<100: raise RuntimeError("Unexpected DEM tile inventory")
    def fetch(name):
        path=target/(name+".tif")
        url=BASE+name+"/"+name+".tif"
        tmp=path.with_suffix(".part")
        for attempt in range(4):
            try:
                with urllib.request.urlopen(url,timeout=90) as response, tmp.open("wb") as f:
                    while block:=response.read(1024*1024): f.write(block)
                if tmp.stat().st_size<1024: raise RuntimeError("Incomplete DEM")
                tmp.replace(path)
                return path
            except Exception:
                tmp.unlink(missing_ok=True)
                if attempt==3: raise
                time.sleep(2**attempt)
    with concurrent.futures.ThreadPoolExecutor(max_workers=6) as pool:
        for i,path in enumerate(pool.map(fetch,names),1):
            if i%20==0 or i==len(names): print(f"{i}/{len(names)} source tiles",flush=True)
    print(f"Downloaded {len(names)} GLO-90 DEM tiles")
if __name__=="__main__": run(pathlib.Path(sys.argv[1]))
